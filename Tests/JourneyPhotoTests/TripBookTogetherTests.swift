import XCTest
@testable import JourneyPhoto

/// みんなの一冊（`TripBookTogether`・2026-12-14 板 頁23 案4）
final class TripBookTogetherTests: XCTestCase {

    private func photo(_ id: String, owner: String, date: String? = nil, exif: String? = nil,
                       createdAt: String? = nil, name: String? = nil) throws -> Photo {
        var row: [String: Any] = ["id": id, "src": "https://x/\(id).jpg", "userId": owner]
        if let date { row["date"] = date }
        if let exif { row["exif"] = ["dateTimeOriginal": exif] }
        if let createdAt { row["createdAt"] = createdAt }
        if let name { row["displayName"] = name }
        let data = try JSONSerialization.data(withJSONObject: row)
        return try JSONDecoder.api.decode(Photo.self, from: data)
    }

    private func member(_ id: String, _ name: String, in inBook: Bool, deleted: Bool? = nil) -> TripBookTogether.Member {
        TripBookTogether.Member(id: id, name: name, deleted: deleted, inBook: inBook)
    }

    // MARK: - 答えを読む

    func testDecodesServerShape() throws {
        let json = #"""
        {"members":[{"id":"u1","name":"わたし","owner":true,"in":true},{"id":"u2","name":"あお","in":false},{"broken":1}],
         "photos":[{"id":"p1","src":"https://x/p1.jpg","userId":"u1","date":"2027-04-03"},{"id":7}],
         "startDate":"2027-04-03","endDate":"2027-04-04"}
        """#
        let book = try JSONDecoder.api.decode(TripBookTogether.Book.self, from: Data(json.utf8))
        XCTAssertEqual(book.members.map(\.id), ["u1", "u2"], "読めない仲間の行だけ落とす")
        XCTAssertEqual(book.members.map(\.inBook), [true, false], "`in` を読む")
        XCTAssertEqual(book.photos.map(\.id), ["p1"], "読めない写真の行だけ落とす")
        XCTAssertTrue(book.isIn("u1"))
        XCTAssertFalse(book.isIn("u2"))
        XCTAssertFalse(book.isIn(nil))
        XCTAssertTrue(book.hasDates)
    }

    func testNoDates() throws {
        let json = #"{"members":[],"photos":[],"startDate":null,"endDate":null}"#
        let book = try JSONDecoder.api.decode(TripBookTogether.Book.self, from: Data(json.utf8))
        XCTAssertFalse(book.hasDates)
        XCTAssertTrue(TripBookTogether.days(book.photos, startDate: nil, endDate: nil).isEmpty)
    }

    // MARK: - 写真の日

    func testDayPrefersShotDayThenUploadDayInJapanTime() throws {
        XCTAssertEqual(TripBookTogether.day(of: try photo("a", owner: "u", date: "2027-04-03")), "2027-04-03")
        XCTAssertEqual(TripBookTogether.day(of: try photo("b", owner: "u", exif: "2027:04:04 08:21:05")), "2027-04-04")
        // 撮影日の無い写真は、投稿した日を日本時間で数える（UTC の 4/3 22:00 は日本の 4/4）
        XCTAssertEqual(TripBookTogether.day(of: try photo("c", owner: "u", createdAt: "2027-04-03T22:00:00.000Z")), "2027-04-04")
        XCTAssertNil(TripBookTogether.day(of: try photo("d", owner: "u")))
    }

    // MARK: - 日ごとに分ける

    func testDaysGroupInOrderWithPlanDayNumbers() throws {
        let photos = [
            try photo("a2", owner: "u2", date: "2027-04-04"),
            try photo("a1", owner: "u2", date: "2027-04-03"),
            try photo("m1", owner: "u1", date: "2027-04-03"),
            try photo("out", owner: "u1", date: "2027-04-10"),
        ]
        let days = TripBookTogether.days(photos, startDate: "2027-04-03", endDate: "2027-04-05")
        XCTAssertEqual(days.map(\.ymd), ["2027-04-03", "2027-04-04"], "日の古い順・旅の日付の外は入れない")
        XCTAssertEqual(days[0].photos.map(\.id), ["a1", "m1"], "日の中はサーバーの並びのまま")
        XCTAssertEqual(days[0].heading, "1日目\u{2002}2027年4月3日", "見出しは日程と同じ形（年はいつも付ける）")
        XCTAssertEqual(days[1].heading, "2日目\u{2002}2027年4月4日")
    }

    func testOneDayTripUsesEitherDate() throws {
        let photos = [try photo("a", owner: "u", date: "2027-04-03")]
        XCTAssertEqual(TripBookTogether.days(photos, startDate: "2027-04-03", endDate: nil).map(\.ymd), ["2027-04-03"])
        XCTAssertEqual(TripBookTogether.days(photos, startDate: nil, endDate: "2027-04-03").map(\.ymd), ["2027-04-03"])
        XCTAssertTrue(TripBookTogether.days(photos, startDate: "2027-04-05", endDate: "2027-04-03").isEmpty, "逆さの日付は並べない")
    }

    func testScopeMineIsOnlyMyPhotos() throws {
        let book = TripBookTogether.Book(members: [], photos: [
            try photo("a", owner: "u2", date: "2027-04-03"),
            try photo("m", owner: "u1", date: "2027-04-03"),
        ], startDate: "2027-04-03", endDate: "2027-04-03")
        XCTAssertEqual(TripBookTogether.photos(book, scope: .all, me: "u1").map(\.id), ["a", "m"])
        XCTAssertEqual(TripBookTogether.photos(book, scope: .mine, me: "u1").map(\.id), ["m"])
        XCTAssertTrue(TripBookTogether.photos(book, scope: .mine, me: nil).isEmpty, "ログインしていなければ自分の写真は無い")
    }

    // MARK: - まだ入れていない仲間

    func testWaitingLine() {
        XCTAssertEqual(TripBookTogether.waitingLine([member("u1", "わたし", in: false), member("u2", "あお", in: false)], me: "u1"),
                       "あおさんは、まだ写真を入れていません。入れるかどうかは本人が決めます。",
                       "自分は数えない")
        XCTAssertNil(TripBookTogether.waitingLine([member("u1", "わたし", in: false), member("u2", "あお", in: true)], me: "u1"))
        XCTAssertNil(TripBookTogether.waitingLine([member("u2", "あお", in: false, deleted: true)], me: "u1"), "退会した人は数えない")
        let many = (2...6).map { member("u\($0)", "人\($0)", in: false) }
        XCTAssertEqual(TripBookTogether.waitingLine(many, me: "u1"),
                       "人2さん、人3さん、人4さん、ほか2人は、まだ写真を入れていません。入れるかどうかは本人が決めます。",
                       "4人目からは数でまとめる")
    }

    // MARK: - 言葉の決まり

    func testWordingRules() {
        let texts = [TripBookTogether.title, TripBookTogether.tabTitle, TripBookTogether.joinButton, TripBookTogether.leaveButton,
                     TripBookTogether.joinNote, TripBookTogether.inLine, TripBookTogether.othersNote, TripBookTogether.noDates,
                     TripBookTogether.emptyAll, TripBookTogether.emptyMine, TripBookTogether.joinFailed, TripBookTogether.offlineNote,
                     TripBookTogether.scopeName(.all), TripBookTogether.scopeName(.mine)]
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("·"), "中黒で区切らない: \(text)")
            XCTAssertFalse(text.contains("捨て"), text)
            XCTAssertFalse(text.contains("この場所"), text)
        }
    }

    // MARK: - 置き場

    /// 写真の切り替えは、共有したプランの4つめ（今ある3つの位置は動かさない）。押すと一冊の画面を出す
    func testTabIsFourthAndOpensPane() throws {
        let strip = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripShareViews.swift")
        let money = try XCTUnwrap(strip.range(of: "id: \"tripShare.tab.money\""))
        let book = try XCTUnwrap(strip.range(of: "id: \"tripShare.tab.book\""))
        XCTAssertLessThan(money.lowerBound, book.lowerBound)
        let detail = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripPlanDetailView.swift")
        XCTAssertTrue(detail.contains("tab.wrappedValue == .book, plan.share != nil"), "共有したプランだけ")
        XCTAssertTrue(detail.contains("TripBookTogetherPane(planId: planId, me: auth.userId)"))
    }

    /// 写真を押すと写真の詳細（保存やストーリーを撮った人だけに出す決まりは、写真の詳細が持つ）
    func testPhotoOpensDetailOnly() throws {
        let pane = try AppSources.text("Sources/JourneyPhoto/Features/Trips/TripBookTogetherPane.swift")
        XCTAssertTrue(pane.contains("PhotoDetailView(photo: photo, context: day.photos)"))
        for forbidden in ["ShareLink", "UIImageWriteToSavedPhotosAlbum", "PHPhotoLibrary", "StoryComposer"] {
            XCTAssertFalse(pane.contains(forbidden), "一冊の画面から人の写真を保存や共有しない: \(forbidden)")
        }
    }
}
