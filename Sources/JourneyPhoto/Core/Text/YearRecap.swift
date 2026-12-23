import Foundation

/// 今年の旅（2026-12-12 判断・案「次のおすすめ6案」の1・デザインの板 頁20 の YearCard / YearRecap）。
///
/// 12月の間（と1月の最初の1週間）だけ、**自分の写真**からその年をふり返る。ホームの上の札（`HomeTopCard.Choice.yearRecap`）と、
/// 開いた先の画面（`YearRecapView`）がこれを使う。
///
/// - **使うのは全体に公開した自分の写真だけ。** 下書き（`published == false`）と、公開範囲を絞った写真（`audience`）は数えない。
///   ストーリーに載せる絵に写るので、絞った写真の場所や1枚が全体に出ないようにする
/// - 日は撮影日（無ければ投稿日を端末の時刻帯の暦日に直した日・`TripBook.day`）。旅の一冊と同じ数え方
enum YearRecap {

    /// 1月の何日までは前の年をふり返るか（年が明けてすぐ開いた人にも出す）
    static let januaryGraceDays = 7
    /// これより少ない年は出さない（ふり返るほどの量が無い）
    static let minimumPhotos = 5
    /// ホームの札に並べる小さな写真の数
    static let coverCount = 3

    /// 季節（その年の1月〜12月の中で数える。冬は1・2・12月）
    enum Season: Int, CaseIterable, Equatable {
        case spring, summer, autumn, winter

        var label: String {
            switch self {
            case .spring: return L("春", "Spring")
            case .summer: return L("夏", "Summer")
            case .autumn: return L("秋", "Autumn")
            case .winter: return L("冬", "Winter")
            }
        }

        static func of(month: Int) -> Season {
            switch month {
            case 3...5: return .spring
            case 6...8: return .summer
            case 9...11: return .autumn
            default: return .winter
            }
        }
    }

    /// 数の1組（まとめの画面と絵で同じ）
    struct Stat: Equatable, Sendable {
        let value: String
        let unit: String
        let label: String
    }

    struct SeasonPick: Equatable {
        let season: Season
        let photo: Photo
    }

    struct MonthPick: Equatable, Identifiable {
        /// 1〜12
        let month: Int
        let photo: Photo
        var id: Int { month }
        var label: String {
            let en = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            return L("\(month)月", en.indices.contains(month - 1) ? en[month - 1] : "\(month)")
        }
    }

    struct Summary: Equatable {
        let year: Int
        let photoCount: Int
        let tripCount: Int
        /// 行った県（初めて行った順）
        let prefectures: [String]
        /// 行った国（日本を除く・初めて行った順）
        let foreignCountries: [String]
        let kilometers: Double
        /// いちばん「いいね」が集まった1枚。いいねが1つも無ければ nil
        let best: Photo?
        /// 季節ごとの1枚（写真のある季節だけ・春から順に）
        let seasons: [SeasonPick]
        /// 月ごとの1枚（写真のある月だけ・1月から順に・板 An2New）
        let months: [MonthPick]
        /// ホームの札の小さな写真（季節の1枚から、新しい季節を先に）
        let covers: [Photo]

        /// 季節の数より月の数が多ければ、月ごとに並べる（季節の4枚と同じ物を二度見せない）
        var showsMonths: Bool { months.count > seasons.count }

        /// 見出し（2行）。1行目は「9つの県と2つの国を」、2行目は「2,840 km 旅しました」
        var headline: (String, String) {
            let places: String?
            switch (prefectures.count, foreignCountries.count) {
            case (0, 0): places = nil
            case (let p, 0): places = L("\(YearRecap.counted(p))県を", YearRecap.english(p, "prefecture"))
            case (0, let c): places = L("\(YearRecap.counted(c))国を", YearRecap.english(c, "country", "countries"))
            case (let p, let c): places = L("\(YearRecap.counted(p))県と\(YearRecap.counted(c))国を",
                                            "\(YearRecap.english(p, "prefecture")) and \(YearRecap.english(c, "country", "countries"))")
            }
            let km = kilometers >= 1 ? TravelDistance.formatted(kilometers) : nil
            guard let places else {
                return (L("\(photoCount)枚の写真を", YearRecap.english(photoCount, "photo")), L("残しました", "kept this year"))
            }
            if let km { return (places, L("\(km) km 旅しました", "\(km) km traveled")) }
            return (places, L("旅しました", "traveled"))
        }

        /// 写真、旅、行った県の数。旅が0回の年は旅の組を出さない。県が無ければ国の数
        var stats: [Stat] {
            var out = [Stat(value: "\(photoCount)", unit: L("枚", ""), label: L("写真", "Photos"))]
            if tripCount > 0 {
                out.append(Stat(value: "\(tripCount)", unit: L("回", ""), label: L("旅", "Trips")))
            }
            if !prefectures.isEmpty {
                out.append(Stat(value: "\(prefectures.count)", unit: "/ 47", label: L("行った県", "Prefectures")))
            } else if !foreignCountries.isEmpty {
                out.append(Stat(value: "\(foreignCountries.count)", unit: L("か国", ""), label: L("行った国", "Countries")))
            }
            return out
        }

        /// 眉（「2026年の旅」・9字まで）
        var eyebrow: String { L("\(year)年の旅", "\(year) IN TRAVEL") }

        /// ホームの札の題（1行・距離は出さない）
        var cardTitle: String {
            let h = shortHeadline
            return L(h.0 + h.1, h.0 + " " + h.1)
        }

        /// ホームの札の下の行（「128枚の写真、7回の旅」）
        var cardDetail: String {
            let photos = L("\(photoCount)枚の写真", photoCount == 1 ? "1 photo" : "\(photoCount) photos")
            guard tripCount > 0 else { return photos }
            return L("\(photos)、\(tripCount)回の旅", "\(photos), \(tripCount) trip" + (tripCount == 1 ? "" : "s"))
        }

        /// ホームの札の見出し（2行・距離は出さない）
        var shortHeadline: (String, String) {
            let full = headline
            if kilometers >= 1 { return (full.0, L("旅しました", "traveled")) }
            return full
        }
    }

    /// 「9つの」「10の」（1〜9 は「つ」を付ける）
    /// 英語の「1 photo」「5 photos」（1のときは単数）
    static func english(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        n == 1 ? "1 \(one)" : "\(n) \(many ?? one + "s")"
    }

    static func counted(_ value: Int) -> String {
        (1...9).contains(value) ? "\(value)つの" : "\(value)の"
    }

    /// 今日ふり返る年。12月はその年、1月の最初の `januaryGraceDays` 日は前の年、それ以外は nil。
    /// - Parameter today: 端末の暦日（`HomeTopCard.today`・UTC の0時で持つ）
    static func year(for today: Date) -> Int? {
        let parts = utcCalendar.dateComponents([.year, .month, .day], from: today)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        if month == 12 { return year }
        if month == 1, day <= januaryGraceDays { return year - 1 }
        return nil
    }

    /// 今日のふり返り。時期の外か、写真が少なければ nil
    static func summary(today: Date, myPhotos: [Photo], timeZone: TimeZone) -> Summary? {
        guard let year = year(for: today) else { return nil }
        return summary(year: year, myPhotos: myPhotos, timeZone: timeZone)
    }

    /// 「旅の記録」から開くふり返り。1年中出し、その年の写真がまだ足りなければ前の年にする
    static func latest(today: Date, myPhotos: [Photo], timeZone: TimeZone) -> Summary? {
        guard let year = utcCalendar.dateComponents([.year], from: today).year else { return nil }
        return summary(year: year, myPhotos: myPhotos, timeZone: timeZone)
            ?? summary(year: year - 1, myPhotos: myPhotos, timeZone: timeZone)
    }

    /// その年のふり返り（写真が `minimumPhotos` 枚より少なければ nil）
    static func summary(year: Int, myPhotos: [Photo], timeZone: TimeZone) -> Summary? {
        var months: [String: Int] = [:]
        var inYear: [Photo] = []
        for photo in myPhotos where isShareable(photo) {
            guard let day = TripBook.day(of: photo, in: timeZone) else { continue }
            let parts = utcCalendar.dateComponents([.year, .month], from: day)
            guard parts.year == year, let month = parts.month else { continue }
            months[photo.id] = month
            inYear.append(photo)
        }
        guard inYear.count >= minimumPhotos else { return nil }

        let oldestFirst = TravelDistance.webOldestFirst(inYear)
        var prefectures: [String] = []
        for photo in oldestFirst {
            if let name = PrefectureText.prefecture(in: photo.location), !prefectures.contains(name) {
                prefectures.append(name)
            }
        }
        let foreign = TravelRoute.countriesInOrder(inYear).filter { $0 != "日本" }
        let kilometers = TravelDistance.connect(TravelRoute.datedOldestFirst(inYear))
        let trips = TripBook.shelfTrips(from: inYear, timeZone: timeZone).count

        let best = mostLiked(inYear)
        var seasons: [SeasonPick] = []
        for season in Season.allCases {
            let candidates = inYear.filter { months[$0.id].map(Season.of(month:)) == season }
            if let chosen = pick(candidates) { seasons.append(SeasonPick(season: season, photo: chosen)) }
        }
        let monthly = Dictionary(grouping: inYear) { months[$0.id] ?? 0 }
        let monthPicks = monthly.keys.sorted().compactMap { month in
            pick(monthly[month] ?? []).map { MonthPick(month: month, photo: $0) }
        }
        var covers: [Photo] = []
        for pick in seasons.reversed() where !covers.contains(where: { $0.id == pick.photo.id }) {
            covers.append(pick.photo)
        }
        if let best, !covers.contains(where: { $0.id == best.id }) { covers.insert(best, at: 0) }

        return Summary(year: year, photoCount: inYear.count, tripCount: trips, prefectures: prefectures,
                       foreignCountries: foreign, kilometers: kilometers, best: best, seasons: seasons, months: monthPicks,
                       covers: Array(covers.prefix(coverCount)))
    }

    /// 全体に公開した写真か（下書きと、公開範囲を絞った写真は使わない）
    static func isShareable(_ photo: Photo) -> Bool {
        photo.published != false && (photo.audience ?? "").isEmpty
    }

    /// 季節と月の1枚。いちばんいいねの多い写真（同じなら新しい方）、いいねが無ければ新しい写真
    private static func pick(_ photos: [Photo]) -> Photo? {
        mostLiked(photos) ?? photos.max { newer($1, than: $0) }
    }

    /// いいねがいちばん多い1枚（同じ数なら新しい方）。1つもいいねが無ければ nil
    private static func mostLiked(_ photos: [Photo]) -> Photo? {
        let liked = photos.filter { ($0.likes ?? 0) > 0 }
        return liked.max { l, r in
            let (a, b) = (l.likes ?? 0, r.likes ?? 0)
            return a != b ? a < b : newer(r, than: l)
        }
    }

    /// `l` が `r` より新しいか（投稿日時、同じなら id）
    private static func newer(_ l: Photo, than r: Photo) -> Bool {
        let (a, b) = (l.createdAt ?? "", r.createdAt ?? "")
        return a != b ? a > b : l.id > r.id
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}
