#!/usr/bin/env python3
"""TestFlight に上げたビルドで、テスターへの知らせ（メールと TestFlight の通知）を切る（2026-12-16 owner「テストユーザに通知されるのやめて欲しい迷惑」）。

    python3 -I Tools/testflight-quiet.py --app-id 1234567890 --version 1.5.16 --build 1

呼ぶのは `.github/workflows/ios-testflight.yml` の「TestFlightへアップロード」。アップロードと同時に裏で走らせ、
ビルドが App Store Connect に現れたら（処理中のうちに）知らせの設定を切る。

- 切るのは、そのビルドの `buildBetaDetails.autoNotifyEnabled`（Apple の App Store Connect API。画面では
  「テスターに自動で通知」）。既定は「知らせる」で、こちらの上げ方（`app-store-connect publish`）は何も指定していなかった
- **処理が終わる前に切る。** 処理が終わると、自動配布のグループに配られ、その時に知らせが出る。
  処理が終わったあとに切れた回は、その回の知らせはもう出ているかもしれないので、警告で知らせる
- 🔴 **原因の見立てはまだ推測。** Apple の資料の本文は取れていない。直ったかどうかは、出荷の記録に
  「処理中にテスターへの自動の知らせを切りました」と出るまで分からない（出ずに「処理が終わっていました」なら、まだ遅れている）
- 2026-12-17 判断: 最初の出荷（1.5.16）で、切れたのは処理が終わったあと（VALID）だった。見立ては、`/v1/builds` に
  `filter[processingState]` を付けていなかったので、処理中のビルドが一覧に出てこなかった（fastlane の spaceship は
  PROCESSING,FAILED,INVALID,VALID の全部を明示して渡している）。この主張も確かめていない（Apple の資料に既定値の記載は無く、ログの時間と fastlane の渡し方からの推測）。
  全部の状態を渡し、`buildBetaDetail` は
  一覧の中に無ければ `/v1/builds/{id}/buildBetaDetail` で直に読む（codemagic-cli-tools はこの道で、処理中の詳細
  `internalBuildState=PROCESSING` を読んで待つ）。直したあとの出荷で確かめる（確かめていない）
- Apple の資料では `autoNotifyEnabled` は「外部グループに配られたときに招待を自動で送るか」の設定。
  内部グループへの通知がこれで止まるかは、資料からは確かめられていない
- 配る（グループに入る）ことは止めない。テスターは TestFlight アプリを開けば新しいビルドを入れられる
- 書くのは PATCH だけ（同じ値を何度送っても同じ）。鍵とビルドの id はログに出さない
- この段が失敗しても上げることは止めない（呼ぶ側が警告にする）
- 長さ: ビルドは上げる処理と並行で現れるので、待つのは `--budget`（既定 300 秒）だけ。通信の再試行
  （`Client.get` は最大約 93 秒の待ち＋各 60 秒の時間切れ）を足しても、全体は `budget + 120` 秒で必ず終わる（`signal.alarm`）
- 一覧の取得と PATCH の 409・429・5xx は予算の残るあいだ再試行する。403 など再試行しても直らないものは、すぐあきらめる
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
        # 付けないと処理中のビルドが一覧に出ず、VALID になってから見つかる（2026-12-17 判断。上の注記）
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


def run(c, app_id: str, version: str, build: str, budget: float, interval: float,
        clock=time.monotonic, sleep=time.sleep) -> tuple[int, str]:
    """(終わりのコード, まとめの1行) を返す。0=切れた（または切れていた）・1=切れなかった"""
    deadline = clock() + budget
    label = f"{version} ({build})"
    seen = "まだ一覧に出ていません"
    while True:
        try:
            b, detail, n = find_build(c, app_id, version, build)
            seen = f"見つかったビルド {n} 件、詳細 {'あり' if detail else 'なし'}"
            if b is not None and detail is not None:
                return finish(c, app_id, version, build, label, b, detail)
        except ApiError as e:
            if not retryable(e):
                return 1, f"{label}: App Store Connect が断りました（{e.status} {e.codes}。{seen}）"
            seen = f"直前の通信が {e.status} で失敗（{seen}）"
        if clock() >= deadline:
            return 1, (f"{label}: 決めた時間の内に切れませんでした（探した状態 {STATES}。{seen}）")
        sleep(interval)


def finish(c, app_id, version, build, label, b, detail) -> tuple[int, str]:
    """見つかったビルドで知らせを切る。通信の失敗（ApiError）は上へ出し、run が再試行するか決める"""
    state = (b.get("attributes") or {}).get("processingState") or "?"
    attrs = detail.get("attributes") or {}
    if attrs.get("autoNotifyEnabled") is False:
        return 0, f"{label}: テスターへの自動の知らせは切れています（処理の状態 {state}）"
    res = turn_off(c, detail["id"])
    after = ((res.get("data") or {}).get("attributes") or {}).get("autoNotifyEnabled")
    if after is not False:
        # 答えに値が無ければ読み直して確かめる
        _, again, _ = find_build(c, app_id, version, build)
        after = ((again or {}).get("attributes") or {}).get("autoNotifyEnabled")
    if after is not False:
        return 1, f"{label}: テスターへの知らせを切ろうとしましたが、切れたことを確かめられませんでした"
    if state == "PROCESSING":
        return 0, f"{label}: 処理中にテスターへの自動の知らせを切りました（配信はそのまま）"
    return 0, (f"{label}: テスターへの自動の知らせを切りましたが、切った時には処理が終わっていました（{state}）。"
               "この回の知らせは出たかもしれません")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--app-id", required=True, help="アプリの Apple ID（数字）")
    ap.add_argument("--version", required=True, help="表に出る版（例 1.5.16）")
    ap.add_argument("--build", required=True, help="ビルド番号（例 1）")
    ap.add_argument("--budget", type=float, default=300.0, help="ビルドが現れて切れるのを待つ秒（上げる処理と並行なので短くてよい）")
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
