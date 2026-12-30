import XCTest
@testable import JourneyPhoto

/// 探すの案A「場所から探す」（札 #797・2026-12-02）の画面を持たない層の決まり。
/// 札の選び方・9地方と小見出し・候補の並び・季節のチップ・並び替え・戻ったときに残るもの
final class PlaceSearchTests: XCTestCase {

    // MARK: - 見本の観光スポット

    private func spot(_ slug: String, name: String, reading: String? = nil, prefecture: String = "北海道",
                      city: String? = nil, category: String? = nil, lat: Double = 43, lng: Double = 141,
                      stage: String = "published", photo: Bool = false, seasons: [(String, String)] = [],
                      sights: [String]? = nil, seasonKinds: [String]? = nil) throws -> OfficialSpot {
        var fields = ["\"spotId\":\"sp_\(slug)\"", "\"slug\":\"\(slug)\"", "\"name\":\"\(name)\"", "\"stage\":\"\(stage)\"",
                      "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}"]
        if let reading { fields.append("\"reading\":\"\(reading)\"") }
        fields.append("\"region\":{\"prefecture\":\"\(prefecture)\"" + (city.map { ",\"city\":\"\($0)\"" } ?? "") + "}")
        if let category { fields.append("\"category\":\"\(category)\"") }
        if photo {
            fields.append("\"image\":{\"url\":\"https://journey-photo.com/i/\(slug).jpg\",\"author\":\"A\",\"license\":\"CC BY 4.0\"}")
        }
        if !seasons.isEmpty {
            fields.append("\"seasonalGuide\":[" + seasons.map { "{\"season\":\"\($0.0)\",\"text\":\"\($0.1)\"}" }.joined(separator: ",") + "]")
        }
        if let sights { fields.append("\"sights\":[" + sights.map { "\"\($0)\"" }.joined(separator: ",") + "]") }
        // 索引の季節の印（鍵は `seasons`・`OfficialSpot.seasonKinds`）
        if let seasonKinds { fields.append("\"seasons\":[" + seasonKinds.map { "\"\($0)\"" }.joined(separator: ",") + "]") }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(("{" + fields.joined(separator: ",") + "}").utf8))
    }

    /// 試験ごとの控えの置き場（終わったら消す）
    private var suites: [String] = []

    private func defaults() throws -> UserDefaults {
        let suite = "PlaceSearchTests.\(UUID().uuidString)"
        suites.append(suite)
        return try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() {
        for suite in suites { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        suites = []
        super.tearDown()
    }

    // MARK: - 札の形（`PlaceTile`・2026-12-28 owner「写真に字を重ねない」）

    /// 件数の所はいつも何かを出して高さを保つ。読み込み中と読めなかったときに「まだありません」と言わない
    func testPlaceTileCountFace() {
        XCTAssertEqual(PlaceTile.countFace(75, loading: false), .text("75か所"))
        XCTAssertEqual(PlaceTile.countFace(0, loading: false), .text("まだありません"))
        XCTAssertEqual(PlaceTile.countFace(nil, loading: true), .skeleton)
        XCTAssertEqual(PlaceTile.countFace(nil, loading: false), .text("—"), "読めなかった札の件数の所が空く")
    }

    /// 写真の形は板のとおり。字の無い札は、段の見出しに名前と数がある北海道と沖縄だけ
    func testPlaceTileShapesFollowTheBoard() {
        XCTAssertEqual(PlaceTile.Shape.landscape.aspect, 1.5)
        XCTAssertEqual(PlaceTile.Shape.square.aspect, 1)
        XCTAssertEqual(PlaceTile.Shape.band.aspect, 2.6)
        XCTAssertEqual([PlaceTile.Shape.landscape, .square, .band].map(\.showsLabel), [true, true, false])
    }

    // MARK: - 札の選び方（`PlaceTilePicker`）

    /// 月ごとに季節の表から6つ。初めての人（回数なし）でも6つ
    func testPicksSixFromSeasonTable() {
        XCTAssertEqual(PlaceTilePicker.pick(month: 12, counts: [:]), ["北海道", "長野県", "京都府", "沖縄県", "石川県", "東京都"])
        XCTAssertEqual(PlaceTilePicker.pick(month: 4, counts: [:]), ["京都府", "東京都", "奈良県", "青森県", "長野県", "広島県"])
        XCTAssertEqual(PlaceTilePicker.pick(month: 7, counts: [:]), ["北海道", "沖縄県", "長野県", "京都府", "鹿児島県", "東京都"])
        XCTAssertEqual(PlaceTilePicker.pick(month: 10, counts: [:]), ["京都府", "栃木県", "北海道", "長野県", "奈良県", "東京都"])
        for month in 1...12 {
            let picked = PlaceTilePicker.pick(month: month, counts: ["福岡県": 9, "大分県": 4, "宮崎県": 3])
            XCTAssertEqual(picked.count, 6, "\(month)月が6つでない")
            XCTAssertEqual(Set(picked).count, 6, "\(month)月に同じ県が2つ")
        }
    }

    /// 3回以上開いた県を多い順に最大2つ先頭に。重なった県は表から外し、次の県で埋める。2回の県は先にしない
    func testFavoritesComeFirst() {
        XCTAssertEqual(PlaceTilePicker.pick(month: 12, counts: ["福岡県": 3, "大分県": 7, "宮崎県": 5]),
                       ["大分県", "宮崎県", "北海道", "長野県", "京都府", "沖縄県"])
        XCTAssertEqual(PlaceTilePicker.pick(month: 12, counts: ["京都府": 4]),
                       ["京都府", "北海道", "長野県", "沖縄県", "石川県", "東京都"], "重なった県が2つ並んだ")
        XCTAssertEqual(PlaceTilePicker.pick(month: 12, counts: ["福岡県": 2]).first, "北海道", "2回しか見ていない県を先にした")
        XCTAssertEqual(PlaceTilePicker.favorites(["パリ": 9]), [], "日本の県でない名前を先にした")
    }

    /// 県を開いた回数は直近60日だけ数え、人ごとに分ける（端末の中だけ）
    func testViewLogCountsLastSixtyDaysPerUser() throws {
        let d = try defaults()
        let log = PrefectureViewLog(defaults: d)
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        log.record("福岡県", userId: "u1", now: now.addingTimeInterval(-61 * 86_400))
        log.record("福岡県", userId: "u1", now: now.addingTimeInterval(-10 * 86_400))
        log.record("福岡県", userId: "u1", now: now)
        log.record("沖縄県", userId: "u2", now: now)
        log.record("パリ", userId: "u1", now: now)
        XCTAssertEqual(log.counts(userId: "u1", now: now), ["福岡県": 2], "60日より前を数えた・別の人を混ぜた")
        XCTAssertEqual(log.counts(userId: "u2", now: now), ["沖縄県": 1])
        log.removeData(for: "u1")
        XCTAssertEqual(log.counts(userId: "u1", now: now), [:])
    }

    // MARK: - 9地方と小見出し（`PrefectureAreas`）

    func testNineAreasCoverEveryPrefectureOnce() {
        XCTAssertEqual(PrefectureAreas.all.map(\.name), ["北海道", "東北", "関東", "中部", "近畿", "中国", "四国", "九州", "沖縄"])
        XCTAssertEqual(PrefectureAreas.all.flatMap(\.prefectures), RegionList.prefectures, "47県を北から1回ずつ並べていない")
        XCTAssertEqual(PrefectureAreas.all.filter(\.isSolo).map(\.name), ["北海道", "沖縄"])
        XCTAssertEqual(PrefectureAreas.area(of: "三重県")?.name, "近畿", "三重県は8地方区分どおり近畿")
        XCTAssertEqual(PrefectureAreas.area(of: "沖縄県")?.name, "沖縄")
        XCTAssertEqual(PrefectureAreas.area(of: "鹿児島県")?.name, "九州")
        XCTAssertNil(PrefectureAreas.area(of: "イヴリーヌ県"))
    }

    /// 全国の一覧の跳ぶチップも同じ9地方（九州と沖縄を分ける・2026-12-02 に地方の表を1つにまとめた）
    func testNationalJumpsSplitKyushuAndOkinawa() {
        let sections = RegionList.prefectures.map { name in
            RegionList.Section(key: .prefecture(name), isCurrent: false, photos: [], spots: [])
        }
        let jumps = SpotPrefectureIndex.jumps(sections).map(\.id)
        XCTAssertTrue(jumps.contains("九州") && jumps.contains("沖縄"), "九州と沖縄が1つのチップ: \(jumps)")
        XCTAssertFalse(jumps.contains { $0.contains("・") })
    }

    /// 「47都道府県」の跳ぶチップの最後は「海外」。いちばん下まで流したら海外に印
    func testCurrentAreaIncludesAbroad() {
        let names = PrefectureAreas.all.map(\.name) + ["abroad"]
        XCTAssertEqual(PrefectureAreas.current(tops: [:], line: 80, atEnd: true, names: names), "abroad")
        XCTAssertEqual(PrefectureAreas.current(tops: ["沖縄": -300, "abroad": 40], line: 80, atEnd: false, names: names), "abroad")
        XCTAssertEqual(PrefectureAreas.current(tops: ["沖縄": 40, "abroad": 400], line: 80, atEnd: false, names: names), "沖縄")
    }

    /// 中部の中は 北陸、甲信越、東海 の小見出し。中部の9県をちょうど1回ずつ
    func testChubuSubareas() throws {
        let chubu = try XCTUnwrap(PrefectureAreas.all.first { $0.name == "中部" })
        XCTAssertEqual(chubu.subareas.map(\.name), ["北陸", "甲信越", "東海"])
        XCTAssertEqual(chubu.subareas.map(\.prefectures), [["富山県", "石川県", "福井県"], ["新潟県", "長野県", "山梨県"],
                                                           ["岐阜県", "静岡県", "愛知県"]])
        XCTAssertEqual(Set(chubu.subareas.flatMap(\.prefectures)), Set(chubu.prefectures))
        XCTAssertEqual(chubu.subareas.flatMap(\.prefectures).count, chubu.prefectures.count)
        XCTAssertTrue(PrefectureAreas.all.filter { $0.name != "中部" }.allSatisfy(\.subareas.isEmpty))
    }

    /// 今見ている地方（跳ぶチップの印）: 上端が線を越えたいちばん下の地方。いちばん下まで流したら沖縄
    func testCurrentAreaFollowsScroll() {
        XCTAssertEqual(PrefectureAreas.current(tops: [:], line: 80, atEnd: false), "北海道")
        XCTAssertEqual(PrefectureAreas.current(tops: ["北海道": -400, "東北": -10, "関東": 300], line: 80, atEnd: false), "東北")
        XCTAssertEqual(PrefectureAreas.current(tops: ["九州": 20, "沖縄": 500], line: 80, atEnd: false), "九州")
        XCTAssertEqual(PrefectureAreas.current(tops: ["九州": 20, "沖縄": 500], line: 80, atEnd: true), "沖縄")
    }

    /// 県の札の写真は47県すべて（2026-12-02 に富山県と鳥取県を足した）。出典のページとライセンスを開ける。
    /// 作者名は途中で切らない。切り抜いた写真は出典に「一部を切り抜き」
    func testPrefectureCoversCarryCredits() {
        XCTAssertEqual(PlaceCover.prefectures.map(\.key), RegionList.prefectures, "47県を北から1枚ずつ持っていない")
        XCTAssertEqual(Set(PlaceCover.prefectures.map(\.asset)).count, 47, "画像の名前が重なった")
        for cover in PlaceCover.prefectures + PlaceCover.sights {
            XCTAssertFalse(cover.author.contains("…"), "作者名が途中で切れている: \(cover.spot)")
            XCTAssertFalse(cover.spot.contains("・"), "「・」で区切っている: \(cover.spot)")
        }
        let toyama = try? XCTUnwrap(PlaceCover.prefecture("富山県"))
        XCTAssertEqual(toyama?.cropped, true)
        XCTAssertTrue(toyama?.credit.hasSuffix(L(" / 一部を切り抜き", " / cropped")) == true, "切り抜いたと書いていない")
        XCTAssertEqual(PlaceCover.prefecture("愛知県")?.credit.contains(L("切り抜き", "cropped")), false, "切り抜いていない写真に書いた")
        XCTAssertTrue(PlaceCover.croppedAssets.isSubset(of: Set((PlaceCover.prefectures + PlaceCover.sights).map(\.asset))),
                      "無い写真を切り抜いたと書いている")
        XCTAssertTrue(PlaceCover.prefectures.allSatisfy { RegionList.prefectures.contains($0.key) })
        for cover in PlaceCover.prefectures + PlaceCover.sights {
            XCTAssertNotNil(cover.pageURL, cover.spot)
            XCTAssertFalse(cover.author.isEmpty, cover.spot)
            if cover.license != "Public domain" { XCTAssertNotNil(cover.licenseURL, "\(cover.spot) \(cover.license)") }
        }
        XCTAssertEqual(PlaceCover.licenseURL("CC BY-SA 4.0")?.absoluteString, "https://creativecommons.org/licenses/by-sa/4.0/")
        XCTAssertEqual(PlaceCover.licenseURL("CC BY 2.5")?.absoluteString, "https://creativecommons.org/licenses/by/2.5/")
        XCTAssertNil(PlaceCover.licenseURL("Public domain"))
        XCTAssertEqual(Set(PlaceCover.sights.map(\.key)), Set(SpotSight.allCases.map(\.rawValue)))
    }

    // MARK: - 読みとローマ字（`KanaRomaji`）

    func testRomaji() {
        XCTAssertEqual(KanaRomaji.romaji("ほっかいどう"), "hokkaidou")
        XCTAssertEqual(KanaRomaji.romaji("きょうと"), "kyouto")
        XCTAssertEqual(KanaRomaji.romaji("しんじゅく"), "shinjuku")
        XCTAssertEqual(KanaRomaji.romaji("さっぽろ"), "sapporo")
        XCTAssertEqual(KanaRomaji.romaji("トットリ"), "tottori", "片仮名を読まない")
        XCTAssertEqual(KanaRomaji.romaji("おたる うんが"), "otaruunga")
        XCTAssertEqual(KanaRomaji.fold("hokkaidou"), KanaRomaji.fold("hokkaido"), "長い音の違いで当たらない")
        XCTAssertEqual(KanaRomaji.fold("Kyouto"), "kyoto")
        XCTAssertEqual(KanaRomaji.hiragana("テレビ塔"), "てれび塔")
        XCTAssertEqual(KanaRomaji.normalized("関ヶ原"), KanaRomaji.normalized("関ケ原"), "「ヶ」と「ケ」を別の字と見た")
        XCTAssertTrue(KanaRomaji.isRomaji("Hokkaido"))
        XCTAssertFalse(KanaRomaji.isRomaji("北海道"))
    }

    // MARK: - 打っている途中の候補（`SearchSuggestions`）

    private func index() throws -> SearchSuggestions.Index {
        SearchSuggestions.Index(spots: [
            try spot("otaru", name: "小樽運河", reading: "おたるうんが", city: "小樽市", category: "運河", photo: true,
                     seasons: [("winter", "雪の夜にガス灯がともる")]),
            try spot("aoiike", name: "白金 青い池", reading: "しろがね あおいいけ", city: "上川郡美瑛町", category: "池"),
            try spot("hokkaidojingu", name: "北海道神宮", reading: "ほっかいどうじんぐう", city: "札幌市中央区"),
            try spot("kiyomizu", name: "清水寺", reading: "きよみずでら", prefecture: "京都府", city: "京都市東山区",
                     photo: true, sights: ["sakura", "koyo"]),
            try spot("enkoji", name: "圓光寺", reading: "えんこうじ", prefecture: "京都府", city: "京都市左京区", sights: ["koyo"]),
            try spot("teien", name: "東京都庭園美術館", reading: "とうきょうとていえんびじゅつかん", prefecture: "東京都", city: "港区"),
            try spot("draft", name: "小樽の下書き", reading: "おたるのしたがき", stage: "review"),
        ])
    }

    /// 「京都」は京都府に当たり、東京都には当たらない
    func testKyotoHitsKyotoPrefectureNotTokyo() throws {
        let r = SearchSuggestions.build("京都", index: try index(), month: 12)
        let prefectures = r.places.filter { $0.city == nil }.map(\.prefecture)
        XCTAssertEqual(prefectures, ["京都府"])
        XCTAssertEqual(r.places.first?.title.bold, "京都")
        XCTAssertEqual(r.places.first?.count, 2)
        XCTAssertFalse(r.places.contains { $0.prefecture == "東京都" }, "「京都」で東京都に当たった")
        XCTAssertTrue(r.places.contains { $0.city == "京都市東山区" }, "市町村の頭で当たらない")
    }

    /// ローマ字で「ちょうどその県」とみなすのは、全部が合うときだけ（頭の4字では組み合わせの段を出さない）
    func testExactPrefectureNeedsWholeRomaji() throws {
        XCTAssertEqual(SearchSuggestions.exactPrefecture("kyoto"), "京都府")
        XCTAssertEqual(SearchSuggestions.exactPrefecture("hokkaido"), "北海道")
        XCTAssertEqual(SearchSuggestions.exactPrefecture("tokyoto"), "東京都")
        XCTAssertNil(SearchSuggestions.exactPrefecture("toky"), "頭の4字で東京都と決めた")
        XCTAssertNil(SearchSuggestions.exactPrefecture("hokk"), "頭の4字で北海道と決めた")
        XCTAssertNil(SearchSuggestions.build("toky aki", index: try index(), month: 12).combo, "途中の字で組み合わせの段を出した")
    }

    /// 「hokkaido」「hokkaidou」「ほっか」「北海」が同じ北海道に当たる
    func testHokkaidoByRomajiKanaKanji() throws {
        let idx = try index()
        for q in ["hokkaido", "hokkaidou", "Hokkaido", "ほっか", "ホッカ", "北海"] {
            XCTAssertEqual(SearchSuggestions.build(q, index: idx, month: 12).places.first?.prefecture, "北海道", q)
        }
        let roman = SearchSuggestions.build("hokkaido", index: idx, month: 12)
        XCTAssertEqual(roman.places.first?.sub?.bold, "hokkaido", "ローマ字の当たった所を太字にしない")
        let kana = SearchSuggestions.build("ほっか", index: idx, month: 12)
        XCTAssertEqual(kana.places.first?.sub?.bold, "ほっか")
        XCTAssertNil(kana.places.first?.title.range, "読みで当たったのに名前を太字にした")
    }

    /// 「ヶ」と「ケ」のどちらで打っても当たる（関ヶ原・霞ケ浦）
    func testSmallKeIsTheSameAsKe() throws {
        let idx = SearchSuggestions.Index(spots: [
            try spot("sekigahara", name: "関ヶ原古戦場", reading: "せきがはらこせんじょう", prefecture: "岐阜県"),
            try spot("kasumigaura", name: "霞ケ浦", reading: "かすみがうら", prefecture: "茨城県"),
        ])
        for (q, slug) in [("関ヶ原", "sekigahara"), ("関ケ原", "sekigahara"), ("霞ヶ浦", "kasumigaura"), ("霞ケ浦", "kasumigaura")] {
            XCTAssertEqual(SearchSuggestions.build(q, index: idx, month: 12).spots.map(\.spot.slug), [slug], q)
        }
    }

    /// 観光スポットは 名前の頭 → 読みの頭 → ローマ字の頭 → 名前の途中 の順。下書きは出さない
    func testSpotOrder() throws {
        let idx = try index()
        let r = SearchSuggestions.build("おた", index: idx, month: 12)
        XCTAssertEqual(r.spots.map(\.spot.slug), ["otaru"], "下書きを候補に出した")
        XCTAssertEqual(r.spots.first?.match, .readingPrefix)
        XCTAssertEqual(r.spots.first?.sub.bold, "おた")

        let pond = SearchSuggestions.build("青い", index: idx, month: 12)
        XCTAssertEqual(pond.spots.first?.match, .nameInside)
        XCTAssertEqual(pond.spots.first?.title.bold, "青い")

        let roman = SearchSuggestions.build("otaru", index: idx, month: 12)
        XCTAssertEqual(roman.spots.map(\.spot.slug), ["otaru"])
        XCTAssertEqual(roman.spots.first?.match, .romajiPrefix)

        let all = SearchSuggestions.build("寺", index: idx, month: 12)
        XCTAssertEqual(all.spots.map(\.spot.slug), ["kiyomizu", "enkoji"], "同じ段の中で写真のある物が先になっていない")
        // 名前の頭で当たる物が途中で当たる物より先
        let head = SearchSuggestions.build("北海道", index: idx, month: 12)
        XCTAssertEqual(head.spots.first?.spot.slug, "hokkaidojingu")
        XCTAssertEqual(head.spots.first?.match, .namePrefix)
    }

    /// 県と季節の組み合わせ（「京都 紅葉」）は先頭の段。県の段も出す
    func testComboComesFirst() throws {
        let r = SearchSuggestions.build("京都 紅葉", index: try index(), month: 12)
        XCTAssertEqual(r.combo, SearchSuggestions.Combo(prefecture: "京都府", filter: .sight(.koyo), count: 2))
        XCTAssertEqual(r.places.map(\.prefecture), ["京都府"])
        XCTAssertTrue(r.spots.isEmpty)
        XCTAssertEqual(SearchSuggestions.build("きょうと あき", index: try index(), month: 12).combo?.filter, .season(.autumn))
    }

    /// 索引に見どころの印がまだ無い間は、「京都 紅葉」を京都の「秋に楽しめる」に替える（0件の一覧へ連れて行かない）
    func testComboFallsBackToSeasonWithoutSights() throws {
        let idx = SearchSuggestions.Index(spots: [
            try spot("k1", name: "k1", prefecture: "京都府", seasonKinds: ["autumn"]),
            try spot("k2", name: "k2", prefecture: "京都府", seasonKinds: ["spring", "autumn"]),
        ])
        let r = SearchSuggestions.build("京都 紅葉", index: idx, month: 12)
        XCTAssertEqual(r.combo, SearchSuggestions.Combo(prefecture: "京都府", filter: .season(.autumn), count: 2))
        let one = SearchSuggestions.build("もみじ", index: idx, month: 12)
        XCTAssertEqual(one.seasons.map(\.filter), [.season(.autumn)], "印の無い見どころを0件のまま出した")
        XCTAssertEqual(one.seasons.first?.title.text, L("秋に楽しめる", "Enjoy in autumn"))
    }

    /// 季節の段（1語で季節や見どころの頭）。0件の季節は出さない
    func testSeasonSuggestions() throws {
        let r = SearchSuggestions.build("こう", index: try index(), month: 12)
        XCTAssertEqual(r.seasons.map(\.filter), [.sight(.koyo)])
        XCTAssertEqual(r.seasons.first?.count, 2)
        XCTAssertTrue(SearchSuggestions.build("はる", index: try index(), month: 12).seasons.isEmpty, "0件の季節を出した")
    }

    /// 何も当たらない語は空（画面は「合う場所と観光スポットはありません」）
    func testNoHit() throws {
        let r = SearchSuggestions.build("zzzz", index: try index(), month: 12)
        XCTAssertTrue(r.isEmpty)
        XCTAssertTrue(SearchSuggestions.build("   ", index: try index(), month: 12).isEmpty)
    }

    /// 太字は当たった字だけ（字をそろえても元の字の位置で）
    func testMarkKeepsOriginalPositions() {
        XCTAssertEqual(SearchSuggestions.mark("さっぽろテレビ塔", "てれび").bold, "テレビ")
        XCTAssertEqual(SearchSuggestions.mark("白金 青い池", "青い池").bold, "青い池")
        XCTAssertNil(SearchSuggestions.mark("清水寺", "金閣").range)
    }

    // MARK: - 季節のチップと並び（`SpotListRules`）

    private func listSpots() throws -> [OfficialSpot] {
        [
            try spot("a", name: "あ", reading: "あ", seasons: [("winter", "雪景色が見事")], sights: ["snow"]),
            try spot("b", name: "い", reading: "い", photo: true, seasons: [("spring", "桜の名所")], sights: ["sakura"]),
            try spot("c", name: "う", reading: "う", lat: 43.5, seasons: [("winter", "冬の朝"), ("autumn", "紅葉")], sights: ["koyo"]),
            try spot("d", name: "え", reading: "え", lat: 44.0),
        ]
    }

    /// 12月は 冬、春、夏、秋、雪景色、桜、紅葉 の順。0件のチップは出さない。チップの件数は選んだときの行の数と同じ
    func testSeasonChipsOrderAndCounts() throws {
        XCTAssertEqual(SpotListFilter.order(month: 12),
                       [.season(.winter), .season(.spring), .season(.summer), .season(.autumn),
                        .sight(.snow), .sight(.sakura), .sight(.koyo)])
        XCTAssertEqual(SpotListFilter.order(month: 4).first, .season(.spring), "今の季節から始めていない")
        let spots = try listSpots()
        let chips = SpotListRules.chips(spots, month: 12)
        XCTAssertNil(chips.first?.filter, "先頭が「すべて」でない")
        XCTAssertEqual(chips.first?.count, 4)
        XCTAssertFalse(chips.contains { $0.filter == .season(.summer) }, "0件のチップを出した")
        for chip in chips {
            var state = SpotListState()
            state.press(chip)
            XCTAssertEqual(SpotListRules.rows(spots, state: state, month: 12, here: nil).count, chip.count, chip.label)
        }
        XCTAssertTrue(SpotListRules.chips([], month: 12).isEmpty)
    }

    /// 県の一覧は、季節の続きに種類のチップ（多い順）。季節と種類は重ねて選べて、チップの件数は押したときの行の数。
    /// 重ねると0か所になるチップは出さない。選んでいるチップを押すと、それだけ外れる
    func testCategoryChipsStackWithSeasons() throws {
        let spots = [
            try spot("a", name: "あ", category: "城", seasonKinds: ["winter"]),
            try spot("b", name: "い", category: "城", seasonKinds: ["spring"]),
            try spot("c", name: "う", category: "滝", seasonKinds: ["winter", "summer"]),
            try spot("d", name: "え", category: "橋", seasonKinds: ["spring"]),
            try spot("e", name: "お", category: " "),
        ]
        func chips(_ state: SpotListState) -> [SpotListRules.Chip] { SpotListRules.chips(spots, state: state, month: 12) }
        func rows(_ state: SpotListState) -> [String] {
            SpotListRules.rows(spots, state: state, month: 12, here: nil).map(\.spot.slug).sorted()
        }
        func chip(_ id: String, _ state: SpotListState) throws -> SpotListRules.Chip { try XCTUnwrap(chips(state).first { $0.id == id }) }

        var state = SpotListState()
        XCTAssertEqual(chips(state).map(\.id), ["all", "season.winter", "season.spring", "season.summer", "城", "橋", "滝"])
        state.press(try chip("城", state))
        XCTAssertEqual(rows(state), ["a", "b"])
        XCTAssertEqual(chips(state).map(\.id), ["all", "season.winter", "season.spring", "城", "橋", "滝"], "城の無い夏を出した")
        state.press(try chip("season.winter", state))
        XCTAssertEqual(rows(state), ["a"], "季節と種類が重ならない")
        XCTAssertEqual(chips(state).map(\.id), ["all", "season.winter", "season.spring", "城", "滝"], "冬の無い橋を出した")
        XCTAssertEqual(chips(state).filter(state.isChosen).map(\.id), ["season.winter", "城"])
        for chip in chips(state) where !chip.isAll && !state.isChosen(chip) {
            var next = state
            next.press(chip)
            XCTAssertEqual(rows(next).count, chip.count, chip.label)
            XCTAssertGreaterThan(chip.count, 0, chip.label)
        }
        state.press(try chip("城", state))
        XCTAssertEqual(rows(state), ["a", "c"], "もう一度押しても種類が外れない（季節まで外れた）")
        state.press(try chip("滝", state))
        state.press(try chip("all", state))
        XCTAssertEqual(state, SpotListState(), "「すべて」で両方が外れない")
    }

    /// 県の一覧の頭の「今月いちばん行きたい」は、季節、種類、名前のどれでも絞っていないときだけ
    func testUnfilteredState() {
        XCTAssertTrue(SpotListState(sort: .name).isUnfiltered, "並びは絞り込みではない")
        for state in [SpotListState(filter: .season(.winter)), SpotListState(category: "城"), SpotListState(name: "寺")] {
            XCTAssertFalse(state.isUnfiltered)
        }
    }

    /// 種類が1つしか無い範囲（市町村の一覧など）には、種類のチップを出さない
    func testSingleCategoryHasNoChip() throws {
        let spots = [try spot("a", name: "あ", category: "城", seasonKinds: ["winter"]), try spot("b", name: "い", category: "城")]
        XCTAssertEqual(SpotListRules.chips(spots, month: 12).map(\.id), ["all", "season.winter"])
    }

    /// 近くの一覧は、県をまたいで季節と種類で絞る。並びは近い順のまま（県の一覧で選んだ並びを持ち込まない）、
    /// 「いまから回る」に使う近さは絞っても変わらない
    func testNearListFiltersBySeasonAndCategory() throws {
        let here = Photo.Coords(lat: 43, lng: 141)
        let spots = [
            try spot("far", name: "あ", category: "城", lat: 43.05, sights: ["koyo"], seasonKinds: ["winter"]),
            try spot("mid", name: "い", prefecture: "青森県", category: "城", lat: 43.02, sights: ["koyo"], seasonKinds: ["autumn"]),
            try spot("close", name: "う", category: "滝", lat: 43.01),
            try spot("away", name: "え", category: "橋", lat: 35, sights: ["sakura"]),
        ]
        func build(_ filter: SpotListFilter?, _ category: String?) -> SpotListBuild {
            let state = SpotListState(filter: filter, category: category, sort: .name)
            return SpotListBuild.make(spots, input: .init(kind: .near, state: state, month: 12, here: here,
                                                   generation: 0, spotsGeneration: 0, hasSource: true, aliasesCount: 0), aliases: [:])
        }
        let all = build(nil, nil), leaves = build(.sight(.koyo), nil), both = build(.season(.winter), "城")
        XCTAssertEqual(all.chips.map(\.id), ["all", "season.winter", "season.autumn", "sight.koyo", "城", "滝"], "近くに無い桜か橋を出した")
        XCTAssertEqual(all.rows.map(\.spot.slug), ["close", "mid", "far"])
        XCTAssertEqual(leaves.rows.map(\.spot.slug), ["mid", "far"], "紅葉で絞れない、近い順でない")
        XCTAssertEqual(leaves.rows.count, all.chips.first { $0.filter == .sight(.koyo) }?.count)
        XCTAssertEqual(both.rows.map(\.spot.slug), ["far"])
        XCTAssertEqual(leaves.nearestKm, all.rows.first?.km)
        XCTAssertEqual(both.nearestKm, all.rows.first?.km)
        XCTAssertNotNil(all.nearestKm)
    }

    /// チップの列は、押したチップへ寄せる。外したときもその場に留まり、画面に戻ったときだけ選んでいるチップへ送る
    func testChipRowRevealsThePressedChip() {
        func item(_ id: String, _ selected: Bool) -> SpotChipRow.Item { .init(id: id, title: id, selected: selected) }
        let both = [item("all", false), item("season.winter", true), item("城", true)]
        XCTAssertEqual(SpotChipRow.shownAfterPress(both, pressed: "城"), "城")
        XCTAssertEqual(SpotChipRow.shownOnReturn(both, pressed: "城"), "城")
        XCTAssertEqual(SpotChipRow.shownOnReturn(both, pressed: nil), "season.winter")
        let released = [item("all", false), item("season.winter", true), item("城", false)]
        XCTAssertEqual(SpotChipRow.shownAfterPress(released, pressed: "城"), "城", "外したら列の先頭へ戻った")
        XCTAssertEqual(SpotChipRow.shownOnReturn(released, pressed: "城"), "season.winter")
        XCTAssertEqual(SpotChipRow.shownAfterPress(released, pressed: "滝"), "season.winter", "消えたチップへ送ろうとした")
    }

    /// 見どころは索引の印（`sights`）だけで読む。案内の文（「雪の」「しだれ桜」）からは読まない
    /// （2026-12-02 確かめ役の指摘: 詳細を読んだ数で件数と一覧が変わっていた）
    func testSightsComeOnlyFromIndexMarks() throws {
        let marked = try spot("m", name: "m", seasons: [("spring", "ふつう")], sights: ["sakura"])
        XCTAssertEqual(SpotSight.sights(of: marked), [.sakura])
        let text = try spot("t", name: "t", seasons: [("spring", "しだれ桜が見事"), ("autumn", "紅葉の名所"), ("winter", "雪の夜")])
        XCTAssertTrue(SpotSight.sights(of: text).isEmpty, "案内の文から見どころを読んだ")
    }

    /// 季節は索引の季節の印で当てる。詳細を重ねても（案内の文が増えても）答えは同じ
    func testSeasonMatchUsesIndexMarks() throws {
        let indexed = try spot("i", name: "i", seasonKinds: ["winter"])
        XCTAssertTrue(SpotListFilter.season(.winter).matches(indexed))
        let detailed = indexed.merged(with: try spot("i", name: "i", seasons: [("summer", "夏")]))
        XCTAssertTrue(SpotListFilter.season(.winter).matches(detailed), "詳細を重ねたら冬から外れた")
        XCTAssertFalse(SpotListFilter.season(.summer).matches(detailed), "詳細を重ねたら夏に入った")
    }

    /// おすすめ: 写真がある → いまの季節の案内がある → 読みの順。名前順: 読みの順。近い順: 現在地から
    func testSorts() throws {
        let spots = try listSpots()
        XCTAssertEqual(SpotListRules.sorted(spots, by: .recommended, month: 12, here: nil).map(\.spot.slug), ["b", "a", "c", "d"])
        XCTAssertEqual(SpotListRules.sorted(spots, by: .name, month: 12, here: nil).map(\.spot.slug), ["a", "b", "c", "d"])
        let here = Photo.Coords(lat: 44.0, lng: 141)
        let near = SpotListRules.sorted(spots, by: .nearest, month: 12, here: here)
        XCTAssertEqual(near.map(\.spot.slug), ["d", "c", "a", "b"])
        XCTAssertEqual(near.first?.km ?? -1, 0, accuracy: 0.01)
    }

    /// 並びを替えても絞り込みは残る。「絞り込みを外す」は並びを残す
    func testStateKeepsOtherChoices() throws {
        var state = SpotListState()
        state.press(.init(filter: .season(.winter), count: 1))
        state.name = "う"
        state.sort = .name
        XCTAssertEqual(state.filter, .season(.winter), "並びを替えたら季節のチップが外れた")
        XCTAssertEqual(state.name, "う")
        XCTAssertEqual(SpotListRules.rows(try listSpots(), state: state, month: 12, here: nil).map(\.spot.slug), ["c"])
        state.clearFilters()
        XCTAssertNil(state.filter)
        XCTAssertEqual(state.name, "")
        XCTAssertEqual(state.sort, .name, "絞り込みを外したら並びまで戻った")
    }

    /// 並びの選択は人ごとに次も同じ。近い順は覚えない（開くたびに位置を聞き直さない）
    func testSortStore() throws {
        let store = SpotListSortStore(defaults: try defaults())
        XCTAssertEqual(store.load(userId: "u1"), .recommended)
        store.save(.name, userId: "u1")
        XCTAssertEqual(store.load(userId: "u1"), .name)
        XCTAssertEqual(store.load(userId: "u2"), .recommended, "別の人の並びが混ざった")
        store.save(.nearest, userId: "u1")
        XCTAssertEqual(store.load(userId: "u1"), .name, "近い順を覚えた")
    }

    /// 行の2行目は「市町村　種類」（郡は落とす・「・」で区切らない）
    func testRowSubline() throws {
        XCTAssertEqual(SpotListRules.subline(try spot("x", name: "x", city: "上川郡美瑛町", category: "池")), "美瑛町\u{3000}池")
        XCTAssertEqual(SpotListRules.subline(try spot("y", name: "y", city: nil, category: "公園")), "北海道\u{3000}公園")
        XCTAssertFalse(SpotListRules.subline(try spot("z", name: "z", city: "小樽市", category: "運河")).contains("・"))
    }

    // MARK: - 最近見た観光スポット

    /// 20件まで、同じ物は上へ、消された物（索引に無い）と下書きは出さない、人ごとに分かれる
    func testRecentSpots() throws {
        let store = RecentSpotsStore(defaults: try defaults())
        for i in 0..<25 { store.remember("s\(i)", userId: "u1") }
        XCTAssertEqual(store.slugs(userId: "u1").count, 20)
        XCTAssertEqual(store.slugs(userId: "u1").first, "s24")
        store.remember("s10", userId: "u1")
        XCTAssertEqual(store.slugs(userId: "u1").first, "s10")
        XCTAssertEqual(store.slugs(userId: "u1").filter { $0 == "s10" }.count, 1)
        XCTAssertEqual(store.slugs(userId: "u2"), [], "別の人の見た所が混ざった")
        let spots = [try spot("s10", name: "残る"), try spot("s24", name: "下書き", stage: "review")]
        XCTAssertEqual(RecentSpotsStore.shown(["gone", "s24", "s10"], in: spots).map(\.slug), ["s10"])
        // 「×」で1つ、「すべて消す」で全部
        XCTAssertFalse(store.remove("s10", userId: "u1").contains("s10"))
        XCTAssertEqual(store.slugs(userId: "u1").count, 19)
        store.remember("other", userId: "u2")
        store.removeAll(userId: "u1")
        XCTAssertEqual(store.slugs(userId: "u1"), [])
        XCTAssertEqual(store.slugs(userId: "u2"), ["other"], "別の人の見た所まで消した")
    }

    // MARK: - 行きたい

    /// 入れたら「見る」、外したら「元に戻す」。失敗には一手を付けない
    @MainActor
    func testWishNoticeActions() {
        XCTAssertEqual(WishlistSync.noticeAction(for: .synced(wanted: true)), .view)
        XCTAssertEqual(WishlistSync.noticeAction(for: .local(wanted: true)), .view)
        XCTAssertEqual(WishlistSync.noticeAction(for: .synced(wanted: false)), .undo)
        XCTAssertNil(WishlistSync.noticeAction(for: .failed(wanted: true, message: "x")))
        XCTAssertNil(WishlistSync.noticeAction(for: .removedOnThisDevice))
        XCTAssertEqual(WishlistSync.notice(for: .synced(wanted: true))?.text, L("行きたい場所に入れました", "Added to Want to go"))
    }

    // MARK: - 最初の画面の件数

    func testPlaceCountsSkipDraftsAndHideEmptySights() throws {
        let counts = SearchPlaceCounts.count([
            try spot("a", name: "a", sights: ["snow"]),
            try spot("b", name: "b", prefecture: "京都府", sights: ["koyo"]),
            try spot("c", name: "c", prefecture: "京都府", stage: "review", sights: ["sakura"]),
        ])
        XCTAssertEqual(counts.prefectures, ["北海道": 1, "京都府": 1], "下書きを数えた")
        XCTAssertEqual(counts.seasonTiles(month: 12).map(\.filter), [.sight(.snow), .sight(.koyo)], "0件の見どころの札を出した")
        XCTAssertTrue(SearchPlaceCounts().seasonTiles(month: 12).isEmpty, "数える前に札を出した")
    }

    /// 索引に見どころの印が無い間は、季節の札（今の季節から3つ・0件は出さない）。名前は「冬に楽しめる」
    func testSeasonTilesWithoutSightMarks() throws {
        let counts = SearchPlaceCounts.count([
            try spot("a", name: "a", seasonKinds: ["winter", "spring"]),
            try spot("b", name: "b", seasonKinds: ["autumn"]),
            try spot("c", name: "c", seasonKinds: ["summer"]),
        ])
        XCTAssertEqual(counts.seasonTiles(month: 12).map(\.filter), [.season(.winter), .season(.spring), .season(.summer)])
        XCTAssertEqual(counts.seasonTiles(month: 9).map(\.filter), [.season(.autumn), .season(.winter), .season(.spring)])
        XCTAssertEqual(SpotListFilter.season(.winter).tileTitle, L("冬に楽しめる", "Enjoy in winter"))
        XCTAssertEqual(PlaceSpotListView.filteredTitle(.season(.winter)), L("冬に楽しめる観光スポット", "Spots to enjoy in winter"))
        let empty = SearchPlaceCounts.count([try spot("x", name: "x", seasonKinds: ["winter"])])
        XCTAssertEqual(empty.seasonTiles(month: 12).map(\.filter), [.season(.winter)], "0件の季節の札を出した")
        // 札の写真は季節ごとに1枚（夏は千葉の千枚田）
        for season in ShootingTime.Season.allCases {
            XCTAssertNotNil(PlaceCover.filter(.season(season)), "\(season) の札に写真が無い")
        }
    }

    // MARK: - 一覧を作る（`SpotListBuild`）

    /// 県の一覧は、その県の公開中の行だけ。季節のチップと行は同じ入力から作る。季節の一覧は県のチップで絞れる
    func testListBuild() throws {
        let spots = try listSpots() + [
            try spot("k", name: "か", reading: "か", prefecture: "京都府", seasonKinds: ["winter"]),
            try spot("r", name: "下書き", prefecture: "北海道", stage: "review"),
        ]
        func input(_ kind: SpotListKind, state: SpotListState = SpotListState(), chip: String? = nil) -> SpotListBuild.Input {
            SpotListBuild.Input(kind: kind, state: state, prefectureChip: chip, month: 12, here: nil,
                                generation: 0, spotsGeneration: 0, hasSource: true, aliasesCount: 0)
        }
        let hokkaido = SpotListBuild.make(spots, input: input(.prefecture("北海道")), aliases: [:])
        XCTAssertEqual(hokkaido.total, 4, "下書きか別の県を数えた")
        XCTAssertEqual(hokkaido.rows.map(\.spot.slug), ["b", "a", "c", "d"])
        XCTAssertEqual(hokkaido.chips.first?.count, 4)
        var winter = SpotListState()
        winter.filter = .season(.winter)
        XCTAssertEqual(SpotListBuild.make(spots, input: input(.prefecture("北海道"), state: winter), aliases: [:]).rows.count,
                       hokkaido.chips.first { $0.filter == .season(.winter) }?.count)
        let season = SpotListBuild.make(spots, input: input(.filtered(.season(.winter))), aliases: [:])
        XCTAssertEqual(Set(season.prefectureChips.map(\.prefecture)), ["北海道", "京都府"])
        let kyoto = SpotListBuild.make(spots, input: input(.filtered(.season(.winter)), chip: "京都府"), aliases: [:])
        XCTAssertEqual(kyoto.rows.map(\.spot.slug), ["k"])
        XCTAssertEqual(kyoto.total, season.total, "県のチップで題の件数まで変わった")
        let matched = SpotListBuild.make(spots, input: input(.matched(query: "x", slugs: ["d", "a"])), aliases: [:])
        XCTAssertEqual(matched.rows.map(\.spot.slug), ["d", "a"], "候補と同じ並びにならない")
    }

    // MARK: - 退会と取り消し

    /// 退会で、探すが覚えたもの（県を開いた回数・最近見た観光スポット・並び）を消す
    @MainActor
    func testAccountRemovalClearsPlaceMemory() throws {
        let d = try defaults()
        PrefectureViewLog(defaults: d).record("北海道", userId: "u1")
        RecentSpotsStore(defaults: d).remember("otaru", userId: "u1")
        SpotListSortStore(defaults: d).save(.name, userId: "u1")
        AccountLocalData.remove(userId: "u1", username: nil, defaults: d,
                                draftDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        XCTAssertTrue(PrefectureViewLog(defaults: d).counts(userId: "u1").isEmpty, "退会で県を開いた回数が残る")
        XCTAssertTrue(RecentSpotsStore(defaults: d).slugs(userId: "u1").isEmpty, "退会で最近見た所が残る")
        XCTAssertEqual(SpotListSortStore(defaults: d).load(userId: "u1"), .recommended, "退会で並びが残る")
    }

    /// 取り消せる裏の処理: 呼んだ側を取り消すと、作っている途中の物も取り消しを受け取る
    func testOffMainCancelsWork() async {
        let started = Locked(false)
        let task = Task {
            await OffMain.run { () -> Bool in
                started.value = true
                for _ in 0..<500 {
                    if Task.isCancelled { return true }
                    Thread.sleep(forTimeInterval: 0.01)
                }
                return false
            }
        }
        for _ in 0..<500 where !started.value { try? await Task.sleep(nanoseconds: 10_000_000) }
        task.cancel()
        let sawCancel = await task.value
        XCTAssertTrue(sawCancel, "取り消しが裏の処理に届かない")
    }
}
