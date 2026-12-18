"""Small, fail-closed wrapper around Xray's local API CLI."""
from __future__ import annotations

import json
import logging
import os
import re
import subprocess
import tempfile
from collections.abc import Callable, Mapping
from typing import Any

_LOG = logging.getLogger(__name__)

_NKC_TOKEN = re.compile(r"\bNKC(?:-[A-Z0-9]{4}){6}\b", re.IGNORECASE)
_UUID = re.compile(r"\b[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\b", re.IGNORECASE)
_EMAIL = re.compile(r"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b", re.IGNORECASE)
_JWT = re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b")
_LONG_OPAQUE = re.compile(r"\b[A-Za-z0-9_+/-]{48,}={0,2}\b")
_TEMP_CONFIG = re.compile(r"/tmp/xray-api-[^\s:'\"]+")
# `xray api adu|rmu` exit with status 0 even when nothing was changed: the only
# reliable signal is the count they print.
_USER_COUNT = re.compile(r"\b(?:Added|Removed)\s+(\d+)\s+user", re.IGNORECASE)
_ADU_INBOUND_PORT = 443


def _safe_diagnostic(stderr: Any, sensitive_values: tuple[str, ...] = ()) -> str:
    """Keep useful CLI diagnostics while removing config data and credentials."""
    if not isinstance(stderr, str) or not stderr.strip():
        return ""
    text = " ".join(stderr.split())
    for value in sorted(set(sensitive_values), key=len, reverse=True):
        if value and len(value) >= 3:
            text = text.replace(value, "<redacted>")
    text = _TEMP_CONFIG.sub("<temporary-config>", text)
    text = _NKC_TOKEN.sub("<redacted-token>", text)
    text = _UUID.sub("<redacted-uuid>", text)
    text = _EMAIL.sub("<redacted-email>", text)
    text = _JWT.sub("<redacted-token>", text)
    text = _LONG_OPAQUE.sub("<redacted-value>", text)
    return text[:300]


def _config_sensitive_values(value: Any, key: str = "") -> tuple[str, ...]:
    sensitive_keys = {
        "id", "email", "tag", "name", "uuid", "ruletag", "outboundtag",
        "token", "secret", "password",
    }
    values: set[str] = set()
    if isinstance(value, Mapping):
        for child_key, child in value.items():
            values.update(_config_sensitive_values(child, str(child_key).lower()))
    elif isinstance(value, (list, tuple)):
        for child in value:
            values.update(_config_sensitive_values(child, key))
    elif key in sensitive_keys and isinstance(value, str):
        values.add(value)
    return tuple(values)


class XrayCommandError(RuntimeError):
    """Sanitized command failure; excludes CLI output and sensitive arguments."""

    def __init__(self, operation: str, reason: str) -> None:
        self.operation = operation
        self.reason = reason
        super().__init__(f"Xray {operation} failed ({reason})")


class XrayController:
    """Manage Xray resources through an explicitly configured local API."""

    def __init__(
        self,
        executable: str,
        api_address: str,
        inbound_tag: str,
        runner: Callable[..., Any] = subprocess.run,
        *,
        flow: str = "",
        extra_inbound_tags: tuple[str, ...] = (),
        timeout: float = 10.0,
    ) -> None:
        if not executable or not api_address or not inbound_tag:
            raise ValueError("executable, api_address and inbound_tag are required")
        extra = tuple(tag for tag in extra_inbound_tags if tag)
        if inbound_tag in extra or len(set(extra)) != len(extra):
            raise ValueError("inbound tags must be distinct")
        self.executable = executable
        self.api_address = api_address
        self.inbound_tag = inbound_tag
        # Inbounds that carry the same accounts over another transport (WebSocket + TLS).
        # Vision flow only exists on raw TCP: these never get it.
        self.extra_inbound_tags = extra
        self.runner = runner
        self.flow = flow
        self.timeout = timeout

    @staticmethod
    def _validate_text(value: str, name: str) -> str:
        if not isinstance(value, str) or not value or "\x00" in value:
            raise ValueError(f"{name} must be a non-empty string")
        return value

    @staticmethod
    def _validate_mark(mark: int) -> int:
        if isinstance(mark, bool) or not isinstance(mark, int) or mark <= 0:
            raise ValueError("mark must be a positive integer")
        return mark

    def add_user(self, uuid: str, email: str) -> None:
        """Add a VLESS client to every managed inbound; UUID only appears in private temp configs.

        Xray builds each snippet as a complete inbound before reading its users,
        so `port` and `decryption` are mandatory although the live inbound keeps
        its own values. The flow must equal the one sent to the app, otherwise
        Xray refuses every connection of the account. If one inbound refuses the
        account, those that already took it give it back.
        """
        self._validate_text(uuid, "uuid")
        self._validate_text(email, "email")
        added: list[str] = []
        try:
            for tag in self.inbound_tags:
                self._add_user_to(tag, uuid, email, self.flow if tag == self.inbound_tag else "")
                added.append(tag)
        except Exception:
            for tag in added:
                try:
                    self._remove_user_from(tag, email)
                except Exception:
                    _LOG.error("Xray rollback incomplete")
            raise

    @property
    def inbound_tags(self) -> tuple[str, ...]:
        return (self.inbound_tag, *self.extra_inbound_tags)

    def _add_user_to(self, tag: str, uuid: str, email: str, flow: str) -> None:
        client = {"id": uuid, "email": email}
        if flow:
            client["flow"] = flow
        config = {"inbounds": [{
            "tag": tag,
            "port": _ADU_INBOUND_PORT,
            "protocol": "vless",
            "settings": {"clients": [client], "decryption": "none"},
        }]}
        result = self._run_config_command("adu", config)
        self._require_user_change("adu", result, _config_sensitive_values(config))

    def remove_user(self, email: str) -> None:
        """Remove a VLESS client everywhere; a client Xray no longer knows is already removed."""
        self._validate_text(email, "email")
        for tag in self.inbound_tags:
            self._remove_user_from(tag, email)

    def _remove_user_from(self, tag: str, email: str) -> None:
        argv = [
            self.executable, "api", "rmu", "--server", self.api_address,
            "--tag", tag, email,
        ]
        sensitive = (tag, email)
        result = self._invoke("rmu", argv, sensitive_values=sensitive)
        output = self._stdout(result)
        if re.search(rf"User {re.escape(email)} not found", output, re.IGNORECASE):
            return
        self._require_user_change("rmu", result, sensitive)

    def list_users(self) -> set[str]:
        """Return the emails present in every managed inbound.

        An account missing from one of them counts as absent, so that the caller
        provisions it again everywhere.
        """
        users = self._list_users_of(self.inbound_tag)
        for tag in self.extra_inbound_tags:
            users &= self._list_users_of(tag)
        return users

    def _list_users_of(self, tag: str) -> set[str]:
        argv = [
            self.executable, "api", "inbounduser", "--server", self.api_address,
            "--tag", tag,
        ]
        output = self._stdout(
            self._invoke("inbounduser", argv, sensitive_values=(tag,))
        ).strip()
        if not output:
            return set()
        try:
            users = json.loads(output).get("users") or []
            return {str(user["email"]) for user in users if user.get("email")}
        except (json.JSONDecodeError, TypeError, AttributeError, KeyError):
            _LOG.error("Xray inbounduser failed (invalid JSON response)")
            raise XrayCommandError("inbounduser", "invalid JSON response") from None

    def add_outbound(self, tag: str, mark: int) -> None:
        """Add a freedom outbound with the caller-assigned unique socket mark."""
        self._validate_text(tag, "tag")
        mark = self._validate_mark(mark)
        config = {"outbounds": [{
            "tag": tag,
            "protocol": "freedom",
            "settings": {},
            "streamSettings": {"sockopt": {"mark": mark}},
        }]}
        self._run_config_command("ado", config)

    def remove_outbound(self, tag: str) -> None:
        self._validate_text(tag, "tag")
        argv = [self.executable, "api", "rmo", "--server", self.api_address, tag]
        self._invoke("rmo", argv, sensitive_values=(tag,))

    def add_routing_rule(self, rule_tag: str, email: str, outbound_tag: str) -> None:
        """Append a tagged rule routing one user to its outbound."""
        self._validate_text(rule_tag, "rule_tag")
        self._validate_text(email, "email")
        self._validate_text(outbound_tag, "outbound_tag")
        rule = {
            "type": "field",
            "ruleTag": rule_tag,
            "user": [email],
            "outboundTag": outbound_tag,
        }
        self._run_config_command("adrules", {"routing": {"rules": [rule]}}, append=True)

    def remove_routing_rule(self, rule_tag: str) -> None:
        self._validate_text(rule_tag, "rule_tag")
        argv = [self.executable, "api", "rmrules", "--server", self.api_address, rule_tag]
        self._invoke("rmrules", argv, sensitive_values=(rule_tag,))

    def query_stats(self, pattern: str) -> dict[str, int]:
        """Return Xray counters from JSON output; traffic values are byte counts."""
        self._validate_text(pattern, "pattern")
        argv = [
            self.executable, "api", "statsquery",
            "--server", self.api_address,
            "--pattern", pattern,
        ]
        return self._parse_stats(
            self._stdout(self._invoke("statsquery", argv, sensitive_values=(pattern,)))
        )

    def _require_user_change(
        self, operation: str, result: Any, sensitive_values: tuple[str, ...]
    ) -> None:
        output = self._stdout(result)
        count = _USER_COUNT.search(output)
        if count is not None and int(count.group(1)) > 0:
            return
        diagnostic = _safe_diagnostic(output, sensitive_values) or "no confirmation"
        _LOG.error("Xray %s changed no user (%s)", operation, diagnostic)
        raise XrayCommandError(operation, f"no user changed; {diagnostic}")

    def _run_config_command(
        self, command: str, config: Mapping[str, Any], *, append: bool = False
    ) -> Any:
        path: str | None = None
        sensitive_values = _config_sensitive_values(config)
        try:
            with tempfile.NamedTemporaryFile(
                mode="w", encoding="utf-8", suffix=".json", prefix="xray-api-", delete=False
            ) as config_file:
                path = config_file.name
                json.dump(config, config_file, separators=(",", ":"), ensure_ascii=False)
                config_file.flush()
            argv = [self.executable, "api", command]
            if append:
                argv.append("--append")
            argv.extend(("--server", self.api_address, path))
            return self._invoke(command, argv, sensitive_values=sensitive_values)
        except XrayCommandError:
            raise
        except Exception:
            _LOG.error("Xray %s failed (local config error)", command)
            raise XrayCommandError(command, "local config error") from None
        finally:
            if path is not None:
                try:
                    os.unlink(path)
                except FileNotFoundError:
                    pass
                except OSError:
                    _LOG.error("Xray %s failed to remove temporary config", command)

    def _invoke(
        self,
        operation: str,
        argv: list[str],
        *,
        sensitive_values: tuple[str, ...] = (),
    ) -> Any:
        try:
            result = self.runner(
                argv,
                capture_output=True,
                text=True,
                check=False,
                timeout=self.timeout,
                shell=False,
            )
        except Exception:
            _LOG.error("Xray %s failed (runner error)", operation)
            raise XrayCommandError(operation, "runner error") from None
        returncode = getattr(result, "returncode", None)
        if returncode != 0:
            diagnostic = _safe_diagnostic(getattr(result, "stderr", ""), sensitive_values)
            reason = f"exit status {returncode}"
            if diagnostic:
                reason += f"; {diagnostic}"
            _LOG.error("Xray %s failed (%s)", operation, reason)
            raise XrayCommandError(operation, reason)
        return result

    @staticmethod
    def _stdout(result: Any) -> str:
        stdout = getattr(result, "stdout", "")
        if not isinstance(stdout, str):
            _LOG.error("Xray command failed (invalid response)")
            raise XrayCommandError("api", "invalid response")
        return stdout

    @staticmethod
    def _parse_stats(output: str) -> dict[str, int]:
        try:
            payload = json.loads(output)
            entries = payload.get("stat", []) if isinstance(payload, Mapping) else payload
            if not isinstance(entries, list):
                raise ValueError
            counters: dict[str, int] = {}
            for entry in entries:
                if not isinstance(entry, Mapping):
                    raise ValueError
                name = entry.get("name")
                value = entry.get("value")
                if not isinstance(name, str) or isinstance(value, bool):
                    raise ValueError
                if not isinstance(value, int):
                    if isinstance(value, str) and value.isdecimal():
                        value = int(value)
                    else:
                        raise ValueError
                if value < 0:
                    raise ValueError
                counters[name] = value
            return counters
        except (json.JSONDecodeError, TypeError, ValueError, AttributeError):
            _LOG.error("Xray statsquery failed (invalid JSON response)")
            raise XrayCommandError("statsquery", "invalid JSON response") from None
