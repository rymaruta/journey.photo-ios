import Foundation

/// 旅の本棚に、これからの旅行プランを**白い布の背表紙**で並べる決まり（2026-12-23 owner 承認・案の頁「旅行プランも、同じ棚に背表紙で並べる」）。
///
/// - 並べるのは、出発日が今日より後か、旅の途中のプランだけ。日付の無いプランと終わったプランは「旅行プラン」の一覧に残る
/// - 出発の年の段に、写真の背と同じ並び（新しい旅が左）で立てる。高さも写真の背と同じく旅の日数で決まる
/// - **同じ旅を2冊出さない**（2026-12-10 の決まり・`sameTrip`）
/// - 自分の棚だけ。人の棚には渡さない（`TripPlanShelfLoader` を通すのはマイページだけ）。共有したプランは自分が入っているものだけ
///
/// 画面は `TripPlanSpine.swift`。ここには決まりと言葉だけを置く（`TripPlanShelfTests`）
enum TripPlanShelf {

    // MARK: - 帯

    /// 背の黒い帯
    enum Band: Equatable {
        /// 出発まで（2日以上）
        case days(Int)
        case tomorrow
        case today
        /// 旅の途中（2日目から）
        case day(Int)

        /// 旅が始まっているか（出発の日を含む）
        var hasStarted: Bool {
            switch self {
            case .days, .tomorrow: return false
            case .today, .day: return true
            }
        }

        var isDuring: Bool {
            if case .day = self { return true }
            return false
        }

        /// 帯の字（上の小さな字・真ん中・下の小さな字）
        var lines: (top: String?, main: String, bottom: String?) {
            switch self {
            case .days(let n): return (L("あと", "In"), "\(n)", L("日", "days"))
            case .tomorrow: return (nil, L("あした", "Leaving"), L("出発", "tomorrow"))
            case .today: return (nil, L("きょう", "Leaving"), L("出発", "today"))
            case .day(let n):
                // 日本語は数の下に「日目」、英語は数の上に「Day」
                return L("ja", "en") == "ja" ? (nil, "\(n)", "日目") : ("Day", "\(n)", nil)
            }
        }

        /// 開いた見開きの上の見出しと読み上げ（「あと18日」）
        var heading: String {
            switch self {
            case .days(let n): return L("あと\(n)日", "In \(n) days")
            case .tomorrow: return L("あした出発", "Leaving tomorrow")
            case .today: return L("きょう出発", "Leaving today")
            case .day(let n): return L("\(n)日目", "Day \(n)")
            }
        }

        /// 読み上げの頭（「これからの旅」「旅の途中」）
        var spokenHead: String { isDuring ? Upcoming.during.label : L("これからの旅", "Upcoming trip") }

        /// 見開きの見出しの下の1行
        var note: String {
            hasStarted
                ? L("旅の写真を載せると、右のページに入ります", "Photos you post from this trip fill the right page")
                : L("旅から帰ると、右のページに写真が入ります", "After the trip, your photos fill the right page")
        }
    }

    /// 真ん中の字の大きさ。数字は大きく、桁が増えたら帯の幅（溝の内側 `bandTextWidth`）に入るまで下げる
    static func bandMainSize(_ main: String) -> Double {
        guard main.allSatisfy(\.isNumber) else { return 13 }
        return min(23, (bandTextWidth / (Double(max(1, main.count)) * digitWidth)).rounded(.down))
    }

    static let bandSmallSize: Double = 12
    /// 帯の高さと、背の下からの余白（見本 `BkState`）
    static let bandHeight: Double = 62
    static let bandBottom: Double = 12
    /// 帯の字を入れる幅（いちばん薄い写真の背 40 から、左右の溝を引いた幅）
    static let bandTextWidth: Double = 32
    /// 同梱の明朝の数字1字の幅（字の大きさに対する割合・多めに見る）
    static let digitWidth = 0.62
    /// 白い背の厚さ（見本 46）。写真の枚数が無いので1つに決める
    static let spineWidth: Double = 46
    /// 帯のある背の題の字の数（6字だと、いちばん低い背で帯に重なる）
    static let titleLimit = 5

    /// 今日（端末の暦の `YYYY-MM-DD`）から見た帯。棚に出さないプラン（日付なし・終わった）は nil。
    /// 帰着日が無いか出発より前なら、出発の日だけの旅とみなす
    static func band(start: String?, end: String?, today: String) -> Band? {
        guard let first = TripPlanText.date(fromYMD: start), let now = TripPlanText.date(fromYMD: today) else { return nil }
        let last = lastDay(start: first, end: end)
        guard now <= last else { return nil }
        let gap = days(from: now, to: first)
        switch gap {
        case 2...: return .days(gap)
        case 1: return .tomorrow
        case 0: return .today
        default: return .day(1 - gap)
        }
    }

    private static func lastDay(start: Date, end: String?) -> Date {
        max(start, TripPlanText.date(fromYMD: end) ?? start)
    }

    private static func days(from a: Date, to b: Date) -> Int {
        TripPlanText.calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    // MARK: - 年の見出し

    /// 本の無い年の見出しの右の言葉
    enum Upcoming: Equatable {
        case ahead, during

        var label: String {
            self == .during ? L("旅の途中", "On the trip") : L("これから", "Upcoming")
        }
    }

    /// 白い本だけの年なら「これから」か「旅の途中」。本が1冊でもあれば nil（今のまま「5冊」・白い本は数えない）
    static func upcoming(in books: [TripBookshelf.Book]) -> Upcoming? {
        guard !books.isEmpty, books.allSatisfy(\.isPlan) else { return nil }
        return books.contains { $0.band?.isDuring == true } ? .during : .ahead
    }

    // MARK: - プラン

    /// 棚に出すか決める前のプラン（場所の名前と県は引いてある）。サーバーの一覧からも、端末に保存した旅からも作る
    struct Draft: Equatable, Sendable {
        let planId: String
        let title: String
        let start: String?
        let end: String?
        /// 日ごとの場所
        let days: [[Place]]
    }

    struct Place: Equatable, Sendable {
        let name: String
        /// 都道府県の正式名（「石川県」）。海外と、引けない所は nil
        var prefecture: String? = nil
        var country: String? = nil
        /// 旅行プランの項目（その場所の自分の写真を探す）。端末に保存した旅では nil
        var item: TripItem? = nil
    }

    /// 白い本
    struct Plan: Equatable {
        let planId: String
        let title: String
        /// 出発日（UTC の暦・写真の旅の `start` と同じ持ち方）
        let start: Date
        let days: Int
        let period: String
        let band: Band
        var prefecture: String? = nil
        var country: String? = nil
        /// 左の頁の日ごとの場所
        let rows: [DayRow]
        /// 右の頁の写真の場所（いつも2つ）
        let frames: [Frame]
        /// 旅のあいだに撮って載せた自分の写真（撮った順・先頭が背の写真）
        let photos: [Photo]

        /// 左の頁に出す日。旅の途中は今日の日から。入りきらない分は数で言う
        func visibleRows(limit: Int) -> (rows: [DayRow], rest: Int) {
            guard rows.count > limit else { return (rows, 0) }
            var from = 0
            if case .day(let n) = band { from = min(max(0, n - 1), rows.count - limit) }
            return (Array(rows[from..<(from + limit)]), rows.count - limit)
        }
    }

    /// 棚に渡すもの
    struct Shown: Equatable {
        var plans: [Plan] = []
        /// 旅行プランの一覧を読めたか（読めるまでは「これからの旅は無い」と言い切らない）
        var isKnown = false

        /// 棚に出す分。🔴 **人の棚には、渡されても1つも出さない**（旅の予定は本人だけのもの）
        func plans(isMine: Bool) -> [Plan] { isMine ? plans : [] }
    }

    struct DayRow: Equatable, Identifiable {
        let number: Int
        let places: String?
        var id: Int { number }

        var label: String { L("\(number)日目", "Day \(number)") }
        /// 場所を決めていない日も、日の行は残す
        var text: String { places ?? L("場所はまだありません", "No places yet") }
    }

    /// 右の頁の1枠。写真があれば写真、無ければ空の枠と場所の名前
    struct Frame: Equatable {
        var photo: Photo? = nil
        var caption: String? = nil
    }

    static let frameCount = 2

    static func restLine(_ days: Int) -> String { L("ほか\(days)日", days == 1 ? "1 more day" : "\(days) more days") }

    /// 「1月10日から12日まで」（月をまたげば「1月30日から2月2日まで」、年をまたげば帰りに年を足す）。
    /// 出発の年は棚の見出しにあるので書かない
    static func period(start: Date, end: Date) -> String {
        let a = TripPlanText.calendar.dateComponents([.year, .month, .day], from: start)
        let b = TripPlanText.calendar.dateComponents([.year, .month, .day], from: end)
        guard let y1 = a.year, let m1 = a.month, let d1 = a.day, let y2 = b.year, let m2 = b.month, let d2 = b.day else { return "" }
        let head = L("\(m1)月\(d1)日", "\(TakenDay.monthName(m1)) \(d1)")
        guard start != end else { return head }
        let tail: String
        if y1 != y2 {
            tail = L("\(y2)年\(m2)月\(d2)日", "\(TakenDay.monthName(m2)) \(d2), \(y2)")
        } else if m1 != m2 {
            tail = L("\(m2)月\(d2)日", "\(TakenDay.monthName(m2)) \(d2)")
        } else {
            tail = L("\(d2)日", "\(d2)")
        }
        return L("\(head)から\(tail)まで", "\(head) to \(tail)")
    }

    /// 自分が入っているプランだけ（作った人か仲間）。サーバーも同じ分だけ返すが、棚でも確かめる
    static func isMine(_ plan: TripPlan, userId: String?) -> Bool {
        guard let share = plan.share else { return true }
        guard let userId else { return false }
        return share.isOwner(userId) || share.memberIds.contains(userId)
    }

    /// サーバーの一覧の1件から。場所の名前は日程の画面と同じ引き方（`TripPlanText.label`）
    static func draft(_ plan: TripPlan, lookup: TripPlanText.SpotLookup, places: [DerivedSpot.Place],
                      resolver: PrefectureResolver) -> Draft {
        Draft(planId: plan.planId, title: plan.displayTitle, start: plan.startDate, end: plan.endDate,
              days: plan.days.map { day in
                  day.items.map { item in
                      let name = TripPlanText.label(for: item, lookup: lookup, places: places)
                      guard let spot = lookup.spot(for: item) else {
                          return Place(name: name, prefecture: PrefectureResolver.prefecture(inText: name),
                                       country: VisitedCountries.country(in: name), item: item)
                      }
                      if spot.isAbroad { return Place(name: name, country: spot.region?.country, item: item) }
                      let written = spot.region?.prefecture.flatMap { RegionList.prefectures.contains($0) ? $0 : nil }
                      return Place(name: name, prefecture: written ?? spot.coords.flatMap(resolver.nearestPrefecture(to:)), item: item)
                  }
              })
    }

    /// 端末に保存した旅（電波なしで使う旅）から。一覧を読めないとき（圏外）だけ使う
    static func draft(_ saved: OfflineTripManifest) -> Draft {
        Draft(planId: saved.planId, title: saved.displayTitle, start: saved.startDate, end: saved.endDate,
              days: saved.days.map { day in
                  day.stops.map { stop in
                      let prefecture = PrefectureResolver.prefecture(inText: stop.address)
                      return Place(name: stop.name, prefecture: prefecture,
                                   country: prefecture == nil ? stop.address.flatMap(VisitedCountries.country(in:)) : nil)
                  }
              })
    }

    /// 棚に出すプラン。`photos` は自分の写真
    static func plans(_ drafts: [Draft], photos: [Photo], today: String) -> [Plan] {
        drafts.compactMap { plan($0, photos: photos, today: today) }
    }

    static func plan(_ draft: Draft, photos: [Photo], today: String) -> Plan? {
        guard let band = band(start: draft.start, end: draft.end, today: today),
              let start = TripPlanText.date(fromYMD: draft.start) else { return nil }
        let end = lastDay(start: start, end: draft.end)
        let taken = band.hasStarted ? tripPhotos(photos, from: start, to: end) : []
        let all = draft.days.flatMap { $0 }
        let separator = L("、", ", ")
        return Plan(planId: draft.planId, title: draft.title, start: start,
                    days: draft.end == nil ? max(1, draft.days.count) : days(from: start, to: end) + 1,
                    period: period(start: start, end: end), band: band,
                    prefecture: TripBookshelf.spinePrefecture(all.map { ($0.prefecture, 1) }),
                    country: TripBookshelf.spineCountry(all.map(\.country)),
                    rows: (draft.days.isEmpty ? [[]] : draft.days).enumerated().map { index, places in
                        DayRow(number: index + 1,
                               places: places.isEmpty ? nil : places.map(\.name).joined(separator: separator))
                    },
                    frames: frames(draft: draft, start: start, photos: taken),
                    photos: taken)
    }

    /// 旅のあいだに撮った自分の写真（撮影日が期間に入る公開の写真・撮った順）。写真の一冊を日付でまとめるときと同じ範囲
    /// （`TripBook.shelfTrips`: 非公開の写真と、撮影日の無い写真は入れない）
    static func tripPhotos(_ photos: [Photo], from start: Date, to end: Date) -> [Photo] {
        photos.compactMap { photo -> (key: String, photo: Photo)? in
            guard photo.published != false, TripBook.hasTakenDay(photo), let day = TripBook.day(of: photo),
                  day >= start, day <= end else { return nil }
            return (TripPlanText.ymd(day) + (photo.exif?.dateTimeOriginal ?? "") + (photo.createdAt ?? ""), photo)
        }
        .sorted { $0.key < $1.key }
        .map(\.photo)
    }

    /// 右の頁の枠: 旅のあいだの写真を先に、残りは日程の順の空の枠と場所の名前
    private static func frames(draft: Draft, start: Date, photos: [Photo]) -> [Frame] {
        var filled: [(frame: Frame, place: Place?)] = photos.prefix(frameCount).map { photo in
            let place = photoPlace(photo, draft: draft)
            return (Frame(photo: photo, caption: place?.name ?? nonEmpty(photo.location).map { LocationMatch.display($0) }), place)
        }
        for place in draft.days.flatMap({ $0 }) where filled.count < frameCount {
            guard !filled.contains(where: { $0.frame.caption == place.name }) else { continue }
            filled.append((Frame(caption: place.name), place))
        }
        while filled.count < frameCount { filled.append((Frame(), nil)) }
        return filled.map(\.frame)
    }

    /// 写真を撮った日程の場所（その日の項目と写真の突き合わせは `TripPlanPhotos.mine`）
    private static func photoPlace(_ photo: Photo, draft: Draft) -> Place? {
        draft.days.flatMap { $0 }.first { place in
            guard let item = place.item else { return false }
            return TripPlanPhotos.mine(for: item, on: photo.date, mine: [photo]) != nil
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    // MARK: - 棚に混ぜる

    /// プランの本
    static func book(_ plan: Plan) -> TripBookshelf.Book {
        let parts = TripPlanText.calendar.dateComponents([.year, .month], from: plan.start)
        let month = parts.month ?? 1
        return TripBookshelf.Book(source: .plan(plan), title: plan.title, start: plan.start,
                                  photoCount: plan.photos.count, days: plan.days, isPrivate: false,
                                  year: parts.year ?? 0, month: month,
                                  monthColor: TripBookshelf.monthColor(month: month), period: plan.period,
                                  prefecture: plan.prefecture, country: plan.country,
                                  band: plan.band, planId: plan.planId)
    }

    /// 写真の本の並びに、白い本を足す。**今ある本は1冊も消さない。**
    ///
    /// 旅の途中に載せた写真が2枚になると、帰る前でも写真の一冊ができる。そのときは白い本を出さず、その一冊に帯を掛ける
    /// （同じ旅が2冊並ばない。開けば今までどおり一冊の頁）。帰れば帯も外れる
    static func shelf(_ books: [TripBookshelf.Book], plans: [Plan]) -> [TripBookshelf.Book] {
        guard !plans.isEmpty else { return books }
        var result = books
        for plan in plans {
            if plan.band.hasStarted, let index = sameTripIndex(plan, in: books) {
                // 同じ期間のプランが2つあれば、先の方の帯だけ（後の方は、もう棚にある旅なので出さない）
                if result[index].band == nil {
                    result[index].band = plan.band
                    result[index].planId = plan.planId
                }
            } else {
                result.append(book(plan))
            }
        }
        return result
    }

    /// 同じ旅の一冊。いくつもあれば、重なる日のいちばん多い一冊（同じなら新しい方）
    private static func sameTripIndex(_ plan: Plan, in books: [TripBookshelf.Book]) -> Int? {
        books.indices
            .compactMap { index in overlap(books[index], plan).map { (index: index, days: $0) } }
            .max { ($0.days, books[$0.index].start) < ($1.days, books[$1.index].start) }?.index
    }

    static func sameTrip(_ book: TripBookshelf.Book, _ plan: Plan) -> Bool { overlap(book, plan) != nil }

    /// プランの期間と、一冊の撮影日の期間が重なる日数。同じ旅でなければ nil。
    ///
    /// **一冊の日の半分以上がプランの期間に入るとき**だけ同じ旅とみなす。プランは一冊の番号を持たないので、日で見るしかない。
    /// 1日でも重なれば同じ、とすると、前の旅から帰った日に次の旅へ出た人の、前の旅の一冊に帯が掛かる。
    /// 端まで同じ、とすると、前の日の空港の1枚から始まる一冊が同じ旅にならず、2冊並ぶ
    private static func overlap(_ book: TripBookshelf.Book, _ plan: Plan) -> Int? {
        guard let span = bookDays(book) else { return nil }
        let end = TripPlanText.calendar.date(byAdding: .day, value: plan.days - 1, to: plan.start) ?? plan.start
        let shared = days(from: max(span.first, plan.start), to: min(span.last, end)) + 1
        let all = days(from: span.first, to: span.last) + 1
        guard shared > 0, shared * 2 >= all else { return nil }
        return shared
    }

    /// 一冊の最初と最後の日（撮った土地の暦の日を、UTC の暦の日に置いたもの）
    private static func bookDays(_ book: TripBookshelf.Book) -> (first: Date, last: Date)? {
        switch book.source {
        case .posted(let trip):
            return (trip.start, max(trip.start, trip.end))
        case .device(let trip):
            guard let first = TripPlanText.date(fromYMD: TripPlanText.ymd(pickedIn: trip.timeZone, trip.start)),
                  let last = TripPlanText.date(fromYMD: TripPlanText.ymd(pickedIn: trip.timeZone, trip.end)) else { return nil }
            return (first, max(first, last))
        case .plan:
            return nil
        }
    }

    /// 点線の背「旅を計画する」を出すか。写真の本が0か1冊で、これからのプランも無いときだけ。
    /// **旅行プランをまだ読めていないあいだは出さない**（プランのある人に、一瞬「旅を計画する」を見せない）
    static func showsNewTrip(_ shelf: [TripBookshelf.Book], plansKnown: Bool) -> Bool {
        plansKnown && shelf.count <= 1 && shelf.allSatisfy { !$0.isPlan && $0.band == nil }
    }

    /// 押すと旅行プランの画面を開く（2026-12-30。前は、行きたい場所からここで直に作り始めていた）
    static var newTripTitle: String { L("旅を計画する", "Plan a trip") }

    // MARK: - 読み上げ

    /// 「これからの旅、石川、あと18日」「旅の途中、石川、2日目」
    static func spokenLabel(_ book: TripBookshelf.Book, band: Band) -> String {
        [band.spokenHead, book.spineText, band.heading].joined(separator: L("、", ", "))
    }

    /// 見開きの読み上げ（題、期間、日ごとの場所のすべて）
    static func spokenSpread(_ plan: Plan) -> String {
        ([plan.title, plan.period] + plan.rows.map { "\($0.label) \($0.text)" }).joined(separator: L("、", ", "))
    }

    // MARK: - 見開きの寸法（見本 `Bk2New`）

    static let pageWidth: Double = 172
    static let pageHeight: Double = 246
    static var spreadWidth: Double { pageWidth * 2 }
    static let frameHeight: Double = 78
    /// 左の頁に出す日の数（入らなければ画面の側で減らす）
    static let rowLimits = [3, 2, 1]
    /// 見開きと、上の見出し・下のボタンの間
    static let stageGap: Double = 24
    /// 見開きの上に要る高さ（見出しと1行）と、下に要る高さ（主ボタン 50、間 8、「棚に戻る」44）
    static let headingSpace: Double = 96
    static let buttonSpace: Double = 102
    /// 見開きを出している間の、棚の上の暗さ（下の棚の字と見出しが重なって見えない濃さ）
    static let dim = 0.96

    /// 狭い画面（拡大表示の 320pt）では、見開きを画面の幅に収める
    static func spreadScale(screen: Double) -> Double {
        min(1, max(0.5, (screen - 24) / spreadWidth))
    }

    /// 見開きの真ん中の高さ（見えている所の上から）。見出しとボタンの分を空ける
    static func stageCenter(visibleHeight: Double) -> Double {
        let half = pageHeight / 2
        let lower = half + stageGap + headingSpace
        let upper = visibleHeight - half - stageGap - buttonSpace - stageGap
        return min(max(visibleHeight * TripBookMotion.stageCenterRatio, lower), max(lower, upper))
    }

    // MARK: - 白い布

    static let clothColor: UInt32 = 0xECE6DA
    static let clothInk: UInt32 = 0x2A2723
    static let bandColors: [(location: Double, color: UInt32)] = [(0, 0x0C0B0A), (0.22, 0x2B2823), (0.30, 0x3A362F),
                                                                  (0.40, 0x26231F), (0.82, 0x1B1916), (1, 0x0B0A09)]
    /// 布の地合いの小さな絵（画素・2 倍の絵で 32pt）と、糸の影のいちばん濃い所
    static let clothTile = 64
    static let clothShade = 0.13

    /// 布目の1画素の影の濃さ（0〜1）。縦糸と横糸の織りに、糸ごとの太さのむらを足す。縦横とも絵の一辺でつながる
    static func cloth(x: Int, y: Int) -> Double {
        let n = clothTile
        let px = ((x % n) + n) % n, py = ((y % n) + n) % n
        func noise(_ a: Int, _ b: Int) -> Double {
            let h = (UInt32(a) &* 374_761_393 &+ UInt32(b) &* 668_265_263) &* 1_274_126_177
            return Double((h >> 16) & 0xFF) / 255
        }
        let weave = (px + py) % 2 == 0 ? 0.35 : 0
        return min(1, weave + noise(px, py) * 0.4 + noise(px, 97) * 0.15 + noise(131, py) * 0.1)
    }
}
