import XCTest
@testable import JourneyPhoto

/// 「中身と確率」の数と並び。確率、部品の数、硬貨の決まりはサーバー（`api-user/src/trunk.ts` の `gachaPick`）と同じ
final class TrunkOddsTests: XCTestCase {

    /// 残りを `missing` だけにする
    private func odds(missing: [String]) -> TrunkOdds {
        TrunkOdds(owned: Set(TrunkPartCatalog.all.map(\.id)).subtracting(missing))
    }

    private func ids(_ rarity: TrunkPartRarity, _ n: Int) -> [String] {
        TrunkPartCatalog.all.filter { $0.rarity == rarity }.prefix(n).map(\.id)
    }

    func testUsualOddsPerPart() {
        for odds in [TrunkOdds(), odds(missing: ids(.common, 13)), odds(missing: [])] {
            XCTAssertFalse(odds.onlyMissing)
            XCTAssertEqual(TrunkPartRarity.allCases.map(odds.perPartText), ["1.30%", "0.60%", "0.42%"])
            XCTAssertEqual(odds.perPartTitle(), "1点あたり")
        }
    }

    /// 残り12点以下: 持っていない部品があるめずらしさだけで割り直す。全部を足すと 100%
    func testLastPartsOdds() throws {
        let ten = odds(missing: ids(.common, 4) + ids(.rare, 5) + ids(.veryRare, 1))
        XCTAssertEqual(TrunkPartRarity.allCases.map(ten.perPartText), ["17.50%", "5.00%", "5.00%"])
        XCTAssertEqual(ten.leftTitle, "いまは残り10点です")
        XCTAssertEqual(ten.perPartTitle(), "いまの1点あたり")
        // サーバーの `gachaPick`: 70 と 5 だけが残れば、合計 75 で引く
        let gap = odds(missing: ids(.common, 11) + ids(.veryRare, 1))
        XCTAssertEqual(gap.left, 12)
        XCTAssertEqual(try XCTUnwrap(gap.perPart(.veryRare)), 100 * 5 / 75, accuracy: 1e-9)
        XCTAssertNil(gap.perPart(.rare))
        XCTAssertEqual(odds(missing: ids(.rare, 1)).perPartText(.rare), "100.00%")
        for (a, b, c) in [(12, 0, 0), (4, 5, 1), (0, 7, 5), (0, 0, 2), (1, 0, 0)] {
            let odds = odds(missing: ids(.common, a) + ids(.rare, b) + ids(.veryRare, c))
            let sum = zip(TrunkPartRarity.allCases, [a, b, c]).reduce(0) { $0 + (odds.perPart($1.0) ?? 0) * Double($1.1) }
            XCTAssertEqual(sum, 100, accuracy: 1e-9, "\((a, b, c))")
        }
    }

    /// 部品ごとの文: 残りが少ないとき、持っている部品はもう出ない
    func testPartWords() throws {
        let kiku = try XCTUnwrap(TrunkPartCatalog.part("lock.2"))
        XCTAssertEqual(TrunkOdds().spoken(kiku), "菊、めずらしい、1点あたり 0.60%")
        XCTAssertEqual(TrunkOdds(owned: ["lock.2"]).spoken(kiku), "菊、めずらしい、1点あたり 0.60%、持っています")
        XCTAssertEqual(odds(missing: ids(.common, 3) + ["handle.3"]).spoken(kiku), "菊、めずらしい、いまの1点あたり 出ません、持っています")
        XCTAssertEqual(TrunkOdds().spokenStrip, "1点あたり、ふつう 1.30%、めずらしい 0.60%、とてもめずらしい 0.42%")
        XCTAssertEqual(TrunkOdds.inside, "9種類、108点")
    }

    /// ガラスの中の20個は、出る確率と同じ割合。どれも球の中にあり、重ならない
    func testGlobeMatchesTheOdds() {
        let globe = TrunkOdds.globe
        XCTAssertEqual(globe.count, 20)
        XCTAssertEqual(Set(globe.map(\.part)).count, 20)
        for rarity in TrunkPartRarity.allCases {
            XCTAssertEqual(globe.filter { $0.part.rarity == rarity }.count * 100, rarity.percent * globe.count, rarity.name)
        }
        for (i, a) in globe.enumerated() {
            XCTAssertLessThan((a.x * a.x + a.y * a.y).squareRoot() + 27 / 171.5, 1.0, a.part.id)
            for b in globe.dropFirst(i + 1) {
                let dx = a.x - b.x, dy = a.y - b.y
                XCTAssertGreaterThan((dx * dx + dy * dy).squareRoot(), 2 * 27 / 171.5 - 0.02, "\(a.part.id) と \(b.part.id) が重なる")
            }
        }
    }

    /// 切り抜いて使う四角は、96 の枠の中で、部品の絵を外さない
    func testArtBoxFitsTheFrame() {
        for part in TrunkPartCatalog.all {
            let box = TrunkOdds.artBox(part)
            XCTAssertGreaterThan(min(box.w, box.h), 20, part.id)
            XCTAssertGreaterThanOrEqual(min(box.x, box.y), -TrunkPartThumbs.margin, part.id)
            XCTAssertLessThanOrEqual(max(box.maxX, box.maxY), 96 + TrunkPartThumbs.margin, part.id)
        }
    }
}
