import XCTest
@testable import JourneyPhoto

/// 探すの案A「場所から探す」（札 #797・2026-12-02）の画面を持たない層の決まり。
/// 札の選び方・9地方と小見出し・候補の並び・季節のチップ・並び替え・戻ったときに残るもの
final class PlaceSearchTests: XCTestCase {

    // MARK: - 見本の観光スポット

    private func spot(_ slug: String, name: String, reading: String? = nil, prefecture: String = "北海道",
                      city: String? = nil, category: String? = nil, lat: Double = 43, lng: Double = 141,
                      stage: String = "published", photo: Bool = false, seasons: [(String, String)] = [],
                      sights: [String]? = nil) throws -> OfficialSpot {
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
        // 地図と索引の鍵（8つの区分）は変えない。画面の地方はどれも8つの区分のどれか1つの中
        XCTAssertEqual(PrefectureRegions.all.count, 8)
        for area in PrefectureAreas.all {
            XCTAssertEqual(Set(area.prefectures.compactMap { PrefectureRegions.region(of: $0)?.name }).count, 1,
                           "\(area.name) が8地方区分をまたいだ")
        }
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

    /// 県の札の写真は45県（富山県と鳥取県は写真の無い札）。出典のページとライセンスを開ける
    func testPrefectureCoversCarryCredits() {
        XCTAssertEqual(PlaceCover.prefectures.count, 45)
        XCTAssertNil(PlaceCover.prefecture("富山県"))
        XCTAssertNil(PlaceCover.prefecture("鳥取県"))
        XCTAssertEqual(Set(PlaceCover.prefectures.map(\.asset)).count, 45, "画像の名前が重なった")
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
            state.choose(chip.filter)
            XCTAssertEqual(SpotListRules.rows(spots, state: state, month: 12, here: nil).count, chip.count, chip.label)
        }
        XCTAssertTrue(SpotListRules.chips([], month: 12).isEmpty)
    }

    /// 見どころの印が無い行は、季節の案内の文から読む（配る側が印を載せるまでの形）
    func testSightsFallBackToGuideText() throws {
        let marked = try spot("m", name: "m", seasons: [("spring", "ふつう")], sights: ["sakura"])
        XCTAssertEqual(SpotSight.sights(of: marked), [.sakura], "印があるのに文を読んだ")
        let text = try spot("t", name: "t", seasons: [("spring", "しだれ桜が見事"), ("autumn", "紅葉の名所"), ("winter", "雪景色")])
        XCTAssertEqual(SpotSight.sights(of: text), [.sakura, .koyo, .snow])
        let wrongSeason = try spot("w", name: "w", seasons: [("summer", "桜の葉が茂る")])
        XCTAssertTrue(SpotSight.sights(of: wrongSeason).isEmpty, "夏の文の「桜」を桜の見どころにした")
    }

    /// おすすめ: 写真がある → いまの季節の案内がある → 読みの順。名前順: 読みの順。近い順: いる所から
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
        state.choose(.season(.winter))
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
        XCTAssertEqual(counts.sightTiles(month: 12).map(\.sight), [.snow, .koyo], "0件の見どころの札を出した")
        XCTAssertTrue(SearchPlaceCounts().sightTiles(month: 12).isEmpty, "数える前に札を出した")
    }

    // MARK: - 画面のつなぎ（Linux では描けないので、決まりを通っているかを見る）

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/" + path), encoding: .utf8)
    }

    /// 探すは、欄を押した後は候補（キーボードが下りても候補のまま）。札6つは季節の表と県を開いた回数から。
    /// 積む画面は1つの道（`SearchDestination`）
    func testSearchViewWiring() throws {
        let search = try source("Features/Search/SearchView.swift")
        XCTAssertTrue(search.contains("if suggesting {\n"), "候補を焦点で出し分けている（流すと候補が消える）")
        XCTAssertFalse(search.contains("if fieldFocused {"), "候補を焦点で出し分けている")
        XCTAssertTrue(search.contains("SearchPlacesSection(prefectures: PlaceTilePicker.pick(month: month, counts: placeViews),"))
        XCTAssertTrue(search.contains(".navigationDestination(item: $destination)"))
        XCTAssertTrue(search.contains("RecentSpotsStore.shown(recentSpotSlugs, in: officialSpots)"), "消された観光スポットを最近見た所に出す")
        // 候補は主スレッドの外で作る（3,000件を超える行に当てる）
        XCTAssertTrue(search.contains("SearchSuggestions.build(text, index: index, month: month)"))
        let list = try source("Features/Search/PlaceSpotListView.swift")
        XCTAssertTrue(list.contains("PrefectureViewLog().record(p, userId: auth.userId)"), "県を開いた回数を数えていない")
        XCTAssertTrue(list.contains(".onChange(of: state.sort) { _, sort in SpotListSortStore().save(sort, userId: auth.userId) }"))
        let spot = try source("Features/Spots/OfficialSpotView.swift")
        XCTAssertTrue(spot.contains("if !spot.isDraft { RecentSpotsStore().remember(spot.slug, userId: auth.userId) }"),
                      "観光スポットの頁が最近見た所に覚えない")
        XCTAssertTrue(spot.contains("showWishNotice(outcome)"), "行きたいの知らせに一手を付けていない")
        let account = try source("Core/Storage/AccountLocalData.swift")
        for store in ["PrefectureViewLog", "RecentSpotsStore", "SpotListSortStore"] {
            XCTAssertTrue(account.contains("\(store)(defaults: defaults).removeData(for: userId)"), "退会で \(store) を消さない")
        }
    }
}
