#!/usr/bin/env python3
"""`testflight-quiet.py`（TestFlight に上げたビルドのテスターへの知らせを切る・2026-12-16）の回帰テスト。ネット不要。

- ビルドが現れるまで待ち、現れたら buildBetaDetails の autoNotifyEnabled を false にする PATCH を1回送る
- もう切れているなら書かない
- 処理が終わったあとに切れた回は「この回の知らせは出たかもしれない」と言う
- 時間の内に現れなければ失敗（1）を返す
"""
import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("tfq", pathlib.Path(__file__).with_name("testflight-quiet.py"))
tfq = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tfq)


class Fake:
    """GET は呼ばれた回ごとに pages を順に返す（尽きたら最後のもの）。PATCH は記録して値を持つ"""

    def __init__(self, pages, notify=True, state="PROCESSING"):
        self.pages, self.notify, self.state = list(pages), notify, state
        self.gets, self.patches = [], []

    def get(self, path, params=None):
        self.gets.append((path, dict(params or {})))
        present = self.pages.pop(0) if len(self.pages) > 1 else self.pages[0]
        if not present:
            return {"data": []}
        return {
            "data": [{"type": "builds", "id": "b1", "attributes": {"version": "1", "processingState": self.state},
                      "relationships": {"buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d1"}}}}],
            "included": [{"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}],
        }

    def call(self, method, path, body=None):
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
        self.assertIn("現れず", line)

    def test_bad_arguments_fail_without_network(self):
        self.assertEqual(tfq.main(["--app-id", "abc", "--version", "1.5.16", "--build", "1"]), 1)


if __name__ == "__main__":
    unittest.main()
