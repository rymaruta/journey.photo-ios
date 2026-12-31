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

    def test_macos_26_runner(self):
        """macos-26 の台（2026-12-31）: iOS 26.2・26.4・26.5 に同じ機種がある。機種は 17 Pro Max、iOS は Xcode 26.6 の SDK と同じ 26.5"""
        import json
        names = ["iPhone 17", "iPhone 17 Pro", "iPhone 17 Pro Max", "iPhone 17e", "iPhone Air", "iPad mini (A17 Pro)"]
        devices = {f"com.apple.CoreSimulator.SimRuntime.iOS-26-{minor}":
                   [{"name": n, "udid": f"{minor}{i}", "isAvailable": True, "state": "Shutdown"} for i, n in enumerate(names)]
                   for minor in (2, 5, 4)}
        found = json.loads(json.dumps({"devices": devices}))
        self.assertEqual(pick.newest(pick.available_iphones(found)), "iPhone 17 Pro Max")
        self.assertEqual(pick.udid_for("iPhone 17 Pro Max", found), "52")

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
    """UDID が分かっているときは `simctl list` を呼ばずに返す（2026-12-17・札 #961。起こしたあとの一覧は 196 秒戻らなかった）"""

    def run_main(self, argv, env):
        import io
        import subprocess
        from unittest import mock
        out = io.StringIO()
        listed = []

        def fake_run(*args, **kwargs):
            listed.append(args)
            raise AssertionError("simctl list を呼んだ")

        with mock.patch.object(subprocess, "run", side_effect=fake_run), \
                mock.patch.dict(os.environ, env, clear=False), \
                mock.patch("sys.argv", ["pick-simulator.py"] + argv), mock.patch("sys.stdout", out):
            os.environ.pop("SIM_UDID", None) if "SIM_UDID" not in env else None
            os.environ.pop("SIM_UDID_FOR", None) if "SIM_UDID_FOR" not in env else None
            try:
                code = pick.main()
            except AssertionError:
                code = "listed"
        return code, out.getvalue().strip()

    def test_udid_is_returned_without_listing(self):
        self.assertEqual(self.run_main(["--udid", A], {}), (0, A))

    def test_env_udid_is_used_for_the_same_device_name(self):
        self.assertEqual(self.run_main(["--udid", "iPhone 18 Pro Max"], {"SIM_UDID": B, "SIM_UDID_FOR": "iPhone 18 Pro Max"}), (0, B))

    def test_env_udid_is_not_used_for_another_device_name(self):
        code, _ = self.run_main(["--udid", "iPhone 18"], {"SIM_UDID": B, "SIM_UDID_FOR": "iPhone 18 Pro Max"})
        self.assertEqual(code, "listed")

    def test_boot_script_runs_without_listing_when_the_udid_is_given(self):
        """空の `xcrun` を PATH の先頭に置いて動かす。`simctl list` を呼ばず、渡した UDID で起こす"""
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            log = os.path.join(tmp, "calls.txt")
            xcrun = os.path.join(tmp, "xcrun")
            with open(xcrun, "w", encoding="utf-8") as f:
                f.write('#!/bin/sh\necho "$@" >> "%s"\n' % log)
            os.chmod(xcrun, 0o755)
            env = dict(os.environ, PATH=tmp + os.pathsep + os.environ["PATH"], DEVICE="iPhone 18 Pro Max",
                       SIM_UDID=A, SIM_UDID_FOR="iPhone 18 Pro Max", RUNNER_TEMP=tmp)
            subprocess.run(["bash", os.path.join(ROOT, "Tools/boot-simulator.sh"), "wait"], env=env, check=True,
                           capture_output=True, text=True, timeout=60)
            with open(log, encoding="utf-8") as f:
                calls = f.read()
        self.assertNotIn("simctl list", calls)
        self.assertIn("simctl boot " + A, calls)
        self.assertIn("simctl bootstatus " + A, calls)


if __name__ == "__main__":
    unittest.main()
