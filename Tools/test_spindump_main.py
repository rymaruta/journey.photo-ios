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

    def test_counts_app_functions_beyond_the_line_limit(self):
        """アプリの関数が、切った行より後ろにだけ出る積み。前は「どの画面か」が分からなかった"""
        app = "(JourneyPhoto.debug.dylib + 123) [0x1] 1-9"
        filler = "".join(f"      1  AG::Graph::update_{i}() + 8 (AttributeGraph + 1) [0x2] {i}\n" for i in range(tool.MAX_LINES + 20))
        deep = (f"      7  PlaceSpotListView.body.getter + 40 {app}\n"
                f"        5  closure #1 in PlaceSpotListView.content(_:) + 12 {app}\n"
                f"          4  PlaceSpotListView.body.getter + 88 {app}\n"       # 自分の中の自分は足さない
                f"        2  objc_msgSend + 1 (libobjc.A.dylib + 9) [0x3] 8-9\n"
                f"      3  PlaceSpotListView.body.getter + 40 {app}\n"          # 別の時の標本は足す
                f"      1  closure #1 in OfficialSpotView.page.getter (JourneyPhoto + 5) [0x4] (running) 1\n"
                f"      6  runner + 1 (JourneyPhotoUITests + 9) [0x5] 1-6\n")
        text = SAMPLE.replace("    1001  ViewGraph", filler + deep + "    1001  ViewGraph")
        self.assertFalse(any("PlaceSpotListView" in l for l in tool.main_thread(text)), "積みの中には出ていない見本")
        self.assertEqual(tool.app_functions(tool.main_thread(text, limit=None)),
                         [("PlaceSpotListView.body.getter", 10), ("closure #1 in PlaceSpotListView.content(_:)", 5),
                          ("closure #1 in OfficialSpotView.page.getter", 1)])
        with tempfile.TemporaryDirectory() as folder:
            root = pathlib.Path(folder)
            (root / "A.txt").write_text(text)
            (root / "manifest.json").write_text(json.dumps([{"testIdentifier": "T/test()", "attachments": [
                {"exportedFileName": "A.txt", "suggestedHumanReadableName": "Spindump_0.txt"}]}]))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                self.assertEqual(tool.main([folder]), 0)
            self.assertIn("    10  PlaceSpotListView.body.getter\n", out.getvalue())

    def test_keeps_background_threads_that_work_in_the_graph(self):
        """主スレッドの外で AttributeGraph の仕事をしている糸だけ（アプリの分だけ）"""
        text = ("Process: JourneyPhoto [1]\n  Thread 0x1 DispatchQueue \"com.apple.main-thread\"(1)\n    5 AG::Graph::update (AttributeGraph + 1)\n"
                "  Thread 0x2 Thread name \"idle\"\n    5 mach_msg (libsystem + 1)\n"
                "  Thread 0x3 DispatchQueue 9\n    5 start (libdispatch + 1)\n      5 AG::LayoutDescriptor::make_layout (AttributeGraph + 2)\n"
                "Process: Other [2]\n  Thread 0x4\n    5 make_layout (AttributeGraph + 3)\n")
        self.assertEqual(tool.graph_threads(text), ["  Thread 0x3 DispatchQueue 9", "      5 AG::LayoutDescriptor::make_layout (AttributeGraph + 2)"])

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
