import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の近さ、前に出した所の近く、使い方の質問（2026-12-23・取り分けの問い36問で落ちた8問の仲間）。
/// どの試験も、直した言い方の仲間と、**似ているが読みを変えてはいけない言い方**の両方を見る
final class AskNearbyTests: XCTestCase {

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = try AskEverydayTests.rows()
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try AskEverydayTests.rows(), here: here)
    }

    private let tokyo = Photo.Coords(lat: 35.681, lng: 139.767)
    private let kanazawa = Photo.Coords(lat: 36.578, lng: 136.648)

    // MARK: - 近さの言い方（B5）

    func testWaysToSayNearMe() async throws {
        let rows = try AskEverydayTests.rows()
        _ = AskSpotIndexCache.index(for: rows)
        for q in ["いまいるところから近い美術館おしえて", "今いるところから近い美術館", "今いる所の近くで美術館", "今いる場所から行ける美術館は？", "現在地から近い美術館", "ここから近い美術館", "ここからいちばん近い美術館は？",
                  "一番近い美術館はどこ？", "歩いて行けそうな美術館ある？", "歩いて行ける美術館", "あるいて いける 美術館", "徒歩で行ける美術館", "徒歩圏の美術館", "徒歩10分以内の美術館", "ここから徒歩で行ける美術館",
                  "すぐ行ける美術館は？", "すぐに行けそうな美術館", "歩ける距離の美術館", "徒歩で行ける距離に美術館ある？", "近い美術館を教えて", "ちかくの 美術館", "このちかくで美術館"] {
            let c = try conditions(q)
            XCTAssertTrue(c.near, q)
            XCTAssertEqual(c.subjects.map(\.id), ["artmuseum"], q)
            XCTAssertEqual(c.keywords, [], q)
            XCTAssertEqual(c.gaps, [], "近さの言葉を、アクセスの質問と読んだ: \(q)")
            let needs = await AskBrief.needsLocation(q, past: [])
            XCTAssertTrue(needs, "現在地を取りに行かない: \(q)")
        }
        let picks = try brief("いまいるところから近い美術館おしえて", here: tokyo).picks
        XCTAssertGreaterThanOrEqual(picks.count, 3)
        XCTAssertTrue(picks.allSatisfy { ($0.distanceKm ?? 999) <= Double(AskLibrary.nearKm) })
        // 歩いて行ける所は、近さをせまく取る
        let walk = try brief("歩いて行けそうな古い町並みある？", here: kanazawa).picks
        XCTAssertFalse(walk.isEmpty)
        XCTAssertTrue(walk.allSatisfy { ($0.distanceKm ?? 999) <= AskSearch.besideKm }, "\(walk.map(\.spot.name))")
        XCTAssertNil(try conditions("いまいるところから近い美術館").radiusKm)
        let none = try brief("歩いて行ける滝はある？", here: tokyo)
        XCTAssertEqual(none.picks, [])
        XCTAssertTrue(none.about?.contains("現在地から約3kmの中に、滝に合う所は") ?? false, none.about ?? "")
    }

    /// 起点が書かれた近さ、歩く楽しみ、近さではない「すぐ」「近い」は、現在地の近くではない
    func testNearSomethingElseIsNotNearMe() async throws {
        let rows = try AskEverydayTests.rows()
        _ = AskSpotIndexCache.index(for: rows)
        for q in ["駅から歩いて行ける所", "金沢駅から徒歩で行ける", "金沢駅から歩いて行ける所は？", "駅から徒歩10分以内の美術館", "新宿駅からすぐ行ける美術館", "空港から歩いて行ける所", "ホテルから徒歩圏の庭園", "駅近で歩いて行ける美術館",
                  "歩いて回れる町並み", "歩いて渡れる橋", "歩いて登る山", "徒歩で回れる町並み", "徒歩で登れる山", "海に近い温泉", "海に一番近い駅", "駅から近い美術館", "兼六園に近い温泉", "バス停から歩いて行ける滝", "宿から徒歩で行ける温泉", "鹿がいるところから近い公園", "ちかくなったら教えて"] {
            XCTAssertFalse(try conditions(q).near, q)
            let needs = await AskBrief.needsLocation(q, past: [])
            XCTAssertFalse(needs, "要らない現在地を取る: \(q)")
        }
        XCTAssertEqual(try conditions("歩いて回れる町並み").subjects.map(\.id), ["town"])
        XCTAssertTrue(try conditions("駅から徒歩で行ける美術館").gaps.contains(.access))
        // 名前の書かれた所からの近さは、その所の近く
        let from = try conditions("兼六園から歩いて行ける美術館")
        XCTAssertEqual(from.named, .around)
        XCTAssertEqual(from.spotName, "兼六園")
        XCTAssertFalse(from.near)
    }

    // MARK: - 前に出した所の近く（B6）

    private let bridge = AskConditions.Past(question: "角島大橋の見どころ教えて", spotIds: ["tsunoshima"])

    func testShortNearbyAfterANamedSpot() async throws {
        let parking = AskConditions.Past(question: "駐車場はある？", spotIds: [])
        let rows = try AskEverydayTests.rows()
        _ = AskSpotIndexCache.index(for: rows)
        for past in [[bridge], [bridge, parking], [AskConditions.Past(question: "角島大橋の歴史は？", spotIds: [])],
                     [AskConditions.Past(question: "滝が見たい", spotIds: ["a"]), bridge]] {
            for q in ["近くでは？", "近くなら？", "近くは？", "近くに何かある？", "近くに他に何がある？", "ちかくに なにか ある？", "周りは？", "まわりには何がある？", "じゃあ周辺は？"] {
                let b = try brief(q, past: past, here: tokyo)
                XCTAssertEqual(b.conditions.named, .around, q)
                XCTAssertEqual(b.conditions.spotIds, ["tsunoshima"], q)
                XCTAssertEqual(b.conditions.spotName, "角島大橋", q)
                XCTAssertFalse(b.conditions.near, q)
                XCTAssertEqual(Set(b.picks.map(\.spot.name)), ["角島灯台", "元乃隅神社"], q)
                let needs = await AskBrief.needsLocation(q, past: past)
                XCTAssertFalse(needs, "要らない現在地を取る: \(q)")
            }
        }
    }

    func testShortNearbyAfterASearchIsNearMe() throws {
        let falls = AskConditions.Past(question: "滝が見たい", spotIds: ["a"])
        for past in [[falls], [falls, .init(question: "駐車場はある？", spotIds: [])], [bridge, falls]] {
            let c = try conditions("近くでは？", past: past)
            XCTAssertTrue(c.near)
            XCTAssertNil(c.named)
            XCTAssertEqual(c.subjects.map(\.id), ["waterfall"])
        }
        // 答えの下に毎回出る札と、見たいものを書いた近くは、いつでも現在地
        for q in ["近くの観光スポットは？", "近くの温泉は？", "この近くは？", "近くで夕日がきれいな所は？"] {
            let c = try conditions(q, past: [bridge])
            XCTAssertTrue(c.near, q)
            XCTAssertNil(c.named, q)
        }
        XCTAssertTrue(try conditions("近くに何かある？").near)
        // 使い方の質問を挟んだら、「ストーリー」と名の付く橋の近くにしない
        let rows = try AskEverydayTests.rows() + [try AskSamples.spot("story", name: "ストーリー 大橋", prefecture: "大分県", city: "大分市", lat: 33.2, lng: 131.6)]
        let afterHelp = AskConditions.resolve("近くでは？", past: [bridge, .init(question: "ストーリーに曲を付けるには？", spotIds: [])],
                                              index: AskSpotIndex(rows), spots: rows)
        XCTAssertTrue(afterHelp.near)
        XCTAssertNil(afterHelp.named)
        // 2つの所の話のあとは、どちらか分からないので現在地
        XCTAssertTrue(try conditions("近くでは？", past: [.init(question: "兼六園と清水寺を比べて", spotIds: ["a", "b"])]).near)
    }

    // MARK: - 使い方の質問（B7）

    func testWhereToSeeSavedThingsIsHowTo() throws {
        for q in ["お気に入りに入れた温泉ってどこで見れるの？", "お気に入りはどこ？", "お気に入りの滝はどこから見られる？", "保存した場所はどこで見られる？", "行きたいに入れた所はどこにある？", "行きたい場所に入れた温泉はどこで見れる？",
                  "いいねした夜景の写真はどこで見れる？", "下書きはどこから開く？", "アルバムに入れた海の写真はどこにある？", "通知はどこで見られる？",
                  "滝の写真に撮影した場所をつけるやり方おしえて", "滝の写真に撮影地をつける方法", "夕日の写真を投稿する手順を教えて", "投稿した桜の写真の撮影場所の変え方", "花の写真の消し方は？", "撮影場所を後から変える方法", "行きたいに入れた滝を消すやり方", "写真に撮った場所を付けるしかた"] {
            let b = try brief(q)
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
            XCTAssertFalse(b.wantsSpots, q)
            XCTAssertEqual(b.picks, [], q)
        }
        // 使い方の頁がある物は、AI が使えない回もその3行で答える
        XCTAssertEqual(AskHelpPages.matching("お気に入りに入れた温泉ってどこで見れるの？").first?.slug, "want-to-go")
        XCTAssertEqual(AskHelpPages.matching("滝の写真に撮影した場所をつけるやり方おしえて").first?.slug, "post")
    }

    func testWhereToSeeSceneryIsNotHowTo() throws {
        for q in ["紅葉はどこで見られる？", "きれいな夜景の撮り方が分かる所", "写真映えする温泉はどこ？", "桜はどこで見れる？", "お気に入りにしたくなる絶景の所は？", "写真で見た滝はどこにある？", "夕日の写真を撮影した場所を教えて",
                  "滝の撮影場所を教えて", "保存されている古い町並みはどこで見られる？", "投稿したくなる夜景はどこで見られる？"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
            XCTAssertTrue(try brief(q).wantsSpots, q)
        }
        XCTAssertFalse(AskQuery.asksHowToUse("投稿するならどこ？"))
        XCTAssertFalse(AskQuery.asksHowToUse("夕日を撮る方法は？"))
    }

    // MARK: - 湖のほとりと夜市（B8）

    func testLakeShoresFillInWhenLakesAreFew() throws {
        let shiga = try brief("滋賀の湖")
        XCTAssertEqual(shiga.picks.first?.spot.name, "余呉湖")
        XCTAssertTrue(shiga.picks.contains { $0.spot.name == "海津大崎の桜" }, "\(shiga.picks.map(\.spot.name))")
        // 湖が足りている所では、ほとりの所を混ぜない
        XCTAssertEqual(Set(AskTopic.subjects.first { $0.id == "lake" }?.categories ?? []).isSuperset(of: Set(try brief("湖が見たい").picks.compactMap(\.spot.category))), true)
    }

    func testNightMarketIsNotJustNight() throws {
        let taiwan = try ["夜市の町|市場|夜市が並びます。|night", "高い塔|展望台|夜景が見えます。|night", "朝の市場|市場|朝の市場です。|morning"].enumerated().map { i, line -> OfficialSpot in
            let p = line.split(separator: "|").map(String.init)
            return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("""
            {"spotId":"tw\(i)","slug":"tw\(i)","name":"\(p[0])","region":{"country":"台湾","city":"台北市"},"category":"\(p[1])","stage":"published","summary":"\(p[2])","timeOfDayGuide":[{"time":"\(p[3])","text":"\(p[2])"}]}
            """.utf8))
        }
        let b = AskBrief.now("台湾の夜市行ってみたいんですけど", spots: taiwan, here: nil)
        XCTAssertNil(b.conditions.dayPart)
        XCTAssertEqual(b.picks.map(\.spot.name), ["夜市の町"])
        XCTAssertEqual(try conditions("夜に行ける市場は？").dayPart, .night)
        XCTAssertEqual(try conditions("夜に行ける市場は？").subjects.map(\.id), ["market"])
    }
}
