"""Opérations WireGuard contrôlées pour NKC VPN.

Le module ne lit ni n’écrit de clé privée. Les commandes sont construites avec
un tableau d’arguments, sans shell, et restent inactives tant qu’elles ne sont
pas appelées explicitement par le backend.
"""

from __future__ import annotations

import base64
import ipaddress
import subprocess
from dataclasses import dataclass
from typing import Sequence


class WireGuardError(ValueError):
    """Paramètre WireGuard invalide ou opération refusée."""


def normalize_public_key(raw: str) -> str:
    value = raw.strip()
    try:
        decoded = base64.b64decode(value, validate=True)
    except Exception as exc:
        raise WireGuardError("Clé publique WireGuard invalide") from exc
    if len(decoded) != 32:
        raise WireGuardError("Clé publique WireGuard invalide")
    return base64.b64encode(decoded).decode("ascii")


def allocate_client_ip(network: str, used_ips: set[str]) -> str:
    try:
        subnet = ipaddress.ip_network(network, strict=True)
    except ValueError as exc:
        raise WireGuardError("Réseau WireGuard invalide") from exc
    candidates = list(subnet.hosts())
    if len(candidates) < 2:
        raise WireGuardError("Réseau WireGuard trop petit")
    for address in candidates[1:]:
        value = f"{address}/{subnet.prefixlen}"
        if value not in used_ips:
            return value
    raise WireGuardError("Aucune adresse WireGuard disponible")


def build_set_peer_args(interface: str, public_key: str, client_ip: str) -> list[str]:
    if not interface or interface.startswith("-") or any(c.isspace() for c in interface):
        raise WireGuardError("Interface WireGuard invalide")
    normalized_key = normalize_public_key(public_key)
    try:
        address = ipaddress.ip_interface(client_ip)
    except ValueError as exc:
        raise WireGuardError("Adresse client WireGuard invalide") from exc
    return [
        "wg",
        "set",
        interface,
        "peer",
        normalized_key,
        "allowed-ips",
        str(address),
        "persistent-keepalive",
        "25",
    ]


@dataclass(frozen=True)
class PeerConfig:
    public_key: str
    client_ip: str


def apply_peer(interface: str, peer: PeerConfig, runner=subprocess.run) -> None:
    args = build_set_peer_args(interface, peer.public_key, peer.client_ip)
    result = runner(args, check=False, capture_output=True, text=True, timeout=15)
    if result.returncode != 0:
        message = (result.stderr or "wg set a échoué").strip()[:240]
        raise RuntimeError(message)


def remove_peer(interface: str, public_key: str, runner=subprocess.run) -> None:
    if not interface or interface.startswith("-"):
        raise WireGuardError("Interface WireGuard invalide")
    normalized_key = normalize_public_key(public_key)
    result = runner(
        ["wg", "set", interface, "peer", normalized_key, "remove"],
        check=False,
        capture_output=True,
        text=True,
        timeout=15,
    )
    if result.returncode != 0:
        message = (result.stderr or "wg remove a échoué").strip()[:240]
        raise RuntimeError(message)


def public_interface_state(interface: str, runner=subprocess.run) -> str:
    if not interface or interface.startswith("-"):
        raise WireGuardError("Interface WireGuard invalide")
    result = runner(
        ["wg", "show", interface],
        check=False,
        capture_output=True,
        text=True,
        timeout=15,
    )
    if result.returncode != 0:
        raise RuntimeError("Interface WireGuard indisponible")
    # Ne retourne pas la sortie brute, qui pourrait contenir une clé privée.
    return "active"


__all__: Sequence[str] = (
    "PeerConfig",
    "WireGuardError",
    "allocate_client_ip",
    "apply_peer",
    "build_set_peer_args",
    "normalize_public_key",
    "public_interface_state",
    "remove_peer",
)
