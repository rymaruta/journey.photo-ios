#!/usr/bin/env python3
"""`Tools/spindump-main.py` の試験（形は Xcode の Spindump の見本）"""
import contextlib
import importlib.util
import io
import json
import pathlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("spindump_main", pathlib.Path(__file__).with_name("spindump-main.py"))
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)

SAMPLE = """Date/Time:        2026-12-24 19:34:16 +0000

Process:          backboardd [100]
  Thread 0x1    DispatchQueue "com.apple.main-thread"(1)    10 samples
  10  not_ours + 1
Process:          JourneyPhotoUITests-Runner [200]
  Thread 0x2    DispatchQueue "com.apple.main-thread"(1)    10 samples
  10  runner + 1
Process:          JourneyPhoto [11745]
Path:             /JourneyPhoto.app/JourneyPhoto

  Thread 0xaa    DispatchQueue "com.apple.main-thread"(1)    1001 samples (1-1001)
  1001  start + 7184 (dyld + 36660)

    1001  ViewGraph.updateOutputs + 12 (SwiftUICore)
  Thread 0xbb    1001 samples (1-1001)
  1001  worker + 1
Process:          launchd [1]
  Thread 0x3    DispatchQueue "com.apple.main-thread"(1)    10 samples
"""


class SpindumpMainTests(unittest.TestCase):
    def test_only_the_main_thread_of_the_app(self):
        lines = tool.main_thread(SAMPLE)
        self.assertEqual([l.strip().split(" ")[0] for l in lines], ["Thread", "1001", "1001"])
        self.assertIn("ViewGraph.updateOutputs", lines[-1])
        self.assertFalse(any("worker" in l or "not_ours" in l or "runner" in l for l in lines))

    def test_limit_and_missing(self):
        self.assertEqual(len(tool.main_thread(SAMPLE, limit=2)), 2)
        self.assertEqual(tool.main_thread("Process: launchd [1]\n"), [])

    def test_reads_by_the_manifest_name_and_never_fails(self):
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder)
            (root / "A.txt").write_text(SAMPLE)
            (root / "B.txt").write_text("注記")
            (root / "manifest.json").write_text(json.dumps([{"testIdentifier": "T/test()", "attachments": [
                {"exportedFileName": "A.txt", "suggestedHumanReadableName": "2026-12-24 193416 +0000-Spindump_0_X.txt"},
                {"exportedFileName": "B.txt", "suggestedHumanReadableName": "注記.txt"}]}]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(tool.main([folder, folder + "/none"]), 0)
            self.assertIn("T/test(): 主スレッドの積み 3 行", out.getvalue())
            (root / "manifest.json").write_text("こわれた")
            with contextlib.redirect_stdout(out):
                self.assertEqual(tool.main([folder]), 0)
            self.assertIn("読めませんでした", out.getvalue())


if __name__ == "__main__":
    unittest.main()
