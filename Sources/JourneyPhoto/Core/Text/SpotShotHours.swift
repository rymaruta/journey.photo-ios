import Foundation

/// 観光スポットの頁の「おすすめの時間」の札の、**写真が多く撮られた時間**（案6・2026-12-11・板 15g）。
///
/// この観光スポットの写真を、カメラが書いた撮影時刻の「時」で数えた棒。
/// **時刻の分かる写真が10枚に満たなければ棒は出さない**（数枚の偏りを「多く撮られた」と言わない）
enum SpotShotHours {

    /// "06:58" → "6:58"（板の書き方。時の頭の0は付けない）
    static func clockText(_ hhmm: String) -> String {
        hhmm.hasPrefix("0") && hhmm.count == 5 ? String(hhmm.dropFirst()) : hhmm
    }

    // MARK: - 多く撮られた時間

    struct Hours: Equatable {
        /// 棒の最初の時（ふつう5時）
        let firstHour: Int
        /// 時ごとの枚数（`firstHour` から順に）
        let counts: [Int]
        /// 数えた枚数（時刻の分かる写真だけ）
        let total: Int
        /// 多く撮られた時（1つか2つ・早い順）
        let peaks: [Int]

        var lastHour: Int { firstHour + counts.count - 1 }
        var maxCount: Int { counts.max() ?? 0 }
    }

    /// 棒を出す最小の枚数
    static let minPhotos = 10
    /// 棒の幅の既定（5時〜18時・板どおり）。撮影時刻がこの外にあれば広げる
    static let defaultRange = 5...18
    /// 2つ目の山として言うのは、1つ目の半分以上の枚数のときだけ
    static let secondPeakRatio = 0.5

    static func hours(_ photos: [Photo]) -> Hours? {
        hours(fromHours: photos.compactMap(ShootingTime.hour(of:)))
    }

    /// 時（0〜23）の並びから。10枚に満たなければ nil
    static func hours(fromHours list: [Int]) -> Hours? {
        let valid = list.filter { (0...23).contains($0) }
        guard valid.count >= minPhotos, let low = valid.min(), let high = valid.max() else { return nil }
        let first = min(defaultRange.lowerBound, low)
        let last = max(defaultRange.upperBound, high)
        var counts = Array(repeating: 0, count: last - first + 1)
        for hour in valid { counts[hour - first] += 1 }
        return Hours(firstHour: first, counts: counts, total: valid.count, peaks: peaks(counts, first: first))
    }

    /// 多く撮られた時。枚数の多い順（同じなら早い時）に1つ目、2つ目は1つ目の半分以上で、
    /// 1つ目と隣り合わない時だけ（7時台と8時台を2つの山とは言わない）
    static func peaks(_ counts: [Int], first: Int) -> [Int] {
        let ranked = counts.indices.filter { counts[$0] > 0 }
            .sorted { counts[$0] != counts[$1] ? counts[$0] > counts[$1] : $0 < $1 }
        guard let top = ranked.first else { return [] }
        let second = ranked.dropFirst().first {
            abs($0 - top) > 1 && Double(counts[$0]) >= Double(counts[top]) * secondPeakRatio
        }
        return ([top] + (second.map { [$0] } ?? [])).sorted().map { $0 + first }
    }

    /// 山の時の言い方（「7時台」）
    static func hourLabel(_ hour: Int) -> String { L("\(hour)時台", "\(hour):00s") }

    /// 棒の下の目盛り（最初・12時・最後）
    static func axisLabels(_ h: Hours) -> [String] {
        [h.firstHour, 12, h.lastHour].map { L("\($0)時", "\($0):00") }
    }

    /// 読み上げ（棒は絵なので、言葉で同じことを言う）
    static func spoken(_ h: Hours) -> String {
        let peaks = h.peaks.map(hourLabel)
        let joined = peaks.count == 2 ? L("\(peaks[0])と\(peaks[1])", "\(peaks[0]) and \(peaks[1])") : (peaks.first ?? "")
        let from = h.total == 1 ? "from 1 photo" : "from \(h.total) photos"
        return L("多く撮られたのは\(joined)。\(h.total)枚から", "Most photos were taken around \(joined), \(from)")
    }

    /// 棒の高さ（0〜1）。いちばん多い時を1にする
    static func barHeight(_ count: Int, in h: Hours) -> Double {
        h.maxCount > 0 ? Double(count) / Double(h.maxCount) : 0
    }
}
