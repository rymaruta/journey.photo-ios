#!/usr/bin/env python3
"""TestFlight に上げたビルドで、テスターへの知らせ（メールと TestFlight の通知）を止める（2026-12-16 owner「テストユーザに通知されるのやめて欲しい迷惑」）。

    python3 -I Tools/testflight-quiet.py --app-id 1234567890 --version 1.5.16 --build 1

呼ぶのは `.github/workflows/ios-testflight.yml` の「TestFlightへアップロード」。アップロードと同時に裏で走らせる。

## 2026-12-17 判断: 処理中に見えれば切る。見えなければ、処理が終わってから切って足す

- 記録: 1.5.16（run 2577）は、アップロード完了の約8分45秒後に VALID で初めて見つかった。1.5.17（run 2594）は、
  アップロード完了の約3分20秒後まで0件だった（探索の枠がアップロード前から数えて5分で切れた。処理の途中までしか見ていない）。
  **処理中にビルドが一覧に見えるかは、まだ分かっていない。** この版は、それが分かる材料（初めて見えた時刻・状態・詳細）を出す
- 流れ:
  1. 内部グループを読む（`GET /v1/betaGroups`。`hasAccessToAllBuilds` が false のグループだけ「自動配布が無効」とみなす）
  2. アップロード完了（`--done-file` ができた時刻。無ければ起動から `--allowance` 秒後）から `--budget` 秒（既定 900）まで探す。
     自動配布が有効でも待つ（処理中に見えれば間に合うため）
  3. **処理中（PROCESSING）に詳細も見えたら、その場で `autoNotifyEnabled=false`** にして、答えで確かめる
  4. **VALID で初めて見えたら間に合っていない。** 自動配布が有効なグループがあれば、画面で切るよう警告する。
     自動配布が無効のグループには、切ってから `POST /v1/betaGroups/{id}/relationships/builds` で足す
     （足すのは処理が終わってから。切れたことを確かめられなければ足さない）。外部グループには触らない
- 初めて見えた時刻（アップロード完了から何秒）、状態、詳細が一緒に見えたかを、実行のまとめに必ず出す（id は出さない）
- 待ちの起点: アップロード完了を、呼ぶ側が作る `--done-file`（`app-store-connect publish` が返った直後に作る）の時刻にする。
  `--testflight` の回は publish が処理の終わりまで返らないので作らず、起動から `--allowance` 秒後を起点にする
- 資料の裏取り（読んだ頁の URL。`https://developer.apple.com/tutorials/data/documentation/appstoreconnectapi/` の下。2026-12-17 に WebFetch で読んだ）:
  - 確かめた（`get-v1-betagroups.json`）: `GET /v1/betaGroups` の `filter[app]`、`filter[isInternalGroup]`、`fields[betaGroups]` に
    `hasAccessToAllBuilds`、`limit` は最大 200。`filter[hasAccessToAllBuilds]` は無い。**ページ送りの書き方は読んでいない**ので、
    内部グループが 200 を超えないこと（実際は数件）を前提にしている
  - 確かめた（`post-v1-betagroups-_id_-relationships-builds.json`、`betagroupbuildslinkagesrequest/data-data.dictionary.json`）:
    `POST /v1/betaGroups/{id}/relationships/builds` の本文は `{"data":[{"type":"builds","id":…}]}`（`type` は `builds`）。
    成功は 204、失敗は 400・401・403・404・409・422・429
  - 確かめた（`patch-v1-buildbetadetails-_id_.json`、`buildbetadetailupdaterequest/data-data.dictionary.json`）:
    `PATCH /v1/buildBetaDetails/{id}` の本文は `data.type=buildBetaDetails`、`data.id`、`data.attributes`。成功は 200。
    **`attributes` の中身（`autoNotifyEnabled`）は、その頁では読めていない**（`buildbetadetail/attributes-data.dictionary.json`
    で `BuildBetaDetail` の属性として `autoNotifyEnabled`（boolean）があるのは確かめた）
  - 確かめた（`get-v1-builds.json`）: `GET /v1/builds` の `filter[processingState]`（PROCESSING、FAILED、INVALID、VALID）、
    `filter[preReleaseVersion.version]`、`filter[version]`、`filter[app]`、`include` に `buildBetaDetail` と `preReleaseVersion`、
    `fields[preReleaseVersions]`。**`filter[processingState]` の既定値は、その頁に書かれていない**
  - 確かめていない: `GET /v1/builds/{id}/buildBetaDetail`（Apple の頁は読めていない。codemagic-cli-tools の
    `read_beta_detail` が同じ道を使っているのをソースで見ただけ）
  - 確かめた（`https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers`）:
    「自動配布を有効にしていないと、ビルドを手で足す必要がある」
- **確かめていないこと**:
  - 処理中にビルドと詳細が一覧に見えるか（上）
  - `hasAccessToAllBuilds` が画面の「自動配布を有効にする」と同じものか（Apple の資料に説明が無い。fastlane と他の人の記録からの推測）
  - 自動配布が有効なグループにこちらから足せるか（他の人の記録では 422）。有効なら足さない
  - `autoNotifyEnabled` は、Apple の資料では「外部グループに配られたときの招待を自動で送るか」の設定。
    **内部テスターへの知らせがこれで止まるか、内部グループに足した時に知らせが出るかは、資料では確かめられていない**
  - 処理が終わるまでの長さ（記録では約9分。待ちの上限は15分）
- 失敗しても上げることは止めない（呼ぶ側が警告にする）。鍵とビルドの id はログに出さない
- 長さ: 全体は `allowance + budget + 120` 秒を目安に、`signal.alarm` で打ち切る（python の起動から数える。
  アップロードが10分を超えると、`budget` の途中で切られうる）。`urlopen` の中の `TimeoutError` が `URLError` に包まれて再試行される
  ことがあるが、`run` の期限で終わる。通信の失敗の扱い: GET の 5xx と接続失敗は `Client.get` の中で再試行され、だめなら
  `SystemExit` になる。`run` はそれを `run` の期限まで続ける。ApiError の 409・423・429・5xx も期限まで再試行する。
  403 などはすぐあきらめる。POST（グループに足す）の 5xx は `Unsure` になり、再試行しない（そのグループの失敗として警告）。
  「初めて見えた時刻」の行は、`flush` して、`kill` や alarm で失われないようにする
"""
from __future__ import annotations

import argparse
import importlib.util
import os
import pathlib
import re
import signal
import sys
import tempfile
import time

_here = pathlib.Path(__file__).resolve()
_spec = importlib.util.spec_from_file_location("ascs", _here.with_name("asc-screenshots.py"))
ascs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ascs)
ApiError, Unsure, Stop = ascs.ApiError, ascs.Unsure, ascs.Stop


STATES = "PROCESSING,FAILED,INVALID,VALID"
RETRYABLE = (409, 423, 429)


def retryable(e: ApiError) -> bool:
    return e.status in RETRYABLE or e.status >= 500


def find_build(c, app_id: str, version: str, build: str) -> tuple[dict | None, dict | None, int]:
    """そのアプリの「版＋ビルド番号」のビルドと、その buildBetaDetail、見つけた件数を返す。まだ無ければ (None, None, 0)

    本物のテスターに影響する操作なので、絞りを信じきらず、返ってきたビルドの版とビルド番号を自分でも確かめる
    （違うビルドが混ざったら、無いものとして扱う）"""
    page = c.get("/v1/builds", {
        "filter[app]": app_id,
        "filter[version]": build,
        "filter[preReleaseVersion.version]": version,
        # 全部の状態を探す（FAILED、INVALID も見つけて早く終えるため。処理中のビルドは出ない記録）
        "filter[processingState]": STATES,
        "include": "buildBetaDetail,preReleaseVersion",
        "fields[builds]": "version,processingState,buildBetaDetail,preReleaseVersion",
        "fields[buildBetaDetails]": "autoNotifyEnabled,internalBuildState,externalBuildState",
        "fields[preReleaseVersions]": "version",
        "limit": "5",
    })
    included = page.get("included") or []
    mine = [b for b in page.get("data") or [] if is_this_build(b, included, version, build)]
    if not mine:
        return None, None, 0
    b = mine[0]
    rel = ((b.get("relationships") or {}).get("buildBetaDetail") or {}).get("data") or {}
    detail = next((x for x in included
                   if x.get("type") == "buildBetaDetails" and x.get("id") == rel.get("id")), None)
    if detail is None:
        # 一覧の中に詳細が無いときは、ビルドから直に読む（無ければ、まだ作られていない）
        try:
            one = c.get(f"/v1/builds/{b['id']}/buildBetaDetail",
                        {"fields[buildBetaDetails]": "autoNotifyEnabled,internalBuildState,externalBuildState"})
        except ApiError as e:
            if e.status != 404:
                raise
            one = {}
        detail = one.get("data") or None
    return b, detail, len(mine)


def is_this_build(b: dict, included: list, version: str, build: str) -> bool:
    """ビルド番号が合い、版が（読めるなら）合っているか。版が読めないときは、サーバーの絞りを信じる"""
    if str((b.get("attributes") or {}).get("version")) != build:
        return False
    pre = (((b.get("relationships") or {}).get("preReleaseVersion") or {}).get("data") or {}).get("id")
    pv = next((x for x in included if x.get("type") == "preReleaseVersions" and x.get("id") == pre), None)
    if pv is not None and str((pv.get("attributes") or {}).get("version")) != version:
        return False
    return True


def turn_off(c, detail_id: str) -> dict:
    body = {"data": {"type": "buildBetaDetails", "id": detail_id, "attributes": {"autoNotifyEnabled": False}}}
    return c.call("PATCH", f"/v1/buildBetaDetails/{detail_id}", body)


def internal_groups(c, app_id: str) -> list[dict]:
    """そのアプリの内部グループ（名前、自動配布の設定つき）。外部グループは見ない・触らない"""
    page = c.get("/v1/betaGroups", {
        "filter[app]": app_id,
        "filter[isInternalGroup]": "true",
        "fields[betaGroups]": "name,isInternalGroup,hasAccessToAllBuilds",
        "limit": "200",
    })
    # 絞りが効かなかったときのために、こちらでも内部だけに絞る
    return [g for g in page.get("data") or [] if (g.get("attributes") or {}).get("isInternalGroup") is True]


def add_to_group(c, group_id: str, build_id: str) -> None:
    c.call("POST", f"/v1/betaGroups/{group_id}/relationships/builds",
           {"data": [{"type": "builds", "id": build_id}]})


def say_now(text):
    print(text, flush=True)


def with_retry(fn, expired, clock, sleep, interval):
    """通信の失敗（409・423・429・5xx、`Client.get` が諦めた `SystemExit`）は、`expired()` になるまで送り直す。
    403 などはそのまま上へ出す"""
    while True:
        try:
            return fn()
        except ApiError as e:
            if not retryable(e) or expired():
                raise
        except SystemExit:
            if expired():
                raise
        sleep(interval)


def run(c, app_id: str, version: str, build: str, budget: float, interval: float,
        clock=time.monotonic, sleep=time.sleep, uploaded_at=lambda: None, allowance: float = 600.0,
        say=None) -> tuple[int, str]:
    """(終わりのコード, まとめの1行) を返す。0=知らせを止められた（または止める必要が無い）・1=止められなかった／配らなかった

    - 待ちの起点は**アップロード完了**（`uploaded_at()` が返す時刻。無ければ、起動から `allowance` 秒後）。そこから `budget` 秒まで探す
    - 内部グループの自動配布は、有効でも待つ（処理中に見えれば、間に合う）
    - **初めて見えた時刻（アップロード完了から何秒か）と状態、詳細が一緒に見えたか**を `say` とまとめに出す
    - 処理中（PROCESSING）に、詳細も見えたら、その場で `autoNotifyEnabled=false` にして、切れたことを確かめる
    - VALID で初めて見えたら間に合っていない。自動配布が有効なグループがあれば、警告する。
      自動配布が無効のグループには、切ってから足す（足すのは、処理が終わってからだけ）
    """
    say = say or say_now
    start = clock()
    wait_state = {"origin": None}

    def origin():
        if wait_state["origin"] is None:
            up = uploaded_at()
            if up is not None:
                wait_state["origin"] = up
            elif clock() - start >= allowance:
                wait_state["origin"] = start + allowance
        return wait_state["origin"]

    def ago(t):
        up = uploaded_at()
        if up is not None and wait_state["origin"] is not None:
            return f"アップロード後 {int(t - wait_state['origin'])} 秒"
        return f"起動から {int(t - start)} 秒（アップロード完了は確かめられていません）"

    def deadline_passed():
        o = origin()
        return o is not None and clock() >= o + budget

    def wait(fn):
        return with_retry(fn, deadline_passed, clock, sleep, interval)

    label = f"{version} ({build})"
    try:
        groups = wait(lambda: internal_groups(c, app_id))
    except ApiError as e:
        return 1, f"{label}: 内部グループを読めませんでした（{e.status} {e.codes}）。知らせは止めていません"
    manual = [g for g in groups if (g.get("attributes") or {}).get("hasAccessToAllBuilds") is False]
    auto = [g for g in groups if g not in manual]
    seen = "まだ一覧に出ていません"
    first = None  # 初めて見えた時の説明
    cut_early = False
    while True:
        try:
            b, detail, n = find_build(c, app_id, version, build)
            seen = f"見つかったビルド {n} 件、詳細 {'あり' if detail else 'なし'}"
            if b is not None:
                state = (b.get("attributes") or {}).get("processingState") or "?"
                if first is None:
                    first = f"初めて見えたのは{ago(clock())}、状態 {state}、詳細 {'あり' if detail else 'なし'}"
                    say(f"{label}: {first}")
                if state in ("FAILED", "INVALID"):
                    return 1, f"{label}: ビルドの処理が済みませんでした（{state}）。グループには足していません。{first}"
                if state == "PROCESSING" and detail is not None and not cut_early:
                    if not turn_off_confirmed(c, detail, wait):
                        return 1, f"{label}: 知らせを切れたことを確かめられませんでした。グループには足していません。{first}"
                    cut_early = True
                    if not manual:
                        return 0, f"{label}: 処理中にテスターへの自動の知らせを切りました（{ago(clock())}）。{first}"
                if state == "VALID" and detail is not None:
                    return finish(c, label, b, detail, manual, auto, wait, cut_early, first)
        except ApiError as e:
            if not retryable(e):
                return 1, f"{label}: App Store Connect が断りました（{e.status} {e.codes}。{seen}）。グループには足していません"
            seen = f"直前の通信が {e.status} で失敗（{seen}）"
        except SystemExit:
            # `Client.get` が何度引いても答えなかった。期限まで続ける
            seen = f"直前の通信が届きませんでした（{seen}）"
        if deadline_passed():
            return 1, (f"{label}: 決めた時間の内に処理が終わりませんでした（探した状態 {STATES}。{seen}）。"
                       f"グループには足していません。{first or 'ビルドは一度も見えませんでした'}")
        sleep(interval)


def clean_name(name) -> str:
    return re.sub(r"[\x00-\x1f]", "", str(name or "名前なし"))[:40]


def turn_off_confirmed(c, detail, wait) -> bool:
    """知らせを切って、切れたことを答えで確かめる（もう切れていれば書かない）"""
    if (detail.get("attributes") or {}).get("autoNotifyEnabled") is False:
        return True
    res = wait(lambda: turn_off(c, detail["id"]))
    return ((res.get("data") or {}).get("attributes") or {}).get("autoNotifyEnabled") is False


def finish(c, label, b, detail, manual, auto, wait, cut_early, first) -> tuple[int, str]:
    """処理が終わったビルドの知らせを切り（まだなら）、切れたあとで、自動配布が無効の内部グループに足す"""
    # 処理中に切っていても、足す直前に見直す（戻っていたら切り直す）
    if not turn_off_confirmed(c, detail, wait):
        return 1, f"{label}: 知らせを切れたことを確かめられなかったので、グループには足していません。{first}"
    failed = []
    for g in manual:
        try:
            wait(lambda g=g: add_to_group(c, g["id"], b["id"]))
        except (ApiError, Unsure) as e:
            failed.append(f"{clean_name((g.get('attributes') or {}).get('name'))}（{getattr(e, 'status', '届かず')}）")
    if failed:
        return 1, f"{label}: 知らせは切りましたが、次のグループには足せませんでした: {'、'.join(failed)}。{first}"
    if auto and not cut_early:
        names = "、".join(clean_name((g.get("attributes") or {}).get("name")) for g in auto)
        return 1, (f"{label}: 処理が終わるまでビルドが見えなかったので、間に合いませんでした。自動配布が有効な内部グループ"
                   f"（{names}）には、もう配られて知らせが出たかもしれません。App Store Connect の TestFlight で、"
                   f"対象の内部グループの「自動配布を有効にする」を切ってください。{first}")
    tail = f"内部グループ {len(manual)} 件に足しました" if manual else "足す内部グループはありません"
    head = "処理中に切り、処理が終わってから" if cut_early else "処理が終わってから切り、"
    return 0, f"{label}: {head}{tail}。{first}"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-id", required=True, help="アプリの Apple ID（数字）")
    ap.add_argument("--version", required=True, help="表に出る版（例 1.5.16）")
    ap.add_argument("--build", required=True, help="ビルド番号（例 1）")
    ap.add_argument("--budget", type=float, default=900.0, help="アップロード完了から、ビルドの処理が終わるのを待つ秒（記録では約9分）")
    ap.add_argument("--allowance", type=float, default=600.0,
                    help="アップロードが終わる（--done-file ができる）のを待つ秒。過ぎたら、そこから budget を数える")
    ap.add_argument("--done-file", default="", help="アップロードが終わったら、呼ぶ側が作るファイル。作られた時刻が待ちの起点")
    ap.add_argument("--interval", type=float, default=15.0)
    a = ap.parse_args(argv)
    if not re.fullmatch(r"\d+", a.app_id) or not re.fullmatch(r"\d+(\.\d+){1,3}", a.version) \
            or not re.fullmatch(r"\d+(\.\d+)*", a.build):
        print("::warning::テスターへの知らせを切る段: アプリの ID、版、ビルド番号の形が変です")
        return 1
    env = {k: os.environ.get(k, "") for k in
           ("APP_STORE_CONNECT_ISSUER_ID", "APP_STORE_CONNECT_KEY_IDENTIFIER", "APP_STORE_CONNECT_PRIVATE_KEY")}
    if not all(env.values()):
        print("::warning::テスターへの知らせを切る段: App Store Connect の鍵がありません")
        return 1
    def on_alarm(*_):
        raise TimeoutError("全体の制限時間")
    # 再試行（最大約93秒の待ち＋各60秒の時間切れ）が重なっても、全体は allowance + budget + 120 秒で終える
    signal.signal(signal.SIGALRM, on_alarm)
    signal.alarm(int(a.allowance + a.budget) + 120)

    def uploaded_at():
        """--done-file の作られた時刻を、単調時計の上の時刻にして返す（まだ無ければ None）"""
        if not a.done_file:
            return None
        try:
            return time.monotonic() - (time.time() - os.stat(a.done_file).st_mtime)
        except OSError:
            return None
    try:
        with tempfile.TemporaryDirectory() as keydir:
            c = ascs.Asc(env["APP_STORE_CONNECT_ISSUER_ID"], env["APP_STORE_CONNECT_KEY_IDENTIFIER"],
                         env["APP_STORE_CONNECT_PRIVATE_KEY"], keydir)
            code, line = run(c, a.app_id, a.version, a.build, a.budget, a.interval,
                             uploaded_at=uploaded_at, allowance=a.allowance)
    except ApiError as e:
        code, line = 1, f"App Store Connect が断りました: {e.status} {e.codes}"
    except (Unsure, Stop, SystemExit, TimeoutError) as e:
        code, line = 1, f"App Store Connect に届きませんでした（{e}）"
    signal.alarm(0)
    print(line if code == 0 else f"::warning::{line}", flush=True)
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"- {line}\n")
    return code


if __name__ == "__main__":
    sys.exit(main())
