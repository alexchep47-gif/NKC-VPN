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
from typing import Callable, Sequence


Runner = Callable[..., object]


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


def allocate_client_ip(
    network: str, used_ips: set[str], reserved_ip: str | None = None
) -> str:
    """Alloue une adresse, en réservant l’adresse serveur et tous les peers vus."""
    try:
        subnet = ipaddress.ip_network(network, strict=True)
        if subnet.version != 4:
            raise ValueError
        candidates = subnet.hosts()
        normalized_used = {
            str(ipaddress.ip_interface(value).ip)
            for value in used_ips
        }
        # Compatibilité: en l’absence d’adresse explicite, la première adresse
        # utilisable du sous-réseau est réservée au serveur.
        reserved = (
            ipaddress.ip_interface(reserved_ip).ip
            if reserved_ip
            else next(subnet.hosts())
        )
        if reserved not in subnet:
            raise ValueError
    except (ValueError, StopIteration, TypeError) as exc:
        raise WireGuardError("Réseau ou adresse réservée WireGuard invalide") from exc

    for address in candidates:
        if address == reserved or str(address) in normalized_used:
            continue
        return f"{address}/{subnet.prefixlen}"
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


def _run(args: list[str], runner: Runner | None) -> object:
    command_runner = runner or subprocess.run
    try:
        result = command_runner(
            args, check=False, capture_output=True, text=True, timeout=15
        )
    except Exception as exc:
        # Do not reflect subprocess exceptions: their text can include secrets.
        raise RuntimeError("Opération WireGuard impossible") from exc
    if getattr(result, "returncode", 1) != 0:
        raise RuntimeError("Opération WireGuard impossible")
    return result


def apply_peer(interface: str, peer: PeerConfig, runner: Runner | None = None) -> None:
    args = build_set_peer_args(interface, peer.public_key, peer.client_ip)
    _run(args, runner)


def remove_peer(interface: str, public_key: str, runner: Runner | None = None) -> None:
    if not interface or interface.startswith("-") or any(c.isspace() for c in interface):
        raise WireGuardError("Interface WireGuard invalide")
    normalized_key = normalize_public_key(public_key)
    _run(["wg", "set", interface, "peer", normalized_key, "remove"], runner)


def peer_state(interface: str, runner: Runner | None = None) -> tuple[set[str], set[str]]:
    """Retourne les clés et IP autorisées, sans demander ni exposer la clé privée."""
    if not interface or interface.startswith("-") or any(c.isspace() for c in interface):
        raise WireGuardError("Interface WireGuard invalide")
    result = _run(["wg", "show", interface, "allowed-ips"], runner)
    public_keys: set[str] = set()
    addresses: set[str] = set()
    stdout = getattr(result, "stdout", "") or ""
    for line in stdout.splitlines():
        columns = line.split(None, 1)
        if len(columns) != 2:
            continue
        try:
            key = normalize_public_key(columns[0])
        except WireGuardError:
            continue
        public_keys.add(key)
        for entry in columns[1].split(","):
            value = entry.strip()
            if not value or value == "(none)":
                continue
            try:
                parsed = ipaddress.ip_interface(value)
            except ValueError:
                continue
            addresses.add(str(parsed.ip))
    return public_keys, addresses


def public_interface_state(interface: str, runner: Runner | None = None) -> str:
    if not interface or interface.startswith("-"):
        raise WireGuardError("Interface WireGuard invalide")
    _run(["wg", "show", interface], runner)
    return "active"


__all__: Sequence[str] = (
    "PeerConfig",
    "WireGuardError",
    "allocate_client_ip",
    "apply_peer",
    "build_set_peer_args",
    "normalize_public_key",
    "peer_state",
    "public_interface_state",
    "remove_peer",
)
