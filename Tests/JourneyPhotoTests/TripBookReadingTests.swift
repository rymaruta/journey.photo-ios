import XCTest
@testable import JourneyPhoto

/// 開いた一冊を読む形の決まり（札 #859・2026-12-09 owner 承認・`TripBookReading`）。
/// 表紙の題の折り方・数字の段・2枚並び・上のバー・いまの日の表示・終わりの所の前と次の一冊を、値で見張る
final class TripBookReadingTests: XCTestCase, TripShelfFixture {

    private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

    /// 写真の見本（寸法・題・本文・曲・撮影地を選べる）
    private func shot(_ id: String, date: String = "2026-11-03", place: String? = "金沢", width: Int? = nil, height: Int? = nil,
                      title: String? = nil, body: String? = nil, song: Bool = false,
                      user: String = "owner", name: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"\(user)\"", "\"date\":\"\(date)\""]
        if let place { fields.append("\"location\":\"\(place)\"") }
        if let width, let height { fields.append("\"width\":\(width),\"height\":\(height)") }
        if let title { fields.append("\"title\":\"\(title)\"") }
        if let body { fields.append("\"description\":\"\(body)\"") }
        if let name { fields.append("\"displayName\":\"\(name)\"") }
        if song {
            fields.append(#""song":{"title":"夜の散歩","artist":"旅の音","previewUrl":"https://audio.example/p.m4a"}"#)
        }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func portrait(_ id: String, date: String = "2026-11-03") throws -> Photo {
        try shot(id, date: date, width: 900, height: 1200)
    }

    // MARK: - 表紙の題

    /// 🔴 括弧の前で折り、括弧の中では折らない（「新倉山浅間公園／（忠霊塔）」）。印を除けば元の題のまま
    func testCoverTitleBreaksBeforeBracketsOnly() {
        let title = TripBookReading.coverTitle("新倉山浅間公園（忠霊塔）")
        XCTAssertEqual(title, "新倉山浅間公園\u{200B}（\u{2060}忠\u{2060}霊\u{2060}塔\u{2060}）")
        XCTAssertEqual(title.filter { $0 != TripBookReading.breakHere && $0 != TripBookReading.noBreak }, "新倉山浅間公園（忠霊塔）")
        // 括弧の後ろは今までどおり（折らない印を付けない）
        XCTAssertEqual(TripBookReading.coverTitle("蔵王（宮城）の朝"), "蔵王\u{200B}（\u{2060}宮\u{2060}城\u{2060}）の朝")
        // 括弧の無い題・題の頭の括弧（前で折る所が無い）
        XCTAssertEqual(TripBookReading.coverTitle("金沢"), "金沢")
        XCTAssertEqual(TripBookReading.coverTitle("（仮）旅"), "（\u{2060}仮\u{2060}）旅")
        // 閉じない括弧は終わりまで1つの塊
        XCTAssertEqual(TripBookReading.coverTitle("白川郷（合掌"), "白川郷\u{200B}（\u{2060}合\u{2060}掌")
        XCTAssertEqual(TripBookReading.coverTitleLines, 2, "表紙の題は2行まで")
    }

    // MARK: - 数字の段

    /// 🔴 いつも3つ。距離が出せない旅は3つ目を日数（日帰りは「1」「日」「日帰り」）
    func testFiguresAreAlwaysThree() {
        let withDistance = TripBookReading.figures(photos: 24, places: 6, distance: 128.4, days: 3)
        XCTAssertEqual(withDistance.map(\.value), ["24", "6", "128"])
        XCTAssertEqual(withDistance[2].unit, "km")
        XCTAssertEqual(withDistance[2].label, L("移動（直線）", "Distance (straight)"))

        let noDistance = TripBookReading.figures(photos: 24, places: 6, distance: nil, days: 3)
        XCTAssertEqual(noDistance.count, 3, "距離が出せない旅で3つ目が空いた")
        XCTAssertEqual(noDistance[2], TripBookReading.Figure(value: "3", unit: L("日間", "days"), label: L("日数", "Days")))

        let dayTrip = TripBookReading.figures(photos: 1, places: 1, distance: nil, days: 1)
        XCTAssertEqual(dayTrip[2], TripBookReading.Figure(value: "1", unit: L("日", "day"), label: L("日帰り", "Day trip")))
        // 丸めて 0 km も距離として出さない（`TripBook.showsDistance`）
        XCTAssertEqual(TripBookReading.figures(photos: 2, places: 1, distance: 0.2, days: 2)[2].label, L("日数", "Days"))
        XCTAssertEqual(noDistance[0].label, L("枚", "Photos"))
        XCTAssertEqual(noDistance[1].label, L("撮影地", "Places"))
    }

    /// 端末の一冊も3つ（枚・日数・移動）。距離が無ければ撮った日の数
    func testDeviceFiguresAreAlwaysThree() {
        let moved = TripBookReading.deviceFigures(photos: 40, distance: 52, days: 2, shotDays: 2)
        XCTAssertEqual(moved.map(\.value), ["40", "2", "52"])
        let still = TripBookReading.deviceFigures(photos: 8, distance: nil, days: 1, shotDays: 1)
        XCTAssertEqual(still.count, 3)
        XCTAssertEqual(still[1].label, L("日帰り", "Day trip"))
        XCTAssertEqual(still[2].label, L("撮った日", "Days shot"))
    }

    /// 端末の写真の移動は、1km 未満の揺れを足さない
    func testDeviceDistanceIgnoresJitter() throws {
        let a = Photo.Coords(lat: 35.0, lng: 135.0)
        let jitter = Photo.Coords(lat: 35.001, lng: 135.001)   // 約 140m
        let far = Photo.Coords(lat: 35.1, lng: 135.0)          // 約 11km
        XCTAssertNil(TripBookReading.deviceDistance([]))
        XCTAssertNil(TripBookReading.deviceDistance([a, jitter, a]), "同じ所の揺れを移動に数えた")
        let moved = try XCTUnwrap(TripBookReading.deviceDistance([a, jitter, far]))
        XCTAssertEqual(moved, TravelDistance.kilometers(from: a, to: far), accuracy: 0.001)
    }

    /// 🔴 距離が出せない旅は ROUTE の行を出さない（「ROUTE —」を出さない）
    func testRouteLineOnlyWithDistance() {
        XCTAssertNil(TripBookReading.routeLine(nil))
        XCTAssertNil(TripBookReading.routeLine(0.3))
        XCTAssertEqual(TripBookReading.routeLine(128), "ROUTE\u{2002}128 km")
    }

    // MARK: - 写真の並び

    /// 🔴 題も文も曲も無い縦長が2枚続くときだけ並べる。2枚並びは続けて1段まで（次は大きい1枚）
    func testPairsOnlyPlainPortraitsAndNeverTwoInARow() {
        let plain = TripBookReading.PageItem(portrait: true, plain: true)
        let titled = TripBookReading.PageItem(portrait: true, plain: false)
        let wide = TripBookReading.PageItem(portrait: false, plain: true)
        XCTAssertEqual(TripBookReading.slots([plain, plain]), [.pair(0, 1)])
        XCTAssertEqual(TripBookReading.slots([plain, plain, plain, plain]), [.pair(0, 1), .single(2), .single(3)],
                       "2枚並びが続いて格子に見える")
        XCTAssertEqual(TripBookReading.slots([plain, plain, plain, plain, plain]), [.pair(0, 1), .single(2), .pair(3, 4)])
        XCTAssertEqual(TripBookReading.slots([titled, plain]), [.single(0), .single(1)], "題のある写真は1枚ずつ大きく")
        XCTAssertEqual(TripBookReading.slots([plain, wide, plain]), [.single(0), .single(1), .single(2)], "横長を並べた")
        XCTAssertEqual(TripBookReading.slots([plain]), [.single(0)])
        XCTAssertEqual(TripBookReading.slots([]), [])
    }

    /// 写真の性質: 寸法の分からない写真・正方形に近い写真は並べない。題・本文・曲のどれかがあれば並べない
    func testItemOfPhoto() throws {
        XCTAssertEqual(TripBookReading.item(try portrait("p")), .init(portrait: true, plain: true))
        XCTAssertFalse(TripBookReading.item(try shot("u")).portrait, "寸法の分からない写真を縦長とみなした")
        XCTAssertFalse(TripBookReading.item(try shot("s", width: 1000, height: 1050)).portrait, "正方形に近い写真を縦長とみなした")
        XCTAssertFalse(TripBookReading.item(try shot("t", width: 900, height: 1200, title: "朝霧")).plain)
        XCTAssertFalse(TripBookReading.item(try shot("b", width: 900, height: 1200, body: "霧が流れた")).plain)
        XCTAssertFalse(TripBookReading.item(try shot("m", width: 900, height: 1200, song: true)).plain)
        XCTAssertEqual(TripBookReading.item(TripBookReading.PixelSize(width: 3024, height: 4032)), .init(portrait: true, plain: true))
        XCTAssertFalse(TripBookReading.item(nil).portrait)
    }

    /// 行: 見出しの下は 0、写真どうし 28、2枚並びの上下 18、日の間 56。並べた行の id は重ならない
    func testPageRowsWithPairs() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try shot("a", title: "朝霧の兼六園"),
            try portrait("b"), try portrait("c"),
            try portrait("d"),
            try shot("e", date: "2026-11-04", place: "白山"),
        ], timeZone: tokyo).first)
        let rows = TripBook.pageRows(of: TripBook.days(of: trip))
        XCTAssertEqual(rows.map(\.id), ["day-1", "photo-a", "pair-b-c", "photo-d", "day-2", "photo-e"])
        XCTAssertEqual(rows.map(\.topSpacing), [0, 0, 18, 18, 56, 0])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count)
        XCTAssertEqual(TripBook.pageSpacing, 28)
        if case .pair(let left, let right) = rows[2].kind {
            XCTAssertEqual([left.id, right.id], ["b", "c"])
        } else {
            XCTFail("3行目は2枚並び")
        }
    }

    /// 端末の一冊も同じ並べ方（寸法で縦長を見分ける・寸法の分からない写真は1枚）
    func testDeviceRowsUseTheSameRule() {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 3))!
        let shots = ["a", "b", "c"].map { LibraryShot(id: $0, date: date, lat: 35, lng: 135) }
        let day = LibraryTrip.Day(key: "2026-11-03", number: 1, month: 11, day: 3, shots: shots, center: nil)
        let tall = TripBookReading.PixelSize(width: 3024, height: 4032)
        let rows = TripBookReading.deviceRows([day], sizes: ["a": tall, "b": tall])
        XCTAssertEqual(rows.map(\.id), ["day-2026-11-03", "pair-a-b", "shot-c"])
        XCTAssertEqual(rows.map(\.topSpacing), [0, 0, 18])
        XCTAssertEqual(TripBookReading.deviceRows([day], sizes: [:]).map(\.id), ["day-2026-11-03", "shot-a", "shot-b", "shot-c"])
        XCTAssertEqual(TripBookReading.monthDay(day), "11.03")
        XCTAssertEqual(TripBookReading.ratio(nil), 4.0 / 3.0)
        XCTAssertEqual(TripBookReading.ratio(tall), 0.75)
    }

    // MARK: - 上のバー

    /// 🔴 表紙の字の塊がバーの下端の 24pt 手前に来てから地と題を出し始め、届いたら出し切る。動きを減らす設定では 0 か 1
    func testBarOpacityFollowsTheCoverTitle() {
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 300, reduceMotion: false), 0, "表紙が見えている間に題を出した")
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 24, reduceMotion: false), 0)
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 12, reduceMotion: false), 0.5)
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 0, reduceMotion: false), 1)
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: -400, reduceMotion: false), 1)
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 20, reduceMotion: false), 0.2, "0.1 刻みにしていない")
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 20, reduceMotion: true), 0)
        XCTAssertEqual(TripBookReading.barOpacity(titleTop: 6, reduceMotion: true), 1, "動きを減らす設定で途中の濃さを出した")
    }

    // MARK: - いまの日の表示

    /// 🔴 過ぎた見出しのうちいちばん後の日。見出しが近い間と、終わりの所では出さない
    func testPillDay() {
        XCTAssertEqual(TripBookReading.zone(headerTop: 400), .below)
        XCTAssertEqual(TripBookReading.zone(headerTop: 60), .near)
        XCTAssertEqual(TripBookReading.zone(headerTop: -30), .near)
        XCTAssertEqual(TripBookReading.zone(headerTop: -200), .passed)
        XCTAssertNil(TripBookReading.pillDay(zones: [:], endNear: false), "表紙を読んでいる間に出した")
        XCTAssertNil(TripBookReading.pillDay(zones: [1: .below], endNear: false))
        XCTAssertEqual(TripBookReading.pillDay(zones: [1: .passed, 2: .below], endNear: false), 1)
        XCTAssertEqual(TripBookReading.pillDay(zones: [1: .passed, 2: .passed, 3: .below], endNear: false), 2)
        XCTAssertNil(TripBookReading.pillDay(zones: [1: .passed, 2: .near], endNear: false), "日の見出しが近いのに出した")
        XCTAssertNil(TripBookReading.pillDay(zones: [1: .passed], endNear: true), "終わりの所で出した")
        XCTAssertTrue(TripBookReading.endIsNear(endTop: 200))
        XCTAssertFalse(TripBookReading.endIsNear(endTop: 900))
    }

    /// 撮影地の無い日は、地名の代わりに日付（SF の等幅数字で出す印）
    func testPillShowsDateWithoutPlace() {
        XCTAssertEqual(TripBookReading.pill(day: 1, place: "金沢", monthDay: "11.03"),
                       .init(day: L("1日目", "DAY 1"), label: "金沢", isDate: false))
        XCTAssertEqual(TripBookReading.pill(day: 2, place: "", monthDay: "11.21"),
                       .init(day: L("2日目", "DAY 2"), label: "11.21", isDate: true))
    }

    /// 読んでいる所: 見出しの居場所が替わったときだけ表示を替える（near で下げ、終わりで下げる）
    @MainActor
    func testReadingModelPill() {
        let model = TripBookReadingModel()
        let first = TripBookReading.pill(day: 1, place: "金沢", monthDay: "11.03")
        let second = TripBookReading.pill(day: 2, place: "白山", monthDay: "11.04")
        model.pills = [1: first, 2: second]
        XCTAssertNil(model.pill)
        model.header(1, zone: .passed)
        XCTAssertEqual(model.pill, first)
        model.header(2, zone: .near)
        XCTAssertNil(model.pill)
        model.header(2, zone: .passed)
        XCTAssertEqual(model.pill, second)
        model.end(near: true)
        XCTAssertNil(model.pill)
        model.setBar(0.4)
        XCTAssertEqual(model.barOpacity, 0.4)
    }

    // MARK: - 終わりの所

    func testColophonNote() {
        XCTAssertEqual(TripBookReading.colophonNote(byUploadDate: false),
                       L("同じ旅で撮った写真から、自動でまとまった一冊です", "Put together from photos of the same trip"))
        XCTAssertEqual(TripBookReading.colophonNote(byUploadDate: true),
                       L("投稿した日でまとめた一冊です", "Put together by the day you posted"))
    }

    /// 🔴 前と次の一冊は撮った順の前後。人の一冊では、自分だけの一冊（と端末の一冊）を飛ばす
    func testNeighborsFollowTheShelfAndSkipPrivateForOthers() throws {
        let books = [
            TripBookshelf.book(try trip("jan", year: 2026, month: 1)),
            TripBookshelf.book(try trip("mar", year: 2026, month: 3, isPrivate: true)),
            TripBookshelf.book(try trip("may", year: 2026, month: 5)),
            TripBookshelf.book(try trip("sep", year: 2025, month: 9)),
        ]
        let mine = TripBookReading.neighbors(of: "posted-may", in: books, isMine: true)
        XCTAssertEqual(mine.previous?.id, "posted-mar")
        XCTAssertNil(mine.next, "いちばん新しい一冊に次がある")
        let theirs = TripBookReading.neighbors(of: "posted-may", in: books, isMine: false)
        XCTAssertEqual(theirs.previous?.id, "posted-jan", "人の一冊で自分だけの一冊を出した")
        let oldest = TripBookReading.neighbors(of: "posted-sep", in: books, isMine: false)
        XCTAssertNil(oldest.previous)
        XCTAssertEqual(oldest.next?.id, "posted-jan", "年をまたいで並んでいない")
        let missing = TripBookReading.neighbors(of: "posted-none", in: books, isMine: true)
        XCTAssertNil(missing.previous)
        XCTAssertNil(missing.next)
    }

    // MARK: - 一冊の中身

    /// 開いた一冊の中身: 距離の出せない旅は ROUTE の行を出さず、数字の3つ目が日数。日の id と表示の中身がそろう
    func testSummaryOfATripWithoutDistance() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try shot("a", place: "金沢"), try shot("b", date: "2026-11-04", place: "白山"),
            try shot("c", date: "2026-11-05", place: "福井"),
        ], timeZone: tokyo).first)
        let summary = TripBookReading.summary(of: trip)
        XCTAssertNil(summary.distance)
        XCTAssertNil(summary.routeLine)
        XCTAssertEqual(summary.figures.map(\.value), ["3", "3", "3"])
        XCTAssertEqual(summary.stops.map(\.place), ["金沢", "白山", "福井"])
        XCTAssertEqual(summary.dayIDs, ["day-1", "day-2", "day-3"])
        XCTAssertEqual(summary.pills[2]?.label, "白山")
        XCTAssertEqual(summary.rows.first?.id, TripBookPageFlip.headerID(day: 1), "日めくりの id と行の id が食い違う")
    }

    /// たどった場所の点は上限まで（最初と最後は残す）
    func testSummaryCapsRouteStops() throws {
        let places = ["金沢", "白山", "福井", "敦賀", "小浜", "舞鶴", "天橋立", "城崎"]
        let photos = try places.enumerated().map { try shot("p\($0.offset)", place: $0.element) }
        let trip = try XCTUnwrap(TripBook.trips(from: photos, timeZone: tokyo).first)
        let stops = TripBookReading.summary(of: trip).stops
        XCTAssertEqual(stops.count, TripBookReading.routeStopLimit)
        XCTAssertEqual(stops.first?.place, "金沢")
        XCTAssertEqual(stops.last?.place, "城崎")
    }

    // MARK: - ほかの人の一冊

    /// 表紙の下の持ち主: 写真の持ち主と、写真に添えられた名前
    func testOwnerOfOthersBook() throws {
        let trip = try XCTUnwrap(TripBook.trips(from: [
            try shot("a", user: "mika"), try shot("b", user: "mika", name: "mika_trip"),
        ], timeZone: tokyo).first)
        let owner = try XCTUnwrap(TripBookView.owner(of: trip))
        XCTAssertEqual(owner.userId, "mika")
        XCTAssertEqual(owner.name, "mika_trip")
    }

    // MARK: - 写真の下の字

    /// 写真のすぐ下の字は、題・本文・撮影情報・段の頭と違う撮影地・曲のどれかがあるときだけ
    func testCaptionOnlyWhenThereIsSomething() throws {
        XCTAssertFalse(TripBookView.hasCaption(try shot("a", place: "金沢"), dayPlace: "金沢"))
        XCTAssertTrue(TripBookView.hasCaption(try shot("b", place: "ひがし茶屋街"), dayPlace: "金沢"))
        XCTAssertTrue(TripBookView.hasCaption(try shot("c", title: "朝霧"), dayPlace: "金沢"))
        XCTAssertTrue(TripBookView.hasCaption(try shot("d", song: true), dayPlace: "金沢"))
        XCTAssertNil(TripBookView.extraPlace(try shot("e", place: " 金沢 "), dayPlace: "金沢"), "同じ地名をくり返した")
    }
}
