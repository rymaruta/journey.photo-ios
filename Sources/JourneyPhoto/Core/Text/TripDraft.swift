import Foundation

/// 旅行プランを**まとめて作る**流れの決まり（2026-11-10 判断・札 #521・案 A の第 1 段）。
///
/// 「作る」を押したら、行きたい場所をまとめて選び、日付（決めないなら日数）を入れるだけ。
/// 日ごとの割り振りと日の中の並びは下書きで出す。画面（`TripCreateView`）から切り離して試験する。
///
/// - 割り振りは**今の作り1つ**（`TripPicker.grouped` → `TripPicker.days`・地域で束ねて近い順に日へ均す）。
///   写真から選ぶ・行きたい場所・行きたい場所の地図の3つの入口が、ここを通って同じ下書きになる
/// - 日の中は**時間帯の案内の順**（夜明け → 朝 → 日中 → 夕方の斜光 → 日没後 → 夜・`SpotBodyText.timeOrder`）。
///   案内の無い所は、近い順で決まった位置のまま動かさない
/// - 同じ日に短い時間帯（夜明け・夕方の斜光・日没後）が重なるときは、日の見出しの下に1行で知らせる
/// - 日の出・日の入りは端末で計算（`SunTimes`・外の API は使わない）。その日の最初の撮影スポットの座標と時刻帯で出す
/// - 下書きの段では移動時間は計算していない（そう書く）。移動の見込みは保存した日程の画面で出す（`TripTravel`）
enum TripDraft {

    // MARK: - 場所

    /// 下書きに置く1か所。撮影スポットか撮影地（`TripItem` と同じ2種類）
    struct Place: Identifiable, Equatable, TripAllocatable {
        let item: TripItem
        let name: String
        /// 「石川県 · 金沢市」。撮影地には無い
        let regionLabel: String?
        let coords: Photo.Coords?
        let region: TripPicker.Region
        /// 時間帯の案内がある時間帯（台帳の綴り）。撮影地・案内の無い所は空
        let times: [String]
        /// 台帳の slug・撮影地の slug（同じ距離のときの並び）
        let tie: String

        var id: String { SavedSpotsTrip.itemKey(item) }
        var isSpot: Bool { if case .spot = item { return true } else { return false } }

        var allocationID: String { id }
        var allocationCoords: Photo.Coords? { coords }
        var allocationRegion: TripPicker.Region { region }
        var allocationTie: String { tie }
    }

    static func place(spot: OfficialSpot) -> Place {
        Place(item: .spot(spotId: spot.spotId, note: nil), name: spot.name, regionLabel: spot.regionLabel,
              coords: spot.coords, region: TripPicker.region(of: spot), times: spot.timeKeys, tie: spot.slug)
    }

    /// 撮影地。**地域を持たないので1か所ずつ別の地域**（遠い撮影地を同じ地域として1日にまとめない）
    static func place(location: DerivedSpot.Place) -> Place {
        Place(item: .location(slug: location.slug, note: nil), name: LocationMatch.display(location.label),
              regionLabel: nil, coords: location.coords,
              region: TripPicker.Region(key: "none:location:\(location.slug)", label: nil), times: [], tie: location.slug)
    }

    /// 日程の項目から引き直す（引けなければ名前は `TripPlanText.label` の言葉・座標なし。観光スポットの鍵 `sp_…` は出さない）
    /// `loading`: 索引を読み込み中なら、引けない観光スポットの名前は「読み込み中」（`TripPlanText.displayName`）
    static func place(for item: TripItem, index: [OfficialSpot], places: [DerivedSpot.Place], loading: Bool = false) -> Place {
        switch item {
        case .spot(let spotId, _):
            if let spot = index.first(where: { $0.spotId == spotId }) {
                return place(spot: spot)
            }
        case .location(let slug, _):
            if let found = places.first(where: { $0.slug == slug }) {
                return place(location: found)
            }
        }
        let key = SavedSpotsTrip.itemKey(item)
        return Place(item: item, name: TripPlanText.displayName(for: item, index: index, places: places, loading: loading), regionLabel: nil,
                     coords: nil, region: TripPicker.Region(key: "none:\(key)", label: nil), times: [], tie: key)
    }

    // MARK: - 割り振り

    /// 選んだ順の場所から、日ごとの下書き。地域で束ね → 近い順 → 日へ均す（`TripPicker`）→ 日の中を時間帯の順に
    static func plan(_ picked: [Place], dayCount: Int?) -> [[Place]] {
        TripPicker.days(TripPicker.grouped(picked), dayCount: dayCount).map(timeOrdered)
    }

    /// 保存する日程（日付は付けない・出発日から数える——`TripPicker.tripDays` と同じ）
    static func tripDays(_ days: [[Place]]) -> [TripDay] {
        days.map { TripDay(items: $0.map(\.item)) }
    }

    /// 並べるときの時間帯（案内のある時間帯のうち**いちばん早いもの**）。無ければ nil
    static func primaryTime(_ times: [String]) -> String? {
        times.compactMap { SpotBodyText.timeOrder.firstIndex(of: $0) }.min().map { SpotBodyText.timeOrder[$0] }
    }

    /// 日の中を時間帯の順に。**案内の無い所は、近い順で決まった位置のまま**——案内のある所だけを、
    /// その位置どうしの中で並べ替える（同じ時間帯は近い順のまま）
    static func timeOrdered<T>(_ day: [T], times: (T) -> [String]) -> [T] {
        let ranks: [Int?] = day.map { primaryTime(times($0)).flatMap { SpotBodyText.timeOrder.firstIndex(of: $0) } }
        let slots = day.indices.filter { ranks[$0] != nil }
        let sorted = slots.enumerated()
            .sorted { (ranks[$0.element] ?? 0, $0.offset) < (ranks[$1.element] ?? 0, $1.offset) }
            .map { day[$0.element] }
        var out = day
        for (slot, value) in zip(slots, sorted) { out[slot] = value }
        return out
    }

    static func timeOrdered(_ day: [Place]) -> [Place] {
        timeOrdered(day, times: \.times)
    }

    /// 1日では回りにくい、短い時間帯（夜明け・夕方の斜光・日没後）。朝・日中・夜は長いので数えない
    static let shortWindows = ["dawn", "goldenHour", "dusk"]

    /// 同じ日に短い時間帯が重なるときの1行（「夕方の斜光が 2 か所あります」）。重ならなければ nil。
    /// 数えるのは**並べるときの時間帯**（`primaryTime`）
    static func overlapNote(_ times: [[String]]) -> String? {
        let primaries = times.compactMap(primaryTime)
        for window in shortWindows {
            let n = primaries.filter { $0 == window }.count
            if n >= 2, let label = SpotBodyText.timeLabel(window) {
                return L("\(label)に向く場所が\(n)か所あります。1日では回りきれないかもしれません",
                         "\(Plural.count(n, "place")) for \(label.lowercased()). You may not make it to all of them in one day.")
            }
        }
        return nil
    }

    /// 時間帯の札1枚（2026-11-23 判断: 時間帯ごとに分ける。前は2つの言葉を1枚につなぎ「朝 夕方の斜光」が食い違って見えた）
    struct TimeChip: Equatable, Identifiable {
        enum Emphasis: Equatable {
            /// 着く時刻が分からない（作る流れの下書き・時刻を出さない日）。どれも同じ見た目
            case plain
            /// 着く時刻の時間帯に合う（明るく、点を付ける）
            case match
            /// 着く時刻の時間帯と違う（控えめに）
            case other
        }
        /// 台帳の時間帯（`SpotBodyText.timeOrder` の値）
        let time: String
        let text: String
        let emphasis: Emphasis
        var id: String { time }

        /// 読み上げ（合う札は「着く時間帯」と添える。色だけで伝えない）
        var spoken: String {
            emphasis == .match ? L("\(text)、着く時間帯", "\(text), when you arrive") : text
        }
    }

    /// 時間帯の札（夜明け → 夜の順で2枚まで）。`arrive`（着く時刻の目安・0時からの分）が分かれば、
    /// その時間帯（`ShootingTime.DayPart`）に合う札を必ず入れて明るくし、ほかは控えめにする
    static func timeChips(_ times: [String], arrive: Int? = nil) -> [TimeChip] {
        let known = SpotBodyText.timeOrder.filter(times.contains)
        let part = arrive.flatMap { ShootingTime.DayPart.of(hour: (($0 / 60) % 24 + 24) % 24) }
        let matching = Set(known.filter { part?.ledgerTimes.contains($0) ?? false })
        // 合う札を先に選び、残りを早い順で埋める。並びは夜明け → 夜のまま
        var chosen = Array(known.filter(matching.contains).prefix(2))
        for t in known where chosen.count < 2 && !chosen.contains(t) { chosen.append(t) }
        return known.filter(chosen.contains).compactMap { t in
            guard let text = SpotBodyText.timeLabel(t) else { return nil }
            let emphasis: TimeChip.Emphasis = part == nil ? .plain : (matching.contains(t) ? .match : .other)
            return TimeChip(time: t, text: text, emphasis: emphasis)
        }
    }

    /// 季節の一文（「冬（12月）· 雪吊りの…」）。**その日の月の季節の案内があるときだけ**（撮影地・案内の無い行は nil）。
    /// 季節はその土地のもの（12月のシドニーは「夏（12月）」）
    static func seasonLine(_ spot: OfficialSpot, ymd: String?) -> String? {
        guard let (_, month, _) = TakenDay.ymd(ymd) else { return nil }
        let season = SpotBodyText.season(ofMonth: month, latitude: spot.coords?.lat)
        guard let label = SpotBodyText.seasonLabel(season),
              let full = spot.seasons.first(where: { $0.season == season })?.text
                .trimmingCharacters(in: .whitespacesAndNewlines), !full.isEmpty else { return nil }
        // 2026-11-23 判断: 最初の1文だけ（2行で切ると「…ですが」のように途中で切れて意味がずれた）
        let text = firstSentence(full)
        return L("\(label)（\(month)月）\u{2002}\(text)", "\(label) (\(monthName(month)))\u{2002}\(text)")
    }

    /// 最初の1文（「。」「！」「？」まで。区切りが無ければ全文）。終わりの「。」は残す。
    /// 括弧（「」『』（））の中の「。」では切らない（2026-11-23 判断・確かめ役の指摘）
    static func firstSentence(_ text: String) -> String {
        var depth = 0
        for i in text.indices {
            let ch = text[i]
            if "「『（(".contains(ch) {
                depth += 1
            } else if "」』）)".contains(ch) {
                depth = max(0, depth - 1)
            } else if depth == 0, "。！？!?".contains(ch) {
                return String(text[...i])
            }
        }
        return text
    }

    private static func monthName(_ month: Int) -> String {
        let names = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return names.indices.contains(month - 1) ? names[month - 1] : "\(month)"
    }

    /// 下書きの見出しの下の1行（並べた理由を書く。計算していないものは計算していないと言う）。
    ///
    /// 2026-12-10 判断（長い説明の移し先・owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」）:
    /// 並べ方の決まり（地域でまとめて近い順、日の中は時間帯の案内の順、直線の距離）は使い方へ移し、
    /// 移動時間が入っていないことだけ残す。旅行プランの頁はまだ無いので、使い方の目次へ飛ぶ（`explanationMoreInfo`）
    static var explanation: String {
        L("近い所をまとめて、日ごとに分けました。移動時間は入っていません。",
          "Nearby places are grouped and split into days. Travel time isn't included.")
    }

    /// 並べ方の細かい点の行き先（旅行プランの頁ができたら `.help(page:)` に替える）
    static let explanationMoreInfo = MoreInfo.help(page: nil)

    // MARK: - 日の出・日の入り

    struct Sun: Equatable {
        /// "HH:MM"（その土地の時計）
        let sunrise: String?
        let sunset: String?
        let sunriseDate: Date?
        let sunsetDate: Date?
        /// 夕方の斜光（ゴールデンアワー）の始まり。無い日は nil
        var goldenStart: Date? = nil
        let zone: TimeZone
    }

    /// その日の**最初の撮影スポット**（座標と時刻帯が引けるもの）で計算した日の出・日の入り。無ければ nil
    static func sun(ymd: String?, spots: [OfficialSpot]) -> Sun? {
        guard let ymd, TripPlanText.date(fromYMD: ymd) != nil else { return nil }
        for spot in spots {
            guard let coords = spot.coords,
                  let zone = SunTimes.timeZone(named: spot.timeZone, country: spot.region?.country),
                  let times = SunTimes.compute(ymd, lat: coords.lat, lng: coords.lng) else { continue }
            let rise = SunTimes.clock(times.sunrise, in: zone)
            let set = SunTimes.clock(times.sunset, in: zone)
            guard rise != nil || set != nil else { continue }
            return Sun(sunrise: rise, sunset: set, sunriseDate: times.sunrise, sunsetDate: times.sunset,
                       goldenStart: times.eveningGolden.start, zone: zone)
        }
        return nil
    }

    // MARK: - 日付

    /// 暦の欄を押したとき。**1つ目で出発、2つ目で帰着**。出発より前を押したら出発を選び直す。
    /// 両方決まった後に押すと、そこから選び直す
    static func tap(start: String?, end: String?, day: String) -> (start: String?, end: String?) {
        guard let start, end == nil else { return (day, nil) }
        if day < start { return (day, nil) }
        return (start, day)
    }

    /// 選んだ期間の1行（「12月24日（木）〜 25日（金）　1 泊 2 日」）。帰着が無ければ出発の1日
    static func rangeLine(start: String?, end: String?) -> String? {
        guard let parts = rangeParts(start: start, end: end) else { return nil }
        return "\(parts.dates)\u{2002}\(parts.stay)"
    }

    /// 期間を「日付」と「泊数」に分けたもの（`rangeLine` と、日程の画面の「日付」の欄が使う）。
    /// 帰着が無ければ出発の1日。帰着が出発より前・読めない日付は nil
    static func rangeParts(start: String?, end: String?) -> (dates: String, stay: String)? {
        guard let s = start, let sd = TripPlanText.date(fromYMD: s) else { return nil }
        let e = end ?? s
        guard let ed = TripPlanText.date(fromYMD: e), ed >= sd,
              let days = TripPicker.dayCount(start: s, end: e) else { return nil }
        let stay = days == 1 ? L("日帰り", "Day trip")
            : L("\(days - 1)泊\(days)日", "\(Plural.count(days - 1, "night")), \(Plural.count(days, "day"))")
        let c1 = TripPlanText.calendar.dateComponents([.year, .month, .day], from: sd)
        let c2 = TripPlanText.calendar.dateComponents([.year, .month, .day], from: ed)
        let first = monthDay(c1.month ?? 0, c1.day ?? 0, weekday(sd))
        guard days > 1 else { return (first, stay) }
        let second = c1.month == c2.month && c1.year == c2.year
            ? L("\(c2.day ?? 0)日（\(weekday(ed))）", "\(c2.day ?? 0) (\(weekday(ed)))")
            : monthDay(c2.month ?? 0, c2.day ?? 0, weekday(ed))
        return ("\(first)〜 \(second)", stay)
    }

    /// 日程の画面の「日付」の欄（2026-11-16 判断・使い勝手の見直し A5: 出発と帰着の2つの欄を1つにした）。
    /// 上の小さい字（`label`）は「日付」と泊数、下の字（`value`）は期間。**日付の無いプランは nil**（欄は「日付を入れる」）。
    /// Web で作った「片方だけ」「帰着が出発より前」のプランも、入っている日付をそのまま見せる（開いただけで書き換えない）
    static func periodField(start: String?, end: String?) -> (label: String, value: String)? {
        let head = L("日付", "Dates")
        // 泊数を出すのは出発と帰着の両方があるときだけ（Web で作った「出発だけ」のプランを「日帰り」と言わない。
        // 帰着が無いのは日帰りと決めたのではなく、まだ入れていないだけ）
        if start != nil, end != nil, let parts = rangeParts(start: start, end: end) {
            return ("\(head)\u{3000}\(parts.stay)", parts.dates)
        }
        let s = TripPlanText.date(fromYMD: start).map(fullMonthDay)
        let e = TripPlanText.date(fromYMD: end).map(fullMonthDay)
        switch (s, e) {
        case let (s?, e?): return (head, "\(s)〜 \(e)")
        case let (s?, nil): return (head, "\(s)〜")
        case let (nil, e?): return (head, "〜 \(e)")
        default: return nil
        }
    }

    private static func fullMonthDay(_ date: Date) -> String {
        let c = TripPlanText.calendar.dateComponents([.month, .day], from: date)
        return monthDay(c.month ?? 0, c.day ?? 0, weekday(date))
    }

    private static func monthDay(_ m: Int, _ d: Int, _ w: String) -> String {
        L("\(m)月\(d)日（\(w)）", "\(monthName(m)) \(d) (\(w))")
    }

    /// 曜日の1字（日〜土）。UTC の暦で数える（`TripPlanText.calendar`）
    static func weekday(_ date: Date) -> String {
        let i = TripPlanText.calendar.component(.weekday, from: date) - 1
        let ja = ["日", "月", "火", "水", "木", "金", "土"]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return L(ja[max(0, min(6, i))], en[max(0, min(6, i))])
    }

    /// 暦の1か月（日曜はじまり）。前の空きは nil。`YYYY-MM-DD` を返す
    static func monthGrid(year: Int, month: Int) -> [String?] {
        guard let first = TripPlanText.calendar.date(from: DateComponents(year: year, month: month, day: 1)),
              let range = TripPlanText.calendar.range(of: .day, in: .month, for: first) else { return [] }
        let lead = TripPlanText.calendar.component(.weekday, from: first) - 1
        return Array(repeating: nil, count: lead)
            + range.map { String(format: "%04d-%02d-%02d", year, month, $0) }
    }

    /// 月を送る（`delta` か月）
    static func shiftMonth(year: Int, month: Int, by delta: Int) -> (year: Int, month: Int) {
        let total = year * 12 + (month - 1) + delta
        return (total / 12, total % 12 + 1)
    }

    /// 日付を決めないときの日数の初め（1日 `TripPicker.placesPerDay` か所の目安）
    static func suggestedDayCount(places: Int) -> Int {
        max(1, min(TripPlanService.daysMax, Int((Double(places) / Double(TripPicker.placesPerDay)).rounded(.up))))
    }

    /// 日付の段の下の1行（「5 か所を 2 日に割り振ります。日付は後から変えられます。」）
    static func allocationNote(places: Int, days: Int) -> String {
        L("\(places)か所を\(days)日に割り振ります。日付は後から変えられます。",
          "\(Plural.count(places, "place")) will be spread over \(Plural.count(days, "day")). You can change dates later.")
    }
}
