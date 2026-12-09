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
        self.assertIn("1:42", argv[0])
        self.assertIn("10mbit", argv[0])
        self.assertIn("ifb-nkc", argv[3])
        self.assertEqual([a[a.index("protocol") + 1] for a in argv if "filter" in a], ["ip", "ipv6", "ip", "ipv6"])
        for _, kwargs in self.runner.calls:
            self.assertFalse(kwargs["shell"])
            self.assertFalse(kwargs["check"])
            self.assertTrue(kwargs["capture_output"])

    def test_remove_deletes_both_protocol_filters_and_classes(self):
        self.shaper.remove(42)
        self.assertEqual(len(self.runner.calls), 6)
        self.assertTrue(all(call[0][1] in {"filter", "class"} for call in self.runner.calls))
        self.assertTrue(all(any("42" in value for value in call[0]) for call in self.runner.calls))

    def test_rejects_invalid_rates_marks_and_interface_names(self):
        with self.assertRaises(ValueError):
            self.shaper.apply(42, 3)
        with self.assertRaises(ValueError):
            self.shaper.apply(65535, 10)
        with self.assertRaises(ValueError):
            LinuxTrafficShaper("ens3;touch /tmp/pwned", "ifb-nkc", runner=self.runner)
        self.assertEqual(self.runner.calls, [])

    def test_command_failure_is_fail_closed_and_sanitized(self):
        secret_output = "tc leaked a private rule payload"
        self.runner.returncode = 2
        self.runner.stderr = secret_output
        with self.assertLogs("server.traffic_shaper", level="ERROR") as captured:
            with self.assertRaises(TrafficShaperError) as caught:
                self.shaper.apply(42, 10)
        message = str(caught.exception) + "\n" + "\n".join(captured.output)
        self.assertNotIn(secret_output, message)
        self.assertIn("exit status 2", message)


if __name__ == "__main__":
    unittest.main()
