import XCTest
@testable import JourneyPhoto

/// 旅の記録の本棚と荷札の道具の列（札 #714・2026-11-23 owner 決定・案の頁「旅の道具の入口」）。
///
/// 画面は Linux では描けないので、寸法と並べ方は数で、部品の作りは元のファイルを読んで見張る
final class TripBookshelfTests: XCTestCase, TripShelfFixture {

    /// 厚さは写真の枚数（40〜54・60枚以上で 54）、高さは日数（195 + 日数 × 5、5日まで）。傾けない
    func testSpineSizeFollowsPhotosAndDays() {
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 0), 40)
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 24), 46)
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 30), 47)
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 58), 54)
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 60), 54)
        XCTAssertEqual(TripBookshelf.spineWidth(photos: 400), 54, "厚さに上限が無い")
        XCTAssertEqual(TripBookshelf.spineHeight(days: 1), 200)
        XCTAssertEqual(TripBookshelf.spineHeight(days: 3), 210)
        XCTAssertEqual(TripBookshelf.spineHeight(days: 30), 220, "高さに上限が無い")
        XCTAssertEqual(TripBookshelf.titleSize, 15)
        XCTAssertEqual(TripBookshelf.monthSize, 12)
        XCTAssertGreaterThanOrEqual(TripBookshelf.monthSize, 12, "本文系の最小 12pt")
        // 壁はいちばん高い背と本の頭、浮かせた分と押した印の縁が入る高さ（上で切れない）
        let tallest = TripBookshelf.spineHeight(days: 99) + TripBookshelf.headHeight
        XCTAssertLessThanOrEqual(tallest + TripBookshelf.liftOffset + TripBookshelf.ringOutset, TripBookshelf.wallHeight,
                                 "いちばん高い背を浮かせると、壁の上で縁が切れる")
        // 幅 375 の iPhone で、いちばん厚い背でも1段に5冊は並ぶ
        let inner = TripBookshelf.rowWidth(screen: 375)
        XCTAssertEqual(inner, 375 - 48)
        XCTAssertGreaterThanOrEqual(TripBookshelf.rows(widths: Array(repeating: TripBookshelf.hitWidth(photos: 99), count: 10),
                                                       available: inner, gap: 0)[0].count, 5)
    }

    /// 🔴 押せる幅は背の幅＋間で、いちばん薄い背でも 44pt 以上（指で押しやすい）。押せる高さも 44 を超える
    func testHitWidthIsAtLeast44() {
        XCTAssertEqual(TripBookshelf.spineGap, 4)
        for photos in [0, 1, 10, 30, 59, 60, 999] {
            XCTAssertGreaterThanOrEqual(TripBookshelf.hitWidth(photos: photos), 44, "\(photos)枚の背の押せる幅が 44pt 未満")
            XCTAssertEqual(TripBookshelf.hitWidth(photos: photos), TripBookshelf.spineWidth(photos: photos) + TripBookshelf.spineGap)
        }
        XCTAssertGreaterThanOrEqual(TripBookshelf.spineHeight(days: 1), 44)
    }

    /// 背の題は縦に1字ずつ、6字まで。長い名前は 5字と縦の「︙」で切る
    func testSpineTitleIsCutAtSixCharacters() {
        XCTAssertEqual(TripBookshelf.spineTitleLimit, 6)
        XCTAssertEqual(TripBookshelf.spineTitle("金沢"), ["金", "沢"])
        XCTAssertEqual(TripBookshelf.spineTitle("アイスランド"), ["ア", "イ", "ス", "ラ", "ン", "ド"], "6字が切れた")
        XCTAssertEqual(TripBookshelf.spineTitle("屋久島町宮之浦"), ["屋", "久", "島", "町", "宮", "︙"])
        XCTAssertEqual(TripBookshelf.spineTitle(" 鹿児島 "), ["鹿", "児", "島"], "前後の空白を数えた")
        XCTAssertEqual(TripBookshelf.spineTitle("金沢", maxCharacters: 0), [])
    }

    /// 🔴 6字の題は、印（iPhone・鍵）が付いた、いちばん低い背でも月の塊に重ならない
    func testSpineTitleFitsEveryHeight() {
        XCTAssertEqual(TripBookshelf.titleSpacing, 15 * 0.3, accuracy: 0.0001, "字の間が 0.3 字でない")
        for days in 1...5 {
            for marks in 0...1 {
                let end = TripBookshelf.titleEnd(characters: TripBookshelf.spineTitleLimit, marks: marks)
                let monthTop = TripBookshelf.spineHeight(days: days) - TripBookshelf.monthBlockMax
                XCTAssertLessThanOrEqual(end, monthTop, "\(days)日・印\(marks)の背で6字の題が月に重なる")
            }
        }
        // 題の上端: 印が無ければ 20、印が1つなら印の下（8 + 12 + 5）
        XCTAssertEqual(TripBookshelf.titleOrigin(marks: 0), 20)
        XCTAssertEqual(TripBookshelf.titleOrigin(marks: 1), 25)
        // 月の塊: 「十一月」は 3字（12 × 3 ＋ 間 1.44 × 2 ＋ 下 12）、「八月」は 2字、英語は数字の1行（15 ＋ 下 12）
        XCTAssertEqual(TripBookshelf.monthBlock(month: 11, language: "ja"), 36 + 2.88 + 12, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.monthBlock(month: 8, language: "ja"), 24 + 1.44 + 12, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.monthBlock(month: 11, language: "en"), 27)
        XCTAssertEqual(TripBookshelf.monthBlockMax, TripBookshelf.monthBlock(month: 12), accuracy: 0.0001)
    }

    /// 🔴 長い名前の折り方: 長音・波・ダッシュは縦向きに回し、括弧と「…」は縦の形の字。県名・国名は切れない
    func testLongNamesFoldVertically() {
        let iceland = TripBookshelf.spineTitle("アイスランド").map(TripBookshelf.spineGlyph)
        XCTAssertTrue(iceland.allSatisfy { !$0.rotated })
        let tour = TripBookshelf.spineTitle("ツアー〜").map(TripBookshelf.spineGlyph)
        XCTAssertEqual(tour.map(\.rotated), [false, false, true, true], "長音と波が縦向きにならない")
        for name in ["北海道", "鹿児島", "神奈川", "和歌山", "新潟", "イギリス", "スペイン", "ポルトガル", "アイスランド"] {
            XCTAssertEqual(TripBookshelf.spineTitle(name).joined(), name, "「\(name)」が切れる")
        }
    }

    // MARK: - 背の県

    private func located(_ id: String, location: String?, lat: Double? = nil, lng: Double? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"owner\"",
                      "\"date\":\"2026-09-10\""]
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let lat, let lng { fields.append("\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func postedTrip(_ photos: [Photo], place: String = "兼六園") -> TripBook.Trip {
        let start = Date(timeIntervalSince1970: 1_789_000_000)
        return TripBook.Trip(id: "t", place: place, start: start, end: start, photos: photos)
    }

    /// 市区町村の役所の代わり（試験では同梱の表を読まない）
    private let resolver = PrefectureResolver(spotPrefectures: [:], anchors: [
        .init(coords: Photo.Coords(lat: 36.561, lng: 136.656), prefecture: "石川県"),   // 金沢市
        .init(coords: Photo.Coords(lat: 37.916, lng: 139.036), prefecture: "新潟県"),   // 新潟市
        .init(coords: Photo.Coords(lat: 43.064, lng: 141.347), prefecture: "北海道"),   // 札幌市
        .init(coords: Photo.Coords(lat: 31.597, lng: 130.557), prefecture: "鹿児島県"), // 鹿児島市
    ])

    /// 多い方の県。同じ数なら先に出た県。「県」「府」「都」を外した短い形、北海道はそのまま
    func testSpinePrefectureIsTheMostCommonShortName() {
        XCTAssertEqual(TripBookshelf.spinePrefecture([("新潟県", 1), ("石川県", 1), ("石川県", 1)]), "石川")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("新潟県", 1), ("石川県", 1)]), "新潟", "同じ数で先に出た県にならない")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("新潟県", 1), ("石川県", 5)]), "石川", "重みを数えていない")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("北海道", 1)]), "北海道")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("京都府", 1)]), "京都")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("東京都", 1)]), "東京")
        XCTAssertEqual(TripBookshelf.spinePrefecture([("鹿児島県", 1)]), "鹿児島")
        XCTAssertNil(TripBookshelf.spinePrefecture([(nil, 3), ("", 1)]))
        XCTAssertNil(TripBookshelf.spinePrefecture([]))
    }

    /// 投稿した旅: 撮影地の文字に県が無い写真（「兼六園」）は座標から。背は県、読み上げは題のまま
    func testPostedBookSpineShowsPrefecture() throws {
        let trip = postedTrip([try located("a", location: "兼六園", lat: 36.562, lng: 136.662),
                               try located("b", location: "新潟県新潟市", lat: nil, lng: nil),
                               try located("c", location: "ひがし茶屋街", lat: 36.572, lng: 136.666)])
        let book = TripBookshelf.book(trip, resolver: resolver)
        XCTAssertEqual(book.prefecture, "石川")
        XCTAssertEqual(book.spineText, "石川", "背が県名でない")
        XCTAssertEqual(book.title, "兼六園", "題を県名で置き換えた（開いた一冊の題が変わる）")
        XCTAssertTrue(TripBookshelf.spokenLabel(book).contains("兼六園"), "読み上げから題の全部が消えた")
    }

    /// 海外の旅は撮影地の文字の国名（「スペイン」）。国名も県も無ければ今の題に戻る
    func testSpineShowsCountryAbroadOrFallsBackToTitle() throws {
        let barcelona = postedTrip([try located("s", location: "Barcelona (Catalonia, Spain)", lat: 41.403, lng: 2.174),
                                    try located("s2", location: "サグラダ・ファミリア", lat: 41.403, lng: 2.174)],
                                   place: "サグラダ・ファミリア")
        let book = TripBookshelf.book(barcelona, resolver: resolver)
        XCTAssertNil(book.prefecture)
        XCTAssertEqual(book.country, "スペイン")
        XCTAssertEqual(book.spineText, "スペイン", "海外の旅の背が国名でない（実機は「フ︙」だった）")
        XCTAssertEqual(book.title, "サグラダ・ファミリア", "題を国名で置き換えた")
        XCTAssertEqual(TripBookshelf.spineCountry(["Paris, France", "London, United Kingdom", "Nice, France"]), "フランス")
        XCTAssertEqual(TripBookshelf.spineCountry(["イギリス ロンドン", "フランス パリ"]), "イギリス", "同じ数で先の国にならない")
        XCTAssertNil(TripBookshelf.spineCountry(["日本 東京", nil, "山中湖"]), "日本や国名の無い文字を国にした")
        // 県が取れれば県が先（国内の撮影地に「日本」が書いてあっても）
        let kanazawa = postedTrip([try located("k", location: "石川県金沢市, 日本")])
        XCTAssertEqual(TripBookshelf.book(kanazawa, resolver: resolver).spineText, "石川")
        // 国名の無い海外の旅は題のまま（座標から国は引かない）
        let paris = postedTrip([try located("p", location: "パリ", lat: 48.857, lng: 2.352)], place: "パリ")
        XCTAssertEqual(TripBookshelf.book(paris, resolver: resolver).spineText, "パリ", "国名の無い海外の旅が題に戻らない")
        let bare = postedTrip([try located("q", location: nil)], place: "")
        XCTAssertEqual(TripBookshelf.book(bare, resolver: resolver).spineText, TripBookshelf.book(bare, resolver: resolver).title)
    }

    /// 端末の旅: 日の代表点の県を、その日の枚数で重みづけて多い方。代表点が引けなければ地名の文字
    func testDeviceBookSpineShowsPrefecture() {
        func shot(_ id: String, _ lat: Double, _ lng: Double) -> LibraryShot {
            LibraryShot(id: id, date: Date(timeIntervalSince1970: 1_789_000_000), lat: lat, lng: lng)
        }
        let niigata = (0..<2).map { shot("n\($0)", 37.92, 139.04) }
        let hokkaido = (0..<5).map { shot("h\($0)", 43.06, 141.35) }
        let days = [LibraryTrip.Day(key: "2026-09-10", number: 1, month: 9, day: 10, shots: niigata,
                                    center: Photo.Coords(lat: 37.92, lng: 139.04)),
                    LibraryTrip.Day(key: "2026-09-11", number: 2, month: 9, day: 11, shots: hokkaido,
                                    center: Photo.Coords(lat: 43.06, lng: 141.35))]
        let trip = LibraryTrip(id: "d", shots: niigata + hokkaido, start: niigata[0].date, end: hokkaido[0].date,
                               days: days, center: Photo.Coords(lat: 37.92, lng: 139.04), timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        let book = TripBookshelf.book(trip, name: "新潟市", resolver: resolver)
        XCTAssertEqual(book.spineText, "北海道", "枚数の多い日の県にならない")
        XCTAssertEqual(book.title, "新潟市")
        // 座標の県が引けない旅（手がかりが無い）は地名の文字から、それも無ければ題
        XCTAssertEqual(TripBookshelf.book(trip, name: "鹿児島県", resolver: .empty).spineText, "鹿児島")
        XCTAssertEqual(TripBookshelf.book(trip, name: "金沢市", resolver: .empty).spineText, "金沢市")
        // 海外の端末の旅は、地名の文字に国名があれば国名
        XCTAssertEqual(TripBookshelf.book(trip, name: "Barcelona, Spain", resolver: .empty).spineText, "スペイン")
    }

    /// 縦書きで横を向く字は縦の形にする（長音の「ー」は回す、括弧と「…」は縦の形の字）
    func testSpineGlyphsAreVertical() {
        XCTAssertEqual(TripBookshelf.spineGlyph("ー").rotated, true)
        XCTAssertEqual(TripBookshelf.spineGlyph("〜").rotated, true)
        XCTAssertEqual(TripBookshelf.spineGlyph("…").text, "︙")
        XCTAssertEqual(TripBookshelf.spineGlyph("（").text, "︵")
        XCTAssertEqual(TripBookshelf.spineGlyph("金").text, "金")
        XCTAssertEqual(TripBookshelf.spineGlyph("金").rotated, false)
    }

    // MARK: - 並べ方

    /// 年ごとの段。新しい年が上、段の中は新しい旅が先
    func testShelvesAreYearsNewestFirst() throws {
        let books = try [trip("a", year: 2025, month: 4), trip("b", year: 2026, month: 2),
                         trip("c", year: 2026, month: 9), trip("d", year: 2024, month: 12)].map(TripBookshelf.book)
        let shelves = TripBookshelf.shelves(books)
        XCTAssertEqual(shelves.map(\.year), [2026, 2025, 2024])
        XCTAssertEqual(shelves[0].books.map(\.id), ["posted-c", "posted-b"])
        XCTAssertEqual(shelves[0].books.map(\.month), [9, 2])
    }

    /// 幅に入るだけ並べて折り返す（30冊でも段からはみ出さない）
    func testRowsWrapToTheWidth() {
        XCTAssertEqual(TripBookshelf.rows(widths: [30, 30, 30], available: 100, gap: 3), [[0, 1, 2]])
        XCTAssertEqual(TripBookshelf.rows(widths: [30, 30, 30, 30], available: 100, gap: 3), [[0, 1, 2], [3]])
        XCTAssertEqual(TripBookshelf.rows(widths: [], available: 100), [])
        // 1冊が幅より太くても、その1冊で1段（消えない）
        XCTAssertEqual(TripBookshelf.rows(widths: [120, 20], available: 100), [[0], [1]])
        let widths = (0..<30).map { TripBookshelf.spineWidth(photos: $0 * 3) }
        let rows = TripBookshelf.rows(widths: widths, available: 358)
        XCTAssertEqual(rows.flatMap { $0 }, Array(0..<30), "並びが崩れた")
        for row in rows {
            let used = row.map { widths[$0] }.reduce(0, +) + Double(row.count - 1) * TripBookshelf.spineGap
            XCTAssertLessThanOrEqual(used, 358)
        }
    }

    /// 投稿の旅と端末の旅は別の id（同じ id の旅があっても棚で重ならない）
    func testPostedAndDeviceBooksHaveDistinctIds() throws {
        let posted = TripBookshelf.book(try trip("x", year: 2026, month: 1))
        XCTAssertEqual(posted.id, "posted-x")
        XCTAssertFalse(posted.isDevice)
        XCTAssertNil(posted.name)
    }

    // MARK: - 地の色・読み上げ

    /// 読み上げは「旅、題、年月、枚数」と印（色だけで言わない）。中黒で区切らない
    func testSpokenLabelSaysTheMarks() throws {
        let book = TripBookshelf.book(try trip("p", year: 2026, month: 9, photos: 3, isPrivate: true))
        let label = TripBookshelf.spokenLabel(book)
        XCTAssertTrue(label.hasPrefix(L("旅、金沢、2026年9月", "Trip, 金沢, September 2026")), label)
        XCTAssertTrue(label.contains(L("自分だけ", "Only you")))
        XCTAssertFalse(label.contains(L("端末の中だけ", "On this iPhone only")))
        XCTAssertFalse(label.contains("・") || label.contains("·"), label)
    }

    /// 端末の旅を棚に出す判断は1か所（同じ旅を2冊にしない・枝 post-nudges-710 をまとめるときにここを替える）
    func testDeviceTripShelfGateIsOnePlace() throws {
        let shelf = try source("Features/Trips/TripShelf.swift")
        XCTAssertTrue(shelf.contains("deviceBooks.filter(TripBookshelf.showsOnShelf)"))
        let rule = try source("Core/Text/TripBookshelf.swift")
        XCTAssertTrue(rule.contains("trip.postedCount == 0"), "一部だけ投稿した旅を端末の旅として出している")
        // 振る舞い: 1枚でも投稿した旅は端末の背表紙にしない（投稿した旅として並ぶ・同じ旅を2冊にしない）
        let trip = LibraryTrip(id: "t", shots: [], start: Date(), end: Date(), days: [], center: nil, timeZone: .current)
        XCTAssertTrue(TripBookshelf.showsOnShelf(trip))
        XCTAssertFalse(TripBookshelf.showsOnShelf(LibraryTrips.keeping(trip, shots: [], postedCount: 1)),
                       "一部だけ投稿した旅が端末の旅としても並ぶ（同じ旅が2冊）")
    }

    // MARK: - 日のページを左右でめくる

    /// 🔴 背の県を写真の並びで引く（同じ撮影地の文字は1度だけ調べる・2026-12-09 本棚が出た直後の主の糸の塞がり）。
    /// 答えは1枚ずつ引いたのと同じ
    func testPrefecturesOfPhotosMatchOneByOne() throws {
        let photos = [try located("a", location: "兼六園", lat: 36.562, lng: 136.662),
                      try located("b", location: "新潟県新潟市", lat: nil, lng: nil),
                      try located("c", location: "兼六園", lat: 37.92, lng: 139.04),
                      try located("d", location: "Sapporo, Hokkaido", lat: nil, lng: nil),
                      try located("e", location: "東京都千代田区", lat: nil, lng: nil),
                      try located("f", location: nil, lat: 31.6, lng: 130.56),
                      try located("g", location: "ひがし茶屋街", lat: nil, lng: nil)]
        XCTAssertEqual(resolver.prefectures(of: photos), photos.map { resolver.prefecture(of: $0) })
        XCTAssertEqual(PrefectureResolver.prefecture(inText: "東京都の京都料理"), "東京都", "東京都の中の京都を当てた")
        XCTAssertEqual(PrefectureResolver.prefecture(inText: "京都の夜"), "京都府")
        XCTAssertEqual(PrefectureResolver.prefecture(inText: "Miyagi Prefecture"), "宮城県")
        XCTAssertEqual(TripBookshelf.spineCountry(["Paris, France", "Paris, France", "London, United Kingdom"]), "フランス")
    }
}
