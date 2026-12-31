#!/usr/bin/env bash
#
# Mac の CI で使う Xcode を選ぶ（2026-10-31・#429。UI テストを分けて流す台で使う）。
#
#     bash Tools/select-xcode.sh            # Tools/toolchain.env の JP_XCODE（入っていなければ、いちばん新しい Xcode）
#     JP_RUNNER=macos-26 bash Tools/select-xcode.sh   # macos-26 の台では JP_XCODE_MACOS_26（2026-12-31）
#     bash Tools/select-xcode.sh 26.3.0     # この版（組んだ台と同じ版）。無ければ、いちばん新しいものにして警告
#
# 選び方は `ios-testflight.yml` の「Xcodeを選択（iOS 27 SDK）」と同じ——版は `Xcode_26.3.0.app` の
# 名前から読む（`xcodebuild -version` を20回叩くと1つが落ちて段ごと死んだ・run 69）。
# 組んだ台と流す台で Xcode が違うと、組んだ品が動かないことがある（ランナーの像の入れ替わりの間に起こりうる）。
# だから組んだ台の版を受け取り、同じ版を選ぶ。
# 選んだ版を `DEVELOPER_DIR`（GITHUB_ENV）と `version`（GITHUB_OUTPUT）に書き、標準出力にも出す
set -u

want="${1:-}"
newest="$(ls -d ${XCODE_APPS_DIR:-/Applications}/Xcode_*.app 2>/dev/null \
          | sed 's#.*/Xcode_##; s#\.app$##' \
          | grep -E '^[0-9]+(\.[0-9]+)*$' \
          | sort -V | tail -1)"
ver="$newest"
# 版を渡されなければ、Tools/toolchain.env で決めた版（2026-12-17 判断・理由は toolchain.env の JP_XCODE）。
# 入っていなければ、いちばん新しいものにして警告する
key=JP_XCODE
[ "${JP_RUNNER:-}" = "macos-26" ] && key=JP_XCODE_MACOS_26
if [ -z "$want" ]; then
    pinned="$(grep -E "^${key}=" "$(dirname "$0")/toolchain.env" 2>/dev/null | tail -1 | cut -d= -f2)"
    if [ -n "$pinned" ]; then
        if [ -d "${XCODE_APPS_DIR:-/Applications}/Xcode_$pinned.app/Contents/Developer" ]; then
            ver="$pinned"
        else
            echo "::warning::Tools/toolchain.env の Xcode $pinned がこの台にありません。いちばん新しい ${newest:-（不明）} で流します（控えが当たらず、組むのに時間がかかります）"
        fi
    fi
fi
if [ -n "$want" ]; then
    if [ -d "${XCODE_APPS_DIR:-/Applications}/Xcode_$want.app/Contents/Developer" ]; then
        ver="$want"
    else
        echo "::warning::組んだ台の Xcode $want がこの台にありません。いちばん新しい ${newest:-（不明）} で流します（組んだ品が動かなければ、これが理由）"
    fi
fi
if [ -n "$ver" ] && [ -d "${XCODE_APPS_DIR:-/Applications}/Xcode_$ver.app/Contents/Developer" ]; then
    [ -n "${GITHUB_ENV:-}" ] && echo "DEVELOPER_DIR=${XCODE_APPS_DIR:-/Applications}/Xcode_$ver.app/Contents/Developer" >> "$GITHUB_ENV"
    [ -n "${GITHUB_OUTPUT:-}" ] && echo "version=$ver" >> "$GITHUB_OUTPUT"
    echo "$ver"
    # この Xcode の Swift の版を出し、Tools/toolchain.env と違えば警告する（止めない・2026-11-25）
    DEVELOPER_DIR="${XCODE_APPS_DIR:-/Applications}/Xcode_$ver.app/Contents/Developer" bash "$(dirname "$0")/toolchain.sh" check-swift || true
else
    echo "::warning::版の読める Xcode が見つかりません。既定のまま進みます"
fi
exit 0
