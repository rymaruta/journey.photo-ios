import Foundation

/// 開いた一冊で、日のページを左右でめくる（札 #714・2026-11-23 owner 決定）。
///
/// 2026-11-23 判断: 一冊は下へ流れる1本の読み物（`TripBookView`）のまま作り直さず、**左右に払うと次の日・前の日の
/// 見出しへ送る**形にした。縦に読むのはそのまま、払えば本をめくるようにページが背を軸に回って日が替わる（`TripDayFlip`）
enum TripBookPageFlip {
    /// 離したときにめくると決める横の距離（pt）と速さ（pt/秒）
    static let minimumDistance: Double = 60
    static let minimumVelocity: Double = 500
    /// 指を受けるとき、横が縦にこの比で勝っていること
    static let dominance: Double = 1.2
    /// 画面の左の端から始めた指は「戻る」の払いに任せる（めくらない）
    static let backEdge: Double = 24
    /// 日の見出しが「いま読んでいる日」になる、画面の上からの位置
    static let readingLine: Double = 140
    /// 指に付いて回る角度の上限と、めくるときの角度・濃さ・時間
    static let followMax: Double = 14
    static let turnAngle: Double = 80
    static let turnFade: Double = 0.35
    static let turnOutDuration = 0.18
    static let turnInDuration = 0.24
    static let perspective = 0.5

    /// 指を受ける向き（左へ払う = 次の日 = +1、右へ払う = 前の日 = -1）。受けないなら nil。
    /// **その向きにめくる日があるときだけ受ける**——1日目と表紙で右へ払う指、左の端からの指は「戻る」へ譲る
    static func beginDirection(dx: Double, dy: Double, startX: Double, dayIDs: [String], passed: Set<String>) -> Int? {
        guard isSideways(dx: dx, dy: dy, startX: startX) else { return nil }
        let direction = dx < 0 ? 1 : -1
        return targetID(dayIDs: dayIDs, passed: passed, direction: direction) == nil ? nil : direction
    }

    /// 横に動かし始めた指か。縦の送りの指と、左の端からの「戻る」の指は偽
    /// （日めくりと、たどった場所の線をなぞる指（`TripRouteTrace`）で同じ見分け方をする）
    static func isSideways(dx: Double, dy: Double, startX: Double) -> Bool {
        startX > backEdge && dx != 0 && abs(dx) > abs(dy) * dominance
    }

    /// 離したときにめくる向き。距離か速さが足りなければ nil（元へ戻す）
    static func commitDirection(dx: Double, velocityX: Double) -> Int? {
        let flung = abs(velocityX) >= minimumVelocity && (velocityX < 0) == (dx < 0)
        guard abs(dx) >= minimumDistance || (flung && dx != 0) else { return nil }
        return dx < 0 ? 1 : -1
    }

    /// 指に付いて回る角度（度）。左へ払うと背を軸に左へ少し回る
    static func followAngle(dx: Double, width: Double) -> Double {
        guard width > 0 else { return 0 }
        return min(followMax, max(-followMax, dx / width * followMax * 2))
    }

    /// めくった先の日（1から）。いまの日が 0 なのは、まだ表紙や数字を読んでいるとき。行き先が無ければ nil
    static func target(current: Int, dayCount: Int, direction: Int) -> Int? {
        let next = current + direction
        guard dayCount > 0, (1...dayCount).contains(next) else { return nil }
        return next
    }

    /// いま読んでいる日（1から・0 は表紙）。見出しが読む線を過ぎた日のうち、いちばん後の日
    static func current(dayIDs: [String], passed: Set<String>) -> Int {
        (dayIDs.lastIndex { passed.contains($0) } ?? -1) + 1
    }

    /// めくった先の見出しの id。行き先が無ければ nil
    static func targetID(dayIDs: [String], passed: Set<String>, direction: Int) -> String? {
        target(current: current(dayIDs: dayIDs, passed: passed), dayCount: dayIDs.count, direction: direction)
            .map { dayIDs[$0 - 1] }
    }

    /// 見出しの行の id（`TripBook.pageRows` と同じ）
    static func headerID(day: Int) -> String { "day-\(day)" }
}
