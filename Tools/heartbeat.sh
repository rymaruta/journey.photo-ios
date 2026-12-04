#!/bin/bash
# Mac の重さを、決まった間隔で非公開の S3 に置く（App Store 用の絵の回だけ）。
#
# 2026-12-04 判断（run 2143・2144・2148）: 中型の画面を撮る所で、ランナーとのつながりが切れて落ちる
# （「The hosted runner lost communication with the server」）。そのときはログも途中で切れ、何が重かったか残らない。
# CLAUDE.md「直し方」の「2回続けて外れたら数字を取る」で足した。ランナーが落ちても、それまでの数字は S3 に残る。
# 取り出しは `bash Tools/fetch-shots.sh <run>` の `heartbeat/heartbeat.txt`。テストの成否は変えない。
#
# 使い方（裏で動かす。job の終わりにランナーが片づける）:
#   bash Tools/heartbeat.sh &
# 間隔は HEARTBEAT_EVERY（秒、既定 30）、S3 に置くのは HEARTBEAT_PUT_EVERY 回ごと（既定 4 回 = 2 分）
set -uo pipefail

EVERY="${HEARTBEAT_EVERY:-30}"
PUT_EVERY="${HEARTBEAT_PUT_EVERY:-4}"
DIR=/tmp/heartbeat
mkdir -p "$DIR"
OUT="$DIR/heartbeat.txt"

. "$(dirname "$0")/private-s3.sh"
rc=0
private_s3_check || rc=$?
if [ "$rc" -ne 0 ]; then
    echo "Mac の重さは S3 に置きません: $PRIVATE_S3_WHY"
fi

sample() {
    echo "==== $(date -u +%T)"
    echo "load: $(sysctl -n vm.loadavg 2> /dev/null)"
    echo "swap: $(sysctl -n vm.swapusage 2> /dev/null)"
    memory_pressure -Q 2> /dev/null | tail -1
    vm_stat 2> /dev/null | grep -E 'Pages (free|active|wired down|occupied by compressor)|Swapouts' | tr -s ' '
    echo "booted: $(xcrun simctl list devices booted 2> /dev/null | grep -c Booted)"
    xcrun simctl list devices booted 2> /dev/null | grep Booted | sed 's/^ */  /'
    top -l 1 -o mem -n 8 -stats pid,command,mem,cpu 2> /dev/null | tail -9
    df -h / 2> /dev/null | tail -1
}

n=0
while true; do
    sample >> "$OUT" 2>&1
    n=$((n + 1))
    if [ "$rc" -eq 0 ] && [ $((n % PUT_EVERY)) -eq 1 ]; then
        tar -cf "$DIR/heartbeat.tar" -C "$DIR" heartbeat.txt 2> /dev/null \
            && private_s3_put "$DIR/heartbeat.tar" "heartbeat.tar" \
            || echo "::warning::Mac の重さを S3 に置けませんでした: $PRIVATE_S3_WHY"
    fi
    sleep "$EVERY"
done
