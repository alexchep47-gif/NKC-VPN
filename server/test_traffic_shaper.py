"""Mock-only tests for Linux per-user traffic shaping."""
import unittest
from types import SimpleNamespace

from server.traffic_shaper import LinuxTrafficShaper, TrafficShaperError


class FakeRunner:
    def __init__(self, returncode=0, stderr=""):
        self.returncode = returncode
        self.stderr = stderr
        self.calls = []

    def __call__(self, argv, **kwargs):
        self.calls.append((list(argv), kwargs))
        return SimpleNamespace(returncode=self.returncode, stderr=self.stderr)


class LinuxTrafficShaperTests(unittest.TestCase):
    def setUp(self):
        self.runner = FakeRunner()
        self.shaper = LinuxTrafficShaper("ens3", "ifb-nkc", runner=self.runner)

    def test_apply_creates_ipv4_ipv6_filters_and_classes_on_both_links(self):
        self.shaper.apply(42, 10)
        self.assertEqual(len(self.runner.calls), 6)
        argv = [call[0] for call in self.runner.calls]
        self.assertEqual(argv[0][:3], ["tc", "class", "replace"])
        self.assertIn("classid", argv[0])
        self.assertIn("1:3a", argv[0])  # 0x10 + 42, in hex as tc reads it
        self.assertIn("2:3a", argv[3])
        self.assertTrue(all(a[a.index("handle") + 1] == "0x2a" for a in argv if "filter" in a))
        self.assertTrue(all(a[a.index("flowid") + 1] in {"1:3a", "2:3a"} for a in argv if "filter" in a))
        self.assertIn("10mbit", argv[0])
        self.assertIn("ifb-nkc", argv[3])
        self.assertEqual(
            [a[a.index("protocol") + 1] for a in argv if "filter" in a],
            ["ip", "ipv6", "ip", "ipv6"],
        )
        for _, kwargs in self.runner.calls:
            self.assertFalse(kwargs["shell"])
            self.assertFalse(kwargs["check"])
            self.assertTrue(kwargs["capture_output"])

    def test_remove_deletes_both_protocol_filters_and_classes(self):
        self.shaper.remove(42)
        self.assertEqual(len(self.runner.calls), 6)
        self.assertTrue(all(call[0][1] in {"filter", "class"} for call in self.runner.calls))
        self.assertTrue(all(any(value in {"0x2a", "1:3a", "2:3a"} for value in call[0]) for call in self.runner.calls))

    def test_remove_treats_missing_resources_as_success(self):
        self.runner.returncode = 2
        self.runner.stderr = "RTNETLINK answers: No such file or directory"
        with self.assertLogs("server.traffic_shaper", level="INFO") as captured:
            self.shaper.remove(42)
        self.assertEqual(len(self.runner.calls), 6)
        self.assertTrue(all("resource already absent" in line for line in captured.output))

    def test_remove_does_not_hide_non_missing_errors(self):
        self.runner.returncode = 2
        self.runner.stderr = "RTNETLINK answers: Invalid argument"
        with self.assertLogs("server.traffic_shaper", level="ERROR") as captured:
            with self.assertRaises(TrafficShaperError) as caught:
                self.shaper.remove(42)
        combined = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertIn("exit status 2", combined)
        self.assertIn("Invalid argument", combined)
        self.assertEqual(len(self.runner.calls), 1)

    def test_rejects_invalid_rates_marks_and_interface_names(self):
        with self.assertRaises(ValueError):
            self.shaper.apply(42, 3)
        with self.assertRaises(ValueError):
            self.shaper.apply(65535 - 0x10, 10)
        with self.assertRaises(ValueError):
            self.shaper.apply(0, 10)
        with self.assertRaises(ValueError):
            LinuxTrafficShaper("ens3;touch /tmp/pwned", "ifb-nkc", runner=self.runner)
        self.assertEqual(self.runner.calls, [])

    def test_first_account_does_not_reuse_the_parent_or_default_class(self):
        self.shaper.apply(1, 10)
        classes = {call[0][call[0].index("classid") + 1] for call in self.runner.calls if "class" in call[0]}
        self.assertEqual(classes, {"1:11", "2:11"})

    def test_command_failure_keeps_diagnostic_but_redacts_sensitive_values(self):
        token = "NKC-ABCD-EFGH-IJKL-MNOP-QRST-UVWX"
        secret_uuid = "12345678-1234-4234-8234-123456789012"
        email = "hidden@example.invalid"
        self.runner.returncode = 2
        self.runner.stderr = f"tc error for {token} {secret_uuid} {email}: Invalid argument"
        with self.assertLogs("server.traffic_shaper", level="ERROR") as captured:
            with self.assertRaises(TrafficShaperError) as caught:
                self.shaper.apply(42, 10)
        message = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertIn("Invalid argument", message)
        for secret in (token, secret_uuid, email):
            self.assertNotIn(secret, message)


if __name__ == "__main__":
    unittest.main()
