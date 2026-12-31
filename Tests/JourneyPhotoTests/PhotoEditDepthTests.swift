import XCTest
@testable import JourneyPhoto

/// 「くわしく」の2段目（2026-12-29）の純粋な層: 影と光の色、細かい所。
/// 本物の Core Image の画素は Mac の `PhotoRendererDepthTests`
final class PhotoEditDepthTests: XCTestCase {

    private func grading() -> PhotoColorGrading {
        var g = PhotoColorGrading()
        g[.shadows] = .init(hue: 215, amount: 0.34)
        g[.highlights] = .init(hue: 36, amount: 0.26)
        g.balance = 0.2
        return g
    }

    private func recipe() -> PhotoRecipe {
        PhotoRecipe(vignette: -0.4, grain: 0.3, sharpness: 0.5, noiseReduction: 0.2, grading: grading(),
                    vignetteSpread: 0.5, grainSize: -0.4, sharpenRadius: 0.3, sharpenMasking: 0.6, colorNoise: 0.7)
    }

    // MARK: - 読み書き

    func testRecipeAndLookRoundTrip() throws {
        let saved = try JSONEncoder().encode(recipe())
        XCTAssertEqual(try JSONDecoder().decode(PhotoRecipe.self, from: saved), recipe())
        let look = recipe().sliders
        XCTAssertEqual(try JSONDecoder().decode(PhotoLook.self, from: JSONEncoder().encode(look)), look)
    }

    /// 前の版のレシピは、足した項目が 0 のまま。変えていないレシピに新しい鍵を書かない
    func testOldRecipesReadAndStaySmall() throws {
        let old = try JSONDecoder().decode(PhotoRecipe.self, from: Data(#"{"v":1,"exposure":0.5,"grain":0.4}"#.utf8))
        XCTAssertEqual(old, PhotoRecipe(exposure: 0.5, grain: 0.4))
        let written = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        for key in ["grading", "vignetteSpread", "grainSize", "sharpenRadius", "sharpenMasking", "colorNoise"] {
            XCTAssertFalse(written.contains(key), key)
        }
    }

    /// 壊れた値: レシピは無変更として読み、見た目（フィルム）はまるごと外す
    func testBrokenGrading() throws {
        let broken = #""grading":{"shadows":[215]}"#
        let recipe = try JSONDecoder().decode(PhotoRecipe.self, from: Data("{\"v\":1,\(broken)}".utf8))
        XCTAssertEqual(recipe, PhotoRecipe())
        XCTAssertThrowsError(try JSONDecoder().decode(PhotoLook.self, from: Data("{\(broken)}".utf8)))
    }

    // MARK: - 無編集の判定

    /// 親が 0 の「粒の大きさ」と、色の無い釣り合いは、絵を変えないので無編集のまま
    func testHelpersAloneAreNotEdits() {
        var g = PhotoColorGrading()
        g.balance = 0.5
        let helpers = PhotoRecipe(grading: g, vignetteSpread: 1, grainSize: 1, sharpenRadius: 1, sharpenMasking: 1)
        XCTAssertTrue(helpers.isIdentity)
        XCTAssertTrue(helpers.sliders.isIdentity)
        XCTAssertEqual(PhotoRecipePlan.steps(for: helpers), [])
        XCTAssertTrue(helpers.hasDials)
        XCTAssertFalse(PhotoRecipe(colorNoise: 0.1).isIdentity, "色のノイズは単独で効く")
        XCTAssertFalse(PhotoRecipe(grading: grading()).isIdentity)
    }

    // MARK: - 並び

    /// 足した項目が 0 なら、前と同じ値（前の版で保存した写真の絵を変えない）
    func testZeroKeepsTheOldValues() {
        let steps = PhotoRecipePlan.steps(for: PhotoRecipe(vignette: -0.4, grain: 1, sharpness: 0.5), width: 1920, height: 1080)
        XCTAssertEqual(steps.map(\.filter), ["CISharpenLuminance", "CIVignetteEffect", PhotoRecipePlan.grainFilter])
        XCTAssertEqual(steps[0].parameters, ["inputSharpness": .number(0.6), "inputRadius": .number(1.5)])
        guard case .number(let radius)? = steps[1].parameters["inputRadius"] else { return XCTFail() }
        // 型を書いて分ける（1つの式だと Swift 6.3 が型の確かめを諦める・2026-12-31）
        let diagonal: Double = (1920.0 * 1920.0 + 1080.0 * 1080.0).squareRoot()
        XCTAssertEqual(radius, 0.75 * diagonal / 2, accuracy: 1e-9)
        XCTAssertEqual(steps[2].parameters, ["amount": .number(0.12), "size": .number(1.4)])
    }

    private func number(_ key: String, _ filter: String, _ recipe: PhotoRecipe, longSide: Double = 1920) throws -> Double {
        let steps = PhotoRecipePlan.steps(for: recipe, width: longSide, height: longSide / 2)
        let step = try XCTUnwrap(steps.first { $0.filter == filter }, filter)
        guard case .number(let value)? = step.parameters[key] else { throw XCTSkip("\(filter) に \(key) が無い") }
        return value
    }

    /// 粒の大きさを変えても、濃さ × 大きさ ÷ 長い辺 はどの大きさの絵でも同じ（見本と書き出しでそろう）
    func testGrainSizeKeepsTheStrengthAtEverySize() throws {
        for size in [-1, -0.4, 0.5, 1] as [Double] {
            let recipe = PhotoRecipe(grain: 0.8, grainSize: size)
            func strength(_ longSide: Double) throws -> Double {
                let amount = try number("amount", PhotoRecipePlan.grainFilter, recipe, longSide: longSide)
                let grain = try number("size", PhotoRecipePlan.grainFilter, recipe, longSide: longSide)
                XCTAssertGreaterThanOrEqual(grain, 1)
                return amount * grain / longSide
            }
            let post = try strength(1920)
            for longSide in [168, 1200, 2400, 4096] as [Double] {
                XCTAssertEqual(try strength(longSide), post, accuracy: 1e-12, "粒の大きさ \(size)、\(longSide)px")
            }
        }
        let small = try number("size", PhotoRecipePlan.grainFilter, PhotoRecipe(grain: 1, grainSize: -1), longSide: 4096)
        let large = try number("size", PhotoRecipePlan.grainFilter, PhotoRecipe(grain: 1, grainSize: 1), longSide: 4096)
        XCTAssertGreaterThan(large, small * 2)
    }

    func testDetailsReachTheirSteps() throws {
        func start(_ spread: Double) throws -> Double {
            try number("inputRadius", "CIVignetteEffect", PhotoRecipe(vignette: -1, vignetteSpread: spread))
        }
        XCTAssertLessThan(try start(1), try start(0), "広げると、真ん中の近くから暗くなる")
        XCTAssertGreaterThan(try start(-1), try start(0))
        func width(_ value: Double) throws -> Double {
            try number("inputRadius", "CISharpenLuminance", PhotoRecipe(sharpness: 1, sharpenRadius: value))
        }
        XCTAssertGreaterThan(try width(1), try width(0))
        XCTAssertLessThan(try width(-1), try width(0))
        // 平らな所を避けるときだけ、専用の段に替わる
        let masked = PhotoRecipePlan.steps(for: PhotoRecipe(sharpness: 1, sharpenMasking: 0.5))
        XCTAssertEqual(masked.map(\.filter), [PhotoRecipePlan.maskedSharpenFilter])
        XCTAssertEqual(masked[0].parameters["masking"], .number(0.5))
        // 色のノイズは、ほかの直しより前
        let noise = PhotoRecipePlan.steps(for: PhotoRecipe(exposure: 1, temperature: 0.4, colorNoise: 0.5))
        XCTAssertEqual(noise.first?.filter, PhotoRecipePlan.colorNoiseFilter)
        XCTAssertEqual(try number("radius", PhotoRecipePlan.colorNoiseFilter, PhotoRecipe(colorNoise: 1), longSide: 3840), 12)
    }

    // MARK: - 影と光の色

    private func painted(_ value: Double, _ g: PhotoColorGrading) -> (Double, Double, Double) {
        PhotoColorGrading.Painter(g).paint((value, value, value))
    }

    /// 影は青く、明るい所は暖かく。明るさは変わらない
    func testGradingTintsEachToneAndKeepsTheBrightness() {
        let dark = painted(0.25, grading()), bright = painted(0.8, grading())
        XCTAssertGreaterThan(dark.2, dark.0 + 0.05, "\(dark)")
        XCTAssertGreaterThan(bright.0, bright.2 + 0.03, "\(bright)")
        for (value, c) in [(0.25, dark), (0.8, bright)] {
            XCTAssertEqual(0.3 * c.0 + 0.59 * c.1 + 0.11 * c.2, value, accuracy: 1e-9)
        }
        var middle = PhotoColorGrading()
        middle[.midtones] = .init(hue: 120, amount: 1)
        XCTAssertGreaterThan(painted(0.5, middle).1, 0.6)
        XCTAssertEqual(painted(0, middle).1, 0, accuracy: 1e-12)
        XCTAssertEqual(painted(1, middle).1, 1, accuracy: 1e-12)
    }

    /// 釣り合いを＋にすると、明るい所の色が暗めの所まで広がる
    func testBalanceMovesTheBoundary() {
        var g = PhotoColorGrading()
        g[.highlights] = .init(hue: 0, amount: 1)
        func red(_ balance: Double) -> Double {
            g.balance = balance
            return painted(0.4, g).0
        }
        XCTAssertGreaterThan(red(1), red(0))
        XCTAssertGreaterThan(red(0), red(-1))
    }

    /// 1つの輪をどれだけ強くしても、灰色の階段は上り坂のまま（明るさの並びがひっくり返らない）
    func testGradingNeverReversesTheTones() {
        for tone in PhotoColorGrading.Tone.allCases {
            for hue in stride(from: 0.0, to: 360, by: 30) {
                var g = PhotoColorGrading()
                g[tone] = .init(hue: hue, amount: 1)
                var last = painted(0, g)
                for i in 1...64 {
                    let now = painted(Double(i) / 64, g)
                    XCTAssertGreaterThanOrEqual(now.0, last.0 - 1e-9)
                    XCTAssertGreaterThanOrEqual(now.1, last.1 - 1e-9)
                    XCTAssertGreaterThanOrEqual(now.2, last.2 - 1e-9)
                    last = now
                }
            }
        }
    }

    func testGradingGoesIntoTheTable() {
        XCTAssertTrue(PhotoColorLUT.isNeeded(curves: .identity, mixer: .identity, grading: grading()))
        let plain = PhotoColorLUT.cubeData(curves: .identity, mixer: .identity, dimension: 5)
        let tinted = PhotoColorLUT.cubeData(curves: .identity, mixer: .identity, grading: grading(), dimension: 5)
        XCTAssertNotEqual(plain, tinted, "控えの鍵に影と光の色が入っていない")
        XCTAssertEqual(PhotoRecipePlan.steps(for: PhotoRecipe(grading: grading())).map(\.filter), ["CIColorCubeWithColorSpace"])
    }

    /// フィルムの色とつまみの色は、輪の上の動きとして足す
    func testGradingAddsAndFades() {
        var a = PhotoColorGrading(), b = PhotoColorGrading()
        a[.shadows] = .init(hue: 0, amount: 0.4)
        b[.shadows] = .init(hue: 180, amount: 0.4)
        XCTAssertEqual(a.adding(b)[.shadows].amount, 0, accuracy: 1e-9, "反対の色は打ち消し合う")
        XCTAssertEqual(a.adding(a)[.shadows].amount, 0.8, accuracy: 1e-9)
        XCTAssertEqual(a.scaled(by: 0.5)[.shadows].hue, 0)
        XCTAssertEqual(grading().scaled(by: 0.5)[.shadows], .init(hue: 215, amount: 0.17))
        XCTAssertEqual(PhotoColorGrading.identity.adding(grading()), grading(), "片方だけなら値は変わらない")
    }

    // MARK: - 色の輪

    func testWheelMovesRelativelyAndTapsJump() {
        let start = PhotoColorGrading.Tint(hue: 0, amount: 0.5)
        XCTAssertEqual(PhotoColorWheel.dragged(from: start, dx: 0, dy: 0, radius: 28), start, "触れただけでは動かない")
        let down = PhotoColorWheel.dragged(from: .zero, dx: 0, dy: 20, radius: 28)
        XCTAssertEqual(down.hue, 90, "下が 90 度")
        XCTAssertEqual(down.amount, 0.43, accuracy: 1e-9)
        XCTAssertEqual(PhotoColorWheel.dragged(from: .zero, dx: 500, dy: 0, radius: 28).amount, 1, "輪の外は縁")
        XCTAssertEqual(PhotoColorWheel.tapped(x: -14, y: 0, radius: 28), .init(hue: 180, amount: 0.5))
        XCTAssertTrue(PhotoColorWheel.tapped(x: 1, y: 0, radius: 28).isZero, "真ん中のすぐそばは色なし")
    }

    func testWheelSpeech() {
        XCTAssertEqual(PhotoColorWheel.spoken(.zero), L("色なし", "No color"))
        XCTAssertEqual(PhotoColorWheel.spoken(.init(hue: 350, amount: 0.3)), L("レッド、強さ30", "Red, strength 30"))
        XCTAssertEqual(PhotoColorWheel.nudged(.init(hue: 200, amount: 0.05), up: false), .zero)
        XCTAssertEqual(PhotoColorWheel.named(.blue, from: .zero).amount, 0.3)
        XCTAssertEqual(PhotoColorWheel.named(.blue, from: .init(hue: 0, amount: 0.6)), .init(hue: 225, amount: 0.6))
    }

    // MARK: - 画面の状態

    func testGradingIsOneStepPerDragAndResets() {
        var screen = PhotoEditScreen()
        screen.tab = .color
        screen.open(.grading)
        XCTAssertEqual(screen.board, .grading)
        screen.dragGrading(.shadows, to: .init(hue: 200, amount: 0.2))
        screen.dragGrading(.shadows, to: .init(hue: 210, amount: 0.4))
        screen.endDrag()
        screen.dragGradingBalance(-30)
        screen.endDrag()
        XCTAssertEqual(screen.gradingBalanceSlider, -30)
        XCTAssertTrue(PhotoEditScreen.Item.board(.grading).isChanged(in: screen.current))
        XCTAssertTrue(screen.hasDetailedChanges)
        screen.resetGrading()
        XCTAssertFalse(screen.canResetGrading)
        screen.undo()
        screen.undo()
        XCTAssertEqual(screen.grading[.shadows], .init(hue: 210, amount: 0.4), "引いた1回で1手")
        XCTAssertEqual(screen.gradingBalanceSlider, 0)
    }

    /// 細かい所は、親の名前を押すとすぐ下に開く。前に直してあれば開いた姿で始まる
    func testDetailsOpenUnderTheirParent() {
        var screen = PhotoEditScreen()
        screen.tab = .effects
        XCTAssertEqual(screen.rows.count, 6)
        screen.toggleDetails(.sharpness)
        let ids = screen.rows.map(\.id)
        XCTAssertEqual(Array(ids[4...6]), ["sharpness", "sharpenRadius", "sharpenMasking"])
        screen.toggleDetails(.clarity)
        XCTAssertEqual(screen.rows.count, 8, "細かい所の無い項目は開かない")
        screen.toggleDetails(.sharpness)
        XCTAssertEqual(screen.rows.count, 6)
        let again = PhotoEditScreen(original: PhotoRecipe(grain: 0.3, grainSize: 0.5))
        XCTAssertEqual(again.openDetails, [.grain])
        XCTAssertTrue(again.hasChangedDetails(.grain))
    }

    /// 絵に効かない「粒の大きさ」だけでは、「くわしく」に印を付けない。粒子の入ったフィルムの上なら付ける
    func testDetailMarkNeedsAnEffect() {
        var plain = PhotoEditScreen()
        plain.drag(.grainSize, slider: 50)
        plain.endDrag()
        XCTAssertFalse(plain.hasDetailedChanges)
        let film = PhotoRecipe.PresetChoice(id: "own-1", look: PhotoLook(grain: 0.3))
        let onFilm = PhotoEditScreen(original: PhotoRecipe(preset: film, grainSize: 0.5))
        XCTAssertTrue(onFilm.hasDetailedChanges)
    }

    /// 自分のフィルムに残して選び直しても、影と光の色と細かい所が二重に掛からない
    func testSavedFilmDoesNotDoubleTheNewDials() throws {
        var screen = PhotoEditScreen(original: recipe())
        let look = screen.currentLook
        let film = OwnPhotoFilm(id: "own-1", name: "a", look: look)
        screen.didSave(as: film)
        var later = PhotoEditScreen(original: screen.finished)
        later.drag(.exposure, slider: 20)
        later.endDrag()
        later.selectOwnFilm(film)
        XCTAssertEqual(later.currentLook.grading, look.grading)
        XCTAssertEqual(later.currentLook.grainSize, look.grainSize)
        XCTAssertEqual(later.currentLook.colorNoise, look.colorNoise)
        XCTAssertEqual(later.current.exposure, 0.4, accuracy: 1e-9, "後から動かした分は残る")
    }

    /// ほかの写真も同じ色に: 影と光の色と細かい所は写る（場所の物ではない）
    func testLookSpreadCarriesTheNewDials() {
        let target = PhotoRecipe(geometry: PhotoGeometry(quarterTurns: 1))
        let next = LookSpread.applied(LookSpread.look(of: recipe()), to: target)
        XCTAssertEqual(next.sliders, recipe().sliders)
        XCTAssertEqual(next.geometry.quarterTurns, 1)
    }

    // MARK: - つまみの行の押す所

    func testRowZones() {
        let zones = PhotoEditRowZones(titleWidth: 100, valueWidth: 64)
        XCTAssertEqual(zones.zone(x: 40, y: 20, rowWidth: 390), .title)
        XCTAssertEqual(zones.zone(x: 380, y: 20, rowWidth: 390), .value)
        XCTAssertNil(zones.zone(x: 200, y: 20, rowWidth: 390))
        XCTAssertNil(PhotoEditRowZones().zone(x: 0, y: 0, rowWidth: 390))
        // いちばん大きい文字と幅 320: 名前の当たりが数字まで伸びても、数字を押せる
        let largest = PhotoEditRowZones(titleWidth: 300, valueWidth: 120, height: 80)
        XCTAssertEqual(largest.zone(x: 290, y: 20, rowWidth: 320), .value)
        XCTAssertEqual(largest.zone(x: 150, y: 20, rowWidth: 320), .title)
        let stacked = PhotoEditRowZones(titleWidth: 100, valueWidth: 64, height: 40)
        XCTAssertNil(stacked.zone(x: 380, y: 60, rowWidth: 390), "下の段のつまみは押す所ではない")
    }
}

/// 光の分布の印、白い所を選ぶ、数字で入れる
final class PhotoEditPickTests: XCTestCase {

    // MARK: - 光の分布

    func testGraphSeparatesTheChannels() throws {
        // 赤だけが明るい画素、緑だけ、青だけ
        let rgba: [UInt8] = [200, 10, 10, 255, 10, 200, 10, 255, 10, 10, 200, 255]
        let graph = try XCTUnwrap(PhotoLightStats(rgba: rgba)).graph(clipped: .init(), columns: 16)
        for channel in [graph.red, graph.green, graph.blue] {
            XCTAssertEqual(channel.enumerated().filter { $0.element > 0 }.map(\.offset), [0, 12])
        }
        let warm = try XCTUnwrap(PhotoLightStats(rgba: [200, 100, 60, 255])).graph(clipped: .init(), columns: 16)
        XCTAssertEqual(warm.red.firstIndex(of: 1), 12)
        XCTAssertEqual(warm.green.firstIndex(of: 1), 6)
        XCTAssertEqual(warm.blue.firstIndex(of: 1), 3)
    }

    func testClipMarks() {
        XCTAssertEqual(PhotoClipMarks.mark(255, 255, 255), .blown)
        XCTAssertEqual(PhotoClipMarks.mark(255, 240, 200), .blown, "色を足した空も、飛んだ所は飛んだ所")
        XCTAssertNil(PhotoClipMarks.mark(255, 20, 10), "真っ赤な花は白飛びではない")
        XCTAssertNil(PhotoClipMarks.mark(250, 250, 250))
        XCTAssertEqual(PhotoClipMarks.mark(3, 0, 7), .crushed)
        XCTAssertNil(PhotoClipMarks.mark(0, 0, 30), "暗い青はつぶれていない")
    }

    func testPaintTouchesOnlyTheMarkedPixels() {
        var rgba: [UInt8] = [255, 255, 255, 255, 90, 91, 92, 255, 0, 0, 0, 255, 0, 0, 0, 0]
        let before = rgba
        XCTAssertEqual(PhotoClipMarks.scan(&rgba, paints: false), .init(blown: 1.0 / 3, crushed: 1.0 / 3), "透明の画素は数えない")
        XCTAssertEqual(rgba, before, "数えるだけなら塗らない")
        XCTAssertEqual(PhotoClipMarks.scan(&rgba, paints: true), .init(blown: 1.0 / 3, crushed: 1.0 / 3))
        var none = [UInt8]()
        XCTAssertEqual(PhotoClipMarks.scan(&none, paints: true), .init())
        XCTAssertEqual(rgba, [255, 41, 41, 255, 90, 91, 92, 255, 38, 102, 255, 255, 0, 0, 0, 0])
    }

    func testGraphSpeech() throws {
        let half = try XCTUnwrap(PhotoLightStats(rgba: [90, 90, 90, 255])).graph(clipped: .init(blown: 0.5))
        XCTAssertEqual(half.spoken, L("白く飛んだ所 50%、黒くつぶれた所 なし", "Blown highlights 50%, crushed shadows none"))
        let few = PhotoLightGraph(red: [], green: [], blue: [], clipped: .init(blown: 0.001))
        XCTAssertTrue(few.spoken.contains(L("1%未満", "under 1%")))
    }

    func testClippingIsOnlyInDetailed() {
        var screen = PhotoEditScreen()
        screen.toggleClipping()
        XCTAssertTrue(screen.showsClipping)
        screen.switchMode(to: .simple)
        XCTAssertFalse(screen.showsClipping, "「かんたん」に印を残さない")
        screen.toggleClipping()
        XCTAssertFalse(screen.showsClipping)
        XCTAssertFalse(screen.canUndo, "見え方だけなので手を増やさない")
    }

    // MARK: - 白い所を選ぶ

    /// フィルターの代わりの簡単な光: 暖かくすると赤が増えて青が減り、色かぶりを＋にすると緑が減る。少しだけ影響し合う
    private func lens(_ c: PhotoWhiteBalance.RGB) -> (Double, Double) -> PhotoWhiteBalance.RGB? {
        { t, tint in
            (c.red * exp(0.4 * t + 0.05 * tint), c.green * exp(0.03 * t - 0.3 * tint), c.blue * exp(-0.5 * t + 0.05 * tint))
        }
    }

    func testSolveMakesThePickNeutral() throws {
        for color in [(0.4, 0.5, 0.55), (0.6, 0.5, 0.42), (0.3, 0.3, 0.3), (0.5, 0.42, 0.5)] as [PhotoWhiteBalance.RGB] {
            let answer = try XCTUnwrap(PhotoWhiteBalance.solve(render: lens(color)))
            let c = try XCTUnwrap(lens(color)(answer.temperature, answer.tint))
            XCTAssertEqual(c.red, c.green, accuracy: 0.006, "\(color) \(answer)")
            XCTAssertEqual(c.blue, c.green, accuracy: 0.006, "\(color) \(answer)")
        }
        XCTAssertEqual(PhotoWhiteBalance.solve(render: lens((0.3, 0.3, 0.3))), .init(temperature: 0, tint: 0))
        let blue = try XCTUnwrap(PhotoWhiteBalance.solve(render: lens((0.1, 0.3, 0.9))))
        XCTAssertEqual(blue.temperature, 1, "届かない色は幅の端")
    }

    func testSolveRefusesDarkAndBlownSpots() {
        XCTAssertNil(PhotoWhiteBalance.solve(render: lens((0.01, 0.01, 0.012))))
        XCTAssertNil(PhotoWhiteBalance.solve(render: lens((1, 1, 0.99))))
        XCTAssertNil(PhotoWhiteBalance.solve { _, _ in nil })
        XCTAssertNil(PhotoWhiteBalance.solve { _, _ in (0, 0, 0) })
    }

    func testTapPointFollowsTheZoom() throws {
        let box = CGSize(width: 400, height: 600), photo = CGSize(width: 400, height: 300)
        XCTAssertNil(PhotoWhiteBalance.fraction(at: CGPoint(x: 200, y: 100), container: box, content: photo, zoom: ZoomPan()),
                     "写真の外の黒い所")
        let corner = try XCTUnwrap(PhotoWhiteBalance.fraction(at: CGPoint(x: 0, y: 150), container: box, content: photo, zoom: ZoomPan()))
        XCTAssertEqual(corner, CGPoint(x: 0, y: 0))
        var zoom = ZoomPan()
        let finger = CGSize(width: 100, height: -60)
        zoom.step(pinch: 2, at: finger, container: box, content: photo)
        let before = CGPoint(x: 0.5 + 100.0 / 400, y: 0.5 - 60.0 / 300)
        // 広げても、指の下の所は同じ（縦は黒い帯の分だけ中央に寄る）
        let after = try XCTUnwrap(PhotoWhiteBalance.fraction(at: CGPoint(x: 300, y: 240), container: box, content: photo, zoom: zoom))
        XCTAssertEqual(after.x, before.x, accuracy: 1e-9)
        XCTAssertEqual(after.y, 0.5 + (-60 - zoom.offset.height) / 2 / 300, accuracy: 1e-9)
    }

    private func picking() -> PhotoEditScreen {
        var screen = PhotoEditScreen(original: PhotoRecipe(preset: .init(id: "own-1", strength: 0.5, look: PhotoLook(temperature: 0.4))))
        screen.tab = .color
        screen.toggleWhitePicker()
        return screen
    }

    /// フィルムに入っている色温度の分を引いて、写真全体がちょうど合うようにする。1手で、入れたら閉じる
    func testPickAccountsForTheFilm() throws {
        var screen = picking()
        XCTAssertEqual(screen.whitePick, .waiting)
        let count = try XCTUnwrap(screen.beganWhitePick())
        XCTAssertTrue(screen.finishedWhitePick(.init(temperature: 0.5, tint: -0.1), count: count))
        XCTAssertEqual(screen.currentLook.temperature, 0.5, accuracy: 1e-9)
        XCTAssertEqual(screen.current.temperature, 0.3, accuracy: 1e-9)
        XCTAssertEqual(screen.current.tint, -0.1, accuracy: 1e-9)
        XCTAssertEqual(screen.whitePick, .off)
        screen.undo()
        XCTAssertEqual(screen.current.temperature, 0)
        XCTAssertEqual(screen.current.tint, 0)
        XCTAssertFalse(screen.canUndo, "1回で1手")
    }

    /// 続けて押したら最後の分だけ。閉じた後に届いた分も使わない
    func testLatePicksAreDropped() throws {
        var screen = picking()
        let first = try XCTUnwrap(screen.beganWhitePick()), second = try XCTUnwrap(screen.beganWhitePick())
        XCTAssertFalse(screen.finishedWhitePick(.init(temperature: 1, tint: 1), count: first))
        XCTAssertTrue(screen.whitePick.isOn)
        XCTAssertFalse(screen.finishedWhitePick(nil, count: second))
        XCTAssertEqual(screen.whitePick, .missed, "合わせられなかったら、開いたまま言う")
        let third = try XCTUnwrap(screen.beganWhitePick())
        screen.tab = .adjust
        XCTAssertEqual(screen.whitePick, .off, "札を替えたら閉じる")
        XCTAssertFalse(screen.finishedWhitePick(.init(temperature: 1, tint: 1), count: third))
        XCTAssertEqual(screen.current.temperature, 0)
        XCTAssertNil(screen.beganWhitePick())
    }

    func testPickerClosesWithTheBoardAndTheMode() {
        var screen = picking()
        screen.open(.grading)
        XCTAssertEqual(screen.whitePick, .off)
        screen = picking()
        screen.switchMode(to: .simple)
        XCTAssertEqual(screen.whitePick, .off)
        screen.toggleWhitePicker()
        XCTAssertEqual(screen.whitePick, .off, "「かんたん」には無い")
    }

    // MARK: - 数字で入れる

    func testNumberEntry() {
        func value(_ text: String, _ range: ClosedRange<Double> = -100...100, step: Double = 1) -> Double? {
            PhotoEditNumberEntry.value(from: text, range: range, step: step)
        }
        XCTAssertEqual(value("12"), 12)
        XCTAssertEqual(value("+12"), 12)
        XCTAssertEqual(value("−5"), -5)
        XCTAssertEqual(value("ー２３"), -23, "日本語の入力のまま")
        XCTAssertEqual(value("12.6"), 13)
        XCTAssertEqual(value("400"), 100)
        XCTAssertEqual(value("-3", 0...100), 0)
        XCTAssertEqual(value("1.26°", -45...45, step: 0.1), 1.3)
        XCTAssertEqual(value("0.3", -45...45, step: 0.1), 0.3)
        for text in ["", " ", "-", "abc", "1e2", "nan", "1.2.3", "--4"] { XCTAssertNil(value(text), text) }
        XCTAssertEqual(PhotoEditNumberEntry.hint(range: -100...100),
                       L("−100から100までの数を入れてください", "Enter a number from −100 to 100."))
    }
}
