"""Linux traffic shaping for Xray per-user fwmarks.

This module only manages per-user classes and filters. It deliberately does not
create or replace root qdiscs, IFB devices, nftables rules, or host routing:
those are host-level changes and must be configured after inspecting the VPS.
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
        if isinstance(mark, bool) or not isinstance(mark, int) or not 1 <= mark <= 65534:
            raise ValueError("mark must be an integer between 1 and 65534")
        return mark

    @staticmethod
    def _validate_rate(rate_mbps: float) -> int:
        if isinstance(rate_mbps, bool) or rate_mbps not in _ALLOWED_RATES:
            raise ValueError("rate must match an available plan tier")
        return int(rate_mbps)

    def apply(self, mark: int, rate_mbps: float) -> None:
        """Create/replace filters and classes for one marked subscriber."""
        mark = self._validate_mark(mark)
        rate = self._validate_rate(rate_mbps)
        try:
            for device, root in ((self.uplink_interface, "1"), (self.ifb_interface, "2")):
                self._run("apply", [
                    "tc", "class", "replace", "dev", device,
                    "parent", f"{root}:1", "classid", f"{root}:{mark}",
                    "htb", "rate", f"{rate}mbit", "ceil", f"{rate}mbit",
                ])
                for protocol in ("ip", "ipv6"):
                    self._run("apply", [
                        "tc", "filter", "replace", "dev", device,
                        "parent", f"{root}:", "protocol", protocol,
                        "prio", "10", "handle", str(mark), "fw",
                        "flowid", f"{root}:{mark}",
                    ])
        except TrafficShaperError:
            raise

    def remove(self, mark: int) -> None:
        """Remove user-specific filters/classes after Xray deprovisioning."""
        mark = self._validate_mark(mark)
        for device, root in ((self.uplink_interface, "1"), (self.ifb_interface, "2")):
            for protocol in ("ip", "ipv6"):
                self._run("remove", [
                    "tc", "filter", "del", "dev", device,
                    "parent", f"{root}:", "protocol", protocol,
                    "prio", "10", "handle", str(mark), "fw",
                ])
            self._run("remove", [
                "tc", "class", "del", "dev", device,
                "classid", f"{root}:{mark}",
            ])

    def _run(self, operation: str, argv: list[str]) -> None:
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
            _LOG.error("tc %s failed (exit status %s)", operation, returncode)
            raise TrafficShaperError(operation, f"exit status {returncode}")


__all__ = ["LinuxTrafficShaper", "TrafficShaperError"]
