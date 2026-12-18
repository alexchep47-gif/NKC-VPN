"""Temporary Xray account for the end-to-end test of the Deploy backend workflow.

Run on the VPS, as root, from the API's directory:

    cd /opt/nkc-vpn && venv/bin/python /path/to/vpn_test_user.py add < uuid
    cd /opt/nkc-vpn && venv/bin/python /path/to/vpn_test_user.py remove

`add` reads the UUID on stdin (never on the command line, where `ps` shows it),
adds the account to the inbounds the API manages, and prints the public part of
the Reality profile on the first line: port, public key, short id, server name;
then, if the WebSocket access is set up, a second line: host, path, routes
(e.g. « orange:80,mtn:443 »). The path is printed for the workflow to mask it.
`remove` deletes the account. Nothing else is changed.
"""
from __future__ import annotations

import sys
import uuid

API_ROOT = "/opt/nkc-vpn"
sys.path.insert(0, API_ROOT)  # le code de l'API installé, pas celui envoyé pour le déploiement

from server.xray_control import XrayController  # noqa: E402

ENV_FILE = "/etc/nkc-vpn/nkc-api.env"
EMAIL = "nkc_deploy_e2e"


def settings() -> dict[str, str]:
    values: dict[str, str] = {}
    with open(ENV_FILE, encoding="utf-8") as env:
        for line in env:
            key, sep, value = line.rstrip("\n").partition("=")
            if sep:
                values[key.strip()] = value
    return values


def main(action: str) -> int:
    env = settings()
    ws = [env.get(key, "") for key in ("NKC_WS_INBOUND_TAG", "NKC_WS_HOST", "NKC_WS_PATH")]
    extra = {"extra_inbound_tags": (ws[0],)} if all(ws) else {}
    xray = XrayController(
        env["NKC_XRAY_EXECUTABLE"], env["NKC_XRAY_API_ADDRESS"], env["NKC_XRAY_INBOUND_TAG"],
        flow=env.get("NKC_XRAY_FLOW", ""), **extra,
    )
    if action == "remove":
        xray.remove_user(EMAIL)
        return 0
    client_id = str(uuid.UUID(sys.stdin.readline().strip()))
    xray.remove_user(EMAIL)
    xray.add_user(client_id, EMAIL)
    if EMAIL not in xray.list_users():
        print("compte de test absent de Xray", file=sys.stderr)
        return 1
    print(
        env["NKC_SERVER_PORT"], env["NKC_REALITY_PUBLIC_KEY"],
        env["NKC_REALITY_SHORT_ID"], env["NKC_REALITY_SERVER_NAME"],
    )
    if extra:
        print(ws[1], ws[2], env.get("NKC_WS_PORTS", "orange:80,mtn:443"))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in ("add", "remove"):
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
