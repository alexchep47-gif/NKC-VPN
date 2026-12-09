"""Small, fail-closed wrapper around Xray's local API CLI."""
from __future__ import annotations

import json
import logging
import os
import subprocess
import tempfile
from collections.abc import Callable, Mapping
from typing import Any

_LOG = logging.getLogger(__name__)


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
        timeout: float = 10.0,
    ) -> None:
        if not executable or not api_address or not inbound_tag:
            raise ValueError("executable, api_address and inbound_tag are required")
        self.executable = executable
        self.api_address = api_address
        self.inbound_tag = inbound_tag
        self.runner = runner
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
        """Add a VLESS client; UUID only appears in the private temp config."""
        self._validate_text(uuid, "uuid")
        self._validate_text(email, "email")
        config = {"inbounds": [{
            "tag": self.inbound_tag,
            "protocol": "vless",
            "settings": {"clients": [{"id": uuid, "email": email}]},
        }]}
        self._run_config_command("adu", config)

    def remove_user(self, email: str) -> None:
        """Remove a VLESS client by its Xray email identity."""
        self._validate_text(email, "email")
        config = {"inbounds": [{
            "tag": self.inbound_tag,
            "protocol": "vless",
            "settings": {"clients": [{"email": email}]},
        }]}
        self._run_config_command("rmu", config)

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
        self._run_config_command("rmo", {"outbounds": [{"tag": tag}]})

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
        self._run_config_command(
            "rmrules", {"routing": {"rules": [{"ruleTag": rule_tag}]}}
        )

    def query_stats(self, pattern: str) -> dict[str, int]:
        """Return Xray counters from JSON output; traffic values are byte counts."""
        self._validate_text(pattern, "pattern")
        argv = [
            self.executable, "api", "statsquery",
            "--server", self.api_address,
            "--pattern", pattern,
        ]
        return self._parse_stats(self._stdout(self._invoke("statsquery", argv)))

    def _run_config_command(
        self, command: str, config: Mapping[str, Any], *, append: bool = False
    ) -> None:
        path: str | None = None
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
            argv.extend(("--server", self.api_address, "--config", path))
            self._invoke(command, argv)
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

    def _invoke(self, operation: str, argv: list[str]) -> Any:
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
            _LOG.error("Xray %s failed (exit status %s)", operation, returncode)
            raise XrayCommandError(operation, f"exit status {returncode}")
        return result

    @staticmethod
    def _stdout(result: Any) -> str:
        stdout = getattr(result, "stdout", "")
        if not isinstance(stdout, str):
            _LOG.error("Xray statsquery failed (invalid response)")
            raise XrayCommandError("statsquery", "invalid response")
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
