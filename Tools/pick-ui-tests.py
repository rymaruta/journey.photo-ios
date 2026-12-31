#!/usr/bin/env python3
"""枝の確認（`ios-testflight.yml` の `submit=false`）で流す UI テストを、名前の一部で絞る。

**なぜ絞るか**（2026-10-17・run 462 の実測）: Mac の1回 約69分のうち、UI テストが 33分
（画面の絵 `ScreenshotTests` 19分・メダル 11分・ほか 4分）。変えたのが1画面でも、毎回
全部の画面を起動からたどって撮っていた。枝の確認では**変えた画面の絵だけ**撮れば足りる。

**全部を回すのは、手で名指しした回だけ**（CLAUDE.md「Mac のテストは毎回30分以内」）。
「PR の検証」は `--related <diff> --pr` で、変えた画面のテストを時間の枠（`PR_BUDGET`）の中だけ流す
（2026-12-07・札 #847。前は関連テストを決められない変更で全部に倒れ、PR #846 で UI テストの段が 3時間半を超えた）。

    python3 Tools/pick-ui-tests.py "撮影スポット, Pass"
        → xcodebuild に渡す `-only-testing:...` を1行ずつ出す

- 空・`all`・`全部` → 全部（`-only-testing:JourneyPhotoUITests`）
- `none`・`なし` → 起動の見張り（`SmokeTests`）だけ
- それ以外 → 区切り（`,` か `、`）ごとに、**テストの名前**（`ScreenshotTests/testCapturesPass`）
  か、**そのテストが撮る絵の名前**（`"13f-撮影スポット（光の時刻）"` などの文字列。中で呼ぶ
  補助の関数の分も含む）に、大文字小文字を問わず含まれるものを選ぶ。
  **起動の見張り（`SmokeTests`・2分弱）はいつも足す**（落ちずに描けるかは毎回見る）
- どれにも当たらない語があれば、候補を出して止める（打ち間違いで0件のまま緑にしない）
- `小さい画面`・`small` → 名指ししたテストを、いつもの機種（6.9 インチ・440pt）のあとで**小さい iPhone（375pt。iOS 27 に載らないときは 390pt）でも**流す
  （`python3 Tools/pick-ui-tests.py --small "<screens>"` が小さい機種で流す一覧を出す。2026-11-25 判断）。
  全部（空・`all`）や名指しが無いときは止める（小さい機種は名指ししたテストだけ・毎回30分以内）
- `いろいろな大きさ`・`sizes` → 小さい iPhone に加えて、標準（393pt）、標準と Pro（402pt）、Air（420pt）でも流す
  （`python3 Tools/pick-ui-tests.py --kinds "<screens>"` が機種の組を出す。2026-12-16 判断・札 #953）

    python3 Tools/pick-ui-tests.py "testCapturesSignInLayout, testCapturesHomeHeaderGapAndFollowingEnd, 小さい画面"

**名指しした回だけ流す UI テスト**（`ONLY_WHEN_NAMED`・2026-10-22）: 家具の脚の接写（49 頁・約5分）・額の頁（60 頁あまり・約6〜7分）のように、
直している間だけ見る絵は、全部を回す回（空・`all`・PR の検証・TestFlight）では流さない。
`Tools/xcode-test.sh ui` が、一覧に名前が無ければ `-skip-testing:` を足す
（`python3 Tools/pick-ui-tests.py --only-when-named` で名前を出す）
"""
import json
import os
import pathlib
import re
import sys
import unicodedata

ROOT = pathlib.Path(__file__).resolve().parent.parent
# 読む場所は差し替えられる（`check-config.py` が「空なら読まない」を確かめるのに使う）
UI_DIR = pathlib.Path(os.environ.get("JP_UI_TESTS_DIR") or (ROOT / "UITests" / "JourneyPhotoUITests"))
TARGET = "JourneyPhotoUITests"
ALWAYS = "SmokeTests"
# 名指しした回だけ流す（全部を回す回では飛ばす）。「Class/testName」
# 2026-10-31（札 #429）: アプリの重さを測る試験（`PerformanceTests`・合否を付けない計測・5本で約9分）も同じ扱い。
# 測りたい回だけ `inputs[screens]=PerformanceTests` で名指しする（全部の回・PR の検証・TestFlight では流さない）
# 2026-11-23（札 #709）: とおまわり号の試験（額の頁・描画とメモリを測る試験）は機能と一緒に消した
ONLY_WHEN_NAMED = ["PerformanceTests/testLaunchTime", "PerformanceTests/testLaunchAndHomeLoadSignposts",
                   "PerformanceTests/testHomeScrollMemory", "PerformanceTests/testStoryRingsMemory",
                   "PerformanceTests/testPhotoDetailMemory", "PerformanceTests/testStoryReelMemory",
                   # 2026-11-04（札 #435・#429）: 起動直後の動きの記録（`perf.probe`）と body の評価回数。名指しした回だけ
                   "PerformanceTests/testLaunchProbe", "PerformanceTests/testBodyEvaluationCounts",
                   # 2026-11-13（札 #590「探すの検索が重い」）: 探すで1字ずつ打ったときの body の回数・撮影スポットを当てた ms・止まった長さ。
                   # `screens=testSearchTypingProbe`（または `PerformanceTests`）
                   "PerformanceTests/testSearchTypingProbe",
                   # 2026-11-14（人間工学の点検「追加の点検」4・5）: すれちがいの束の上限を段ごとに測る（6 回起動・合否なし）と、
                   # シートのバーの「閉じる」の当たりを測る（UIKit が決める・合否なし）。`screens=testMeasuresPassViewerTypeLimits` など
                   "ScreenshotTests/testMeasuresPassViewerTypeLimits", "ScreenshotTests/testCornerTapAreaSheetClose",
                   # 2026-11-10（札 #521）: 移動の見込みの前に、日本の区間で MKDirections が返す秒数を取る。`screens=MapETAProbeTests`
                   "MapETAProbeTests",
                   # 2026-11-11（owner「旅のトランク重すぎる」）: 回す・特別なトランクの一覧の重さ（直しの前後）と、直しの前後の画素の差。
                   # `screens=testMeasuresTrunk, testTrunkSpinMatchesBefore`
                   "ScreenshotTests/testMeasuresTrunkSpin", "ScreenshotTests/testMeasuresTrunkSpinBefore",
                   "ScreenshotTests/testMeasuresTrunkProModels", "ScreenshotTests/testTrunkSpinMatchesBefore",
                   "ScreenshotTests/testMeasuresTrunkMemory", "ScreenshotTests/testMeasuresTrunkMemoryBefore",
                   "ScreenshotTests/testMeasuresTrunkSpinFirstOpen", "ScreenshotTests/testMeasuresTrunkRasterCost", "ScreenshotTests/testMeasuresTrunkBoldText", "ScreenshotTests/testMeasuresTrunkSpinLinkRunning", "ScreenshotTests/testMeasuresTrunkStick",
                   # 2026-11-11（札 #521）: 運ぶ操作を数で分ける（合否なし・1 本 20 分以内）。
                   # `screens=testMeasuresTripPlanDragTrail`（(b) の出来事の並び）・`screens=testMeasuresTripPlanDragFirstTry`（試しの運びのあとの 1 回目）
                   "ScreenshotTests/testMeasuresTripPlanDragTrail", "ScreenshotTests/testMeasuresTripPlanDragFirstTry",
                   # 動かす速さで (b) の率と、落とす先の線が残るかを比べる（各 10 分ほど）
                   "ScreenshotTests/testMeasuresTripPlanDragVelocitySlow", "ScreenshotTests/testMeasuresTripPlanDragVelocityDefault",
                   "ScreenshotTests/testMeasuresTripPlanDragVelocityFast",
                   # 2026-11-13（札 #594「アプリ全体を軽くする」の下調べ）: よく使う操作を一通り流し、段ごとの停止・body の回数・メモリ・積みを出す。
                   # `screens=testUsageSurveyProbe`（1 本 5 分以内）
                   "PerformanceTests/testUsageSurveyProbe",
                   # 2026-11-14（#599 の見直し）: 書きかけの投稿に親しい友達を積んで払ったときの姿を取る（合否なし）。
                   # `screens=testMeasuresUploadStackedSwipe`
                   "CriticalFlowTests/testMeasuresUploadStackedSwipe"]

# クラスの直下（字下げ4つ）の関数だけを区切りにする。中の入れ子の関数は本体に含める
MEMBER = re.compile(r"^    (?:@\w+\s+)*(?:(?:private|fileprivate|override|static|final)\s+)*func\s+(\w+)\s*\(", re.M)
# 2026-11-21（札 #681）: UI テストの組は共通の基 `JPUITestCase` に乗る。基そのものは試験を持たないので数えない
CLASS = re.compile(r"^(?:final\s+)?class\s+(?!JPUITestCase\b)(\w+)\s*:\s*(?:XCTestCase|JPUITestCase)", re.M)
STRING = re.compile(r'"((?:[^"\\\n]|\\.)*)"')
# 関数を呼ぶ所（`name(`・`name (`）。補助の関数をたどるのに、本文ごとに1回だけ拾う
CALL = re.compile(r"\b(\w+)\s*\(")


def calls(bodies):
    """{関数: その本文から呼ぶ、同じクラスの補助の関数の集合}。
    2026-12-02 判断（札 #811）: 前は補助の関数1つごとに `\bname\s*\(` を全部の本文で探し（約 198 万回）、
    `Tools/check-config.py` が Mac でも Linux でも約 100 秒かかっていた。本文ごとに呼ぶ名前を1回拾えば同じ答えになる"""
    return {name: {c for c in CALL.findall(body) if c != name and c in bodies} for name, body in bodies.items()}


# どの組からも呼ぶ起動の関数。中の字（規約の画面、本番の向き先）も、呼ぶ試験の字として数える（変えた画面から試験を選ぶ所と、
# 店の絵の試験が本番に向いていないかの確かめ `store-screenshots.py` が見る）。ほかの共通の関数は、どの試験にも当たるので数えない
SHARED = {"JPUITestCase.swift": {"launchAndAgree"}, "XCUIApplication+JP.swift": {"jpSite", "jpPreview"}}


def functions(source):
    """{関数: 本文}（クラスの直下の関数）"""
    starts = list(MEMBER.finditer(source))
    ends = [m.start() for m in starts[1:]] + [len(source)]
    return {m.group(1): source[m.start():end] for m, end in zip(starts, ends)}


def shared_functions(directory):
    return {name: body for file, names in SHARED.items() if (directory / file).exists()
            for name, body in functions((directory / file).read_text(encoding="utf-8")).items() if name in names}


# 小さい iPhone（375pt）でも流す印（2026-11-25 判断）。テストの名前・絵の名前としては探さない
SMALL_WORDS = ("小さい画面", "small")
# いろいろな大きさの iPhone でも流す印（2026-12-16 判断・札 #953。ひゃんさん「大きいのだけじゃなくても調べてね」）。
# 小さい iPhone に加えて、標準（393pt）、標準と Pro（402pt）、Air（420pt）でも名指ししたテストを流す（`SIZE_KINDS`）
SIZES_WORDS = ("いろいろな大きさ", "sizes")
SIZE_KINDS = ("small", "standard", "medium", "air")


def nfc(text):
    # macOS のファイル名は NFD で返る（`export-screenshots.sh` の注記）。比べる前に揃える
    return unicodedata.normalize("NFC", text).casefold()


def read_tests(directory=UI_DIR):
    """{"Class/testName": 探す文字列} を返す。文字列には名前と、撮る絵の名前（補助の関数の分も）を入れる"""
    tests = {}
    shared = shared_functions(directory)
    for path in sorted(directory.glob("*.swift")):
        source = path.read_text(encoding="utf-8")
        found = CLASS.search(source)
        if not found:
            continue
        cls = found.group(1)
        bodies = {**shared, **functions(source)}
        called = calls(bodies)

        def texts(name, seen):
            if name in seen or name not in bodies:
                return []
            seen.add(name)
            out = STRING.findall(bodies[name])
            # 呼ぶ順は本文に書いた関数の順（前と同じ並び）
            for helper in bodies:
                if helper in called[name]:
                    out += texts(helper, seen)
            return out

        for name in bodies:
            if name.startswith("test"):
                tests[f"{cls}/{name}"] = "\n".join([f"{cls}/{name}", *texts(name, set())])
    return tests


def only_when_named(test):
    """「Class/test」が名指しした回だけ流すテストか（ONLY_WHEN_NAMED にテストの名前かクラスの名前がある）"""
    return test in ONLY_WHEN_NAMED or test.split("/", 1)[0] in ONLY_WHEN_NAMED


def sharded(submit, store_shots, screens):
    """単体テストと UI テストを別々の Mac で同時に流す回か（2026-10-31・#429）。
    `ios-testflight.yml` の「テスト用ビルドを準備」→「単体テスト」と「UI テスト（先に流す分）」の2台の形で流す。
    - 全部を流す回（screens が空・all・全部 を含む——`wants_all` と同じ決め方）は、UI を分けた組 1〜3 にも分ける（`split`）
    - 2026-12-02 判断（札 #811・owner が B を承認）: **絞った回（screens に名前を書いた回）も分ける。** 前は1台で単体（約 20 分）の
      あとに UI を流し、押してから結果まで 44〜58 分かかっていた（run 2094・2104・2120・2121）。名指しした UI テストは
      「先に流す分」の台で単体と同時に流す（`--narrow`）。分けた組 1〜3 は流さない
    分けないもの（`build` の job が1台で流す）:
    - 上げる回（submit=true）と storeShots の回（2026-11-22 判断・札 #604。絵に要る UI テストだけを1台で流す）
    - `auto`（差分から選ぶ。選べないと全部に倒れ、Archive と「全部のテストが通った」の印をその場で決める）
    - `小さい画面`（小さい iPhone でも流す段は `build` の job にある）
    - `build`（ビルドだけの回。テストを流さない）"""
    if submit or store_shots:
        return False
    if wants_all(screens):
        return True
    # `build` はワークフローの if（build-only・shard-plan）と同じく完全一致で読む（前後の空白を落とさない・2026-12-02 見直し）。
    # 空白つきの `" build"` などは `misread_build` で「UIテストの分割実行を判定」が止める
    return nfc((screens or "").strip()) != "auto" and screens != "build" and not wants_small(screens)


def misread_build(screens):
    """空白を落とすと `build` になるのに `build` そのものではない値か（`" build"` など）。
    ワークフローの if は完全一致なので、ビルドだけの回にもテストの回にもならず、どの Mac も動かずに緑で終わっていた
    （submit=true なら TestFlight に上げずに緑・2026-12-02 見直しの指摘）。「UIテストの分割実行を判定」で赤にする"""
    return screens != "build" and nfc((screens or "").strip()) == "build"


def jobs(submit, store_shots, screens):
    """どの job を流すか（`ios-testflight.yml` の「UIテストの分割実行を判定」が GITHUB_OUTPUT に書く）。
    - sharded: 単体と UI を別々の Mac で流す（上の `sharded`）
    - split: UI を分けた組 1〜3 にも分ける（全部を流す回だけ）
    - build-job: `build` の job が要る（分けない回のテストか、Archive。絞った回の分ける形では Archive もしないので要らない）"""
    split = sharded(submit, store_shots, screens) and wants_all(screens)
    build_only = screens == "build"
    return {"sharded": sharded(submit, store_shots, screens), "split": split,
            "build-job": not build_only and (not sharded(submit, store_shots, screens) or split)}


RUNNERS = ("xcode-27", "macos-26")


def refused(submit, store_shots, screens, unit, runner):
    """`unit=false`（名指しした画面の試験だけ）・`runner=macos-26` が効かない回なら、その理由（効くなら空・2026-12-31）。
    効かないまま流すと、頼んだ形と違う台や試験で緑になる。どちらも単体と UI を分けて流す回（`sharded`）でだけ効く"""
    if runner not in RUNNERS:
        return f"runner「{runner}」は使えません（{' か '.join(RUNNERS)}）"
    split_run = sharded(submit, store_shots, screens)
    if runner == "macos-26" and not split_run:
        return ("runner=macos-26 は、submit=false・storeShots=false で、screens が build・名指し・全部の回だけです"
                "（配信・auto・小さい画面は xcode-27）")
    if not unit:
        if not split_run or wants_all(screens):
            return "unit=false は、submit=false・storeShots=false で、screens に画面のテストを名指しした回だけです（全部・auto・小さい画面では使えません）"
        # 計測の試し（MeasureGate）は単体テストの台で走るので、名指ししても流れない
        tests, measures = read_tests(), measure_names()
        for word in [w.strip() for w in re.split(r"[,、]", screens) if w.strip()]:
            if not any(nfc(word) in nfc(text) for text in tests.values()) and any(nfc(word) in nfc(n) for n in measures):
                return f"「{word}」は単体テストの計測なので、unit=false では流れません"
    return ""


def wants_sizes(screens):
    """`いろいろな大きさ`・`sizes` の印があるか"""
    return any(nfc(w.strip()) in SIZES_WORDS for w in re.split(r"[,、]", screens or ""))


def wants_small(screens):
    """`小さい画面`・`small` の印があるか（`いろいろな大きさ` も小さい iPhone を含む）"""
    return wants_sizes(screens) or any(nfc(w.strip()) in SMALL_WORDS for w in re.split(r"[,、]", screens or ""))


def size_kinds(screens):
    """大きい機種のあとで流す機種の組（`store-screenshots.py --device` の組の名前）。印が無ければ空"""
    if wants_sizes(screens):
        return list(SIZE_KINDS)
    return ["small"] if wants_small(screens) else []


def small_args(screens, tests):
    """小さい iPhone で流す `-only-testing:…` の並びと、止める理由（無ければ空）。
    名指ししたテストだけ（起動の見張りは大きい機種で流すので足さない）"""
    if wants_all(screens):
        return [], "小さい画面は全部の回では流せません。流すテストを名指ししてください"
    args, missing = pick(screens, tests)
    if missing:
        return [], "次の語に当たる UI テストがありません: " + " / ".join(missing)
    named = [a for a in args if a != f"-only-testing:{TARGET}/{ALWAYS}"]
    if not named:
        return [], "小さい画面で流すテストが名指しされていません（例: testCapturesSignInLayout, 小さい画面）"
    return named, ""


def wants_all(screens):
    """空・`all`・`全部` なら True（UI テストのファイルを読む前に決める）"""
    words = [w.strip() for w in re.split(r"[,、]", screens or "") if w.strip()]
    return not words or any(nfc(w) in ("all", "全部") for w in words)


UNIT_DIR = ROOT / "Tests" / "JourneyPhotoTests"


def measure_names(directory=UNIT_DIR):
    """名指しした回だけ走る単体テストの計測の試し（`MeasureGate`）の名前（`static let measureName = "…"`）"""
    names = set()
    for path in sorted(pathlib.Path(directory).glob("*.swift")):
        names.update(re.findall(r'static let measureName = "(\w+)"', path.read_text(encoding="utf-8")))
    return names


def pick(screens, tests, measures=None):
    """xcodebuild の引数の並びと、当たらなかった語を返す。
    2026-12-02（見直しの指摘）: 計測の試しの案内どおり `inputs[screens]=OnDeviceAIProbeTests` と書くと、
    UI テストに当たらないので「当たる UI テストがありません」で止まっていた。`MeasureGate` が名指しと読む語
    （計測の試しの名前の一部・大文字小文字を問わない）は、UI テストに当たらなくても止めない（単体テストの台に届く）"""
    words = [w.strip() for w in re.split(r"[,、]", screens or "") if w.strip()]
    if wants_all(screens):
        return [f"-only-testing:{TARGET}"], []
    chosen = {name for name in tests if name.startswith(f"{ALWAYS}/")}
    missing = []
    for word in words:
        if nfc(word) in ("none", "なし") or nfc(word) in SMALL_WORDS or nfc(word) in SIZES_WORDS:
            continue
        hits = [name for name, text in tests.items() if nfc(word) in nfc(text)]
        if not hits:
            if measures is None:
                measures = measure_names()
            if not any(nfc(word) in nfc(name) for name in measures):
                missing.append(word)
        chosen.update(hits)
    # `SmokeTests` は全件なのでクラスごと渡す（1件ずつより短い）
    args = [f"-only-testing:{TARGET}/{ALWAYS}"]
    args += [f"-only-testing:{TARGET}/{name}" for name in sorted(chosen) if not name.startswith(f"{ALWAYS}/")]
    return args, missing


# ---- 全部の回を「先に流す段」と「分けた段」に割る（2026-10-31 判断・#429） -----------------
# run 778（41187923424）の実測: 全部の回 128 分のうち UI テストが 109 分（1台で1本ずつ順に流していた）。
# Mac を3台にして同時に流し、その前に「枝で変えた画面のテスト」だけを別の Mac で先に流す。
# 先に流した分が落ちたら、分けた段は走らない（全部の段まで進めずに止まる）。
# 先に流した分は分けた段から抜くので、テストの本数は変わらない（1本も足さない・減らさない）
TIMES = ROOT / "Tools" / "ui-test-times.json"
# 先に流す段の上限（秒・時間の表での見積もり）。先に流す段は単体テスト（run 778 で 8 分）と別の Mac で
# 同時に走るので、単体より短ければ通る回は延びない。起動の見張り（SmokeTests・90 秒）を含めて 7 分
FIRST_BUDGET = 420
# 「PR の検証」の UI テストの枠（秒・時間の表での見積もり。起動の見張りを含む）。2026-12-07（札 #847）:
# PR #846 の run 47695602901 は、関連テストを決められないファイル（Package.swift・Shims・識別子の無い Sources）で
# 全部に倒れ、UI テストの段が 20:38 から 240 分の job の上限まで走って取り消された（76 本で 87 分、まだ途中）。
# 組む・単体の段だけで 25〜30 分かかるので、UI は 10 分に収める。枠を越えた分は名前を出し、`/mac-check` で名指しして流す
PR_BUDGET = 600
# 識別子らしい文字列（`trunk.pocket` の形）。画面のコードとテストの両方に同じ文字列で現れる
IDENT = re.compile(r"^[a-z][A-Za-z0-9]*(?:\.[A-Za-z0-9_-]+)+$")
TYPE_DECL = re.compile(r"^(?:\w+\s+)*(?:enum|struct|class|extension)\s+(\w+)", re.M)


def read_index(directory=UI_DIR):
    """テストごとに {file, lines: 自分と呼ぶ補助の関数の行の範囲, literals: 文字列の集合, text: 本文} を返す。
    `read_tests` と同じ区切り（クラスの直下の関数）で、補助の関数を呼ぶ先までたどる。
    2つ目の戻り値は、クラスの無いファイル（`TripsTabWait.swift` などの共通の助け）ごとの型の名前"""
    index = {}
    loose = {}
    shared = shared_functions(directory)
    for path in sorted(directory.glob("*.swift")):
        source = path.read_text(encoding="utf-8")
        found = CLASS.search(source)
        if not found:
            loose[path.name] = set(TYPE_DECL.findall(source))
            continue
        cls = found.group(1)
        members = list(MEMBER.finditer(source))
        spans, bodies = {}, {**shared, **functions(source)}
        for i, member in enumerate(members):
            end = members[i + 1].start() if i + 1 < len(members) else len(source)
            spans[member.group(1)] = (source.count("\n", 0, member.start()) + 1, source.count("\n", 0, end) + 1)
        # クラスの頭（最初の関数より前・性質や定数）を変えたら、そのクラスのテストは全部が当たる
        head = (1, spans[members[0].group(1)][0]) if members else (1, source.count("\n") + 2)

        called = calls(bodies)

        def reach(name, seen):
            if name in seen or name not in bodies:
                return
            seen.add(name)
            # たどる順は本文に書いた関数の順（前と同じ順。本文をつなぐ `text` の並びが変わらない）
            for helper in bodies:
                if helper in called[name]:
                    reach(helper, seen)

        for name in bodies:
            if not name.startswith("test"):
                continue
            seen = set()
            reach(name, seen)
            index[f"{cls}/{name}"] = {
                "file": path.name,
                "lines": [spans[m] for m in seen if m in spans] + [head],
                "literals": {lit for m in seen for lit in STRING.findall(bodies[m])},
                "text": "\n".join(bodies[m] for m in seen),
            }
    return index, loose


def changed_files(diff_text):
    """unified diff から {ファイル: (新しい側の変えた行の集合, 足した行と消した行の本文)} を返す"""
    files, current, line = {}, None, 0
    for raw in diff_text.splitlines():
        if raw.startswith("diff --git "):
            current = None
        elif raw.startswith("+++ ") and current is None:
            name = raw[4:].strip()
            current = None if name == "/dev/null" else name[2:] if name.startswith("b/") else name
            if current:
                files.setdefault(current, (set(), []))
        elif raw.startswith("@@") and current:
            found = re.match(r"@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@", raw)
            line = int(found.group(1)) if found else 0
            # 消しただけの塊（+n,0）は、その位置の行を変えた行として数える
            if found and found.group(2) == "0":
                files[current][0].add(max(line, 1))
        elif current and raw.startswith("+"):
            files[current][0].add(line)
            files[current][1].append(raw[1:])
            line += 1
        elif current and raw.startswith("-"):
            files[current][1].append(raw[1:])
        elif current and raw.startswith(" "):
            line += 1
    return files


def tests_for_diff(diff_text, index, loose, root=ROOT):
    """枝で変えたファイルから、先に流す UI テストを選ぶ。{テスト: 選んだ理由} を返す。
    - UI テストのファイル: 変えた行を含む関数（呼ぶ先の補助の関数を含む）を持つテスト。
      クラスの頭（関数の前）を変えたら、そのクラスの全部
    - クラスの無い UI テストのファイル（共通の助け）: そこで宣言した型の名前を使うテスト
    - アプリのコード: 識別子らしい文字列（`trunk.pocket` の形）が、テストの文字列にそのまま現れるテスト。
      ファイルの今の中身と、消した行の両方から拾う（消した識別子を待つテストも先に落ちる）"""
    try:
        ui_prefix = UI_DIR.resolve().relative_to(root).as_posix() + "/"
    except ValueError:
        ui_prefix = None
    chosen = {}
    for path, (lines, texts) in changed_files(diff_text).items():
        if not path.endswith(".swift"):
            continue
        if ui_prefix and path.startswith(ui_prefix):
            name = path[len(ui_prefix):]
            if name in loose:
                for test, info in index.items():
                    if any(re.search(r"\b" + re.escape(t) + r"\b", info["text"]) for t in loose[name]):
                        chosen.setdefault(test, f"共通の助け {name}")
                continue
            for test, info in index.items():
                if info["file"] == name and any(a <= n < b for n in lines for a, b in info["lines"]):
                    chosen.setdefault(test, f"テストの {name}")
            continue
        # アプリのコードだけ見る（単体テスト・模型 `Shims/` は画面を変えない）
        if not path.startswith("Sources/"):
            continue
        sources = list(texts)
        if (root / path).exists():
            sources.append((root / path).read_text(encoding="utf-8", errors="replace"))
        idents = {lit for text in sources for lit in STRING.findall(text) if IDENT.match(lit)}
        for test, info in index.items():
            hit = sorted(idents & info["literals"])
            if hit:
                chosen.setdefault(test, f"{pathlib.Path(path).name} の {hit[0]}")
    return chosen


def read_times(path=None):
    try:
        data = json.loads((path or TIMES).read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return {}
    return {k: float(v) for k, v in data.get("seconds", {}).items()}


def estimate(tests, times):
    """時間の表に無いテスト（新しく足したもの）は、表の中央の値で見積もる（割り振りが崩れない）"""
    known = sorted(times[t] for t in tests if t in times) or [60.0]
    middle = known[len(known) // 2]
    return {t: times.get(t, middle) for t in tests}


def balance(tests, seconds, parts):
    """長いものから順に、いまいちばん軽い組に入れる（LPT）。同じ長さは名前の順（毎回同じ割り振り）"""
    bins = [[] for _ in range(parts)]
    load = [0.0] * parts
    for test in sorted(tests, key=lambda t: (-seconds[t], t)):
        i = min(range(parts), key=lambda k: (load[k], k))
        bins[i].append(test)
        load[i] += seconds[test]
    return bins, load


def plan(first_words, diff_text, parts, index=None, loose=None, times=None):
    """全部の回の割り振りを決める。
    返すのは {first: 先に流す段の引数, parts: 組ごとの引数, first_seconds, loads, notes, missing}"""
    if index is None:
        index, loose = read_index()
    times = read_times() if times is None else times
    runnable = {t for t in index if not only_when_named(t)}
    seconds = estimate(sorted(index), times)
    smoke = {t for t in runnable if t.startswith(f"{ALWAYS}/")}
    notes = []
    if first_words.strip() and not wants_all(first_words):
        # 指定があればそれを先に流す（`screens` と同じ書き方・`pick` をそのまま使う）。上限は掛けない
        args, missing = pick(first_words, {t: f"{t}\n" + "\n".join(sorted(index[t]["literals"])) for t in index})
        if missing:
            return {"missing": missing}
        first = {a.split(f"{TARGET}/", 1)[1] for a in args if a.count("/") >= 2} & set(index)
        notes.append(f"先に流す: 指定（{first_words}）")
        # 🔴 **名指しした回だけ流すテスト（ONLY_WHEN_NAMED）も、`first` で名指しすれば先に流す**（2026-10-31）。
        # 前は流せる一覧から外してから選んでいたので、`first=PerformanceTests` が黙って0本になった
        # （`claude/app-perf-429` と合わせた木で見つかった）。分けた組には入れない（全部の回では流さない決まりのまま）
        named = sorted(t for t in first if only_when_named(t))
        if named:
            notes.append("名指しした回だけ流すテストを、指定どおり先に流す: " + "・".join(named))
    else:
        found = tests_for_diff(diff_text, index, loose or {})
        first, used, later = set(), sum(seconds[t] for t in smoke), []
        # 短いものから詰める（上限の中で、変えた画面のテストをなるべく多く先に見る）
        # 🔴 **名指しした回だけ流すテストは、差分から選ばない**（2026-10-31・見直しの指摘）。`seconds` には名指し専用も
        # 入っているので、`runnable`（名指し専用を除いたもの）で絞る。入れると全部の回で家具の脚の接写などが流れる
        for test in sorted((t for t in found if t in runnable and t not in smoke), key=lambda t: (seconds[t], t)):
            if used + seconds[test] <= FIRST_BUDGET:
                first.add(test)
                used += seconds[test]
                notes.append(f"先に流す: {test}（{found[test]}・見積もり {seconds[test]:.0f} 秒）")
            else:
                later.append(test)
        if later:
            notes.append(f"変えた画面のテストのうち {len(later)} 本は、先に流す段の上限（{FIRST_BUDGET} 秒）を越えるので"
                         f"分けた段で流す: " + "・".join(later[:5]) + (" ほか" if len(later) > 5 else ""))
        if not found:
            notes.append("枝で変えた画面の UI テストは見つからなかった（先に流すのは起動の見張りだけ）")
    first_all = first | smoke
    rest = sorted(t for t in runnable if t not in first_all)
    bins, load = balance(rest, seconds, parts)
    groups = [[f"-only-testing:{TARGET}/{t}" for t in sorted(group)] for group in bins[:-1]]
    # 🔴 **最後の組は「全部から、ほかで流すものを抜いた残り」**。この台本が読み落としたテスト
    # （書き方が変わって関数の区切りに当たらないもの）も、ここで必ず流れる（黙って減らない）
    others = first_all | {t for group in bins[:-1] for t in group}
    groups.append([f"-only-testing:{TARGET}"] + [f"-skip-testing:{TARGET}/{t}" for t in sorted(others)])
    first_args = [f"-only-testing:{TARGET}/{ALWAYS}"] + [f"-only-testing:{TARGET}/{t}" for t in sorted(first)
                                                          if t not in smoke]
    return {"first": first_args, "parts": groups, "first_seconds": sum(seconds[t] for t in first_all),
            "loads": load, "notes": notes, "missing": [], "counts": [len(first_all)] + [len(b) for b in bins]}


def times_from_log(log_text):
    """xcodebuild の全文ログから、UI テスト1本ずつの秒数を読む
    （`Test Case '-[JourneyPhotoUITests.X testY]' passed (12.3 seconds).`）"""
    found = re.findall(r"Test Case '-\[" + TARGET + r"\.(\w+) (\w+)\]' (?:passed|failed|skipped) \(([0-9.]+) seconds\)",
                       log_text)
    return {f"{cls}/{name}": round(float(sec), 1) for cls, name, sec in found}


def main_plan(argv):
    """python3 Tools/pick-ui-tests.py --plan <組の数> <出す場所> <先に流す語> [<diff のファイル>]"""
    parts, out, words = int(argv[0]), pathlib.Path(argv[1]), argv[2]
    diff_text = ""
    if len(argv) > 3 and pathlib.Path(argv[3]).is_file():
        diff_text = pathlib.Path(argv[3]).read_text(encoding="utf-8", errors="replace")
    result = plan(words, diff_text, parts)
    if result["missing"]:
        print("::error::先に流す語に当たる UI テストがありません: " + " / ".join(result["missing"]), file=sys.stderr)
        return 2
    out.mkdir(parents=True, exist_ok=True)
    (out / "first.txt").write_text("\n".join(result["first"]) + "\n", encoding="utf-8")
    for i, group in enumerate(result["parts"], 1):
        # 空の組は空のファイルにする（`Tools/xcode-test.sh` は、渡された一覧が空なら何も流さない）
        (out / f"part-{i}.txt").write_text("".join(f"{a}\n" for a in group), encoding="utf-8")
    counts = result["counts"]
    lines = [f"- 先に流す段: {counts[0]} 本・見積もり {result['first_seconds'] / 60:.1f} 分"]
    lines += [f"- 分けた段 {i}: {counts[i]} 本・見積もり {sec / 60:.1f} 分" for i, sec in enumerate(result["loads"], 1)]
    lines += [f"- {note}" for note in result["notes"]]
    (out / "plan.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))
    return 0


def fit_pr_budget(chosen, times=None, budget=None):
    """PR の検証で流す分を、時間の枠（`PR_BUDGET`）に詰める。(流す, 流さない) を返す。
    - PR が変えた UI テストそのもの（理由が「テストの …」。クラスの頭を変えたときはクラスの全部）は、**枠に関係なく全部流す**
      （変えたテストが一度も流れずに main に入らないように。長くなりすぎる分は UI の段の上限 25 分で止める）
    - 枠で詰めるのは、アプリのファイルから選んだ分だけ。短いものから（`plan` の先に流す段と同じ詰め方）"""
    times = read_times() if times is None else times
    budget = PR_BUDGET if budget is None else budget
    seconds = estimate(sorted(chosen), times)
    # 起動の見張りはいつも流すので、先に枠から引く（表に無ければ中央の値で1本と見る）
    smoke = [sec for t, sec in times.items() if t.startswith(f"{ALWAYS}/")]
    used = sum(smoke) if smoke else estimate([ALWAYS], times)[ALWAYS]
    edited = [t for t in chosen if chosen[t].startswith("テストの ")]
    used += sum(seconds[t] for t in edited)
    kept, dropped = list(edited), []
    for test in sorted((t for t in chosen if t not in edited), key=lambda t: (seconds[t], t)):
        if used + seconds[test] <= budget:
            kept.append(test)
            used += seconds[test]
        else:
            dropped.append(test)
    return sorted(kept), sorted(dropped)


def main_related(argv):
    """PR差分から関連UIテストを選ぶ。影響を判定できないアプリ変更は全件検証。
    `--pr` を付けると全件には倒さず、選べた分を時間の枠（`PR_BUDGET`）に詰める（「PR の検証」・札 #847）"""
    pr = "--pr" in argv
    argv = [a for a in argv if a != "--pr"]
    diff_text = pathlib.Path(argv[0]).read_text(encoding="utf-8")
    index, loose = read_index()
    if not index:
        print("::error::UIテストの一覧が読めません", file=sys.stderr)
        return 1
    changes = changed_files(diff_text)
    if not changes and diff_text.strip() and not pr:
        print("::warning::差分を解析できないため全件実行", file=sys.stderr)
        print(f"-only-testing:{TARGET}")
        return 0
    chosen = {}
    uncertain = []
    unit_covered = []
    # 共有カードの描画は画面操作ではなく純粋なレンダリング処理。
    # SignatureShareCardRendererTests の単体検証と起動スモークで確認する。
    # 対象を明示し、ほかの Sources 変更まで誤って除外しない。
    unit_covered_paths = {
        "Sources/JourneyPhoto/Services/SignatureShareCardRenderer.swift",
        # Offline country outlines are data consumed only by the share-card
        # renderer; the renderer's unit tests plus startup smoke cover this
        # path without running unrelated full-screen screenshot suites.
        "Sources/JourneyPhoto/Resources/country-outlines.json",
        # 地図の計算・字の折り返し・県の輪郭も共有カードだけが使う（ShareCardMapTests・2026-11-04）
        "Sources/JourneyPhoto/Services/ShareCardMap.swift",
        "Sources/JourneyPhoto/Services/ShareCardText.swift",
        "Sources/JourneyPhoto/Resources/japan-prefectures.json",
    }
    ui_prefix = UI_DIR.relative_to(ROOT).as_posix() + "/"
    for path, (lines, texts) in changes.items():
        if path in unit_covered_paths:
            unit_covered.append(path)
        elif path.startswith("Sources/") and path.endswith(".swift"):
            # ファイルごとに判定する。別のファイルで一致したからといって見逃さない。
            one = tests_for_diff(diff_text_for_path(diff_text, path), index, loose)
            if one:
                for test, why in one.items():
                    chosen.setdefault(test, why)
            else:
                uncertain.append(path)
        elif path.startswith(ui_prefix) and path.endswith(".swift"):
            one = tests_for_diff(diff_text_for_path(diff_text, path), index, loose)
            if one:
                # 変えた UI テストそのものの理由（「テストの …」）を、アプリのファイルから選んだ理由より優先して残す
                # （`fit_pr_budget` がこの理由で先に詰める）
                for test, why in one.items():
                    if why.startswith("テストの ") or test not in chosen:
                        chosen[test] = why
            else:
                uncertain.append(path)
        elif path.startswith(("Sources/", "UITests/", "Resources/", "Shims/")) or path in ("project.yml", "Tools/pick-ui-tests.py", "Tools/xcode-test.sh", "Package.swift"):
            uncertain.append(path)
    # バイナリ差分・モード変更・リネームなど、+++ 行がない変更も検出する。
    # git diff --find-renames のヘッダーは a/path b/path 形式。
    for block in re.split(r"(?=^diff --git )", diff_text, flags=re.M):
        header = block.splitlines()[0] if block.startswith("diff --git ") else ""
        match = re.match(r"diff --git a/(.+) b/(.+)$", header)
        if not match:
            if header:
                uncertain.append("解析不能な差分ヘッダー")
            continue
        old_path, new_path = match.groups()
        if new_path in changes and old_path == new_path:
            continue
        impacted = (old_path, new_path)
        if any(p.startswith(("Sources/", "UITests/", "Resources/", "Shims/")) or
               p in ("project.yml", "Tools/pick-ui-tests.py", "Tools/xcode-test.sh", "Package.swift")
               for p in impacted):
            uncertain.append(new_path)
    # 削除・リネーム前のパスも評価する。+++ /dev/null のファイルは changed_files に出ない。
    for block in re.split(r"(?=^diff --git )", diff_text, flags=re.M):
        if "+++ /dev/null" not in block:
            continue
        old_paths = [line[6:] for line in block.splitlines() if line.startswith("--- a/")]
        for removed in old_paths:
            if removed.startswith(("Sources/", "UITests/", "Resources/", "Shims/")) or removed in ("project.yml", "Tools/pick-ui-tests.py", "Tools/xcode-test.sh", "Package.swift"):
                uncertain.append(removed)
    if unit_covered:
        print("共有カード描画は単体テスト＋起動スモークで確認: " + ", ".join(unit_covered), file=sys.stderr)
    if uncertain and not pr:
        print("::warning::関連テストを特定できず全件実行: " + ", ".join(uncertain), file=sys.stderr)
        print(f"-only-testing:{TARGET}")
        return 0
    if uncertain:
        # PR の検証は全部に倒さない（全部は手で名指しした回だけ・CLAUDE.md「Mac のテストは毎回30分以内」）
        print(f"::notice::関連テストを決められないファイルが {len(set(uncertain))} 件（全部の UI テストは流さない）: "
              + ", ".join(sorted(set(uncertain))[:8]) + (" ほか" if len(set(uncertain)) > 8 else ""), file=sys.stderr)
    print(f"-only-testing:{TARGET}/{ALWAYS}")
    found = {t: why for t, why in chosen.items() if not only_when_named(t) and not t.startswith(f"{ALWAYS}/")}
    selected, dropped = fit_pr_budget(found) if pr else (sorted(found), [])
    for test in selected:
        print(f"-only-testing:{TARGET}/{test}")
    print(f"関連UIテスト: {len(selected)}本", file=sys.stderr)
    if dropped:
        print(f"::notice::時間の枠（{PR_BUDGET} 秒）に入らず流さなかった関連UIテスト {len(dropped)}本。"
              "見たいときは /mac-check の screens に名指しする: " + ", ".join(dropped), file=sys.stderr)
    return 0


def diff_text_for_path(diff_text, path):
    """unified diffの指定ファイルの部分だけを取り出す。"""
    blocks = re.split(r"(?=^diff --git )", diff_text, flags=re.M)
    return "".join(block for block in blocks if block.startswith("diff --git ") and
                   re.search(r"^\+\+\+ b/" + re.escape(path) + r"$", block, re.M))


def main():
    if len(sys.argv) > 2 and sys.argv[1] == "--related":
        return main_related(sys.argv[2:])
    if len(sys.argv) > 1 and sys.argv[1] == "--only-when-named":
        print("\n".join(ONLY_WHEN_NAMED))
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--jobs":
        # どの job を流すか（`ios-testflight.yml` の「UIテストの分割実行を判定」の1か所だけが呼ぶ・式を2つ書かない）。
        # python3 Tools/pick-ui-tests.py --jobs <submit> <storeShots> <screens> [<unit> [<runner>]]  → 「名前=true|false」を1行ずつ。
        # 最後に pre-parts（単体と先に流す分の job の matrix。unit が false なら先に流す分だけ）
        submit, store = (sys.argv[2:4] + ["", ""])[:2]
        screens = sys.argv[4] if len(sys.argv) > 4 else ""
        if misread_build(screens):
            print(f"::error::screens が「{screens}」です。ビルドだけの回は前後に空白を付けずに build と書いてください", file=sys.stderr)
            return 2
        unit = (sys.argv[5] if len(sys.argv) > 5 else "") != "false"
        why = refused(submit == "true", store == "true", screens, unit, (sys.argv[6] if len(sys.argv) > 6 else "") or RUNNERS[0])
        if why:
            print(f"::error::{why}", file=sys.stderr)
            return 2
        for name, value in jobs(submit == "true", store == "true", screens).items():
            print(f"{name}={'true' if value else 'false'}")
        print("pre-parts=" + json.dumps(["unit", "first"] if unit else ["first"], separators=(",", ":")))
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--narrow":
        # 絞った回を分けて流すときの割り振り（先に流す分だけ・分けた組 1〜3 は流さない）。中身は1台の回と同じ `pick`
        # python3 Tools/pick-ui-tests.py --narrow <出す場所> <screens>
        out, screens = pathlib.Path(sys.argv[2]), (sys.argv[3] if len(sys.argv) > 3 else "")
        args, missing = pick(screens, read_tests())
        if missing:
            print("::error::次の語に当たる UI テストがありません: " + " / ".join(missing), file=sys.stderr)
            return 2
        out.mkdir(parents=True, exist_ok=True)
        (out / "first.txt").write_text("\n".join(args) + "\n", encoding="utf-8")
        lines = [f"- 先に流す段（単体テストと同時・別の Mac）: screens に名指しした UI テストと起動の見張り（{len(args)} 行）"]
        lines += [f"  - {a.split(f'{TARGET}/', 1)[-1]}" for a in args]
        lines += ["- 分けた組 1〜3: 流さない（絞った回）"]
        (out / "plan.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
        print("\n".join(lines))
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--kinds":
        # 大きい機種のあとで流す機種の組（空白区切り）。印が無ければ何も出さない
        print(" ".join(size_kinds(sys.argv[2] if len(sys.argv) > 2 else "")))
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--small":
        # 小さい iPhone（375pt）で流す一覧。印が無ければ何も出さずに 0（流さない）
        screens = sys.argv[2] if len(sys.argv) > 2 else ""
        if not wants_small(screens):
            return 0
        args, why = small_args(screens, read_tests())
        if why:
            print(f"::error::{why}", file=sys.stderr)
            return 2
        print("\n".join(args))
        return 0
    if len(sys.argv) > 1 and sys.argv[1] == "--plan":
        return main_plan(sys.argv[2:])
    if len(sys.argv) > 2 and sys.argv[1] == "--count-log":
        # 流れた本数を数える（分けて流した回が、前の1台の回と同じ本数か）。同じテストが2つの台で流れたら名指し
        text = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8", errors="replace")
        ui = re.findall(r"Test Case '-\[" + TARGET + r"\.(\w+ \w+)\]' (passed|failed|skipped)", text)
        unit = re.findall(r"Test Case '-\[JourneyPhotoTests\.\w+ \w+\]' (?:passed|failed|skipped)", text)
        names = [n for n, _ in ui]
        # xctest の束ごとの「Executed N tests」も足す（名前の書き方で上の数え方から漏れたものも数に入る）
        executed = {}
        for bundle, count in re.findall(r"Test Suite '(\w+)\.xctest' (?:passed|failed) at [^\n]*\n\s*Executed (\d+) test", text):
            executed[bundle] = executed.get(bundle, 0) + int(count)
        print(f"### 流れたテスト: 単体 {len(unit)} 本・UI {len(set(names))} 本"
              f"（落ちた UI {len({n for n, r in ui if r == 'failed'})} 本）")
        print("xcodebuild の数（束ごとの Executed の合計）: "
              + "・".join(f"{b} {c} 本" for b, c in sorted(executed.items())))
        dup = sorted({n for n in names if names.count(n) > 1})
        if dup:
            print("UI で2回以上流れたもの: " + " / ".join(dup))
        return 0
    if len(sys.argv) > 2 and sys.argv[1] == "--times-from-log":
        # 時間の表に足す: python3 Tools/pick-ui-tests.py --times-from-log <xcodebuild-full.log> "<どの回か>"
        # 2026-12-07（札 #847）: 作り直さずに足す（ログにあるテストは新しい数で上書き、無いテストは前の数を残す）。
        # 途中で止まった回や絞った回のログでも、表が縮まない
        seconds = times_from_log(pathlib.Path(sys.argv[2]).read_text(encoding="utf-8", errors="replace"))
        if not seconds:
            print("ログに UI テストの時間が見つかりません", file=sys.stderr)
            return 1
        merged = {**read_times(), **seconds}
        try:
            before = json.loads(TIMES.read_text(encoding="utf-8")).get("source", "")
        except (OSError, ValueError):
            before = ""
        source = "・".join(s for s in (before, sys.argv[3] if len(sys.argv) > 3 else "") if s)
        TIMES.write_text(json.dumps({"source": source,
                                     "seconds": dict(sorted(merged.items()))},
                                    ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
        print(f"{len(seconds)} 本の時間を {TIMES.name} に足しました（表は {len(merged)} 本）")
        return 0
    screens = sys.argv[1] if len(sys.argv) > 1 else ""
    # **全部のときはファイルを読まない**（2026-10-17）。上げる回（submit=true）はいつも全部で、
    # UI テストのファイルの書き方に左右される理由が無い
    if wants_all(screens):
        print(f"-only-testing:{TARGET}")
        return 0
    tests = read_tests()
    if not tests:
        print(f"UI テストが読めません（{UI_DIR}）", file=sys.stderr)
        return 1
    args, missing = pick(screens, tests)
    if missing:
        print("::error::次の語に当たる UI テストがありません: " + " / ".join(missing), file=sys.stderr)
        print("テストの名前（`Class/test…`）か、撮る絵の名前の一部で指す。候補:", file=sys.stderr)
        for name in sorted(tests):
            print(f"  {name}", file=sys.stderr)
        return 2
    print("\n".join(args))
    return 0


if __name__ == "__main__":
    sys.exit(main())
