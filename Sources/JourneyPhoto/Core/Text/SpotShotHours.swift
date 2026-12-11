import Foundation

/// 観光スポットの頁の「撮影に向く時間帯」の札（案6・2026-12-11・板 15g）。
///
/// - **今日の光**: 日の出、夕焼け（日の入りの30分前から日の入りまで）、日の入り。座標から端末で計算する（0円）。
///   時刻はその土地の時計（`SunTimes.timeZone(named:country:)`。決まらなければ札の上の段を出さない）
/// - **多く撮られた時間**: この観光スポットの写真を、カメラが書いた撮影時刻の「時」で数えた棒。
///   **時刻の分かる写真が10枚に満たなければ棒は出さない**（数枚の偏りを「多く撮られた」と言わない）
/// - 板の題は「撮りごろ」だが、画面の言葉は「撮影に向く時間帯」にした（CLAUDE.md は「撮りどき」を使わず
///   「撮影に向く時間帯」などの自然な語にする決まり。似た造語の「撮りごろ」も避けた）
/// - 天気（WeatherKit）は入れていない。アプリの権限と Apple 側の設定が要るので、owner の判断待ち
enum SpotShotHours {

    // MARK: - 今日の光

    struct Light: Equatable {
        let sunrise: String
        /// 夕焼け "16:15〜16:45"
        let glow: String
        let sunset: String
    }

    /// 夕焼けの幅（日の入りの何分前から）
    static let glowMinutes = 30

    /// その土地の今日の光。時刻帯が決まらない・日が昇らない／沈まない日は nil（段ごと出さない）
    static func light(country: String?, timeZone: String?, lat: Double, lng: Double, now: Date) -> Light? {
        guard let zone = SunTimes.timeZone(named: timeZone, country: country),
              let today = SpotLight.ymd(offset: 0, from: now, in: zone),
              let times = SunTimes.compute(today, lat: lat, lng: lng),
              let riseDate = times.sunrise, let setDate = times.sunset,
              let rise = SunTimes.clock(riseDate, in: zone), let set = SunTimes.clock(setDate, in: zone),
              let glowStart = SunTimes.clock(setDate.addingTimeInterval(-Double(glowMinutes) * 60), in: zone)
        else { return nil }
        return Light(sunrise: clockText(rise), glow: "\(clockText(glowStart))〜\(clockText(set))",
                     sunset: clockText(set))
    }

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
