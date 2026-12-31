import argparse
from datetime import datetime, timezone
import importlib.util
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("renew_ios", Path(__file__).with_name("renew-ios.py"))
renewal = importlib.util.module_from_spec(spec)
spec.loader.exec_module(renewal)

TEAM, BUNDLE, PHONE = "TEAM123456", "app.scanandopen", "test-phone"


def profile(expires, bundle=BUNDLE):
    return {
        "TeamIdentifier": [TEAM],
        "Entitlements": {"application-identifier": f"{TEAM}.{bundle}"},
        "ProvisionedDevices": [PHONE],
        "ExpirationDate": datetime.fromtimestamp(expires, timezone.utc),
    }


class RenewalTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.state = Path(directory.name)
        self.now = int(time.time())
        self.old_expiry = self.now + renewal.DAY
        self.new_expiry = self.now + 7 * renewal.DAY
        self.args = argparse.Namespace(if_due=False, prepare=False, check=False)
        self.mock("STATE", self.state)
        self.mock("signing_settings", return_value=(TEAM, BUNDLE))
        self.mock("paired_iphone", return_value=PHONE)
        self.mock("read_profile", return_value={})
        self.mock("device_command", return_value={})
        self.mock("notify")

    def mock(self, name, *args, **kwargs):
        substitution = patch.object(renewal, name, *args, **kwargs)
        self.addCleanup(substitution.stop)
        return substitution.start()

    def test_validates_expired_unchanged_and_new_profile(self):
        for expires, previous in ((self.now - 1, 0), (self.new_expiry, self.new_expiry)):
            with self.assertRaises(renewal.RenewalError):
                renewal.verify_expiry(profile(expires), TEAM, BUNDLE, PHONE, previous, self.now)
        self.assertEqual(
            renewal.verify_expiry(profile(self.new_expiry), TEAM, BUNDLE,
                                  PHONE, self.old_expiry, self.now),
            self.new_expiry,
        )

    def test_disconnected_phone_skips_build_and_retries_later(self):
        renewal.device_command.side_effect = renewal.RenewalError("Disconnected", "connection")
        build = self.mock("build_signed_app")
        with self.assertRaises(renewal.RenewalError):
            renewal.renew(self.args)
        build.assert_not_called()
        self.assertFalse((self.state / "renewal.json").exists())

    def test_failed_install_does_not_record_success(self):
        self.mock("build_signed_app", return_value=self.new_expiry)
        self.mock("install_app", side_effect=renewal.RenewalError("Install failed", "connection"))
        with self.assertRaises(renewal.RenewalError):
            renewal.renew(self.args)
        renewal.notify.assert_not_called()
        self.assertFalse((self.state / "renewal.json").exists())

    def test_retries_install_and_records_verified_expiration(self):
        self.mock("build_signed_app", return_value=self.new_expiry)
        renewal.device_command.side_effect = [
            {}, renewal.RenewalError("Device transiently unavailable", "connection"), {},
        ]
        with patch.object(renewal.time, "sleep"):
            renewal.renew(self.args)
        self.assertEqual(renewal.device_command.call_count, 3)
        self.assertEqual(renewal.read_state(self.state / "renewal.json")["expires"], self.new_expiry)
        renewal.notify.assert_called_once()

    def test_installed_profile_with_more_than_four_days_skips_renewal(self):
        renewal.write_state(self.state / "renewal.json", {
            "team": TEAM, "bundle": BUNDLE, "device": PHONE, "expires": self.new_expiry,
        })
        self.args.if_due = True
        with patch.dict(renewal.os.environ, {"DEVICE": PHONE}):
            renewal.renew(self.args)
        renewal.paired_iphone.assert_not_called()

    def test_phone_request_bypasses_schedule_and_clears_after_install(self):
        renewal.write_state(self.state / "renewal.json", {
            "team": TEAM, "bundle": BUNDLE, "device": PHONE, "expires": self.new_expiry,
        })
        request = self.state / "renewal-request"
        request.touch()
        self.args.if_due = True
        build = self.mock("build_signed_app", return_value=self.new_expiry + 60)
        install = self.mock("install_app")
        with patch.dict(renewal.os.environ, {"DEVICE": PHONE}):
            renewal.renew(self.args)
        build.assert_called_once_with(TEAM, BUNDLE, PHONE, self.new_expiry)
        install.assert_called_once_with(PHONE)
        self.assertFalse(request.exists())

    def test_disconnected_phone_leaves_request_queued(self):
        request = self.state / "renewal-request"
        request.touch()
        renewal.device_command.side_effect = renewal.RenewalError("Disconnected", "connection")
        with self.assertRaises(renewal.RenewalError):
            renewal.renew(self.args)
        self.assertTrue(request.exists())

    def test_request_marks_job_and_starts_its_gui_agent(self):
        launchctl = self.mock("run", return_value=argparse.Namespace(returncode=0))
        renewal.request_renewal()
        self.assertTrue((self.state / "renewal-request").exists())
        self.assertEqual(
            [invocation.args[:2] for invocation in launchctl.call_args_list],
            [("launchctl", "print"), ("launchctl", "kickstart")],
        )

    def test_signing_failure_restores_only_the_matching_cached_profile(self):
        cache = self.state / "profiles"
        cache.mkdir()
        own = cache / "own.mobileprovision"
        other = cache / "other.mobileprovision"
        for path in (own, other):
            path.write_text(path.stem)
        renewal.read_profile.side_effect = lambda path: (
            profile(self.old_expiry, BUNDLE if path == own else "other.app") if path.is_file() else {}
        )
        self.mock("PROFILE_DIRS", (cache,))

        def failed_build(*args, **kwargs):
            self.assertEqual(kwargs["cwd"], renewal.REPO)
            self.assertFalse(own.exists())
            self.assertTrue(other.exists())
            return argparse.Namespace(returncode=1)
        self.mock("run", side_effect=failed_build)
        with self.assertRaisesRegex(renewal.RenewalError, "signed build failed"):
            renewal.build_signed_app(TEAM, BUNDLE, PHONE, self.old_expiry)
        self.assertEqual(own.read_text(), "own")
        self.assertEqual(other.read_text(), "other")


if __name__ == "__main__":
    unittest.main()
