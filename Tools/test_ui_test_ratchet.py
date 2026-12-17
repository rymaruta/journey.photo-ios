#!/usr/bin/env python3
"""UI テストの壊れやすい書き方の見張り（`ui_test_ratchet.py`）の回帰テスト。macOS/Xcode 不要（札 #961・2026-12-17）。

数え方（コメントは数えない・30秒以上だけ長い待ち）と、増えたら NG・減ったら案内・新しいファイルは 0 が基準、を確かめる。
実際の `UITests` と基準値のファイルが合っている（基準値より増えていない）ことも確かめる"""
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ui_test_ratchet as r  # noqa: E402


class CountTextTests(unittest.TestCase):

    def test_sleep_variants(self):
        text = "Thread.sleep(forTimeInterval: 1)\nsleep(2)\nusleep(500)\nfoo.sleep(1)\nsleepy(3)\n"
        self.assertEqual(r.count_text(text)["sleep"], 3)

    def test_offset(self):
        text = "app.coordinate(withNormalizedOffset: .zero)\nlet a = b.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))"
        self.assertEqual(r.count_text(text)["offset"], 2)

    def test_long_wait_is_30_seconds_or_more(self):
        text = "x.waitForExistence(timeout: 29)\nx.waitForExistence(timeout: 30)\nx.wait(timeout: 120)\nx.wait(timeout: 29.9)\n"
        self.assertEqual(r.count_text(text)["longWait"], 2)

    def test_comment_lines_are_not_counted(self):
        text = "// Thread.sleep(forTimeInterval: 1) は使わない\n    /// withNormalizedOffset も timeout: 60 も数えない\nlet ok = 1\n"
        self.assertEqual(r.count_text(text), {"sleep": 0, "offset": 0, "longWait": 0})


    def test_allow_mark_skips_only_that_line(self):
        text = ("let o = app.coordinate(withNormalizedOffset: .zero) // ui-ratchet:allow 原点\n"
                "let p = app.coordinate(withNormalizedOffset: .zero)\n")
        self.assertEqual(r.count_text(text)["offset"], 1)


class CompareTests(unittest.TestCase):

    def test_same_is_clean(self):
        c = {"A.swift": {"sleep": 2, "offset": 1, "longWait": 0}}
        self.assertEqual(r.compare(c, c), ([], []))

    def test_increase_in_any_metric_is_a_problem(self):
        base = {"A.swift": {"sleep": 2, "offset": 1, "longWait": 0}}
        for key in ("sleep", "offset", "longWait"):
            now = {"A.swift": dict(base["A.swift"])}
            now["A.swift"][key] += 1
            problems, shrunk = r.compare(now, base)
            self.assertEqual(len(problems), 1, key)
            self.assertIn("A.swift", problems[0])
            self.assertEqual(shrunk, [])

    def test_increase_in_one_file_is_not_hidden_by_decrease_in_another(self):
        base = {"A.swift": {"sleep": 5, "offset": 0, "longWait": 0}, "B.swift": {"sleep": 1, "offset": 0, "longWait": 0}}
        now = {"A.swift": {"sleep": 1, "offset": 0, "longWait": 0}, "B.swift": {"sleep": 2, "offset": 0, "longWait": 0}}
        problems, shrunk = r.compare(now, base)
        self.assertEqual(len(problems), 1)
        self.assertIn("B.swift", problems[0])
        self.assertEqual(len(shrunk), 1)

    def test_new_file_starts_from_zero(self):
        problems, _ = r.compare({"New.swift": {"sleep": 1, "offset": 0, "longWait": 0}}, {})
        self.assertEqual(len(problems), 1)

    def test_decrease_is_only_a_notice(self):
        problems, shrunk = r.compare({"A.swift": {"sleep": 1}}, {"A.swift": {"sleep": 3}})
        self.assertEqual(problems, [])
        self.assertEqual(len(shrunk), 1)

    def test_removed_file_is_a_notice(self):
        problems, shrunk = r.compare({}, {"A.swift": {"sleep": 3}})
        self.assertEqual(problems, [])
        self.assertEqual(len(shrunk), 1)


class FilesTests(unittest.TestCase):

    def test_count_files_skips_clean_files_and_uses_relative_names(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "Sub").mkdir()
            (root / "Sub" / "Bad.swift").write_text("Thread.sleep(forTimeInterval: 1)\n", encoding="utf-8")
            (root / "Good.swift").write_text("let x = 1\n", encoding="utf-8")
            (root / "Note.md").write_text("Thread.sleep\n", encoding="utf-8")
            self.assertEqual(r.count_files(root), {"Sub/Bad.swift": {"sleep": 1, "offset": 0, "longWait": 0}})

    def test_baseline_roundtrip(self):
        with tempfile.TemporaryDirectory() as d:
            path = pathlib.Path(d) / "b.json"
            current = {"A.swift": {"sleep": 2, "offset": 1, "longWait": 3}}
            total = r.write_baseline(current, path)
            self.assertEqual(total, {"sleep": 2, "offset": 1, "longWait": 3})
            self.assertEqual(r.load_baseline(path), current)


class RepositoryTests(unittest.TestCase):

    def test_baseline_file_exists_and_repository_does_not_exceed_it(self):
        self.assertTrue(r.BASELINE.exists(), "Tools/ui-test-ratchet.json がありません")
        problems, _ = r.check()
        self.assertEqual(problems, [])


if __name__ == "__main__":
    unittest.main()
