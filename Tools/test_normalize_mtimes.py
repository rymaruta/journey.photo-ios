#!/usr/bin/env python3
"""`Tools/normalize-mtimes.py` の回帰テスト（2026-12-17・札 #961）。
同じ中身は同じ更新時刻・中身が変われば別の時刻・`.git` は触らない。実験（run 49945886508）では、
更新時刻をそろえて作業ツリーを丸ごと写し直しても、組み直しは 0 ファイルだった。
"""
import importlib.util
import os
import tempfile
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("normalize_mtimes", os.path.join(ROOT, "Tools/normalize-mtimes.py"))
nm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(nm)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


class NormalizeMtimesTests(unittest.TestCase):
    def test_same_content_gets_same_time_in_any_checkout(self):
        with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
            write(os.path.join(a, "Sources/A.swift"), "let a = 1\n")
            time.sleep(0.02)
            write(os.path.join(b, "Sources/A.swift"), "let a = 1\n")
            nm.normalize(a)
            nm.normalize(b)
            self.assertEqual(os.stat(os.path.join(a, "Sources/A.swift")).st_mtime_ns,
                             os.stat(os.path.join(b, "Sources/A.swift")).st_mtime_ns)

    def test_changed_content_gets_another_time(self):
        with tempfile.TemporaryDirectory() as a:
            path = os.path.join(a, "A.swift")
            write(path, "let a = 1\n")
            nm.normalize(a)
            before = os.stat(path).st_mtime_ns
            write(path, "let a = 2\n")
            nm.normalize(a)
            self.assertNotEqual(before, os.stat(path).st_mtime_ns)

    def test_git_and_build_are_left_alone(self):
        with tempfile.TemporaryDirectory() as a:
            for rel in (".git/HEAD", "build/log.txt"):
                write(os.path.join(a, rel), "x\n")
            old = time.time_ns() - 10**12
            for rel in (".git/HEAD", "build/log.txt"):
                os.utime(os.path.join(a, rel), ns=(old, old))
            nm.normalize(a)
            for rel in (".git/HEAD", "build/log.txt"):
                self.assertEqual(os.stat(os.path.join(a, rel)).st_mtime_ns, old)

    def test_time_is_in_the_past(self):
        with tempfile.TemporaryDirectory() as a:
            write(os.path.join(a, "A.swift"), "x")
            nm.normalize(a)
            self.assertLess(os.stat(os.path.join(a, "A.swift")).st_mtime, time.time())


if __name__ == "__main__":
    unittest.main()
