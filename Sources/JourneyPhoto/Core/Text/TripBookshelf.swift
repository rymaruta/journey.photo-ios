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
///   壁は灰白、棚板は白い板。数と決まりは下の「写真集の背」「壁と棚板」「押さえる・開く」
enum TripBookshelf {

    /// 棚の座標の名前（`TripBookshelfView`）。寸法を測る閉包（@Sendable）からも読むので、総称の画面の外に置く（2026-11-25 Swift 6）
    static let coordinateSpace = "trips.bookshelf"

    /// 棚の1冊
    struct Book: Identifiable, Hashable {
        enum Source {
            case posted(TripBook.Trip)
            case device(LibraryTrip)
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
        /// 写真の無い旅の背の色（撮った月の伝統色・`clothColor`）
        let cloth: UInt32
        /// 期間（見開きの右の頁・「2026.09.12 — 09.14」。一冊の頁の頭と同じ値）
        var period: String = ""
        /// 端末の旅の地名（開いた一冊に渡す・`DeviceTripBookView`）。投稿した旅は nil
        var name: String? = nil
        /// 旅でいちばん多い県の短い名（「新潟」「北海道」・`spinePrefecture`）。取れなければ nil
        var prefecture: String? = nil
        /// 県が取れない海外の旅の国の短い名（「スペイン」・`spineCountry`）。取れなければ nil
        var country: String? = nil

        /// 背に縦に並べる字。県が取れればその短い名、海外なら国名、どちらも取れなければ旅の題。
        /// 2026-11-24 owner「何県かわからないの悲しい」（1.2.0 の実機: 背の題が「新︙」「兼︙」で1〜2字しか出なかった）。
        /// 題の全部は開いた一冊と読み上げ（`spokenLabel`）に残す
        var spineText: String { prefecture ?? country ?? title }

        var isDevice: Bool {
            if case .device = source { return true }
            return false
        }

        var id: String {
            switch source {
            case .posted(let trip): return "posted-\(trip.id)"
            case .device(let trip): return "device-\(trip.id)"
            }
        }

        static func == (a: Book, b: Book) -> Bool { a.id == b.id }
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

    /// 背の題（県名）: 白の細いゴシック 15pt（ヒラギノ角ゴ W3）、字の間 0.42 字。写真の上では細い明朝の横線が消えやすい
    /// （案の頁「決めたことと理由」）。表紙と中の頁は今どおり明朝
    static let titleFontName = "HiraginoSans-W3"
    static let titleSize: Double = 15
    static let titleTracking: Double = 0.42
    /// 1字の箱の高さ（字の大きさ）と、次の字までの間（字の間 0.42 字）
    static var titleSpacing: Double { titleSize * titleTracking }
    /// 背の題に入れる字の数の上限（長い名前は 5 字と縦の「︙」）
    static let spineTitleLimit = 6
    /// 題の上の余白。印（iPhone・鍵）が付く背は、印を上に置き、その下から題
    static let titleTop: Double = 18
    static let markTop: Double = 8
    static let markSize: Double = 12
    static let markGap: Double = 5
    /// 月: 幅 12pt・太さ 1pt の線、線の下 7pt に 13pt の数字、その下に 12pt の「月」、背の下から 11pt
    static let monthSize: Double = 13
    static let monthUnitSize: Double = 12
    static let monthRuleWidth: Double = 12
    static let monthRuleGap: Double = 7
    static let monthBottom: Double = 11
    /// 月の塊の高さ（線 1・間 7・数字の行 15・「月」の行 15・下 11）
    static var monthBlock: Double { 1 + monthRuleGap + 15 + 15 + monthBottom }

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
        for text in texts {
            guard let text, let name = VisitedCountries.country(in: text), name != "日本" else { continue }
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
        spinePrefecture(trip.photos.map { (resolver.prefecture(of: $0), 1) })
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
        var parts = [L("旅、\(book.title)", "Trip, \(book.title)"),
                     L("\(book.year)年\(book.month)月", "\(monthName(book.month)) \(book.year)"),
                     L("\(book.photoCount)枚", book.photoCount == 1 ? "1 photo" : "\(book.photoCount) photos")]
        if book.isDevice { parts.append(L("端末の中だけ", "On this iPhone only")) }
        if book.isPrivate { parts.append(L("自分だけ", "Only you")) }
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
                    cloth: clothColor(month: parts.month ?? 1),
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
                    cloth: clothColor(month: parts.month ?? 1), period: LibraryTrips.periodText(trip), name: name,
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
        let cloth: UInt32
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
            cloth = book.cloth
            switch book.source {
            case .posted(let trip):
                coverURL = trip.cover?.gridImageURL
                coverFocal = trip.cover?.focalPoint
                coverId = trip.cover?.id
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
    final class BookMemo {
        private let resolver: PrefectureResolver
        private var posted: [String: (trip: TripBook.Trip, book: Book)] = [:]
        private var device: [String: (trip: LibraryTrip, name: String?, book: Book)] = [:]
        /// 一冊を作り直した回数（試験）
        private(set) var builtCount = 0

        init(resolver: PrefectureResolver = TripBookshelf.spineResolver) {
            self.resolver = resolver
        }

        /// 投稿した旅 → 端末の旅の順の一冊（`TripShelfList` の並び）
        func books(posted trips: [TripBook.Trip], device deviceTrips: [LibraryTrip], names: [String: String]) -> [Book] {
            var nextPosted: [String: (trip: TripBook.Trip, book: Book)] = [:]
            var nextDevice: [String: (trip: LibraryTrip, name: String?, book: Book)] = [:]
            var made: [Book] = []
            made.reserveCapacity(trips.count + deviceTrips.count)
            for trip in trips {
                let book: Book
                if let kept = posted[trip.id], kept.trip == trip {
                    book = kept.book
                } else {
                    book = TripBookshelf.book(trip, resolver: resolver)
                    builtCount += 1
                }
                nextPosted[trip.id] = (trip, book)
                made.append(book)
            }
            for trip in deviceTrips {
                let name = names[trip.id]
                let book: Book
                if let kept = device[trip.id], kept.trip == trip, kept.name == name {
                    book = kept.book
                } else {
                    book = TripBookshelf.book(trip, name: name, resolver: resolver)
                    builtCount += 1
                }
                nextDevice[trip.id] = (trip, name, book)
                made.append(book)
            }
            posted = nextPosted
            device = nextDevice
            return made
        }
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
    /// 描くときは `clothLook` で彩度を落として深くする（2026-12-04 判断）。白い県名とのコントラストは、
    /// 無地のいちばん明るい所（左上の淡い光 `plainShine`）でも、字の下の影の帯 `plainScrim` を重ねて 4.5:1 以上。
    /// `TripBookshelfTests.testClothIsTheMonthTraditionalColor` ほか
    static let cloths: [UInt32] = [0x261E47, 0x6D2E5B, 0x8E354A, 0x71605E, 0x187438, 0x20706E,
                                   0x0D5661, 0x005CAF, 0x736327, 0x9C4F31, 0xD0104C, 0x77428D]

    /// 背の地の色。撮った月（1〜12）の伝統色。範囲の外の月は 12 で回す
    static func clothColor(month: Int) -> UInt32 {
        let index = ((month - 1) % cloths.count + cloths.count) % cloths.count
        return cloths[index]
    }

    /// 無地の色。月の色を、同じ明るさの灰へ `clothDesaturation` だけ寄せてから `clothDepth` を掛ける（彩度を落として深く）
    static let clothDesaturation = 0.15
    static let clothDepth = 0.88

    static func clothLook(_ cloth: UInt32) -> UInt32 {
        let r = Double(cloth >> 16 & 0xFF), g = Double(cloth >> 8 & 0xFF), b = Double(cloth & 0xFF)
        let gray = 0.2126 * r + 0.7152 * g + 0.0722 * b
        func channel(_ v: Double) -> UInt32 {
            UInt32(min(255, max(0, ((v + (gray - v) * clothDesaturation) * clothDepth).rounded())))
        }
        return channel(r) << 16 | channel(g) << 8 | channel(b)
    }

    // MARK: - 写真集の背（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）
    //
    // 背いっぱいに旅の代表の写真を切り出し、主役を背の真ん中に寄せる。字の下に上と下の影の帯、つやは背の丸みに沿った光の筋1本と
    // 左右の陰、上下の端の反射。背と表紙の境の溝、本の頭の紙の厚み、角の丸み 2pt。真鍮は使わない（写真の上と明るい壁の上）。
    // **描くたびに測らない**: 写真の明るさと主役の位置は、表紙を読んだときに1回だけ測って控え（`ToneMemo`）に置く

    /// 背の写真の測った値（表紙ごとに1回だけ・`ToneMemo`）
    struct SpineTone: Equatable, Sendable {
        /// 字が載る所（上 42% と下 30%）の平均の明るさ（0〜1）
        let brightness: Double
        /// 主役の横の位置（写真の幅に対する 0〜1。切り出しの真ん中）
        let focusX: Double
        /// 背のいちばん上の色（本の頭の表紙の板の色）
        let edgeColor: UInt32
    }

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

    /// 上の影の帯（上から: 濃さ a → 22% で a × 0.55 → 42% で 0）
    static func topScrim(_ a: Double) -> [(location: Double, opacity: Double)] {
        [(0, a), (0.22, a * 0.55), (0.42, 0)]
    }

    /// 下の影の帯（下から: a ＋ 0.06 → 16% で a × 0.5 → 30% で 0）
    static func bottomScrim(_ a: Double) -> [(location: Double, opacity: Double)] {
        [(0, a + bottomScrimExtra), (0.16, a * 0.5), (0.30, 0)]
    }

    /// 明るさを測る所（背の上と下からの割合）: 字の載る上の帯と下の帯
    static let measuredTop = 0.42
    static let measuredBottom = 0.30

    /// 投稿した写真の主役の横の位置（今の格子の切り抜き `gridCrop`・`gridAlignment` と同じ寄せ先。左 0・真ん中 0.5・右 1）
    static func focusX(_ crop: FocalCrop) -> Double {
        switch crop {
        case .leading, .topLeading, .bottomLeading: return 0
        case .trailing, .topTrailing, .bottomTrailing: return 1
        case .center, .top, .bottom: return 0.5
        }
    }

    /// Vision の注目点の四角（写真の幅に対する 0〜1 の左端と幅）から主役の横の位置。何も無ければ真ん中
    static func focusX(salient boxes: [(x: Double, width: Double)]) -> Double {
        guard let left = boxes.map(\.x).min(), let right = boxes.map({ $0.x + $0.width }).max(), right > left else { return 0.5 }
        return min(1, max(0, (left + right) / 2))
    }

    /// 写真を背の形（`boxWidth` × `boxHeight`）に覆って切り出すときの、写真の左端の位置（背の左端からの pt・0 以下）。
    /// 主役（`focusX`）を背の真ん中に寄せ、写真の端より外は見せない。写真が背より細ければ 0（上下で切る）
    static func cropOffset(imageWidth: Double, imageHeight: Double, boxWidth: Double, boxHeight: Double, focusX: Double) -> Double {
        guard imageWidth > 0, imageHeight > 0 else { return 0 }
        let scale = max(boxWidth / imageWidth, boxHeight / imageHeight)
        let drawn = imageWidth * scale
        guard drawn > boxWidth else { return 0 }
        let wanted = boxWidth / 2 - min(1, max(0, focusX)) * drawn
        return min(0, max(boxWidth - drawn, wanted))
    }

    /// 明るさを測る、写真の中の背の切り出し（左端と幅・写真の幅に対する 0〜1）。背の形は厚さ 47・高さ 210 の真ん中の背で見積もる
    static let measuredAspect = 47.0 / 210.0
    static func measuredStrip(imageWidth: Double, imageHeight: Double, focusX: Double) -> (x: Double, width: Double) {
        guard imageWidth > 0, imageHeight > 0 else { return (0, 1) }
        let width = min(1, imageHeight * measuredAspect / imageWidth)
        let offset = cropOffset(imageWidth: imageWidth, imageHeight: imageHeight,
                                boxWidth: width * imageWidth, boxHeight: imageHeight, focusX: focusX)
        return (min(1 - width, max(0, -offset / imageWidth)), width)
    }

    /// 測った画素の行（上から、行ごとの平均の明るさ 0〜1）から、字の載る所の平均の明るさ。上 42% と下 30% の行を数える
    static func textBandBrightness(rows: [Double]) -> Double {
        guard !rows.isEmpty else { return 0 }
        let n = Double(rows.count)
        let picked = rows.enumerated().filter { index, _ in
            let at = (Double(index) + 0.5) / n
            return at < measuredTop || at > 1 - measuredBottom
        }.map(\.element)
        let values = picked.isEmpty ? rows : picked
        return values.reduce(0, +) / Double(values.count)
    }

    /// 背の写真の測った値の控え（表紙ごとに1回だけ測る・2026-12-08 判断）。**描くたびには測らない**。
    /// 鍵は表紙の絵（投稿した旅は表紙の URL、端末の旅は写真の id）。古いものから落とす
    final class ToneMemo {
        private var tones: [String: SpineTone] = [:]
        private var order: [String] = []
        let limit: Int
        /// 測った回数（試験）
        private(set) var measuredCount = 0

        init(limit: Int = 200) {
            self.limit = limit
        }

        /// 控えに在る値（測らない）
        func tone(for key: String) -> SpineTone? { tones[key] }

        /// 控えに在ればそれ、無ければ `measure` で1回だけ測って控える。測れなければ nil（控えない・次に読めたら測る）
        func tone(for key: String, measure: () -> SpineTone?) -> SpineTone? {
            if let kept = tones[key] { return kept }
            guard let made = measure() else { return nil }
            measuredCount += 1
            keep(made, for: key)
            return made
        }

        private func keep(_ tone: SpineTone, for key: String) {
            if tones[key] == nil { order.append(key) }
            tones[key] = tone
            while order.count > limit { tones[order.removeFirst()] = nil }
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

    // MARK: - 壁と棚板（2026-12-08 owner 承認）
    //
    // 黒い画面で浮かないよう、壁は灰白に落とし、上から柔らかい光が当たる。いちばん明るいのは棚板の前の面だけ。
    // 段の終わりには何も置かない（表紙を見せて立てかけると、同じ旅が2冊あるように見えて迷う）

    /// 壁の色（上 → 下）と、上からの光（白の濃さ）、下の暗み
    static let wallTop: UInt32 = 0xD4D0C9
    static let wallBottom: UInt32 = 0xB2ADA5
    static let wallLight = 0.42
    static let wallFloorShade = 0.16
    /// 段の壁の高さ（いちばん高い背 220 ＋ 本の頭 3 ＋ 上の余白）と、壁の左右の余白（画面の端から）、壁の中の本の左右の余白
    static let wallHeight: Double = 236
    static let wallInset: Double = 10
    static let rowInset: Double = 14
    /// 段に並べられる幅（画面の幅から、壁と本の左右の余白を引く）
    static func rowWidth(screen: Double) -> Double {
        max(0, screen - (wallInset + rowInset) * 2)
    }

    /// 棚板: 上の面 4pt と前の面 11pt（前の面は左右に 3pt はみ出す）。色は白い板（上の面・前の面の上 → 真ん中 → 下）
    static let plankTop: Double = 4
    static let plankFront: Double = 11
    static let plankOverhang: Double = 3
    static let plankTopColors: [UInt32] = [0xF6F4F0, 0xE2DFD9]
    static let plankFrontColors: [UInt32] = [0xF4F2EE, 0xECEAE5, 0xD6D2CB]
    /// 下の黒い画面へ落ちる板の影
    static let plankShadow = 0.6
    /// 壁に落ちる本の影（光は左上から: 右へ 6pt・上へ 1pt・ぼかし 9pt・濃さ 22%）と、本の下の接地の影（濃さ 55%）
    static let castX: Double = 6
    static let castY: Double = -1
    static let castBlur: Double = 9
    static let castOpacity = 0.22
    static let castColor: UInt32 = 0x32281E
    static let footHeight: Double = 7
    static let footOpacity = 0.55
    static let footColor: UInt32 = 0x1E1812

    // MARK: - 押さえる（2026-12-08 owner 承認）
    //
    // 動きは「押さえると 8pt 浮く」「離すと表紙が手前に大きくなり、最初の見開きに替わる」の2つだけ。
    // 動かすのは位置・大きさ・透明度だけで、押した印の墨の縁と接地の影は透明度だけを変える（明るさは動かさない）

    static let liftOffset: Double = 8
    static let liftDuration = 0.12
    /// 押した印の縁（墨 #07090A・1.5pt・背の外へ 3pt・角 4pt）。明るい壁の上なので真鍮は使わない
    static let ringColor: UInt32 = 0x07090A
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

/// 本を開く動き（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）。
///
/// 離すと、背の所から表紙が手前に大きくなり（0.2 秒）、最初の見開きに替わる（0.2 秒）。そこから一冊の頁へ広がる
/// （iOS 18 の拡大の移り変わり）。**動かすのは位置・大きさ・透明度だけ**。前の引き出し・回転・めくり・はずみ（約 0.55 秒）はやめた。
/// 閉じる: 一冊の頁が見開きへ縮む → 見開きが表紙に替わる（0.16 秒）→ 表紙が背の所へ小さくなる（0.2 秒）
enum TripBookMotion {
    /// 表紙が手前に大きくなる長さ（はじめ速く、ゆっくり止まる）
    static let coverGrowDuration = 0.2
    /// 見開きに替わり始める時刻と長さ。見開きは 96% の大きさから
    static let spreadAt = 0.2
    static let spreadDuration = 0.2
    static let spreadFromScale = 0.96
    /// 見開きの間、棚の上に重ねる暗さ（黒の濃さ）
    static let dim = 0.8
    /// 一冊の頁へ移る時刻（ここまでが開く動き）
    static let openTotal = 0.4
    /// 一冊の頁が広がり切る（押しを受け始め、軽く振動する）までの長さ
    static let settleDuration = 0.24
    /// 閉じる: 見開きが表紙に替わる長さ、表紙が背の所へ小さくなる長さ
    static let spreadBackDuration = 0.16
    static let coverShrinkDuration = 0.2
    static var closeTotal: Double { spreadBackDuration + coverShrinkDuration }
    /// 表紙（縦 4:3）と見開き（2頁）の大きさ
    static let coverWidth: Double = 150
    static let coverHeight: Double = 200
    static var spreadWidth: Double { coverWidth * 2 }
    /// 見開きの真ん中: 見えている所の高さのこの割合（中央より少し上）
    static let stageCenterRatio = 0.45
    /// 見開きが見えている所の上下に残す余白
    static let stageMargin = 24.0
    /// 表紙の絵の長い辺の画素（横長の写真で短い辺 512。背 220pt・表紙 200pt の高さを粗く見せない・`BookCoverCache`）
    static let coverPixels = 768
    /// 見開きの小さな写真の画素
    static let thumbPixels = 256

    /// 見開きの真ん中の高さ（棚の座標）。見えている所の中で、見開きが上下にはみ出さない所に置く
    static func stageCenterY(visibleHeight: Double, shelfTopInScroll: Double, bookHeight: Double = coverHeight) -> Double {
        let half = bookHeight / 2
        let lower = stageMargin + half
        let upper = max(lower, visibleHeight - stageMargin - half)
        let inVisible = min(max(visibleHeight * stageCenterRatio, lower), upper)
        return inVisible - shelfTopInScroll
    }

    /// 背の所の表紙の大きさ（背の高さに合わせて縮める）
    static func shelvedScale(spineHeight: Double) -> Double {
        max(0.1, min(1, spineHeight / coverHeight))
    }
}

/// 旅の記録のタブの頭の、荷札の道具の列（札 #714）。**並びは決まった順、新しい道具は最後に足す**。
/// 2026-11-29 判断（札 #763）: 「スタンプ帳」の荷札はなくした（5 → 4）。スタンプ帳への入口は「行った県」の中
enum TripTool: String, CaseIterable, Identifiable {
    case plans, albums, trunk, passBook

    var id: String { rawValue }

    /// 画面の目印（UI テスト）。今までの行と同じ名前
    var identifier: String {
        switch self {
        case .plans: return "trips.plans"
        case .albums: return "trips.albums"
        case .trunk: return "trips.trunk"
        case .passBook: return "trips.passBook"
        }
    }

    var title: String {
        switch self {
        case .plans: return L("旅行プラン", "Trip plans")
        case .albums: return Labels.Navigation.albums
        case .trunk: return TrunkEntryText.title
        case .passBook: return L("すれちがい帳", "Pass book")
        }
    }

    /// 列に出す道具。トランクは口が読めたことのある人だけ（`TrunkAvailability`）
    static func shown(trunkAvailable: Bool) -> [TripTool] {
        allCases.filter { $0 != .trunk || trunkAvailable }
    }

    /// 荷札を折り返して並べるか（横に送らない）。**アクセシビリティの大きさの字のときだけ**。
    /// 2026-11-23 判断（Mac run 1765 の `testCapturesTrunkLargeText`）: 大きな字では荷札が伸び、横に送る列では
    /// 3枚目の「旅のトランク」から先が画面の右の外に出て、送らないと見えず押せなかった。入口を隠さないよう、全部を画面の中に並べる
    static func wrapsTags(isAccessibilitySize: Bool) -> Bool {
        isAccessibilitySize
    }
}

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
        guard startX > backEdge, dx != 0, abs(dx) > abs(dy) * dominance else { return nil }
        let direction = dx < 0 ? 1 : -1
        return targetID(dayIDs: dayIDs, passed: passed, direction: direction) == nil ? nil : direction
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
