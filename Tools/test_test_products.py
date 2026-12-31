#!/usr/bin/env python3
"""`Tools/test-products.py reuse`（組んだ品の使い回し）の確かめ（Mac 不要）。

同じ sha・終わった回・品を組む job が success・台の種類と Xcode の版の印が合う・品が消えていない・20 時間より新しい、の全部を満たす回だけ。
GitHub の `head_sha=` の絞り込みは在る回を 0 件と返した（run 2129）ので、一覧を読んで手元で絞る"""
import datetime
import importlib.util
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("test_products", ROOT / "Tools/test-products.py")
products = importlib.util.module_from_spec(spec)
spec.loader.exec_module(products)

SHA = "a" * 40
NOW = datetime.datetime(2026, 12, 2, 12, 0, tzinfo=datetime.timezone.utc)
BUILD_ONLY, TEST_BUILD = "ビルドだけ（コンパイルの確認）", "テスト用ビルドを準備"


def run(conclusion="success", status="completed", sha=SHA, created="2026-12-02T01:00:00Z", runner="xcode-27", version=None,
        job=TEST_BUILD, job_conclusion="success", expired=False, marker=True):
    version = version or products.pinned_xcode(runner)
    names = ["ui-plan", "test-products"] + ([f"built-{runner}-{version}"] if marker else [])
    return {"run": {"head_sha": sha, "status": status, "conclusion": conclusion, "created_at": created},
            "artifacts": [{"name": n, "expired": expired} for n in names],
            "jobs": [{"name": "単体テスト", "conclusion": "failure"}, {"name": job, "conclusion": job_conclusion}]}


def reuse(runs, runner="xcode-27", sha=SHA):
    def api(path):
        if "head_sha=" in path:
            return {"workflow_runs": []}
        if path.endswith("runs?per_page=100"):
            return {"workflow_runs": [{"id": i, **r["run"]} for i, r in enumerate(runs, 1)]}
        found = runs[int(path.split("/runs/")[1].split("/")[0]) - 1]
        return {"artifacts": found["artifacts"]} if "/artifacts?" in path else {"jobs": found["jobs"]}
    return products.reuse("o/r", sha, runner, api=api, now=NOW)


class ReuseTests(unittest.TestCase):
    def test_build_only_run_and_finished_test_run(self):
        self.assertEqual(reuse([run(job=BUILD_ONLY)]), "1")
        self.assertEqual(reuse([run()]), "1")

    def test_run_whose_tests_failed_or_whose_machines_never_came(self):
        self.assertEqual(reuse([run(conclusion="failure")]), "1")
        self.assertEqual(reuse([run(conclusion="cancelled")]), "1")

    def test_newest_matching_run_wins(self):
        self.assertEqual(reuse([run(status="in_progress", conclusion=None), run(job=BUILD_ONLY), run()]), "2")

    def test_runs_that_must_not_be_used(self):
        for bad in (run(status="in_progress", conclusion=None), run(sha="b" * 40), run(job_conclusion="failure"),
                    run(job="単体テスト"), run(expired=True), run(created="2026-12-01T15:00:00Z"), run(marker=False)):
            self.assertEqual(reuse([bad]), "")

    def test_only_the_same_machine_and_xcode(self):
        self.assertEqual(reuse([run(runner="macos-26")]), "")
        self.assertEqual(reuse([run()], runner="macos-26"), "")
        self.assertEqual(reuse([run(version="99.9.0")]), "")
        self.assertEqual(reuse([run(), run(runner="macos-26")], runner="macos-26"), "2")

    def test_bad_arguments(self):
        self.assertEqual(reuse([run()], sha="not-a-sha"), "")
        self.assertEqual(reuse([run()], runner="macos-15"), "")

    def test_unreadable_answers_do_not_reuse(self):
        self.assertEqual(products.reuse("o/r", SHA, api=lambda path: None, now=NOW), "")


if __name__ == "__main__":
    unittest.main()
