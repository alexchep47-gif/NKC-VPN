"""Integration tests for the NKC VPN API using fake Xray and shaping adapters."""
import tempfile
import unittest
from dataclasses import replace
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

from server.api import (
    ConfigurationError,
    Settings,
    _reapply_shaping,
    _sync_usage,
    connect_database,
    create_app,
    hash_password,
)

TOKEN = "NKC-ABCD-EFGH-IJKL-MNOP-QRST-UVWX"
ADMIN_PASSWORD = "a-very-long-test-password"


class FakeXray:
    def __init__(self):
        self.users = {}
        self.outbounds = set()
        self.rules = set()
        self.counters = {}
        self.calls = []
        self.fail_on = None

    def _record(self, name):
        self.calls.append(name)
        if self.fail_on == name:
            raise RuntimeError("simulated Xray command failure")

    def add_user(self, uuid, email):
        self._record("add_user")
        self.users[email] = uuid

    def remove_user(self, email):
        self._record("remove_user")
        self.users.pop(email, None)

    def add_outbound(self, tag, mark):
        self._record("add_outbound")
        self.outbounds.add(tag)

    def remove_outbound(self, tag):
        self._record("remove_outbound")
        self.outbounds.discard(tag)

    def add_routing_rule(self, rule_tag, email, outbound_tag):
        self._record("add_routing_rule")
        self.rules.add(rule_tag)

    def remove_routing_rule(self, rule_tag):
        self._record("remove_routing_rule")
        self.rules.discard(rule_tag)

    def list_users(self):
        return set(self.users)

    def query_stats(self, pattern):
        self._record("query_stats")
        return dict(self.counters)


class FakeShaper:
    def __init__(self):
        self.rates = {}
        self.removed = []
        self.calls = []

    def apply(self, mark, rate):
        self.calls.append("apply")
        self.rates[mark] = rate

    def remove(self, mark):
        self.calls.append("remove")
        self.rates.pop(mark, None)
        self.removed.append(mark)


class SettingsDefaultsTests(unittest.TestCase):
    def test_xray_defaults_match_server_configuration(self):
        with tempfile.TemporaryDirectory() as data_dir, patch.dict(
            "os.environ", {"NKC_DATA_DIR": data_dir}, clear=True
        ):
            settings = Settings.from_env()

        self.assertEqual(settings.xray_api_address, "127.0.0.1:62789")
        self.assertEqual(settings.xray_inbound_tag, "in-443-tcp")

    def test_xray_settings_can_be_overridden_from_environment(self):
        with tempfile.TemporaryDirectory() as data_dir, patch.dict(
            "os.environ",
            {
                "NKC_DATA_DIR": data_dir,
                "NKC_XRAY_API_ADDRESS": "127.0.0.1:12345",
                "NKC_XRAY_INBOUND_TAG": "custom-inbound",
            },
            clear=True,
        ):
            settings = Settings.from_env()

        self.assertEqual(settings.xray_api_address, "127.0.0.1:12345")
        self.assertEqual(settings.xray_inbound_tag, "custom-inbound")
        self.assertFalse(settings.ws_enabled)
        self.assertEqual(settings.ws_routes(), [])

    def test_websocket_routes_come_from_environment(self):
        with tempfile.TemporaryDirectory() as data_dir, patch.dict(
            "os.environ",
            {
                "NKC_DATA_DIR": data_dir,
                "NKC_WS_INBOUND_TAG": "nkc-ws",
                "NKC_WS_HOST": "ws.example.invalid",
                "NKC_WS_PATH": "/abc123",
            },
            clear=True,
        ):
            settings = Settings.from_env()
        self.assertTrue(settings.ws_enabled)
        self.assertEqual(settings.ws_ports, (("orange", 80), ("mtn", 443)))
        routes = settings.ws_routes()
        self.assertEqual([(r["id"], r["label"], r["serverPort"]) for r in routes],
                         [("orange", "Orange", 80), ("mtn", "MTN", 443)])
        for route in routes:
            self.assertEqual(route["transport"], "ws")
            self.assertEqual(route["security"], "tls")
            self.assertEqual(route["serverName"], "ws.example.invalid")
            self.assertEqual(route["path"], "/abc123")
            self.assertEqual(route["flow"], "")

    def test_invalid_websocket_settings_are_refused(self):
        for env in ({"NKC_WS_PATH": "no-slash"}, {"NKC_WS_PORTS": "orange:99999"},
                    {"NKC_WS_PORTS": "orange"}, {"NKC_WS_PORTS": "a:80,a:443"}):
            with self.subTest(env=env), tempfile.TemporaryDirectory() as data_dir, patch.dict(
                "os.environ", {"NKC_DATA_DIR": data_dir, **env}, clear=True
            ), self.assertRaises(ConfigurationError):
                Settings.from_env()


class ApiIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        self.settings = Settings(
            data_dir=root,
            database_path=root / "nkc.sqlite3",
            server_host="vpn.example.invalid",
            server_port=443,
            server_name="www.example.invalid",
            reality_public_key="test-public-key",
            reality_short_id="abcd1234",
            admin_user="admin",
            admin_password_hash=hash_password(ADMIN_PASSWORD),
            jwt_secret="test-jwt-secret-that-is-longer-than-32-bytes",
            quota_sync_seconds=60,
            uplink_interface="ens3",
        )
        self.xray = FakeXray()
        self.shaper = FakeShaper()
        self.app = create_app(
            self.settings,
            xray_controller=self.xray,
            traffic_shaper=self.shaper,
            run_usage_worker=False,
        )
        self.client = TestClient(self.app)
        self.client.__enter__()
        response = self.client.post(
            "/admin/login",
            json={"username": "admin", "password": ADMIN_PASSWORD},
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.admin_headers = {"Authorization": f"Bearer {response.json()['accessToken']}"}

    def tearDown(self):
        self.client.__exit__(None, None, None)
        self.temp.cleanup()

    def create_client_session(self, device_id="device-id-00000001", token=TOKEN):
        response = self.client.post(
            "/v1/session", json={"token": token, "deviceId": device_id}
        )
        self.assertEqual(response.status_code, 200, response.text)
        return {"Authorization": f"Bearer {response.json()['accessToken']}"}

    def activate(self, token=TOKEN, quota_gb=1.0, rate=10):
        response = self.client.post(
            "/admin/activate",
            headers=self.admin_headers,
            json={
                "token": token,
                "planName": "Mensuel",
                "totalGb": quota_gb,
                "days": 30,
                "bandwidthMbps": rate,
            },
        )
        self.assertEqual(response.status_code, 200, response.text)
        return response.json()["token"]

    def test_one_account_is_bound_to_one_device(self):
        first = self.create_client_session()
        with connect_database(self.settings.database_path) as connection:
            rows = connection.execute(
                "SELECT token_digest, token_fingerprint FROM tokens WHERE token_fingerprint=?",
                ("NKC-ABC…UVWX",),
            ).fetchall()
        self.assertEqual(len(rows), 1)
        self.assertTrue(rows[0]["token_digest"])
        same_device = self.client.post(
            "/v1/session", json={"token": TOKEN, "deviceId": "device-id-00000001"}
        )
        self.assertEqual(same_device.status_code, 200)
        self.assertIn("Bearer", first["Authorization"])
        other_device = self.client.post(
            "/v1/session", json={"token": TOKEN, "deviceId": "device-id-00000002"}
        )
        self.assertEqual(other_device.status_code, 409)

    def test_admin_activation_and_sync_frequency(self):
        self.create_client_session()
        activated = self.activate(quota_gb=5, rate=20)
        self.assertEqual(activated["status"], "active")
        get_response = self.client.get("/admin/settings", headers=self.admin_headers)
        self.assertEqual(get_response.json()["quotaSyncSeconds"], 60)
        update_response = self.client.put(
            "/admin/settings",
            headers=self.admin_headers,
            json={"quotaSyncSeconds": 25},
        )
        self.assertEqual(update_response.status_code, 200, update_response.text)
        self.assertEqual(
            self.client.get("/admin/settings", headers=self.admin_headers).json()["quotaSyncSeconds"],
            25,
        )
        invalid = self.client.put(
            "/admin/settings",
            headers=self.admin_headers,
            json={"quotaSyncSeconds": 9},
        )
        self.assertEqual(invalid.status_code, 422)

    def test_usage_is_counted_and_quota_exhaustion_deprovisions_user(self):
        client_headers = self.create_client_session()
        self.activate(quota_gb=0.00001, rate=5)
        profile = self.client.post("/v1/profile", headers=client_headers)
        self.assertEqual(profile.status_code, 200, profile.text)
        with connect_database(self.settings.database_path) as connection:
            row = connection.execute("SELECT * FROM tokens").fetchone()
        email = row["xray_email"]
        mark = row["xray_mark"]
        prefix = f"user>>>{email}>>>traffic>>>"
        self.xray.counters = {prefix + "uplink": 6000, prefix + "downlink": 6000}
        _sync_usage(self.settings, self.settings.database_path, self.xray, self.shaper)
        entitlement = self.client.get("/v1/me", headers=client_headers).json()["entitlement"]
        self.assertEqual(entitlement["status"], "quota_exhausted")
        self.assertGreaterEqual(entitlement["usedGb"], 0.00001)
        with connect_database(self.settings.database_path) as connection:
            saved = connection.execute("SELECT * FROM tokens").fetchone()
        self.assertEqual(saved["xray_active"], 0)
        self.assertNotIn(email, self.xray.users)
        self.assertIn(mark, self.shaper.removed)

    def test_profile_offers_websocket_routes_with_the_same_account(self):
        self.client.__exit__(None, None, None)
        settings = replace(self.settings, ws_inbound_tag="nkc-ws", ws_host="ws.example.invalid",
                           ws_path="/p4th", ws_ports=(("orange", 80), ("mtn", 443)))
        self.client = TestClient(create_app(settings, xray_controller=self.xray,
                                            traffic_shaper=self.shaper, run_usage_worker=False))
        self.client.__enter__()
        login = self.client.post("/admin/login", json={"username": "admin", "password": ADMIN_PASSWORD})
        self.admin_headers = {"Authorization": f"Bearer {login.json()['accessToken']}"}
        client_headers = self.create_client_session()
        self.activate()
        response = self.client.post("/v1/profile", headers=client_headers)
        self.assertEqual(response.status_code, 200, response.text)
        profile = response.json()["profile"]
        self.assertEqual(profile["security"], "reality")
        routes = {route["id"]: route for route in profile["routes"]}
        self.assertEqual(routes["orange"]["serverPort"], 80)
        self.assertEqual(routes["mtn"]["serverPort"], 443)
        self.assertEqual(routes["orange"]["uuid"], profile["uuid"])
        self.assertEqual(routes["mtn"]["path"], "/p4th")
        self.assertEqual(self.client.get("/health").json()["routes"], ["orange", "mtn"])

    def test_profile_without_websocket_has_no_routes(self):
        client_headers = self.create_client_session()
        self.activate()
        profile = self.client.post("/v1/profile", headers=client_headers).json()["profile"]
        self.assertEqual(profile["routes"], [])

    def _exhaust(self, client_headers):
        with connect_database(self.settings.database_path) as connection:
            row = connection.execute("SELECT * FROM tokens").fetchone()
        prefix = f"user>>>{row['xray_email']}>>>traffic>>>"
        self.xray.counters = {prefix + "uplink": 6000, prefix + "downlink": 6000}
        _sync_usage(self.settings, self.settings.database_path, self.xray, self.shaper)
        return row

    def test_throttle_policy_keeps_the_account_connected_at_low_speed(self):
        client_headers = self.create_client_session()
        self.activate(quota_gb=0.00001, rate=10)
        token_id = self.client.get("/admin/tokens", headers=self.admin_headers).json()["items"][0]["id"]
        chosen = self.client.put(
            f"/admin/tokens/{token_id}/quota-policy", headers=self.admin_headers, json={"quotaPolicy": "throttle"}
        )
        self.assertEqual(chosen.status_code, 200, chosen.text)
        self.assertEqual(chosen.json()["token"]["quotaPolicy"], "throttle")
        self.assertEqual(self.client.post("/v1/profile", headers=client_headers).status_code, 200)
        row = self._exhaust(client_headers)
        mark, email = row["xray_mark"], row["xray_email"]
        entitlement = self.client.get("/v1/me", headers=client_headers).json()["entitlement"]
        self.assertEqual(entitlement["status"], "throttled")
        self.assertTrue(entitlement["ok"])
        self.assertEqual(entitlement["remainingGb"], 0)
        self.assertEqual(entitlement["currentMbps"], 1.0)
        # Still in Xray, now limited to 1 Mbit/s instead of 10.
        self.assertIn(email, self.xray.users)
        self.assertEqual(self.shaper.rates[mark], 1.0)
        reconnect = self.client.post("/v1/profile", headers=client_headers)
        self.assertEqual(reconnect.status_code, 200, reconnect.text)
        self.assertEqual(self.shaper.rates[mark], 1.0)
        # A restart of the API must not give the full speed back.
        self.shaper.rates.clear()
        _reapply_shaping(self.settings, self.settings.database_path, self.shaper)
        self.assertEqual(self.shaper.rates[mark], 1.0)
        # Changing the plan's speed keeps the slow-down while the quota is used up.
        self.client.put(f"/admin/tokens/{token_id}/bandwidth", headers=self.admin_headers, json={"bandwidthMbps": 20})
        self.assertEqual(self.shaper.rates[mark], 1.0)
        # Back to "cut off": the account leaves Xray at once.
        cut = self.client.put(
            f"/admin/tokens/{token_id}/quota-policy", headers=self.admin_headers, json={"quotaPolicy": "suspend"}
        )
        self.assertEqual(cut.json()["token"]["status"], "quota_exhausted")
        self.assertNotIn(email, self.xray.users)
        self.assertEqual(self.client.post("/v1/profile", headers=client_headers).status_code, 403)
        # Renewal restores the plan's own speed.
        self.activate(quota_gb=5, rate=20)
        self.assertEqual(self.client.post("/v1/profile", headers=client_headers).status_code, 200)
        self.assertEqual(self.shaper.rates[mark], 20)

    def test_quota_policy_is_validated_and_admin_only(self):
        self.create_client_session()
        self.activate(quota_gb=1, rate=10)
        token_id = self.client.get("/admin/tokens", headers=self.admin_headers).json()["items"][0]["id"]
        self.assertEqual(self.client.get("/admin/tokens", headers=self.admin_headers).json()["items"][0]["quotaPolicy"], "suspend")
        self.assertEqual(self.client.put(f"/admin/tokens/{token_id}/quota-policy", headers=self.admin_headers,
                                         json={"quotaPolicy": "free"}).status_code, 400)
        self.assertEqual(self.client.put(f"/admin/tokens/{token_id}/quota-policy",
                                         json={"quotaPolicy": "throttle"}).status_code, 401)
        self.assertEqual(self.client.put("/admin/tokens/9999/quota-policy", headers=self.admin_headers,
                                         json={"quotaPolicy": "throttle"}).status_code, 404)

    def test_profile_provisions_in_dependency_order_and_rolls_back_in_reverse(self):
        headers = self.create_client_session()
        self.activate(quota_gb=2, rate=10)
        self.xray.fail_on = "add_user"

        response = self.client.post("/v1/profile", headers=headers)

        self.assertEqual(response.status_code, 503)
        self.assertEqual(response.json()["detail"], "Provisionnement Xray indisponible")
        cleanup = ["remove_user", "remove_routing_rule", "remove_outbound"]
        self.assertEqual(self.xray.calls, [
            *cleanup, "add_outbound", "add_routing_rule", "add_user", *cleanup,
        ])
        self.assertEqual(self.shaper.calls, ["apply", "remove"])
        self.assertFalse(self.xray.outbounds)
        self.assertFalse(self.xray.rules)
        with connect_database(self.settings.database_path) as connection:
            row = connection.execute("SELECT xray_active FROM tokens").fetchone()
        self.assertEqual(row["xray_active"], 0)

    def test_admin_changes_bandwidth_without_touching_quota(self):
        headers = self.create_client_session()
        self.activate(quota_gb=2, rate=10)
        self.assertEqual(self.client.post("/v1/profile", headers=headers).status_code, 200)
        with connect_database(self.settings.database_path) as connection:
            connection.execute("UPDATE tokens SET used_gb=0.5")
            row = connection.execute("SELECT * FROM tokens").fetchone()
        token_id, mark = row["id"], row["xray_mark"]
        response = self.client.put(
            f"/admin/tokens/{token_id}/bandwidth", headers=self.admin_headers, json={"bandwidthMbps": 2}
        )
        self.assertEqual(response.status_code, 200, response.text)
        self.assertTrue(response.json()["applied"])
        self.assertEqual(self.shaper.rates[mark], 2)
        entitlement = self.client.get("/v1/me", headers=headers).json()["entitlement"]
        self.assertEqual(entitlement["bandwidthMbps"], 2)
        self.assertAlmostEqual(entitlement["usedGb"], 0.5)
        self.assertEqual(entitlement["status"], "active")
        self.assertEqual(
            self.client.put(f"/admin/tokens/{token_id}/bandwidth", headers=self.admin_headers,
                            json={"bandwidthMbps": 3}).status_code, 400)
        self.assertEqual(
            self.client.put(f"/admin/tokens/{token_id}/bandwidth", json={"bandwidthMbps": 5}).status_code, 401)
        self.assertEqual(
            self.client.put("/admin/tokens/9999/bandwidth", headers=self.admin_headers,
                            json={"bandwidthMbps": 5}).status_code, 404)

    def test_startup_sets_the_speed_limit_of_every_active_account_again(self):
        headers = self.create_client_session()
        self.activate(quota_gb=2, rate=20)
        self.assertEqual(self.client.post("/v1/profile", headers=headers).status_code, 200)
        self.shaper.rates.clear()
        _reapply_shaping(self.settings, self.settings.database_path, self.shaper)
        self.assertEqual(list(self.shaper.rates.values()), [20])

    def test_revoke_unrevoke_and_admin_device_reset(self):
        old_headers = self.create_client_session()
        self.activate(quota_gb=2, rate=10)
        profile = self.client.post("/v1/profile", headers=old_headers)
        self.assertEqual(profile.status_code, 200)
        token_id = self.client.get("/admin/tokens", headers=self.admin_headers).json()["items"][0]["id"]
        revoked = self.client.post(f"/admin/tokens/{token_id}/revoke", headers=self.admin_headers)
        self.assertEqual(revoked.status_code, 200, revoked.text)
        self.assertEqual(revoked.json()["token"]["status"], "revoked")
        restored = self.client.post(f"/admin/tokens/{token_id}/unrevoke", headers=self.admin_headers)
        self.assertEqual(restored.json()["token"]["status"], "active")
        reset = self.client.post(f"/admin/tokens/{token_id}/reset-device", headers=self.admin_headers)
        self.assertEqual(reset.status_code, 200, reset.text)
        self.assertTrue(reset.json()["deviceReset"])
        self.assertEqual(self.client.get("/v1/me", headers=old_headers).status_code, 401)
        new_headers = self.create_client_session(device_id="device-id-00000002")
        self.assertEqual(self.client.get("/v1/me", headers=new_headers).status_code, 200)

    def test_status_shows_the_plan_without_binding_a_device(self):
        self.assertEqual(self.client.post("/v1/status", json={"token": TOKEN}).status_code, 404)
        headers = self.create_client_session()
        self.activate(quota_gb=5, rate=10)
        response = self.client.post("/v1/status", json={"token": TOKEN.lower()})
        self.assertEqual(response.status_code, 200, response.text)
        entitlement = response.json()["entitlement"]
        self.assertEqual(entitlement["status"], "active")
        self.assertEqual(entitlement["totalGb"], 5)
        # Reading the plan from the web leaves the phone's session and binding alone.
        self.assertEqual(self.client.get("/v1/me", headers=headers).status_code, 200)
        other = self.client.post("/v1/session", json={"token": TOKEN, "deviceId": "device-id-00000002"})
        self.assertEqual(other.status_code, 409)
        self.assertEqual(self.client.post("/v1/status", json={"token": "NKC-12"}).status_code, 400)

    def test_web_app_is_served_installable_with_its_plans(self):
        page = self.client.get("/app/")
        self.assertEqual(page.status_code, 200)
        self.assertIn('rel="manifest"', page.text)
        self.assertIn("default-src 'self'", page.headers["content-security-policy"])
        self.assertEqual(page.headers["cache-control"], "no-cache")
        redirect = self.client.get("/app", follow_redirects=False)
        self.assertEqual(redirect.status_code, 308)
        self.assertEqual(redirect.headers["location"], "/app/")
        manifest = self.client.get("/app/manifest.webmanifest")
        self.assertEqual(manifest.headers["content-type"].split(";")[0], "application/manifest+json")
        data = manifest.json()
        self.assertEqual(data["start_url"], "/app/")
        for icon in data["icons"]:
            self.assertEqual(self.client.get("/app/" + icon["src"]).status_code, 200, icon["src"])
        worker = self.client.get("/app/sw.js")
        self.assertEqual(worker.status_code, 200)
        self.assertEqual(worker.headers["cache-control"], "no-cache")
        plans = self.client.get("/v1/plans").json()["plans"]
        self.assertTrue(any(plan["price_fcfa"] > 0 for plan in plans))

    def test_admin_routes_reject_missing_authorization(self):
        self.assertEqual(self.client.get("/admin/tokens").status_code, 401)
        self.assertEqual(self.client.get("/admin/stats").status_code, 401)

    def test_second_admin_has_independent_credentials_and_same_role(self):
        settings = replace(
            self.settings,
            admin_user_2="admin-two",
            admin_password_hash_2=hash_password("another-long-test-password"),
        )
        app = create_app(
            settings,
            xray_controller=self.xray,
            traffic_shaper=self.shaper,
            run_usage_worker=False,
        )
        with TestClient(app) as client:
            response = client.post(
                "/admin/login",
                json={"username": "admin-two", "password": "another-long-test-password"},
            )
            self.assertEqual(response.status_code, 200, response.text)
            headers = {"Authorization": f"Bearer {response.json()['accessToken']}"}
            self.assertEqual(client.get("/admin/stats", headers=headers).status_code, 200)

    def test_referral_apply_validate_stats_and_history(self):
        referrer_headers = self.create_client_session(
            device_id="referrer-device-0001", token=TOKEN
        )
        referrer = self.client.get("/v1/me", headers=referrer_headers).json()["entitlement"]
        self.activate(token=TOKEN, quota_gb=5, rate=10)

        referred_token = "NKC-ZZZZ-YYYY-XXXX-WWWW-VVVV-UUUU"
        referred_headers = self.create_client_session(
            device_id="referred-device-0001", token=referred_token
        )
        applied = self.client.post(
            "/api/referral/apply",
            headers=referred_headers,
            json={"code": referrer["referralCode"]},
        )
        self.assertEqual(applied.status_code, 200, applied.text)
        self.activate(token=referred_token, quota_gb=5, rate=10)
        profile = self.client.post("/v1/profile", headers=referred_headers)
        self.assertEqual(profile.status_code, 200, profile.text)
        validated = self.client.post("/api/referral/validate", headers=referred_headers)
        self.assertEqual(validated.status_code, 200, validated.text)
        self.assertTrue(validated.json()["rewarded"])

        stats = self.client.get("/api/referral/stats", headers=referrer_headers)
        self.assertEqual(stats.status_code, 200, stats.text)
        self.assertEqual(stats.json()["total"], 1)
        self.assertEqual(stats.json()["active"], 1)
        history = self.client.get("/api/referral/history", headers=referrer_headers)
        self.assertEqual(history.status_code, 200, history.text)
        self.assertEqual(history.json()["items"][0]["status"], "rewarded")


if __name__ == "__main__":
    unittest.main()
