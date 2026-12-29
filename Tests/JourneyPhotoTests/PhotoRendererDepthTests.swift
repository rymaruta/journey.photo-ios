import XCTest
@testable import JourneyPhoto

// **本物の Core Image でしか意味が無い試験**（`PhotoRendererExportTests` と同じく Mac だけ）。
#if canImport(Darwin)
import CoreImage

/// 「くわしく」の2段目（2026-12-29）の画素: 影と光の色、細かい所、白飛びの印、白い所を選ぶ、一部分だけ直す範囲
final class PhotoRendererDepthTests: XCTestCase {

    private typealias Pixel = (Int, Int, Int)

    private func srgb() throws -> CGColorSpace { try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)) }

    /// 画素を1つずつ決めた sRGB の写真
    private func photo(_ width: Int, _ height: Int, _ pixel: (Int, Int) -> Pixel) throws -> PhotoRenderer.Loaded {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let p = pixel(x, y), i = (y * width + x) * 4
                (bytes[i], bytes[i + 1], bytes[i + 2]) = (UInt8(clamping: p.0), UInt8(clamping: p.1), UInt8(clamping: p.2))
            }
        }
        let space = try srgb()
        let image = try bytes.withUnsafeMutableBytes { raw -> CGImage in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                                  bytesPerRow: width * 4, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            return try XCTUnwrap(context.makeImage())
        }
        return PhotoRenderer.Loaded(image: CIImage(cgImage: image), colorSpace: space)
    }

    private func pixels(_ image: CGImage) throws -> [Pixel] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let space = try srgb()
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: image.width, height: image.height,
                                                  bitsPerComponent: 8, bytesPerRow: image.width * 4, space: space,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return stride(from: 0, to: bytes.count, by: 4).map { (Int(bytes[$0]), Int(bytes[$0 + 1]), Int(bytes[$0 + 2])) }
    }

    private func draw(_ recipe: PhotoRecipe, _ loaded: PhotoRenderer.Loaded) throws -> [Pixel] {
        try pixels(XCTUnwrap(PhotoRenderer.shared.preview(recipe, loaded: loaded)))
    }

    private func stats(_ values: [Double]) -> (mean: Double, spread: Double) {
        let mean = values.reduce(0, +) / Double(values.count)
        return (mean, (values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)).squareRoot())
    }

    private func luma(_ p: Pixel) -> Double { 0.3 * Double(p.0) + 0.59 * Double(p.1) + 0.11 * Double(p.2) }

    /// 決まった並びの乱数（0…1）
    private struct Dice {
        var seed: UInt64 = 7
        mutating func roll() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 40) / Double(1 << 24)
        }
    }

    func testPartsExist() {
        for name in ["CIGaussianBlur", "CIColorClamp", "CIDifferenceBlendMode", "CIAreaAverage", "CIBlendWithMask", "CIColorMatrix",
                     "CILinearToSRGBToneCurve", "CISRGBToneCurveToLinear", "CISharpenLuminance",
                     "CILinearGradient", "CIRadialGradient", "CIColorPolynomial", "CIConstantColorGenerator",
                     "CIPerspectiveTransform"] {
            XCTAssertNotNil(CIFilter(name: name), name)
        }
    }

    /// 影は青く、明るい所は暖かく。灰色の明るさは大きく変わらない
    func testGradingReachesThePixels() throws {
        let loaded = try photo(64, 32) { x, _ in x < 32 ? (60, 60, 60) : (205, 205, 205) }
        var g = PhotoColorGrading()
        g[.shadows] = .init(hue: 215, amount: 0.5)
        g[.highlights] = .init(hue: 36, amount: 0.5)
        let out = try draw(PhotoRecipe(grading: g), loaded)
        let dark = out[16 * 64 + 10], bright = out[16 * 64 + 54]
        XCTAssertGreaterThan(dark.2, dark.0 + 15, "\(dark)")
        XCTAssertGreaterThan(bright.0, bright.2 + 15, "\(bright)")
        XCTAssertEqual(luma(dark), 60, accuracy: 8, "\(dark)")
        XCTAssertEqual(luma(bright), 205, accuracy: 8, "\(bright)")
    }

    /// 色のノイズ: 色のばらつきは減り、明るさのばらつきと、物の色の境目は残る
    func testColorNoiseSmoothsOnlyTheColor() throws {
        var dice = Dice()
        // 左は灰色、右は赤。どちらにも色だけのざらつき（明るさは同じ）と、明るさのざらつきを足す
        let loaded = try photo(400, 200) { x, _ in
            let c = (dice.roll() - 0.5) * 24, y = (dice.roll() - 0.5) * 10
            let base: Pixel = x < 200 ? (120, 120, 120) : (190, 70, 60)
            return (base.0 + Int((c + y).rounded()), base.1 + Int((-c * 0.51 + y).rounded()), base.2 + Int(y.rounded()))
        }
        let before = try draw(PhotoRecipe(), loaded), after = try draw(PhotoRecipe(colorNoise: 1), loaded)
        func look(_ p: [Pixel], _ xs: Range<Int>) -> (color: (mean: Double, spread: Double), light: (mean: Double, spread: Double)) {
            let picked = (20..<180).flatMap { y in xs.map { p[y * 400 + $0] } }
            return (stats(picked.map { Double($0.0 - $0.1) }), stats(picked.map(luma)))
        }
        let was = look(before, 20..<180), now = look(after, 20..<180)
        XCTAssertLessThan(now.color.spread, was.color.spread * 0.5, "\(was) → \(now)")
        XCTAssertEqual(now.light.spread, was.light.spread, accuracy: was.light.spread * 0.15, "明るさの細かさは残す")
        XCTAssertEqual(now.light.mean, was.light.mean, accuracy: 1.5)
        // 境目のすぐ左（3〜6 画素）に赤がにじまない
        let edgeWas = look(before, 194..<198).color.mean, edgeNow = look(after, 194..<198).color.mean
        XCTAssertEqual(edgeNow, edgeWas, accuracy: 12, "境目から色がにじむ")
    }

    /// ざらつき防止: 平らな所のざらつきは強めず、境目は強めたまま
    func testMaskedSharpenLeavesTheFlatPart() throws {
        var dice = Dice()
        let loaded = try photo(1920, 200) { x, _ in
            let noise = Int(((dice.roll() - 0.5) * 8).rounded())
            let base = x < 960 ? 110 : (x / 40 % 2 == 0 ? 80 : 160)
            return (base + noise, base + noise, base + noise)
        }
        func look(_ recipe: PhotoRecipe) throws -> (flat: Double, edges: Double) {
            let p = try draw(recipe, loaded)
            func spread(_ xs: Range<Int>) -> Double { stats((40..<160).flatMap { y in xs.map { luma(p[y * 1920 + $0]) } }).spread }
            return (spread(100..<860), spread(1000..<1860))
        }
        let plain = try look(PhotoRecipe()), sharp = try look(PhotoRecipe(sharpness: 1))
        let masked = try look(PhotoRecipe(sharpness: 1, sharpenMasking: 1))
        XCTAssertGreaterThan(sharp.flat, plain.flat * 1.2, "前提: ふつうのシャープはざらつきも強くする")
        XCTAssertLessThan(masked.flat - plain.flat, (sharp.flat - plain.flat) * 0.4, "\(plain) \(sharp) \(masked)")
        XCTAssertGreaterThan(masked.edges, plain.edges, "境目は強くなる")
    }

    /// 粒を大きくしても、見本と書き出しで粒の強さがそろい、写真の明るさは変わらない（`testGrainLooksTheSameAtEverySize` と同じ見方）
    func testLargeGrainLooksTheSameAtEverySize() throws {
        func spread(_ width: Int, size: Double) throws -> (mean: Double, spread: Double) {
            let loaded = try photo(width, width / 4) { _, _ in (128, 128, 128) }
            let p = try draw(PhotoRecipe(grain: 1, grainSize: size), loaded)
            let cells = 200, rows = cells / 4
            var sums = [Double](repeating: 0, count: cells * rows), counts = sums
            for (i, value) in p.enumerated() {
                let cell = min(i / width * cells / width, rows - 1) * cells + i % width * cells / width
                sums[cell] += luma(value)
                counts[cell] += 1
            }
            return stats(zip(sums, counts).map { $0 / $1 })
        }
        let preview = try spread(1200, size: 1), post = try spread(1920, size: 1), saved = try spread(4096, size: 1)
        XCTAssertEqual(post.spread / preview.spread, 1, accuracy: 0.15, "\(preview) \(post)")
        XCTAssertEqual(saved.spread / preview.spread, 1, accuracy: 0.15, "\(preview) \(saved)")
        XCTAssertEqual(preview.mean, 128, accuracy: 4)
        XCTAssertGreaterThan(preview.spread, try spread(1200, size: 0).spread * 1.5, "粒を大きくしても見た目が変わらない")
    }

    /// 周辺光量の広がり: 広げると、真ん中に近い所まで暗くなる。真ん中は暗くしない
    func testVignetteSpreadReachesInward() throws {
        let loaded = try photo(400, 300) { _, _ in (160, 160, 160) }
        func at(_ x: Int, _ spread: Double) throws -> Double {
            luma(try draw(PhotoRecipe(vignette: -1, vignetteSpread: spread), loaded)[150 * 400 + x])
        }
        XCTAssertLessThan(try at(30, 1), try at(30, 0) - 3)
        XCTAssertGreaterThanOrEqual(try at(30, -1), try at(30, 0))
        XCTAssertEqual(try at(200, 1), 160, accuracy: 6)
    }

    /// 白飛びの印は見本の絵だけに付く
    func testClippedMarks() throws {
        let loaded = try photo(40, 20) { x, _ in x < 13 ? (255, 255, 255) : (x < 26 ? (120, 120, 120) : (0, 0, 0)) }
        let image = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(), loaded: loaded))
        let p = try pixels(XCTUnwrap(PhotoRenderer.light(of: image, marks: true, counts: false).image))
        let row = 10 * 40
        XCTAssertGreaterThan(p[row + 5].0, p[row + 5].1 + 150, "\(p[row + 5])")
        XCTAssertEqual(p[row + 20].0, 120, accuracy: 2)
        XCTAssertGreaterThan(p[row + 35].2, p[row + 35].0 + 150, "\(p[row + 35])")
    }

    /// 夜景の街灯のような小さな白飛びも、印と同じ画素で数える（縮めてから数えると、周りとならされて「なし」になる）
    func testSmallHighlightsAreCounted() throws {
        let loaded = try photo(1200, 800) { x, y in x % 300 < 2 && y % 200 < 2 ? (255, 255, 255) : (40, 40, 60) }
        let image = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(), loaded: loaded))
        for marks in [false, true] {
            let light = PhotoRenderer.light(of: image, marks: marks, counts: true), graph = try XCTUnwrap(light.graph)
            XCTAssertEqual(graph.clipped.blown, 64.0 / (1200 * 800), accuracy: 1e-5)
            XCTAssertEqual(graph.clipped.crushed, 0)
            XCTAssertTrue(graph.spoken.contains(L("1%未満", "under 1%")))
            let p = try pixels(light.image)[200 * 1200 + 300]
            XCTAssertEqual(p.0 > p.1 + 150, marks, "\(p)")
        }
    }

    /// 白い所を選ぶと、その色が灰色になる。押した所は切り抜きと上下の向きどおり
    func testWhiteBalanceMakesThePickGray() throws {
        // 左上だけ、青みがかった灰色。ほかは強い赤
        let loaded = try photo(300, 200) { x, y in x < 100 && y < 100 ? (128, 131, 138) : (200, 40, 40) }
        let answer = try XCTUnwrap(PhotoRenderer.shared.whiteBalance(at: CGPoint(x: 0.15, y: 0.2), geometry: .identity, loaded: loaded))
        XCTAssertGreaterThan(answer.temperature, 0.05, "青い所を直すので暖かく")
        let p = try draw(PhotoRecipe(temperature: answer.temperature, tint: answer.tint), loaded)[40 * 300 + 45]
        XCTAssertEqual(p.0, p.1, accuracy: 2, "\(answer) \(p)")
        XCTAssertEqual(p.2, p.1, accuracy: 2, "\(answer) \(p)")
        // 左右反転した写真では、右上がその所
        let flipped = try XCTUnwrap(PhotoRenderer.shared.whiteBalance(at: CGPoint(x: 0.85, y: 0.2),
                                                                      geometry: PhotoGeometry(flipped: true), loaded: loaded))
        XCTAssertEqual(flipped.temperature, answer.temperature, accuracy: 0.03)
        let black = try photo(30, 30) { _, _ in (0, 0, 0) }
        XCTAssertNil(PhotoRenderer.shared.whiteBalance(at: CGPoint(x: 0.5, y: 0.5), geometry: .identity, loaded: black))
    }

    // MARK: - 一部分だけ直す範囲

    private func circle(exposure: Double = 1, inverted: Bool = false) -> PhotoRegion {
        var region = PhotoRegion(kind: .radial, x: 0.25, y: 0.3, radius: 0.1, inverted: inverted)
        region.recipe.exposure = exposure
        return region
    }

    /// 丸の中だけ明るくなる。上下は写真どおり、縁の半ばでは半分だけ効く
    func testCircleBrightensOnlyInside() throws {
        let loaded = try photo(400, 300) { _, _ in (100, 100, 100) }
        let out = try draw(PhotoRecipe(regions: [circle()]), loaded)
        func at(_ x: Int, _ y: Int) -> Int { out[y * 400 + x].1 }
        // 露出 +1 段は光の量が2倍（100 → 約 138）
        XCTAssertEqual(at(100, 90), 138, accuracy: 4)
        XCTAssertEqual(at(130, 90), 121, accuracy: 5, "効く所（半径 20）と外（半径 40）の真ん中")
        for (x, y) in [(300, 90), (100, 210), (100, 135), (300, 210)] { XCTAssertEqual(at(x, y), 100, accuracy: 1, "(\(x), \(y))") }
        let outside = try draw(PhotoRecipe(regions: [circle(inverted: true)]), loaded)
        XCTAssertEqual(outside[90 * 400 + 100].1, 100, accuracy: 1)
        XCTAssertEqual(outside[210 * 400 + 300].1, 138, accuracy: 4)
        // 足しただけの範囲は、何も変えない
        XCTAssertEqual(try draw(PhotoRecipe(regions: [circle(exposure: 0)]), loaded)[90 * 400 + 100].1, 100, accuracy: 1)
    }

    /// まっすぐは、選んだ向きの側だけに効く
    func testLinearBrightensTheChosenSide() throws {
        let loaded = try photo(400, 300) { _, _ in (100, 100, 100) }
        func draw(_ angle: Double) throws -> [Pixel] {
            var region = PhotoRegion(kind: .linear, x: 0.5, y: 0.5, angle: angle, feather: 0.2)
            region.recipe.exposure = 1
            return try self.draw(PhotoRecipe(regions: [region]), loaded)
        }
        let top = try draw(-.pi / 2)
        XCTAssertEqual(top[20 * 400 + 200].1, 138, accuracy: 4)
        XCTAssertEqual(top[280 * 400 + 200].1, 100, accuracy: 1)
        XCTAssertEqual(top[150 * 400 + 200].1, 121, accuracy: 5)
        let right = try draw(0)
        XCTAssertEqual(right[150 * 400 + 380].1, 138, accuracy: 4)
        XCTAssertEqual(right[150 * 400 + 20].1, 100, accuracy: 1)
    }

    /// 切り抜き、回転、反転、傾きの後でも、範囲は写真の同じ所に付く
    func testRegionsFollowTheGeometry() throws {
        let loaded = try photo(400, 300) { x, y in (60 + x / 4, 80 + y / 4, 90) }
        var line = PhotoRegion(kind: .linear, x: 0.6, y: 0.5, angle: 0.7, feather: 0.4)
        line.recipe.exposure = -1
        var sky = PhotoRegion(kind: .sky, feather: 0.1, matte: PhotoMatte(values: (0..<30).flatMap { y in (0..<40).map { $0 < 10 && y < 9 ? Float(1) : 0 } },
                                                                          width: 40, height: 30))
        sky.recipe.exposure = 1
        let regions = [circle(), line, sky]
        // 先に範囲だけを直した写真に、後から形を当てた物と比べる
        let edited = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(regions: regions), loaded: loaded))
        let after = PhotoRenderer.Loaded(image: CIImage(cgImage: edited), colorSpace: loaded.colorSpace)
        for geometry in [PhotoGeometry(quarterTurns: 1), PhotoGeometry(flipped: true),
                         PhotoGeometry(quarterTurns: 3, flipped: true, crop: PhotoCropRect(x: 0.1, y: 0.2, width: 0.7, height: 0.6)),
                         PhotoGeometry(straighten: 9)] {
            let a = try draw(PhotoRecipe(geometry: geometry, regions: regions), loaded), b = try draw(PhotoRecipe(geometry: geometry), after)
            XCTAssertEqual(a.count, b.count)
            let worst = zip(a, b).map { max(abs($0.0 - $1.0), abs($0.1 - $1.1), abs($0.2 - $1.2)) }.max() ?? 255
            XCTAssertLessThanOrEqual(worst, 4, "\(geometry)")
        }
    }

    // MARK: - 遠近

    private let tilts = [PhotoGeometry(vertical: 1), PhotoGeometry(vertical: -0.5, horizontal: 0.6),
                         PhotoGeometry(quarterTurns: 1, flipped: true, straighten: 7, vertical: 0.8, horizontal: -1)]

    /// 直した後に黒い余白や透けが出ない（縁の画素まで元の色）。書き出しの大きさの上限も超えない
    func testPerspectiveLeavesNoEmptyEdge() throws {
        let loaded = try photo(1200, 800) { _, _ in (180, 170, 160) }
        for geometry in tilts {
            let image = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(geometry: geometry), loaded: loaded))
            XCTAssertLessThanOrEqual(max(image.width, image.height), 1200)
            for p in try pixels(image) where abs(p.0 - 180) > 2 || abs(p.1 - 170) > 2 || abs(p.2 - 160) > 2 {
                XCTFail("\(geometry) \(p)")
                break
            }
        }
    }

    /// 印を付けた所が、計算（`PhotoFrameMap`。写真の上の点はこれで置く）と同じ所に写る。小さい見本でも大きい絵でも
    func testPerspectiveMatchesTheMap() throws {
        for geometry in tilts {
            for (width, height) in [(600, 400), (1800, 1200)] {
                let mark = (x: 0.45, y: 0.55)
                let loaded = try photo(width, height) { x, y in
                    hypot(Double(x) - mark.x * Double(width), Double(y) - mark.y * Double(height)) < Double(width) * 0.02 ? (255, 0, 0) : (90, 90, 90)
                }
                let image = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(geometry: geometry), loaded: loaded))
                let reds = try pixels(image).enumerated().filter { $0.element.0 > 200 && $0.element.1 < 60 }.map(\.offset)
                XCTAssertGreaterThan(reds.count, 20, "\(geometry)")
                let x = reds.map { Double($0 % image.width) + 0.5 }.reduce(0, +) / Double(max(reds.count, 1)) / Double(image.width)
                let y = reds.map { Double($0 / image.width) + 0.5 }.reduce(0, +) / Double(max(reds.count, 1)) / Double(image.height)
                let map = try XCTUnwrap(PhotoFrameMap(width: Double(width), height: Double(height), geometry: geometry))
                let expected = map.shown(mark.x, mark.y)
                XCTAssertEqual(x, expected.x, accuracy: 0.01, "\(geometry) \(width)")
                XCTAssertEqual(y, expected.y, accuracy: 0.01, "\(geometry) \(width)")
            }
        }
    }

    /// 遠近を直しても、範囲は写真の同じ所に付く
    func testRegionsFollowThePerspective() throws {
        let loaded = try photo(400, 300) { x, y in (60 + x / 4, 80 + y / 4, 90) }
        var line = PhotoRegion(kind: .linear, x: 0.6, y: 0.5, angle: 0.7, feather: 0.4)
        line.recipe.exposure = -1
        let regions = [circle(), line]
        let edited = try XCTUnwrap(PhotoRenderer.shared.preview(PhotoRecipe(regions: regions), loaded: loaded))
        let after = PhotoRenderer.Loaded(image: CIImage(cgImage: edited), colorSpace: loaded.colorSpace)
        for geometry in tilts {
            let a = try draw(PhotoRecipe(geometry: geometry, regions: regions), loaded), b = try draw(PhotoRecipe(geometry: geometry), after)
            XCTAssertEqual(a.count, b.count)
            let worst = zip(a, b).map { max(abs($0.0 - $1.0), abs($0.1 - $1.1), abs($0.2 - $1.2)) }.max() ?? 255
            XCTAssertLessThanOrEqual(worst, 6, "\(geometry)")
        }
    }

    /// 小さい見本と大きい書き出しで、同じ所に同じだけ効く
    func testRegionsLookTheSameAtEverySize() throws {
        var line = PhotoRegion(kind: .linear, x: 0.5, y: 0.6, angle: -1.2, feather: 0.5)
        line.recipe.exposure = 1
        let recipe = PhotoRecipe(regions: [circle(), line])
        func samples(_ width: Int) throws -> [Int] {
            let height = width * 3 / 4, out = try draw(recipe, photo(width, height) { _, _ in (90, 90, 90) })
            return (1..<12).flatMap { y in (1..<16).map { x in out[(y * height / 12) * width + x * width / 16].1 } }
        }
        for (small, large) in zip(try samples(480), try samples(1920)) { XCTAssertEqual(small, large, accuracy: 3) }
    }

    /// 切り抜きの絵は上下が写真どおり。上の3割だけに効く
    func testMatteIsNotUpsideDown() throws {
        var region = PhotoRegion(kind: .sky, feather: 0, matte: PhotoMatte(values: (0..<30).flatMap { y in (0..<40).map { _ in Float(y < 9 ? 1 : 0) } },
                                                                           width: 40, height: 30))
        region.recipe.exposure = 1
        let out = try draw(PhotoRecipe(regions: [region]), photo(400, 300) { _, _ in (100, 100, 100) })
        XCTAssertEqual(out[40 * 400 + 200].1, 138, accuracy: 4)
        for y in [130, 280] { XCTAssertEqual(out[y * 400 + 200].1, 100, accuracy: 1) }
        // 縁の画素まで効く
        XCTAssertEqual(out[0].1, 138, accuracy: 4)
        XCTAssertEqual(out[399].1, 138, accuracy: 4)
    }

    /// 選んだ所を示す色は見本だけに出る
    func testTintShowsOnlyTheSelectedPlace() throws {
        let loaded = try photo(400, 300) { _, _ in (100, 100, 100) }
        let recipe = PhotoRecipe(regions: [circle(exposure: 0)])
        let p = try pixels(XCTUnwrap(PhotoRenderer.shared.preview(recipe, loaded: loaded, tint: circle(exposure: 0))))
        XCTAssertGreaterThan(p[90 * 400 + 100].0, p[90 * 400 + 100].1 + 40, "\(p[90 * 400 + 100])")
        XCTAssertEqual(p[210 * 400 + 300].0, 100, accuracy: 1)
    }

    func testSkyIsFoundInAPhoto() throws {
        let loaded = try photo(1200, 800) { x, y in
            y < 400 ? (90 + y / 8, 140 + y / 10, 215) : ((x / 12 + y / 12) % 2 == 0 ? (40, 70, 30) : (80, 115, 50))
        }
        guard case .found(let matte) = PhotoRenderer.shared.findRegion(.sky, in: loaded) else { return XCTFail("空が見つからない") }
        let bytes = try XCTUnwrap(matte.bytes)
        XCTAssertGreaterThan(bytes[matte.height / 4 * matte.width + matte.width / 2], 230)
        XCTAssertLessThan(bytes[matte.height * 3 / 4 * matte.width + matte.width / 2], 25)
        let forest = try photo(600, 400) { x, y in (x / 8 + y / 8) % 2 == 0 ? (40, 70, 30) : (80, 115, 50) }
        XCTAssertEqual(PhotoRenderer.shared.findRegion(.sky, in: forest), .notFound)
    }
}
#endif
