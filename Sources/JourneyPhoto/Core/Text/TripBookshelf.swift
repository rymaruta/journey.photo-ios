import Foundation

/// 旅の記録の本棚（札 #714・2026-11-23 owner 決定・案の頁「旅の道具の入口」）。
///
/// 投稿した旅（`TripBook.Trip`）と端末の旅（`LibraryTrip`）を**1つの棚**に、年ごとの段で背表紙として並べる。
/// 画面の部品は `TripBookshelfView`。ここには数と決まりだけを置く（Linux のテストで見張る・`TripBookshelfTests`）。
///
/// - 段は年ごと（新しい年が上）。段の中は新しい旅が左
/// - 背表紙の厚さは写真の枚数（40〜54pt）、高さは日数（200〜220pt）。押せる幅は背の幅＋間（44pt 以上）
/// - 背の題は旅でいちばん多い県の短い名（「新潟」「北海道」）、海外なら国名（「スペイン」）。取れなければ旅の題
/// - 端末の中だけの旅は iPhone の印、自分だけの旅は鍵の印（色だけで言わない）
/// - 2026-12-08 owner 承認（案の頁「旅の本棚の写真集」）: 背いっぱいに旅の代表の写真を切り出した**写真集の棚**。
///   数と決まりは下の「写真集の背」「壁と棚板」「押さえる・開く」
/// - 2026-12-10 owner「推奨でお願い」（案の頁「旅の本棚の写真集」の「背表紙の字 案A」「棚の木 ウォルナット」）:
///   背の字は県名も月も白の明朝の縦書き（月は漢数字）。棚はウォルナットの木（上と左右の枠・奥の板・棚板に木目）
/// - 2026-12-23 owner 承認: 自分の棚には、これからの旅行プランも白い布の背で並べる（決まりは `TripPlanShelf`。写真の背は変えない）
enum TripBookshelf {

    /// 棚の座標の名前（`TripBookshelfView`）。寸法を測る閉包（@Sendable）からも読むので、総称の画面の外に置く（2026-11-25 Swift 6）
    static let coordinateSpace = "trips.bookshelf"

    /// 棚の1冊
    struct Book: Identifiable, Hashable {
        enum Source {
            case posted(TripBook.Trip)
            case device(LibraryTrip)
            /// これからの旅行プラン（白い本・`TripPlanShelf`）
            case plan(TripPlanShelf.Plan)
        }

        let source: Source
        /// 背と読み上げの題（場所の名前。無ければ期間）
        let title: String
        let start: Date
        let photoCount: Int
        let days: Int
        /// 自分だけの一冊（非公開の写真が入っている）
        let isPrivate: Bool
        /// 年と月（撮った土地の暦）
        let year: Int
        let month: Int
        /// 写真の無い旅の背の色（撮った月の伝統色・`monthColor(month:)`）
        let monthColor: UInt32
        /// 期間（見開きの右の頁・「2026.09.12 — 09.14」。一冊の頁の頭と同じ値）
        var period: String = ""
        /// 端末の旅の地名（開いた一冊に渡す・`DeviceTripBookView`）。投稿した旅は nil
        var name: String? = nil
        /// 旅でいちばん多い県の短い名（「新潟」「北海道」・`spinePrefecture`）。取れなければ nil
        var prefecture: String? = nil
        /// 県が取れない海外の旅の国の短い名（「スペイン」・`spineCountry`）。取れなければ nil
        var country: String? = nil
        /// 背の下の黒い帯（「あと18日」「2日目」）。白い本と、旅の途中にできた一冊だけ
        var band: TripPlanShelf.Band? = nil
        /// 帯の旅行プラン
        var planId: String? = nil

        /// 背に縦に並べる字。県が取れればその短い名、海外なら国名、どちらも取れなければ旅の題。
        /// 2026-11-24 owner「何県かわからないの悲しい」（1.2.0 の実機: 背の題が「新︙」「兼︙」で1〜2字しか出なかった）。
        /// 題の全部は開いた一冊と読み上げ（`spokenLabel`）に残す
        var spineText: String { prefecture ?? country ?? title }

        var isDevice: Bool {
            if case .device = source { return true }
            return false
        }

        /// 白い本（まだ写真の一冊になっていない旅行プラン）
        var plan: TripPlanShelf.Plan? {
            if case .plan(let plan) = source { return plan }
            return nil
        }

        var isPlan: Bool { plan != nil }

        /// 背の厚さ
        var spineWidth: Double { isPlan ? TripPlanShelf.spineWidth : TripBookshelf.spineWidth(photos: photoCount) }
        /// 押せる幅（背の厚さ＋間）
        var hitWidth: Double { spineWidth + TripBookshelf.spineGap }

        /// 背に並べる題の字（帯のある背は、帯に重ならない数まで）
        var spineLetters: [String] {
            TripBookshelf.spineTitle(spineText, maxCharacters: band == nil ? TripBookshelf.spineTitleLimit : TripPlanShelf.titleLimit)
        }

        /// 背と表紙の写真（サーバーに載せたもの）。端末の旅は nil
        var postedCover: Photo? {
            switch source {
            case .posted(let trip): return trip.cover
            case .plan(let plan): return plan.photos.first
            case .device: return nil
            }
        }

        /// 背の上の印の数（端末の旅の iPhone、自分だけの鍵。端末の旅は自分だけの印を持たないので 1 まで）
        var markCount: Int { (isDevice ? 1 : 0) + (isPrivate ? 1 : 0) }

        var id: String {
            switch source {
            case .posted(let trip): return "posted-\(trip.id)"
            case .device(let trip): return "device-\(trip.id)"
            case .plan(let plan): return "plan-\(plan.planId)"
            }
        }

        /// 写真の一冊は番号で見分ける。白い本は中身（日付・場所・写真）が変わっても番号が同じなので、帯と中身も比べる
        static func == (a: Book, b: Book) -> Bool { a.id == b.id && a.band == b.band && a.plan == b.plan }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
    }

    /// 年の段
    struct Shelf: Identifiable, Equatable {
        let year: Int
        let books: [Book]
        var id: Int { year }
    }

    // MARK: - 寸法（案の頁「旅の本棚の写真集」の「詳しく」・2026-12-08 owner 承認）
    //
    // 前（布装・2026-12-04）は厚さ 30〜44・上に 34pt の窓・明朝 15pt の題だった。写真集の背は、背いっぱいに代表の写真を
    // 切り出すので一回り厚く（40〜54）、押せる幅（背の幅＋間 4）がいちばん薄い背でも 44pt になる。高さは前と同じ日数で 200〜220。
    // 傾けない（写真集らしくまっすぐ）。題は 6 字まで（印が付いた、いちばん低い背でも入る・`testSpineTitleFitsEveryHeight`）

    /// 背の厚さ: 写真 0 枚で 40、60 枚以上で 54
    static let spineMinWidth: Double = 40
    static let spineMaxWidth: Double = 54
    static let spineWidthPhotos = 60
    /// 背の高さ: 1日で 200、5日以上で 220（195 + 日数 × 5）
    static let spineBaseHeight: Double = 195
    static let spineHeightPerDay: Double = 5
    static let spineMaxDays = 5
    /// 背どうしの間（押せる幅に入れる。間の半分ずつを両側に）と、段どうしの間
    static let spineGap: Double = 4
    static let rowGap: Double = 14
    /// 押せる幅は**背の幅＋間**（隣の背との真ん中で区切る・2026-11-23 確かめ役の指摘）。いちばん薄い背で 44pt。
    /// 押せる高さは背の高さ（200pt 以上）
    static func hitWidth(photos: Int) -> Double { spineWidth(photos: photos) + spineGap }

    static func spineWidth(photos: Int) -> Double {
        let n = Double(min(max(photos, 0), spineWidthPhotos))
        return (spineMinWidth + (n / Double(spineWidthPhotos) * (spineMaxWidth - spineMinWidth))).rounded()
    }

    static func spineHeight(days: Int) -> Double {
        spineBaseHeight + Double(min(max(days, 1), spineMaxDays)) * spineHeightPerDay
    }

    /// 背の題（県名）: 白の明朝（Shippori Mincho B1 Bold）15pt、字の間 0.3 字（2026-12-10 owner・案A）。
    /// 細い明朝は写真の上で横の線が消えやすいので、同梱の Bold を使う。表紙と中の頁と同じ書体で、背から開いた一冊まで明朝1つにそろう。
    /// 同梱の明朝（JIS 第1水準まで）に無い字を含む題は、語ぜんぶを端末の明朝にする（`JPFont.fixedMincho(_:for:)`）
    static let titleFontName = JPFont.displayName
    static let titleSize: Double = 15
    static let titleTracking: Double = 0.3
    /// 1字の箱の高さ（字の大きさ）と、次の字までの間（字の間 0.3 字）
    static var titleSpacing: Double { titleSize * titleTracking }
    /// 背の題に入れる字の数の上限（長い名前は 5 字と縦の「︙」）
    static let spineTitleLimit = 6
    /// 題の上の余白。印（iPhone・鍵）が付く背は、印を上に置き、その下から題
    static let titleTop: Double = 20
    static let markTop: Double = 8
    static let markSize: Double = 12
    static let markGap: Double = 5
    /// 月: 明朝 12pt の漢数字を縦に（「十一月」）、字の間 0.12 字、背の下から 12pt（2026-12-10 owner・案A）。
    /// 上の細い線は置かない（漢数字の「一」と見分けにくい）。英語の表示は数字だけ（SF の等幅の数字 13pt・1行 15pt）
    static let monthSize: Double = 12
    static let monthTracking: Double = 0.12
    static var monthSpacing: Double { monthSize * monthTracking }
    static let monthDigitSize: Double = 13
    static let monthDigitLine: Double = 15
    static let monthBottom: Double = 12

    /// 漢数字（1〜99）。「十」「十一」「二十」の形（位取りの「一〇」にしない）
    static func kanjiNumber(_ value: Int) -> String {
        let digits = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        let n = min(max(value, 0), 99)
        guard n > 0 else { return "〇" }
        let tens = n / 10, ones = n % 10
        return (tens == 0 ? "" : (tens == 1 ? "" : digits[tens]) + "十") + digits[ones]
    }

    /// 背の月（縦に1字ずつ）。日本語は漢数字と「月」（「十一月」→「十」「一」「月」）、英語は数字だけの1つ（「11」）。
    /// 範囲の外の月は 12 で回す（`monthColor(month:)` と同じ）
    static func monthLetters(_ month: Int, language: String = Locale.preferredAppLanguage) -> [String] {
        let m = ((month - 1) % 12 + 12) % 12 + 1
        return language == "en" ? ["\(m)"] : (kanjiNumber(m) + "月").map(String.init)
    }

    /// 月の塊の高さ（字の箱と間と下の余白）。日本語は字の数で変わる（「八月」2字・「十一月」3字）
    static func monthBlock(month: Int, language: String = Locale.preferredAppLanguage) -> Double {
        guard language != "en" else { return monthDigitLine + monthBottom }
        let letters = monthLetters(month, language: language)
        return Double(letters.count) * monthSize + Double(max(0, letters.count - 1)) * monthSpacing + monthBottom
    }

    /// いちばん高い月の塊（日本語の3字「十一月」「十二月」）。題が月に重ならないかを見る試験で使う
    static var monthBlockMax: Double { (1...12).map { monthBlock(month: $0) }.max() ?? 0 }

    /// 題の上端（背の上から）。印が付けば印の下から
    static func titleOrigin(marks: Int) -> Double {
        marks > 0 ? markTop + Double(marks) * markSize + Double(marks - 1) * markGap + markGap : titleTop
    }

    /// 題の下端（背の上から）。字の数ぶんの箱と間
    static func titleEnd(characters: Int, marks: Int) -> Double {
        guard characters > 0 else { return titleOrigin(marks: marks) }
        return titleOrigin(marks: marks) + Double(characters) * titleSize + Double(characters - 1) * titleSpacing
    }

    /// 背に縦に並べる題の字。収まらない分は「…」の縦の形（︙）で切る。縦書きで横を向く字は縦の形にする（`spineGlyph`）
    static func spineTitle(_ title: String, maxCharacters: Int = spineTitleLimit) -> [String] {
        let chars = title.trimmingCharacters(in: .whitespaces).map(String.init)
        guard maxCharacters > 0 else { return [] }
        guard chars.count > maxCharacters else { return chars }
        return Array(chars.prefix(max(0, maxCharacters - 1))) + ["︙"]
    }

    /// 書体が足りるかを確かめる字（背に出す字から、縦書きの字形と切った印の「︙」を除いた元の字）。
    /// 同梱の明朝は縦書きの字形（︙ ︵ ︶ ﹁ ﹂ ︑ ︒ など）を持たないので、それで確かめると、長い題や括弧・読点を含む題だけ
    /// 語ぜんぶが端末の明朝に落ち、段の中で書体が割れる（2026-12-10 確かめ役の指摘）。縦の字形は SwiftUI の1字ずつの補いに任せる
    static func fontProbe(_ letters: [String]) -> String {
        letters.map { letter in
            String(String.UnicodeScalarView(letter.unicodeScalars.filter { !isVerticalForm($0) }))
        }.joined()
    }

    /// 縦書きの字形（Vertical Forms U+FE10〜FE19、CJK Compatibility Forms U+FE30〜FE4F）
    static func isVerticalForm(_ scalar: Unicode.Scalar) -> Bool {
        (0xFE10...0xFE19).contains(scalar.value) || (0xFE30...0xFE4F).contains(scalar.value)
    }

    /// 縦書きの1字。縦の形が字に在れば置き換え、無い字（長音の「ー」・波の「〜」・ダッシュ）は 90° 回して縦向きに描く
    static func spineGlyph(_ char: String) -> (text: String, rotated: Bool) {
        let vertical: [String: String] = ["…": "︙", "‥": "︰", "（": "︵", "）": "︶", "(": "︵", ")": "︶",
                                          "「": "﹁", "」": "﹂", "『": "﹃", "』": "﹄", "【": "︻", "】": "︼",
                                          "、": "︑", "。": "︒", "，": "︐", "：": "︓"]
        if let form = vertical[char] { return (form, false) }
        let turned: Set<String> = ["ー", "－", "-", "—", "―", "〜", "～", "~", "＝", "→", "←"]
        return (char, turned.contains(char))
    }

    // MARK: - 背の県

    /// 背の県を引く手がかり。県は写真の撮影地の文字、なければ座標からいちばん近い市区町村の役所の県
    /// （同梱の表 `MunicipalOffices.bundled`・ネットには問い合わせない）。読み方は行った県マップと同じ `PrefectureResolver`
    static let spineResolver = PrefectureResolver(
        spotPrefectures: [:],
        anchors: MunicipalOffices.bundled.map { PrefectureResolver.Anchor(coords: $0.coords, prefecture: $0.prefecture) })

    /// 旅でいちばん多い県の短い名（「新潟県」→「新潟」、「北海道」はそのまま・`PrefectureResolver.shortName`）。
    /// 県と重みを旅の順に渡す。数が同じなら先に出た県。1つも無ければ nil（背は旅の題に戻る）
    static func spinePrefecture(_ weighted: [(prefecture: String?, weight: Int)]) -> String? {
        var totals: [String: Int] = [:]
        var order: [String] = []
        for item in weighted {
            guard let name = item.prefecture, !name.isEmpty, item.weight > 0 else { continue }
            if totals[name] == nil { order.append(name) }
            totals[name, default: 0] += item.weight
        }
        var best: String?
        for name in order where best == nil || totals[name, default: 0] > totals[best!, default: 0] {
            best = name
        }
        return best.map(PrefectureResolver.shortName)
    }

    /// 海外の旅の国（「スペイン」「フランス」）。撮影地・地名の文字に書かれた国名だけを読む（`VisitedCountries.country(in:)`・
    /// 本番の撮影地は「Barcelona (Catalonia, Spain)」の形で国を持つ）。座標から国は引かない（引く表をアプリに持たず、
    /// 地図に問い合わせると通信が要る）。日本は国名にしない（県が取れない国内の旅は題のまま）。多い方、同じ数なら先に出た国
    static func spineCountry(_ texts: [String?]) -> String? {
        var totals: [String: Int] = [:]
        var order: [String] = []
        // 同じ撮影地の文字は1度だけ調べる（旅の写真は同じ撮影地が続く・2026-12-09 本棚が出た直後の主の糸の塞がり）
        var known: [String: String?] = [:]
        for text in texts {
            guard let text else { continue }
            let found: String?
            if let kept = known[text] {
                found = kept
            } else {
                found = VisitedCountries.country(in: text)
                known[text] = .some(found)
            }
            guard let name = found, name != "日本" else { continue }
            if totals[name] == nil { order.append(name) }
            totals[name, default: 0] += 1
        }
        var best: String?
        for name in order where best == nil || totals[name, default: 0] > totals[best!, default: 0] {
            best = name
        }
        return best
    }

    /// 投稿した旅の県: 写真1枚ずつの県（撮影地の文字 → 座標・`PrefectureResolver.prefecture(of:)`）で多い方
    static func spinePrefecture(of trip: TripBook.Trip, resolver: PrefectureResolver) -> String? {
        spinePrefecture(resolver.prefectures(of: trip.photos).map { ($0, 1) })
    }

    /// 端末の旅の県: 日ごとの代表点の県を、その日の写真の枚数で重みづけて多い方（写真1枚ずつ引くと重い）。
    /// 代表点が無ければ旅の代表点、それも引けなければ地名の文字（市区町村、無ければ都道府県・`PhotoLibrary.place`）
    static func spinePrefecture(of trip: LibraryTrip, name: String?, resolver: PrefectureResolver) -> String? {
        var weighted: [(prefecture: String?, weight: Int)] = trip.days.compactMap { day in
            day.center.map { (resolver.nearestPrefecture(to: $0), max(1, day.shots.count)) }
        }
        if let center = trip.center { weighted.append((resolver.nearestPrefecture(to: center), 1)) }
        if let found = spinePrefecture(weighted) { return found }
        return spinePrefecture([(PrefectureResolver.prefecture(inText: name), 1)])
    }

    /// 読み上げ（「旅、金沢、2026年9月、24枚、端末の中だけ、自分だけ」）
    static func spokenLabel(_ book: Book) -> String {
        if book.isPlan, let band = book.band { return TripPlanShelf.spokenLabel(book, band: band) }
        var parts = [L("旅、\(book.title)", "Trip, \(book.title)"),
                     L("\(book.year)年\(book.month)月", "\(monthName(book.month)) \(book.year)"),
                     L("\(book.photoCount)枚", book.photoCount == 1 ? "1 photo" : "\(book.photoCount) photos")]
        if book.isDevice { parts.append(L("端末の中だけ", "On this iPhone only")) }
        if book.isPrivate { parts.append(L("自分だけ", "Only you")) }
        if let band = book.band { parts.append(contentsOf: [band.spokenHead, band.heading]) }
        return parts.joined(separator: L("、", ", "))
    }

    private static func monthName(_ month: Int) -> String {
        let names = ["January", "February", "March", "April", "May", "June", "July",
                     "August", "September", "October", "November", "December"]
        return names.indices.contains(month - 1) ? names[month - 1] : "\(month)"
    }

    // MARK: - 並べる

    /// 投稿した旅と端末の旅を、年の段に分ける。新しい年が上、段の中は新しい旅が先
    static func shelves(_ books: [Book]) -> [Shelf] {
        let byYear = Dictionary(grouping: books, by: \.year)
        return byYear.keys.sorted(by: >).map { year in
            Shelf(year: year, books: byYear[year, default: []].sorted { a, b in
                a.start != b.start ? a.start > b.start : a.id < b.id
            })
        }
    }

    /// 段の中で、幅に入るだけ並べて折り返す（背の幅の並び → 行ごとの番号）
    static func rows(widths: [Double], available: Double, gap: Double = spineGap) -> [[Int]] {
        var rows: [[Int]] = []
        var current: [Int] = []
        var used = 0.0
        for (index, width) in widths.enumerated() {
            let need = current.isEmpty ? width : used + gap + width
            if !current.isEmpty, need > available {
                rows.append(current)
                current = [index]
                used = width
            } else {
                current.append(index)
                used = need
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    /// 本棚の1行（年の見出しか、背を並べた1段）。**年をまたいで1つの並びにする**（2026-12-09 判断・Mac run 2222）。
    /// 前は年ごとに `LazyVStack` を分けていて、1年が1段しかない棚では後回しにできる段が無く、画面の外の背まで組んでいた
    struct ShelfLine: Identifiable {
        enum Kind {
            case header(count: Int)
            /// 段の背。`lastInYear` はその年の最後の段（下の余白を年の間の広さにする）
            case row(books: [Book], lastInYear: Bool)
        }

        let year: Int
        let index: Int
        let kind: Kind
        /// 本の無い年（白い本だけの年）の見出しの右の言葉（「これから」「旅の途中」）
        var upcoming: TripPlanShelf.Upcoming? = nil
        var id: String { "\(year)-\(index)" }
    }

    /// 年の段を、見出しと段の1つの並びにする（`rowWidth` に入るだけ並べて折り返す）
    static func lines(_ shelves: [Shelf], rowWidth: Double) -> [ShelfLine] {
        var lines: [ShelfLine] = []
        for shelf in shelves {
            lines.append(ShelfLine(year: shelf.year, index: 0, kind: .header(count: shelf.books.filter { !$0.isPlan }.count),
                                   upcoming: TripPlanShelf.upcoming(in: shelf.books)))
            let rows = rows(widths: shelf.books.map(\.hitWidth), available: rowWidth, gap: 0)
            for (number, row) in rows.enumerated() {
                lines.append(ShelfLine(year: shelf.year, index: number + 1,
                                       kind: .row(books: row.map { shelf.books[$0] }, lastInYear: number == rows.count - 1)))
            }
        }
        return lines
    }

    // MARK: - 本にする

    /// 端末の旅を棚に出すか（**判断はここ1か所**・2026-11-23 確かめ役の指摘）。
    ///
    /// 同じ旅を2冊にしない: 投稿した写真がある端末の旅は、投稿した旅として棚に並ぶ。
    /// #710（投稿の後押し）で、一部だけ投稿した旅も端末の旅として残りの写真で届く（`LibraryTrip.postedCount`）ので、
    /// **1枚でも投稿した旅は端末の背表紙にしない**（2026-11-23 判断・1.2.0 の統合で #714 の注記どおりに入れた。
    /// `TripBookshelfTests.testDeviceTripShelfGateIsOnePlace`）
    static func showsOnShelf(_ trip: LibraryTrip) -> Bool {
        trip.postedCount == 0
    }


    static func book(_ trip: TripBook.Trip) -> Book { book(trip, resolver: spineResolver) }

    static func book(_ trip: TripBook.Trip, resolver: PrefectureResolver) -> Book {
        let parts = TripBook.utcCalendar.dateComponents([.year, .month], from: trip.start)
        return Book(source: .posted(trip), title: TripBook.title(of: trip), start: trip.start,
                    photoCount: trip.photos.count, days: trip.days, isPrivate: trip.isPrivate,
                    year: parts.year ?? 0, month: parts.month ?? 1,
                    monthColor: monthColor(month: parts.month ?? 1),
                    period: TripBook.dateRange(from: trip.start, to: trip.end),
                    prefecture: spinePrefecture(of: trip, resolver: resolver),
                    country: spineCountry(trip.photos.map(\.location) + [trip.place]))
    }

    static func book(_ trip: LibraryTrip, name: String?) -> Book { book(trip, name: name, resolver: spineResolver) }

    static func book(_ trip: LibraryTrip, name: String?, resolver: PrefectureResolver) -> Book {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = trip.timeZone
        let parts = calendar.dateComponents([.year, .month], from: trip.start)
        return Book(source: .device(trip), title: DeviceTrips.title(of: trip, name: name), start: trip.start,
                    photoCount: trip.shots.count, days: LibraryTrips.calendarDays(trip), isPrivate: false,
                    year: parts.year ?? 0, month: parts.month ?? 1,
                    monthColor: monthColor(month: parts.month ?? 1), period: LibraryTrips.periodText(trip), name: name,
                    prefecture: spinePrefecture(of: trip, name: name, resolver: resolver),
                    country: spineCountry([name]))
    }

    // MARK: - 一冊の控え

    /// 背表紙の見た目を決める値（`BookSpine` はこれが変わったときだけ描き直す・2026-11-24 判断）
    struct SpineLook: Equatable {
        let id: String
        let text: String
        let photoCount: Int
        let days: Int
        let isDevice: Bool
        let isPrivate: Bool
        let month: Int
        let monthColor: UInt32
        let band: TripPlanShelf.Band?
        /// 背の写真（投稿した旅は表紙の絵の URL と切り抜きの中心、端末の旅は写真の id）
        let coverURL: URL?
        let coverFocal: Photo.FocalPoint?
        let coverId: String?

        init(_ book: Book) {
            id = book.id
            text = book.spineText
            photoCount = book.photoCount
            days = book.days
            isDevice = book.isDevice
            isPrivate = book.isPrivate
            month = book.month
            monthColor = book.monthColor
            band = book.band
            switch book.source {
            case .posted, .plan:
                coverURL = book.postedCover?.gridImageURL
                coverFocal = book.postedCover?.focalPoint
                coverId = book.postedCover?.id
            case .device(let trip):
                coverURL = nil
                coverFocal = nil
                coverId = trip.cover?.id
            }
        }
    }

    /// 棚の一冊の控え（2026-11-24 判断・owner「本を開く・閉じる動きが重い」TestFlight 1.2.1）。
    ///
    /// **背の県（`spinePrefecture`）は旅が変わったときだけ引く。** 写真1枚ずつ撮影地の文字を読み、座標から約1,900の役所の点で
    /// いちばん近い県を探すので、冊数・枚数が増えるほど重い。棚の `body` で毎回引いていたので、一冊を開く・閉じるたびに
    /// マイページが描き直されると（`onDisappear`・`onAppear` で状態を書く）、動きの最中にすべての旅の県を引き直していた。
    /// 同じ旅（`==`）・同じ地名なら前に作った一冊をそのまま返す。棚に無くなった旅は控えから落とす
    ///
    /// 2026-12-10 判断（札 #857）: 棚はこれを**主の糸の外**で呼ぶ（`TripShelfList.makeBooks`）。本棚が出た直後に、一冊を作る
    /// （県を引く）のに主の糸が 126〜168ms 塞がっていた（Mac run 2242・2243 の `books`）。控えは鍵で守る。
    /// 役所の点の表（`spineResolver`・同梱の JSON を読む）も、作るときに初めて触る（画面を作るとき＝主の糸で読まない）
    final class BookMemo: @unchecked Sendable {
        /// nil なら役所の点の表（`TripBookshelf.spineResolver`）。作るときに初めて読む
        private let resolver: PrefectureResolver?
        private let lock = NSLock()
        private var posted: [String: (trip: TripBook.Trip, book: Book)] = [:]
        private var device: [String: (trip: LibraryTrip, name: String?, book: Book)] = [:]
        private var built = 0
        /// 控えの世代（`clear` のたびに上がる）
        private var generation = 0
        /// 控えを写した回の番号（写すたびに上がる）と、いまの控えを書いた回の番号
        private var lastSnapshot = 0
        private var lastCommit = 0
        /// 一冊を作り直した回数（試験）
        var builtCount: Int { lock.withLock { built } }

        init(resolver: PrefectureResolver? = nil) {
            self.resolver = resolver
        }

        /// 自分の棚（マイページ）の控え。マイページが写真を読み終えたら、主の糸の外で先に作っておく
        /// （`MyPageTripsShelf.prewarm`・札 #857）。棚を開いたときは控えから出すだけ
        static let mine = BookMemo()

        /// 全部の一冊が控えにあれば、それを返す（作らない・控えも変えない）。1冊でも無ければ nil。
        /// 画面（主の糸）から呼ぶので待たない: ほかの糸が控えを書いている最中なら nil（棚は前の棚か骨組みのまま）
        func cachedBooks(posted trips: [TripBook.Trip], device deviceTrips: [LibraryTrip], names: [String: String]) -> [Book]? {
            guard lock.try() else { return nil }
            defer { lock.unlock() }
            return {
                var made: [Book] = []
                made.reserveCapacity(trips.count + deviceTrips.count)
                for trip in trips {
                    guard let kept = posted[trip.id], kept.trip == trip else { return nil }
                    made.append(kept.book)
                }
                for trip in deviceTrips {
                    guard let kept = device[trip.id], kept.trip == trip, kept.name == names[trip.id] else { return nil }
                    made.append(kept.book)
                }
                return made
            }()
        }

        /// 控えを空にする（ログアウト・次の人に前の人の旅を残さない）
        func clear() {
            lock.withLock {
                posted = [:]
                device = [:]
                generation += 1
            }
        }

        /// 投稿した旅 → 端末の旅の順の一冊（`TripShelfList` の並び）。どの糸から呼んでもよい。
        /// 鍵を持つのは控えを写すときと書き戻すときだけ（作っている間は持たない・`cachedBooks` を待たせない）
        func books(posted trips: [TripBook.Trip], device deviceTrips: [LibraryTrip], names: [String: String]) -> [Book] {
            let start = snapshot()
            let made = build(posted: trips, device: deviceTrips, names: names, from: start)
            commit(made, over: start)
            return made.books
        }

        /// 写した控え。`generation` は写したときの世代（`clear` のたびに上がる）、`order` は写した順の番号
        struct Snapshot {
            let generation: Int
            let order: Int
            let posted: [String: (trip: TripBook.Trip, book: Book)]
            let device: [String: (trip: LibraryTrip, name: String?, book: Book)]
        }

        /// 作った一冊と、書き戻す控え
        struct Made {
            let books: [Book]
            let posted: [String: (trip: TripBook.Trip, book: Book)]
            let device: [String: (trip: LibraryTrip, name: String?, book: Book)]
            let built: Int
        }

        func snapshot() -> Snapshot {
            lock.withLock {
                lastSnapshot += 1
                return Snapshot(generation: generation, order: lastSnapshot, posted: posted, device: device)
            }
        }

        /// 写した控えを使って一冊を作る（鍵は持たない）
        func build(posted trips: [TripBook.Trip], device deviceTrips: [LibraryTrip], names: [String: String],
                   from start: Snapshot) -> Made {
            let resolver = self.resolver ?? TripBookshelf.spineResolver
            var built = 0
            var nextPosted: [String: (trip: TripBook.Trip, book: Book)] = [:]
            var nextDevice: [String: (trip: LibraryTrip, name: String?, book: Book)] = [:]
            var made: [Book] = []
            made.reserveCapacity(trips.count + deviceTrips.count)
            for trip in trips {
                let book: Book
                if let kept = start.posted[trip.id], kept.trip == trip {
                    book = kept.book
                } else {
                    book = TripBookshelf.book(trip, resolver: resolver)
                    built += 1
                }
                nextPosted[trip.id] = (trip, book)
                made.append(book)
            }
            for trip in deviceTrips {
                let name = names[trip.id]
                let book: Book
                if let kept = start.device[trip.id], kept.trip == trip, kept.name == name {
                    book = kept.book
                } else {
                    book = TripBookshelf.book(trip, name: name, resolver: resolver)
                    built += 1
                }
                nextDevice[trip.id] = (trip, name, book)
                made.append(book)
            }
            return Made(books: made, posted: nextPosted, device: nextDevice, built: built)
        }

        /// 作った控えを書き戻す。写したあとに `clear`（ログアウト）があった回は書かない
        /// （前の人の一冊を、空にした控えへ戻さない・確かめ役の指摘 2026-12-11）。書いたら true
        ///
        /// 2026-12-25 判断（札 #857）: あとから写した回が先に書いていたら、古い回は書かない。取り消した回も外の糸では最後まで走るので、
        /// 遅れて終わると新しい一冊を控えから落とし、棚を開き直したときに骨組みへ戻って県を引き直していた
        @discardableResult
        func commit(_ made: Made, over start: Snapshot) -> Bool {
            lock.withLock {
                guard generation == start.generation, start.order > lastCommit else { return false }
                lastCommit = start.order
                posted = made.posted
                device = made.device
                built += made.built
                return true
            }
        }
    }

    // MARK: - 背の絵の現れ方

    /// 背の描き置きの層（札 #857・2026-12-10）。絵が無ければ無地の背だけ、絵が現れている間は無地の上に絵の背を重ね、
    /// 現れ終えたら絵の背だけ。**止まっているときは、いつも1冊1枚**（描き置きを増やさない）
    static func spineLayers(hasArt: Bool, arriving: Bool) -> (plain: Bool, art: Bool) {
        guard hasArt else { return (plain: true, art: false) }
        return (plain: arriving, art: true)
    }

    // MARK: - 背の地の色

    /// 写真の無い旅の背の色。撮った月（撮った土地の暦）の日本の伝統色を1か月に1色（1月が先頭）。
    ///
    /// 2026-11-24 owner「Bにして」（案の頁「旅の本棚の色」の案B）。前の決め方（写真の代表色を暗くする）では、
    /// 灰の写真が多いと棚が灰とオリーブばかりになった（TestFlight 1.2.1 の実機「色寂しい」）。
    /// 投稿した旅も端末の中だけの旅も、同じ表から引く。
    ///
    /// 色の名と値（名は NIPPON COLORS の伝統色。白い県名が読めない明るい色は、色みを保って暗くした後の値）:
    /// 1月 鉄紺 #261E47、2月 葡萄 #6D2E5B、3月 蘇芳 #8E354A、4月 桜鼠 #71605E（元 #B19693 を暗く）、
    /// 5月 常磐 #187438（元 #1B813E）、6月 青碧 #20706E（元 #268785）、7月 藍 #0D5661、8月 瑠璃 #005CAF、
    /// 9月 菜種油 #736327（元 #A28C37）、10月 柿 #9C4F31（元 #ED784A）、11月 韓紅 #D0104C、12月 江戸紫 #77428D。
    ///
    /// 2026-11-24 判断（9〜11月の選び直し）: 案Bのままだと 9月 弁柄・10月 柿・11月 栗梅が、暗くすると
    /// ほぼ同じ赤茶になる（OKLab の差 0.005〜0.039。10月 柿 #9C4F31 と 9月 弁柄 #9A5034 はほぼ同じ色）。
    /// 9月を実りの黄みの菜種油、11月を紅葉の赤の韓紅に替え、10月の柿（橙の茶）を間に置いた。
    /// これで隣り合う月どうしと 9〜11月のどの組も OKLab の差が 0.08 以上になる（いちばん近いのは 2月と3月の 0.081）。
    /// 描くときは `plainColor` で彩度を落として深くする（2026-12-04 判断）。白い県名とのコントラストは、
    /// 無地のいちばん明るい所（左上の淡い光 `plainShine`）でも、字の下の影の帯 `plainScrim` を重ねて 4.5:1 以上。
    /// `TripBookshelfTests.testMonthColorIsTheTraditionalColor` ほか
    static let monthColors: [UInt32] = [0x261E47, 0x6D2E5B, 0x8E354A, 0x71605E, 0x187438, 0x20706E,
                                   0x0D5661, 0x005CAF, 0x736327, 0x9C4F31, 0xD0104C, 0x77428D]

    /// 背の地の色。撮った月（1〜12）の伝統色。範囲の外の月は 12 で回す
    static func monthColor(month: Int) -> UInt32 {
        let index = ((month - 1) % monthColors.count + monthColors.count) % monthColors.count
        return monthColors[index]
    }

    /// 無地の色。月の色を、同じ明るさの灰へ `plainDesaturation` だけ寄せてから `plainDepth` を掛ける（彩度を落として深く）
    static let plainDesaturation = 0.15
    static let plainDepth = 0.88

    static func plainColor(_ monthColor: UInt32) -> UInt32 {
        let r = Double(monthColor >> 16 & 0xFF), g = Double(monthColor >> 8 & 0xFF), b = Double(monthColor & 0xFF)
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
        func channel(_ v: Double) -> UInt32 {
            UInt32(min(255, max(0, ((v + (gray - v) * plainDesaturation) * plainDepth).rounded())))
        }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }

    // MARK: - 写真集の背（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）
    //
    // 背いっぱいに旅の代表の写真を切り出し、主役を背の真ん中に寄せる。字の下に上と下の影の帯、つやは背の丸みに沿った光の筋1本と
    // 左右の陰、上下の端の反射。背と表紙の境の溝、本の頭の紙の厚み、角の丸み 2pt。真鍮は使わない（写真の上と木の上）。
    // **描くたびに測らない**: 表紙を読んだときに1回だけ、背の形に切って縮めた細い絵（`spineArtSize`）を作り、その絵の行ごとの
    // 明るさと主役の位置を測って控え（`LimitedMemo`）に置く。背が描くのは控えの細い絵だけ（大きな表紙は持たない）

    /// 背の写真の測った値（表紙ごとに1回だけ）
    struct SpineTone: Equatable, Sendable {
        /// 背の形に切った絵の、上から `toneRows` 行に分けた行ごとの平均の明るさ（0〜1）。字の載る所は題の長さで変わるので行のまま持つ
        let rows: [Double]
        /// 主役の横の位置（元の写真の幅に対する 0〜1）。表紙と見開きの切り出しにも使う
        let focusX: Double
        /// 背のいちばん上の色（本の頭の表紙の板の色）
        let edgeColor: UInt32
    }

    /// 明るさを持つ行の数（背の高さを 32 に分ける）
    static let toneRows = 32

    /// 背に描く細い絵の画素（いちばん厚く低い背 54×200 から、いちばん薄く高い背 40×220 まで覆える縦横比で、3 倍の画面の 54×220）。
    /// 1枚約 0.4MB。大きな表紙（`TripBookMotion.coverPixels`）は背には持たない
    static let spineArtSize = (width: 162, height: 660)
    static var spineArtBytes: Int { spineArtSize.width * spineArtSize.height * 4 }
    /// 控えの上限（冊数）。背の細い絵 60冊（約 26MB）・測った値 400冊・開くときの表紙 6冊・見開きの小さな写真 12枚
    static let spineArtLimit = 60
    static let toneLimit = 400
    static let coverLimit = 6
    static let thumbLimit = 12
    /// 同時に走らせる「表紙を読んで背の絵を作る」仕事の数（最初に全冊の通信と測りがいっぺんに走らない）
    static let spineLoadTurns = 2

    /// 字の下の影の帯の濃さ: 0.15 ＋ 0.55 × 写真の明るさ（夜 0.19、雪 0.65）。明るいほど濃く、暗い写真は薄く
    static func scrimOpacity(brightness: Double) -> Double {
        0.15 + 0.55 * min(1, max(0, brightness))
    }

    /// 写真の無い旅（無地）の影の帯の濃さ（明るさ 0 と同じ）
    static var plainScrim: Double { scrimOpacity(brightness: 0) }
    /// 無地の左上の淡い光（白の濃さ）
    static let plainShine = 0.10
    /// 下の帯は上より少し濃い（月の数字の下）
    static let bottomScrimExtra = 0.06
    /// 上の帯が題の下端から消えきるまでの長さ（背の高さに対する割合）
    static let topScrimFade = 0.08

    /// 題の下端（背の高さに対する割合）。上の影の帯はここまで濃さを保ち、明るさもここまでの行で測る
    static func titleEndFraction(_ book: Book) -> Double {
        let height = spineHeight(days: book.days)
        return min(1, titleEnd(characters: book.spineLetters.count, marks: book.markCount) / height)
    }

    /// 月の塊の上端（背の高さに対する割合）。下の影の帯と、明るさを測る下の行はここから
    static func monthTopFraction(_ book: Book) -> Double {
        let height = spineHeight(days: book.days)
        return max(0, (height - monthBlock(month: book.month)) / height)
    }

    /// 上の影の帯（上から: 濃さ a → 題の下端で a × 0.55 → そこから `topScrimFade` で 0）。4字以上の題が帯の外に出ない
    static func topScrim(_ a: Double, titleEnd: Double) -> [(location: Double, opacity: Double)] {
        let end = min(1, max(0, titleEnd))
        return [(0, a), (end, a * 0.55), (min(1, end + topScrimFade), 0)]
    }

    /// 下の影の帯（下から: a ＋ 0.06 → 月の塊の上端で a × 0.5 → そこから `topScrimFade` で 0）
    static func bottomScrim(_ a: Double, monthTop: Double) -> [(location: Double, opacity: Double)] {
        let from = min(1, max(0, 1 - monthTop))
        return [(0, a + bottomScrimExtra), (from, a * 0.5), (min(1, from + topScrimFade), 0)]
    }

    /// 字が載る所の平均の明るさ: 上は題の下端まで、下は月の塊の上端からの行（帯と同じ範囲）。行が無ければ 0
    static func textBandBrightness(rows: [Double], titleEnd: Double, monthTop: Double) -> Double {
        guard !rows.isEmpty else { return 0 }
        let n = Double(rows.count)
        let picked = rows.enumerated().filter { index, _ in
            let at = (Double(index) + 0.5) / n
            return at < titleEnd || at > monthTop
        }.map(\.element)
        let values = picked.isEmpty ? rows : picked
        return values.reduce(0, +) / Double(values.count)
    }

    /// 一冊の背の影の帯の濃さ（測った行と、その背の題の長さ・月の位置から）。描くときはこれを読むだけで、画素は測らない
    static func scrimOpacity(_ book: Book, tone: SpineTone?) -> Double {
        guard let tone else { return plainScrim }
        return scrimOpacity(brightness: textBandBrightness(rows: tone.rows, titleEnd: titleEndFraction(book),
                                                           monthTop: monthTopFraction(book)))
    }

    /// 画素の明るさの行（上から）を `toneRows` 行にまとめる（測る部品 `SpineToneMeter` が使う）
    static func toneRows(from pixelRows: [Double]) -> [Double] {
        guard !pixelRows.isEmpty else { return [] }
        let count = min(toneRows, pixelRows.count)
        return (0..<count).map { bin in
            let lower = bin * pixelRows.count / count, upper = max(lower + 1, (bin + 1) * pixelRows.count / count)
            let slice = pixelRows[lower..<upper]
            return slice.reduce(0, +) / Double(slice.count)
        }
    }

    /// 投稿した写真の主役の横の位置（今の格子の切り抜き `gridCrop`・`gridAlignment` と同じ寄せ先。左 0・真ん中 0.5・右 1）
    static func focusX(_ crop: FocalCrop) -> Double {
        switch crop {
        case .leading, .topLeading, .bottomLeading: return 0
        case .trailing, .topTrailing, .bottomTrailing: return 1
        case .center, .top, .bottom: return 0.5
        }
    }

    /// Vision の注目点（`VNGenerateAttentionBasedSaliencyImageRequest`）の四角（写真の幅に対する 0〜1 の左端と幅）から主役の横の位置。
    /// 何も無ければ真ん中。顔は別に探さない（注目点に顔も入る。頼みを1つにして軽くする）
    static func focusX(salient boxes: [(x: Double, width: Double)]) -> Double {
        guard let left = boxes.map(\.x).min(), let right = boxes.map({ $0.x + $0.width }).max(), right > left else { return 0.5 }
        return min(1, max(0, (left + right) / 2))
    }

    /// 写真を枠（`boxWidth` × `boxHeight`）に覆って切り出すときの、写真の左端の位置（枠の左端からの pt・0 以下）。
    /// 主役（`focusX`）を枠の真ん中に寄せ、写真の端より外は見せない。写真が枠より細ければ 0（上下で切る）
    static func cropOffset(imageWidth: Double, imageHeight: Double, boxWidth: Double, boxHeight: Double, focusX: Double) -> Double {
        guard imageWidth > 0, imageHeight > 0 else { return 0 }
        let scale = max(boxWidth / imageWidth, boxHeight / imageHeight)
        let drawn = imageWidth * scale
        guard drawn > boxWidth else { return 0 }
        let wanted = boxWidth / 2 - min(1, max(0, focusX)) * drawn
        return min(0, max(boxWidth - drawn, wanted))
    }

    /// 表紙を読み直さずに描くときの寄せ先（測った値が無ければ真ん中）
    static func focusX(tone: SpineTone?) -> Double { tone?.focusX ?? 0.5 }

    /// 上限つきの控え（古いものから落とす）。背の細い絵・測った値・開くときの表紙・見開きの小さな写真に使う。
    /// 読むたびに新しい側へ寄せる（見えている背の絵は落ちにくい）
    final class LimitedMemo<Value> {
        private var values: [String: Value] = [:]
        private var order: [String] = []
        let limit: Int
        /// 作った回数（試験・測った回数）
        private(set) var madeCount = 0

        init(limit: Int) {
            self.limit = max(1, limit)
        }

        /// 持っている数（上限を超えない）
        var count: Int { values.count }

        /// 控えに在る値（作らない）。在れば新しい側へ寄せる
        func value(for key: String) -> Value? {
            guard let found = values[key] else { return nil }
            touch(key)
            return found
        }

        /// 控えに在ればそれ、無ければ `make` で1回だけ作って控える。作れなければ nil（控えない・次に読めたら作る）
        func value(for key: String, make: () -> Value?) -> Value? {
            if let kept = value(for: key) { return kept }
            guard let made = make() else { return nil }
            madeCount += 1
            store(made, for: key)
            return made
        }

        /// 作った値を控える（重い仕事を糸の外で済ませたとき）
        func store(_ value: Value, for key: String) {
            values[key] = value
            touch(key)
            while order.count > limit { values[order.removeFirst()] = nil }
        }

        func removeAll() {
            values = [:]
            order = []
        }

        private func touch(_ key: String) {
            order.removeAll { $0 == key }
            order.append(key)
        }
    }

    /// 棚の絵の控えをまとめた入れ物（背の細い絵・測った値・開くときの表紙・見開きの小さな写真）。
    /// **ログアウトで全部を空にする**（`removeAll`・前の人の写真をメモリに残さない）。空にするたびに世代の番号が進むので、
    /// 空にする前に始めた仕事は、終わっても控えへ書き込まない（`isCurrent`）
    final class ShelfMemos<Picture> {
        /// 背の細い絵と測った値（絵は描き終えた変わらない画像なので、仕事の間で渡してよい）
        struct SpineArt: @unchecked Sendable {
            let image: Picture
            let tone: SpineTone
        }

        let spineArts = LimitedMemo<SpineArt>(limit: TripBookshelf.spineArtLimit)
        let tones = LimitedMemo<SpineTone>(limit: TripBookshelf.toneLimit)
        let covers = LimitedMemo<Picture>(limit: TripBookshelf.coverLimit)
        let thumbs = LimitedMemo<Picture>(limit: TripBookshelf.thumbLimit)
        /// 空にした回数（仕事を始めたときの番号と比べる）
        private(set) var generation = 0

        init() {}

        /// 持っている絵と値の数（試験）
        var count: Int { spineArts.count + tones.count + covers.count + thumbs.count }

        func removeAll() {
            generation += 1
            spineArts.removeAll()
            tones.removeAll()
            covers.removeAll()
            thumbs.removeAll()
        }

        /// `generation` の番号で始めた仕事が、まだ控えへ書き込んでよいか（空にしていなければ真）
        func isCurrent(_ started: Int) -> Bool { started == generation }
    }

    /// 順番待ち（同時に `limit` 本まで）。番号を受け、空きがあれば始める。終わったら、待っている中で**いちばん新しい**番号を返す
    /// （いま画面に出た背を先に。前に出て、もう流れて見えない背は後）
    final class Turns {
        let limit: Int
        private(set) var running = 0
        private var queue: [Int] = []

        init(limit: Int) {
            self.limit = max(1, limit)
        }

        /// 待っている数
        var waiting: Int { queue.count }

        /// 番号 `id` が来た。すぐ始めてよければ真（偽なら待つ）
        func ask(_ id: Int) -> Bool {
            if running < limit {
                running += 1
                return true
            }
            queue.append(id)
            return false
        }

        /// 1本終わった。次に始める番号（待っている中でいちばん新しい・走る数はそのまま）。待ちが無ければ nil（走る数が1つ減る）
        func done() -> Int? {
            if !queue.isEmpty { return queue.removeLast() }
            running = max(0, running - 1)
            return nil
        }
    }

    /// つや: 背の丸みに沿った光の筋1本（左から 27% の所、幅 5pt、白 26% まで）と、左右の丸みの陰（黒 30% と 26%）
    static let glossAt = 0.27
    static let glossWidth: Double = 5
    static let glossPeak = 0.26
    static let roundLeft = 0.30
    static let roundRight = 0.26
    /// 上下の端の反射（上 白 30%、下 白 14% とその上の黒 25%・1pt ずつ）
    static let edgeTopLight = 0.30
    static let edgeBottomLight = 0.14
    static let edgeBottomDark = 0.25
    /// 背と表紙の境の溝（端から 4pt・暗い 1pt と明るい 1pt）
    static let grooveInset: Double = 4
    static let grooveDark = 0.32
    static let grooveLight = 0.16
    /// 本の頭（上から見える紙の厚み 3pt と、左右 3pt の表紙の板）・角の丸み
    static let headHeight: Double = 3
    static let headBoard: Double = 3
    static let cornerRadius: Double = 2
    /// 本の頭の紙の色（左 → 真ん中 → 右）
    static let paperColors: [UInt32] = [0xEDE9E0, 0xF6F3EC, 0xE4DFD4]

    // MARK: - 木の棚（2026-12-10 owner「推奨でお願い」・案の頁「旅の本棚の写真集」の「棚の木 ウォルナット」）
    //
    // 前（2026-12-08）は灰白の壁と白い棚板。黒い画面になじむよう、ウォルナットの棚にした（いちばん明るい所が写真の背になる）。
    // 上と左右の枠・奥の板・棚板に木目。段の終わりには何も置かない（表紙を見せて立てかけると、同じ旅が2冊あるように見えて迷う）。
    // 木目は小さな絵を1回だけ作って敷き詰める（`WoodGrain`・明暗は `grain(x:y:)`）。棚は1枚の絵（`drawingGroup`）

    /// 枠（上と左右・9pt）の木の色（光の側 → 陰の側）と、上の縁の 1pt の明かり（白みの橙 16%）
    static let frameWidth: Double = 9
    static let frameColors: [UInt32] = [0x5A3B27, 0x3E2819]
    static let woodHighlight: UInt32 = 0xFFD6AA
    static let woodHighlightOpacity = 0.16
    /// 奥の板（上 → 下）。上の枠の下と左右の枠の際に陰（上 55%・左右 40%）
    static let backTop: UInt32 = 0x2E1E14
    static let backBottom: UInt32 = 0x21150D
    static let backShadeTop = 0.55
    static let backShadeSide = 0.40
    static let backShadeTopDepth: Double = 12
    static let backShadeSideDepth: Double = 8
    /// 段の奥の板の高さ（いちばん高い背 220 ＋ 本の頭 3 ＋ 上の余白）と、枠の左右の余白（画面の端から）、枠の中の本の左右の余白。
    /// 画面の端から本までは前と同じ 24pt（6 ＋ 9 ＋ 9）なので、段に並ぶ冊数は変わらない
    static let wallHeight: Double = 236
    static let wallInset: Double = 6
    static let rowInset: Double = 9
    /// 段に並べられる幅（画面の幅から、枠と本の左右の余白を引く）
    static func rowWidth(screen: Double) -> Double {
        max(0, screen - (wallInset + frameWidth + rowInset) * 2)
    }

    /// 棚板: 上の面 4pt と前の面 12pt（前の面は左右に 3pt はみ出す）。木の色（上の面 上 → 下、前の面 上 → 45% → 下）
    static let plankTop: Double = 4
    static let plankFront: Double = 12
    static let plankOverhang: Double = 3
    static let plankTopColors: [UInt32] = [0x6E4A30, 0x573925]
    static let plankFrontColors: [UInt32] = [0x5C3D28, 0x4B311F, 0x352214]
    /// 下の黒い画面へ落ちる板の影
    static let plankShadow = 0.7
    /// 板に落ちる本の影（光は左上から: 右へ 6pt・上へ 1pt・ぼかし 10pt・黒 45%。暗い板の上でも本が立って見える濃さ）と、
    /// 本の下の接地の影（黒 70%）
    static let castX: Double = 6
    static let castY: Double = -1
    static let castBlur: Double = 10
    static let castOpacity = 0.45
    static let castColor: UInt32 = 0x000000
    static let footHeight: Double = 7
    static let footOpacity = 0.7
    static let footColor: UInt32 = 0x000000
    /// 空の棚の点線の1冊（白 30%・暗い木の上で見える）
    static let emptyGhostOpacity = 0.30

    /// 木目の小さな絵の画素（縦の木目。横の木目は縦横を入れ替える）。2 倍の絵で 24×96pt
    static let grainTile = (width: 48, height: 192)
    /// 木目の濃さ: 暗い筋（焦げ茶 #0F0803）と明るい筋（白みの橙）の最大の濃さ。奥の板は枠と棚板より少し薄く
    static let grainDarkColor: UInt32 = 0x0F0803
    static let grainDark = 0.34
    static let grainLight = 0.07
    static let grainBackOpacity = 0.78

    /// 木目の1画素の明暗（-1〜1。負は暗い筋、正は明るい筋）。縦に流れる筋が、絵の高さで1回ゆるく波打つ。
    /// 列ごとに決まった筋（年輪の太い暗い筋・明るい筋・細い繊維）を、波でずらした位置で補う。
    /// 縦横とも絵の一辺で値がつながる（敷き詰めて継ぎ目が出ない・`testWoodGrainTiles`）
    static func grain(x: Int, y: Int) -> Double {
        let w = grainTile.width, h = grainTile.height
        let px = ((x % w) + w) % w, py = ((y % h) + h) % h
        let turn = 2 * Double.pi * Double(py) / Double(h)
        let shift = 1.6 * sin(turn) + 0.7 * sin(2 * turn + 2 * Double.pi * Double(px) / Double(w))
        let at = Double(px) + shift
        let left = Int(at.rounded(.down)), t = at - at.rounded(.down)
        let v = grainStripe(left) * (1 - t) + grainStripe(left + 1) * t
        return min(1, max(-1, v))
    }

    /// 列ごとの筋の濃さ（-1〜1・列の番号だけで決まる）
    static func grainStripe(_ column: Int) -> Double {
        let w = grainTile.width
        let c = UInt32(((column % w) + w) % w)
        let hash = (c &* 2_654_435_761) >> 11
        let fiber = Double(hash % 9) / 9 * 0.5 - 0.25
        if hash % 7 == 0 { return -1 }
        if hash % 7 == 3 { return -0.55 + fiber * 0.4 }
        if hash % 11 == 5 { return 0.8 }
        return fiber
    }

    // MARK: - 押さえる（2026-12-08 owner 承認）
    //
    // 動きは「押さえると 8pt 浮く」「離すと表紙が手前に大きくなり、最初の見開きに替わる」の2つだけ。
    // 動かすのは位置・大きさ・透明度だけで、押した印の白の縁と接地の影は透明度だけを変える（明るさは動かさない）

    static let liftOffset: Double = 8
    static let liftDuration = 0.12
    /// 押した印の縁（白・1.5pt・背の外へ 3pt・角 4pt）。暗い木の上では墨が見えないので、板の「白＝選択」に合わせて白
    /// （2026-12-10・前は明るい壁の上の墨）。真鍮は使わない（木の上は黒い地ではない）
    static let ringColor: UInt32 = 0xFFFFFF
    static let ringWidth: Double = 1.5
    static let ringOutset: Double = 3
    static let ringRadius: Double = 4
    /// 浮かせている間の接地の影の濃さ（元の濃さに掛ける）
    static let liftedFoot = 0.25

    /// 押さえた背の上への動き（pt）。動きを減らす設定では浮かせない
    static func lift(lifted: Bool, reduceMotion: Bool) -> Double {
        lifted && !reduceMotion ? liftOffset : 0
    }

    /// 接地の影の透明度（元の濃さに掛ける）。浮かせたときだけ薄く。動きを減らす設定では浮かないので変えない
    static func footShown(lifted: Bool, reduceMotion: Bool) -> Double {
        lifted && !reduceMotion ? liftedFoot : 1
    }

    /// 押した印の縁の透明度（動きを減らす設定でも出す・縁だけで「いま離せばこれが開く」を伝える）
    static func ringShown(lifted: Bool) -> Double { lifted ? 1 : 0 }

    /// 離したとき、表紙と見開きの動きを見せずにすぐ一冊の頁を開くか（動きを減らす設定）
    static func opensAtOnce(reduceMotion: Bool) -> Bool { reduceMotion }

    // MARK: - 色の値

    /// 0xRRGGBB の明るさ（0〜1・目に近い重み。画素を測るときと同じ式）
    static func brightness(_ rgb: UInt32) -> Double {
        brightness(red: Double(rgb >> 16 & 0xFF), green: Double(rgb >> 8 & 0xFF), blue: Double(rgb & 0xFF))
    }

    static func brightness(red: Double, green: Double, blue: Double) -> Double {
        (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255
    }
}
