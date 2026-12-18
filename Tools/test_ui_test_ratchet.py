#!/usr/bin/env python3
"""UI テストの壊れやすい書き方の見張り（`ui_test_ratchet.py`）の回帰テスト。macOS/Xcode 不要（札 #961・2026-12-17）。

数え方（コメントは数えない・30秒以上だけ長い待ち・名前で渡した待ち・印）と、増えても減っても NG・新しいファイルは 0 が基準・
基準値のファイルは 1 ファイル 1 行で合計を持たない、を確かめる。
実際の `UITests` と基準値のファイルが合っている（基準値より増えていない）ことも確かめる"""
import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import ui_test_ratchet as r  # noqa: E402


Z = {"sleep": 0, "offset": 0, "longWait": 0, "namedWait": 0, "allow": 0}


def z(**kw):
    return {**Z, **kw}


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

    def test_named_wait_counts_constants_but_not_pass_through_or_declarations(self):
        text = ("x.wait(timeout: Self.shareDeadline)\nx.wait(timeout: firstWait)\nx.wait(timeout: min(a, b))\n"
                "func f(timeout: TimeInterval = 5)\nx.wait(timeout: timeout)\nx.wait(timeout: 5)\n")
        self.assertEqual(r.count_text(text)["namedWait"], 3)

    def test_comment_lines_are_not_counted(self):
        text = "// Thread.sleep(forTimeInterval: 1) は使わない\n    /// withNormalizedOffset も timeout: 60 も ui-ratchet:allow も数えない\nlet ok = 1\n"
        self.assertEqual(r.count_text(text), Z)

    def test_allow_mark_skips_other_counts_on_that_line_and_is_counted_itself(self):
        text = ("let o = app.coordinate(withNormalizedOffset: .zero) // ui-ratchet:allow 原点\n"
                "let p = app.coordinate(withNormalizedOffset: .zero)\n")
        self.assertEqual(r.count_text(text), z(offset=1, allow=1))

    def test_two_marks_on_one_line_count_two(self):
        self.assertEqual(r.count_text("a // ui-ratchet:allow ui-ratchet:allow\n")["allow"], 2)


class CompareTests(unittest.TestCase):

    def test_same_is_clean(self):
        c = {"A.swift": z(sleep=2, offset=1)}
        self.assertEqual(r.compare(c, c), ([], []))

    def test_increase_in_any_metric_is_a_problem(self):
        base = {"A.swift": z(sleep=2, offset=1)}
        for key in r.KEYS:
            now = {"A.swift": dict(base["A.swift"])}
            now["A.swift"][key] += 1
            grown, shrunk = r.compare(now, base)
            self.assertEqual(len(grown), 1, key)
            self.assertIn("A.swift", grown[0])
            self.assertEqual(shrunk, [])

    def test_decrease_is_also_a_problem_so_slack_cannot_be_reused(self):
        grown, shrunk = r.compare({"A.swift": z(sleep=1)}, {"A.swift": z(sleep=3)})
        self.assertEqual(grown, [])
        self.assertEqual(len(shrunk), 1)
        self.assertIn("--write", shrunk[0])

    def test_increase_in_one_file_is_not_hidden_by_decrease_in_another(self):
        base = {"A.swift": z(sleep=5), "B.swift": z(sleep=1)}
        now = {"A.swift": z(sleep=1), "B.swift": z(sleep=2)}
        grown, shrunk = r.compare(now, base)
        self.assertEqual(len(grown), 1)
        self.assertIn("B.swift", grown[0])
        self.assertEqual(len(shrunk), 1)

    def test_new_file_starts_from_zero(self):
        grown, _ = r.compare({"New.swift": z(sleep=1)}, {})
        self.assertEqual(len(grown), 1)

    def test_removed_file_is_a_problem_until_baseline_is_lowered(self):
        _, shrunk = r.compare({}, {"A.swift": z(sleep=3)})
        self.assertEqual(len(shrunk), 1)


class FilesTests(unittest.TestCase):

    def test_count_files_skips_clean_files_and_uses_relative_names(self):
        with tempfile.TemporaryDirectory() as d:
            root = pathlib.Path(d)
            (root / "Sub").mkdir()
            (root / "Sub" / "Bad.swift").write_text("Thread.sleep(forTimeInterval: 1)\n", encoding="utf-8")
            (root / "Good.swift").write_text("let x = 1\n", encoding="utf-8")
            (root / "Note.md").write_text("Thread.sleep\n", encoding="utf-8")
            self.assertEqual(r.count_files(root), {"Sub/Bad.swift": z(sleep=1)})

    def test_baseline_roundtrip_one_line_per_file_without_total(self):
        with tempfile.TemporaryDirectory() as d:
            path = pathlib.Path(d) / "b.json"
            current = {"A.swift": z(sleep=2, offset=1, longWait=3), "B.swift": z(allow=4)}
            total = r.write_baseline(current, path)
            self.assertEqual(total, z(sleep=2, offset=1, longWait=3, allow=4))
            self.assertEqual(r.load_baseline(path), current)
            text = path.read_text(encoding="utf-8")
            self.assertNotIn("total", text)
            self.assertIn('    "A.swift": [2, 1, 3, 0, 0],\n    "B.swift": [0, 0, 0, 0, 4]\n', text)
            self.assertEqual(json.loads(text)["files"]["B.swift"], [0, 0, 0, 0, 4])


class RepositoryTests(unittest.TestCase):

    def test_baseline_file_exists_and_matches_repository_exactly(self):
        self.assertTrue(r.BASELINE.exists(), "Tools/ui-test-ratchet.json がありません")
        self.assertEqual(r.check(), [])


if __name__ == "__main__":
    unittest.main()
