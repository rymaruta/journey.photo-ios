#!/usr/bin/env python3
"""source_reading_ratchet.py の数え方と比べ方の試験（札 #961）"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import source_reading_ratchet as r  # noqa: E402


class CountTests(unittest.TestCase):
    def test_counts_reads_of_implementation_swift(self):
        text = '''
    func testA() throws {
        let v = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
        let w = try AppSources.text("Sources/JourneyPhoto/Features/X/W.swift")
    }
'''
        self.assertEqual(r.count_file(text), 2)

    def test_does_not_count_reads_outside_the_implementation(self):
        text = '''
    func testA() throws {
        _ = try AppSources.text("project.yml")
        _ = try AppSources.text("UITests/JourneyPhotoUITests/ScreenshotTests.swift")
        _ = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
    }
'''
        self.assertEqual(r.count_file(text), 0)

    def test_function_name_does_not_exempt(self):
        text = '''
    func testWordingOfScreens() throws {
        _ = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
    }
    func testSweepAll() throws {
        _ = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
    }
'''
        self.assertEqual(r.count_file(text), 2)

    def test_variable_path_is_counted(self):
        text = '''
    func testA() throws {
        for f in files { _ = try AppSources.code("Sources/JourneyPhoto/" + f) }
        for f in files { _ = try AppSources.code(path) }
    }
'''
        self.assertEqual(r.count_file(text), 2)

    def test_split_literal_is_counted(self):
        text = '''
    func testA() throws {
        _ = try AppSources.code("Sources/" + "JourneyPhoto/App/RootView.swift")
    }
'''
        self.assertEqual(r.count_file(text), 1)

    def test_helper_function_uses_are_counted(self):
        text = '''
    private func source(_ path: String) throws -> String {
        try AppSources.code("Sources/JourneyPhoto/" + path)
    }
    func testA() throws {
        _ = try source("A.swift")
        _ = try source("B.swift")
        _ = try source("C.swift")
    }
'''
        # 定義の中の1回 + 呼ぶ所の3回
        self.assertEqual(r.count_file(text), 4)

    def test_closure_helper_uses_are_counted(self):
        text = '''
    func testA() throws {
        let read = { (p: String) in try AppSources.text("Sources/JourneyPhoto/" + p) }
        _ = try read("A.swift")
        _ = try read("B.swift")
    }
'''
        self.assertEqual(r.count_file(text), 3)

    def test_comment_lines_are_not_counted(self):
        self.assertEqual(r.count_file('    // AppSources.code("Sources/JourneyPhoto/A.swift")\n'), 0)

    def test_direct_reads_of_the_implementation_are_counted(self):
        text = '''
    func testA() throws {
        let t = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/", with: "Sources/JourneyPhoto/"))
    }
'''
        self.assertEqual(r.count_file(text), 1)


class RatchetTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        (self.root / "Tests/JourneyPhotoTests").mkdir(parents=True)
        (self.root / "Tools").mkdir()
        self.saved = r.BASELINE
        r.BASELINE = self.root / "Tools/source-reading-baseline.json"

    def tearDown(self):
        r.BASELINE = self.saved
        self.tmp.cleanup()

    def write_test(self, name, reads):
        body = "\n".join(f'        _ = try AppSources.code("Sources/JourneyPhoto/A{i}.swift")' for i in range(reads))
        (self.root / "Tests/JourneyPhotoTests" / name).write_text(f"    func testA() throws {{\n{body}\n    }}\n", encoding="utf-8")

    def write_baseline(self, files, keep=None):
        r.BASELINE.write_text(json.dumps({"files": files, "keep": keep or {}}), encoding="utf-8")

    def test_increase_new_file_and_decrease_are_all_ng(self):
        self.write_test("AFoo.swift", 2)
        self.write_baseline({"AFoo.swift": 2})
        self.assertEqual(r.check(self.root), [])
        self.write_test("AFoo.swift", 3)
        self.assertEqual(len(r.check(self.root)), 1)
        self.write_test("AFoo.swift", 1)
        self.assertIn("減った", r.check(self.root)[0])
        self.write_test("AFoo.swift", 2)
        self.write_test("BNew.swift", 1)
        self.assertIn("新しく", r.check(self.root)[0])

    def test_keep_needs_a_reason_and_exempts_the_file(self):
        self.write_test("AFoo.swift", 2)
        self.write_baseline({}, {"AFoo.swift": "審査の決まり"})
        self.assertEqual(r.check(self.root), [])
        self.write_baseline({}, {"AFoo.swift": ""})
        self.assertIn("理由", r.check(self.root)[0])

    def test_update_refuses_an_increase_and_lowers_a_decrease(self):
        self.write_test("AFoo.swift", 3)
        self.write_baseline({"AFoo.swift": 2})
        ok, message = r.update(self.root)
        self.assertFalse(ok)
        self.assertIn("増えている", message)
        self.assertEqual(json.loads(r.BASELINE.read_text())["files"], {"AFoo.swift": 2}, "増えたときに基準を書き直した")
        self.write_test("AFoo.swift", 1)
        ok, _ = r.update(self.root)
        self.assertTrue(ok)
        self.assertEqual(json.loads(r.BASELINE.read_text())["files"], {"AFoo.swift": 1})


if __name__ == "__main__":
    unittest.main()
