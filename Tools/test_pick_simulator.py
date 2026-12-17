#!/usr/bin/env python3
"""`Tools/pick-simulator.py` の `--udid` の回帰テスト（2026-12-04・run 2149）。

同じ名前のシミュレータが iOS ごとにあり、名前で渡すと `simctl` と xcodebuild が別の台を起こして、
2〜3台が同時に動きランナーが応答しなくなった。名前は1台の UDID に決める。
"""
import importlib.util
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("pick_simulator", os.path.join(ROOT, "Tools/pick-simulator.py"))
pick = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pick)

OLD = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
NEW = "com.apple.CoreSimulator.SimRuntime.iOS-27-2-iPhone19-4"
A = "AAAAAAAA-0000-0000-0000-000000000000"
B = "BBBBBBBB-0000-0000-0000-000000000000"


def payload(booted=None):
    def dev(udid):
        return {"name": "iPhone 18 Pro", "udid": udid, "isAvailable": True,
                "state": "Booted" if udid == booted else "Shutdown"}
    return {"devices": {OLD: [dev(A)], NEW: [dev(B)],
                        "com.apple.CoreSimulator.SimRuntime.watchOS-12-0": [dev("CCCCCCCC-0000-0000-0000-000000000000")]}}


class UdidForTests(unittest.TestCase):
    def test_same_device_every_time(self):
        self.assertEqual(pick.udid_for("iPhone 18 Pro", payload()), B)
        self.assertEqual(pick.udid_for("iPhone 18 Pro", payload()), B)

    def test_booted_device_wins(self):
        self.assertEqual(pick.udid_for("iPhone 18 Pro", payload(booted=A)), A)

    def test_missing_name(self):
        self.assertIsNone(pick.udid_for("iPhone 99", payload()))

    def test_is_udid(self):
        self.assertTrue(pick.is_udid(A))
        self.assertFalse(pick.is_udid("iPhone 18 Pro"))

    def test_scripts_do_not_pass_names_to_simctl(self):
        """シミュレータを名前のまま `simctl` や xcodebuild に渡す書き方に戻さない"""
        for name in ("boot-simulator.sh", "warm-simulator.sh", "store-status-bar.sh", "xcode-test.sh"):
            with open(os.path.join(ROOT, "Tools", name), encoding="utf-8") as f:
                text = f.read()
            self.assertNotRegex(text, r'simctl (boot|bootstatus|install|launch|terminate|shutdown) "\$DEVICE"', name)
            self.assertNotIn("-destination \"platform=iOS Simulator,name=$DEVICE", text, name)


class UdidPassthroughTests(unittest.TestCase):
    """UDID を渡されたら `simctl list` を呼ばずに返す（2026-12-17・札 #961。起こしたあとの一覧は 196 秒戻らなかった）"""

    def test_udid_is_returned_without_listing(self):
        import io
        import subprocess
        from unittest import mock
        out = io.StringIO()
        with mock.patch.object(subprocess, "run", side_effect=AssertionError("simctl list を呼んだ")), \
                mock.patch("sys.argv", ["pick-simulator.py", "--udid", A]), mock.patch("sys.stdout", out):
            self.assertEqual(pick.main(), 0)
        self.assertEqual(out.getvalue().strip(), A)

    def test_boot_and_xcode_scripts_use_the_given_udid(self):
        for name in ("boot-simulator.sh", "warm-simulator.sh", "xcode-test.sh"):
            with open(os.path.join(ROOT, "Tools", name), encoding="utf-8") as f:
                self.assertIn("${SIM_UDID:-", f.read(), name)


if __name__ == "__main__":
    unittest.main()
