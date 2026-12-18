"""The web app in a real browser: plans, account status, install pieces, offline.

python -m server.integration_pwa   (needs the playwright package and Chromium)
"""
from __future__ import annotations

import os
import socket
import tempfile
import threading
import time
from pathlib import Path

import httpx
import uvicorn
from playwright.sync_api import expect, sync_playwright

from .api import Settings, connect_database, create_app, hash_password
from .test_api import FakeShaper, FakeXray

TOKEN = "NKC-PWA0-TEST-AAAA-BBBB-CCCC-DDDD"
PASSWORD = "a-very-long-test-password"


def free_port() -> int:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def main() -> None:
    root = Path(tempfile.mkdtemp())
    settings = Settings(
        data_dir=root, database_path=root / "nkc.sqlite3", server_host="vpn.example.invalid",
        server_port=443, server_name="www.example.invalid", reality_public_key="k", reality_short_id="abcd1234",
        admin_user="admin", admin_password_hash=hash_password(PASSWORD),
        jwt_secret="test-jwt-secret-that-is-longer-than-32-bytes", quota_sync_seconds=60,
    )
    app = create_app(settings, xray_controller=FakeXray(), traffic_shaper=FakeShaper(), run_usage_worker=False)
    port = free_port()
    server = uvicorn.Server(uvicorn.Config(app, host="127.0.0.1", port=port, log_level="warning"))
    threading.Thread(target=server.run, daemon=True).start()
    base = f"http://127.0.0.1:{port}"
    for _ in range(100):
        try:
            httpx.get(base + "/health"); break
        except httpx.HTTPError:
            time.sleep(0.1)

    api = httpx.Client(base_url=base)
    api.post("/v1/session", json={"token": TOKEN, "deviceId": "pwa-test-device-0001"}).raise_for_status()
    admin = {"Authorization": "Bearer " + api.post("/admin/login", json={"username": "admin", "password": PASSWORD}).json()["accessToken"]}
    api.post("/admin/activate", headers=admin, json={
        "token": TOKEN, "planName": "BEST SELLER 5 Go", "totalGb": 5, "days": 3, "bandwidthMbps": 10,
    }).raise_for_status()

    with sync_playwright() as playwright:
        # NKC_CHROMIUM: a Chromium already on the machine, when Playwright's own is not installed.
        browser = playwright.chromium.launch(executable_path=os.environ.get("NKC_CHROMIUM") or None)
        context = browser.new_context(base_url=base, locale="fr-FR")
        # The update check asks GitHub for the latest release. Answer it here so the
        # test never depends on GitHub (shared runners are often rate-limited: 403).
        context.route("https://api.github.com/**", lambda route: route.fulfill(
            status=200, content_type="application/json", body='{"tag_name": "v0.0.0", "assets": []}'))
        page = context.new_page()
        errors: list[str] = []
        page.on("pageerror", lambda error: errors.append(str(error)))
        page.on("console", lambda msg: msg.type == "error" and errors.append(f"{msg.text} {msg.location.get('url', '')}".strip()))

        page.goto("/app/")
        expect(page.locator("#plans li")).not_to_have_count(1)
        expect(page.locator("#plans")).to_contain_text("FCFA")
        print("Forfaits affichés :", page.locator("#plans li").count())

        page.fill("#token", TOKEN.lower().replace("-", " "))
        page.check("#remember")
        page.click("#token-form button")
        expect(page.locator("#status")).to_have_text("Actif")
        expect(page.locator("#remaining")).to_have_text("Il reste 5 Go")
        expect(page.locator("#speed")).to_have_text("Débit max : 10 Mb/s")
        print("Compte affiché :", page.locator("#plan-name").inner_text(), "·", page.locator("#remaining").inner_text())

        # Data used up on a "slow down" plan.
        token_id = api.get("/admin/tokens", headers=admin).json()["items"][0]["id"]
        api.put(f"/admin/tokens/{token_id}/quota-policy", headers=admin, json={"quotaPolicy": "throttle"}).raise_for_status()
        with connect_database(settings.database_path) as connection:
            connection.execute("UPDATE tokens SET used_gb=5")
        page.click("#refresh")
        expect(page.locator("#status")).to_have_text("Ralenti")
        expect(page.locator("#slowed")).to_contain_text("vitesse réduite à 1 Mb/s")
        print("Compte ralenti affiché :", page.locator("#slowed").inner_text())

        page.evaluate("navigator.serviceWorker.ready.then(() => true)")
        page.reload()
        assert page.evaluate("Boolean(navigator.serviceWorker.controller)"), "service worker not in control"
        manifest = page.evaluate("fetch('manifest.webmanifest').then(r => r.json())")
        assert manifest["display"] == "standalone" and manifest["icons"], manifest
        print("Service worker actif, manifeste installable.")

        # Remembered token, and the page still opens without network.
        expect(page.locator("#status")).to_have_text("Ralenti")
        assert not errors, errors
        if os.environ.get("NKC_PWA_SCREENSHOT"):
            page.set_viewport_size({"width": 412, "height": 915})
            page.screenshot(path=os.environ["NKC_PWA_SCREENSHOT"], full_page=True)
        context.set_offline(True)
        page.reload()
        expect(page.locator("h1")).to_have_text("NKC VPN")
        expect(page.locator("#offline")).to_be_visible()
        print("Hors ligne : la page s’ouvre et affiche « Pas de connexion Internet ».")
        context.set_offline(False)
        browser.close()
    server.should_exit = True
    print("PWA OK")


if __name__ == "__main__":
    main()
