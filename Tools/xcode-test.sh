#!/usr/bin/env bash
#
# Mac の CI で、本物の Xcode のテストを**組む → 単体 → UI** の3段に分けて流す
# （`ios-testflight.yml` と `ios-pr.yml` の両方が使う）。
#
#     bash Tools/xcode-test.sh build                         # 組むだけ（build-for-testing）
#     bash Tools/xcode-test.sh unit <結果.xcresult>           # 単体テスト（JourneyPhotoTests）
#     bash Tools/xcode-test.sh ui <結果.xcresult> [<一覧>]    # UI テスト。一覧は Tools/pick-ui-tests.py の出力
#
# **2026-10-17 判断: 1回の `test` を3段に分けた。** 前は単体と UI を1回の `xcodebuild test` で
# 流していたので、単体テストが落ちる回も UI テスト（33分・run 462）を最後まで待ってから赤に
# なった。単体（6分）を先に流し、落ちたらそこで止める（ワークフローの次の段が走らない）。
# 組むのは1回だけ（`test-without-building` は組んだものを使い回す）。
#
# 書き方の理由（`-sdk` を渡さない・arm64 に絞る・xcodebuild を直に叩く）は
# `ios-testflight.yml` の「組む」の段の注記。
#
# **macOS の /bin/bash は 3.2**（`mapfile` も `${var,,}` も無い）。それで書く。
set -euo pipefail
cd "$(dirname "$0")/.."

mode="${1:?build / unit / ui のどれかを渡す}"
LOG="${XCODE_LOG:-/tmp/xcodebuild-full.log}"
# 2026-12-17 判断（札 #961）: 段の中の時間を `measured [xt] …` の行で出す（この道具が起動してからの秒）。
# PR の検証の単体の段で、「組む段の品で流します」の行が出るまでに 2.4〜4.6 分かかっていた（run 49934426221 ほか 10 回）。どこで使うかは行で分かる
phase() { echo "measured [xt] $mode $1 ${SECONDS}s"; }
if command -v sysctl >/dev/null 2>&1; then
    echo "measured [host] cpu=$(sysctl -n hw.ncpu 2>/dev/null) mem=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824 ))GB"
fi
# 機種名は固定しない（Xcode が上がると入っているシミュレータが替わる）。
# 3段で同じ機種を使うよう、ワークフローが `DEVICE` を渡せる
DEVICE="${DEVICE:-$(python3 Tools/pick-simulator.py)}"
echo "シミュレータ: $DEVICE"
# 名前から1台に決めて、xcodebuild にも UDID（`id=`）で渡す（2026-12-04 判断・run 2149）。同じ名前の台が iOS ごとにあり、
# 名前で渡すと xcodebuild と `simctl` が別の台を起こして、2〜3台が同時に動きランナーが応答しなくなった
SIM_UDID="$(python3 Tools/pick-simulator.py --udid "$DEVICE" 2>/dev/null || true)"
if [ -n "$SIM_UDID" ]; then
    SIM_DEST="platform=iOS Simulator,id=$SIM_UDID"
else
    SIM_DEST="platform=iOS Simulator,name=$DEVICE,arch=arm64"
fi
phase "行き先を決めた"

# **1本ごとの時間の上限（秒）。** 2026-10-18 判断。
# 🔴 上限が無いと、1本が待ち続けたときに段ごと 90分のジョブの上限まで抜けられない。
# run 233（#274）: xcodebuild が 63秒止まって起動の頼みが遅れ、1本目が「Timed out while launching
# application」で落ちたあと、2本目の起動は「起動の進み具合 0」のまま 72分待ち続けて取り消された
# （signal 19 を送れなかった起動が終わらない）。どの1本で止まったかも結果に残らなかった。
# 上限を越えた1本は Xcode が止め（spindump を取り、テストの実行役を立て直す）、**その1本だけ落として
# 次へ進む**。結果（xcresult）にはその1本が「時間の上限を越えた」として残る。
# Xcode は上限を分単位に切り上げる（60 未満は 60）。
#
# 数の根拠（成功した run 225〜232・TestFlight 515〜522 の xcodebuild のログ、計10回の実測）:
#   - UI テスト: 画面を全部撮る `ScreenshotTests.testCapturesEveryScreen` がいちばん長く 362〜462秒。
#     それ以外は最長 119秒（起動直後の `MedalViewerTests.testNameSideCloseAfterSpin`）。
#     → 既定 300秒（119 の約2.5倍）。全部撮る1本だけはテストの中で `executionTimeAllowance` を
#       1200秒に上げ、上限（maximum）も 1200秒（462 の約2.6倍）。上限はテスト側の指定も頭打ちにする
#   - 単体テスト: 最長 2.3秒（Linux の模型・4088件）。Xcode の最小の 60秒（約25倍）
# 長いテストを足して上限に当たったら、ここの数ではなく、そのテストの `executionTimeAllowance` を
# 実測の2〜3倍で付ける（既定を上げると、詰まった1本を待つ時間が全部のテストで延びる）。
# `Tools/check-config.py` が、この数・渡し方・全部撮る1本の指定を見張る
UNIT_TIME_ALLOWANCE=60
UNIT_TIME_MAXIMUM=60
UI_TIME_ALLOWANCE=300
UI_TIME_MAXIMUM=1200

# `set -u` の bash 3.2 は空の "$@" を「未定義」と言うので、`shift` で進める
shift
case "$mode" in
    build)
        action="build-for-testing"
        extra=""
        ;;
    unit)
        result="${1:?結果の .xcresult の置き場を渡す}"
        rm -rf "$result"
        action="test-without-building"
        # PR can opt into one directly affected suite; TestFlight retains
        # the full JourneyPhotoTests bundle by leaving this variable unset.
        # 空白で区切って複数の組を渡せる（共有カード: 描画と地図の計算の2組・2026-11-04）
        extra="-resultBundlePath $result"
        for suite in ${UNIT_ONLY_TESTING:-JourneyPhotoTests}; do
            extra="$extra -only-testing:$suite"
        done
        # 計測のための試し（端末の AI に10組を通す `OnDeviceAIProbeTests` など）は、名指しした回だけ走る
        # （CLAUDE.md「計測は名指しした回だけ」・2026-11-20 run 1602 で 138秒かかり1本の上限 60秒を超えた）。
        # 名指しは `inputs[screens]`（呼び手の env `SCREENS`）。xcodebuild は `TEST_RUNNER_` の頭を外してテストに渡す
        export TEST_RUNNER_JP_SCREENS="${SCREENS:-}"
        # 🔴 **単体テストはシステムの通知の窓口に触らない**（2026-12-07・札 #848。`PendingNotificationRemoval.disabled`）。
        # iOS 27.2 のシミュレーターで、窓口の最初の1回（`[test-warmup]`）が回ごとに 0.01〜385秒と揺れた
        # （2026-12-06〜07 の単体の台 8 回: 0.01・11・12・40・116・212・295・385秒）。テストは窓口の答えを確かめていない
        export TEST_RUNNER_JP_NO_SYSTEM_NOTIFICATIONS=1
        extra="$extra -test-timeouts-enabled YES"
        extra="$extra -default-test-execution-time-allowance $UNIT_TIME_ALLOWANCE"
        extra="$extra -maximum-test-execution-time-allowance $UNIT_TIME_MAXIMUM"
        # 単体テストを同じ Mac の中で並べて流す（2026-12-17・札 #961）。シミュレーターの複製ごとに別のプロセスで、組ごとに割り振る
        # （プロセス全体の共有物は複製ごとに分かれるので、今より混ざらない）。台の数は増やさない。1 なら今まで通り1本ずつ
        if [ "${UNIT_PARALLEL_WORKERS:-1}" -gt 1 ]; then
            extra="$extra -parallel-testing-enabled YES -parallel-testing-worker-count $UNIT_PARALLEL_WORKERS"
        fi
        ;;
    ui)
        result="${1:?結果の .xcresult の置き場を渡す}"
        rm -rf "$result"
        action="test-without-building"
        extra="-resultBundlePath $result"
        extra="$extra -test-timeouts-enabled YES"
        extra="$extra -default-test-execution-time-allowance $UI_TIME_ALLOWANCE"
        extra="$extra -maximum-test-execution-time-allowance $UI_TIME_MAXIMUM"
        only=""
        if [ -n "${2:-}" ] && [ -f "$2" ]; then
            while IFS= read -r line; do
                [ -n "$line" ] && only="$only $line"
            done < "$2"
            # 🔴 **一覧のファイルを渡したのに中身が無い＝流すテストが無い組**（2026-10-31・見直しの指摘）。
            # 前は空（改行だけ）を「一覧が無い」と同じに扱い、UI テストを全部流していた
            if [ -z "$only" ]; then
                echo "一覧 $2 に流すテストがありません（空の組）。何も流しません"
                exit 0
            fi
        fi
        # 一覧を渡さなければ UI テストを全部
        only="${only:--only-testing:JourneyPhotoUITests}"
        # 名指しした回だけ流す UI テスト（`Tools/pick-ui-tests.py` の ONLY_WHEN_NAMED）は、一覧に名前が無ければ飛ばす。
        # 2026-10-22: 家具の脚の接写（約5分）が PR の検証・TestFlight の全部の回を延ばさないように
        for named in $(python3 Tools/pick-ui-tests.py --only-when-named); do
            case " $only " in
                # テストの名前で名指し（`/Class/test `）か、クラスの名前で名指ししたときは、その下のテスト（`/Class/…`）も
                *"/$named "*|*"/$named/"*) ;;
                *) only="$only -skip-testing:JourneyPhotoUITests/$named" ;;
            esac
        done
        extra="$extra $only"
        ;;
    *)
        echo "使い方: xcode-test.sh build | unit <xcresult> | ui <xcresult> [<一覧>]" >&2
        exit 2
        ;;
esac

# App Store 用の絵を撮る回（`STORE_STATUS_BAR=1`）は、状態のバーを Apple の決まった形にしてから流す（2026-11-23・札 #604）。
# かけられなければ止める（実機と違う状態のバーで撮らない）
if [ "$mode" = "ui" ] && [ "${STORE_STATUS_BAR:-}" = "1" ]; then
    bash Tools/store-status-bar.sh "$DEVICE" || exit 1
fi

# **別の台で組んだ品で流す**（2026-10-31・#429）。`XCTESTRUN` に xctestrun の置き場を渡すと、
# プロジェクトではなくその品で流す（`Tools/test-products.py unpack` が置き場を出す）。組む段では使えない
#
# **同じ台で組んだ回も、組む段が書いた xctestrun で流す**（札 #610・2026-11-28 判断）。
# プロジェクト（`-project -scheme`）で流すと、`test-without-building` でも毎回パッケージの依存を解き直す。
# run 1878 で単体 51秒・UI 56秒、1866・1870・1873・1875 でも単体 42〜57秒、この「Resolve Package Graph」だけで止まっていた。
# xctestrun は組む段（`build-for-testing`）がスキームから書いた物で、分けて流す回（#429）はもうこの形で流している。
# 置き場の xctestrun がちょうど1つのときだけ使う（Xcode が上がって古い物が残っているなど、迷うときはプロジェクトで流す）
if [ -z "${XCTESTRUN:-}" ] && [ "$mode" != "build" ]; then
    built="$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 4 -type f \
        -path '*/JourneyPhoto-*/Build/Products/*.xctestrun' 2>/dev/null || true)"
    if [ -n "$built" ] && [ "$(printf '%s\n' "$built" | wc -l | tr -d ' ')" = "1" ]; then
        XCTESTRUN="$built"
        echo "組む段の品で流します: $(basename "$built")"
    fi
fi
phase "品を見つけた"
if [ -n "${XCTESTRUN:-}" ]; then
    if [ "$mode" = "build" ]; then
        echo "XCTESTRUN は組んだ品で流すとき（unit・ui）だけ渡す" >&2
        exit 2
    fi
    # 組む設定（arm64 に絞る・プラグインの関所）は組む側の話なので、組んだ品で流すときは渡さない
    source_args="-xctestrun $XCTESTRUN"
else
    source_args="-project JourneyPhoto.xcodeproj -scheme JourneyPhoto"
    source_args="$source_args ARCHS=arm64 ONLY_ACTIVE_ARCH=YES -skipPackagePluginValidation -skipMacroValidation"
fi

mkdir -p "$(dirname "$LOG")"

# **単体の前に、シミュレーターが起動しきるのを待ってアプリを1回立ち上げておく**（札 #610・2026-11-28 判断）。
# 根拠（run 1870・1873・1875・1876・1882 の単体の段）: xcodebuild が自分でシミュレーターを起こしたその足で、
#   - `com.apple.instruments.deviceservice.lockdown` につなげず 120秒待つ（5回とも単体だけ。1873 は「service hub を bless できない」で
#     起動の約1分後に失敗）。UI の段では一度も出ない
#   - 通知の予約を消す最初の1回（`[test-warmup]`）が 40〜114秒
#   - 起こしてからアプリが立ち上がるまで 3〜4分（348MB を入れる）
# 単体の段は、ランナーでシミュレーターを**初めて**起こす段で、起こしている途中で流し始めると、中の仕組み（DTServiceHub・通知）が
# まだ揃っていない。`Tools/warm-simulator.sh` で起動しきる（`bootstatus -b`）のを待ち、アプリを入れて1回立ち上げてから流す。
# xcodebuild は自分で起こしていないので段の終わりに落とさず、UI の段も起こし直さない。
# 組む段の間に起こした run 1886 と、この形の run 1889 の両方で、lockdown の待ち 0回・`[test-warmup]` 14〜15ms・
# UI の段の頭は「始めから起動済み」。run 1889 の単体の段は 1012秒（前は 1277秒・run 1882）で、うち温めが 425秒
# （初めての起動 138秒・入れる 189秒・アプリの起動 50秒＋20秒）。残りの長い所はこの初めての起動と入れる時間。
# 🔴 **組む段の間に裏で起こさない。** run 1886 で試したら、初めての起動の重い仕事とぶつかって組む段が 644 → 2168秒に延び
# （Resolve Package Graph まで 11秒 → 6分、コンパイル 8 → 20分）、回の全体はかえって長くなった。
#
# **App Store 用の絵を撮る回（`STORE_STATUS_BAR=1`）は、UI の段でも温める**（2026-11-29 判断・札 #604）。
# この回は単体の段を流さない（30分に収める）ので、UI の段がその機種で初めてアプリを入れて立ち上げる。大型と中型は
# 別の機種なので、中型の段も冷えたまま始まる。根拠（run 1939・1944・1949）: 「アプリが立ち上がった」が 512〜610秒
# （いつもの UI の段は単体のあとで 19〜99秒・run 1937 ほか）。3回とも大型か中型のどちらかで、テストを動かす側が
# 支度の途中で落ちた（`handleStalledWait`）か、アプリを立ち上げられずに時間切れになり、絵が欠けて App Store に入れられなかった
#
# 🔴 **アプリを入れて立ち上げる温めは外さない（入れるのは温めと xcodebuild の2回のまま）**（2026-12-02・札 #811 で試して戻した）。
# 温めを外して「起動を待つだけ」にした run 2135 の単体の段: lockdown の 120秒待ちは出なかったが、通知の予約を消す最初の1回
# （`[test-warmup]`）が 171.8秒に戻った（温めのある run 2120 は 35.1秒）。いまの温めは、起動を job の頭から裏で進めておく
# （`Tools/boot-simulator.sh`）ので、入れる 24〜27秒・立ち上げ 4秒＋20秒（run 2129・2135 の UI の台）で、外して得る分より失う分が大きい。
# 前に温めが 8 分あまりかかったのは、起こしたその足で入れていたから（run 2104 で 起動 202秒・入れる 280秒、run 2120 で 204秒・163秒）
# 2026-12-07（札 #848）から、単体テストは通知の窓口に触らない（上の `TEST_RUNNER_JP_NO_SYSTEM_NOTIFICATIONS`）。温めは lockdown の待ちを
# 避けるために残す（外すかは、窓口に触らない形での数を見てから決める）
# xcrun の無い所（Linux の検査）では何もしない
if { [ "$mode" = "unit" ] || { [ "$mode" = "ui" ] && [ "${STORE_STATUS_BAR:-}" = "1" ]; }; } \
    && command -v xcrun >/dev/null 2>&1; then
    products="$(dirname "${XCTESTRUN:-}")"
    [ -n "${XCTESTRUN:-}" ] || products="$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 3 -type d \
        -path '*/JourneyPhoto-*/Build/Products' 2>/dev/null | head -1 || true)"
    if [ -n "$products" ]; then
        DEVICE="$DEVICE" bash Tools/warm-simulator.sh "$products" | tee -a "$LOG"
    fi
fi
phase "温め終わり"

# **流し始めから最初のテストまでの内訳を数で出す**（札 #610・2026-11-14 判断）。
# 単体テストの段で、結果の置き場を書いてから最初のテストが始まるまで 78〜526秒と回ごとに大きく違った
# （run 931・1197・1329・1330）。シミュレーターが起動した時と、テストを載せるアプリが立ち上がった時を
# 1秒ごとに見て `measured [sim] …` の行に秒だけ出す（端末の識別子・置き場は出さない）。
# 組む段と、xcrun の無い所（Linux の検査の偽の xcodebuild）では見ない
watcher=""
if [ "$mode" != "build" ] && command -v xcrun >/dev/null 2>&1; then
    (
        started=$(date +%s); booted=""; launched=""; limit=1800
        if xcrun simctl list devices booted 2>/dev/null | grep -qF "$DEVICE ("; then
            booted=1; echo "measured [sim] $mode 始めから起動済み" | tee -a "$LOG"
        fi
        while [ $(( $(date +%s) - started )) -lt $limit ]; do
            # 秒は見つけた後に数える（シミュレーターを起こしている間は `simctl list` 自体が1〜2分戻らず、
            # 前は問い合わせる前の秒を出していた。run 1873 の「起動 67s」は実際には段の頭から約200秒後に出た）
            if [ -z "$booted" ] && xcrun simctl list devices booted 2>/dev/null | grep -qF "$DEVICE ("; then
                booted=1; echo "measured [sim] $mode 起動 $(( $(date +%s) - started ))s" | tee -a "$LOG"
            fi
            if [ -z "$launched" ] && pgrep -f "JourneyPhoto.app/JourneyPhoto" >/dev/null 2>&1; then
                launched=1; echo "measured [sim] $mode アプリが立ち上がった $(( $(date +%s) - started ))s" | tee -a "$LOG"
            fi
            if [ -n "$booted" ] && [ -n "$launched" ]; then break; fi
            sleep 1
        done
    ) &
    watcher=$!
    # 載せる品の大きさ（入れる時間の手がかり。MB だけ）
    for product in JourneyPhoto.app JourneyPhoto.app/PlugIns/JourneyPhotoTests.xctest; do
        found="$(find "$HOME/Library/Developer/Xcode/DerivedData" -maxdepth 7 -type d \
            -path "*Debug-iphonesimulator/$product" 2>/dev/null | head -1 || true)"
        if [ -n "$found" ]; then
            echo "measured [sim] $mode $product $(du -sm "$found" | cut -f1)MB" | tee -a "$LOG"
        fi
    done
fi
stop_watcher() { if [ -n "$watcher" ]; then kill "$watcher" 2>/dev/null || true; fi; }
trap stop_watcher EXIT

# この回より新しいアプリの落ちた記録（.ips）だけを、失敗したときに読む印（2026-11-13・札 #596・`Tools/sim-crash-summary.py`）
crash_marker="$(mktemp)"
# `extra`・`source_args` は空白を含まない語の並び（置き場の名前・時間の上限・-only-testing:…）なので、わざと分けて渡す
# GitHub Actions に進捗を逐次出す。tail -n 400 は先頭400行が揃うまで出力を
# バッファするため、長い UI テストが停止したように見える原因になる。
# pipefail により xcodebuild の失敗は tee 越しでも検知する。
# shellcheck disable=SC2086
xcodebuild \
    $source_args \
    -destination "$SIM_DEST" \
    $extra \
    "$action" 2>&1 | tee -a "$LOG" || {
        echo "::group::error: と落ちたテストの行だけ"
        grep -E "error:|Failing tests|\*\* TEST|' failed \(" "$LOG" | sort -u | head -200 || true
        echo "::endgroup::"
        # アプリが落ちた回は、落ちたスレッドの積みを `[simCrash]` の行で出す（XCTest の失敗の文は1行だけ）
        echo "::group::シミュレーターでアプリが落ちた記録"
        python3 Tools/sim-crash-summary.py "$crash_marker" || true
        echo "::endgroup::"
        phase "xcodebuild が落ちた"
        exit 1
    }
phase "xcodebuild 終わり"
