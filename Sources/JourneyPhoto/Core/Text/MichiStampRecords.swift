import Foundation

/// 道の駅スタンプの節目・記録・次に寄れる駅・日ごとのまとまり（2026-12-13 ひゃんさん「道の駅スタンプの機能もっと
/// ブラッシュアップして最高で最強にして」）。画面を持たない層（Linux の `swift test` で確かめる）。
///
/// 2026-12-13 判断:
/// - **台帳の形は変えない。** 全部いまの記録（駅・日・押した時刻）から数える。サーバー・DB・費用は増えない
/// - 節目は押した直後の知らせに1つだけ出す（大きいものを先に）。順位・硬貨・部品には結ばない（札 #829 の決まりのまま）
/// - 次に寄れる駅は、今いる所（許可済みのときだけ・尋ねない）か、最後に押した駅から近い順。位置は送らず保存もしない

// MARK: - 節目

/// 押した直後に知らせる節目（強い順）
enum MichiMilestone: Hashable, Sendable {
    /// 全国の駅をすべて押した
    case allJapan(total: Int)
    /// その県の駅をすべて押した（制覇）
    case completed(prefecture: String, total: Int)
    /// 通算の駅の数の節目（10、25、50…）
    case count(Int)
    /// はじめての県（何県目か）
    case newPrefecture(String, nth: Int)
    /// はじめての1駅
    case first

    /// 強い知らせか（手ざわりを「成功」の振動にする）
    var isBig: Bool {
        switch self {
        case .allJapan, .completed, .count: return true
        case .newPrefecture, .first: return false
        }
    }

    /// 知らせの2行目（黒い地の上なので真鍮で出す）
    var text: String {
        switch self {
        case .allJapan(let total):
            return L("全国の\(PassExchange.grouped(total))駅をすべて押しました", "You\u{2019}ve stamped all \(PassExchange.grouped(total)) stations in Japan")
        case .completed(let prefecture, let total):
            return L("\(prefecture)の\(total)駅をすべて押しました", "You\u{2019}ve stamped all \(total) stations in \(prefecture)")
        case .count(let n):
            return L("\(PassExchange.grouped(n))駅目のスタンプです", "That\u{2019}s your \(PassExchange.grouped(n))th station")
        case .newPrefecture(let prefecture, let nth):
            return L("\(prefecture)ははじめてです。これで\(nth)県目です", "Your first in \(prefecture). That\u{2019}s \(nth) prefectures")
        case .first:
            return L("はじめての道の駅のスタンプです", "Your first roadside station stamp")
        }
    }
}

enum MichiMilestones {
    /// 通算の数の節目
    static let counts = [10, 25, 50, 100, 200, 300, 500, 1000]

    /// 押したあとの台帳と、いま押した駅から、知らせる節目を1つ選ぶ（無ければ nil）
    static func after(pressing pressed: [String], ledger: MichiStampLedger, stations: MichiStations) -> MichiMilestone? {
        let pressedSet = Set(pressed.filter { ledger.has($0) && stations.station($0) != nil })
        guard !pressedSet.isEmpty else { return nil }
        let known = ledger.known(stations)
        let before = known.filter { !pressedSet.contains($0.stationId) }
        let afterCount = known.count
        let beforeCount = before.count

        if !stations.all.isEmpty, afterCount == stations.all.count, beforeCount < afterCount {
            return .allJapan(total: afterCount)
        }
        let touched = RegionList.prefectures.filter { prefecture in
            pressedSet.contains { stations.station($0)?.prefecture == prefecture }
        }
        for prefecture in touched {
            let total = stations.total(in: prefecture)
            if total > 0, ledger.count(in: prefecture, stations: stations) == total {
                return .completed(prefecture: prefecture, total: total)
            }
        }
        if let mark = counts.last(where: { beforeCount < $0 && $0 <= afterCount }) {
            return .count(mark)
        }
        guard beforeCount > 0 else { return .first }
        let beforePrefectures = Set(before.compactMap { stations.station($0.stationId)?.prefecture })
        if let fresh = touched.last(where: { !beforePrefectures.contains($0) }) {
            return .newPrefecture(fresh, nth: ledger.prefectures(stations: stations).count)
        }
        return nil
    }

    /// その県を制覇したか（駅が1つも無い県は制覇にしない）
    static func isComplete(_ prefecture: String, ledger: MichiStampLedger, stations: MichiStations) -> Bool {
        let total = stations.total(in: prefecture)
        return total > 0 && ledger.count(in: prefecture, stations: stations) == total
    }

    /// 制覇した県（北から）
    static func completedPrefectures(ledger: MichiStampLedger, stations: MichiStations) -> [String] {
        ledger.prefectures(stations: stations).filter { isComplete($0, ledger: ledger, stations: stations) }
    }
}

// MARK: - 記録

/// 全国の頁の「記録」
struct MichiStampStats: Equatable, Sendable {
    struct Day: Equatable, Sendable {
        /// `YYYY-MM-DD`
        let day: String
        let count: Int
    }

    struct Prefecture: Equatable, Sendable {
        let name: String
        let have: Int
        let total: Int
    }

    /// 今年押した駅の数（押した日の年。日の無い記録は押した時刻の年）
    var thisYear: Int
    /// 1日でいちばん多く回った日（2駅以上のときだけ）
    var bestDay: Day?
    /// いちばん押した県
    var topPrefecture: Prefecture?
    /// はじめて押した日（`YYYY-MM-DD`）
    var firstDay: String?
    /// 制覇した県の数
    var completed: Int

    static func make(ledger: MichiStampLedger, stations: MichiStations, now: Date,
                     calendar: Calendar = .current) -> MichiStampStats {
        let known = ledger.known(stations)
        let year = calendar.component(.year, from: now)
        let thisYear = known.filter { record in
            if let ymd = TakenDay.ymd(record.day) { return ymd.0 == year }
            return calendar.component(.year, from: record.pressedAt) == year
        }.count

        var perDay: [String: Int] = [:]
        for record in known {
            guard let day = validDay(record.day) else { continue }
            perDay[day, default: 0] += 1
        }
        // 同じ数なら新しい日（いちばん最近の記録を見せる）
        let best = perDay.filter { $0.value >= 2 }
            .max { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }
            .map { Day(day: $0.key, count: $0.value) }

        // 同じ数なら埋まり具合が高い県、それも同じなら北から
        let top = ledger.prefectures(stations: stations)
            .map { Prefecture(name: $0, have: ledger.count(in: $0, stations: stations), total: stations.total(in: $0)) }
            .enumerated()
            .max { lhs, rhs in
                let (a, b) = (lhs.element, rhs.element)
                if a.have != b.have { return a.have < b.have }
                let ra = Double(a.have) / Double(max(a.total, 1)), rb = Double(b.have) / Double(max(b.total, 1))
                if ra != rb { return ra < rb }
                return lhs.offset > rhs.offset
            }?.element

        return MichiStampStats(thisYear: thisYear, bestDay: best, topPrefecture: top,
                               firstDay: perDay.keys.min(),
                               completed: MichiMilestones.completedPrefectures(ledger: ledger, stations: stations).count)
    }

    /// 読める日付だけ（`YYYY-MM-DD` に整える）。読めないものは数えない
    static func validDay(_ raw: String?) -> String? {
        guard let ymd = TakenDay.ymd(raw) else { return nil }
        return String(format: "%04d-%02d-%02d", ymd.0, ymd.1, ymd.2)
    }
}

// MARK: - 日ごとのまとまり（地図の下の行）

/// 同じ日に押した駅のまとまり
struct MichiDayGroup: Equatable, Identifiable, Sendable {
    /// `YYYY-MM-DD`。日の分からない記録は nil（いちばん下）
    let day: String?
    /// 押した駅（その日の中で新しく押した順）
    let stationIds: [String]

    var id: String { day ?? "-" }

    /// 新しい日から順に並べる
    static func make(_ records: [MichiStampRecord]) -> [MichiDayGroup] {
        var byDay: [String?: [MichiStampRecord]] = [:]
        for record in records { byDay[MichiStampStats.validDay(record.day), default: []].append(record) }
        return byDay
            .sorted { lhs, rhs in
                switch (lhs.key, rhs.key) {
                case let (a?, b?): return a > b
                case (_?, nil): return true
                default: return false
                }
            }
            .map { MichiDayGroup(day: $0.key, stationIds: $0.value.sorted { $0.pressedAt > $1.pressedAt }.map(\.stationId)) }
    }
}

// MARK: - 次に寄れる駅

/// まだ押していない駅と、起点からの距離
struct MichiNearby: Equatable, Identifiable, Sendable {
    let station: MichiStation
    let km: Double

    var id: String { station.id }

    /// 起点から近い順に、まだの駅を選ぶ（遠すぎる駅は出さない）
    static func nearest(from origin: Photo.Coords, ledger: MichiStampLedger, stations: MichiStations,
                        limit: Int = 3, maxKm: Double = 150) -> [MichiNearby] {
        // 2026-12-31: 1つの式で繋げると Swift 6.3.3（Xcode 26 の系統）が型の確かめを諦めて組めない（macos-26 の台でも組むため）。型を書いて分ける
        let near: [MichiNearby] = stations.all
            .filter { !ledger.has($0.id) }
            .map { MichiNearby(station: $0, km: MichiStampMatcher.km(origin, $0.coords)) }
            .filter { $0.km <= maxKm }
        let sorted: [MichiNearby] = near.sorted { (a: MichiNearby, b: MichiNearby) -> Bool in
            a.km != b.km ? a.km < b.km : a.station.id < b.station.id
        }
        return Array(sorted.prefix(limit))
    }

    /// 最後に押した駅（表にある駅だけ）。今いる所が分からないときの起点
    static func lastStation(ledger: MichiStampLedger, stations: MichiStations) -> MichiStation? {
        ledger.known(stations).max { $0.pressedAt < $1.pressedAt }.flatMap { stations.station($0.stationId) }
    }

    /// 「800 m」「3.2 km」「48 km」
    static func distanceText(_ km: Double) -> String {
        if km < 1 { return "\(max(100, Int((km * 1000 / 100).rounded()) * 100)) m" }
        if km < 10 { return String(format: "%.1f km", km) }
        return "\(Int(km.rounded())) km"
    }
}
