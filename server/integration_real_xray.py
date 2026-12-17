"""Full path with the real Xray binary: activation -> profile -> Internet through VLESS/Reality.

Needs Internet access and a real Xray, so it runs in its own CI jobs:
    python -m server.integration_real_xray /path/to/xray
    python -m server.integration_real_xray /path/to/xray --serve profile.json
The second form only prepares an account, writes its profile for the Android
emulator, and keeps the server up until it is stopped.
"""
from __future__ import annotations

import argparse
import json
import re
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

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
HOST_SEEN_FROM_EMULATOR = "10.0.2.2"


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


class RecordingShaper:
    """Keeps Xray's marked route in the test without needing the VPS's tc setup."""

    def __init__(self) -> None:
        self.rates: dict[int, float] = {}

    def apply(self, mark: int, rate: float) -> None:
        self.rates[mark] = rate

    def remove(self, mark: int) -> None:
        self.rates.pop(mark, None)


def server_config(private_key: str) -> dict:
    """The parts of 3x-ui's default configuration the API relies on."""
    return {
        "log": {"loglevel": "warning"},
        "api": {"tag": "api", "listen": API, "services": ["HandlerService", "StatsService", "RoutingService"]},
        "stats": {},
        "policy": {"levels": {"0": {"statsUserUplink": True, "statsUserDownlink": True}}},
        "routing": {
            "domainStrategy": "AsIs",
            "rules": [{"type": "field", "protocol": ["bittorrent"], "outboundTag": "blocked"}],
        },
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
        "outbounds": [
            {"tag": "direct", "protocol": "freedom"},
            {"tag": "blocked", "protocol": "blackhole"},
        ],
    }


def client_config(profile: dict) -> dict:
    """Same outbound as XrayConfig.kt, behind a SOCKS port instead of the phone's TUN."""
    return {
        "log": {"loglevel": "warning"},
        "inbounds": [{"listen": "127.0.0.1", "port": SOCKS, "protocol": "socks"}],
        "outbounds": [{
            "tag": "nkc-proxy", "protocol": "vless",
            "settings": {"vnext": [{
                "address": profile["serverHost"], "port": profile["serverPort"],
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


class Bench:
    """A server, the API that manages it, and one customer with an active plan."""

    def __init__(self, executable: str, root: Path, server_host: str, shaper: Any) -> None:
        self.executable = executable
        self.root = root
        self.shaper = shaper
        keys = subprocess.run([executable, "x25519"], capture_output=True, text=True, check=True).stdout
        private_key, public_key = re.findall(r":\s*([A-Za-z0-9_-]{43})\b", keys)[:2]
        self.settings = Settings(
            data_dir=root, database_path=root / "nkc.sqlite3", server_host=server_host, server_port=PORT,
            server_name=SERVER_NAME, reality_public_key=public_key, reality_short_id=SHORT_ID,
            admin_user="admin", admin_password_hash=hash_password(PASSWORD), jwt_secret="x" * 40,
        )
        self.controller = XrayController(executable, API, INBOUND, flow=self.settings.xray_flow)
        self.server = Process(executable, server_config(private_key), root / "server.json")
        self.app = create_app(
            self.settings, xray_controller=self.controller, traffic_shaper=shaper, run_usage_worker=False
        )

    def subscribe(self, http: TestClient) -> tuple[dict, dict, int]:
        session = http.post("/v1/session", json={"token": TOKEN, "deviceId": "integration-device-01"})
        user = {"Authorization": f"Bearer {session.json()['accessToken']}"}
        login = http.post("/admin/login", json={"username": "admin", "password": PASSWORD})
        admin = {"Authorization": f"Bearer {login.json()['accessToken']}"}
        activated = http.post("/admin/activate", headers=admin, json={
            "token": TOKEN, "planName": "Test", "totalGb": 1, "days": 1, "bandwidthMbps": 10,
        })
        return user, admin, activated.json()["token"]["id"]

    def sync(self) -> None:
        _sync_usage(self.settings, self.settings.database_path, self.controller, self.shaper)


def run_full_path(executable: str, root: Path) -> None:
    bench = Bench(executable, root, "127.0.0.1", RecordingShaper())
    client: Process | None = None
    try:
        bench.server.start()
        with TestClient(bench.app) as http:
            user, admin, token_id = bench.subscribe(http)
            profile = http.post("/v1/profile", headers=user)
            expect(profile.status_code == 200, "Le serveur délivre un profil")
            expect(profile.json()["bandwidthLimited"], "Le plafond de débit est demandé")

            client = Process(executable, client_config(profile.json()["profile"]), root / "client.json")
            client.start()
            expect(internet_works(), "Internet passe dans le tunnel VLESS/Reality")

            bench.sync()
            used = http.get("/v1/me", headers=user).json()["entitlement"]["usedGb"]
            expect(used > 0, "La consommation est comptée")

            bench.server.stop()
            bench.server.start()
            expect(not internet_works(), "Xray redémarré oublie le compte")
            bench.sync()
            expect(internet_works(), "L'API rétablit le compte après le redémarrage")

            http.post(f"/admin/tokens/{token_id}/revoke", headers=admin)
            expect(not internet_works(), "Un compte révoqué n'a plus Internet")
            http.post(f"/admin/tokens/{token_id}/unrevoke", headers=admin)
            expect(http.post("/v1/profile", headers=user).status_code == 200, "Le compte réactivé retrouve un profil")
            expect(internet_works(), "Le compte réactivé retrouve Internet")
    finally:
        if client is not None:
            client.stop()
        bench.server.stop()


def serve(executable: str, root: Path, target: Path) -> None:
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    bench = Bench(executable, root, HOST_SEEN_FROM_EMULATOR, None)
    try:
        bench.server.start()
        with TestClient(bench.app) as http:
            user, _, _ = bench.subscribe(http)
            profile = http.post("/v1/profile", headers=user)
            expect(profile.status_code == 200, "Le serveur délivre un profil")
            target.write_text(json.dumps(profile.json()["profile"]))
            while True:
                signal.pause()
    finally:
        bench.server.stop()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("xray")
    parser.add_argument("--serve", type=Path)
    options = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        if options.serve:
            serve(options.xray, Path(folder), options.serve)
        else:
            run_full_path(options.xray, Path(folder))


if __name__ == "__main__":
    main()
