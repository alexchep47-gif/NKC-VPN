"""Full path with the real Xray binary: activation -> profile -> Internet through VLESS/Reality.

Needs Internet access and a real Xray, so it runs in its own CI job:
    python -m server.integration_real_xray /path/to/xray
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from fastapi.testclient import TestClient

from server.api import Settings, _sync_usage, create_app, hash_password
from server.xray_control import XrayController

API = "127.0.0.1:62789"
INBOUND = "in-443-tcp"
PORT = 24443
SOCKS = 21080
SERVER_NAME = "www.cloudflare.com"
SHORT_ID = "0123456789abcdef"
TOKEN = "NKC-ABCD-EFGH-IJKL-MNOP-QRST-UVWX"
PASSWORD = "integration-password"
TARGET = "https://www.gstatic.com/generate_204"


class Process:
    def __init__(self, executable: str, config: dict, path: Path) -> None:
        path.write_text(json.dumps(config))
        self.command = [executable, "run", "-config", str(path)]
        self.child: subprocess.Popen | None = None

    def start(self) -> None:
        self.child = subprocess.Popen(self.command)
        time.sleep(3)
        if self.child.poll() is not None:
            raise SystemExit("Xray did not start")

    def stop(self) -> None:
        if self.child is not None and self.child.poll() is None:
            self.child.terminate()
            self.child.wait(10)


def server_config(private_key: str) -> dict:
    """The parts of a 3x-ui configuration the API relies on."""
    return {
        "log": {"loglevel": "warning"},
        "api": {"tag": "api", "listen": API, "services": ["HandlerService", "StatsService", "RoutingService"]},
        "stats": {},
        "policy": {"levels": {"0": {"statsUserUplink": True, "statsUserDownlink": True}}},
        "inbounds": [{
            "tag": INBOUND, "listen": "127.0.0.1", "port": PORT, "protocol": "vless",
            "settings": {"clients": [], "decryption": "none"},
            "streamSettings": {
                "network": "tcp", "security": "reality",
                "realitySettings": {
                    "dest": f"{SERVER_NAME}:443", "serverNames": [SERVER_NAME],
                    "privateKey": private_key, "shortIds": [SHORT_ID],
                },
            },
        }],
        "outbounds": [{"tag": "direct", "protocol": "freedom"}],
    }


def client_config(profile: dict) -> dict:
    """Same outbound as XrayConfig.kt, behind a SOCKS port instead of the phone's TUN."""
    return {
        "log": {"loglevel": "warning"},
        "inbounds": [{"listen": "127.0.0.1", "port": SOCKS, "protocol": "socks"}],
        "outbounds": [{
            "tag": "nkc-proxy", "protocol": "vless",
            "settings": {"vnext": [{
                "address": "127.0.0.1", "port": profile["serverPort"],
                "users": [{"id": profile["uuid"], "encryption": "none", "flow": profile["flow"]}],
            }]},
            "streamSettings": {
                "network": "raw", "security": "reality",
                "realitySettings": {
                    "fingerprint": profile["fingerprint"], "serverName": profile["serverName"],
                    "publicKey": profile["publicKey"], "shortId": profile["shortId"],
                },
            },
        }],
    }


def internet_works() -> bool:
    result = subprocess.run(
        ["curl", "--silent", "--max-time", "15", "--output", "/dev/null", "--write-out", "%{http_code}",
         "--proxy", f"socks5h://127.0.0.1:{SOCKS}", TARGET],
        capture_output=True, text=True, check=False,
    )
    return result.stdout.strip() == "204"


def expect(condition: bool, label: str) -> None:
    print(("OK    " if condition else "ECHEC ") + label, flush=True)
    if not condition:
        raise SystemExit(1)


def main(executable: str) -> None:
    keys = subprocess.run([executable, "x25519"], capture_output=True, text=True, check=True).stdout
    private_key, public_key = re.findall(r":\s*([A-Za-z0-9_-]{43})\b", keys)[:2]
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        settings = Settings(
            data_dir=root, database_path=root / "nkc.sqlite3", server_host="127.0.0.1", server_port=PORT,
            server_name=SERVER_NAME, reality_public_key=public_key, reality_short_id=SHORT_ID,
            admin_user="admin", admin_password_hash=hash_password(PASSWORD), jwt_secret="x" * 40,
        )
        controller = XrayController(executable, API, INBOUND, flow=settings.xray_flow)
        server = Process(executable, server_config(private_key), root / "server.json")
        client: Process | None = None
        try:
            server.start()
            app = create_app(settings, xray_controller=controller, run_usage_worker=False)
            with TestClient(app) as http:
                session = http.post("/v1/session", json={"token": TOKEN, "deviceId": "integration-device-01"})
                user = {"Authorization": f"Bearer {session.json()['accessToken']}"}
                login = http.post("/admin/login", json={"username": "admin", "password": PASSWORD})
                admin = {"Authorization": f"Bearer {login.json()['accessToken']}"}
                activated = http.post("/admin/activate", headers=admin, json={
                    "token": TOKEN, "planName": "Test", "totalGb": 1, "days": 1, "bandwidthMbps": 10,
                }).json()["token"]
                profile = http.post("/v1/profile", headers=user)
                expect(profile.status_code == 200, "Le serveur délivre un profil")

                client = Process(executable, client_config(profile.json()["profile"]), root / "client.json")
                client.start()
                expect(internet_works(), "Internet passe dans le tunnel VLESS/Reality")

                _sync_usage(settings, settings.database_path, controller, None)
                used = http.get("/v1/me", headers=user).json()["entitlement"]["usedGb"]
                expect(used > 0, "La consommation est comptée")

                server.stop()
                server.start()
                expect(not internet_works(), "Xray redémarré oublie le compte")
                _sync_usage(settings, settings.database_path, controller, None)
                expect(internet_works(), "L'API rétablit le compte après le redémarrage")

                http.post(f"/admin/tokens/{activated['id']}/revoke", headers=admin)
                expect(not internet_works(), "Un compte révoqué n'a plus Internet")
        finally:
            if client is not None:
                client.stop()
            server.stop()


if __name__ == "__main__":
    main(sys.argv[1])
