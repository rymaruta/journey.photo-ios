import XCTest
@testable import JourneyPhoto

/// 探すの言葉の揺れ（`SearchFold`）と、0件のときの「もしかして」（`SpotSuggest`）。最高の案「新しい案」2・2026-12-21
final class SearchFoldTests: XCTestCase {

    private func spot(_ slug: String, name: String, reading: String? = nil) throws -> OfficialSpot {
        var json = "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name)\",\"stage\":\"review\""
        if let reading { json += ",\"reading\":\"\(reading)\"" }
        json += "}"
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(json.utf8))
    }

    private func photo(_ obj: [String: Any]) throws -> Photo {
        var o = obj
        o["src"] = "https://example.com/\(obj["id"] ?? "x").jpg"
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: o))
    }

    /// カタカナはひらがなに、「ヶ」「ヵ」は「け」「か」に。長音と濁点はそのまま
    func testKana() {
        XCTAssertEqual(SearchFold.kana("キヨミズデラ"), "きよみずでら")
        XCTAssertEqual(SearchFold.kana("霞ヶ浦"), SearchFold.kana("霞ケ浦"))
        XCTAssertEqual(SearchFold.kana("一ヵ所"), "一か所")
        XCTAssertEqual(SearchFold.kana("ヴェルサイユ"), "ゔぇるさいゆ")
        XCTAssertEqual(SearchFold.kana("スカイツリー"), "すかいつりー")
        XCTAssertEqual(SearchFold.kana("Takaya 高屋"), "Takaya 高屋")
        // 半角カナは全角にしてから（`loose` は `widthInsensitive` を通す）
        XCTAssertEqual(SearchFold.loose("ｷﾖﾐｽﾞ"), "きよみず")
    }

    /// 観光スポットは読み（ひらがな）にカタカナで当たり、「ヶ」と「ケ」の違いでも当たる
    func testSpotIndexFoldsKana() throws {
        let spots = [
            try spot("kiyomizu", name: "清水寺", reading: "きよみずでら"),
            try spot("kasumigaura", name: "霞ケ浦", reading: "かすみがうら"),
        ]
        XCTAssertEqual(OfficialSpotIndex.matches(spots, query: "キヨミズデラ").map(\.slug), ["kiyomizu"])
        XCTAssertEqual(OfficialSpotIndex.matches(spots, query: "霞ヶ浦").map(\.slug), ["kasumigaura"])
        XCTAssertEqual(OfficialSpotIndex.matches(spots, query: "カスミガウラ").map(\.slug), ["kasumigaura"])
    }

    /// 写真はカタカナとひらがな、空白の違いで外れない。欄をまたいでは当たらない
    func testPhotoQueryFoldsKanaAndSpaces() throws {
        let photos = [
            try photo(["id": "a", "title": "清水寺の朝", "tags": ["きよみず"]]),
            try photo(["id": "b", "title": "関ヶ原", "location": "岐阜県"]),
            try photo(["id": "c", "title": "朝", "description": "寺"]),
        ]
        XCTAssertEqual(PhotoQuery.match(photos, query: "キヨミズ").map(\.id), ["a"])
        XCTAssertEqual(PhotoQuery.match(photos, query: "清水 寺").map(\.id), ["a"])
        XCTAssertEqual(PhotoQuery.match(photos, query: "関ケ原").map(\.id), ["b"])
        XCTAssertTrue(PhotoQuery.match(photos, query: "朝寺").isEmpty, "題の終わりと説明の頭をまたいで当てない")
    }

    /// 画面から呼ぶ口: 主スレッドの外で数え、語が変わって取り消された回は答えない。前の語の答えは次の語に出さない
    @MainActor
    func testFindAnswersOnlyTheCurrentWord() async throws {
        let spots = [try spot("kinkakuji", name: "金閣寺", reading: "きんかくじ")]
        let found = await SpotSuggest.find(query: "金閣時", spots: spots)
        XCTAssertEqual(found?.spots(for: "金閣時").map(\.slug), ["kinkakuji"])
        XCTAssertEqual(found?.spots(for: "金閣").map(\.slug), [], "前の語の答えを次の語に出した")
        // 打っている途中（待つ間）に取り消されたら、数えずに終わる
        let started = Date()
        let cancelled = Task { await SpotSuggest.find(query: "金閣時", spots: spots, after: .seconds(30)) }
        cancelled.cancel()
        let late = await cancelled.value
        XCTAssertNil(late)
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    /// 「もしかして」: 1字の打ち間違いは出し、まったく別の語は出さない。近い順に3件まで
    func testSuggestCloseNamesOnly() throws {
        let spots = [
            try spot("kinkakuji", name: "金閣寺", reading: "きんかくじ"),
            try spot("ginkakuji", name: "銀閣寺", reading: "ぎんかくじ"),
            try spot("takaya", name: "高屋神社", reading: "たかやじんじゃ"),
        ]
        XCTAssertEqual(SpotSuggest.closest(query: "きんかくぢ", spots: spots).first?.slug, "kinkakuji")
        XCTAssertEqual(SpotSuggest.closest(query: "キンカクジ", spots: spots).first?.slug, "kinkakuji",
                       "カタカナでもそろえてから比べる")
        XCTAssertTrue(SpotSuggest.closest(query: "ネモフィラ", spots: spots).isEmpty)
        XCTAssertTrue(SpotSuggest.closest(query: "金", spots: spots).isEmpty, "1字では出さない")
        XCTAssertLessThanOrEqual(SpotSuggest.closest(query: "かくじ", spots: spots).count, SpotSuggest.limit)
    }
}
