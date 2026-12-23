import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の読みの直しすぎと、直し残し（2026-12-23・差分の読み直しで出た指摘）。
/// 広げすぎた言い方（歩いて行ける、もう行った、〜に登録した、〇〇はどこ）が、探していない物に当たらないことを見る
final class AskRereadTests: XCTestCase {

    private typealias Past = AskConditions.Past
    private let tokyo = Photo.Coords(lat: 35.681, lng: 139.767)
    private let garden = AskConditions.Past(question: "兼六園の見どころは？", spotIds: ["sp_31f0b7a9dc52"])
    private let bridge = AskConditions.Past(question: "角島大橋の見どころ教えて", spotIds: ["tsunoshima"])
    private let koyo = AskConditions.Past(question: "京都の紅葉", spotIds: ["a", "b", "c"])

    private func conditions(_ q: String, past: [AskConditions.Past] = []) throws -> AskConditions {
        let rows = try AskEverydayTests.rows()
        return AskConditions.resolve(q, past: past, index: AskSpotIndexCache.index(for: rows), spots: rows)
    }

    private func brief(_ q: String, past: [AskConditions.Past] = [], here: Photo.Coords? = nil) throws -> AskBrief {
        AskBrief.now(q, past: past, spots: try AskEverydayTests.rows(), here: here)
    }

    private func names(_ b: AskBrief) -> [String] { b.wantsSpots ? b.picks.map(\.spot.name) : [] }

    // MARK: - 歩いて行ける

    /// 地名が書いてあれば、「歩いて」「すぐ」だけで現在地の近くにしない
    func testWalkingInANamedPlaceIsNotNearMe() throws {
        for q in ["徒歩で京都を観光", "京都を徒歩で観光したい", "徒歩で行く京都の寺", "京都で歩いて行ける寺", "京都ですぐ行ける所", "京都の徒歩で行けるお寺", "京都で徒歩で行ける庭園"] {
            let c = try conditions(q)
            XCTAssertFalse(c.near, q)
            XCTAssertNil(c.radiusKm, q)
            XCTAssertEqual(c.place?.label, "京都府", q)
            XCTAssertFalse(names(try brief(q, here: tokyo)).isEmpty, q)
        }
        for q in ["ここから歩いて行ける京都の寺", "今いる所からすぐ行ける京都の寺"] { XCTAssertTrue(try conditions(q).near, q) }
    }

    /// 1つの所へ歩いて行けるかは、その所のアクセスの質問
    func testWalkingToANamedSpotIsAboutThatSpot() throws {
        for q in ["兼六園は徒歩で行ける？", "兼六園に徒歩で行ける？", "兼六園は歩いて行ける？", "兼六園まで徒歩で何分？", "兼六園まで歩いて行ける？", "兼六園は徒歩10分くらい？", "兼六園はすぐ行ける？"] {
            let c = try conditions(q)
            XCTAssertEqual(c.named, .itself, q)
            XCTAssertEqual(c.gaps, [.access], q)
            XCTAssertFalse(c.near, q)
        }
        for q in ["そこは歩いて行ける？", "そこへは徒歩で行ける？", "そこは徒歩で何分？", "徒歩で何分？", "歩いて行ける？", "徒歩でどのくらい？"] {
            let c = try conditions(q, past: [garden])
            XCTAssertEqual(c.only, ["sp_31f0b7a9dc52"], q)
            XCTAssertEqual(c.gaps, [.access], q)
            XCTAssertFalse(c.near, q)
        }
        let second = try conditions("2つ目は歩いて行ける？", past: [koyo])
        XCTAssertEqual(second.only, ["b"])
        XCTAssertFalse(second.near)
        XCTAssertFalse(try brief("徒歩でどのくらい？").wantsSpots)
        // 起点なら、その所の近く
        for q in ["兼六園から徒歩10分以内の美術館", "兼六園から歩いて行ける所"] { XCTAssertEqual(try conditions(q).named, .around, q) }
        let from = try conditions("そこから歩いて行ける所は？", past: [garden])
        XCTAssertEqual(from.named, .around)
        XCTAssertEqual(from.spotIds, ["sp_31f0b7a9dc52"])
        XCTAssertEqual(from.radiusKm, AskSearch.besideKm)
        XCTAssertEqual(try conditions("そこから近い？", past: [garden]).only, ["sp_31f0b7a9dc52"])
    }

    /// 歩く楽しみ、所の特徴、別の起点の話
    func testWalkingAsAFeatureIsNotNearMe() throws {
        for q in ["歩いて行ける島", "干潮のときに歩いて行ける島", "歩いて行ける無人島", "徒歩でしか行けない温泉", "徒歩で入れる洞窟", "子どもでも歩いて行ける滝", "駅まで徒歩10分以内の温泉", "徒歩10分くらい歩く滝",
                  "海まで歩いて行ける温泉", "車を降りてすぐ行ける絶景", "頂上まで徒歩で行ける山", "徒歩で見て回れる町並み", "見頃が一番近い桜", "桜の時期が一番近い所", "近い時期の桜", "海が一番近い温泉", "本州で最も近い島", "一番近い空港はどこ？"] {
            XCTAssertFalse(try conditions(q).near, q)
        }
        for q in ["いまの場所から近い公園", "私がいる場所から近い公園", "自分のいる所から近い公園", "家から近い公園", "近場の公園", "最寄りの公園", "ここらへんの公園", "歩きで行ける公園", "現在地の公園", "徒歩5分の公園", "どこか歩いて行ける？", "雨でも歩いて行ける公園"] {
            let c = try conditions(q)
            XCTAssertTrue(c.near, q)
            XCTAssertEqual(c.keywords, [], q)
        }
        for q in ["最寄り駅はどこ？", "兼六園の最寄り駅は？"] { XCTAssertFalse(try conditions(q).near, q) }
    }

    // MARK: - 断る言い方

    /// 行ったことがあるだけでは、地名も名前も外さない
    func testHavingBeenThereIsNotTurningItDown() throws {
        for q in ["京都には何度か行ったけど、次に行くならどこ？", "京都に行ったけど、次は紅葉の時期に行きたい", "京都は去年行ったけどまた行きたい", "京都は去年行った。今年は紅葉の時期に行きたい", "京都には一度行ったことがある。もう一度行くならどこ？",
                  "京都は前に行った。また行きたい寺を教えて", "京都は一度行ったけど別の季節に行きたい", "京都はパス使える？", "京都はパスで回れる寺ある？", "京都はいやでも混む？", "京都は嫌いじゃない", "京都は外したくない、庭園は？", "京都じゃないみたいな町並み"] {
            let c = try conditions(q)
            XCTAssertEqual(c.notPlaces, [], q)
            XCTAssertEqual(c.place?.label, "京都府", q)
        }
        for q in ["函館山に行ったことがあるんですが、次に行くなら夜景はいつがいい？", "函館山に行ったけど他の季節はどう？"] {
            XCTAssertEqual(try conditions(q).named, .itself, q)
            XCTAssertEqual(try conditions(q).notNames, [], q)
        }
        for q in ["清水寺に行ったので、次は近くの紅葉を見たい", "清水寺は見たから次は近くの寺がいい", "清水寺に行ったけど、他に近くで見る所ある？"] {
            let b = try brief(q, here: tokyo)
            XCTAssertEqual(b.conditions.named, .around, q)
            XCTAssertFalse(names(b).contains("清水寺"), q)
        }
        XCTAssertEqual(try conditions("紅葉はもう見たけど、まだ見られる所は？").subjects.map(\.id), ["koyo"])
        XCTAssertEqual(try conditions("海のぞいのカフェ").notTopics, [])
        XCTAssertEqual(try conditions("城は嫌いじゃない").notTopics, [])
    }

    func testMoreWaysToTurnDown() throws {
        for q in ["函館山ではないところで夜景", "函館山じゃないとこの夜景", "函館山はこの間行ったから他の夜景", "函館山は先月行ったから他の夜景", "函館山はもう行ってるから別の夜景", "函館山は飽きたから別の夜景", "函館山は混んでるから別の夜景",
                  "函館山なしで北海道の夜景", "函館山はなしで夜景", "函館山とは別の夜景", "函館山じゃなしに別の夜景", "北海道の夜景、函館山はもういい"] {
            let b = try brief(q)
            XCTAssertEqual(b.conditions.notNames, ["函館山"], q)
            XCTAssertFalse(names(b).isEmpty, q)
            XCTAssertFalse(names(b).contains("函館山 山頂展望台"), q)
        }
        XCTAssertEqual(try conditions("清水寺も兼六園も行ったから他の庭園").notNames, ["清水寺", "兼六園"])
        XCTAssertEqual(try conditions("兼六園に行ったので別の日本庭園").notNames, ["兼六園"])
        for q in ["京都は飽きたから別の所で紅葉", "京都は混んでるから違う県で紅葉", "京都じゃないとこで紅葉", "京都は嫌だ、紅葉が見たい", "京都はパスで、紅葉の所"] { XCTAssertEqual(try conditions(q).notPlaces.map(\.label), ["京都府"], q) }
        // 代わりを言っている
        let nara = try conditions("京都は行ったから奈良のお寺がいい")
        XCTAssertEqual(nara.place?.label, "奈良県")
        let moved = try conditions("とうじんぼうに行ったから次は金沢")
        XCTAssertEqual(moved.notNames, ["とうじんぼう"])
        XCTAssertEqual(moved.place?.label, "金沢市")
        let kept = try conditions("お寺じゃないところがいい", past: [koyo])
        XCTAssertEqual(kept.subjects.map(\.id), ["koyo"])
        XCTAssertEqual(kept.notTopics.map(\.id), ["temple"])
        XCTAssertEqual(try conditions("桜はもう見たから次は紅葉").subjects.map(\.id), ["koyo"])
        XCTAssertEqual(try conditions("桜はもう見たから、次におすすめは？").notTopics.map(\.id), ["sakura"])
        // 季節と時間帯
        XCTAssertEqual(try conditions("夜じゃなくて朝の海").dayPart, .morning)
        XCTAssertEqual(try conditions("冬じゃなくて夏に行ける海").season, .summer)
        XCTAssertEqual(try conditions("冬じゃないと見られない景色").season, .winter)
    }

    /// 続きの質問で断った所だけを外し、言い替えにも残す
    func testTurningDownInAFollowUp() throws {
        let night = AskConditions.Past(question: "北海道の夜景", spotIds: names(try brief("北海道の夜景")).isEmpty ? [] : try brief("北海道の夜景").picks.map(\.spot.spotId))
        XCTAssertGreaterThanOrEqual(night.spotIds.count, 2)
        for q in ["函館山以外で", "函館山じゃなくて", "函館山はもう行ったから別のところ"] {
            let b = try brief(q, past: [night])
            XCTAssertEqual(Set(b.picks.map(\.spot.spotId)), Set(night.spotIds).subtracting(b.conditions.notSpots), q)
            XCTAssertFalse(b.picks.isEmpty, q)
        }
        var none = try conditions("北海道の夜景、函館山じゃなくて別の所")
        none.near = false
        XCTAssertTrue(none.relaxedPhrase?.contains("函館山以外") ?? false, none.relaxedPhrase ?? "")
    }

    // MARK: - 使い方

    func testSceneryThatWasSavedOrListedIsNotHowTo() throws {
        for q in ["世界遺産に登録した寺はどこで見られる？", "世界遺産に登録したお寺はどこにある？", "世界遺産リストに登録した寺はどこで見られる？", "保存した町並みはどこで見られる？", "昔の町並みを保存した所はどこ？", "アルバムに載せたい景色はどこで見られる？", "アルバムに入れたい夕日はどこで見られる？",
                  "卒業アルバムに使える桜はどこで見られる？", "お気に入りの写真が撮れる海はどこにある？", "京都のお気に入りの寺はどこで見れる？", "地元の人のお気に入りの滝はどこにある？", "湯船に入れたゆずが見れる温泉はどこにある？", "城に保存した鎧はどこで見られる？",
                  "撮影場所を変えて紅葉を探したい"] {
            XCTAssertFalse(AskQuery.asksHowToUse(q), q)
        }
        for q in ["お気に入りに追加した場所はどこで見る？", "行きたいリストに入れた滝はどこ？", "私のお気に入りはどこで見られる？", "アルバムはどこ？", "地図に保存した場所はどこで見られる？", "保存した温泉はどこで見れる？", "撮影場所の変え方"] {
            XCTAssertTrue(AskQuery.asksHowToUse(q), q)
        }
    }

    // MARK: - 名指し

    func testQuestionsThatOnlyLookLikeNames() throws {
        for q in ["一人旅はどんな所がおすすめ？", "ひとり旅はどんな所がいい？", "女子旅はどんな所がいい？", "初心者はどんな所がいい？"] {
            XCTAssertFalse(names(try brief(q)).isEmpty, q)
        }
        XCTAssertEqual(try conditions("インスタ映えってどんな所？").topics.map(\.id), ["scenic"])
        for q in ["バス停はどこ？", "コンビニはどこ？", "お手洗いはどこ？", "キャンプ場はどこ？", "モーニングはどこ？"] { XCTAssertFalse(try conditions(q).asksUnknownName, q) }
        // 町の設備と、見つからない名前を挟んでも、前の話を忘れない
        for between in ["コンビニはどこ？", "キャンプ場はどこ？", "とうじんぽうってどんなところ？"] {
            let c = try conditions("ほかには？", past: [koyo, .init(question: between, spotIds: [])])
            XCTAssertEqual(c.place?.label, "京都府", between)
            XCTAssertEqual(c.subjects.map(\.id), ["koyo"], between)
            XCTAssertEqual(try conditions("近くでは？", past: [bridge, .init(question: between, spotIds: [])]).spotIds, ["tsunoshima"], between)
        }
        for q in ["しらぬま高原ってどこ？", "しらぬま高原はどこにある？", "ほげほげ滝はどこ？", "ふわふわ温泉ってどこ？"] {
            let b = try brief(q)
            XCTAssertTrue(b.conditions.asksUnknownName, q)
            XCTAssertEqual(b.picks, [], q)
        }
        for q in ["大きい滝はどこ？", "きれいな滝はどこ？", "おすすめの滝はどこ？", "滝はどこ？"] { XCTAssertEqual(try conditions(q).subjects.map(\.id), ["waterfall"], q) }
    }

    // MARK: - 近くでは、を2回

    func testNearbyKeepsTheSpotAfterNearby() throws {
        let around = [bridge, Past(question: "近くでは？", spotIds: ["tsunoshimatodai"]), Past(question: "駐車場はある？", spotIds: [])]
        XCTAssertEqual(try conditions("近くでは？", past: around).spotIds, ["tsunoshima"])
        for q in ["近くに他に見る所ある？", "近くにおすすめある？", "この辺でほかには？"] {
            let c = try conditions(q, past: [bridge])
            XCTAssertEqual(c.named, .around, q)
            XCTAssertEqual(c.spotIds, ["tsunoshima"], q)
        }
    }

    // MARK: - ひらがな

    func testHiraganaInsideOtherWords() throws {
        for q in ["うみがめが見られる所", "ほしがきの里", "ほしのや", "ほしのりぞーと", "いずもそば", "ゆきと行く京都", "なごやかな町並み", "みやざきはやおの世界みたいな所"] {
            let c = try conditions(q)
            XCTAssertTrue(c.subjects.allSatisfy { $0.id == "town" }, "\(q): \(c.subjects.map(\.id))")
            XCTAssertTrue(c.place == nil || c.place?.label == "京都府", "\(q): \(c.place?.label ?? "")")
        }
        XCTAssertEqual(try conditions("やまでらの紅葉").subjects.map(\.id), ["koyo"])
        XCTAssertEqual(try conditions("うみがきれいな所").subjects.map(\.id), ["sea"])
        XCTAssertEqual(try conditions("ほしがきれいな所").subjects.map(\.id), ["stars"])
        let rows = try AskEverydayTests.rows() + [try AskSamples.spot("izumo", name: "出雲大社", prefecture: "島根県", city: "出雲市", lat: 35.4, lng: 132.68),
                                                  try AskSamples.spot("izu", name: "伊豆の滝", prefecture: "静岡県", city: "伊豆市", lat: 34.9, lng: 138.9)]
        let index = AskSpotIndex(rows)
        for q in ["いずもたいしゃに いきたい", "いずもたいしゃってどんなところ？"] {
            let c = AskConditions.resolve(q, past: [], index: index, spots: rows)
            XCTAssertEqual(c.spotIds, ["sp_izumo"], q)
            XCTAssertNil(c.place, q)
        }
        XCTAssertEqual(AskConditions.resolve("いずの たき", past: [], index: index, spots: rows).place?.label, "伊豆")
    }
}
