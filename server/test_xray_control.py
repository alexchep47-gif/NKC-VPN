"""Mock-only unit tests for xray_control; never invoke an Xray binary."""
import json
import os
import unittest
from types import SimpleNamespace

from xray_control import XrayCommandError, XrayController


class FakeRunner:
    def __init__(self, returncode=0, stdout="", stderr=""):
        self.returncode = returncode
        self.stdout = stdout
        self.stderr = stderr
        self.calls = []
        self.configs = []

    def __call__(self, argv, **kwargs):
        self.calls.append((list(argv), kwargs))
        if "--config" in argv:
            path = argv[argv.index("--config") + 1]
            with open(path, encoding="utf-8") as config_file:
                self.configs.append((path, json.load(config_file)))
        return SimpleNamespace(returncode=self.returncode, stdout=self.stdout, stderr=self.stderr)


class XrayControllerTests(unittest.TestCase):
    def setUp(self):
        self.runner = FakeRunner()
        self.controller = XrayController(
            "/opt/xray", "127.0.0.1:10085", "vless-in", runner=self.runner
        )

    def assert_config_call(self, command, *, append=False):
        argv, kwargs = self.runner.calls[-1]
        self.assertEqual(argv[:3], ["/opt/xray", "api", command])
        self.assertIn("--server", argv)
        self.assertIn("127.0.0.1:10085", argv)
        self.assertEqual("--append" in argv, append)
        self.assertFalse(kwargs["shell"])
        self.assertFalse(kwargs["check"])
        self.assertTrue(kwargs["capture_output"])
        self.assertFalse(os.path.exists(self.runner.configs[-1][0]))

    def test_add_and_remove_vless_user_use_inbounds_config(self):
        secret = "12345678-secret-uuid"
        self.controller.add_user(secret, "acct-7@example.invalid")
        self.assert_config_call("adu")
        added = self.runner.configs[-1][1]
        inbound = added["inbounds"][0]
        self.assertEqual(inbound["tag"], "vless-in")
        self.assertEqual(inbound["protocol"], "vless")
        self.assertEqual(inbound["settings"]["clients"], [
            {"id": secret, "email": "acct-7@example.invalid"}
        ])
        self.controller.remove_user("acct-7@example.invalid")
        self.assert_config_call("rmu")
        self.assertEqual(self.runner.configs[-1][1]["inbounds"][0]["settings"]["clients"], [
            {"email": "acct-7@example.invalid"}
        ])

    def test_outbound_and_tagged_routing_rule_payloads(self):
        self.controller.add_outbound("nkc:acct-7", 4242)
        self.assert_config_call("ado")
        outbound = self.runner.configs[-1][1]["outbounds"][0]
        self.assertEqual(outbound["tag"], "nkc:acct-7")
        self.assertEqual(outbound["protocol"], "freedom")
        self.assertEqual(outbound["streamSettings"]["sockopt"]["mark"], 4242)

        self.controller.add_routing_rule("nkc:acct-7", "acct-7@example.invalid", "nkc:acct-7")
        self.assert_config_call("adrules", append=True)
        rule = self.runner.configs[-1][1]["routing"]["rules"][0]
        self.assertEqual(rule["ruleTag"], "nkc:acct-7")
        self.assertEqual(rule["user"], ["acct-7@example.invalid"])
        self.assertEqual(rule["outboundTag"], "nkc:acct-7")

        self.controller.remove_routing_rule("nkc:acct-7")
        self.assert_config_call("rmrules")
        self.assertEqual(self.runner.configs[-1][1]["routing"]["rules"], [
            {"ruleTag": "nkc:acct-7"}
        ])
        self.controller.remove_outbound("nkc:acct-7")
        self.assert_config_call("rmo")
        self.assertEqual(self.runner.configs[-1][1], {"outbounds": [{"tag": "nkc:acct-7"}]})

    def test_statsquery_parses_uplink_and_downlink_byte_counters(self):
        self.runner.stdout = json.dumps({"stat": [
            {"name": "user>>>acct@example.invalid>>>traffic>>>uplink", "value": 1024},
            {"name": "user>>>acct@example.invalid>>>traffic>>>downlink", "value": "2048"},
        ]})
        pattern = "user>>>acct@example.invalid>>>traffic>>>"
        self.assertEqual(self.controller.query_stats(pattern), {
            "user>>>acct@example.invalid>>>traffic>>>uplink": 1024,
            "user>>>acct@example.invalid>>>traffic>>>downlink": 2048,
        })
        argv, kwargs = self.runner.calls[-1]
        self.assertEqual(argv[2], "statsquery")
        self.assertEqual(argv[argv.index("--pattern") + 1], pattern)
        self.assertFalse(kwargs["shell"])

    def test_nonzero_exit_is_fail_closed_and_never_reveals_secret(self):
        secret = "sensitive-uuid-99331"
        self.runner.returncode = 7
        self.runner.stderr = f"failure leaked {secret}"
        with self.assertLogs("xray_control", level="ERROR") as captured:
            with self.assertRaises(XrayCommandError) as caught:
                self.controller.add_user(secret, "hidden@example.invalid")
        combined = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertNotIn(secret, combined)
        self.assertNotIn("hidden@example.invalid", combined)
        self.assertNotIn(self.runner.stderr, combined)
        self.assertIn("exit status 7", str(caught.exception))
        self.assertFalse(os.path.exists(self.runner.configs[-1][0]))

    def test_invalid_stats_json_is_sanitized(self):
        secret = "UUID-should-not-leak"
        self.runner.stdout = f"not-json {secret}"
        with self.assertLogs("xray_control", level="ERROR") as captured:
            with self.assertRaises(XrayCommandError) as caught:
                self.controller.query_stats("user>>>acct>>>traffic>>>")
        text = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertNotIn(secret, text)
        self.assertIn("invalid JSON response", text)

    def test_configs_are_temporary_and_execution_never_uses_shell(self):
        self.controller.add_outbound("nkc:acct", 1)
        path, _ = self.runner.configs[-1]
        self.assertTrue(path.endswith(".json"))
        self.assertFalse(os.path.exists(path))
        self.assertFalse(self.runner.calls[-1][1]["shell"])


if __name__ == "__main__":
    unittest.main()
