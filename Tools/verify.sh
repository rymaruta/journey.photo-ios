#!/usr/bin/env bash
#
# 手元でできるだけの検査を通す。**Mac なら最後にビルドまで行く。**
#
# Linux では **全ファイル**をビルドしてテストまで走る。
# SwiftUI・UIKit・ImageIO・Amplify は `Shims/` の模型に向けてコンパイルする。
#
# **緑でも「Xcode のビルドが通る」とは言えない。** 模型の修飾子は素通しなので、
# SwiftUI 側の制約（ViewBuilder の枝の数・`some View` の同一性・修飾子の順序・
# 実行時の挙動）は見ていない。見えているのは**自分たちのコードの誤り**——
# 綴り違い・無いプロパティ・引数ラベルの不一致・型の取り違え・分離の誤り。
#
#     bash Tools/verify.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== Swift の構文 =="
if [ ! -d Tools/node_modules ]; then
    echo "-- tree-sitter を入れる（初回だけ）"
    (cd Tools && npm install --silent)
fi
# **UITests も見る。** 通さないと、スモークの打ち間違いは
# macOS の CI が1回まるごと走ってから分かる
node Tools/check-swift-syntax.js Sources Tests UITests

echo
echo "== 参照（配られていない EnvironmentObject・型の重複） =="
node Tools/check-swift-refs.js Sources Tests

echo
echo "== 2つの import が揃って初めて見える型（PhotosPickerItem ほか） =="
python3 Tools/check-cross-imports.py Sources Tests

echo
echo "== Web 版との突き合わせ =="
python3 Tools/check-api-parity.py "${PHOTO_GALLERY:-../photo-gallery}"

echo
echo "== 設定ファイル =="
python3 Tools/check-config.py
# 表に出る版の決め方（App Store ごとに真ん中を上げる・2026-11-23 owner）
python3 Tools/test_version_rule.py
python3 Tools/test_select_xcode.py
python3 Tools/test_test_products.py
# UI テストの壊れやすい書き方の見張り（数え方と比べ方・2026-12-17・札 #961）
python3 Tools/test_ui_test_ratchet.py
# 単体テストが実装の文字を照らす試験の見張り（数え方と比べ方・2026-12-17・札 #961・#816）
python3 Tools/test_check_test_source_reading.py

echo
echo "== ビルドとテスト（模型に向けて・Swift があるときだけ） =="
if [ -x /opt/swift/bin/swift ]; then
    export PATH=/opt/swift/bin:$PATH
fi
if command -v swift >/dev/null 2>&1; then
    # Mac の Xcode と同じ版か（Tools/toolchain.env の JP_SWIFT・2026-11-25）。違えば警告だけ
    bash Tools/toolchain.sh check-swift
    # **試験ごと先に組み、`swift test` では組まない**（PR の検証の Linux の段と同じ形・2026-11-25）。
    # Swift 6.4.2 の既定の作り方（swiftbuild）は、まっさらな .build で `swift build` のあと `swift test` に組ませると、
    # 試験を走らせる係（test-runner）の組み立てが「test_entry_point.d を開けない」で落ち、そのあと組み直しても直らなかった
    # （直すには .build を消す）。`swift build --build-tests` からなら落ちない
    swift build --build-tests
    swift test --skip-build
else
    echo "   Swift がありません。入れるには: sudo bash Tools/install-swift-linux.sh"
    echo "   （SwiftUI に触るファイルは iOS SDK が要るので、どのみち Mac が必要）"
fi

echo
echo "== Xcode プロジェクトの生成 =="
# **Mac を待たずに project.yml を検証する。** XcodeGen は素の Swift パッケージ
# なので Linux でも動く。生成が通れば、設定の書き間違いはここで消える
XCODEGEN=""
command -v xcodegen >/dev/null 2>&1 && XCODEGEN=xcodegen
[ -x /opt/xcodegen/xcodegen ] && XCODEGEN=/opt/xcodegen/xcodegen
if [ -n "$XCODEGEN" ]; then
    # Linux のコンテナには実在の利用者が居ないことがある（XcodeGen が名前を引く）
    USER="${USER:-claude}" LOGNAME="${LOGNAME:-claude}" "$XCODEGEN" generate --quiet
    echo "   生成できました（JourneyPhoto.xcodeproj）"
    # Mac の CI と同じ版か（Tools/toolchain.env・2026-11-25）。違っても止めないが、入れ直しを促す
    want_xcodegen="$(bash Tools/toolchain.sh xcodegen)"
    have_xcodegen="$("$XCODEGEN" --version 2>/dev/null | sed 's/^Version: //')"
    if [ "$have_xcodegen" != "$want_xcodegen" ]; then
        echo "   ⚠ XcodeGen が ${have_xcodegen:-不明}（決めた版は ${want_xcodegen}）。入れ直す: bash Tools/install-xcodegen-linux.sh"
    fi
else
    echo "   xcodegen がありません: bash Tools/install-xcodegen-linux.sh"
fi

echo
if command -v xcodebuild >/dev/null 2>&1; then
    echo "== Xcode プロジェクトの生成とビルド =="
    bash Tools/toolchain.sh generate
    # 機種名は固定しない（Xcode が上がると入っているシミュレータが入れ替わる）
    DEVICE="$(python3 Tools/pick-simulator.py)"
    echo "   シミュレータ: $DEVICE"
    xcodebuild -scheme JourneyPhoto \
        -destination "platform=iOS Simulator,name=$DEVICE" \
        -quiet build test
else
    echo "== 実機向けのビルドは飛ばす =="
    echo "   Xcode が無い環境です。**本物の SwiftUI では確かめていません。**"
    echo "   （上のビルドは Shims/ の模型に向けたもの）"
    echo "   Mac で次を実行してください:"
    echo "     bash Tools/mac-release.sh"
    echo "   （中で xcodegen と xcodebuild を、その場にあるシミュレータで回す）"
fi
