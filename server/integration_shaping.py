"""Real speed limits: Linux tc, IFB and the real Xray, measured in both directions.

Needs root (network namespace, tc, iptables), so it runs in its own CI step:
    sudo python -m server.integration_shaping /path/to/xray /path/to/nkc_tc_setup.sh

A network namespace plays the Internet behind a dedicated uplink. The bench's
Xray server sends its customers' traffic through that uplink, where
deploy/nkc_tc_setup.sh and the API's per-account classes apply. A customer
connects through VLESS/Reality and downloads then uploads real data; the
measured rate must follow the limit the administrator sets, and only that
customer is slowed down.
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from fastapi.testclient import TestClient

from server.integration_real_xray import SOCKS, Bench, Process, client_config, expect
from server.traffic_shaper import LinuxTrafficShaper

NAMESPACE = "nkc-inet"
UPLINK = "nkc-up"
PEER = "nkc-up-peer"
IFB = "ifb-nkc-ci"
LOCAL = "11.77.0.1"  # adresses publiques : Xray refuse les cibles privées
INTERNET = "11.77.0.2"
HTTP_PORT = 8080
DOWNLOAD_BYTES = 3 * 1024 * 1024
UPLOAD_BYTES = 2 * 1024 * 1024

# Serves N bytes on GET /bytes/N and swallows any PUT body: the "Internet".
HTTP_SERVER = r"""
import http.server, sys
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *args):
        pass
    def do_GET(self):
        size = int(self.path.rsplit("/", 1)[-1])
        self.send_response(200)
        self.send_header("Content-Length", str(size))
        self.end_headers()
        chunk = b"x" * 65536
        while size > 0:
            self.wfile.write(chunk[:min(size, len(chunk))])
            size -= len(chunk)
    def do_PUT(self):
        if "Content-Length" not in self.headers:
            self.send_error(411)
            return
        left = int(self.headers["Content-Length"])
        while left > 0:
            left -= len(self.rfile.read(min(left, 65536)))
        self.send_response(204)
        self.send_header("Content-Length", "0")
        self.end_headers()
http.server.ThreadingHTTPServer((sys.argv[1], int(sys.argv[2])), Handler).serve_forever()
"""


def run(*argv: str) -> None:
    subprocess.run(list(argv), check=True)


def build_internet() -> subprocess.Popen:
    run("ip", "netns", "add", NAMESPACE)
    run("ip", "link", "add", UPLINK, "type", "veth", "peer", "name", PEER)
    run("ip", "link", "set", PEER, "netns", NAMESPACE)
    run("ip", "addr", "add", f"{LOCAL}/24", "dev", UPLINK)
    run("ip", "link", "set", UPLINK, "up")
    run("ip", "netns", "exec", NAMESPACE, "ip", "addr", "add", f"{INTERNET}/24", "dev", PEER)
    run("ip", "netns", "exec", NAMESPACE, "ip", "link", "set", PEER, "up")
    run("ip", "netns", "exec", NAMESPACE, "ip", "link", "set", "lo", "up")
    server = subprocess.Popen(
        ["ip", "netns", "exec", NAMESPACE, sys.executable, "-c", HTTP_SERVER, INTERNET, str(HTTP_PORT)]
    )
    time.sleep(1)
    return server


def tear_down_internet() -> None:
    subprocess.run(["ip", "netns", "del", NAMESPACE], check=False)
    subprocess.run(["ip", "link", "del", UPLINK], check=False)
    subprocess.run(["ip", "link", "del", IFB], check=False)


UPLOAD_FILE = Path(tempfile.gettempdir()) / "nkc-shaping-upload.bin"


def measure(direction: str, proxy: bool) -> float:
    """Mbit/s of one transfer to the 'Internet', through the tunnel or directly."""
    route = ["--proxy", f"socks5h://127.0.0.1:{SOCKS}"] if proxy else []
    base = f"http://{INTERNET}:{HTTP_PORT}"
    if direction == "download":
        command = ["curl", "--silent", "--fail", "--max-time", "120", *route,
                   "--output", "/dev/null", "--write-out", "%{time_total}", f"{base}/bytes/{DOWNLOAD_BYTES}"]
        payload, size = None, DOWNLOAD_BYTES
    else:
        # A file, not stdin: curl then sends Content-Length and the far end reads every byte.
        UPLOAD_FILE.write_bytes(b"y" * UPLOAD_BYTES)
        command = ["curl", "--silent", "--fail", "--max-time", "120", *route, "--upload-file", str(UPLOAD_FILE),
                   "--output", "/dev/null", "--write-out", "%{time_total}", f"{base}/upload"]
        payload, size = None, UPLOAD_BYTES
    result = subprocess.run(command, input=payload, capture_output=True, check=False)
    if result.returncode != 0:
        print(f"ECHEC transfert {direction} (curl {result.returncode})", flush=True)
        raise SystemExit(1)
    # Time until the far end answered: buffers on the way cannot shorten it, the far end
    # only answers an upload once every byte has arrived.
    mbps = size * 8 / float(result.stdout) / 1_000_000
    print(f"      {direction:8} {'tunnel' if proxy else 'direct'} : {mbps:7.2f} Mbit/s", flush=True)
    return mbps


def within(measured: float, limit: float) -> bool:
    # HTB lets a short burst through; a real limit stays close to its rate.
    return 0.5 * limit <= measured <= 1.25 * limit


def run_shaping(executable: str, setup_script: str, root: Path) -> None:
    internet = build_internet()
    client: Process | None = None
    bench: Bench | None = None
    try:
        run("bash", setup_script, UPLINK, IFB)
        bench = Bench(executable, root, "127.0.0.1", LinuxTrafficShaper(UPLINK, IFB))
        bench.server.start()
        with TestClient(bench.app) as http:
            user, admin, token_id = bench.subscribe(http)
            profile = http.post("/v1/profile", headers=user)
            expect(profile.status_code == 200, "Le serveur délivre un profil")
            expect(profile.json()["bandwidthLimited"], "Le plafond de débit est posé dans le noyau")
            client = Process(executable, client_config(profile.json()["profile"]), root / "client.json")
            client.start()

            expect(measure("download", proxy=False) > 50, "Sans compte, le trafic n'est pas freiné")
            for limit in (2, 5):
                changed = http.put(f"/admin/tokens/{token_id}/bandwidth", headers=admin,
                                   json={"bandwidthMbps": limit})
                expect(changed.status_code == 200 and changed.json()["applied"],
                       f"L'administrateur fixe le débit à {limit} Mb/s")
                expect(within(measure("download", proxy=True), limit), f"Réception limitée à {limit} Mb/s")
                expect(within(measure("upload", proxy=True), limit), f"Envoi limité à {limit} Mb/s")
            used = http.get("/v1/me", headers=user).json()["entitlement"]
            expect(used["bandwidthMbps"] == 5 and used["status"] == "active",
                   "Changer le débit ne touche ni au forfait ni à son état")
    finally:
        if client is not None:
            client.stop()
        if bench is not None:
            bench.server.stop()
        internet.terminate()
        tear_down_internet()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("xray")
    parser.add_argument("setup_script")
    options = parser.parse_args()
    with tempfile.TemporaryDirectory() as folder:
        run_shaping(options.xray, options.setup_script, Path(folder))


if __name__ == "__main__":
    main()
