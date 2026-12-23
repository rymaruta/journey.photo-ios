import XCTest
@testable import JourneyPhoto

/// 「AI に聞く」の読みの直しすぎと、直し残し（2026-12-23・差分の読み直しで出た指摘）。
/// 広げすぎた言い方（歩いて行ける、もう行った、〜に登録した、〇〇はどこ）が、探していない物に当たらないことを見る
final class AskRereadTests: XCTestCase {

    private typealias Past = AskConditions.Past
    private let tokyo = Photo.Coords(lat: 35.681, lng: 139.767)
    private let garden = AskConditions.Past(question: "兼六園の見どころは？", spotIds: ["sp_31f0b7a9dc52"])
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
}
