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
        if argv and argv[-1].endswith(".json") and os.path.isfile(argv[-1]):
            path = argv[-1]
            with open(path, encoding="utf-8") as config_file:
                self.configs.append((path, json.load(config_file)))
        return SimpleNamespace(returncode=self.returncode, stdout=self.stdout, stderr=self.stderr)


class XrayControllerTests(unittest.TestCase):
    def setUp(self):
        self.runner = FakeRunner()
        self.controller = XrayController(
            "/opt/xray", "127.0.0.1:62789", "in-443-tcp", runner=self.runner,
            flow="xtls-rprx-vision",
        )

    def assert_config_call(self, command, *, append=False):
        argv, kwargs = self.runner.calls[-1]
        self.assertEqual(argv[:3], ["/opt/xray", "api", command])
        self.assertIn("--server", argv)
        self.assertIn("127.0.0.1:62789", argv)
        self.assertNotIn("--config", argv)
        self.assertEqual("--append" in argv, append)
        self.assertTrue(argv[-1].endswith(".json"))
        self.assertFalse(kwargs["shell"])
        self.assertFalse(kwargs["check"])
        self.assertTrue(kwargs["capture_output"])
        self.assertFalse(os.path.exists(self.runner.configs[-1][0]))

    def test_add_and_remove_vless_user_use_official_cli_syntax(self):
        secret_uuid = "12345678-secret-uuid"
        email = "acct-7@example.invalid"
        self.runner.stdout = "Added 1 user(s) in total."
        self.controller.add_user(secret_uuid, email)
        self.assert_config_call("adu")
        added = self.runner.configs[-1][1]
        inbound = added["inbounds"][0]
        self.assertEqual(inbound["tag"], "in-443-tcp")
        self.assertEqual(inbound["protocol"], "vless")
        self.assertEqual(inbound["settings"]["clients"], [
            {"id": secret_uuid, "email": email, "flow": "xtls-rprx-vision"}
        ])
        # Xray refuses the snippet without these two, while still exiting with 0.
        self.assertEqual(inbound["port"], 443)
        self.assertEqual(inbound["settings"]["decryption"], "none")

        self.runner.stdout = "Removed 1 user(s) in total."
        self.controller.remove_user(email)
        argv, kwargs = self.runner.calls[-1]
        self.assertEqual(argv, [
            "/opt/xray", "api", "rmu", "--server", "127.0.0.1:62789",
            "--tag", "in-443-tcp", email,
        ])
        self.assertNotIn("--config", argv)
        self.assertFalse(kwargs["shell"])
        self.assertFalse(self.runner.configs[-1][0] == argv[-1])

    def test_outbound_and_routing_commands_use_json_for_adds_and_tags_for_removes(self):
        self.controller.add_outbound("nkc-out-acct", 4242)
        self.assert_config_call("ado")
        outbound = self.runner.configs[-1][1]["outbounds"][0]
        self.assertEqual(outbound["tag"], "nkc-out-acct")
        self.assertEqual(outbound["protocol"], "freedom")
        self.assertEqual(outbound["streamSettings"]["sockopt"]["mark"], 4242)

        self.controller.add_routing_rule(
            "nkc-rule-acct", "acct-7@example.invalid", "nkc-out-acct"
        )
        self.assert_config_call("adrules", append=True)
        rule = self.runner.configs[-1][1]["routing"]["rules"][0]
        self.assertEqual(rule["ruleTag"], "nkc-rule-acct")
        self.assertEqual(rule["user"], ["acct-7@example.invalid"])
        self.assertEqual(rule["outboundTag"], "nkc-out-acct")

        self.controller.remove_routing_rule("nkc-rule-acct")
        argv, _ = self.runner.calls[-1]
        self.assertEqual(argv, [
            "/opt/xray", "api", "rmrules", "--server", "127.0.0.1:62789",
            "nkc-rule-acct",
        ])
        self.assertNotIn("--config", argv)

        self.controller.remove_outbound("nkc-out-acct")
        argv, _ = self.runner.calls[-1]
        self.assertEqual(argv, [
            "/opt/xray", "api", "rmo", "--server", "127.0.0.1:62789",
            "nkc-out-acct",
        ])
        self.assertNotIn("--config", argv)

    def test_statsquery_uses_official_flags_and_parses_byte_counters(self):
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
        self.assertEqual(argv, [
            "/opt/xray", "api", "statsquery", "--server", "127.0.0.1:62789",
            "--pattern", pattern,
        ])
        self.assertFalse(kwargs["shell"])

    def test_failure_keeps_useful_diagnostic_but_redacts_secrets(self):
        secret_uuid = "sensitive-uuid-99331"
        email = "hidden@example.invalid"
        token = "NKC-ABCD-EFGH-IJKL-MNOP-QRST-UVWX"
        self.runner.returncode = 2
        self.runner.stderr = (
            f"flag provided but not defined: --config {secret_uuid} {email} {token}"
        )
        with self.assertLogs("xray_control", level="ERROR") as captured:
            with self.assertRaises(XrayCommandError) as caught:
                self.controller.add_user(secret_uuid, email)
        combined = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertIn("exit status 2", combined)
        self.assertIn("flag provided but not defined: --config", combined)
        for secret in (secret_uuid, email, token):
            self.assertNotIn(secret, combined)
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


class ScriptedRunner(FakeRunner):
    """Answers each Xray command by tag, like one live Xray with several inbounds."""

    def __init__(self, fail_tag=None):
        super().__init__()
        self.fail_tag = fail_tag
        self.users = {}

    def __call__(self, argv, **kwargs):
        super().__call__(argv, **kwargs)
        command = argv[2]
        if command == "adu":
            inbound = self.configs[-1][1]["inbounds"][0]
            tag = inbound["tag"]
            if tag == self.fail_tag:
                return SimpleNamespace(returncode=1, stdout="", stderr="inbound not found")
            for client in inbound["settings"]["clients"]:
                self.users.setdefault(tag, {})[client["email"]] = client
            return SimpleNamespace(returncode=0, stdout="Added 1 user(s) in total.", stderr="")
        tag = argv[argv.index("--tag") + 1]
        if command == "rmu":
            if self.users.get(tag, {}).pop(argv[-1], None) is None:
                return SimpleNamespace(returncode=0, stdout=f"User {argv[-1]} not found", stderr="")
            return SimpleNamespace(returncode=0, stdout="Removed 1 user(s) in total.", stderr="")
        users = [{"email": email} for email in self.users.get(tag, {})]
        return SimpleNamespace(returncode=0, stdout=json.dumps({"users": users}), stderr="")


class SeveralInboundsTests(unittest.TestCase):
    def controller(self, runner):
        return XrayController(
            "/opt/xray", "127.0.0.1:62789", "nkc-reality", runner=runner,
            flow="xtls-rprx-vision", extra_inbound_tags=("nkc-ws",),
        )

    def test_account_goes_to_every_inbound_with_vision_only_on_reality(self):
        runner = ScriptedRunner()
        xray = self.controller(runner)
        xray.add_user("uuid-1", "acct-1")
        self.assertEqual(runner.users["nkc-reality"]["acct-1"]["flow"], "xtls-rprx-vision")
        self.assertNotIn("flow", runner.users["nkc-ws"]["acct-1"])
        self.assertEqual(runner.users["nkc-ws"]["acct-1"]["id"], "uuid-1")
        self.assertEqual(xray.list_users(), {"acct-1"})
        xray.remove_user("acct-1")
        self.assertEqual(runner.users, {"nkc-reality": {}, "nkc-ws": {}})
        # Already gone everywhere: removing again is not an error.
        xray.remove_user("acct-1")

    def test_account_missing_from_one_inbound_counts_as_absent(self):
        runner = ScriptedRunner()
        xray = self.controller(runner)
        xray.add_user("uuid-1", "acct-1")
        runner.users["nkc-ws"].clear()
        self.assertEqual(xray.list_users(), set())

    def test_refusal_by_second_inbound_takes_the_account_back_from_the_first(self):
        runner = ScriptedRunner(fail_tag="nkc-ws")
        xray = self.controller(runner)
        with self.assertRaises(XrayCommandError):
            xray.add_user("uuid-1", "acct-1")
        self.assertEqual(runner.users.get("nkc-reality"), {})

    def test_inbound_tags_must_differ(self):
        with self.assertRaises(ValueError):
            XrayController("/opt/xray", "127.0.0.1:62789", "a", extra_inbound_tags=("a",))


if __name__ == "__main__":
    unittest.main()
