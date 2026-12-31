#!/usr/bin/env python3
"""`Tools/select-xcode.sh` が、Tools/toolchain.env の JP_XCODE を選ぶことの確かめ（2026-12-17・Mac 不要）。

12-17 に Xcode 27.3 の RC が台に入り、「いちばん新しい版」を選ぶ PR の検証が控えの無い版に替わって、
組むのに 24 分かかり job の上限（40 分）で cancelled になった。版は toolchain.env で決める。"""
import os
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "Tools" / "select-xcode.sh"


def pinned(key="JP_XCODE"):
    for line in (ROOT / "Tools" / "toolchain.env").read_text().splitlines():
        if line.startswith(key + "="):
            return line.split("=", 1)[1]
    raise AssertionError(f"toolchain.env に {key} が無い")


class SelectXcodeTests(unittest.TestCase):
    def run_script(self, installed, *args, runner=None):
        with tempfile.TemporaryDirectory() as apps:
            for version in installed:
                (pathlib.Path(apps) / f"Xcode_{version}.app" / "Contents" / "Developer").mkdir(parents=True)
            env = dict(os.environ, XCODE_APPS_DIR=apps)
            env.pop("JP_RUNNER", None)
            if runner:
                env["JP_RUNNER"] = runner
            env.pop("GITHUB_ENV", None)
            env.pop("GITHUB_OUTPUT", None)
            out = subprocess.run(["bash", str(SCRIPT), *args], env=env, capture_output=True, text=True, check=True)
            return [l for l in out.stdout.strip().splitlines() if not l.startswith("::")][0], out.stdout

    def test_pinned_version_wins_over_a_newer_one(self):
        chosen, _ = self.run_script([pinned(), "99.9.0"])
        self.assertEqual(chosen, pinned())

    def test_falls_back_to_newest_with_a_warning_when_pinned_is_missing(self):
        chosen, out = self.run_script(["98.0.0", "99.9.0"])
        self.assertEqual(chosen, "99.9.0")
        self.assertIn("::warning::", out)

    def test_an_explicit_version_still_wins(self):
        chosen, _ = self.run_script([pinned(), "99.9.0"], "99.9.0")
        self.assertEqual(chosen, "99.9.0")

    def test_macos_26_uses_its_own_version(self):
        """macos-26 の台（2026-12-31）は JP_XCODE_MACOS_26。ほかの台の選び方は変わらない"""
        mac26 = pinned("JP_XCODE_MACOS_26")
        chosen, out = self.run_script([mac26, "26.5", "99.9.0"], runner="macos-26")
        self.assertEqual(chosen, mac26)
        self.assertNotIn("この台にありません", out)
        self.assertEqual(self.run_script([mac26, pinned()], runner="xcode-27")[0], pinned())
        self.assertEqual(self.run_script([mac26, pinned()])[0], pinned())


if __name__ == "__main__":
    unittest.main()
