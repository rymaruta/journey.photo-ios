#!/usr/bin/env python3
"""組んだテストの品（`build-for-testing` の出来上がり）を、別の Mac に渡すために包む・ほどく（2026-10-31・#429）。

    python3 Tools/test-products.py pack <Build/Products> <包み.tar>   # 包む（xctestrun が指す品だけ）
    python3 Tools/test-products.py pack derived <包み.tar>            # 置き場は DerivedData の JourneyPhoto-*/Build/Products
    python3 Tools/test-products.py unpack <包み.tar> <置き場>          # ほどいて、xctestrun の置き場を出す
    python3 Tools/test-products.py reuse <repo> <sha> [<台>]         # 同じ sha・同じ台で組んだ品があれば、その回の run の id
    python3 Tools/test-products.py intact <包み.tar>                  # 包みが終わりまで読めるか（読めなければ 1）
    python3 Tools/test-products.py fetch <repo> <run id> <名前> <置き場>  # 成果物を REST から落としてほどく（壊れていれば取り直す）
    python3 Tools/test-products.py fetch <repo> <run id> <名前> <置き場> <job の名前> <分>
        # 同じ回の job（名前）が成果物を置くのを、その job が終わるか <分> が過ぎるまで待ってから落とす

**なぜ渡すか**: UI テストを3台の Mac に分けて同時に流す（`ios-testflight.yml`）。各台で組み直すと
控えから戻す 2 分＋組む 6 分（run 778 の実測）がかかる。組むのは1回にして、組んだ品を成果物で渡す。

**なぜ tar に包むか**: 成果物（upload-artifact）は zip で、ファイルの実行の権限が落ちる
（アプリの本体・テストの実行役が動かなくなる）。tar は権限と、品の中の別名（symlink）を保つ。

**包むのは xctestrun が指す品だけ**: `__TESTROOT__/…` で書かれた道（アプリ・テストの束・テストの実行役）を
xctestrun から読み、その最上位の束だけを包む（パッケージの中間物 `.o`・`.swiftmodule` は運ばない）。
xctestrun 自体は `__TESTROOT__` を自分の置き場として読むので、同じ並びでほどけばそのまま動く。

包むときは、組んだ Xcode の版（`DEVELOPER_DIR` の `Xcode_<版>.app`）を包みの隣の `xcode.txt` に書く
（流す台が同じ版を選ぶ・`.github/actions/mac-test-part`）。

**ビルドだけの回の品を使い回す**（2026-12-02 判断・札 #811）: テストの回の前に、同じ sha の「ビルドだけの回」（`screens=build`）を
必ず通す決まり（CLAUDE.md）なので、同じものを2回組んでいた（テストの回の控えから戻す約 4 分＋組む 7〜11 分・run 2104・2120）。
ビルドだけの回が組んだ品を成果物 `test-products`（1日で消える）に置き、テストの回は `reuse` で見つけたらそれを落として流す。
2026-12-31（owner「Macの順番待ち解消したい」）: 終わったテストの回の「テスト用ビルドを準備」が置いた品も使う（組み方は同じ `mac-test-build`）。
テストが落ちた回・台が来ずに取り消された回でも、組む job が success なら品は良い。台の種類と Xcode の版は、組んだ台が置く印
（成果物 `built-<台>-<版>`）で見る。まだ終わっていない回の品は使わない。組み直したいときは、ビルドだけの回を流す（新しい方を選ぶ）。
見つからなければ（ビルドだけの回がまだ・落ちた・`size` の回・1日を過ぎた・GitHub に問い合わせられない）今までどおり組む

**置かれるのを待って落とす**（2026-12-07・札 #848）: PR の検証は、組む台がそのまま単体テストも流す（品を落とす 2.3〜5.3 分が要らない）。
job の `needs` は job が終わるまで待つので、UI の台は組む台と同時に起こし、品が置かれるのを REST で見て待つ。
組む台が品を置かずに終わったら（組むのが落ちた）待つのをやめる。同じ回の成果物は、回の途中でも REST の一覧に出る
（run 47753255043 で、組む台が置いた test-products を単体の台がこの REST で落とした）
"""
import json
import os
import pathlib
import plistlib
import re
import subprocess
import sys

ROOT_MARK = "__TESTROOT__/"
# 品の道を書く鍵だけを見る。環境変数（`DYLD_FRAMEWORK_PATH: __TESTROOT__/Debug-iphonesimulator:…`）は
# 置き場の全体を指すので拾わない（拾うとパッケージの中間物まで丸ごと運ぶ）
PRODUCT_KEYS = {"TestHostPath", "TestBundlePath", "UITargetAppPath", "DependentProductPaths"}
# 品を組んで置く job の名前（`ios-testflight.yml` の build-only・test-build）。これが success の回の品だけを使い回す
BUILDER_JOBS = {"ビルドだけ（コンパイルの確認）", "テスト用ビルドを準備"}
# 台の種類 → その台で使う Xcode の版の鍵（`Tools/toolchain.env`・`Tools/select-xcode.sh` と同じ）
RUNNER_XCODE_KEYS = {"xcode-27": "JP_XCODE", "macos-26": "JP_XCODE_MACOS_26"}


def referenced(value, out, key=None):
    """xctestrun の中の、品の道（`__TESTROOT__/…`）を拾う（版 1・2 のどちらの形でも）"""
    if isinstance(value, dict):
        for name, item in value.items():
            referenced(item, out, name)
    elif isinstance(value, list):
        for item in value:
            referenced(item, out, key)
    elif isinstance(value, str) and key in PRODUCT_KEYS and value.startswith(ROOT_MARK):
        out.add(value[len(ROOT_MARK):].rstrip("/"))


def bundles(paths):
    """`Debug-iphonesimulator/JourneyPhoto.app/PlugIns/X.xctest` のような中の道は、外の束（.app）に含まれる"""
    tops = set()
    for path in paths:
        parts = pathlib.PurePosixPath(path).parts
        # 最初に出てくる束（.app・.xctest・.framework）までで切る
        for i, part in enumerate(parts):
            if part.endswith((".app", ".xctest", ".framework", ".bundle")):
                tops.add("/".join(parts[: i + 1]))
                break
        else:
            tops.add(path)
    return sorted(t for t in tops if not any(t != o and t.startswith(o + "/") for o in tops))


def derived_products():
    """`Tools/xcode-test.sh build` が組んだ置き場（DerivedData の JourneyPhoto-*/Build/Products）。無ければ空"""
    found = sorted((pathlib.Path.home() / "Library/Developer/Xcode/DerivedData").glob("JourneyPhoto-*/Build/Products"))
    return found[0] if found else ""


def xcode_version(developer_dir):
    """`/Applications/Xcode_27.2.0.app/Contents/Developer` → `27.2.0`（読めなければ空・`Tools/select-xcode.sh` と同じ読み方）"""
    found = re.search(r"/Xcode_([0-9]+(?:\.[0-9]+)*)\.app(?:/|$)", developer_dir or "")
    return found.group(1) if found else ""


def pack(products, tarball):
    if products == "derived":
        products = derived_products()
        if not products:
            print("::error::DerivedData に組んだ品（JourneyPhoto-*/Build/Products）がありません", file=sys.stderr)
            return 1
    products = pathlib.Path(products)
    runs = sorted(products.glob("*.xctestrun"))
    if len(runs) != 1:
        print(f"::error::xctestrun がちょうど1つではありません（{products}）: {[r.name for r in runs]}", file=sys.stderr)
        return 1
    found = set()
    referenced(plistlib.loads(runs[0].read_bytes()), found)
    items = bundles(found)
    missing = [i for i in items if not (products / i).exists()]
    if not items or missing:
        print(f"::error::xctestrun が指す品が見つかりません: {missing or '（0件）'}", file=sys.stderr)
        return 1
    print("包む: " + " / ".join([runs[0].name, *items]))
    tarball = pathlib.Path(tarball).resolve()
    tarball.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["tar", "-cf", str(tarball), runs[0].name, *items], cwd=products, check=True)
    version = xcode_version(os.environ.get("DEVELOPER_DIR", ""))
    (tarball.parent / "xcode.txt").write_text(version + "\n", encoding="utf-8")
    print(f"組んだ Xcode: {version or '（読めない）'}")
    return 0


def unpack(tarball, dest):
    dest = pathlib.Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    subprocess.run(["tar", "-xf", str(pathlib.Path(tarball).resolve())], cwd=dest, check=True)
    runs = sorted(dest.glob("*.xctestrun"))
    if len(runs) != 1:
        print(f"::error::ほどいた中に xctestrun がちょうど1つありません: {[r.name for r in runs]}", file=sys.stderr)
        return 1
    print(runs[0].resolve())
    return 0


def github(path, failed="組んだ品を使い回さずに組みます"):
    """GitHub の REST を読む（`gh api`）。読めなければ None（呼ぶ所が `failed` の文で次にどうするかを書く）"""
    run = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    if run.returncode != 0:
        print(f"::warning::{path} が読めませんでした（{failed}）: {run.stderr.strip()[:200]}",
              file=sys.stderr)
        return None
    try:
        return json.loads(run.stdout or "{}")
    except ValueError:
        return None


# 使い回す品の古さの上限（時間）。成果物は 1日（retention-days: 1）で消えるので、消える前の余裕を見て 20 時間
# （2026-12-02 見直しの指摘。消える間際の品を選ぶと、単体・UI の台が落とすときには無い）
REUSE_HOURS = 20


def pinned_xcode(runner):
    """その台で使う Xcode の版（`Tools/toolchain.env`）。台か版が分からなければ空"""
    key = RUNNER_XCODE_KEYS.get(runner)
    text = (pathlib.Path(__file__).resolve().parent / "toolchain.env").read_text(encoding="utf-8")
    found = re.search(rf"^{key}=(\S+)$", text, re.M) if key else None
    return found.group(1) if found else ""


def reuse(repo, sha, runner="xcode-27", api=github, now=None):
    """同じ sha の終わった回で、品を組む job（BUILDER_JOBS）が success で、台の種類と Xcode の版の印（`built-<台>-<版>`）が合い、
    成果物 `test-products` が消えていない、REUSE_HOURS より新しいものの run の id（新しい順で最初）。無ければ空。
    回の結果（success・failure・cancelled）は見ない（テストが落ちた回・台が来なかった回でも、組んだ品は同じ）"""
    import datetime
    now = now or datetime.datetime.now(datetime.timezone.utc)
    version = pinned_xcode(runner)
    if not re.fullmatch(r"[0-9a-f]{40}", sha or "") or not re.fullmatch(r"[\w.-]+/[\w.-]+", repo or "") or not version:
        return ""
    # 🔴 **絞り込み（`head_sha=`・`branch=`）を使わず、新しい回の一覧を読んでここで絞る**（`Tools/wait-mac-run.sh` と同じ形）。
    # 2026-12-02 の run 2129 で、`?head_sha=<sha>`（`&status=success` つき・無し）も `?branch=<枝>` も、在る回を 0 件と返し、
    # 使い回せずに組んだ。ビルドだけの回はテストの回の直前に流すので、新しい 100 回の中にある
    runs = api(f"repos/{repo}/actions/workflows/ios-testflight.yml/runs?per_page=100")
    for run in (runs or {}).get("workflow_runs", []):
        if run.get("head_sha") != sha or run.get("status") != "completed":
            continue
        try:
            created = datetime.datetime.fromisoformat((run.get("created_at") or "").replace("Z", "+00:00"))
        except ValueError:
            continue
        if now - created > datetime.timedelta(hours=REUSE_HOURS):
            continue
        artifacts = api(f"repos/{repo}/actions/runs/{run['id']}/artifacts?per_page=100")
        names = {a.get("name") for a in (artifacts or {}).get("artifacts", []) if not a.get("expired")}
        if not {"test-products", f"built-{runner}-{version}"} <= names:
            continue
        jobs = api(f"repos/{repo}/actions/runs/{run['id']}/jobs?per_page=100")
        if any(j.get("name") in BUILDER_JOBS and j.get("conclusion") == "success" for j in (jobs or {}).get("jobs", [])):
            return str(run["id"])
    return ""


def intact(tarball):
    """包みが終わりまで読めるか（`tar -tf`）"""
    path = pathlib.Path(tarball)
    return path.is_file() and subprocess.run(["tar", "-tf", str(path)], capture_output=True).returncode == 0


# 置かれるのを待つときの、問い合わせの間（秒）。job の一覧（組む台が終わったか）は WAIT_JOB_EVERY 回に1回だけ見る
WAIT_POLL_SECONDS = 15
WAIT_JOB_EVERY = 4
# 成果物の一覧を読み損じたとき（GitHub に届かない）の読み直しの回数と間（秒）。待たない呼び方（`fetch`）で使う
LIST_TRIES = 5
LIST_RETRY_SECONDS = 15


def artifact_ids(found, name):
    """成果物の一覧（REST の答え）から、名前の合う消えていない成果物の id の並び"""
    return [a["id"] for a in (found or {}).get("artifacts", []) if a.get("name") == name and not a.get("expired")]


def list_artifact(repo, run_id, name, api=None, sleep=None, tries=None):
    """成果物 `name` の id の並び。一覧を**読めなかった**（`api` が None）ときは、間をおいて読み直す。
    2026-12-10 判断（run 2299・run id 48619181393 の単体の台）: 一覧の問い合わせが1回 `TLS handshake timeout` で落ち、
    読み直さずに「見つかりません」で台を赤にした（ui-plan は 18:41:46 に置かれていて、台は 18:47 に読みに行った）。
    読めて0件のときは読み直さない（無いものは無い。待つのは `wait_for` の役目）"""
    import time
    api = api or (lambda path: github(path, failed="成果物の一覧を読み直します"))
    sleep = sleep or time.sleep
    tries = tries or LIST_TRIES
    for attempt in range(1, tries + 1):
        found = api(f"repos/{repo}/actions/runs/{run_id}/artifacts?name={name}")
        if found is not None:
            return artifact_ids(found, name)
        if attempt < tries:
            sleep(LIST_RETRY_SECONDS)
    print(f"::error::成果物 {name} の一覧を {tries} 回とも読めませんでした（GitHub に届かない）", file=sys.stderr)
    return []


def waiting_api(path):
    """待つ間の読み損じは、待ち続ける（次の問い合わせでまた見る）"""
    return github(path, failed="組んだ品をまだ読めません。待ち続けます")


def wait_for(repo, run_id, name, job, minutes, api=waiting_api, sleep=None, clock=None):
    """同じ回の job（名前）が成果物 `name` を置くまで待ち、置かれた成果物の id の並びを返す。
    job が置かずに終わった（落ちた・取り消された）か、`minutes` 分が過ぎたら空。待った秒は `measured [products]` の行で出す"""
    import time
    sleep = sleep or time.sleep
    clock = clock or time.time
    started = clock()

    def listed():
        return artifact_ids(api(f"repos/{repo}/actions/runs/{run_id}/artifacts?name={name}"), name)

    polls = 0
    while True:
        ids = listed()
        if ids:
            print(f"measured [products] {name} が置かれるのを待った {clock() - started:.0f}s")
            return ids
        done = []
        if polls % WAIT_JOB_EVERY == 0:
            jobs = api(f"repos/{repo}/actions/runs/{run_id}/jobs?per_page=100")
            done = [j for j in (jobs or {}).get("jobs", []) if j.get("name") == job and j.get("status") == "completed"]
        polls += 1
        if done:
            # 置いてすぐ終わった間の行き違いを避けて、もう1回だけ見る
            ids = listed()
            if not ids:
                print(f"::error::「{job}」が {name} を置かずに終わりました（{done[0].get('conclusion')}）。その job を見てください",
                      file=sys.stderr)
            return ids
        if clock() - started > minutes * 60:
            print(f"::error::{name} が {minutes} 分たっても置かれませんでした（「{job}」を見てください）", file=sys.stderr)
            return []
        sleep(WAIT_POLL_SECONDS)


def fetch(repo, run_id, name, dest, tries=3, wait_job="", wait_minutes=0):
    """成果物（`test-products`・`ui-plan`）を GitHub の REST から落としてほどく（zip の CRC を確かめる。包みは `intact` も）。
    2026-12-02（札 #811・run 2129）: `actions/download-artifact@v4` で落としていたら、単体の台では 136 秒かけて
    完了の行も digest の確かめの行も出さずに「成功」で終わり、包みが途中で切れていた（`Truncated tar archive`）。
    UI の台でも同じ 115MB に 372 秒かかった。同じ成果物を REST の zip で落とすと、手元（Linux）で 8.6 秒だった。
    呼ぶ所に `GH_TOKEN`（actions: read）が要る。落とした秒は `measured [products]` の行で出す"""
    import time
    import zipfile
    if not re.fullmatch(r"[0-9]+", run_id or "") or not re.fullmatch(r"[\w.-]+/[\w.-]+", repo or "") \
            or not re.fullmatch(r"[\w.-]+", name or ""):
        print(f"::error::成果物を落とす引数が変です: {repo} {run_id} {name}", file=sys.stderr)
        return 1
    if wait_job:
        if not wait_for(repo, run_id, name, wait_job, wait_minutes):
            return 1
    started = time.time()
    ids = list_artifact(repo, run_id, name)
    if not ids:
        print(f"::error::成果物 {name} が run {run_id} に見つかりません（消えた・まだ置かれていない）", file=sys.stderr)
        if name == "test-products" and run_id != os.environ.get("GITHUB_RUN_ID"):
            print("::error::同じ sha でビルドだけの回（screens=build）を流し直してから、テストの回を流し直してください", file=sys.stderr)
        return 1
    dest = pathlib.Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    archive = dest / f".{name}.zip"
    for attempt in range(1, tries + 1):
        with open(archive, "wb") as out:
            got = subprocess.run(["gh", "api", f"repos/{repo}/actions/artifacts/{ids[0]}/zip"], stdout=out)
        try:
            if got.returncode == 0:
                with zipfile.ZipFile(archive) as zipped:
                    zipped.extractall(dest)  # 読みながら CRC を確かめる（切れていれば例外）
                if name != "test-products" or intact(dest / "test-products.tar"):
                    print(f"measured [products] {name} を落とした {time.time() - started:.1f}s（{attempt} 回目）")
                    return 0
                print(f"::warning::{name} の {attempt} 回目は包みが途中で切れていました", file=sys.stderr)
        except (zipfile.BadZipFile, OSError) as error:
            print(f"::warning::{name} の {attempt} 回目が壊れていました: {error}", file=sys.stderr)
        finally:
            archive.unlink(missing_ok=True)
    print(f"::error::成果物 {name} を壊れずに落とせませんでした", file=sys.stderr)
    if name == "test-products" and run_id != os.environ.get("GITHUB_RUN_ID"):
        # 同じ sha の別の回の品を使い回した回（札 #811）。この台では組み直さない（控えから戻す・組むの段を持たない）
        print(f"::error::使い回した回（run id {run_id}）の品が落とせません。"
              "同じ sha でビルドだけの回（screens=build）を流し直してから、テストの回を流し直してください", file=sys.stderr)
    return 1


def main():
    if len(sys.argv) == 4 and sys.argv[1] == "pack":
        return pack(sys.argv[2], sys.argv[3])
    if len(sys.argv) == 4 and sys.argv[1] == "unpack":
        return unpack(sys.argv[2], sys.argv[3])
    if len(sys.argv) == 3 and sys.argv[1] == "intact":
        return 0 if intact(sys.argv[2]) else 1
    if len(sys.argv) == 6 and sys.argv[1] == "fetch":
        return fetch(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
    if len(sys.argv) == 8 and sys.argv[1] == "fetch" and re.fullmatch(r"[0-9]+", sys.argv[7]):
        return fetch(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], wait_job=sys.argv[6], wait_minutes=int(sys.argv[7]))
    if len(sys.argv) in (4, 5) and sys.argv[1] == "reuse":
        print(reuse(*sys.argv[2:]))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
