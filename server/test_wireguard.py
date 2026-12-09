import base64

import pytest

from server.wireguard import (
    PeerConfig,
    WireGuardError,
    allocate_client_ip,
    apply_peer,
    build_set_peer_args,
    normalize_public_key,
    public_interface_state,
)


PUBLIC_KEY = base64.b64encode(bytes(range(32))).decode()


def test_public_key_is_normalized_and_validated() -> None:
    assert normalize_public_key(PUBLIC_KEY) == PUBLIC_KEY
    with pytest.raises(WireGuardError):
        normalize_public_key("not-a-wireguard-key")


def test_ip_allocation_skips_server_and_used_addresses() -> None:
    assert allocate_client_ip("10.0.0.0/29", {"10.0.0.2/29"}) == "10.0.0.3/29"
    with pytest.raises(WireGuardError):
        allocate_client_ip("10.0.0.0/32", set())


def test_peer_command_has_no_shell_and_no_private_key() -> None:
    args = build_set_peer_args("wg0", PUBLIC_KEY, "10.0.0.4/32")
    assert args == [
        "wg", "set", "wg0", "peer", PUBLIC_KEY,
        "allowed-ips", "10.0.0.4/32", "persistent-keepalive", "25",
    ]
    assert "private" not in " ".join(args).lower()


def test_apply_peer_uses_controlled_arguments() -> None:
    calls = []

    def fake_runner(args, **kwargs):
        calls.append((args, kwargs))
        return type("Result", (), {"returncode": 0, "stderr": ""})()

    apply_peer("wg0", PeerConfig(PUBLIC_KEY, "10.0.0.4/32"), runner=fake_runner)
    assert calls[0][0][0:2] == ["wg", "set"]
    assert calls[0][1]["check"] is False


def test_public_interface_state_does_not_return_raw_command_output() -> None:
    def fake_runner(args, **kwargs):
        return type("Result", (), {"returncode": 0, "stdout": "private key: hidden", "stderr": ""})()

    assert public_interface_state("wg0", runner=fake_runner) == "active"
