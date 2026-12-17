#!/usr/bin/env python3
"""`testflight-quiet.py`（TestFlight に上げたビルドのテスターへの知らせを切る・2026-12-16）の回帰テスト。ネット不要。

- ビルドが現れるまで待ち、現れたら buildBetaDetails の autoNotifyEnabled を false にする PATCH を1回送る
- もう切れているなら書かない
- 処理が終わったあとに切れた回は「この回の知らせは出たかもしれない」と言う
- 時間の内に現れなければ失敗（1）を返す
- 2026-12-17: 一覧に `filter[processingState]` で PROCESSING を含める（付けないと処理中のビルドが見えず、
  VALID になってから切ることになった）。詳細が一覧に入っていなくても、ビルドから直に読んで処理中に切る
"""
import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("tfq", pathlib.Path(__file__).with_name("testflight-quiet.py"))
tfq = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tfq)


class Fake:
    """GET は呼ばれた回ごとに pages を順に返す（尽きたら最後のもの）。PATCH は記録して値を持つ"""

    def __init__(self, pages, notify=True, state="PROCESSING", inline_detail=True, detail_404=False,
                 list_errors=(), patch_errors=(), detail_error=None):
        self.list_errors, self.patch_errors, self.detail_error = list(list_errors), list(patch_errors), detail_error
        self.pages, self.notify, self.state = list(pages), notify, state
        self.inline_detail, self.detail_404 = inline_detail, detail_404
        self.gets, self.patches = [], []

    def get(self, path, params=None):
        self.gets.append((path, dict(params or {})))
        if path == "/v1/builds/b1/buildBetaDetail":
            if self.detail_error:
                raise tfq.ApiError(self.detail_error, "FORBIDDEN")
            if self.detail_404:
                raise tfq.ApiError(404, "NOT_FOUND")
            return {"data": {"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}}
        if self.list_errors:
            raise tfq.ApiError(self.list_errors.pop(0), "CONFLICT")
        # Apple は processingState を渡さないと処理中のビルドを返さない（見立て）。模型もそう振る舞う
        states = (params or {}).get("filter[processingState]", "VALID").split(",")
        present = self.pages.pop(0) if len(self.pages) > 1 else self.pages[0]
        if not present or self.state not in states:
            return {"data": []}
        if not self.inline_detail:
            return {"data": [{"type": "builds", "id": "b1", "attributes": {"version": "1", "processingState": self.state},
                              "relationships": {"buildBetaDetail": {"data": None}}}]}
        return {
            "data": [{"type": "builds", "id": "b1", "attributes": {"version": "1", "processingState": self.state},
                      "relationships": {"buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d1"}}}}],
            "included": [{"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}],
        }

    def call(self, method, path, body=None):
        if self.patch_errors:
            raise tfq.ApiError(self.patch_errors.pop(0), "CONFLICT")
        self.patches.append((method, path, body))
        self.notify = body["data"]["attributes"]["autoNotifyEnabled"]
        return {"data": {"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}}


class Clock:
    def __init__(self):
        self.t = 0.0

    def now(self):
        return self.t

    def sleep(self, s):
        self.t += s


class QuietTests(unittest.TestCase):
    def go(self, c, budget=600):
        clk = Clock()
        return tfq.run(c, "123", "1.5.16", "1", budget, 15, clock=clk.now, sleep=clk.sleep)

    def test_waits_then_turns_off_while_processing(self):
        c = Fake([False, False, True])
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)
        method, path, body = c.patches[0]
        self.assertEqual((method, path), ("PATCH", "/v1/buildBetaDetails/d1"))
        self.assertEqual(body, {"data": {"type": "buildBetaDetails", "id": "d1",
                                         "attributes": {"autoNotifyEnabled": False}}})
        self.assertIn("処理中", line)
        # 版とビルド番号とアプリで絞っている（ほかのビルドを書き換えない）
        params = c.gets[0][1]
        self.assertEqual(params["filter[app]"], "123")
        self.assertEqual(params["filter[version]"], "1")
        self.assertEqual(params["filter[preReleaseVersion.version]"], "1.5.16")

    def test_already_off_writes_nothing(self):
        c = Fake([True], notify=False)
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(c.patches, [])

    def test_after_processing_warns(self):
        c = Fake([True], state="VALID")
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)
        self.assertIn("知らせは出たかもしれません", line)

    def test_gives_up_after_budget(self):
        c = Fake([False])
        code, line = self.go(c, budget=60)
        self.assertEqual(code, 1)
        self.assertEqual(c.patches, [])
        self.assertIn("切れませんでした", line)

    def test_sees_processing_build_so_it_is_turned_off_before_processing_ends(self):
        # 回帰: filter[processingState] に PROCESSING が入っていないと、処理中のビルドは見えず patches が空のまま
        c = Fake([True], state="PROCESSING")
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)
        self.assertIn("処理中", line)
        self.assertIn("PROCESSING", c.gets[0][1]["filter[processingState]"].split(","))

    def test_reads_detail_directly_when_list_does_not_include_it(self):
        c = Fake([True], inline_detail=False)
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)
        self.assertIn("処理中", line)
        self.assertEqual(c.patches[0][1], "/v1/buildBetaDetails/d1")

    def test_waits_when_detail_not_created_yet(self):
        c = Fake([True], inline_detail=False, detail_404=True)
        code, line = self.go(c, budget=60)
        self.assertEqual(code, 1)
        self.assertEqual(c.patches, [])
        self.assertIn("切れませんでした", line)

    def test_retries_conflict_on_list_while_budget_remains(self):
        c = Fake([True], list_errors=[409, 500])
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)

    def test_retries_conflict_on_patch(self):
        c = Fake([True], patch_errors=[409])
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches), 1)

    def test_gives_up_at_once_on_403(self):
        c = Fake([True], list_errors=[403])
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(len(c.gets), 1)  # 再試行せず、1回で終わる
        self.assertIn("403", line)
        self.assertEqual(c.patches, [])

    def test_403_on_direct_detail_read_is_not_swallowed(self):
        # 404 以外は「まだ無い」ではない。待ち続けずにすぐあきらめる
        c = Fake([True], inline_detail=False, detail_error=403)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertIn("403", line)
        self.assertEqual(len([g for g in c.gets if g[0].endswith("/buildBetaDetail")]), 1)

    def test_failure_line_says_what_was_searched_and_found(self):
        c = Fake([True], inline_detail=False, detail_404=True)
        _, line = self.go(c, budget=30)
        self.assertIn("PROCESSING,FAILED,INVALID,VALID", line)
        self.assertIn("1 件", line)
        self.assertNotIn("b1", line)

    def test_bad_arguments_fail_without_network(self):
        self.assertEqual(tfq.main(["--app-id", "abc", "--version", "1.5.16", "--build", "1"]), 1)


if __name__ == "__main__":
    unittest.main()
