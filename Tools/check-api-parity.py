#!/usr/bin/env python3
"""アプリが叩く口と、api-user が生やしている口を突き合わせる。

Web 版（`rymaruta/photo-gallery`）は動き続ける。**追従を人の記憶に頼らない**
ための道具。見ているのは3つ:

  1. アプリが叩いているのに、サーバーに無い口   → 404 になる（**落とす**）
  2. 認証が要る口を、アプリが未認証で叩いている → 401 になる（**落とす**）
  3. サーバーにあるのに、アプリが使っていない口 → 未実装の一覧（参考）

    python3 Tools/check-api-parity.py ../photo-gallery

`photo-gallery` の場所は引数か環境変数 `PHOTO_GALLERY` で渡す。
無ければ「見ていない」と言って終わる（黙って緑にしない）。
"""
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent


def _branch_of(root) -> str:
    """相手の photo-gallery が今どのブランチか。読めなければそう言う。"""
    import subprocess
    try:
        out = subprocess.run(
            ["git", "-C", str(root), "rev-parse", "--abbrev-ref", "HEAD"],
            capture_output=True, text=True, timeout=10,
        )
        name = out.stdout.strip()
        return name or "ブランチを読めませんでした"
    except Exception:
        return "ブランチを読めませんでした"


def strip_interpolation(path: str) -> str:
    """Swift の文字列補間 `\(...)` を `{}` に潰す。

    **入れ子の括弧を数える。** `\(encoded(photoId))` を最初の `)` で切ると
    `{}）` のような残骸ができ、全部の口が「サーバーに無い」と誤報になる
    （実際に一度そうなった）。
    """
    out = []
    i = 0
    while i < len(path):
        if path.startswith("\\(", i):
            depth = 1
            i += 2
            while i < len(path) and depth > 0:
                if path[i] == "(":
                    depth += 1
                elif path[i] == ")":
                    depth -= 1
                i += 1
            out.append("{}")
            continue
        out.append(path[i])
        i += 1
    return "".join(out)


def normalize(path: str) -> str:
    """`/photos/{id}/like` と `/photos/\(encoded(photoId))/like` を同じ形にする。"""
    path = strip_interpolation(path)
    path = re.sub(r"\{[^}]*\}", "{}", path)      # serverless のパス変数
    return path.rstrip("/") or "/"


def server_endpoints(root: Path):
    """`api-user/serverless.yml` から (メソッド, パス, 認証が要るか) を拾う。

    user API の HTTP API に経路を足す別のスタック（`serverless.<名前>.yml`・部品の上限 500 のために分けた）も
    同じ口として読む。**読むのは user API の HttpApiId を取り込む設定だけ**（ほかの API に経路を足す設定を混ぜない）、
    正規表現は**ファイルごと**にかける（つなげると、ある設定の最後の口が次の設定の頭まで読み進む・2026-11-12 確かめ役）。
    """
    api_user = root / "api-user"
    files = [api_user / "serverless.yml"]
    for f in sorted(api_user.glob("serverless.*.yml")):
        if USER_API_IMPORT in f.read_text(encoding="utf-8"):
            files.append(f)
    endpoints = {}
    for f in files:
        endpoints.update(_routes_in(f))
    return endpoints


# httpApi の各項目は path → method → （あれば）authorizer の順で並ぶ
_ROUTE = re.compile(
    r"path:\s*(?P<path>\S+)\s*\n\s*method:\s*(?P<method>\w+)(?P<rest>(?:\s*\n(?!\s*- httpApi)[^\n]*)*)"
)


def _routes_in(f: Path):
    """1つの serverless の設定から (メソッド, パス) → 認証が要るか。**ファイルごと**に正規表現をかける。"""
    text = f.read_text(encoding="utf-8")
    # 関数の並び（`functions:`）の中だけを見る。`resources:` の中の字（認可の部品の名前など）を口の続きと読まない
    body = text.split("\nfunctions:\n", 1)[-1].split("\nresources:\n", 1)[0]
    out = {}
    for m in _ROUTE.finditer(body):
        out[(m.group("method").upper(), normalize(m.group("path")))] = "authorizer" in m.group("rest")
    return out


ADMIN_PREFIX = "/admin/"


def admin_endpoints(root: Path):
    """管理 API（`api/serverless.yml`・user API とは別の HTTP API）の `/admin/` 以下の口。

    管理画面（`AdminPhotoService`・2026-12-18）が叩く。**`/admin/` 以下だけ読む**——`/photos/{id}` など
    user API と同じ綴りの道を混ぜると、どちらの API の口か見分けがつかなくなる。
    ファイルが無いとき（環境の隣の photo-gallery は `api-user` などだけを部分で取る）は None
    （「見ていない」と言って飛ばす。サーバーに無いとは言わない）。
    """
    f = root / "api" / "serverless.yml"
    if not f.exists():
        return None
    return {k: v for k, v in _routes_in(f).items() if k[1].startswith(ADMIN_PREFIX)}


# 別のスタックが user API の HTTP API に経路を足すときに取り込む書き出しの名前
USER_API_IMPORT = "sls-photo-gallery-user-api-${sls:stage}-HttpApiId"


CALL = re.compile(
    r"api\.(?P<kind>authorized|authorizedVoid|anonymous)\(\s*\.(?P<method>get|post|put|patch|delete)\s*,\s*\"(?P<path>[^\"]+)\"",
    re.S,
)


def app_calls(root: Path):
    """サービス層が叩いている (メソッド, パス, 認証付きか) を拾う。"""
    calls = {}
    for file in (root / "Sources" / "JourneyPhoto" / "Services").glob("*.swift"):
        text = file.read_text(encoding="utf-8")
        for m in CALL.finditer(text):
            key = (m.group("method").upper(), normalize(m.group("path")))
            calls[key] = (m.group("kind") != "anonymous", file.name)
    return calls


def notification_kind_problems(root: Path):
    """お知らせの種別が、サーバーとアプリで揃っているか。

    **増えたときに気づけない。** `notify.ts` の union に種別が足されても、
    アプリ側の `Kind` に無ければ復号は通り（`Kind?` なので nil になる）、
    一覧に**高さゼロの空の行**が並ぶだけになる——落ちも警告も出ない。
    """
    notify = (root / "api-user" / "src" / "notify.ts").read_text(encoding="utf-8")
    found = re.search(r'type:\s*((?:"\w+"\s*\|?\s*)+);', notify)
    if not found:
        return ["notify.ts から通知の種別を読み取れませんでした（書き方が変わった？）"]

    server_kinds = set(re.findall(r'"(\w+)"', found.group(1)))
    swift = (HERE / "Sources/JourneyPhoto/Services/NotificationService.swift").read_text(encoding="utf-8")
    # **`case` の行をぜんぶ読む。** 1行目の `case like, comment, …` だけを読んでいたので、
    # 注記付きで別の行に足した種別（`case inspired`・2026-10-14）を「知らない」と誤報した
    body = re.search(r"enum Kind: String, Decodable \{(.*?)\n    \}", swift, re.S)
    app_kinds = set()
    if body:
        for line in body.group(1).split("\n"):
            m = re.match(r"\s*case ([^/\n]+)", line)
            if m:
                app_kinds |= {k.strip() for k in m.group(1).split(",") if k.strip()}

    out = []
    for kind in sorted(server_kinds - app_kinds):
        out.append(f"お知らせの種別 {kind} をアプリが知りません"
                   f"（一覧に空の行が出ます。NotificationService の Kind と summary に足してください）")
    # プッシュにだけ来る種別（一覧の型 `notify.ts` には無いのが正しい）。
    # `light`＝光と天気の知らせ（`lightForecast.ts` の `alertOne`・2026-10-09）
    push_only = {"light"}
    for kind in sorted(app_kinds - server_kinds - push_only):
        out.append(f"お知らせの種別 {kind} はサーバーに無くなりました（NotificationService から外してください）")
    return out




# ---- 決まった選択肢の突き合わせ ------------------------------------------
#
# **「同じ並び」とコメントに書くだけでは守られない。** 片方を直した回に
# もう片方が置き去りになる。実際 `PushToken.isValid` は「サーバーと同じ
# 判定」と書いてありながら全角を通していた（`isHexDigit` の罠）。
# 並びが割れると、タグ・カテゴリのスラッグが分かれて集約ページが割れ、
# 通報は 400 で返る。

def _quoted(text: str) -> list:
    return re.findall(r'"([^"]+)"', text)


def _ts_list(path, name):
    """`export const NAME ... = [ ... ]` の中の文字列を順番どおりに。"""
    if not path.exists():
        return None
    m = re.search(rf"export const {name}[^=]*=\s*\[(.*?)\]", path.read_text(encoding="utf-8"), re.S)
    return _quoted(m.group(1)) if m else None


def _swift_list(path, name):
    """`static let NAME = [ ... ]` の中の文字列を順番どおりに。"""
    if not path.exists():
        return None
    m = re.search(rf"static let {name}\s*=\s*\[(.*?)\]", path.read_text(encoding="utf-8"), re.S)
    return _quoted(m.group(1)) if m else None


def choice_problems(root) -> list:
    problems = []
    checks = [
        ("タグの選択肢",
         _ts_list(root / "lib/utils/tagChoices.ts", "TAG_CHOICES"),
         _swift_list(HERE / "Sources/JourneyPhoto/Core/Text/TagChoices.swift", "all")),
        ("カテゴリの選択肢",
         _ts_list(root / "lib/utils/categoryChoices.ts", "CATEGORY_CHOICES"),
         _swift_list(HERE / "Sources/JourneyPhoto/Core/Text/CategoryChoices.swift", "all")),
        ("通報の理由",
         _ts_list(root / "api-user/src/report.ts", "REPORT_REASONS"),
         _report_reasons_swift()),
    ]
    for label, web, app in checks:
        # **読めなかったら落とす。** 黙って飛ばすと、片方が消えた回に
        # 「問題なし」と言ってしまう
        if web is None:
            problems.append(f"{label}: Web 側の一覧を読めませんでした（場所が変わった？）")
        elif app is None:
            problems.append(f"{label}: アプリ側の一覧を読めませんでした（場所が変わった？）")
        elif web != app:
            problems.append(f"{label}が食い違っています\n      Web : {web}\n      アプリ: {app}")
    return problems


def countries_unseen(root) -> bool:
    """国の表を突き合わせられない作業ツリーか（`lib/data` を取り出していない）"""
    return not (root / "lib/data/spotFeedShards.ts").exists()


def country_problems(root) -> list:
    """国の表（国旗の符号と代表の観光スポット）が Web と同じか（2026-12-23）。

    Web に国が増えると、アプリの札は国旗の代わりに地球の印になる。気づけるようにここで落とす。
    `lib/data` を持たない photo-gallery（要る所だけ取り出した作業ツリー）と、代表の表がまだ無い枝では、
    見ていないと言って飛ばす
    """
    pair = r'^\s+"?([^\s":]+)"?: "([^"]+)",'
    if countries_unseen(root):
        print("国の表: photo-gallery に lib/data が無いので、突き合わせていません。")
        return []
    keys = root / "lib/data/spotFeedShards.ts"
    m = re.search(r"COUNTRY_SHARD_KEYS[^{]*\{(.*?)\n\};", keys.read_text(encoding="utf-8"), re.S)
    web = dict(re.findall(pair, m.group(1), re.M)) if m else {}
    swift = (HERE / "Sources/JourneyPhoto/Core/Text/CountryTable.swift").read_text(encoding="utf-8")
    app = {n: (c, s) for n, c, s in re.findall(r'"([^"]+)": Entry\(code: "([^"]+)", cover: "([^"]+)"\)', swift)}
    if not web or not app:
        return ["国の表を読めませんでした（書き方が変わった？）"]
    problems = [f"国の表: Web にある「{n}」（{c}）がアプリに無いか、符号が違います（CountryTable に足し、"
                "Tools/make-country-flags.cjs で国旗を作る）"
                for n, c in web.items() if app.get(n, ("",))[0] != c]
    problems += [f"国の表: アプリの「{n}」は Web に無い国です" for n in app if n not in web]
    covers = root / "lib/data/countryCovers.ts"
    if not covers.exists():
        print("国の代表の写真: photo-gallery に lib/data/countryCovers.ts がまだ無いので、突き合わせていません。")
        return problems
    m = re.search(r"COUNTRY_COVERS[^{]*\{(.*?)\n\};", covers.read_text(encoding="utf-8"), re.S)
    picks = dict(re.findall(pair, m.group(1), re.M)) if m else {}
    problems += [f"国の代表の写真が食い違っています: {n}（Web {picks.get(c)} / アプリ {s}）"
                 for n, (c, s) in app.items() if picks.get(c) != s]
    return problems


def _report_reasons_swift():
    """`enum ReportReason ... { case a, b, c }` の並び。"""
    path = HERE / "Sources/JourneyPhoto/Services/ModerationService.swift"
    if not path.exists():
        return None
    m = re.search(r"enum ReportReason[^{]*\{\s*case ([^\n]+)", path.read_text(encoding="utf-8"))
    if not m:
        return None
    return [x.strip() for x in m.group(1).split(",") if x.strip()]


def main() -> int:
    raw = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("PHOTO_GALLERY", "../photo-gallery")
    root = Path(raw).expanduser().resolve()
    if not (root / "api-user" / "serverless.yml").exists():
        print(f"[skip] photo-gallery が {root} に見つかりません。")
        print("       突き合わせていません（引数か PHOTO_GALLERY で場所を渡してください）。")
        return 0

    server = server_endpoints(root)
    admin = admin_endpoints(root)
    if admin is not None:
        server.update(admin)
    calls = app_calls(HERE)

    problems = []
    unseen = []
    for (method, path), (authed, where) in sorted(calls.items()):
        if admin is None and path.startswith(ADMIN_PREFIX) and (method, path) not in server:
            unseen.append(f"{method} {path}")
            continue
        if (method, path) not in server:
            problems.append(f"{where}: {method} {path} はサーバーにありません（404 になります）")
            continue
        if server[(method, path)] and not authed:
            problems.append(f"{where}: {method} {path} は認証が要るのに未認証で叩いています（401 になります）")

    problems += notification_kind_problems(root)
    problems += choice_problems(root)
    problems += country_problems(root)

    unused = sorted(k for k in server if k not in calls)
    if unseen:
        print(f"管理 API（api/serverless.yml）が見つからないので、見ていない口（{len(unseen)}）: " + "、".join(unseen))

    # **どのブランチと突き合わせたかを必ず言う。**
    #
    # この道具が見ているのは「いま checkout されている photo-gallery」で、
    # **デプロイされているもの**ではない。実際、プッシュ通知の
    # `/user/devices` は feature ブランチにしか無いのに、そのブランチで
    # 突き合わせると緑になる——「口は在る」と読んで TestFlight に出すと、
    # 本番で 404 になる。緑を読み違えないよう、相手を明示する。
    print(f"突き合わせた相手: {root} （{_branch_of(root)}）")
    print(f"サーバーの口 {len(server)} / アプリが叩いている {len(calls)}")
    if unused:
        print(f"\nアプリが使っていない口（{len(unused)}）:")
        for method, path in unused:
            print(f"  {method:6} {path}")

    if problems:
        print()
        for p in problems:
            print(f"NG  {p}")
    else:
        print("\n突き合わせ: 問題なし")
    # 「問題なし」を、国の表まで見たと読み違えないように、まとめでも言う（NG にはしない）
    if countries_unseen(root):
        print("国の表は見ていない（Web の lib/data が無い）")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
