#!/bin/bash
# UI テストの間だけ裏で動かす見張り（2026-11-20・札 #662 の「Failed to terminate」の調べ）。
#
# XCTest が前のアプリを閉じようとした（ログに「Terminate com.journeyphoto…:<pid>」が出た）のに、
# 15 秒たってもそのアプリが残っていたら、その場でアプリの積み（`sample`）を取り、主スレッドの所を
# `measured [hang-sample]` の行で段のログに出す。全文は /tmp/hang-<pid>.txt（公開の成果物には入れない）。
#
#   bash Tools/hang-sample.sh /tmp/xcodebuild-full.log &
#
# 見張るだけで、テストの成否は変えない。macOS の `sample` が無い所では何もしない（試験は HANG_SAMPLE_TOOL で差し替える）。
#
# 2026-11-21 判断（run 1677・1683 の調べ）: 2回とも「Failed to terminate」で落ちたのに、この見張りは1行も出さなかった。
# 見張りが動いていなかったのか、アプリが 15 秒より前に消えていたのか（XCTest が消えたことに気づいていない）を、
# ログから見分けられなかった。run 1681 では積みを取りに行ったが、`sample` の後の行が出ず（固まった・権限で断られた、の見分けが
# つかない）。だから次の4つを足した:
# - 見張りを始めた行と、閉じると言われたアプリを見つけた行を、いつも出す
# - 5・15・30・45 秒の時点で、残っているか（ps の状態）か消えたかを出す（消えていれば「XCTest の気づき漏れ」の手がかり）
# - `sample` に時間の上限（`SAMPLE_LIMIT`）を付け、断りの文（stderr）もログに出す。取れなければ lldb の `bt all` を試す
# - 「Failed to terminate …:<pid>」の行を見たら、その pid と、残っている JourneyPhoto のプロセスを全部出す
set -u
LOG="${1:-/tmp/xcodebuild-full.log}"
TOOL="${HANG_SAMPLE_TOOL:-sample}"
# 2026-11-21 判断（run 1700・札 #681）: グループの会話の画面の後のアプリだけ、閉じるのに 7〜9 秒かかった（ほかは 0.03〜1.2 秒）。
# 閉じる途中の姿を取るため、2 秒の時点で残っていたら積みを取る（前は 15 秒）
WAIT_FIRST="${HANG_SAMPLE_CHECKS:-2 5 15 30 45}"
# 積みを取り始める秒（これより前の確かめでは状態だけ出す）
SAMPLE_AT="${HANG_SAMPLE_AT:-2}"
# 残っているアプリを探す形（ps の command に当てる）
APP_PATTERN="${HANG_SAMPLE_APP_PATTERN:-/JourneyPhoto.app/JourneyPhoto}"
# 2026-11-30 判断（札 #776・run 1944・1958）: 積みを取る上限は sample 45 秒・lldb 60 秒（前は両方 10 秒）。
# 10 秒では一度も取れていなかった: run 1944・1958 の固まった回も、ほかの閉じるのが遅い回も、sample は 10 秒で止められ
# （終わりの値 137）、lldb も同じ上限で止められていた（「Broken pipe」は上限で止めたときの見張りの行が壊れたもの）
SAMPLE_LIMIT="${HANG_SAMPLE_LIMIT:-45}"
LLDB_LIMIT="${HANG_SAMPLE_LLDB_LIMIT:-60}"
command -v "$TOOL" >/dev/null 2>&1 || exit 0
# 段のログ（job の出力）と、成果物の xcodebuild-full.log の両方に出す（読む側はどちらでも探せる）
say() { echo "measured [hang-sample] $*" | tee -a "$LOG"; }

# 上限つきで走らせる（macOS には timeout が無い）。上限を越えたら止めて、その旨を出す。
# 時間切れの行は呼んだ側で出す（見張りの側で出すと、止めた見張りの中で行が壊れて「Broken pipe」だけが残った）
bounded() {
    local limit="$1"; shift
    "$@" &
    local p=$!
    ( sleep "$limit"; kill -9 "$p" 2>/dev/null ) &
    local guard=$!
    wait "$p" 2>/dev/null
    local status=$?
    kill "$guard" 2>/dev/null
    [ "$status" = 137 ] && say "時間切れ（${limit}s）: $1"
    return $status
}

# 2026-12-25 判断（札 #776）: 「02:12」は起動からの経過時間（etime）なのに、CPU 時間と読み違えた。CPU 時間（time）と、
# Mac 全体の空き・圧縮・追い出しの頁数も並べて出す（待っているのか、使い切っているのか、記憶が足りないのかを分ける）
# 状態・経過・使っている記憶（RSS、KB）・スレッドの数の手がかり（閉じるのが遅いのは大きな記憶を返しているからか、を見る）
state() {
    # `cputime` は macOS と Linux の両方にある（`time` と同じもの）
    ps -o stat=,etime=,cputime=,rss= -p "$1" 2>/dev/null \
        | awk '{printf "%s 起動から %s CPU時間 %s RSS %sKB", $1, $2, $3, $4}'
    command -v vm_stat >/dev/null 2>&1 && vm_stat 2>/dev/null \
        | awk -F: '/Pages free|occupied by compressor|Swapouts/{gsub(/[ .]/,"",$2); printf " %s=%s", $1, $2}'
    return 0
}

# 2つ目の引数が「動いている」なら lldb を付けない。2026-12-25 判断（札 #776・run 1172）: lldb が付いている間アプリは止まる。
# 試験の途中のアプリに最長 60 秒付けて、その間に待ちの上限を過ぎた試験が落ちていた（3件とも lldb の時間と重なった）
stack() {
    local pid="$1" running="${2:-}" out="/tmp/hang-$1.txt" err="/tmp/hang-$1.err"
    bounded "$SAMPLE_LIMIT" "$TOOL" "$pid" 2 -mayDie -file "$out" >/dev/null 2>"$err"
    local status=$?
    if [ ! -s "$out" ]; then
        say "pid=$pid sample が取れない（終わりの値 ${status}）: $(head -c 300 "$err" 2>/dev/null | tr '\n' ' ')"
        if [ "$running" = 動いている ]; then
            say "pid=$pid 試験の途中なので lldb は付けない"
        elif command -v xcrun >/dev/null 2>&1; then
            bounded "$LLDB_LIMIT" xcrun lldb --batch -p "$pid" -o "thread backtrace all" -o "detach" >"$out" 2>"$err"
            [ -s "$out" ] || say "pid=$pid lldb でも取れない: $(head -c 300 "$err" 2>/dev/null | tr '\n' ' ')"
        fi
    fi
    if [ -s "$out" ]; then
        graph_threads "$out"
        # 主スレッドの積み（最初の 80 行）と、全部のスレッドの頭の行。lldb の形（thread #1）も読む
        awk '/com.apple.main-thread|^\* thread #1|^  thread #1/{on=1} on{print; n++} n>=80{exit}' "$out" | sed 's/^/measured [hang-sample] main /' | tee -a "$LOG"
        # 全部のスレッドの上の段（1つにつき 15 行、全部で 400 行まで。sample の形と lldb の形）
        awk '/^ +[0-9]+ Thread_|^[ *] thread #/{on=1; blk=0} on && blk<15 && seen<400 {print; blk++; seen++}' "$out" \
            | sed 's/^/measured [hang-sample] thread /' | tee -a "$LOG"
    fi
}

# 主スレッドの外で AttributeGraph の仕事をしている糸だけ、糸の頭と当たった行（1つの糸 25 行、全部で 200 行まで・2026-12-28）。
# 型の比べ方の表を裏で作っている最中か（LayoutDescriptor、make_layout、drain_queue）を見る。居なければ「無い」と1行
graph_threads() {
    awk '
        function flush_thread() { if (head != "" && hits != "") { print head; printf "%s", hits; found++ } }
        /^ +[0-9]+ Thread_/ { flush_thread(); head = ($0 ~ /com.apple.main-thread/) ? "" : $0; hits = ""; n = 0; next }
        /^Total number in stack|^Binary Images/ { flush_thread(); head = ""; hits = "" }
        head != "" && /LayoutDescriptor|make_layout|drain_queue|TypeDescriptorCache|AttributeGraph/ && n < 25 { hits = hits $0 "\n"; n++ }
        END { flush_thread(); if (!found) print "無い（主スレッドの外に AttributeGraph の行を持つ糸）" }
    ' "$1" | head -200 | sed 's/^/measured [hang-sample] graph /' | tee -a "$LOG"
}

# いまの時刻（ミリ秒）。perl が無ければ秒に 000 を足す
now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time*1000' 2>/dev/null || echo "$(date +%s)000"; }
GONE_MARK="${HANG_SAMPLE_GONE_MARK:-/tmp/hang-sample-last-gone}"

watch_pid() {
    local pid="$1" waited=0 sampled=0 asked
    asked=$(now_ms)
    for at in $WAIT_FIRST; do
        # 2026-11-21 判断（札 #681）: 消えるまでの時間を細かく出すため、最初の確かめまでは 0.2 秒ごとに見る
        # 2026-11-30: 確かめの時刻は「閉じると言われてから at 秒」で数える（積みを取る間〔最長 sample 45 秒＋lldb 60 秒〕に
        # 次の確かめがずれないように）。過ぎていればすぐ確かめる
        if [ "$waited" = 0 ]; then
            local deadline=$((asked + at * 1000))
            while [ "$(now_ms)" -lt "$deadline" ] && kill -0 "$pid" 2>/dev/null; do sleep 0.2; done
        else
            local left=$(( (asked + at * 1000 - $(now_ms)) / 1000 ))
            [ "$left" -gt 0 ] && sleep "$left"
        fi
        waited=$at
        if ! kill -0 "$pid" 2>/dev/null; then
            local gone; gone=$(now_ms)
            echo "$gone" > "$GONE_MARK"
            say "pid=$pid ${at}s の時点で消えていた（アプリは閉じている）。閉じると言われてから消えるまで $((gone - asked))ms"
            return
        fi
        say "pid=$pid ${at}s の時点で残っている（状態 $(state "$pid")）"
        if [ "$sampled" = 0 ] && [ "$at" -ge "$SAMPLE_AT" ]; then
            say "pid=$pid 閉じると言われて ${at} 秒たっても残っている。積みを取る（全部のスレッド）"
            stack "$pid"
            sampled=1
        fi
    done
}

seen=" "
failed=" "
idle=" "
# 2026-12-25 判断（#1078 の静的な検査の赤）: 前は「見張りを始めた」を出してから `tail` を起こしていた。混んだ台では `tail` が
# ログを開く前に次の行が書かれ、その行（閉じる合図）を取りこぼした。目印の行を書いて読み返せてから「始めた」と言う。
# 読み始めの場所を行数で決めないのは、2回目の段で同じログが空にされると、その行数まで何も読まないため
exec 3< <(exec tail -n 0 -F "$LOG" 2>/dev/null)
pending=""
for _ in $(seq 1 30); do
    echo "measured [hang-sample] 読めるかの目印" >> "$LOG"
    # macOS の bash 3.2 は1秒より細かい `-t` を受け付けない
    IFS= read -r -t 1 pending <&3 && break
done
say "見張りを始めた（${LOG}）"
# 目印を待つ間に読めたのが本物の行だったら、それから見る
while if [ -n "$pending" ]; then line="$pending"; pending=""; else IFS= read -r line <&3; fi; do
    case "$line" in
        *"measured [hang-sample]"*) ;;
        *"measured [placeLoop] 輪を見つけた "*pid=*)
            # 測り用の枝だけ: 描き直しの輪の最中に、全部の糸の積みを取る（`testPlaceListOpenLoop`）
            pid="${line##*pid=}"
            pid="${pid%%[!0-9]*}"
            [ -n "$pid" ] || continue
            case "$idle" in *" $pid "*) continue ;; esac
            idle="$idle$pid "
            say "pid=$pid 描き直しの輪。積みを取る（状態 $(state "$pid")）"
            stack "$pid" 動いている &
            ;;
        *"Failed to terminate com.journeyphoto."*)
            pid="${line#*Failed to terminate com.journeyphoto.}"
            pid="${pid#*:}"
            pid="${pid%%[!0-9]*}"
            [ -n "$pid" ] || continue
            case "$failed" in *" $pid "*) continue ;; esac
            failed="$failed$pid "
            if kill -0 "$pid" 2>/dev/null; then
                say "XCTest が閉じられなかった pid=$pid はまだ残っている（状態 $(state "$pid")）"
            else
                say "XCTest が閉じられなかった pid=$pid はもう無い（XCTest が消えたことに気づいていない）"
            fi
            ps -axo pid,stat,etime,command 2>/dev/null | grep -F -- "$APP_PATTERN" | grep -v grep \
                | cut -c1-60 | sed 's/^/measured [hang-sample] ps /' | tee -a "$LOG"
            ;;
        *"App event loop idle notification not received"*|*"App animations complete notification not received"*)
            # 2026-11-21 判断（run 1691）: グループの詳しい画面を開いたあと、アプリの主スレッドが4分ほど返らず
            # （XCTest の「idle にならない」の行のあと、試験の時間切れ）。閉じる時ではなく、この行が出た時に積みを取る。
            # 同じアプリは1回だけ取る。
            # 2026-11-30 判断（札 #776）: 「動きが終わらない」の行でも取る。run 1944・1949 の見本の地図のタブは、この行のあと
            # 主スレッドが 2〜8 分返らなかったのに、この行では積みを取らず、閉じる時（8 分後）まで何も取れなかった
            for pid in $(ps -axo pid=,command= 2>/dev/null | grep -F -- "$APP_PATTERN" | grep -v grep | awk '{print $1}'); do
                case "$idle" in *" $pid "*) continue ;; esac
                idle="$idle$pid "
                say "pid=$pid 主スレッドが返らない（idle にならない）。積みを取る（状態 $(state "$pid")）"
                stack "$pid" 動いている &
            done
            ;;
        *"Launch com.journeyphoto."*)
            # 次の起動まで: 前のアプリが消えてから、この起動を言われるまで（札 #681）
            if [ -f "$GONE_MARK" ]; then
                say "次の起動: 前のアプリが消えてから $(( $(now_ms) - $(cat "$GONE_MARK") ))ms"
                rm -f "$GONE_MARK"
            fi
            ;;
        *"Terminate com.journeyphoto."*)
            pid="${line##*:}"
            pid="${pid//[^0-9]/}"
            [ -n "$pid" ] || continue
            case "$seen" in *" $pid "*) continue ;; esac
            seen="$seen$pid "
            say "pid=$pid 閉じると言われた"
            watch_pid "$pid" &
            ;;
    esac
done
