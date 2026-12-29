import XCTest
@testable import JourneyPhoto

/// 光の分布の数え方（`PhotoLightStats`）と「おまかせ」（`PhotoAutoLook`・2026-12-29）。どちらも純関数
final class PhotoAutoLookTests: XCTestCase {

    /// 明るさを `from`…`to` に均等に散らした画素。`tint` は赤・緑・青に足す値
    private func pixels(_ from: Double, _ to: Double, count: Int = 4000,
                        tint: (Double, Double, Double) = (0, 0, 0)) -> [UInt8] {
        (0..<count).flatMap { i -> [UInt8] in
            let v = from + (to - from) * Double(i) / Double(count - 1)
            return [v + tint.0, v + tint.1, v + tint.2].map { UInt8(min(max($0, 0), 1) * 255) } + [255]
        }
    }

    private func flat(_ r: Double, _ g: Double, _ b: Double, count: Int) -> [UInt8] {
        (0..<count).flatMap { _ in [r, g, b].map { UInt8($0 * 255) } + [255] }
    }

    private func look(_ rgba: [UInt8]) throws -> PhotoLook {
        PhotoAutoLook.look(for: try XCTUnwrap(PhotoLightStats(rgba: rgba)))
    }

    // MARK: - 数え方

    func testCountsLightness() throws {
        let stats = try XCTUnwrap(PhotoLightStats(rgba: flat(0, 0, 0, count: 30) + flat(1, 1, 1, count: 10)
                                                  + [255, 255, 255, 0]))
        XCTAssertEqual(stats.count, 40, "透明の画素は数えない")
        XCTAssertEqual(stats.luma[0], 30)
        XCTAssertEqual(stats.luma[255], 10)
        XCTAssertEqual(stats.clippedShare, 0.25, accuracy: 1e-9)
        XCTAssertEqual(stats.share(below: 0.5), 0.75, accuracy: 1e-9)
        XCTAssertEqual(stats.percentile(0.5), 0)
        XCTAssertEqual(stats.percentile(0.9), 1)
        XCTAssertNil(PhotoLightStats(rgba: []))
        XCTAssertNil(PhotoLightStats(rgba: [9, 9, 9, 0]))
    }

    /// 真っ黒に画素が集まる写真でも、ほかの柱がつぶれない
    func testColumnsAreNotFlattenedByTheEnds() throws {
        let stats = try XCTUnwrap(PhotoLightStats(rgba: flat(0, 0, 0, count: 9000) + flat(0.5, 0.5, 0.5, count: 100)))
        let columns = stats.graph(clipped: .init(), columns: 32).red
        XCTAssertEqual(columns.count, 32)
        XCTAssertEqual(columns[0], 1)
        XCTAssertEqual(columns[15], 1, "真ん中の山が見えない")
        XCTAssertTrue(columns.allSatisfy { (0...1).contains($0) })
        XCTAssertEqual(try XCTUnwrap(PhotoLightStats(rgba: flat(0, 0, 0, count: 5))).graph(clipped: .init(), columns: 8).blue, [1, 0, 0, 0, 0, 0, 0, 0])
    }

    // MARK: - おまかせ

    func testGoodPhotoIsLeftAlone() throws {
        XCTAssertEqual(try look(pixels(0.03, 0.96)), .identity)
    }

    func testDarkPhotoIsLifted() throws {
        let look = try look(pixels(0.03, 0.55))
        XCTAssertGreaterThan(look.exposure, 0.15)
        XCTAssertLessThanOrEqual(look.exposure, 0.6)
    }

    /// 逆光（手前が暗く、空は明るい）は、空を飛ばさず影だけ起こす
    func testBacklitPhotoLiftsOnlyTheShadows() throws {
        let look = try look(pixels(0.03, 0.2, count: 2200) + pixels(0.75, 0.97, count: 1800))
        XCTAssertEqual(look.exposure, 0)
        XCTAssertGreaterThan(look.shadows, 0.1)
    }

    /// 夜景は昼のようにしない（同じくらい暗い昼の写真より、ずっと控えめ）
    func testNightStaysNight() throws {
        let night = flat(0.02, 0.02, 0.05, count: 3400) + pixels(0.1, 0.5, count: 500) + flat(1, 0.9, 0.6, count: 100)
        XCTAssertEqual(PhotoAutoLook.nightness(try XCTUnwrap(PhotoLightStats(rgba: night))), 1, accuracy: 1e-9)
        let look = try look(night)
        XCTAssertLessThanOrEqual(look.exposure, 0.15)
        XCTAssertLessThanOrEqual(look.shadows, 0.1)
        XCTAssertEqual(look.temperature, 0, "街灯の色を直さない")
    }

    func testFlatPhotoIsTightened() throws {
        let look = try look(pixels(0.35, 0.7))
        XCTAssertGreaterThan(look.contrast, 0.1)
        XCTAssertLessThan(look.blacks, 0)
        XCTAssertLessThanOrEqual(look.contrast, 0.3)
    }

    func testBlownHighlightsAreHeldBack() throws {
        let look = try look(pixels(0.05, 0.9) + flat(1, 1, 1, count: 400))
        XCTAssertLessThan(look.highlights, -0.2)
        XCTAssertGreaterThanOrEqual(look.highlights, -0.45)
    }

    /// 室内の黄ばみ、緑かぶりは、ごく控えめに逆へ
    func testCastIsCorrectedALittle() throws {
        let yellow = try look(pixels(0.3, 0.85, tint: (0.05, 0, -0.05)))
        XCTAssertLessThan(yellow.temperature, 0)
        XCTAssertGreaterThanOrEqual(yellow.temperature, -0.12)
        let green = try look(pixels(0.3, 0.85, tint: (0, 0.06, 0)))
        XCTAssertGreaterThan(green.tint, 0, "＋でマゼンタ寄り")
        XCTAssertLessThanOrEqual(green.tint, 0.1)
    }

    /// 夕焼けと青い時間の色は消さない（灰色の画素に光の色が乗っていても）
    func testSunsetAndBlueHourKeepTheirColor() throws {
        let sunset = try look(pixels(0.3, 0.85, count: 2500, tint: (0.05, 0, -0.05)) + flat(0.95, 0.5, 0.15, count: 1500))
        XCTAssertEqual(sunset.temperature, 0)
        let blue = try look(pixels(0.3, 0.85, count: 2500, tint: (-0.05, 0, 0.05)) + flat(0.1, 0.25, 0.6, count: 1500))
        XCTAssertEqual(blue.temperature, 0)
    }

    /// 桜のような淡い桃色が広い写真で、桃色を緑の側へ弱めない
    func testPaleBlossomsKeepTheirPink() throws {
        let look = try look(flat(0.95, 0.82, 0.87, count: 2500) + pixels(0.1, 0.9, count: 1500))
        XCTAssertEqual(look.tint, 0)
    }

    func testBlackAndWhitePhotoGetsNoColor() throws {
        let look = try look(pixels(0.2, 0.6))
        XCTAssertEqual(look.vibrance, 0)
        XCTAssertEqual(look.temperature, 0)
        XCTAssertEqual(look.tint, 0)
    }
}
