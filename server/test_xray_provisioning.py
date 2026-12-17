"""End-to-end provisioning tests: real API, real controller, real subprocess.

Only the Xray binary is replaced, by server/fake_xray.py which applies the same
validation rules as Xray-core.
"""
import json
import os
import stat
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from fastapi.testclient import TestClient

from server.api import (
    LOGIN_MAX_FAILURES,
    Settings,
    _sync_usage,
    connect_database,
    create_app,
    hash_password,
    initialize_database,
)
from server.xray_control import XrayCommandError, XrayController

TOKEN = "NKC-ABCD-EFGH-IJKL-MNOP-QRST-UVWX"
ADMIN_PASSWORD = "a-very-long-test-password"
ADMIN_HASH = hash_password(ADMIN_PASSWORD)
FLOW = "xtls-rprx-vision"


class BrokenShaper:
    """A VPS whose root qdisc was never created: every tc command fails."""

    def apply(self, mark, rate):
        raise RuntimeError("tc: parent class not found")

    def remove(self, mark):
        raise RuntimeError("tc: parent class not found")


class ProvisioningTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.state = self.root / "xray-state.json"
        environment = patch.dict(os.environ, {"FAKE_XRAY_STATE": str(self.state)})
        environment.start()
        self.addCleanup(environment.stop)
        fake = Path(__file__).with_name("fake_xray.py")
        self.executable = self.root / "xray"
        self.executable.write_text(fake.read_text())
        self.executable.chmod(self.executable.stat().st_mode | stat.S_IXUSR)
        self.controller = self.make_controller()

    def make_controller(self, tag="in-443-tcp"):
        return XrayController(str(self.executable), "127.0.0.1:62789", tag, flow=FLOW)

    def xray(self):
        return json.loads(self.state.read_text())

    def make_settings(self, **changes):
        values = {
            "data_dir": self.root,
            "database_path": self.root / "nkc.sqlite3",
            "server_host": "vpn.example.invalid",
            "server_name": "www.example.invalid",
            "reality_public_key": "test-public-key",
            "reality_short_id": "abcd1234",
            "admin_user": "admin",
            "admin_password_hash": ADMIN_HASH,
            "jwt_secret": "test-jwt-secret-that-is-longer-than-32-bytes",
            **changes,
        }
        return Settings(**values)

    def start(self, shaper=None, **changes):
        self.settings = self.make_settings(**changes)
        app = create_app(
            self.settings, xray_controller=self.controller,
            traffic_shaper=shaper, run_usage_worker=False,
        )
        client = TestClient(app)
        client.__enter__()
        self.addCleanup(client.__exit__, None, None, None)
        return client

    def subscribe(self, client, token=TOKEN, device="device-id-00000001"):
        session = client.post("/v1/session", json={"token": token, "deviceId": device})
        self.assertEqual(session.status_code, 200, session.text)
        login = client.post("/admin/login", json={"username": "admin", "password": ADMIN_PASSWORD})
        activated = client.post(
            "/admin/activate",
            headers={"Authorization": f"Bearer {login.json()['accessToken']}"},
            json={"token": token, "planName": "Mensuel", "totalGb": 5, "days": 30, "bandwidthMbps": 10},
        )
        self.assertEqual(activated.status_code, 200, activated.text)
        return {"Authorization": f"Bearer {session.json()['accessToken']}"}

    def sync(self, shaper=None):
        _sync_usage(self.settings, self.settings.database_path, self.controller, shaper)

    # --- controller -------------------------------------------------------

    def test_added_user_really_exists_with_the_flow_sent_to_the_app(self):
        self.controller.add_user("11111111-1111-4111-8111-111111111111", "nkc_a")
        self.assertEqual(self.xray()["users"]["nkc_a"]["flow"], FLOW)
        self.assertEqual(self.controller.list_users(), {"nkc_a"})

    def test_exit_code_zero_without_any_added_user_is_a_failure(self):
        wrong_tag = self.make_controller(tag="nkc-vless-in")
        with self.assertLogs("server.xray_control", level="ERROR"):
            with self.assertRaises(XrayCommandError) as caught:
                wrong_tag.add_user("11111111-1111-4111-8111-111111111111", "nkc_a")
        self.assertIn("handler not found", str(caught.exception))
        self.assertNotIn("11111111-1111", str(caught.exception))

    def test_removing_an_unknown_user_is_already_done(self):
        self.controller.remove_user("nkc_absent")

    # --- API --------------------------------------------------------------

    def test_profile_matches_the_account_created_in_xray(self):
        client = self.start()
        headers = self.subscribe(client)
        profile = client.post("/v1/profile", headers=headers)
        self.assertEqual(profile.status_code, 200, profile.text)
        (account,) = self.xray()["users"].values()
        self.assertEqual(account["id"], profile.json()["profile"]["uuid"])
        self.assertEqual(account["flow"], profile.json()["profile"]["flow"])

    def test_account_is_restored_after_an_xray_restart(self):
        client = self.start()
        headers = self.subscribe(client)
        client.post("/v1/profile", headers=headers)
        with self.subTest("by the worker"):
            self.state.unlink()
            self.sync()
            self.assertEqual(len(self.xray()["users"]), 1)
        with self.subTest("by the next connection"):
            self.state.unlink()
            self.assertEqual(client.post("/v1/profile", headers=headers).status_code, 200)
            self.assertEqual(len(self.xray()["users"]), 1)

    def test_reconnecting_twice_is_harmless(self):
        client = self.start()
        headers = self.subscribe(client)
        for _ in range(3):
            self.assertEqual(client.post("/v1/profile", headers=headers).status_code, 200)
        self.assertEqual(len(self.xray()["users"]), 1)

    def test_missing_speed_limit_does_not_block_a_paying_customer(self):
        client = self.start(shaper=BrokenShaper())
        headers = self.subscribe(client)
        with self.assertLogs("server.api", level="WARNING"):
            profile = client.post("/v1/profile", headers=headers)
        self.assertEqual(profile.status_code, 200, profile.text)
        self.assertFalse(profile.json()["bandwidthLimited"])

    def test_missing_speed_limit_blocks_when_required(self):
        client = self.start(shaper=BrokenShaper(), require_shaping=True)
        headers = self.subscribe(client)
        with self.assertLogs("server.api", level="ERROR"):
            profile = client.post("/v1/profile", headers=headers)
        self.assertEqual(profile.status_code, 503)
        self.assertEqual(self.xray()["users"], {})
        self.assertEqual(self.xray()["outbounds"], {})

    def test_expired_account_is_cut_off_even_without_counters(self):
        client = self.start()
        headers = self.subscribe(client)
        client.post("/v1/profile", headers=headers)
        with connect_database(self.settings.database_path) as connection:
            connection.execute("UPDATE tokens SET expires_at='2020-01-01T00:00:00+00:00'")
        with patch.object(self.controller, "query_stats", side_effect=XrayCommandError("statsquery", "x")):
            with self.assertLogs("server.api", level="WARNING"):
                self.sync()
        self.assertEqual(self.xray()["users"], {})

    def test_traffic_is_counted_across_an_xray_restart(self):
        client = self.start()
        headers = self.subscribe(client)
        client.post("/v1/profile", headers=headers)
        (email,) = self.xray()["users"]
        for uplink in (1_000_000_000, 500_000_000):  # the second value follows a restart
            state = self.xray()
            state["stats"] = {f"user>>>{email}>>>traffic>>>uplink": uplink}
            self.state.write_text(json.dumps(state))
            self.sync()
        used = client.get("/v1/me", headers=headers).json()["entitlement"]["usedGb"]
        self.assertAlmostEqual(used, 1.5)

    def test_admin_login_is_locked_after_repeated_failures(self):
        client = self.start()
        wrong = {"username": "admin", "password": "wrong"}
        with self.assertLogs("server.api", level="WARNING"):
            for _ in range(LOGIN_MAX_FAILURES):
                self.assertEqual(client.post("/admin/login", json=wrong).status_code, 401)
        right = {"username": "admin", "password": ADMIN_PASSWORD}
        self.assertEqual(client.post("/admin/login", json=right).status_code, 429)

    def test_client_session_cannot_reach_admin_routes(self):
        client = self.start()
        headers = self.subscribe(client)
        self.assertEqual(client.get("/admin/tokens", headers=headers).status_code, 401)

    def test_a_sponsor_can_refer_several_people(self):
        client = self.start()
        sponsor = self.subscribe(client)
        code = client.get("/v1/me", headers=sponsor).json()["entitlement"]["referralCode"]
        for index, letter in enumerate("AB"):
            token = "NKC-" + "-".join([letter * 4] * 6)
            friend = self.subscribe(client, token=token, device=f"friend-device-000{index}")
            applied = client.post("/api/referral/apply", headers=friend, json={"code": code})
            self.assertEqual(applied.status_code, 200, applied.text)
        stats = client.get("/api/referral/stats", headers=sponsor).json()
        self.assertEqual(stats["total"], 2)
        self.assertNotIn("panel", stats["link"])

    def test_existing_referrals_survive_the_migration(self):
        database = self.root / "old.sqlite3"
        initialize_database(database)
        with connect_database(database) as connection:
            connection.execute("DROP TABLE referrals")
            connection.execute(
                """CREATE TABLE referrals (id INTEGER PRIMARY KEY AUTOINCREMENT,
                referrer_id INTEGER NOT NULL, referred_id INTEGER NOT NULL UNIQUE, code TEXT NOT NULL,
                device_id TEXT NOT NULL, ip_address TEXT, status TEXT NOT NULL DEFAULT 'pending',
                created_at TEXT NOT NULL, validated_at TEXT, rewarded_at TEXT,
                FOREIGN KEY(referrer_id) REFERENCES tokens(id) ON DELETE CASCADE,
                FOREIGN KEY(referred_id) REFERENCES tokens(id) ON DELETE CASCADE,
                UNIQUE(referrer_id, code))"""
            )
            for digest in ("a", "b"):
                connection.execute(
                    "INSERT INTO tokens(token_digest, token_fingerprint, created_at) VALUES(?, ?, 'now')",
                    (digest, digest),
                )
            connection.execute(
                "INSERT INTO referrals(referrer_id, referred_id, code, device_id, created_at) VALUES(1, 2, 'C', 'D', 'now')"
            )
        for _ in range(2):  # running it again must change nothing
            initialize_database(database)
        with connect_database(database) as connection:
            self.assertEqual(connection.execute("SELECT COUNT(*) FROM referrals").fetchone()[0], 1)
            schema = connection.execute("SELECT sql FROM sqlite_master WHERE name='referrals'").fetchone()[0]
        self.assertNotIn("UNIQUE(referrer_id, code)", schema)


if __name__ == "__main__":
    unittest.main()
