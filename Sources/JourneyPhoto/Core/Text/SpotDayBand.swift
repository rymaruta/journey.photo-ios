import Foundation

/// 観光スポットの頁の「撮影に向く時間帯」の札の **1日の光の帯**（頁29 案1・2026-12-16 owner「1日の帯いいね」）。
///
/// - その土地の今日を、夜 → ブルーアワー → ゴールデンアワー → 昼 → ゴールデンアワー → ブルーアワー → 夜 の帯で見せる。
///   区切りは「光の時刻」の節と同じ計算（`SunTimes`。ゴールデンアワーは太陽の高さ +6°〜−4°、ブルーアワーは −4°〜−6°）
/// - 目盛りは「写真が多く撮られた時間」の棒と同じにする（`axisStartHour`〜`axisEndHour`）。棒の既定の 5時〜19時を、
///   ブルーアワーの端が外にあれば広げる
/// - **帯の端が1つでも欠ける日（白夜、極夜、その前後）は帯を作らない**（作り話の区切りを描かない）。札は今までの3つの時刻に戻る
/// - 今の位置の線と「〜まで あと34分」は、画面が分ごとに `status(at:)` を読んで出す（端末の中だけ、通信しない）
struct SpotDayBand: Equatable {

    enum Kind: Equatable {
        case night, blue, golden, day
    }

    struct Segment: Equatable {
        let kind: Kind
        /// その土地の今日の0時からの分
        let start: Int
        let end: Int
    }

    /// 帯の区切りの時間帯（言葉で言う単位）
    struct Phase: Equatable {
        let name: String
        let start: Int
        let end: Int
    }

    let timeZone: TimeZone
    /// その土地の今日の0時
    let dayStart: Date
    /// 帯の左端と右端（時。右端の時刻そのもので終わる）
    let axisStartHour: Int
    let axisEndHour: Int
    /// 左から順。目盛りの端まで切ってある
    let segments: [Segment]
    /// 朝のブルーアワー、朝のゴールデンアワー、夕方のゴールデンアワー、夕方のブルーアワー（時刻の順）
    let phases: [Phase]
    let sunrise: Int
    let sunset: Int
    /// 明日の朝のブルーアワーの始まり "6:25"（夕方のブルーアワーのあとに言う。決まらなければ nil）
    let tomorrowBlueStart: String?

    var axisStart: Int { axisStartHour * 60 }
    var axisEnd: Int { axisEndHour * 60 }

    /// 帯の既定の幅（棒と同じ 5時〜18時台＝19時まで）
    static let defaultStartHour = SpotShotHours.defaultRange.lowerBound
    static let defaultEndHour = SpotShotHours.defaultRange.upperBound + 1

    // MARK: - 作る

    /// その土地の今日の帯。時刻帯が決まらない日、帯の端が欠ける日、区切りが時刻の順に並ばない日は nil
    static func make(country: String?, timeZone: String?, lat: Double, lng: Double, now: Date,
                     hours: SpotShotHours.Hours? = nil) -> SpotDayBand? {
        guard let zone = SunTimes.timeZone(named: timeZone, country: country) else { return nil }
        return make(in: zone, lat: lat, lng: lng, now: now, hours: hours)
    }

    /// 時刻帯がもう決まっているとき（経路の画面・`SpotRoute.zone`）
    static func make(in zone: TimeZone, lat: Double, lng: Double, now: Date,
                     hours: SpotShotHours.Hours? = nil) -> SpotDayBand? {
        guard let today = SpotLight.ymd(offset: 0, from: now, in: zone),
              let times = SunTimes.compute(today, lat: lat, lng: lng),
              let dayStart = startOfDay(today, in: zone) else { return nil }
        let tomorrow = SpotLight.ymd(offset: 1, from: now, in: zone)
            .flatMap { SunTimes.compute($0, lat: lat, lng: lng) }
            .flatMap { SunTimes.clock($0.morningBlue.start, in: zone) }
            .map(SpotShotHours.clockText)
        return make(times, dayStart: dayStart, in: zone, hours: hours, tomorrowBlueStart: tomorrow)
    }

    /// `SunTimes` から（試験はここを直に呼ぶ）
    static func make(_ times: SunTimes, dayStart: Date, in zone: TimeZone, hours: SpotShotHours.Hours? = nil,
                     tomorrowBlueStart: String? = nil) -> SpotDayBand? {
        func minute(_ date: Date?) -> Int? {
            guard let date else { return nil }
            let m = Int((date.timeIntervalSince(dayStart) / 60).rounded())
            return (0...1440).contains(m) ? m : nil
        }
        guard let blueStart = minute(times.morningBlue.start),
              let goldenStart = minute(times.morningGolden.start),
              let goldenEnd = minute(times.morningGolden.end),
              let eveningStart = minute(times.eveningGolden.start),
              let eveningBlueStart = minute(times.eveningBlue.start),
              let blueEnd = minute(times.eveningBlue.end),
              let rise = minute(times.sunrise), let set = minute(times.sunset) else { return nil }
        let marks = [blueStart, goldenStart, goldenEnd, eveningStart, eveningBlueStart, blueEnd]
        guard zip(marks, marks.dropFirst()).allSatisfy({ $0 < $1 }) else { return nil }

        var first = min(defaultStartHour, blueStart / 60)
        var last = max(defaultEndHour, (blueEnd + 59) / 60)
        if let hours {
            first = min(first, hours.firstHour)
            last = max(last, hours.lastHour + 1)
        }
        let a = first * 60, b = last * 60
        let cuts: [(Kind, Int, Int)] = [
            (.night, a, blueStart), (.blue, blueStart, goldenStart), (.golden, goldenStart, goldenEnd),
            (.day, goldenEnd, eveningStart), (.golden, eveningStart, eveningBlueStart),
            (.blue, eveningBlueStart, blueEnd), (.night, blueEnd, b),
        ]
        let segments = cuts.compactMap { kind, s, e -> Segment? in
            let s2 = max(s, a), e2 = min(e, b)
            return e2 > s2 ? Segment(kind: kind, start: s2, end: e2) : nil
        }
        let phases = [
            Phase(name: L("朝のブルーアワー", "Morning blue hour"), start: blueStart, end: goldenStart),
            Phase(name: L("朝のゴールデンアワー", "Morning golden hour"), start: goldenStart, end: goldenEnd),
            Phase(name: L("夕方のゴールデンアワー", "Evening golden hour"), start: eveningStart, end: eveningBlueStart),
            Phase(name: L("夕方のブルーアワー", "Evening blue hour"), start: eveningBlueStart, end: blueEnd),
        ]
        return SpotDayBand(timeZone: zone, dayStart: dayStart, axisStartHour: first, axisEndHour: last,
                           segments: segments, phases: phases, sunrise: rise, sunset: set,
                           tomorrowBlueStart: tomorrowBlueStart)
    }

    /// "YYYY-MM-DD" のその時刻帯の0時
    static func startOfDay(_ ymd: String, in zone: TimeZone) -> Date? {
        guard let (y, m, d) = TakenDay.ymd(ymd) else { return nil }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c.date(from: DateComponents(year: y, month: m, day: d))
    }

    // MARK: - 今

    /// 今の、その土地の今日の0時からの分（今日の外なら nil）
    func minute(of date: Date) -> Int? {
        let m = Int(date.timeIntervalSince(dayStart) / 60)
        return (0..<1440).contains(m) ? m : nil
    }

    /// 帯の左端を0、右端を1とした位置（今の線と時刻の札に使う）
    func fraction(_ minute: Int) -> Double {
        Double(minute - axisStart) / Double(axisEnd - axisStart)
    }

    /// 今の線を引くか（帯の外では引かない）
    func showsNow(_ minute: Int) -> Bool { (axisStart...axisEnd).contains(minute) }

    /// 帯の上の1行。「夕方のゴールデンアワーまで あと34分」「いまは夕方のブルーアワー。16:52 まで」
    /// 「明日の朝のブルーアワーは 6:25 から」。今日の外なら nil
    func status(at minute: Int) -> String? {
        guard (0..<1440).contains(minute) else { return nil }
        if let now = phases.first(where: { (($0.start)..<($0.end)).contains(minute) }) {
            return L("いまは\(now.name)。\(clock(now.end)) まで", "\(now.name) now, until \(clock(now.end))")
        }
        if let next = phases.first(where: { $0.start > minute }) {
            return L("\(next.name)まで あと\(Self.duration(next.start - minute))",
                     "\(next.name) in \(Self.duration(next.start - minute))")
        }
        guard let tomorrowBlueStart else { return nil }
        return L("明日の朝のブルーアワーは \(tomorrowBlueStart) から", "Tomorrow's blue hour starts at \(tomorrowBlueStart)")
    }

    /// 「34分」「2時間10分」「3時間」
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return L("\(m)分", "\(m) min") }
        if m == 0 { return L("\(h)時間", "\(h) h") }
        return L("\(h)時間\(m)分", "\(h) h \(m) min")
    }

    /// 0時からの分を "6:52"
    func clock(_ minute: Int) -> String {
        let h = (minute / 60) % 24, m = minute % 60
        return String(format: "%d:%02d", h, m)
    }

    /// 読み上げ（帯は絵なので、日の出と日の入りを言葉で）
    var spoken: String {
        L("日の出 \(clock(sunrise))、日の入り \(clock(sunset))", "Sunrise \(clock(sunrise)), sunset \(clock(sunset))")
    }
}

extension SpotShotHours.Hours {
    /// 帯と同じ目盛りにそろえる（左右に0枚の時を足す。山と合計は変えない）
    func padded(firstHour newFirst: Int, lastHour newLast: Int) -> SpotShotHours.Hours {
        let lead = max(0, firstHour - newFirst)
        let trail = max(0, newLast - lastHour)
        return SpotShotHours.Hours(firstHour: firstHour - lead,
                                   counts: Array(repeating: 0, count: lead) + counts + Array(repeating: 0, count: trail),
                                   total: total, peaks: peaks)
    }
}
