#!/usr/bin/env python3
"""check-test-source-reading.py の数え方の試験（札 #961）"""
import importlib.util
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("c", Path(__file__).with_name("check-test-source-reading.py"))
c = importlib.util.module_from_spec(spec)
spec.loader.exec_module(c)


class CountTests(unittest.TestCase):
    def test_counts_reads_of_implementation_swift(self):
        text = '''
final class AFoo: XCTestCase {
    func testA() throws {
        let v = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
        let w = try AppSources.text("Sources/JourneyPhoto/Features/X/W.swift")
    }
}
'''
        self.assertEqual(c.count_file(text), 2)

    def test_does_not_count_reads_outside_the_implementation(self):
        text = '''
    func testA() throws {
        _ = try AppSources.text("project.yml")
        _ = try AppSources.text("UITests/JourneyPhotoUITests/ScreenshotTests.swift")
        _ = try AppSources.data("Sources/JourneyPhoto/Resources/WhatsNew.json")
    }
'''
        self.assertEqual(c.count_file(text), 0)

    def test_wording_functions_are_kept(self):
        text = '''
    func testWordingOfScreens() throws {
        _ = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
    }
    func testWiring() throws {
        _ = try AppSources.code("Sources/JourneyPhoto/Features/X/V.swift")
    }
'''
        self.assertEqual(c.count_file(text), 1)

    def test_variable_path_is_counted(self):
        text = '''
    func testA() throws {
        for f in files { _ = try AppSources.code("Sources/JourneyPhoto/" + f) }
        for f in files { _ = try AppSources.code(path) }
    }
'''
        self.assertEqual(c.count_file(text), 2)

    def test_direct_reads_of_the_implementation_are_counted(self):
        text = '''
    func testA() throws {
        let t = try String(contentsOfFile: #filePath.replacingOccurrences(of: "Tests/", with: "Sources/JourneyPhoto/"))
    }
'''
        self.assertEqual(c.count_file(text), 1)


if __name__ == "__main__":
    unittest.main()
