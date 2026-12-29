import XCTest
@testable import JourneyPhoto

/// 人と空の切り抜きの絵（小さく詰めてレシピに持つ）
final class PhotoMatteTests: XCTestCase {

    private func matte(_ width: Int = 40, _ height: Int = 30, _ value: (Int, Int) -> Float = { _, y in y < 12 ? 1 : 0 }) throws -> PhotoMatte {
        let values = (0..<height).flatMap { y in (0..<width).map { value($0, y) } }
        return try XCTUnwrap(PhotoMatte(values: values, width: width, height: height))
    }

    func testMattePacksAndComesBack() throws {
        // 縁が斜めの形
        let m = try matte(512, 384) { x, y in min(max(Float(200 + x / 4 - y) / 6, 0), 1) }
        XCTAssertLessThan(m.packed.count, 6_000)
        let bytes = try XCTUnwrap(m.bytes)
        XCTAssertEqual(bytes.count, 512 * 384)
        for (x, y) in [(0, 0), (0, 197), (300, 270), (511, 383), (100, 222)] {
            let value = min(max(Double(200 + x / 4 - y) / 6, 0), 1)
            XCTAssertEqual(Double(bytes[y * 512 + x]) / 255, value, accuracy: 0.04, "(\(x), \(y))")
        }
        XCTAssertEqual(try JSONDecoder().decode(PhotoMatte.self, from: JSONEncoder().encode(m)), m)
    }

    /// 込み入った形でも控えを大きくしない
    func testNoisyMatteStaysSmall() throws {
        var seed: UInt64 = 3
        let m = try matte(512, 512) { _, _ in
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(seed >> 40) / Float(1 << 24)
        }
        XCTAssertLessThanOrEqual(m.packed.count, PhotoMatte.packedLimit)
        XCTAssertLessThan(m.width, 512)
        XCTAssertEqual(m.bytes?.count, m.width * m.height)
    }

    func testBrokenMatteIsRefused() throws {
        let m = try matte()
        XCTAssertNil(PhotoMatte.unpack(m.packed.dropLast(), width: 40, height: 30), "途中で切れている")
        XCTAssertNil(PhotoMatte.unpack(m.packed, width: 40, height: 29), "数が合わない")
        XCTAssertNil(PhotoMatte.unpack(Data([0x0F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01]), width: 40, height: 30))
        XCTAssertNil(PhotoMatte.unpack(m.packed, width: -1, height: 30))
    }

    func testResampleKeepsTheAverage() {
        let values: [Float] = [0, 1, 0, 1, 0, 1, 1, 1, 1]
        let small = PhotoMatte.resampled(values, width: 3, height: 3, to: (2, 2))
        XCTAssertEqual(small.reduce(0, +) / 4, values.reduce(0, +) / 9, accuracy: 0.001)
        XCTAssertEqual(PhotoMatte.resampled([0, 1], width: 2, height: 1, to: (4, 1)), [0, 0, 1, 1])
    }
}

/// 空を見分ける計算
final class PhotoSkyFinderTests: XCTestCase {
    private typealias RGB = (Double, Double, Double)
    private let width = 240, height = 160

    /// 決まった並びのざらつき付きの絵
    private func picture(noise: Double = 4, _ color: (Int, Int) -> RGB) -> [UInt8] {
        var seed: UInt64 = 11
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let grain = (Double(seed >> 40) / Double(1 << 24) - 0.5) * noise, c = color(x, y), i = (y * width + x) * 4
                for (k, v) in [c.0, c.1, c.2].enumerated() { bytes[i + k] = UInt8(clamping: Int((v + grain).rounded())) }
            }
        }
        return bytes
    }

    private func find(_ bytes: [UInt8]) -> [Float]? { PhotoSkyFinder.find(rgba: bytes, width: width, height: height) }
    private func at(_ sky: [Float], _ x: Int, _ y: Int) -> Float { sky[y * width + x] }
    /// 上ほど濃い青
    private func blue(_ y: Int) -> RGB { (90 + Double(y) * 0.5, 140 + Double(y) * 0.4, 210 + Double(y) * 0.1) }
    /// でこぼこの緑
    private func trees(_ x: Int, _ y: Int) -> RGB { (x / 3 + y / 3) % 2 == 0 ? (40, 70, 30) : (75, 110, 50) }

    func testBlueSkyAboveTreesAndATower() throws {
        let sky = try XCTUnwrap(find(picture { x, y in
            if (100..<116).contains(x), y > 30 { return (190, 170, 130) }
            return y < 90 ? self.blue(y) : self.trees(x, y)
        }))
        for (x, y) in [(5, 5), (60, 40), (200, 80), (106, 20)] { XCTAssertGreaterThan(at(sky, x, y), 0.9, "空 (\(x), \(y))") }
        for (x, y) in [(108, 60), (20, 110), (200, 150)] { XCTAssertLessThan(at(sky, x, y), 0.1, "空ではない (\(x), \(y))") }
    }

    /// 青い海は、水平線から下を空に入れない（少し傾いた写真でも）
    func testSeaIsNotSky() throws {
        let sky = try XCTUnwrap(find(picture { x, y in
            let horizon = 80 + (x - 120) / 20
            return y < horizon ? self.blue(y) : (50, 110, 190 - Double(y) * 0.2)
        }))
        XCTAssertGreaterThan(at(sky, 120, 60), 0.9)
        for x in [15, 120, 225] { XCTAssertLessThan(at(sky, x, 110), 0.1, "海 \(x)") }
    }

    func testCloudsAndSunsetAreSky() throws {
        let cloudy = try XCTUnwrap(find(picture { x, y in
            y < 90 ? (hypot(Double(x - 80), Double(y - 40)) < 25 ? (236, 238, 242) : self.blue(y)) : self.trees(x, y)
        }))
        XCTAssertGreaterThan(at(cloudy, 80, 40), 0.9, "雲も空")
        let sunset = try XCTUnwrap(find(picture { x, y in y < 90 ? (240, 170 + Double(y) * 0.3, 120) : (30, 25, 28) }))
        XCTAssertGreaterThan(at(sunset, 120, 50), 0.9)
        XCTAssertLessThan(at(sunset, 120, 130), 0.1)
    }

    /// 自信が無ければ何も返さない
    func testUnsureAnswersNothing() {
        XCTAssertNil(find(picture { x, y in self.trees(x, y) }), "森")
        XCTAssertNil(find(picture { _, y in y < 100 ? (205, 203, 200) : (180, 170, 160) }), "白い壁の部屋")
        XCTAssertNil(find(picture { x, y in y < 60 && x < 50 ? self.blue(y) : self.trees(x, y) }), "端に少しだけ見える空")
        XCTAssertNil(find(picture { _, _ in (12, 12, 20) }), "夜")
        XCTAssertNil(find(picture { _, y in self.blue(y) }), "全部が青い写真（分ける所が無い）")
        XCTAssertNil(PhotoSkyFinder.find(rgba: [1, 2, 3], width: 240, height: 160))
    }
}
