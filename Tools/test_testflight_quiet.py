#!/usr/bin/env python3
"""`testflight-quiet.py`（TestFlight に上げたビルドのテスターへの知らせを止める・2026-12-17）の回帰テスト。ネット不要。

- 内部グループの自動配布が有効でも、処理が終わるまで探し続ける（処理中に見えれば間に合う）
- 初めて見えた時刻（アップロード完了から何秒）・状態・詳細の有無を、出力とまとめに出す
- 処理中に、詳細も見えたら、その場で autoNotifyEnabled=false にして、切れたことを確かめる
- VALID で初めて見えたら間に合っていない。自動配布が有効なら警告、無効なら「切ってから足す」（順番が逆だと落ちる）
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
    """GET /v1/betaGroups は groups を返す。GET /v1/builds は states を順に返す（None=まだ一覧に無い、
    "PROCESSING-nodetail"=ビルドは見えるが詳細は無い）。PATCH と POST は呼ばれた順に log へ記録する"""

    def __init__(self, groups, states=("VALID",), notify=True, patch_keeps_notify=True,
                 group_errors=None, groups_error=None, builds_error=None, mix=None, exit_first_gets=0, post_unsure=(),
                 revert_after_patch=False):
        self.mix, self.exit_first_gets, self.post_unsure = mix, exit_first_gets, set(post_unsure)
        self.revert_after_patch = revert_after_patch
        self.groups, self.states, self.notify = groups, list(states), notify
        self.patch_keeps_notify = patch_keeps_notify
        self.group_errors = group_errors or {}
        self.groups_error, self.builds_error = groups_error, builds_error
        self.gets, self.log, self.nodetail = [], [], False

    def get(self, path, params=None):
        self.gets.append((path, dict(params or {})))
        if path == "/v1/betaGroups":
            if self.groups_error:
                raise tfq.ApiError(self.groups_error, "FORBIDDEN")
            return {"data": self.groups}
        if path == "/v1/builds/b1/buildBetaDetail":
            if self.nodetail:
                raise tfq.ApiError(404, "NOT_FOUND")
            return {"data": {"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}}
        if self.builds_error:
            raise tfq.ApiError(self.builds_error, "FORBIDDEN")
        if self.exit_first_gets > 0:
            self.exit_first_gets -= 1
            raise SystemExit("NG: App Store Connect が何度引いても答えませんでした")
        state = self.states.pop(0) if len(self.states) > 1 else self.states[0]
        if state is None:
            return {"data": []}
        self.nodetail = state.endswith("-nodetail")
        state = state.replace("-nodetail", "")
        if self.pending_revert and state == "VALID":
            self.notify, self.pending_revert = True, False  # Apple が処理の終わりに「知らせる」に戻した、という想定
        mine = self.build("b1", "1", "1.5.16", state)
        data, included = [mine], [{"type": "preReleaseVersions", "id": "p1", "attributes": {"version": "1.5.16"}}]
        if not self.nodetail:
            included.append({"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}})
        wrong_build = self.build("b8", "2", "1.5.16", state)   # 同じ版の別のビルド番号
        wrong_pre = self.build("b9", "1", "1.5.15", state)     # 別の版の同じビルド番号
        included.append({"type": "preReleaseVersions", "id": "p0", "attributes": {"version": "1.5.15"}})
        wrong_pre["relationships"]["preReleaseVersion"]["data"]["id"] = "p0"
        if self.mix == "wrong_only":
            data = [wrong_build, wrong_pre]
        elif self.mix == "wrong_first":
            data = [wrong_build, wrong_pre, mine]
        return {"data": data, "included": included}

    def build(self, bid, number, pre, state):
        rel = {"buildBetaDetail": {"data": None if self.nodetail else {"type": "buildBetaDetails", "id": "d1"}},
               "preReleaseVersion": {"data": {"type": "preReleaseVersions", "id": "p1"}}}
        return {"type": "builds", "id": bid, "attributes": {"version": number, "processingState": state},
                "relationships": rel}

    def call(self, method, path, body=None):
        if method == "PATCH":
            self.log.append(("PATCH", path, body, self.states[0]))
            if self.patch_keeps_notify:
                self.notify = body["data"]["attributes"]["autoNotifyEnabled"]
            if self.revert_after_patch and len([x for x in self.log if x[0] == "PATCH"]) == 1:
                self.pending_revert = True
            return {"data": {"type": "buildBetaDetails", "id": "d1", "attributes": {"autoNotifyEnabled": self.notify}}}
        gid = path.split("/")[3]
        if gid in self.group_errors:
            raise tfq.ApiError(self.group_errors[gid], "X")
        if gid in self.post_unsure:
            raise tfq.Unsure("POST 503")
        # 足す時点で知らせが切れていること（順番が逆なら、ここで記録に残る）
        self.log.append(("POST", path, body, self.notify))
        return {}

    pending_revert = False

    def posts(self):
        return [x for x in self.log if x[0] == "POST"]

    def patches(self):
        return [x for x in self.log if x[0] == "PATCH"]


class Clock:
    def __init__(self):
        self.t = 0.0

    def now(self):
        return self.t

    def sleep(self, s):
        self.t += s


class QuietTests(unittest.TestCase):
    def go(self, c, budget=900, uploaded_at=0.0, allowance=600):
        clk = Clock()
        self.said = []
        # アップロード完了は、時計の 0 秒（uploaded_at=None なら、完了は分からない）
        up = (lambda: uploaded_at) if uploaded_at is not None else (lambda: None)
        return tfq.run(c, "123", "1.5.16", "1", budget, 20, clock=clk.now, sleep=clk.sleep,
                       uploaded_at=up, allowance=allowance, say=self.said.append)

    def test_cuts_while_processing_when_detail_is_visible(self):
        c = Fake([group("g1", "Auto", True)], states=(None, None, "PROCESSING"))
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([p[0] for p in c.log], ["PATCH"])
        self.assertEqual(c.patches()[0][3], "PROCESSING")  # 処理中に切った
        self.assertEqual(c.patches()[0][2], {"data": {"type": "buildBetaDetails", "id": "d1",
                                                      "attributes": {"autoNotifyEnabled": False}}})
        self.assertIn("処理中にテスターへの自動の知らせを切りました（アップロード後 40 秒）", line)

    def test_waits_even_when_auto_distribution_is_on(self):
        c = Fake([group("g1", "Auto", True)], states=(None, None, None, "PROCESSING"))
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len([g for g in c.gets if g[0] == "/v1/builds"]), 4)

    def test_first_seen_time_state_and_detail_are_reported(self):
        c = Fake([group("g1", "Auto", True)], states=(None, "PROCESSING"))
        _, line = self.go(c)
        self.assertEqual(len(self.said), 1)
        for text in (self.said[0], line):
            self.assertIn("初めて見えたのはアップロード後 20 秒", text)
            self.assertIn("状態 PROCESSING", text)
            self.assertIn("詳細 あり", text)
            self.assertNotIn("b1", text)

    def test_first_seen_without_detail_keeps_waiting_then_cuts(self):
        c = Fake([group("g1", "Auto", True)], states=("PROCESSING-nodetail", "PROCESSING-nodetail", "PROCESSING"))
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertIn("状態 PROCESSING、詳細 なし", self.said[0])
        self.assertEqual(len(c.patches()), 1)

    def test_valid_first_seen_with_auto_distribution_warns(self):
        c = Fake([group("g1", "Auto", True)], states=(None, None, "VALID"))
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertIn("間に合いませんでした", line)
        self.assertIn("「自動配布を有効にする」を切ってください", line)
        self.assertIn("状態 VALID", line)
        self.assertEqual(c.posts(), [])  # 有効なグループには足さない

    def test_valid_first_seen_with_manual_group_turns_off_then_adds(self):
        c = Fake([group("g1", "Manual", False), group("g2", "Other", False)], states=(None, "VALID"))
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["PATCH", "POST", "POST"])  # 切るのが先
        self.assertTrue(all(x[3] is False for x in c.posts()))  # 足した時点で切れている
        self.assertEqual(c.posts()[0][1], "/v1/betaGroups/g1/relationships/builds")
        self.assertEqual(c.posts()[0][2], {"data": [{"type": "builds", "id": "b1"}]})
        self.assertIn("2 件", line)

    def test_cut_while_processing_then_adds_only_after_valid(self):
        c = Fake([group("g1", "Manual", False)], states=("PROCESSING", "PROCESSING", "VALID"))
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["PATCH", "POST"])
        self.assertEqual(c.patches()[0][3], "PROCESSING")
        self.assertIn("処理中に切り", line)

    def test_does_not_add_while_processing(self):
        c = Fake([group("g1", "Manual", False)], states=("PROCESSING",))
        code, line = self.go(c, budget=100)
        self.assertEqual(code, 1)
        self.assertEqual(c.posts(), [])
        self.assertIn("処理が終わりませんでした", line)

    def test_already_off_adds_without_patch(self):
        c = Fake([group("g1", "Manual", False)], notify=False)
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["POST"])

    def test_does_not_add_when_turn_off_not_confirmed(self):
        c = Fake([group("g1", "Manual", False)], patch_keeps_notify=False)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.posts(), [])
        self.assertIn("足していません", line)

    def test_unknown_setting_is_treated_as_auto_on(self):
        c = Fake([group("g1", "Unknown", None)])
        code, _ = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.posts(), [])

    def test_no_internal_groups_only_turns_off(self):
        c = Fake([group("g9", "Ext", False, internal=False)])
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["PATCH"])
        self.assertIn("足す内部グループはありません", line)

    def test_failed_processing_stops_early(self):
        c = Fake([group("g1", "Manual", False)], states=("INVALID",))
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])
        self.assertIn("INVALID", line)

    def test_one_group_failing_does_not_raise_and_others_are_added(self):
        c = Fake([group("g1", "A", False), group("g2", "B", False)], group_errors={"g1": 422})
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual([x[1] for x in c.posts()], ["/v1/betaGroups/g2/relationships/builds"])
        self.assertIn("422", line)

    def test_403_on_groups_gives_up_at_once(self):
        c = Fake([], groups_error=403)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(len(c.gets), 1)
        self.assertIn("403", line)

    def test_403_on_builds_gives_up_at_once(self):
        c = Fake([group("g1", "A", False)], builds_error=403)
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertIn("403", line)
        self.assertEqual(c.log, [])

    def test_gives_up_after_budget_counted_from_upload(self):
        c = Fake([group("g1", "A", False)], states=(None,))
        code, line = self.go(c, budget=100)
        self.assertEqual(code, 1)
        self.assertEqual(len([g for g in c.gets if g[0] == "/v1/builds"]), 6)  # 0,20,...,100 秒
        self.assertIn("見つかったビルド 0 件", line)
        self.assertIn("一度も見えませんでした", line)
        self.assertEqual(c.log, [])

    def test_without_upload_time_counts_from_allowance(self):
        c = Fake([group("g1", "A", False)], states=(None,))
        code, line = self.go(c, budget=100, uploaded_at=None, allowance=60)
        self.assertEqual(code, 1)
        # 60 秒（allowance）+ 100 秒（budget）まで探す
        self.assertEqual(len([g for g in c.gets if g[0] == "/v1/builds"]), 9)

    def test_without_upload_time_says_so(self):
        c = Fake([group("g1", "Auto", True)], states=(None, "PROCESSING"))
        _, line = self.go(c, uploaded_at=None)
        self.assertIn("アップロード完了は確かめられていません", line)

    def test_groups_are_read_by_app_and_internal_only(self):
        c = Fake([group("g1", "A", False)])
        self.go(c)
        path, params = c.gets[0]
        self.assertEqual(path, "/v1/betaGroups")
        self.assertEqual(params["filter[app]"], "123")
        self.assertEqual(params["filter[isInternalGroup]"], "true")
        self.assertIn("hasAccessToAllBuilds", params["fields[betaGroups]"])

    def test_builds_are_asked_for_this_app_version_and_build_number(self):
        c = Fake([group("g1", "A", False)])
        self.go(c)
        params = [g[1] for g in c.gets if g[0] == "/v1/builds"][0]
        self.assertEqual(params["filter[app]"], "123")
        self.assertEqual(params["filter[version]"], "1")
        self.assertEqual(params["filter[preReleaseVersion.version]"], "1.5.16")

    def test_other_builds_in_the_answer_are_never_touched(self):
        # サーバーの絞りが効かず、別のビルド番号・別の版が返っても、書かない・足さない
        c = Fake([group("g1", "A", False)], mix="wrong_only")
        code, line = self.go(c, budget=60)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])
        self.assertIn("見つかったビルド 0 件", line)

    def test_picks_only_the_matching_build_among_several(self):
        c = Fake([group("g1", "A", False)], mix="wrong_first")
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(c.posts()[0][2], {"data": [{"type": "builds", "id": "b1"}]})

    def test_rechecks_notify_before_adding_when_cut_early(self):
        c = Fake([group("g1", "Manual", False)], states=("PROCESSING", "VALID"), revert_after_patch=True)
        code, _ = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual([x[0] for x in c.log], ["PATCH", "PATCH", "POST"])  # 戻っていたので切り直してから足す
        self.assertIs(c.posts()[0][3], False)

    def test_get_giving_up_with_system_exit_is_retried_until_deadline(self):
        c = Fake([group("g1", "Auto", True)], states=("PROCESSING",), exit_first_gets=3)
        code, line = self.go(c)
        self.assertEqual(code, 0)
        self.assertEqual(len(c.patches()), 1)

    def test_get_system_exit_forever_ends_at_deadline_without_raising(self):
        c = Fake([group("g1", "A", False)], exit_first_gets=10 ** 6)
        code, line = self.go(c, budget=60)
        self.assertEqual(code, 1)
        self.assertEqual(c.log, [])

    def test_post_unsure_is_a_warning_for_that_group_only(self):
        c = Fake([group("g1", "A", False), group("g2", "B", False)], post_unsure=("g1",))
        code, line = self.go(c)
        self.assertEqual(code, 1)
        self.assertEqual(len(c.posts()), 1)
        self.assertIn("A", line)

    def test_bad_arguments_fail_without_network(self):
        self.assertEqual(tfq.main(["--app-id", "abc", "--version", "1.5.16", "--build", "1"]), 1)


if __name__ == "__main__":
    unittest.main()
