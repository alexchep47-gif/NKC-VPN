"""Linux traffic shaping for Xray per-user fwmarks.

This module only manages per-user classes and filters. The host part (root HTB
qdiscs, IFB device, ingress redirect that restores the connection mark) is set
up once by deploy/nkc_tc_setup.sh, which defines the class layout used here:

    <root>:1      parent class of everything
    <root>:2      default class: traffic of no account (SSH, panel, the phones' own
                  connections to the server)
    <root>:<id>   one class per account, id = USER_CLASS_OFFSET + mark, in hex as tc reads it

Upload of an account leaves the uplink with Xray's socket mark. Download comes
back on the uplink's ingress, where the mark is restored from the connection
before the packet is redirected to the IFB device. Both are matched by the
same fw filter on the mark.
"""
from __future__ import annotations

import logging
import re
import subprocess
from collections.abc import Callable
from typing import Any

_LOG = logging.getLogger(__name__)
_INTERFACE = re.compile(r"^[A-Za-z0-9_.:-]{1,15}$")
_ALLOWED_RATES = {1, 2, 5, 10, 20, 50, 100}
USER_CLASS_OFFSET = 0x10
MAX_MARK = 0xFFFF - USER_CLASS_OFFSET - 1
_NKC_TOKEN = re.compile(r"\bNKC(?:-[A-Z0-9]{4}){6}\b", re.IGNORECASE)
_UUID = re.compile(r"\b[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\b", re.IGNORECASE)
_EMAIL = re.compile(r"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b", re.IGNORECASE)
_JWT = re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b")
_LONG_OPAQUE = re.compile(r"\b[A-Za-z0-9_+/-]{48,}={0,2}\b")


def _safe_diagnostic(stderr: Any) -> str:
    if not isinstance(stderr, str) or not stderr.strip():
        return ""
    text = " ".join(stderr.split())
    text = _NKC_TOKEN.sub("<redacted-token>", text)
    text = _UUID.sub("<redacted-uuid>", text)
    text = _EMAIL.sub("<redacted-email>", text)
    text = _JWT.sub("<redacted-token>", text)
    text = _LONG_OPAQUE.sub("<redacted-value>", text)
    return text[:300]


def _is_missing_resource(stderr: Any) -> bool:
    """Recognize Linux tc's ENOENT response for an idempotent delete only."""
    return isinstance(stderr, str) and "no such file or directory" in stderr.lower()


class TrafficShaperError(RuntimeError):
    """Sanitized tc command failure; never contains command output."""

    def __init__(self, operation: str, reason: str) -> None:
        self.operation = operation
        self.reason = reason
        super().__init__(f"Traffic shaping {operation} failed ({reason})")


class LinuxTrafficShaper:
    """Apply egress/IFB classes for an Xray-marked user connection."""

    def __init__(
        self,
        uplink_interface: str,
        ifb_interface: str,
        runner: Callable[..., Any] = subprocess.run,
        *,
        timeout: float = 10.0,
    ) -> None:
        if not _INTERFACE.fullmatch(uplink_interface or ""):
            raise ValueError("uplink_interface is invalid")
        if not _INTERFACE.fullmatch(ifb_interface or ""):
            raise ValueError("ifb_interface is invalid")
        if uplink_interface == ifb_interface:
            raise ValueError("uplink and IFB interfaces must differ")
        self.uplink_interface = uplink_interface
        self.ifb_interface = ifb_interface
        self.runner = runner
        self.timeout = timeout

    @staticmethod
    def _validate_mark(mark: int) -> int:
        if isinstance(mark, bool) or not isinstance(mark, int) or not 1 <= mark <= MAX_MARK:
            raise ValueError(f"mark must be an integer between 1 and {MAX_MARK}")
        return mark

    @staticmethod
    def class_id(root: str, mark: int) -> str:
        """tc reads class minors in hexadecimal: write them so, past the fixed classes."""
        return f"{root}:{USER_CLASS_OFFSET + mark:x}"

    @staticmethod
    def _validate_rate(rate_mbps: float) -> int:
        if isinstance(rate_mbps, bool) or rate_mbps not in _ALLOWED_RATES:
            raise ValueError("rate must match an available plan tier")
        return int(rate_mbps)

    def apply(self, mark: int, rate_mbps: float) -> None:
        """Create/replace filters and classes for one marked subscriber."""
        mark = self._validate_mark(mark)
        rate = self._validate_rate(rate_mbps)
        # HTB serves this many bytes per turn: at least one packet, at most its maximum.
        quantum = max(1514, min(rate * 125_000 // 10, 200_000))
        for device, root in ((self.uplink_interface, "1"), (self.ifb_interface, "2")):
            self._run("apply", [
                "tc", "class", "replace", "dev", device,
                "parent", f"{root}:1", "classid", self.class_id(root, mark),
                "htb", "rate", f"{rate}mbit", "ceil", f"{rate}mbit", "quantum", str(quantum),
            ])
            # One filter for IPv4 and IPv6: a tc priority holds a single protocol.
            self._run("apply", [
                "tc", "filter", "replace", "dev", device,
                "parent", f"{root}:", "protocol", "all",
                "prio", "10", "handle", hex(mark), "fw",
                "flowid", self.class_id(root, mark),
            ])

    def remove(self, mark: int) -> None:
        """Remove user-specific filters/classes; missing resources are already removed."""
        mark = self._validate_mark(mark)
        for device, root in ((self.uplink_interface, "1"), (self.ifb_interface, "2")):
            self._run("remove", [
                "tc", "filter", "del", "dev", device,
                "parent", f"{root}:", "protocol", "all",
                "prio", "10", "handle", hex(mark), "fw",
            ], ignore_missing=True)
            self._run("remove", [
                "tc", "class", "del", "dev", device,
                "classid", self.class_id(root, mark),
            ], ignore_missing=True)

    def _run(self, operation: str, argv: list[str], *, ignore_missing: bool = False) -> None:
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
            _LOG.error("tc %s failed (runner error)", operation)
            raise TrafficShaperError(operation, "runner error") from None
        returncode = getattr(result, "returncode", None)
        if returncode != 0:
            stderr = getattr(result, "stderr", "")
            if ignore_missing and _is_missing_resource(stderr):
                _LOG.info("tc %s: resource already absent", operation)
                return
            diagnostic = _safe_diagnostic(stderr)
            reason = f"exit status {returncode}"
            if diagnostic:
                reason += f"; {diagnostic}"
            _LOG.error("tc %s failed (%s)", operation, reason)
            raise TrafficShaperError(operation, reason)


__all__ = ["LinuxTrafficShaper", "TrafficShaperError"]
