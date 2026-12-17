#!/usr/bin/env python3
"""`Tools/normalize-mtimes.py` の回帰テスト（2026-12-17・札 #961。安全の作りの見直し）。

守ること: 変えたファイルは、保存した時刻より必ず新しい（古い組みが使われない）。
"""
import importlib.util
import json
import os
import tempfile
import time
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location("normalize_mtimes", os.path.join(ROOT, "Tools/normalize-mtimes.py"))
nm = importlib.util.module_from_spec(spec)
spec.loader.exec_module(nm)

OLD = 1_700_000_000 * 10**9


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def mtime(path):
    return os.stat(path).st_mtime_ns


class Tree:
    """作業ツリーと DerivedData（控え）の入れ物"""

    def __enter__(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.join(self.tmp.name, "repo")
        self.derived = os.path.join(self.tmp.name, "DerivedData")
        os.makedirs(os.path.join(self.derived, "JourneyPhoto-abc", "Build"))
        os.makedirs(self.root)
        return self

    def __exit__(self, *args):
        self.tmp.cleanup()

    def p(self, rel):
        return os.path.join(self.root, rel)

    def save_old(self, contents):
        """控えを作った回: 古い時刻のファイルを置いて記録を残す"""
        for rel, text in contents.items():
            write(self.p(rel), text)
            os.utime(self.p(rel), ns=(OLD, OLD))
        nm.save(self.root, self.derived)


class RestoreTests(unittest.TestCase):
    def test_same_content_gets_the_saved_time(self):
        with Tree() as t:
            t.save_old({"Sources/A.swift": "let a = 1\n"})
            os.utime(t.p("Sources/A.swift"), None)  # 新しい checkout
            self.assertNotEqual(mtime(t.p("Sources/A.swift")), OLD)
            self.assertEqual(nm.restore(t.root, t.derived), (1, 0))
            self.assertEqual(mtime(t.p("Sources/A.swift")), OLD)

    def test_changed_content_stays_newer_than_the_saved_time(self):
        with Tree() as t:
            t.save_old({"A.swift": "let a = 1\n", "B.swift": "let b = 1\n"})
            write(t.p("A.swift"), "let a = 2\n")  # 変えたファイル（今の時刻）
            nm.restore(t.root, t.derived)
            self.assertGreater(mtime(t.p("A.swift")), OLD)
            self.assertEqual(mtime(t.p("B.swift")), OLD)

    def test_new_and_unlisted_files_are_untouched(self):
        with Tree() as t:
            t.save_old({"A.swift": "x"})
            write(t.p("New.swift"), "y")
            before = mtime(t.p("New.swift"))
            nm.restore(t.root, t.derived)
            self.assertEqual(mtime(t.p("New.swift")), before)
            self.assertGreater(before, OLD)

    def test_git_build_and_symlinks_are_left_alone(self):
        with Tree() as t:
            t.save_old({"A.swift": "x"})
            for rel in (".git/HEAD", "build/log.txt"):
                write(t.p(rel), "x")
            os.symlink(t.p("A.swift"), t.p("link.swift"))
            seen = {rel: mtime(t.p(rel)) for rel in (".git/HEAD", "build/log.txt")}
            nm.restore(t.root, t.derived)
            for rel, value in seen.items():
                self.assertEqual(mtime(t.p(rel)), value)
            self.assertNotIn(".git/HEAD", nm.build_manifest(t.root)["files"])
            self.assertNotIn("link.swift", nm.build_manifest(t.root)["files"])

    def test_broken_or_missing_manifest_does_nothing(self):
        with Tree() as t:
            write(t.p("A.swift"), "x")
            before = mtime(t.p("A.swift"))
            self.assertIsNone(nm.restore(t.root, t.derived))  # 無い
            path = os.path.join(t.derived, "JourneyPhoto-abc", "Build", nm.MANIFEST_NAME)
            for text in ("{壊れた", json.dumps({"version": 99, "files": {}}), json.dumps({"version": 1, "files": []}), "[]"):
                write(path, text)
                self.assertIsNone(nm.restore(t.root, t.derived))
                self.assertEqual(mtime(t.p("A.swift")), before)
            write(path, json.dumps({"version": 1, "files": {"A.swift": ["x"]}}))  # 形が違う項目
            self.assertEqual(nm.restore(t.root, t.derived), (0, 1))

    def test_saved_time_in_the_future_is_not_restored(self):
        """時計が進んでいた回の記録: 戻すと、あとで変えたファイルの方が古く見える。戻さない"""
        with Tree() as t:
            t.save_old({"A.swift": "x"})
            future = time.time_ns() + 10**12
            os.utime(t.p("A.swift"), ns=(future, future))
            nm.save(t.root, t.derived)  # 未来の時刻で保存された
            os.utime(t.p("A.swift"), None)
            now = mtime(t.p("A.swift"))
            self.assertEqual(nm.restore(t.root, t.derived), (0, 1))
            self.assertEqual(mtime(t.p("A.swift")), now)

    def test_changed_file_is_never_older_than_restored_files(self):
        with Tree() as t:
            contents = {f"F{i}.swift": f"let v = {i}\n" for i in range(20)}
            t.save_old(contents)
            write(t.p("F7.swift"), "let v = 700\n")
            nm.restore(t.root, t.derived)
            newest_saved = max(mtime(t.p(r)) for r in contents if r != "F7.swift")
            self.assertGreater(mtime(t.p("F7.swift")), newest_saved)


class SaveTests(unittest.TestCase):
    def test_unreadable_or_vanished_file_is_skipped(self):
        from unittest import mock
        with Tree() as t:
            write(t.p("A.swift"), "a")
            write(t.p("B.swift"), "b")
            real = nm.digest

            def flaky(path):
                if path.endswith("B.swift"):
                    raise PermissionError("読めない")
                return real(path)

            with mock.patch.object(nm, "digest", flaky):
                count, targets = nm.save(t.root, t.derived)
            self.assertEqual((count, targets), (1, 1))
            self.assertEqual(list(nm.load(t.derived)), ["A.swift"])


if __name__ == "__main__":
    unittest.main()
