#!/usr/bin/env python3
"""App Store Connect の申請用の版をそろえて、審査に出す（2026-11-25・札 #604）。

    python3 -I Tools/asc-submit.py --version 1.2.6 [--apply] [--no-submit]

呼ぶのは `.github/workflows/asc-submit.yml`（手で流す）。owner は iPhone しか無く、App Store Connect の Web は
iPhone では版の文・ビルド・審査の情報を入れにくいので、CI から入れる（owner 2026-11-25 承認）。

**既定は下見（dry-run）。** それぞれ「今の値 → 入れる値」を出すだけで、何も書かない。`--apply` のときだけ書く。
`--no-submit` は、版をそろえるところまでで止め、審査には出さない（画面写真を入れる前に版を作るときに使う）。

🔴 守ること
  - 相手にするのは、まだ公開されていない申請用の版（PREPARE_FOR_SUBMISSION・DEVELOPER_REJECTED など）だけ。
    公開中（READY_FOR_SALE）や審査中の版には絶対に書かない。書き込みのたびに、行き先と中身に
    その版の id が入っていないかを見て、入っていたら止める（`Writer`）。書く直前にも版の状態を読み直す
  - 審査用のアカウントのパスワードは読むだけ（在るかどうかを見る）。上書きしない・ログに出さない。
    審査の情報に送るのは notes の欄だけ
  - 鍵・アップロードの URL・審査用のアカウントの名前はログに出さない
  - 画面写真はここでは上げない（絵は Mac の storeShots の回の中にしか無い。`Tools/asc-screenshots.py`）。
    ここでは、そろっているかを `asc-screenshots.py` の読み方で確かめ、そろっていなければ審査に出さない
  - POST は送り直さない（届いたか分からなければ読み直す）。PATCH だけ送り直す（`asc-screenshots.py` の `Asc`）

すること（順に）
  1. 申請用の版: 無ければ作る（POST /v1/appStoreVersions）。版の名前が違えば直す（PATCH versionString）
  2. 説明（description）、キーワード（keywords）、新機能の説明（whatsNew）、プロモーションテキスト（promotionalText）を
     日本語と英語で入れる（PATCH /v1/appStoreVersionLocalizations/{id}・1つの PATCH に1つの欄）。文は
     `docs/APP_STORE_METADATA.md` の ```asc:<欄>:<言語> の囲みから読む（`listing_texts`・2026-12-02）。
     抜け・二重・字数の超え・説明に利用規約とプライバシーポリシーのリンクが無い、のどれかなら何も読まずに止める
  3. ビルド: その版の、処理済み（VALID）で期限の切れていない最新のビルドを選ぶ（PATCH …/relationships/build）
  4. 審査の情報の Notes（`docs/APP_REVIEW.md` の「英語（貼る）」）を入れる（PATCH /v1/appStoreReviewDetails/{id}・notes だけ）
  5. 配り方（`--rollout`）。既定の phased は段階的リリース（7日）を付ける（無ければ POST /v1/appStoreVersionPhasedReleases・
     `docs/APP_REVIEW.md` の推奨）。all は一度に全員へ配る: 付けず、付いていれば外す
     （DELETE /v1/appStoreVersionPhasedReleases/{id}）。外れていると読み直して確かめるまで審査に出さない（2026-12-22）
     `--release after_approval|manual` を渡したときだけ、承認のあとの公開の仕方（releaseType）も合わせる
     （PATCH /v1/appStoreVersions/{id}・2026-12-14）。渡さなければ今の値のまま
  6. 定期購入が「提出の準備ができた」なら、版と一緒に審査に出す（POST /v1/subscriptionSubmissions）。
     先に、進んでいる審査の申請が無いかを見る（版を出せないのに定期購入だけ出さない）。初めての定期購入を
     単独で出すのは止める（Apple の決まりで版と一緒にしか出せない）。販売をやめた定期購入は問題として出す
  7. 審査に出す: reviewSubmissions を作り（下書きがあれば使い回す）、版を足して、submitted=true
     （6 の定期購入は、7 で版を足した後・submitted の前に出す。2026-12-03 判断）
  下見では、さらに読むだけで確かめる: 説明文（入れる文。入れない言語は今の文）の利用規約のリンクか EULA の欄、
  プライバシーポリシーの URL、定期購入でない課金の商品（`listing_problems`）
  使う口は Apple の App Store Connect API の文書（appStoreVersions・appStoreVersionLocalizations・builds・
  appStoreReviewDetails・appStoreVersionPhasedReleases・subscriptionSubmissions・reviewSubmissions・reviewSubmissionItems）
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import pathlib
import re
import sys
import tempfile
import time
import urllib.error
import urllib.request

_here = pathlib.Path(__file__).resolve()
_spec = importlib.util.spec_from_file_location("ascs", _here.with_name("asc-screenshots.py"))
ascs = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ascs)
Stop, Unsure, ApiError, tfc = ascs.Stop, ascs.Unsure, ascs.ApiError, ascs.tfc

REVIEW_DOC = _here.parent.parent / "docs" / "APP_REVIEW.md"
METADATA_DOC = _here.parent.parent / "docs" / "APP_STORE_METADATA.md"
# 版の言語ごとに入れる欄: (欄の名前, 画面の呼び名, 字数の上限)。順に1欄ずつ PATCH する。
# 文は `docs/APP_STORE_METADATA.md` の ```asc:<欄>:<言語> の囲みから読む（2026-12-02・文を二重に持たない）
LOCALE_FIELDS = (("description", "説明", 4000), ("keywords", "キーワード", 100),
                 ("whatsNew", "新機能の説明", 4000), ("promotionalText", "プロモーションテキスト", 170))
LISTING_LOCALES = ("ja", "en-US")
REQUIRED_LOCALE = "ja"  # 主要言語。無ければ止める。ほかの言語は版に在るものだけ入れる（作らない）

# 書いてよい版の状態（まだ公開されていない申請用）
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# もう審査に出ている状態（何も書かずに知らせて終える）
SUBMITTED = {"WAITING_FOR_REVIEW", "IN_REVIEW", "READY_FOR_REVIEW", "WAITING_FOR_EXPORT_COMPLIANCE"}
# 審査の申請（reviewSubmissions）のうち、進んでいるもの。これがあると新しく出さない
OPEN_SUBMISSION = {"WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES", "CANCELING", "COMPLETING"}
# 定期購入の状態のうち、そのままでよいもの。販売をやめた状態（DEVELOPER_REMOVED_FROM_SALE・REMOVED_FROM_SALE）は
# 入れない（2026-11-26 判断）: 審査の人は Pro を買えず、2.1(b)「課金の商品が見つからない」で差し戻される。問題として出す
SUB_OK = {"APPROVED", "WAITING_FOR_REVIEW", "IN_REVIEW", "PENDING_BINARY_APPROVAL"}
SUB_REMOVED = {"DEVELOPER_REMOVED_FROM_SALE", "REMOVED_FROM_SALE"}
# 利用規約（EULA）のリンク。説明文にこれが無く、App Store Connect の EULA の欄も空なら警告（審査の 3.1.2）
TERMS_URL = "journey-photo.com/terms"
# 説明文の末尾に置くプライバシーポリシーのリンク（`listing_texts` が見る）
PRIVACY_URL = "journey-photo.com/privacy"
MAX_TEXT = 4000
# 承認のあとの公開の仕方（`--release` の値 → App Store Connect の releaseType）。2026-12-14
RELEASE_TYPES = {"after_approval": "AFTER_APPROVAL", "manual": "MANUAL"}
# 配り方（`--rollout`）。2026-12-22
ROLLOUTS = ("phased", "all")
RELEASE_LABELS = {"AFTER_APPROVAL": "承認されたら自動で公開", "MANUAL": "承認のあと手で公開",
                  "SCHEDULED": "日時を決めて公開"}


# ---- 文 -------------------------------------------------------------------------------------

def review_notes(path: pathlib.Path = REVIEW_DOC) -> str:
    """`docs/APP_REVIEW.md` の「### 英語（貼る）」の直後の ``` の中身。"""
    text = path.read_text(encoding="utf-8")
    m = re.search(r"^### 英語（貼る）\s*\n+```[^\n]*\n(.*?)\n```", text, re.S | re.M)
    if not m:
        raise Stop("docs/APP_REVIEW.md に「英語（貼る）」の Notes が見つかりません")
    notes = m.group(1).strip()
    if not notes or len(notes) > MAX_TEXT:
        raise Stop(f"審査の Notes の長さが {len(notes)} 字です（1〜{MAX_TEXT} 字）")
    return notes


# ```asc:<欄>:<言語> の囲み（行の頭から。閉じも行の頭の ```）
_LISTING_BLOCK = re.compile(r"^```asc:([A-Za-z]+):([A-Za-z-]+)[ \t]*\n(.*?)\n```[ \t]*$", re.S | re.M)


def listing_texts(path: pathlib.Path | None = None) -> dict[str, dict[str, str]]:
    """`docs/APP_STORE_METADATA.md` の ```asc:<欄>:<言語> の囲みを {欄: {言語: 文}} で返す（2026-12-02）。

    欄（`LOCALE_FIELDS`）と言語（`LISTING_LOCALES`）の組がどれか1つでも足りない・空・二重・知らない欄・
    字数の上限を超える、のどれかなら止める（何も書く前に）。キーワードとプロモーションテキストは1行。
    説明には利用規約とプライバシーポリシーのリンクが要る（定期購入の審査 3.1.2）。"""
    text = (path or METADATA_DOC).read_text(encoding="utf-8")
    limits = {f: (what, limit) for f, what, limit in LOCALE_FIELDS}
    out: dict[str, dict[str, str]] = {}
    for m in _LISTING_BLOCK.finditer(text):
        field, loc, body = m.group(1), m.group(2), m.group(3).strip()
        if field not in limits or loc not in LISTING_LOCALES:
            raise Stop(f"掲載の文に知らない囲み asc:{field}:{loc} があります（docs/APP_STORE_METADATA.md）")
        if loc in out.setdefault(field, {}):
            raise Stop(f"掲載の文の {limits[field][0]}（{loc}）が2つあります（docs/APP_STORE_METADATA.md）")
        out[field][loc] = body
    for field, (what, limit) in limits.items():
        for loc in LISTING_LOCALES:
            body = out.get(field, {}).get(loc, "")
            if not body:
                raise Stop(f"掲載の文の {what}（{loc}）がありません（docs/APP_STORE_METADATA.md の asc:{field}:{loc}）")
            if len(body) > limit:
                raise Stop(f"{what}（{loc}）が {limit} 字を超えています（{len(body)} 字）")
            if field in ("keywords", "promotionalText") and "\n" in body:
                raise Stop(f"{what}（{loc}）は1行にします")
        if field == "description":
            for loc, body in out[field].items():
                for url in (TERMS_URL, PRIVACY_URL):
                    if url not in body:
                        raise Stop(f"説明（{loc}）に {url} がありません（定期購入の審査 3.1.2）")
    return out


def short(text: str | None, n: int = 50) -> str:
    if not text:
        return "（空）"
    one = tfc.clean(text.replace("\n", " / "), n)
    return f"「{one}{'…' if len(text) > n else ''}」（{len(text)} 字）"


def vtuple(s: str) -> tuple[int, ...]:
    return tuple(int(x) for x in s.split("."))


# ---- 版の状態 -------------------------------------------------------------------------------

def states(v: dict) -> set[str]:
    return set(ascs.version_states(v.get("attributes") or {}))


def is_editable(v: dict) -> bool:
    st = states(v)
    return bool(st) and st <= EDITABLE


def is_submitted(v: dict) -> bool:
    return bool(states(v) & SUBMITTED)


def name_of(v: dict) -> str:
    return (v.get("attributes") or {}).get("versionString", "?")


class SubmitAsc(ascs.Asc):
    """`asc-screenshots.py` の `Asc` と同じ書き方。断られたとき（409 など）に、Apple の言う理由（detail と欄の名前）も残す。
    detail は「この欄が足りない」の類いで、鍵や審査用のアカウントの中身は入らない（それでも 200 字で切る）。"""

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        url = ascs.API + path
        data = json.dumps(body).encode() if body is not None else None
        retry = method == "PATCH"
        for attempt in range(5):
            req = urllib.request.Request(url, data=data, method=method, headers={
                "Authorization": f"Bearer {self.jwt()}", "Accept": "application/json",
                **({"Content-Type": "application/json"} if data is not None else {})})
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    raw = r.read()
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as e:
                if e.code == 429 or (retry and e.code >= 500):
                    time.sleep(2 ** attempt * 3)
                    continue
                if e.code >= 500:
                    raise Unsure(f"{method} {e.code}")
                codes, why = "", []
                try:
                    errs = json.load(e).get("errors", [])
                    codes = ",".join(sorted({x.get("code", "") for x in errs}))
                    for x in errs[:5]:
                        ptr = ((x.get("source") or {}).get("pointer") or "")
                        why.append(tfc.clean(f"{x.get('detail', '')} {ptr}".strip(), 200))
                        for ae in ((x.get("meta") or {}).get("associatedErrors") or {}).values():
                            for y in (ae or [])[:5]:
                                why.append(tfc.clean(f"{y.get('code', '')} {y.get('detail', '')}", 200))
                except Exception:
                    pass
                if e.code not in (401, 403):
                    for line in why:
                        print(f"   Apple の理由: {line}")
                raise ApiError(e.code, codes)
            except urllib.error.URLError:
                if not retry:
                    raise Unsure(f"{method} つながらない")
                time.sleep(2 ** attempt * 3)
        raise Stop("App Store Connect が何度送っても受け付けませんでした")


class Writer:
    """書き込みの関所。下見では何も通さない。公開中などの版の id が行き先か中身に入っていたら止める。"""

    def __init__(self, c, apply: bool, protected: set[str]):
        self.c, self.apply, self.protected = c, apply, set(protected)

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        if not self.apply:
            raise Stop("下見なのに書き込もうとしました（ここには来ないはず）。止めます")
        parts = set(path.split("?")[0].split("/"))
        blob = json.dumps(body or {})
        for pid in self.protected:
            if pid in parts or f'"{pid}"' in blob:
                raise Stop("公開中か審査中の版に書き込もうとしました。止めます（何も送っていません）")
        return self.c.call(method, path, body)


def recheck(c, vid: str, in_draft: bool = False) -> None:
    """書く直前に版の状態を読み直す（下見のあとで審査に出された・公開された版に触らない）。
    in_draft: 版をこちらの申請の下書きに足したあと。Apple はそこで版を READY_FOR_REVIEW にするので、それも通す
    （2026-12-03、1.3.11 の提出で、版を足したあとの定期購入の手前で止まった）"""
    v = c.get(f"/v1/appStoreVersions/{vid}",
              {"fields[appStoreVersions]": "versionString,appVersionState,appStoreState"})["data"]
    ok = EDITABLE | ({"READY_FOR_REVIEW"} if in_draft else set())
    if not (states(v) and states(v) <= ok):
        raise Stop(f"版 {name_of(v)} の状態が {'、'.join(sorted(states(v))) or '?'} に変わりました。書かずに止めます")


# ---- 読む -----------------------------------------------------------------------------------

def app_id(c, bundle_id: str) -> str:
    apps = c.get("/v1/apps", {"filter[bundleId]": bundle_id, "fields[apps]": "bundleId"})
    ids = [x["id"] for x in apps.get("data", []) if (x.get("attributes") or {}).get("bundleId") == bundle_id]
    if len(ids) != 1:
        raise Stop(f"App Store Connect に {bundle_id} のアプリが1つに決まりません（{len(ids)} 件）")
    return ids[0]


def all_versions(c, aid: str) -> list[dict]:
    return c.get_all(f"/v1/apps/{aid}/appStoreVersions", {
        "filter[platform]": "IOS", "limit": 200,
        "fields[appStoreVersions]": "versionString,appVersionState,appStoreState,platform,releaseType"})


def pick_target(versions: list[dict], version: str) -> tuple[dict | None, set[str], str]:
    """(申請用の版 か None, 書いてはいけない版の id, どうするか)。どうするか: use / rename / create / submitted"""
    if not re.fullmatch(r"\d+(\.\d+){1,3}", version):
        raise Stop(f"版の形が変です: {tfc.clean(version, 20)}（例 1.2.6）")
    protected = {v["id"] for v in versions if not is_editable(v)}
    same = [v for v in versions if name_of(v) == version]
    if len(same) > 1:
        raise Stop(f"版 {version} が {len(same)} 件あります（1つに決まらないので触りません）")
    if same and is_submitted(same[0]):
        return same[0], protected | {same[0]["id"]}, "submitted"
    if same and not is_editable(same[0]):
        raise Stop(f"版 {version} の状態は {'、'.join(sorted(states(same[0])))} です。"
                   "公開中・公開済みの版には書きません")
    newer_than = [name_of(v) for v in versions if not is_editable(v)
                  and re.fullmatch(r"\d+(\.\d+){1,3}", name_of(v)) and vtuple(name_of(v)) >= vtuple(version)]
    if newer_than:
        raise Stop(f"版 {version} は、もうある版（{', '.join(sorted(newer_than))}）より新しくありません")
    busy = [name_of(v) for v in versions if is_submitted(v)]
    if busy:
        raise Stop(f"別の版（{', '.join(busy)}）が審査に出ています。新しい版には触りません")
    editable = [v for v in versions if is_editable(v)]
    if len(editable) > 1:
        raise Stop(f"申請用の版が {len(editable)} 件あります（{', '.join(name_of(v) for v in editable)}）。"
                   "1つに決まらないので触りません")
    if not editable:
        return None, protected, "create"
    target = editable[0]
    return target, protected, ("use" if name_of(target) == version else "rename")


def latest_build(c, aid: str, version: str) -> dict:
    builds = c.get("/v1/builds", {
        "filter[app]": aid, "filter[preReleaseVersion.version]": version, "filter[processingState]": "VALID",
        "filter[expired]": "false", "sort": "-uploadedDate", "limit": 20,
        "fields[builds]": "version,uploadedDate,processingState,expired"}).get("data", [])
    ok = [b for b in builds if (b.get("attributes") or {}).get("processingState") == "VALID"
          and not (b.get("attributes") or {}).get("expired")]
    if not ok:
        raise Stop(f"版 {version} の処理済みのビルドが App Store Connect にありません（TestFlight に出てから）")
    return max(ok, key=lambda b: (b.get("attributes") or {}).get("uploadedDate") or "")


def build_label(b: dict | None) -> str:
    if not b:
        return "（選んでいない）"
    a = b.get("attributes") or {}
    return f"ビルド {a.get('version', '?')}（{(a.get('uploadedDate') or '?')[:16]} に上げた）"


def read_version(c, vid: str) -> dict:
    """版の中身（言語・ビルド・審査の情報・段階的リリース）。審査用のアカウントのパスワードは在るかどうかだけ残す。"""
    locs = c.get_all(f"/v1/appStoreVersions/{vid}/appStoreVersionLocalizations", {
        "fields[appStoreVersionLocalizations]": "locale,whatsNew,promotionalText,description,keywords", "limit": 50})
    build = c.get(f"/v1/appStoreVersions/{vid}/build", {"fields[builds]": "version,uploadedDate,processingState"}
                  ).get("data")
    try:
        rd = c.get(f"/v1/appStoreVersions/{vid}/appStoreReviewDetail").get("data")
    except ApiError as e:
        if e.status != 404:
            raise
        rd = None
    review = None
    if rd:
        a = rd.get("attributes") or {}
        review = {"id": rd["id"], "notes": a.get("notes") or "",
                  "required": bool(a.get("demoAccountRequired")),
                  "has_name": bool(a.get("demoAccountName")), "has_password": bool(a.get("demoAccountPassword")),
                  "has_contact": all(a.get(k) for k in ("contactFirstName", "contactLastName",
                                                        "contactPhone", "contactEmail"))}
        a.clear()  # パスワードを手元に残さない
    try:
        phased = c.get(f"/v1/appStoreVersions/{vid}/appStoreVersionPhasedRelease").get("data")
    except ApiError as e:
        if e.status != 404:
            raise
        phased = None
    release = (c.get(f"/v1/appStoreVersions/{vid}", {"fields[appStoreVersions]": "releaseType"}
                     ).get("data") or {}).get("attributes", {}).get("releaseType")
    return {"locales": {(x.get("attributes") or {}).get("locale"): {"id": x["id"], **(x.get("attributes") or {})}
                        for x in locs},
            "build": build, "review": review, "phased": phased, "release": release}


def read_subscriptions(c, aid: str) -> list[dict]:
    out = []
    for g in c.get_all(f"/v1/apps/{aid}/subscriptionGroups", {"limit": 50}):
        for s in c.get_all(f"/v1/subscriptionGroups/{g['id']}/subscriptions",
                           {"fields[subscriptions]": "productId,state", "limit": 50}):
            a = s.get("attributes") or {}
            out.append({"id": s["id"], "productId": a.get("productId", "?"), "state": a.get("state", "?"),
                        "group": g["id"]})
    return out


def safe(fn, what: str):
    """読むだけの確かめ用。読めなければ「読めませんでした」と出して None（下見を止めない）。"""
    try:
        return fn()
    except (ApiError, Unsure, urllib.error.URLError, KeyError, TypeError, ValueError) as e:
        print(f"   {what}: 読めませんでした（{tfc.clean(str(e), 80)}）")
        return None


def subscription_details(c, aid: str, subs: list[dict]) -> list[str]:
    """下見のときだけ: 定期購入ごとに、審査に出すのに要るものがそろっているかを読む（読むだけ・2026-11-25 札 #604）。

    審査の差し戻し 2.1(b)「Pro の商品が審査に出されていない」を受けて足した。今までは状態（MISSING_METADATA など）しか
    読まず、何が足りないかが分からなかった。読むのは Apple の App Store Connect API の文書の口
    （subscriptionLocalizations・prices・appStoreReviewScreenshot・subscriptionAvailability・
    subscriptionGroupLocalizations）。足りないものを文で返す（`::warning::` で出す）"""
    missing: list[str] = []

    for gid in sorted({x["group"] for x in subs if x.get("group")}):
        glocs = safe(lambda: c.get_all(f"/v1/subscriptionGroups/{gid}/subscriptionGroupLocalizations", {"limit": 50}),
                     "定期購入のグループの表示名")
        if glocs is not None:
            names = sorted((x.get("attributes") or {}).get("locale", "?") for x in glocs)
            print(f"   定期購入のグループの表示名: {len(names)} 言語（{', '.join(names) or 'なし'}）")
            if REQUIRED_LOCALE not in names:
                missing.append(f"定期購入のグループの表示名に {REQUIRED_LOCALE} がありません")
    for x in subs:
        pid, sid = x["productId"], x["id"]
        print(f"-- 定期購入 {pid}: {x['state']}")
        if x["state"] in SUB_REMOVED:
            missing.append(f"{pid}: 販売をやめています（{x['state']}）。審査の人が買えないので、App Store Connect で販売を戻す")
        locs = safe(lambda: c.get_all(f"/v1/subscriptions/{sid}/subscriptionLocalizations", {"limit": 50}), "表示名と説明")
        if locs is not None:
            names = sorted((y.get("attributes") or {}).get("locale", "?") for y in locs)
            print(f"   表示名と説明: {len(names)} 言語（{', '.join(names) or 'なし'}）")
            if REQUIRED_LOCALE not in names:
                missing.append(f"{pid}: 表示名と説明（{REQUIRED_LOCALE}）がありません")
        prices = safe(lambda: c.get(f"/v1/subscriptions/{sid}/prices", {"limit": 1}).get("data", []), "値段")
        if prices is not None:
            print(f"   値段: {'あり' if prices else 'なし'}")
            if not prices:
                missing.append(f"{pid}: 値段が決まっていません")
        # 中身が無い（data が null）と読めなかったを分けるため、答えをそのまま受ける
        shot_answer = safe(lambda: c.get(f"/v1/subscriptions/{sid}/appStoreReviewScreenshot"), "審査用の画面写真")
        if shot_answer is not None:
            shot = shot_answer.get("data")
            state = (((shot or {}).get("attributes") or {}).get("assetDeliveryState") or {}).get("state")
            print(f"   審査用の画面写真: {'なし' if not shot else state or 'あり'}")
            if not shot:
                missing.append(f"{pid}: 審査用の画面写真がありません（App Review に関する情報）")
            elif state and state != "COMPLETE":
                missing.append(f"{pid}: 審査用の画面写真が {state} です")
        # 決めていない定期購入は 404 が返る（2026-11-25 run 45664927348 で見た）。404 は「決まっていない」と読む
        def read_avail():
            try:
                return c.get(f"/v1/subscriptions/{sid}/subscriptionAvailability")
            except ApiError as e:
                if getattr(e, "status", None) == 404:
                    return {"data": None}
                raise
        avail_answer = safe(read_avail, "販売する国や地域")
        if avail_answer is not None:
            avail = avail_answer.get("data")
            print(f"   販売する国や地域: {'決まっている' if avail else '決まっていない'}")
            if not avail:
                missing.append(f"{pid}: 販売する国や地域が決まっていません")
    return missing


def listing_problems(c, aid: str, locales: dict | None, planned: dict[str, str] | None = None) -> list[str]:
    """下見のときだけ・読むだけ（2026-11-26 判断）: 審査で差し戻されやすい、アプリの情報の抜けを文で返す。

    - 利用規約: 版の説明文に `TERMS_URL` が無い言語があり、EULA の欄（endUserLicenseAgreement）も空（3.1.2）
    - プライバシーポリシーの URL（appInfoLocalizations.privacyPolicyUrl）が空の言語（5.1.1）
    - 定期購入でない課金の商品（inAppPurchasesV2）が1件以上（このアプリは Pro の定期購入だけ。アプリに無い商品は 2.1）
    `locales` は版の言語（`read_version` の locales）。版がまだ無い（None）ときは説明文を見ない。
    `planned` はこれから入れる説明文（言語 → 文）。入れる言語は、今の値ではなく入れる文で見る（2026-12-02）。"""
    out: list[str] = []

    def read_eula():
        try:
            return c.get(f"/v1/apps/{aid}/endUserLicenseAgreement").get("data")
        except ApiError as e:
            if getattr(e, "status", None) == 404:  # 決めていないと 404 のことがある
                return {}
            raise
    eula = safe(read_eula, "利用規約（EULA）の欄")
    if eula is not None:
        print(f"   利用規約（EULA）の欄: {'あり' if eula else 'なし（Apple の標準の規約）'}")
    if locales is not None and eula is not None and not eula:
        lacking = sorted(loc for loc, x in locales.items()
                         if TERMS_URL not in ((planned or {}).get(loc) or x.get("description") or ""))
        print(f"   説明文の利用規約のリンク（{TERMS_URL}）: "
              + (f"無い言語 {', '.join(lacking)}" if lacking else "すべての言語にあり"))
        if lacking:
            out.append(f"利用規約: 説明文（{', '.join(lacking)}）に {TERMS_URL} が無く、EULA の欄も空です。"
                       "説明文の最後にリンクを足す（docs/APP_STORE_METADATA.md）")

    infos = safe(lambda: c.get_all(f"/v1/apps/{aid}/appInfos", {"fields[appInfos]": "state,appStoreState", "limit": 10}),
                 "アプリの情報")
    for info in infos or []:
        a = info.get("attributes") or {}
        state = a.get("state") or a.get("appStoreState") or "?"
        if state == "REPLACED_WITH_NEW_INFO":
            continue
        locs = safe(lambda: c.get_all(f"/v1/appInfos/{info['id']}/appInfoLocalizations",
                                      {"fields[appInfoLocalizations]": "locale,privacyPolicyUrl", "limit": 50}),
                    "プライバシーポリシーの URL")
        if locs is None:
            continue
        empty = sorted((x.get("attributes") or {}).get("locale", "?") for x in locs
                       if not ((x.get("attributes") or {}).get("privacyPolicyUrl") or "").strip())
        print(f"   プライバシーポリシーの URL（アプリの情報 {state}）: "
              + (f"空の言語 {', '.join(empty)}" if empty else f"{len(locs)} 言語とも入っています"))
        if empty:
            out.append(f"プライバシーポリシーの URL が空です（{', '.join(empty)}・アプリの情報 {state}）")

    others = safe(lambda: c.get_all(f"/v1/apps/{aid}/inAppPurchasesV2",
                                    {"fields[inAppPurchases]": "productId,state,inAppPurchaseType", "limit": 50}),
                  "定期購入でないアプリ内課金")
    if others is not None:
        print(f"-- 定期購入でないアプリ内課金: {len(others)} 件")
        for y in others:
            a = y.get("attributes") or {}
            print(f"   {tfc.clean(a.get('productId') or '?', 80)}: {a.get('state', '?')}（{a.get('inAppPurchaseType', '?')}）")
        if others:
            out.append(f"定期購入でない課金の商品が {len(others)} 件あります。アプリで売っていないなら App Store Connect で消す"
                       "（審査でアプリに無い商品と言われる）")
    return out


def screenshot_problems(c, vid: str) -> list[str]:
    """主要言語の大型と中型の組に、1枚以上あって全部 COMPLETE か（`asc-screenshots.py` の読み方）。"""
    problems = []
    locales = {x["locale"]: x for x in ascs.read_locales(c, vid)}
    for loc_name, loc in sorted(locales.items()):
        for kind in ascs.TARGETS + ascs.OLD_IPHONE:
            shots = (loc["sets"].get(kind) or {}).get("shots") or []
            if not shots and kind not in ascs.TARGETS:
                continue
            done = sum(1 for x in shots if ((x.get("assetDeliveryState") or {}).get("state")) == "COMPLETE")
            names = "、".join(tfc.clean(x.get("fileName") or "?", 40) for x in shots)
            print(f"   画面写真 {loc_name} {ascs.LABEL.get(kind, kind)}: {len(shots)} 枚（COMPLETE {done} 枚）"
                  + (f" {names}" if names else ""))
            if loc_name == REQUIRED_LOCALE and kind in ascs.TARGETS:
                if not shots:
                    problems.append(f"画面写真: {loc_name} の{ascs.LABEL[kind]}の組が空です")
                elif done != len(shots):
                    problems.append(f"画面写真: {loc_name} の{ascs.LABEL[kind]}に COMPLETE でない絵が {len(shots) - done} 枚")
    if REQUIRED_LOCALE not in locales:
        problems.append(f"画面写真: 言語 {REQUIRED_LOCALE} がありません")
    return problems


def review_problems(review: dict | None) -> list[str]:
    if not review:
        return ["審査の情報（App Review に関する情報）がこの版にありません。審査用のアカウントを App Store Connect で入れてから"]
    out = []
    if not (review["required"] and review["has_name"] and review["has_password"]):
        out.append("審査用のアカウント（サインイン情報）が App Store Connect にありません")
    if not review["has_contact"]:
        out.append("審査の連絡先（名前・電話・メール）が App Store Connect にありません")
    return out


# ---- 計画と実行 -----------------------------------------------------------------------------

def plan_version(c, vid: str, aid: str, version: str, notes: str,
                 texts: dict[str, dict[str, str]], release: str | None = None,
                 rollout: str = "phased") -> tuple[list[dict], dict]:
    """版の中身について「今 → 入れる」の一覧。各項目: {"label", "now", "new", "method", "path", "body"}
    `texts` は `listing_texts()`（掲載の文）。1つの PATCH に1つの欄だけ入れる（ほかの欄はそのまま残る）"""
    cur = read_version(c, vid)
    steps = []
    if REQUIRED_LOCALE not in cur["locales"]:
        raise Stop(f"版に言語 {REQUIRED_LOCALE} がありません（言語はここでは作らない）")
    for field, what, limit in LOCALE_FIELDS:
        for loc, text in texts[field].items():
            if len(text) > limit:
                raise Stop(f"{what}（{loc}）が {limit} 字を超えています")
            have = cur["locales"].get(loc)
            if not have:
                print(f"   {what} {loc}: この版に言語が無いので入れません（作らない）")
                continue
            if (have.get(field) or "").strip() != text:
                steps.append({"label": f"{what} {loc}", "now": short(have.get(field)), "new": text,
                              "method": "PATCH", "path": f"/v1/appStoreVersionLocalizations/{have['id']}",
                              "body": {"data": {"type": "appStoreVersionLocalizations", "id": have["id"],
                                                "attributes": {field: text}}}})
            else:
                print(f"   {what} {loc}: もう入っています")
    build = latest_build(c, aid, version)
    if not cur["build"] or cur["build"]["id"] != build["id"]:
        steps.append({"label": "ビルド", "now": build_label(cur["build"]), "new": build_label(build),
                      "method": "PATCH", "path": f"/v1/appStoreVersions/{vid}/relationships/build",
                      "body": {"data": {"type": "builds", "id": build["id"]}}})
    else:
        print(f"   ビルド: もう {build_label(build)} を選んでいます")
    review = cur["review"]
    if review and review["notes"].strip() != notes:
        # 送るのは notes の欄だけ（審査用のアカウントのパスワードなど、ほかの欄は送らない＝そのまま残る）
        steps.append({"label": "審査の Notes", "now": short(review["notes"]), "new": short(notes, 60),
                      "method": "PATCH", "path": f"/v1/appStoreReviewDetails/{review['id']}",
                      "body": {"data": {"type": "appStoreReviewDetails", "id": review["id"],
                                        "attributes": {"notes": notes}}}})
    elif review:
        print("   審査の Notes: もう入っています")
    if review:
        print(f"   審査用のアカウント: サインインが必要 {'はい' if review['required'] else 'いいえ'}、"
              f"ユーザー名 {'あり' if review['has_name'] else 'なし'}、パスワード {'あり' if review['has_password'] else 'なし'}"
              f"（中身は出さない・上書きしない）、連絡先 {'あり' if review['has_contact'] else 'なし'}")
    if rollout == "all":
        if cur["phased"]:
            steps.append({"label": "段階的リリース", "now": "7日で段階的に配る", "new": "外す（一度に全員へ配る）",
                          "method": "DELETE", "path": f"/v1/appStoreVersionPhasedReleases/{cur['phased']['id']}",
                          "body": None})
        else:
            print("   段階的リリース: なし（一度に全員へ配る）")
    elif not cur["phased"]:
        steps.append({"label": "段階的リリース", "now": "なし", "new": "7日で段階的に配る（承認のあとで始まる）",
                      "method": "POST", "path": "/v1/appStoreVersionPhasedReleases",
                      "body": {"data": {"type": "appStoreVersionPhasedReleases",
                                        "attributes": {"phasedReleaseState": "INACTIVE"},
                                        "relationships": {"appStoreVersion": {
                                            "data": {"type": "appStoreVersions", "id": vid}}}}}})
    else:
        print(f"   段階的リリース: もうあります（{(cur['phased'].get('attributes') or {}).get('phasedReleaseState', '?')}）")
    now = RELEASE_LABELS.get(cur["release"] or "", cur["release"] or "?")
    want = RELEASE_TYPES.get(release or "")
    if want and cur["release"] != want:
        steps.append({"label": "承認のあとの公開", "now": now, "new": RELEASE_LABELS[want],
                      "method": "PATCH", "path": f"/v1/appStoreVersions/{vid}",
                      "body": {"data": {"type": "appStoreVersions", "id": vid, "attributes": {"releaseType": want}}}})
    else:
        print(f"   承認のあとの公開: {now}{'（変えない）' if not want else ''}")
    return steps, cur


def plan_subscriptions(subs: list[dict]) -> tuple[list[dict], list[str]]:
    steps, problems = [], []
    for s in subs:
        if s["state"] == "READY_TO_SUBMIT":
            steps.append({"label": f"定期購入 {s['productId']}", "now": s["state"], "new": "版と一緒に審査に出す",
                          "method": "POST", "path": "/v1/subscriptionSubmissions",
                          "body": {"data": {"type": "subscriptionSubmissions", "relationships": {
                              "subscription": {"data": {"type": "subscriptions", "id": s["id"]}}}}}})
        elif s["state"] in SUB_OK:
            print(f"   定期購入 {s['productId']}: {s['state']}（このまま）")
        elif s["state"] in SUB_REMOVED:
            problems.append(f"定期購入 {s['productId']} は販売をやめています（{s['state']}）。"
                            "審査の人が Pro を買えないので、App Store Connect で販売を戻す")
        else:
            problems.append(f"定期購入 {s['productId']} の状態が {s['state']} です（App Store Connect で直す）")
    return steps, problems


def first_subscription(subs: list[dict]) -> bool:
    """まだ1つも承認されていない（初めての定期購入）。Apple の決まりで、初めての定期購入は版と一緒にしか審査に出せない。"""
    return not any(s["state"] == "APPROVED" for s in subs)


# 定期購入の版と定期購入のグループの版のうち、申請の下書きに足してよい状態
PENDING_SUB_VERSION = {"PREPARE_FOR_SUBMISSION", "READY_FOR_REVIEW", "REJECTED", "DEVELOPER_REJECTED"}


def pending_version(w: Writer, c, list_path: str, vtype: str, rel: str, rtype: str, oid: str) -> str | None:
    """審査に出せる版の id。無ければ作る。承認済みの版しか無ければ None（足さなくてよい）。"""
    rows = c.get_all(list_path, {f"fields[{vtype}]": "state", "limit": 50})
    for r in rows:
        if (r.get("attributes") or {}).get("state") in PENDING_SUB_VERSION:
            return r["id"]
    if any((r.get("attributes") or {}).get("state") == "APPROVED" for r in rows):
        return None
    try:
        return w.call("POST", f"/v1/{vtype}", {"data": {"type": vtype, "relationships": {
            rel: {"data": {"type": rtype, "id": oid}}}}})["data"]["id"]
    except Unsure:
        raise Stop(f"{vtype} を作れたか分かりません（送り直していません）。流し直す")


def attach_first_subscriptions(w: Writer, c, vid: str, sid: str, subs: list[dict]) -> None:
    """初めての定期購入を、版と同じ申請の下書きに項目として足す（グループの版 → 定期購入の版の順）。
    2026-12-03 判断: POST /v1/subscriptionSubmissions は、初めての定期購入を
    「has no pending version for submission」（409）で断った。申請の下書きの項目（reviewSubmissionItems の
    subscriptionGroupVersion・subscriptionVersion）として足すのが、版と一緒に出す形"""
    items = c.get_all(f"/v1/reviewSubmissions/{sid}/items", {
        "fields[reviewSubmissionItems]": "subscriptionVersion,subscriptionGroupVersion", "limit": 200})
    have = set()
    for i in items:
        rels = i.get("relationships") or {}
        for key in ("subscriptionVersion", "subscriptionGroupVersion"):
            d = (rels.get(key) or {}).get("data") or {}
            if d.get("id"):
                have.add(d["id"])
    todo = []
    ready = [x for x in subs if x["state"] == "READY_TO_SUBMIT"]
    for gid in sorted({x["group"] for x in ready}):
        gv = pending_version(w, c, f"/v1/subscriptionGroups/{gid}/versions", "subscriptionGroupVersions",
                             "subscriptionGroup", "subscriptionGroups", gid)
        if gv:
            todo.append(("subscriptionGroupVersion", "subscriptionGroupVersions", gv, f"定期購入のグループ {gid}"))
    for x in ready:
        sv = pending_version(w, c, f"/v1/subscriptions/{x['id']}/versions", "subscriptionVersions",
                             "subscription", "subscriptions", x["id"])
        if sv:
            todo.append(("subscriptionVersion", "subscriptionVersions", sv, f"定期購入 {x['productId']}"))
    for key, vtype, oid, label in todo:
        if oid in have:
            print(f"   {label}: もう申請の下書きに入っています")
            continue
        recheck(c, vid, in_draft=True)
        try:
            w.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                key: {"data": {"type": vtype, "id": oid}}}}})
        except ApiError as e:
            # 2026-12-03: Apple はグループの版の項目を NOT_ALLOWED（409）で断った（1.3.11）。
            # グループは定期購入の版と一緒に審査されるので、足さずに進む。定期購入の版で断られたら止める
            if key == "subscriptionGroupVersion" and e.status == 409 and "NOT_ALLOWED" in str(e):
                print(f"   {label}: 項目としては足せません（Apple が受け付けない）。定期購入の版だけを足します")
                continue
            raise
        except Unsure:
            raise Stop(f"{label} を申請に足せたか分かりません（送り直していません）。流し直すと下書きを見て続けます")
        print(f"   申請に足しました: {label}")


def submit_subscriptions(w: Writer, c, vid: str, steps: list[dict], subs: list[dict], with_version: bool,
                         in_draft: bool = False, sid: str | None = None) -> None:
    """定期購入を審査に出す。初めての定期購入を、版を出さずに単独で出すのは止める（2026-11-26 判断）。"""
    if steps and first_subscription(subs) and not with_version:
        raise Stop("初めての定期購入は単独では審査に出せません。版と一緒に出す（submit=true で流す）")
    if steps and first_subscription(subs) and sid:
        attach_first_subscriptions(w, c, vid, sid, subs)
        return
    run_steps(w, c, vid, steps, in_draft=in_draft)


def print_steps(steps: list[dict]) -> None:
    if not steps:
        print("   変えるものはありません")
    for s in steps:
        print(f"-- {s['label']}")
        print(f"   今: {s['now']}")
        new = s["new"]
        if "\n" in new:
            print("   入れる:")
            for line in new.splitlines():
                print(f"     {line}")
        else:
            print(f"   入れる: {new}")


def run_steps(w: Writer, c, vid: str, steps: list[dict], in_draft: bool = False) -> None:
    for s in steps:
        recheck(c, vid, in_draft)
        try:
            w.call(s["method"], s["path"], s["body"])
        except Unsure:
            raise Stop(f"{s['label']}: App Store Connect が答えませんでした（送り直していません）。流し直す")
        print(f"   入れました: {s['label']}")


def ensure_version(w: Writer, c, aid: str, target: dict | None, how: str, version: str) -> str:
    if how == "rename":
        recheck(c, target["id"])
        w.call("PATCH", f"/v1/appStoreVersions/{target['id']}", {"data": {
            "type": "appStoreVersions", "id": target["id"], "attributes": {"versionString": version}}})
        print(f"   版の名前を {name_of(target)} から {version} に直しました")
        return target["id"]
    if how == "create":
        try:
            res = w.call("POST", "/v1/appStoreVersions", {"data": {
                "type": "appStoreVersions", "attributes": {"platform": "IOS", "versionString": version},
                "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})
            vid = res["data"]["id"]
        except Unsure:
            again = [v for v in all_versions(c, aid) if name_of(v) == version and is_editable(v)]
            if len(again) != 1:
                raise Stop(f"版 {version} を作れたか分かりません。ここで止めます")
            vid = again[0]["id"]
        print(f"   版 {version} を作りました")
        recheck(c, vid)
        return vid
    return target["id"]


def open_draft(c, aid: str) -> str | None:
    """審査の申請の下書き（READY_FOR_REVIEW）の id か None。進んでいる申請があれば止める。
    定期購入を出す前に呼ぶ（版を出せないのに定期購入だけ出してしまわないように・2026-11-26 判断）。"""
    subs = c.get_all("/v1/reviewSubmissions", {"filter[app]": aid, "filter[platform]": "IOS", "limit": 50,
                                               "fields[reviewSubmissions]": "state,platform"})
    states_ = [(s["id"], (s.get("attributes") or {}).get("state", "?")) for s in subs]
    busy = [st for _, st in states_ if st in OPEN_SUBMISSION]
    if busy:
        raise Stop(f"別の審査の申請が進んでいます（{'、'.join(sorted(set(busy)))}）。新しく出さずに止めます")
    draft = [sid for sid, st in states_ if st == "READY_FOR_REVIEW"]
    if len(draft) > 1:
        raise Stop("審査の申請の下書きが2つ以上あります。止めます")
    return draft[0] if draft else None


def draft_has_version(c, sid: str, vid: str) -> bool:
    items = c.get_all(f"/v1/reviewSubmissions/{sid}/items", {"include": "appStoreVersion", "limit": 50})
    return any((((i.get("relationships") or {}).get("appStoreVersion") or {}).get("data") or {}).get("id") == vid
               for i in items)


def prepare_submission(w: Writer, c, aid: str, vid: str, draft: str | None) -> str:
    """審査の申請の下書きを用意して版を足し、その id を返す（`open_draft` のあとで）。下書きがあれば使い回す。
    2026-12-03 判断: 定期購入（subscriptionSubmissions）は、版が入った下書きがあってから出す。
    先に出すと Apple が「has no pending version for submission」（409）で断る（1.3.11 の提出で起きた）"""
    recheck(c, vid)
    if draft:
        sid = draft
        has = draft_has_version(c, sid, vid)
        print("   審査の申請の下書きを使います" + ("（版はもう入っています）" if has else ""))
    else:
        try:
            sid = w.call("POST", "/v1/reviewSubmissions", {"data": {
                "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": aid}}}}})["data"]["id"]
        except Unsure:
            raise Stop("審査の申請を作れたか分かりません（送り直していません）。流し直すと下書きを使い回します")
        has = False
        print("   審査の申請を作りました")
    if not has:
        try:
            w.call("POST", "/v1/reviewSubmissionItems", {"data": {
                "type": "reviewSubmissionItems", "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": sid}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": vid}}}}})
        except Unsure:
            raise Stop("審査の申請に版を足せたか分かりません（送り直していません）。流し直す")
        print("   審査の申請に版を足しました")
    return sid


def finish_submission(w: Writer, c, vid: str, sid: str) -> str:
    """用意した申請を審査に出し、申請の状態を返す。"""
    recheck(c, vid, in_draft=True)
    w.call("PATCH", f"/v1/reviewSubmissions/{sid}", {"data": {
        "type": "reviewSubmissions", "id": sid, "attributes": {"submitted": True}}})
    after = c.get(f"/v1/reviewSubmissions/{sid}", {"fields[reviewSubmissions]": "state,submittedDate"})["data"]
    return (after.get("attributes") or {}).get("state", "?")


def resume_draft(c, aid: str, target: dict, protected: set[str], version: str) -> int:
    """版が申請の下書きに入ったまま（READY_FOR_REVIEW）止まった回の続き。定期購入を足して審査に出す。
    版の中身は書かない（下書きに入った版は Apple が書かせない）。2026-12-03 判断"""
    vid = target["id"]
    draft = open_draft(c, aid)
    if not draft or not draft_has_version(c, draft, vid):
        print(f"::error::版 {version} は READY_FOR_REVIEW ですが、申請の下書きに見当たりません。App Store Connect で確かめる")
        return 1
    print(f"   版 {version} はもう申請の下書きに入っています。続きから審査に出します")
    w = Writer(c, True, protected - {vid})
    subs = read_subscriptions(c, aid)
    sub_steps, sub_problems = plan_subscriptions(subs)
    if sub_problems:
        for p in sub_problems:
            print(f"::error::{p}")
        print("審査には出していません（上を直してから流し直す）")
        return 1
    print_steps(sub_steps)
    submit_subscriptions(w, c, vid, sub_steps, subs, with_version=True, in_draft=True, sid=draft)
    state = finish_submission(w, c, vid, draft)
    v = c.get(f"/v1/appStoreVersions/{vid}", {"fields[appStoreVersions]": "versionString,appVersionState,appStoreState"})
    print(f"== 審査に出しました: 申請 {state}、版 {version} {'、'.join(sorted(states(v['data'])))}")
    return 0


def run(c, a) -> int:
    notes = review_notes()
    texts = listing_texts()  # 文に抜けや字数の超えがあれば、App Store Connect を読む前に止める
    aid = app_id(c, a.bundle_id)
    versions = all_versions(c, aid)
    for v in versions:
        print(f"   App Store Connect の版 {name_of(v)}: {'、'.join(sorted(states(v))) or '?'}"
              + ("（書きません）" if not is_editable(v) else "（申請用）"))
    target, protected, how = pick_target(versions, a.version)
    mode = "" if a.apply else "（下見・何も書きません）"
    print(f"== 版 {a.version} を審査に出す準備{mode}")
    if how == "submitted":
        if a.apply and not a.no_submit and states(target) == {"READY_FOR_REVIEW"}:
            return resume_draft(c, aid, target, protected, a.version)
        print(f"版 {a.version} はもう審査に出ています（{'、'.join(sorted(states(target)))}）。何も書きません")
        return 0
    w = Writer(c, a.apply, protected)
    if how == "create":
        print(f"-- 申請用の版\n   今: なし\n   入れる: 版 {a.version} を作る")
    elif how == "rename":
        print(f"-- 申請用の版の名前\n   今: {name_of(target)}（{'、'.join(sorted(states(target)))}）\n   入れる: {a.version}")
    else:
        print(f"   申請用の版: {a.version}（{'、'.join(sorted(states(target)))}）")
    subs = read_subscriptions(c, aid)
    sub_steps, sub_problems = plan_subscriptions(subs)
    if not a.apply:
        # 定期購入の中身を先に読む（版のビルドが無くて下見が止まっても、課金の足りないものは見えるように）
        for m in subscription_details(c, aid, [x for x in subs if x["state"] not in SUB_OK]):
            print(f"::warning::{m}")
        if how == "create":
            print("   版がまだ無いので、版の中身（掲載の文・ビルド・審査の情報・画面写真）は作ってから読みます")
            for field, what, _ in LOCALE_FIELDS:
                for loc, text in texts[field].items():
                    print(f"-- {what} {loc}\n   今: （版が無い）\n   入れる: {short(text, 60)}")
            build = latest_build(c, aid, a.version)
            print(f"-- ビルド\n   今: （版が無い）\n   入れる: {build_label(build)}")
            print(f"-- 審査の Notes\n   入れる: {short(notes, 60)}")
            print(f"-- 配り方\n   入れる: {'一度に全員へ配る' if a.rollout == 'all' else '7日で段階的に配る'}")
            if a.release:
                print(f"-- 承認のあとの公開\n   入れる: {RELEASE_LABELS[RELEASE_TYPES[a.release]]}")
            print_steps(sub_steps)
            problems = (sub_problems + ["画面写真: 版がまだ無い（作ってから storeShots の回で入れる）"]
                        + listing_problems(c, aid, None))
        else:
            steps, cur = plan_version(c, target["id"], aid, a.version, notes, texts, a.release, a.rollout)
            print_steps(steps + sub_steps)
            problems = (sub_problems + review_problems(cur["review"]) + screenshot_problems(c, target["id"])
                        + listing_problems(c, aid, cur["locales"], texts["description"]))
        if problems:
            print("== このままでは審査に出せません（下見）")
            for p in problems:
                print(f"::warning::{p}")
        else:
            print("== 下見だけで終わりました。審査に出すときは apply=true で流し直す")
        return 0
    vid = ensure_version(w, c, aid, target, how, a.version)
    steps, _ = plan_version(c, vid, aid, a.version, notes, texts, a.release, a.rollout)
    print_steps(steps)
    run_steps(w, c, vid, steps)
    # 書いたあとに読み直して、審査に出せるかを確かめる
    cur = read_version(c, vid)
    problems = sub_problems + review_problems(cur["review"]) + screenshot_problems(c, vid)
    if not cur["build"]:
        problems.append("ビルドが選ばれていません")
    if a.rollout == "all" and cur["phased"]:
        problems.append("段階的リリースが外れていません（一度に全員へ配る指定）")
    if problems:
        for p in problems:
            print(f"::error::{p}")
        print("審査には出していません（上を直してから流し直す）")
        return 1
    if a.no_submit:
        print("版をそろえました。審査には出していません（submit=false）")
        if sub_steps and first_subscription(subs):
            print("::notice::定期購入も出していません。初めての定期購入は版と一緒に出す（submit=true で流す）")
        return 0
    draft = open_draft(c, aid)
    sid = prepare_submission(w, c, aid, vid, draft)
    print_steps(sub_steps)
    submit_subscriptions(w, c, vid, sub_steps, subs, with_version=True, in_draft=True, sid=sid)
    state = finish_submission(w, c, vid, sid)
    v = c.get(f"/v1/appStoreVersions/{vid}", {"fields[appStoreVersions]": "versionString,appVersionState,appStoreState"})
    print(f"== 審査に出しました: 申請 {state}、版 {a.version} {'、'.join(sorted(states(v['data'])))}")
    return 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--no-submit", action="store_true", help="版をそろえるだけで、審査には出さない")
    ap.add_argument("--bundle-id", default="com.journeyphoto.JourneyPhoto")
    ap.add_argument("--release", choices=sorted(RELEASE_TYPES), default=None,
                    help="承認のあとの公開の仕方（渡さなければ今のまま）")
    ap.add_argument("--rollout", choices=ROLLOUTS, default="phased",
                    help="承認のあとの配り方（phased は7日で段階的に、all は一度に全員へ）")
    a = ap.parse_args(argv)
    try:
        env = {k: os.environ.get(k, "") for k in
               ("APP_STORE_CONNECT_ISSUER_ID", "APP_STORE_CONNECT_KEY_IDENTIFIER", "APP_STORE_CONNECT_PRIVATE_KEY")}
        missing = [k for k, v in env.items() if not v]
        if missing:
            raise Stop(f"Secrets が足りません: {' '.join(missing)}")
        with tempfile.TemporaryDirectory() as keydir:
            c = SubmitAsc(env["APP_STORE_CONNECT_ISSUER_ID"], env["APP_STORE_CONNECT_KEY_IDENTIFIER"],
                         env["APP_STORE_CONNECT_PRIVATE_KEY"], keydir)
            return run(c, a)
    except Stop as e:
        print(f"::error::{e}")
        return 1
    except Unsure as e:
        print(f"::error::App Store Connect が書き込みに答えませんでした（{e}）。送り直していません。状態を確かめて流し直す")
        return 1
    except ApiError as e:
        hint = ""
        if e.status in (401, 403):
            hint = "（鍵が違う・鍵の役割が足りない。版を変えて審査に出すには App Manager 以上の鍵が要る）"
        elif e.status == 409:
            hint = "（App Store Connect が受け付けない変更。足りない欄・版の状態を App Store Connect で確かめる）"
        print(f"::error::App Store Connect が断りました: {e.status} {e.codes}{hint}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
