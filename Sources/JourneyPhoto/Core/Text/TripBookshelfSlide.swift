import Foundation

/// **本棚の背を、押して・ずらして・離して開く**（2026-11-25 判断・人間工学の案 3）。
///
/// キーボードと同じ形: 押さえると背が浮き、指を離す前なら横へずらして隣の背に替えられる。離すと、浮いている背が開く。
/// 背は 30〜44pt と細く（`spineWidth`）、指先（約 60pt）は背2冊ぶんの幅なので、隣を押しやすい。
/// 押し間違えても、離す前にずらせば直る（前は開いて閉じて押し直す、の2回と約1秒）。
///
/// - **すぐ押して離す**（`holdSeconds` より短い）: 押した背がそのまま開く（今と同じ1回）
/// - **押さえる**（`holdSeconds` 動かさない）: 背が浮く。ずらすと指の下の背に替わる。段の上下へ外す（`slack` より外）と浮きが消え、
///   そこで離せば何も開かない（やめる道）
/// - **押してすぐ払う**（`holdSeconds` の前に `holdSlop` より動く）: 縦の送り・札の横の払い（`ProfileTabSwipe`）に渡す
/// - 振動は「ずらして別の背に替わった時」の軽い1回（`Slide.move` が真）と、「開き切った時」の1回（`TripBookOpening`）だけ。
///   押した時・棚に戻った時の振動はやめた（前は1回の開け閉めで3回鳴った）
///
/// 画面を持たない計算（`SpineSlideCatcher` が読む）
extension TripBookshelf {

    /// 押さえたとみなす時間（秒）。これより早く離せばそのまま開き、これより早く動けば送り・払いに渡す。
    /// 2026-11-25 確かめ役の指摘で 0.15 → 0.28（背の上に指を置いてから縦に送ろうとした指を、押さえたと取り違えない）。
    /// 長押しのメニュー（約 0.5 秒）より短い
    static let holdSeconds: Double = 0.28
    /// 押さえる前に動いてよい量（pt）。これより動いたら送り・払いの指（UIKit の既定の動き出しと同じ 10）
    static let holdSlop: Double = 10
    /// 段の上下へ外れても浮きを残す幅（pt）。これより外へ出たら浮きを消す（やめる）
    static let slideSlack: Double = 30

    /// 動かさずにこれだけ押さえてから離した指は、長押しのメニュー（表紙だけ見る）の指として扱い、本を開かない（秒）。
    /// 2026-11-25 判断（Mac の回 1796）: 1.2 秒押して離すと本が開いていた。
    /// 2026-11-25 判断（Mac の回 1798）: 1796 のあと、0.45 秒で押さえを**時計で取り消す**形にしたら、0.4 秒押さえてから
    /// 250pt/秒でずらした指（0.45 秒の時点で動きはまだ 10pt 前後）まで取り消され、ずらして離しても開かなくなった。
    /// 時計で取り消すのをやめ、**離した時に**「どれだけ押していたか」と「ずらしたか」で決める（`releaseOpens`）。メニューの約 0.5 秒にそろえる
    static let menuSeconds: Double = 0.5

    /// 押していた秒。**指が触れた時刻と離した時刻（`UITouch.timestamp`）の差**で測る（2026-12-09 判断・Mac run 2228）。
    /// 前は、身振りを処理した時刻（`CACurrentMediaTime()`）で測っていたので、棚が出た直後などで主の糸が重いと処理が遅れ、
    /// すぐ押して離した指を長押しと数えて開かなかった（Tap は届いたのに一冊が開かない）。離した時刻がまだ無ければ `now` まで
    static func pressedSeconds(down: Double, up: Double?, now: Double) -> Double {
        max(0, (up ?? now) - down)
    }

    /// 押さえて離した時に開くか: ずらした（`holdSlop` より動いた）か、メニューの時間より前に離した
    static func releaseOpens(heldSeconds: Double, travelled: Double) -> Bool {
        travelled > holdSlop || heldSeconds < menuSeconds
    }

    /// 離したときに開くか（**押していた秒は指の時刻の差**・2026-12-09 判断）。
    ///
    /// 押さえの時計（0.28 秒）が鳴ったか（`holdBegan`）では変えない。主の糸が重いと時計が遅れ、0.38〜0.5 秒動かさずに押して離した指が、
    /// 時計が鳴った回は「押さえて離した」で開き、鳴らなかった回は「すぐ押し」として長すぎて開かなかった。
    /// 触れてから `holdSeconds` 以上押していれば、時計が鳴っていなくても押さえていたとみなし、押さえて離した決まり（`releaseOpens`）で決める。
    /// それより短ければ、すぐ押しの決まり（`tapOpens`）
    static func pressOpens(pressedSeconds: Double, travelled: Double, holdBegan: Bool) -> Bool {
        if holdBegan || pressedSeconds >= holdSeconds {
            return releaseOpens(heldSeconds: pressedSeconds, travelled: travelled)
        }
        return tapOpens(pressedSeconds: pressedSeconds)
    }

    /// 「すぐ押して離した」として開くか（押していた秒）。押さえを取り消した長い押し（メニューに譲った・縦の送りに渡した）を、
    /// 押した1回に数え直さない
    static func tapOpens(pressedSeconds: Double) -> Bool {
        pressedSeconds < holdSeconds + 0.1
    }

    /// UI テストの事実取りの1行（`SpineSlideProbe`・`-JPPreviewPullProbe YES` のときだけ出す）。時刻は指が触れてからの ms
    /// 2026-12-09（Mac run 2226・同じ試験で2回目の外れ）: 押さえた背の番号（`lifted`）・ずらした先の番号（`target`）・
    /// 離して開こうとした本の id（`opening`）・開くのを止めた理由（`blocked`）・開く先に入った本の id（`presented`）・
    /// 押さえを受けなかった回数（流れている送りの上の指 `skipped`、浮かせるのを止めた回数 `liftBlocked`）を足した。
    /// 2026-12-10: 前と次の一冊が何を待っているか（`handoff`・`TripBookReading.NeighborHandoff.waiting`）と、
    /// 終わりの所の押しが届いた回数（`links`: 「棚に戻る」back・前と次の一冊 open・閉じ始めたあとで捨てた押し dropped）を最後に足した
    static func probeLine(began: Double?, moved: Double?, ended: Double?, travelled: Double, cancels: Int,
                          opened: Int?, decided: Bool?, received: Int = 0, failed: Int = 0, tapped: Int = 0,
                          others: [String] = [], lifted: Int? = nil, target: Int? = nil, opening: String? = nil,
                          blocked: String? = nil, presented: String? = nil, skipped: Int = 0, liftBlocked: Int = 0,
                          pressed: Double? = nil, stage: String? = nil, beganBy: String? = nil,
                          menuAt: Double? = nil, handoff: String? = nil, links: String? = nil) -> String {
        func ms(_ v: Double?) -> String { v.map { String(Int(($0 * 1000).rounded())) } ?? "-" }
        let decision = decided.map { $0 ? "1" : "0" } ?? "-"
        return "began=\(ms(began));moved=\(ms(moved));ended=\(ms(ended));travelled=\(Int(travelled.rounded()))"
            + ";cancels=\(cancels);opened=\(opened.map(String.init) ?? "-");opens=\(decision)"
            + ";received=\(received);failed=\(failed);tapped=\(tapped);others=\(others.joined(separator: ","))"
            + ";lifted=\(lifted.map(String.init) ?? "-");target=\(target.map(String.init) ?? "-")"
            + ";opening=\(opening ?? "-");blocked=\(blocked ?? "-");presented=\(presented ?? "-")"
            + ";skipped=\(skipped);liftBlocked=\(liftBlocked)"
            + ";pressed=\(ms(pressed));stage=\(stage ?? "-")"
            + ";beganBy=\(beganBy ?? "-");menuAt=\(ms(menuAt))"
            + ";handoff=\(handoff ?? "-");links=\(links ?? "-")"
    }

    /// UI テストの事実取りの1行（`ShelfBuildProbe`）: いま組まれている背の数、組んだ回数の合計、控えに持つ背の絵の数
    /// `stall` は、本棚が出てから2秒のあいだに主の糸がいちばん長く塞がった ms（2026-12-09・Mac run 2236）
    /// `books` は、棚の一冊を作る（背の県と国を引く）のにかかった ms のいちばん長い1回（2026-12-10 から主の糸の外・札 #857・Mac run 2239）
    /// `trail` は、2秒のあいだの 50ms 以上の塞がりと背の絵が届いた時刻（本棚が出てからの ms・札 #857・2026-12-10）。無ければ付けない
    /// `wood` は木目の絵を作った ms と、主の糸で作ったか（`12main`・`12off`）。まだ作っていなければ付けない
    static func buildProbeLine(alive: Int, built: Int, arts: Int, stall: Int = 0, books: Int = 0, trail: String = "",
                               wood: String = "") -> String {
        "alive=\(alive);built=\(built);arts=\(arts);stall=\(stall);books=\(books)" + (trail.isEmpty ? "" : ";trail=\(trail)")
            + (wood.isEmpty ? "" : ";wood=\(wood)")
    }

    /// 木目の絵の事実取りの値（`12main`・`12off`）
    static func woodProbe(milliseconds: Int, onMain: Bool) -> String {
        "\(milliseconds)" + (onMain ? "main" : "off")
    }

    /// 塞がりの記録の1つ（`+120:340` は、本棚が出てから 120ms の所で 340ms 塞がった。`+300:art` は背の絵が届いた）
    static func trailEntry(atMs: Int, stallMs: Int?) -> String {
        "+\(atMs):" + (stallMs.map(String.init) ?? "art")
    }

    /// 塞がりとして記録するか（50ms 以上）
    static func recordsStall(_ ms: Int) -> Bool { ms >= 50 }

    /// 主の糸の小さな時計（`interval` 秒ごとに起きる）が、前に起きてから `gap` 秒たって起きた。予定より遅れた ms（0 以上）
    static func stallMilliseconds(gap: Double, interval: Double) -> Int {
        max(0, Int(((gap - interval) * 1000).rounded()))
    }

    /// 事実取りの1行から、名前 `key`（alive・built・arts）の数（読めなければ nil）
    static func probeNumber(_ key: String, in line: String) -> Int? {
        line.split(separator: ";").first { $0.hasPrefix("\(key)=") }.flatMap { Int($0.dropFirst(key.count + 1)) }
    }

    /// 押さえが始まるか（触れてからの秒と、それまでに動いた量）。`SpineHoldRecognizer` が時計で見る（2026-11-25・Mac の回 1814）
    static func holdBegins(elapsed: Double, travelled: Double) -> Bool {
        elapsed >= holdSeconds && travelled <= holdSlop
    }

    /// 押さえの始まる前に指が動いたときの決め方
    enum HoldStep: Equatable {
        /// 押さえが始まった（触れてから `holdSeconds` 以上たっていた）
        case begin
        /// 始まる前に動きすぎた（送り・払いの指）
        case fail
        /// まだ決めない
        case wait
    }

    /// 押さえの始まる前に指が動いた。`elapsed` は**この動いた指の時刻と触れた時刻の差**（`UITouch.timestamp`）。
    ///
    /// 2026-12-09 判断（Mac run 2233）: 始まりを時計（0.28 秒の `Timer`）だけで決めていたので、主の糸が重くて時計が遅れると、
    /// 0.4 秒押さえてからずらした指が、時計より先に届いた「動いた」で失敗になった（`failed=1`・`began=-`）。
    /// 指の時刻で 0.28 秒以上たっていれば、時計がまだ鳴っていなくても、その場で始める。動いた量で失敗にするのは、差が足りないときだけ
    static func holdStep(elapsed: Double, travelled: Double) -> HoldStep {
        if elapsed >= holdSeconds { return .begin }
        return travelled > holdSlop ? .fail : .wait
    }

    /// 押さえたあと縦にこれだけ（`slideSlack` より多く）動いたら、ずらすのをやめて縦の送りに渡す（2026-11-25 確かめ役の指摘）
    static func handsToScroll(dy: Double) -> Bool {
        abs(dy) > slideSlack
    }

    /// 流れている（指を離したあとの惰性の）送りの上の一押しは、送りを止めるだけ。背を開かない・浮かせない（2026-11-25 確かめ役の指摘）
    static func receivesTouch(scrollDecelerating: Bool) -> Bool {
        !scrollDecelerating
    }

    /// 段の左端からの横の位置 `x` にある背（`slots` は段の背ごとの押せる幅＝背の幅＋間・`hitWidth`）。段の外は nil
    static func slotIndex(at x: Double, slots: [Double]) -> Int? {
        guard x >= 0 else { return nil }
        var right = 0.0
        for (index, width) in slots.enumerated() {
            right += width
            if x < right { return index }
        }
        return nil
    }

    /// 押さえている指の下の背。段の上下 `slideSlack` より外は nil（浮きを消す）
    static func slideTarget(x: Double, y: Double, height: Double, slots: [Double]) -> Int? {
        guard y >= -slideSlack, y <= height + slideSlack else { return nil }
        return slotIndex(at: x, slots: slots)
    }

    /// 押さえてずらしている間の状態
    struct Slide: Equatable {
        /// いま浮いている背（段の中の番号）。外したら nil
        private(set) var lifted: Int?
        /// 最後に浮いた背（外して戻ったときに、同じ背なら振動しない）
        private(set) var lastShown: Int?

        init(start: Int?) {
            lifted = start
            lastShown = start
        }

        /// 指が動いた。**別の背に替わったら真**（軽い振動を1回）。外した・同じ背のままは偽
        mutating func move(to index: Int?) -> Bool {
            guard index != lifted else { return false }
            lifted = index
            guard let index else { return false }
            defer { lastShown = index }
            return lastShown != nil && lastShown != index
        }

        /// 離した。開く背（外していたら nil）
        var opens: Int? { lifted }
    }
}
