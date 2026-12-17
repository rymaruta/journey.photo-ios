#!/usr/bin/env python3
"""`testflight-quiet.py`（TestFlight に上げたビルドのテスターへの知らせを止める・2026-12-17 の作り直し）の回帰テスト。ネット不要。

- 内部グループの自動配布が有効なら、待たずに警告で終わる（ビルドも探さない）
- 無効なら、処理が終わる（VALID）まで待ち、先に autoNotifyEnabled=false にしてから、内部グループに足す（順番が逆だと落ちる）
- 足す前に切れていること。切れなかったら足さない
- 失敗（グループに足せない、処理が済まない、時間切れ、403）でも例外にせず、1 と文を返す
"""
import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("tfq", pathlib.Path(__file__).with_name("testflight-quiet.py"))
tfq = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tfq)


def group(gid, name, auto, internal=True):
    return {"type": "betaGroups", "id": gid,
            "attributes": {"name": name, "isInternalGroup": internal, "hasAccessToAllBuilds": auto}}


class Fake:
    """GET /v1/betaGroups は groups を返す。GET /v1/builds は states を順に返す（None=まだ一覧に無い）。
    PATCH と POST は呼ばれた順に log へ記録する"""

    def __init__(self, groups, states=("VALID",), notify=True, patch_keeps_notify=True,
                 group_errors=None, groups_error=None):
        self.groups, self.states, self.notify = groups, list(states), notify
        self.patch_keeps_notify = patch_keeps_notify
        self.group_errors = group_errors or {}
        self.groups_error = groups_error
        self.gets, self.log = [], []

    def get(self, path, params=None):
        self.gets.append((path, dict(params or {})))
        if path == "/v1/betaGroups":
            if self.groups_error:
                raise tfq.ApiError(self.groups_error, "FORBIDDEN")
            return {"data": self.groups}
        state = self.states.pop(0) if len(self.states) > 1 else self.states[0]
        if state is None:
            return {"data": []}
        return {
            "data": [{"type": "builds", "id": "b1", "attributes": {"version": "1", "processingState": state},
                      "relationships": {"buildBetaDetail": {"data": {"type": "buildBetaDetails", "id": "d1"}}}}],
            "included": [{"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}],
        }

    def call(self, method, path, body=None):
        if method == "PATCH":
            self.log.append(("PATCH", path, body))
            if self.patch_keeps_notify:
                self.notify = body["data"]["attributes"]["autoNotifyEnabled"]
            return {"data": {"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}}
        gid = path.split("/")[3]
        if gid in self.group_errors:
            raise tfq.ApiError(self.group_errors[gid], "X")
        # 足す時点で知らせが切れていること（順番が逆なら、ここで記録に残る）
        self.log.append(("POST", path, body, self.notify))
        return {}

    def posts(self):
        return [x for x in self.log if x[0] == "POST"]


class Clock:
    def __init__(self):
        self.t = 0.0

    def now(self):
        return self.t

    def sleep(self, s):
        self.t += s


class QuietTests(unittest.TestCase):
    def go(self, c, budget=1500):
        clk = Clock()
        return tfq.run(c, "123", "1.5.16", "1", budget, 20, clock=clk.now, sleep=clk.sleep)

    def test_auto_distribution_on_warns_without_waiting(self):
        c = Fake([group("g1", "Internal", True)], states=(None,))
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertIn("自動配布", line)
        self.assertIn("切ってください", line)
        # ビルドを探さず、何も書かない
        self.assertEqual([g for g in c.gets if g[0] == "/v1/builds"], [])
        self.assertEqual(c.log, [])

    def test_unknown_setting_is_treated_as_on(self):
        # 設定が返ってこないグループは、有効とみなして足さない（足すと知らせが出るかもしれない）
        c = Fake([group("g1", "Internal", None)])
        code, _ = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])

    def test_waits_for_valid_then_turns_off_before_adding(self):
        c = Fake([group("g1", "Internal", False), group("g2", "Other", False)], states=(None, None, "PROCESSING", "VALID"))
        code, line = self.go(c)
        self.assertEqual(code, 0)
        kinds = [x[0] for x in c.log]
        self.assertEqual(kinds, ["PATCH", "POST", "POST"])  # 切るのが先
        self.assertEqual(c.log[0][2], {"data": {"type": "buildBetaDetails", "id": "d1",
                                                "attributes": {"autoNotifyEnabled": False}}})
        # 足した時点で、知らせは切れている
        self.assertTrue(all(x[3] is False for x in c.posts()))
        self.assertEqual(c.posts()[0][1], "/v1/betaGroups/g1/relationships/builds")
        self.assertEqual(c.posts()[0][2], {"data": [{"type": "builds", "id": "b1"}]})
        self.assertIn("2 件", line)

    def test_does_not_add_while_processing(self):
        c = Fake([group("g1", "Internal", False)], states=("PROCESSING",))
        code, line = self.go(c, budget=100)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])
        self.assertIn("処理が終わりませんでした", line)

    def test_already_off_still_adds_without_patch(self):
        c = Fake([group("g1", "Internal", False)], notify=False)
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["POST"])
        self.assertIs(c.posts()[0][3], False)

    def test_does_not_add_when_turn_off_not_confirmed(self):
        c = Fake([group("g1", "Internal", False)], patch_keeps_notify=False)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.posts(), [])
        self.assertIn("足していません", line)

    def test_no_internal_groups_only_turns_off(self):
        c = Fake([group("g9", "Ext", False, internal=False)])
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["PATCH"])
        self.assertIn("足す内部グループがありません", line)

    def test_failed_processing_stops_early(self):
        c = Fake([group("g1", "Internal", False)], states=("INVALID",))
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])
        self.assertIn("INVALID", line)

    def test_one_group_failing_does_not_raise_and_others_are_added(self):
        c = Fake([group("g1", "A", False), group("g2", "B", False)], group_errors={"g1": 422})
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual([x[1] for x in c.posts()], ["/v1/betaGroups/g2/relationships/builds"])
        self.assertIn("A", line)
        self.assertIn("422", line)

    def test_403_on_groups_gives_up_at_once(self):
        c = Fake([], groups_error=403)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(len(c.gets), 1)
        self.assertIn("403", line)
        self.assertEqual(c.log, [])

    def test_403_on_builds_gives_up_at_once(self):
        class Forbidden(Fake):
            def get(self, path, params=None):
                if path == "/v1/builds":
                    raise tfq.ApiError(403, "FORBIDDEN")
                return super().get(path, params)
        c = Forbidden([group("g1", "A", False)])
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertIn("403", line)
        self.assertEqual(c.log, [])

    def test_gives_up_after_budget_when_build_never_appears(self):
        c = Fake([group("g1", "A", False)], states=(None,))
        code, line = self.go(c, budget=100)
        self.assertEqual(code, 1)
        self.assertIn("見つかったビルド 0 件", line)
        self.assertNotIn("b1", line)
        self.assertEqual(c.log, [])

    def test_groups_are_read_by_app_and_internal_only(self):
        c = Fake([group("g1", "A", False)])
        self.go(c)
        path, params = c.gets[0]
        self.assertEqual(path, "/v1/betaGroups")
        self.assertEqual(params["filter[app]"], "123")
        self.assertEqual(params["filter[isInternalGroup]"], "true")
        self.assertIn("hasAccessToAllBuilds", params["fields[betaGroups]"])

    def test_bad_arguments_fail_without_network(self):
        self.assertEqual(tfq.main(["--app-id", "abc", "--version", "1.5.16", "--build", "1"]), 1)


if __name__ == "__main__":
    unittest.main()
