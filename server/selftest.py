"""Checks, on the VPS, that the API can really manage Xray accounts.

Run with the environment of the service: python -m server.selftest
It adds then removes one temporary account and prints no secret.
"""
from __future__ import annotations

import sys
import uuid

from .api import ConfigurationError, Settings
from .traffic_shaper import LinuxTrafficShaper
from .xray_control import XrayCommandError, XrayController

TEST_EMAIL = "nkc_selftest"
TEST_MARK = 65000  # au-delà des numéros de comptes, sous MAX_MARK


def check_xray(settings: Settings) -> None:
    if not settings.xray_executable:
        raise ConfigurationError("NKC_XRAY_EXECUTABLE est vide")
    xray = XrayController(
        settings.xray_executable, settings.xray_api_address,
        settings.xray_inbound_tag, flow=settings.xray_flow,
        extra_inbound_tags=(settings.ws_inbound_tag,) if settings.ws_enabled else (),
    )
    before = xray.list_users()
    print(f"OK    Xray répond sur {settings.xray_api_address} ({len(before)} compte(s))")
    if settings.ws_enabled:
        ports = ", ".join(f"{name} {port}" for name, port in settings.ws_ports)
        print(f"OK    Accès WebSocket + TLS par {settings.ws_host} ({ports})")
    xray.remove_user(TEST_EMAIL)
    xray.add_user(str(uuid.uuid4()), TEST_EMAIL)
    try:
        if TEST_EMAIL not in xray.list_users():
            raise XrayCommandError("adu", "le compte de test n'apparaît pas dans Xray")
        print(f"OK    Ajout d'un compte dans Xray ({len(xray.inbound_tags)} inbound(s))")
    finally:
        xray.remove_user(TEST_EMAIL)
    print("OK    Retrait du compte de test")
    xray.query_stats("user>>>")
    print("OK    Compteurs de trafic lisibles")


def check_shaping(settings: Settings) -> None:
    if not settings.uplink_interface:
        print("INFO  Limite de débit non configurée : les forfaits fonctionnent sans plafond")
        return
    shaper = LinuxTrafficShaper(settings.uplink_interface, settings.ifb_interface)
    try:
        shaper.apply(TEST_MARK, 1)
        shaper.remove(TEST_MARK)
        print("OK    Limite de débit applicable")
    except Exception as exc:
        print(f"INFO  Limite de débit indisponible, forfaits servis sans plafond ({exc})")


def main() -> int:
    try:
        settings = Settings.from_env()
        settings.validate_profile()
        print(f"OK    Profil Reality complet pour {settings.server_host}:{settings.server_port}")
        check_xray(settings)
    except (ConfigurationError, XrayCommandError, ValueError) as exc:
        print(f"ECHEC {exc}")
        return 1
    check_shaping(settings)
    return 0


if __name__ == "__main__":
    sys.exit(main())
