#!/usr/bin/env bash
#
# App Store 用の絵を撮るシミュレータの状態のバーを、Apple の決まった形にする（2026-11-23・札 #604）。
# owner「ちゃんと実機通りのスクショかも見ないといけない」: 時刻 9:41、Wi-Fi と電波が満タン、電池が満タン（充電済み）。
#
#     bash Tools/store-status-bar.sh "iPhone 17 Pro Max"
#
# そのシミュレータを起動して（起動済みならそのまま）、`xcrun simctl status_bar override` をかける。
# 起動のし直し・消去ではかけ直しが要るので、UI テストの直前に呼ぶ（`Tools/xcode-test.sh` の `STORE_STATUS_BAR=1`）。
# かけられなければ終了コード 1（実機と違う状態のバーで撮らない）
set -euo pipefail

name="${1:?シミュレータの名前を渡す}"
# 名前から1台に決める（同じ名前の台が iOS ごとにある。`pick-simulator.py --udid`・2026-12-04 判断）
udid="$(python3 "$(dirname "$0")/pick-simulator.py" --udid "$name")" || { echo "::error::シミュレータ「${name}」がありません"; exit 1; }

xcrun simctl boot "$udid" 2>/dev/null || true
# 起動の待ちに上限を置く（2026-12-04 判断）。`bootstatus -b` は起動しきらないと戻らず、
# App Store 用の中型の段が 30〜65分止まった回（run 2138・2144）の一番の候補がここ（`ios-testflight.yml` の中型の段の注記）
limit="${STORE_BOOT_LIMIT:-600}"
xcrun simctl bootstatus "$udid" -b > /dev/null &
boot_pid=$!
( sleep "$limit"; kill "$boot_pid" 2>/dev/null ) >/dev/null 2>&1 &
guard=$!
boot_status=0
wait "$boot_pid" || boot_status=$?
kill "$guard" 2>/dev/null || true
if [ "$boot_status" != 0 ]; then
    echo "::error::シミュレータ「${name}」が ${limit} 秒で起動しきりませんでした"
    exit 1
fi
xcrun simctl status_bar "$udid" override \
    --time "9:41" \
    --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100 \
    || { echo "::error::状態のバーを決まった形にできませんでした（${name}）"; exit 1; }
echo "状態のバーを 9:41、満タンにしました: $name"
