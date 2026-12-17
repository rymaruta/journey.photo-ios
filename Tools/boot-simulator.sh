#!/usr/bin/env bash
#
# シミュレーターを、job の頭で裏で起こし始め（start）、テストの前に起動しきるのを待つ（wait）。
#
#     DEVICE="iPhone 18 Pro Max" bash Tools/boot-simulator.sh start   # 起こし始めて、すぐ戻る
#     DEVICE="iPhone 18 Pro Max" bash Tools/boot-simulator.sh wait    # 起動しきるまで待つ（起こしていなければ起こす）
#
# **2026-12-02 判断（札 #811）**: 単体テストの段の頭で、シミュレーターの初めての起動に約 200 秒かかっていた
# （温めの「起動 202〜221 秒」・run 2104・2120）。その間、ほかには何もしていない。分けて流す台
# （`.github/actions/mac-test-part`）は組んだ品を落としてほどく間、1台で流す `build` の job は控えから戻す間に、
# 裏で起こしておく。待つのは組む段・流す段の前（`bootstatus -b`）。
# 🔴 **組む段と重ねない。** 組む段の間に起こすと、初めての起動の重い仕事とぶつかって組む段が 644 → 2168 秒に延びた
# （run 1886・`Tools/xcode-test.sh` の注記）。だから `build` の job でも、組む段の前に `wait` で待ち終える。
#
# 待った秒は `measured [sim] …` の行で出す（`Tools/xcode-test.sh` の見張りと同じ形）。
# 起こせなくても落とさない（xcodebuild が自分で起こす・テストの結果が本来の見張り）
set -u

mode="${1:?start か wait を渡す}"
DEVICE="${DEVICE:-$(python3 "$(dirname "$0")/pick-simulator.py")}"
# 名前から1台に決めて UDID で扱う（同じ名前の台が iOS ごとにあり、名前だと別の台を起こす。2026-12-04 判断・run 2149）
# `SIM_UDID` があればそれを使う（2026-12-17 判断・札 #961: 起こしたあとの機種探し（`simctl list`）が 3 分以上戻らない回があった。
# 起こす前に1回だけ決めて渡す。`.github/actions/mac-test-part`）
UDID="${SIM_UDID:-$(python3 "$(dirname "$0")/pick-simulator.py" --udid "$DEVICE" 2>/dev/null || echo "$DEVICE")}"
mark="${RUNNER_TEMP:-/tmp}/jp-sim-boot-started"

case "$mode" in
    start)
        date +%s > "$mark"
        # job の段をまたいで動かす（段が終わっても止めない）。出力は捨てる（起動の可否は wait で見る）
        nohup sh -c 'xcrun simctl boot "$1"; xcrun simctl bootstatus "$1" -b' _ "$UDID" >/dev/null 2>&1 &
        echo "シミュレーターを裏で起こし始めました: $DEVICE"
        ;;
    wait)
        t0=$(date +%s)
        # 起こし始めていない・起こしている途中なら boot は「今の状態では起こせない」で戻る。どちらも bootstatus が待つ
        xcrun simctl boot "$UDID" >/dev/null 2>&1 || true
        # 起動の待ちに上限を置く（2026-12-04 判断・`store-status-bar.sh` と同じ理由）
        limit="${BOOT_WAIT_LIMIT:-600}"
        xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 &
        boot_pid=$!
        ( sleep "$limit"; kill "$boot_pid" 2>/dev/null ) >/dev/null 2>&1 &
        guard=$!
        wait "$boot_pid" || echo "::warning::シミュレーター（${DEVICE}）の起動を ${limit} 秒で確かめられませんでした"
        kill "$guard" 2>/dev/null || true
        waited=$(( $(date +%s) - t0 ))
        if [ -f "$mark" ]; then
            echo "measured [sim] 起動を待った ${waited}s（起こし始めてから $(( $(date +%s) - $(cat "$mark") ))s）"
        else
            echo "measured [sim] 起動を待った ${waited}s（ここで起こした）"
        fi
        ;;
    *)
        echo "使い方: boot-simulator.sh start | wait" >&2
        exit 2
        ;;
esac
exit 0
