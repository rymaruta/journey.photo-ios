#!/usr/bin/env python3
"""TestFlight に上げたビルドで、テスターへの知らせ（メールと TestFlight の通知）を止める（2026-12-16 owner「テストユーザに通知されるのやめて欲しい迷惑」）。

    python3 -I Tools/testflight-quiet.py --app-id 1234567890 --version 1.5.16 --build 1

呼ぶのは `.github/workflows/ios-testflight.yml` の「TestFlightへアップロード」。アップロードと同時に裏で走らせる。

## 2026-12-17 判断: 「処理中に切る」道は使えない。処理が終わってから、切ってから足す

- 事実（出荷の記録）: ビルドは**処理が終わる（VALID）まで `/v1/builds` の一覧に現れない**。
  1.5.16（run 2577）は、アップロード完了の約8分45秒後に VALID で初めて見つかった。1.5.17（run 2594）は、処理中も探す
  指定（`filter[processingState]`）を付けても、アップロード完了の約3分20秒後まで0件だった
  （この回の探索は、アップロードの前から始めた5分の枠が切れて終わった。処理の途中までしか見ていない）。
  処理中の詳細を読む道（`/v1/builds/{id}/buildBetaDetail`）は、ビルドの id が要るので使えない
- だから、処理が終わる前に `autoNotifyEnabled` は切れない。別の道:
  1. 内部グループの**自動配布**（`betaGroups.hasAccessToAllBuilds`。画面では「自動配布を有効にする」）が有効だと、
     Apple が処理の終わりに自動で配る。こちらからは止められないので、**待たずに警告して終わる**。owner が画面で切る
  2. 自動配布が無効なら、Apple は配らない。処理が終わったら、先に `autoNotifyEnabled=false` にして、切れたことを
     確かめてから、`POST /v1/betaGroups/{id}/relationships/builds` で内部グループに足す。外部グループには触らない
- 資料で確かめたこと（Apple の App Store Connect API）: `GET /v1/betaGroups`（`filter[app]`、`filter[isInternalGroup]`、
  `fields[betaGroups]` に `hasAccessToAllBuilds`、`limit` 最大200）。ビルドを足す `POST /v1/betaGroups/{id}/relationships/builds`
  は本文 `{"data":[{"type":"builds","id":…}]}`、成功は 204、失敗は 403・404・409・422・429。`PATCH /v1/buildBetaDetails/{id}`
  の本文は `data.type=buildBetaDetails`、`id`、`attributes`。Apple の help（内部テスターを足す）に
  「自動配布を有効にしていないと、ビルドを手で足す必要がある」とある
- **確かめていないこと**:
  - `hasAccessToAllBuilds` が画面の「自動配布を有効にする」と同じものか（Apple の `BetaGroup` の資料にこの項目の説明は無い。
    fastlane と他の人の記録からの推測）
  - 自動配布が有効なグループにこちらから足せるか（他の人の記録では 422 や画面の拒否）。足せなくても、有効なら足さずに終わる
  - `autoNotifyEnabled` は、Apple の資料では「外部グループに配られたときの招待を自動で送るか」の設定。
    **内部テスターへの知らせがこれで止まるか、内部グループに足した時に知らせが出るかは、資料では確かめられていない**
  - 処理が終わるまでの長さ（記録では約9分。待ちの上限は 25 分）
- 失敗しても上げることは止めない（呼ぶ側が警告にする）。鍵とビルドの id はログに出さない
- 長さ: 待つのは `--budget`（既定 1500 秒）。通信の再試行（最大約 93 秒の待ち＋各 60 秒の時間切れ）が重なっても、
  全体は `budget + 120` 秒で必ず終わる（`signal.alarm`）。409・423・429・5xx は予算の残るあいだ再試行し、403 などはすぐあきらめる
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
    """そのアプリの「版＋ビルド番号」のビルドと、その buildBetaDetail、見つけた件数を返す。まだ無ければ (None, None, 0)"""
    page = c.get("/v1/builds", {
        "filter[app]": app_id,
        "filter[version]": build,
        "filter[preReleaseVersion.version]": version,
        # 全部の状態を探す（FAILED、INVALID も見つけて早く終えるため。処理中のビルドは出ない記録）
        "filter[processingState]": STATES,
        "include": "buildBetaDetail",
        "fields[builds]": "version,processingState,buildBetaDetail",
        "fields[buildBetaDetails]": "autoNotifyEnabled,internalBuildState,externalBuildState",
        "limit": "5",
    })
    builds = page.get("data") or []
    if not builds:
        return None, None, 0
    b = builds[0]
    rel = ((b.get("relationships") or {}).get("buildBetaDetail") or {}).get("data") or {}
    detail = next((x for x in page.get("included") or []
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
    return b, detail, len(builds)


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


def with_retry(fn, deadline, clock, sleep, interval):
    """通信の失敗（409・423・429・5xx）は予算が残るあいだ送り直す。403 などはそのまま上へ出す"""
    while True:
        try:
            return fn()
        except ApiError as e:
            if not retryable(e) or clock() >= deadline:
                raise
            sleep(interval)


def run(c, app_id: str, version: str, build: str, budget: float, interval: float,
        clock=time.monotonic, sleep=time.sleep) -> tuple[int, str]:
    """(終わりのコード, まとめの1行) を返す。0=知らせを止めて配れた（または配る先が無い）・1=止められなかった／配らなかった

    1. 内部グループの自動配布を読む。**有効のグループがあれば、待たずに終わる**（Apple は処理が終わった瞬間に配って
       知らせるので、こちらからは止められない。owner が App Store Connect で切る）
    2. 自動配布が無効なら、処理が終わる（VALID）まで待つ（ビルドは処理が終わるまで一覧に現れない。1.5.16、1.5.17 の記録）
    3. VALID になったら、先に `autoNotifyEnabled=false` にして、切れたことを確かめてから、内部グループに足す。
       切れなかったときは足さない（足すと知らせが出るかもしれない）
    """
    deadline = clock() + budget
    label = f"{version} ({build})"
    wait = lambda fn: with_retry(fn, deadline, clock, sleep, interval)  # noqa: E731
    try:
        groups = wait(lambda: internal_groups(c, app_id))
    except ApiError as e:
        return 1, f"{label}: 内部グループを読めませんでした（{e.status} {e.codes}）。知らせは止めていません"
    auto = [g for g in groups if (g.get("attributes") or {}).get("hasAccessToAllBuilds") is not False]
    if auto:
        names = "、".join(clean_name((g.get("attributes") or {}).get("name")) for g in auto)
        return 1, (f"{label}: 内部グループの自動配布が有効なので、テスターへの知らせを止められません（{names}）。"
                   "App Store Connect の TestFlight で、対象の内部グループの「自動配布を有効にする」を切ってください")
    seen = "まだ一覧に出ていません"
    while True:
        try:
            b, detail, n = find_build(c, app_id, version, build)
            seen = f"見つかったビルド {n} 件、詳細 {'あり' if detail else 'なし'}"
            state = ((b or {}).get("attributes") or {}).get("processingState")
            if b is not None and state in ("FAILED", "INVALID"):
                return 1, f"{label}: ビルドの処理が済みませんでした（{state}）。グループには足していません"
            if b is not None and detail is not None and state == "VALID":
                return finish(c, label, b, detail, groups, wait)
        except ApiError as e:
            if not retryable(e):
                return 1, f"{label}: App Store Connect が断りました（{e.status} {e.codes}。{seen}）。グループには足していません"
            seen = f"直前の通信が {e.status} で失敗（{seen}）"
        if clock() >= deadline:
            return 1, (f"{label}: 決めた時間の内に処理が終わりませんでした（探した状態 {STATES}。{seen}）。"
                       "グループには足していません")
        sleep(interval)


def clean_name(name) -> str:
    return re.sub(r"[\x00-\x1f]", "", str(name or "名前なし"))[:40]


def finish(c, label, b, detail, groups, wait) -> tuple[int, str]:
    """処理が終わったビルドの知らせを切り、切れたあとで内部グループに足す"""
    if (detail.get("attributes") or {}).get("autoNotifyEnabled") is not False:
        res = wait(lambda: turn_off(c, detail["id"]))
        after = ((res.get("data") or {}).get("attributes") or {}).get("autoNotifyEnabled")
        if after is not False:
            return 1, f"{label}: 知らせを切れたことを確かめられなかったので、グループには足していません"
    failed = []
    for g in groups:
        try:
            wait(lambda g=g: add_to_group(c, g["id"], b["id"]))
        except (ApiError, Unsure) as e:
            failed.append(f"{clean_name((g.get('attributes') or {}).get('name'))}（{getattr(e, 'status', '届かず')}）")
    if failed:
        return 1, f"{label}: 知らせは切りましたが、次のグループには足せませんでした: {'、'.join(failed)}"
    if not groups:
        return 0, f"{label}: 知らせを切りました（足す内部グループがありません）"
    return 0, f"{label}: 知らせを切ってから、内部グループ {len(groups)} 件に足しました"


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-id", required=True, help="アプリの Apple ID（数字）")
    ap.add_argument("--version", required=True, help="表に出る版（例 1.5.16）")
    ap.add_argument("--build", required=True, help="ビルド番号（例 1）")
    ap.add_argument("--budget", type=float, default=1500.0, help="ビルドの処理が終わるのを待つ秒（記録では約9分。上げる処理と並行で待つ）")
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
    # 再試行（最大約93秒の待ち＋各60秒の時間切れ）が重なっても、全体は budget + 120 秒で終える
    signal.signal(signal.SIGALRM, on_alarm)
    signal.alarm(int(a.budget) + 120)
    try:
        with tempfile.TemporaryDirectory() as keydir:
            c = ascs.Asc(env["APP_STORE_CONNECT_ISSUER_ID"], env["APP_STORE_CONNECT_KEY_IDENTIFIER"],
                         env["APP_STORE_CONNECT_PRIVATE_KEY"], keydir)
            code, line = run(c, a.app_id, a.version, a.build, a.budget, a.interval)
    except ApiError as e:
        code, line = 1, f"App Store Connect が断りました: {e.status} {e.codes}"
    except (Unsure, Stop, SystemExit, TimeoutError) as e:
        code, line = 1, f"App Store Connect に届きませんでした（{e}）"
    signal.alarm(0)
    print(line if code == 0 else f"::warning::{line}")
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a", encoding="utf-8") as f:
            f.write(f"- {line}\n")
    return code


if __name__ == "__main__":
    sys.exit(main())
