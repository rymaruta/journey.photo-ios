import Foundation

/// 観光スポットの頁の「**おすすめの時間**」の札の時刻（2026-10-03）。写真が無い場所でも役に立つ、
/// その日の日の出・日の入りの時刻と方角、ゴールデンアワー・ブルーアワーの時間帯。
///
/// **計算は端末の中だけ**（`SunTimes`・Meeus 25章の太陽の式）。通信しない・有料の API を使わない。
///
/// ## 決まりごと
///
///  - 時刻は**その土地の時計**。時刻帯は台帳の行の `timeZone`（IANA 名・2026-10-07）があればそれ、
///    無ければ国から引く（`SunTimes.timeZone(named:country:)`・日本は Asia/Tokyo）。**どちらでも決まらない行は節を出さない**（Web の表・ホームの札と同じ。端末の時計で言うと
///    旅先で読み違える）。座標があっても段が1つも作れなければ節を出さない（`sheet`）
///  - 日の出・日の入りの方角は「東北東 67°」（16方位＋北から時計回りの度）
///  - ゴールデンアワーは太陽の高さ +6°〜−4°（ホームの札と同じ幅・同じ呼び名。2026-10-03 owner 判断で
///    「マジックアワー」から揃えた）、ブルーアワーは −4°〜−6°
///  - 段の中は時刻の順: 朝はブルーアワー → 日の出 → ゴールデンアワー、夕はゴールデンアワー → 日の入り → ブルーアワー
///    （朝は帯の終わりの順・夕は帯の始まりの順。朝のゴールデンアワーは −4° から始まり日の出より前に始まるが、
///    日の出を段の真ん中に置く）
///  - 白夜・極夜で時刻が無い日は、**作り話の時刻を出さず**「白夜（沈まない）」「極夜（昇らない）」と言う
///  - 2026-12-29: 今日の光の帯（`SpotDayBand`）と同じ1つの札にまとめた。ふつうの日は朝と夕を横に並べた表（`table`）、
///    白夜や極夜の前後は1行ずつの並び。台帳の `timeOfDayGuide` の文は全部、撮影ガイドに置く
enum SpotLight {

    /// 1行: 札（日の出・ゴールデンアワー…）・値（時刻か言い分け）・添え（方角）
    struct Row: Equatable {
        let label: String
        let value: String
        var detail: String? = nil
    }

    /// 朝・夕の段
    struct Block: Equatable {
        let title: String
        /// 朝の段か（台帳の時間帯の文をどちらに並べるかに使う）
        let isMorning: Bool
        let rows: [Row]
    }

    /// 札の場所（台帳の座標と、時刻帯を決める手がかり）
    struct Place: Equatable {
        let country: String?
        /// 台帳の行の時刻帯（IANA 名）
        let timeZone: String?
        let lat: Double
        let lng: Double
    }

    /// 節に出すもの一式（その日の段と、言う時刻帯）
    struct Sheet: Equatable {
        let timeZone: TimeZone
        /// その土地の今日
        let todayYMD: String
        /// 見ている日
        let ymd: String
        /// 1つ以上
        let blocks: [Block]
    }

    /// 旅行プランの日程から開いたときの、その旅の日（2026-12-21 判断: 光の時刻をその日で始める。前は今日の時刻で、
    /// 旅の日まで矢印を何度も押していた）
    struct PlanDay: Equatable {
        /// "YYYY-MM-DD"
        let ymd: String
        /// 何日目か（1 から）
        let number: Int
    }

    /// 日付を送れる幅（今日から前後この日数まで）
    static let maxOffset = 366

    private static let horizon = SunTimes.sunriseAltitude

    // MARK: - 時刻帯・日付

    /// 節の中身（`timeZone` は台帳の行の時刻帯・IANA 名。あれば国より先）。
    /// **時刻帯が決まらない・座標が読めない・段が1つも作れない日は nil**（節ごと出さない）
    static func sheet(country: String?, timeZone: String? = nil, lat: Double, lng: Double, offset: Int, now: Date) -> Sheet? {
        guard let zone = SunTimes.timeZone(named: timeZone, country: country),
              let today = ymd(offset: 0, from: now, in: zone),
              let day = ymd(offset: min(max(offset, -maxOffset), maxOffset), from: now, in: zone) else { return nil }
        let list = blocks(day, lat: lat, lng: lng, in: zone)
        guard !list.isEmpty else { return nil }
        return Sheet(timeZone: zone, todayYMD: today, ymd: day, blocks: list)
    }

    static func sheet(_ place: Place, offset: Int, now: Date) -> Sheet? {
        sheet(country: place.country, timeZone: place.timeZone, lat: place.lat, lng: place.lng, offset: offset, now: now)
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        return c
    }

    /// その時刻帯での「今日から `offset` 日」の暦日 "YYYY-MM-DD"
    static func ymd(offset: Int, from now: Date, in zone: TimeZone) -> String? {
        let c = calendar(zone)
        guard let day = c.date(byAdding: .day, value: offset, to: now) else { return nil }
        let p = c.dateComponents([.year, .month, .day], from: day)
        guard let y = p.year, let m = p.month, let d = p.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// 見ている日を自分で送る前の始まり（今日から何日先か）。旅の日が今日から先ならその日、過ぎた旅・日付を送れる幅より先・
    /// 日付の無いプラン（nil）は今日（0）。今日は**その土地の今日**（`sheet` と同じ時刻帯）
    static func startOffset(for day: PlanDay?, country: String?, timeZone: String? = nil, now: Date) -> Int {
        guard let day, let zone = SunTimes.timeZone(named: timeZone, country: country),
              let today = ymd(offset: 0, from: now, in: zone),
              let from = TripPlanText.date(fromYMD: today), let to = TripPlanText.date(fromYMD: day.ymd),
              let days = TripPlanText.calendar.dateComponents([.day], from: from, to: to).day,
              (0...maxOffset).contains(days) else { return 0 }
        return days
    }

    /// 日付に添える「旅の2日目」。旅の日を見ているときだけ
    static func planDayNote(_ day: PlanDay?, showing ymd: String) -> String? {
        guard let day, day.ymd == ymd else { return nil }
        return L("旅の\(day.number)日目", "Day \(day.number) of your trip")
    }

    /// 日付の札: 「10月3日（土）· 今日」。年が今日と違えば年から（「2027年1月5日（火）」）
    static func dateLabel(_ ymd: String, offset: Int, todayYMD: String) -> String {
        guard let (y, m, d) = TakenDay.ymd(ymd) else { return ymd }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let weekday = utc.date(from: DateComponents(year: y, month: m, day: d))
            .map { utc.component(.weekday, from: $0) } ?? 1
        let ja = ["日", "月", "火", "水", "木", "金", "土"][(weekday - 1) % 7]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][(weekday - 1) % 7]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let sameYear = TakenDay.ymd(todayYMD)?.0 == y
        var label = sameYear
            ? L("\(m)月\(d)日（\(ja)）", "\(en), \(months[m - 1]) \(d)")
            : L("\(y)年\(m)月\(d)日（\(ja)）", "\(en), \(months[m - 1]) \(d), \(y)")
        switch offset {
        case 0: label += L("\u{2002}今日", "\u{2002}Today")
        case 1: label += L("\u{2002}明日", "\u{2002}Tomorrow")
        case -1: label += L("\u{2002}昨日", "\u{2002}Yesterday")
        default: break
        }
        return label
    }

    // MARK: - 方角

    /// 16方位（北から時計回り）
    static func compass(_ degrees: Double) -> String {
        let ja = ["北", "北北東", "北東", "東北東", "東", "東南東", "南東", "南南東",
                  "南", "南南西", "南西", "西南西", "西", "西北西", "北西", "北北西"]
        let en = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE",
                  "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        let normalized = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let i = Int((normalized / 22.5).rounded()) % 16
        return L(ja[i], en[i])
    }

    /// 「東北東 67°」。度は整数に丸める（台帳の座標は約1km に丸めてあり、小数は意味を持たない）
    static func direction(_ degrees: Double?) -> String? {
        guard let degrees, degrees.isFinite else { return nil }
        let whole = Int(degrees.rounded()) % 360
        return "\(compass(degrees)) \(whole)°"
    }

    // MARK: - 段を組む

    /// "HH:MM" どうしで、後ろの方が早ければ翌日（`TripLight` と同じ言い方）
    private static func nextDay(_ earlier: String, _ later: String) -> String {
        later < earlier ? L("翌\(later)", "\(later) (+1)") : later
    }

    /// 時間帯 "HH:MM–HH:MM"。片方の端しか無ければ、時刻を作らず言葉で開いたままにする
    /// （「HH:MM–（翌朝まで）」「（前夜から）–HH:MM」——白夜の前後で太陽がその高さまで下がらない日）。
    /// どちらも無ければ nil
    static func spanText(_ span: SunTimes.Span, in zone: TimeZone) -> String? {
        let a = SunTimes.clock(span.start, in: zone)
        let b = SunTimes.clock(span.end, in: zone)
        switch (a, b) {
        case let (a?, b?): return "\(a)–\(nextDay(a, b))"
        case let (a?, nil): return L("\(a)–（翌朝まで）", "\(a)– (until morning)")
        case let (nil, b?): return L("（前夜から）–\(b)", "(from the night before) –\(b)")
        default: return nil
        }
    }

    /// 太陽が一日中その帯の上端まで上がらない日は、朝の帯の始まりと夕の帯の終わりが
    /// 昼をまたいで1本につながる（朝の終わり・夕の始まりが無い）。そのときの1本
    private static func joinedAcrossNoon(_ morning: SunTimes.Span, _ evening: SunTimes.Span) -> SunTimes.Span? {
        guard morning.start != nil, morning.end == nil, evening.start == nil, evening.end != nil else { return nil }
        return SunTimes.Span(start: morning.start, end: evening.end)
    }

    /// 日が昇らない／沈まない日の言い分け（同じ赤緯・同じ式なので、時刻が無ければ必ずどちらか）
    private static func noSunWord(_ altitude: (max: Double, min: Double)?) -> String? {
        guard let altitude else { return nil }
        if altitude.min > horizon { return L("白夜（沈まない）", "Midnight sun (no sunset)") }
        if altitude.max <= horizon { return L("極夜（昇らない）", "Polar night (no sunrise)") }
        return nil
    }

    /// その日の光の時間帯（ゴールデンアワー、ブルーアワー）の1本
    struct LightSpan: Equatable {
        enum Kind: Equatable { case golden, blue }
        let kind: Kind
        /// 朝の段に並べるか（昼をまたいで1本につながった帯も朝の段）
        let isMorning: Bool
        /// 端の無い側は開いたまま（「翌朝まで」「前夜から」）。どちらの端も無い帯は数えない
        let span: SunTimes.Span
        /// 昼をまたいで1本につながった帯（太陽が一日中その帯の上端まで上がらない）
        let allDay: Bool

        /// その瞬間がこの帯の中か。始まりは含み、終わりは含まない（次の帯の始まり）。
        /// 開いた端は、その暦日の端まで続くとみなす（`SunTimes` の帯は南中の前後 12 時間の内に収まる）
        func contains(_ t: Date) -> Bool {
            guard span.start != nil || span.end != nil else { return false }
            if let s = span.start, t < s { return false }
            if let e = span.end, t >= e { return false }
            return true
        }
    }

    /// その日の光の時間帯。**頁の段（`blocks`）と、ストーリーの光の札（`LightSticker`）が同じ判定を使う**
    /// （同じ写真で頁は「ゴールデンアワー（翌朝まで）」、札は出ない、のように食い違わせない・2026-12-21）。
    ///
    ///  - 極夜（日が昇らない）の日はゴールデンアワーを出さない（Web の表・ホームの札と同じ言い分け）
    ///  - 昼のあいだ太陽が 6° まで上がらない日は、ゴールデンアワーが朝から夕まで1本（`allDay`）。
    ///    ブルーアワーも −4° まで上がらない日は同じく1本にする
    ///  - 並びは朝のブルーアワー、朝のゴールデンアワー、夕のゴールデンアワー、夕のブルーアワー
    static func lightSpans(_ times: SunTimes, altitude: (max: Double, min: Double)?) -> [LightSpan] {
        let polarNight = altitude.map { $0.max <= horizon } ?? false
        var list: [LightSpan] = []
        let blueJoined = joinedAcrossNoon(times.morningBlue, times.eveningBlue)
        list.append(LightSpan(kind: .blue, isMorning: true, span: blueJoined ?? times.morningBlue, allDay: blueJoined != nil))
        var eveningGolden: LightSpan?
        if !polarNight {
            if let joined = joinedAcrossNoon(times.morningGolden, times.eveningGolden) {
                list.append(LightSpan(kind: .golden, isMorning: true, span: joined, allDay: true))
            } else {
                list.append(LightSpan(kind: .golden, isMorning: true, span: times.morningGolden, allDay: false))
                eveningGolden = LightSpan(kind: .golden, isMorning: false, span: times.eveningGolden, allDay: false)
            }
        }
        if let eveningGolden { list.append(eveningGolden) }
        if blueJoined == nil {
            list.append(LightSpan(kind: .blue, isMorning: false, span: times.eveningBlue, allDay: false))
        }
        return list
    }

    /// その日の朝・夕の段。行が1つも無い段は落とす。光の時間帯は `lightSpans`
    static func blocks(_ times: SunTimes, altitude: (max: Double, min: Double)?, in zone: TimeZone) -> [Block] {
        let golden = goldenLabel, blue = blueLabel
        let noSun = noSunWord(altitude)
        let spans = lightSpans(times, altitude: altitude)
        func rows(morning: Bool, _ kind: LightSpan.Kind) -> [Row] {
            spans.filter { $0.isMorning == morning && $0.kind == kind }.compactMap { light in
                spanText(light.span, in: zone).map { text in
                    light.kind == .golden
                        ? Row(label: golden, value: light.allDay
                              ? text + L("（一日中、太陽が 6° より上がらない）", " (all day, sun stays below 6°)") : text)
                        : Row(label: blue, value: text)
                }
            }
        }

        // 朝は時刻の順: ブルーアワー → 日の出 → ゴールデンアワー
        var morning: [Row] = rows(morning: true, .blue)
        if let rise = SunTimes.clock(times.sunrise, in: zone) {
            morning.append(Row(label: L("日の出", "Sunrise"), value: rise, detail: direction(times.sunriseAzimuth)))
        } else if let noSun {
            morning.append(Row(label: L("日の出", "Sunrise"), value: noSun))
        }
        morning += rows(morning: true, .golden)

        // 夕も時刻の順: ゴールデンアワー → 日の入り → ブルーアワー
        var evening: [Row] = rows(morning: false, .golden)
        if let set = SunTimes.clock(times.sunset, in: zone) {
            let rise = SunTimes.clock(times.sunrise, in: zone)
            evening.append(Row(label: L("日の入り", "Sunset"), value: rise.map { nextDay($0, set) } ?? set,
                               detail: direction(times.sunsetAzimuth)))
        } else if let noSun {
            evening.append(Row(label: L("日の入り", "Sunset"), value: noSun))
        }
        evening += rows(morning: false, .blue)

        return [Block(title: L("朝", "Morning"), isMorning: true, rows: morning),
                Block(title: L("夕", "Evening"), isMorning: false, rows: evening)].filter { !$0.rows.isEmpty }
    }

    /// 座標と暦日から、その日の段（日付が読めない・緯度が範囲外なら空）
    static func blocks(_ ymd: String, lat: Double, lng: Double, in zone: TimeZone) -> [Block] {
        guard let times = SunTimes.compute(ymd, lat: lat, lng: lng) else { return [] }
        return blocks(times, altitude: SunTimes.altitudeRange(ymd, lat: lat, lng: lng), in: zone)
    }

    // MARK: - 札の並べ方

    static var goldenLabel: String { L("ゴールデンアワー", "Golden hour") }
    static var blueLabel: String { L("ブルーアワー", "Blue hour") }

    /// その行の光の時間帯（帯の色の見本を付ける）。日の出と日の入りは nil
    static func kind(of row: Row) -> LightSpan.Kind? {
        row.label == goldenLabel ? .golden : row.label == blueLabel ? .blue : nil
    }

    /// 朝と夕を横に並べた表の1行
    struct TableRow: Equatable {
        let label: String
        let morning: Row
        let evening: Row
    }

    /// 朝と夕を横に並べた表（日の出と日の入り、ゴールデンアワー、ブルーアワーの順）。
    /// 朝と夕の行が3つずつそろわない日（白夜、極夜、昼をまたいで1本につながる日）は nil。1行ずつ並べる
    static func table(_ blocks: [Block]) -> [TableRow]? {
        guard let morning = blocks.first(where: \.isMorning)?.rows, let evening = blocks.first(where: { !$0.isMorning })?.rows,
              morning.map(kind) == [.blue, nil, .golden], evening.map(kind) == [.golden, nil, .blue] else { return nil }
        return [TableRow(label: L("日の出、日の入り", "Sunrise, sunset"), morning: morning[1], evening: evening[1]),
                TableRow(label: goldenLabel, morning: morning[2], evening: evening[0]),
                TableRow(label: blueLabel, morning: morning[0], evening: evening[2])]
    }

    /// 札の時刻の書き方。時の頭の0を付けない（"06:30–07:42" → "6:30–7:42"。上の1行の「7:42 まで」とそろえる）
    static func shortClock(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<!\d)0(\d:\d\d)"#, with: "$1", options: .regularExpression)
    }

    // MARK: - 注記

    /// 札の下の注記（どこの時刻かと、含まないものだけ）
    static func note(_ zone: TimeZone) -> String {
        let id = zone.identifier
        let clock = id == "Asia/Tokyo"
            ? L("時刻は日本時間。", "Times in Japan Standard Time.")
            : L("時刻は現地時間（\(id)）。", "Times in local time (\(id)).")
        return clock + L("天気や山、建物の影は含みません。", " Weather and shadows from terrain or buildings are not included.")
    }
}
