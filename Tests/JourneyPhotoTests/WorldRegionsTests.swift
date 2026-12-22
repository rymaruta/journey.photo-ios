import XCTest
@testable import JourneyPhoto

/// 海外の国の地域分け（`WorldRegions`）。表に無い国は最後の「海外」1つにまとまり、「跳ぶ」チップから探せない
final class WorldRegionsTests: XCTestCase {

    /// 観光スポットのある国（海外の第13束まで・2026-12-22）が、どれかの地域に入る
    func testEveryCountryWithSpotsHasAnArea() {
        let added = [
            "ヨーロッパ": ["マルタ", "モナコ", "ルクセンブルク", "エストニア", "ラトビア", "リトアニア", "スロバキア",
                       "ルーマニア", "ブルガリア", "モンテネグロ", "ボスニア・ヘルツェゴビナ", "セルビア"],
            "オセアニア": ["フィジー", "パラオ"],
            "中南米": ["ボリビア", "キューバ", "コスタリカ"],
            "中東とアフリカ": ["チュニジア", "アルメニア", "モーリシャス", "ナミビア"],
            "アジア": ["ブータン", "ブルネイ"],
        ]
        for (area, countries) in added {
            for country in countries {
                XCTAssertEqual(WorldRegions.area(of: country)?.name, area, country)
            }
        }
        XCTAssertNil(WorldRegions.area(of: "知らない国"))
        XCTAssertEqual(WorldRegions.order(of: "知らない国"), Int.max)
    }

    /// 同じ国を2つの地域に入れない（並びの鍵は先の地域になり、後の地域から消える）。どの国も時刻帯か行の時刻帯で時刻が出る
    func testNoCountryAppearsTwice() {
        let all = WorldRegions.all.flatMap(\.countries)
        XCTAssertEqual(all.count, Set(all).count, "同じ国が2回入っている")
        // 時刻帯が1つに決まらない国と、国の表に無いジンバブエは、台帳の行が時刻帯を持つ（Web の表と同じ）
        let perSpot: Set<String> = ["アメリカ", "カナダ", "メキシコ", "ブラジル", "オーストラリア", "ニュージーランド",
                                    "インドネシア", "チリ", "モンゴル", "ジンバブエ"]
        for country in all where !perSpot.contains(country) {
            XCTAssertNotNil(SunTimes.countryTimeZones[country], "\(country) の時刻帯が無い（日の出、日の入りが出ない）")
        }
    }
}
