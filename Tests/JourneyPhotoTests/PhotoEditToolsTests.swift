import XCTest
@testable import JourneyPhoto

/// 2026-12-14 に足した編集の道具（白レベル・黒レベル・色かぶり・自然な彩度・明瞭度・かすみの除去・
/// 周辺光量・粒子・シャープ・ノイズ軽減・トーンカーブ・色ごとの調整・切り抜きと傾き）の純粋な層。
/// 本物の Core Image の見た目は Mac の `PhotoRendererExportTests`
final class PhotoEditToolsTests: XCTestCase {

    private func roundTrip(_ recipe: PhotoRecipe) throws -> PhotoRecipe {
        try JSONDecoder().decode(PhotoRecipe.self, from: JSONEncoder().encode(recipe))
    }

    private func everything() -> PhotoRecipe {
        var curves = PhotoCurves.identity
        curves.master = PhotoToneCurve(ys: [0.05, 0.2, 0.5, 0.8, 0.95])
        curves.blue = PhotoToneCurve(ys: [0, 0.3, 0.55, 0.8, 1])
        var mixer = PhotoColorMixer.identity
        mixer[.orange] = PhotoColorShift(hue: 0.2, saturation: -0.4, luminance: 0.3)
        let geometry = PhotoGeometry(quarterTurns: 1, flipped: true, straighten: 3.5,
                                     crop: PhotoCropRect(x: 0.1, y: 0.2, width: 0.6, height: 0.5),
                                     aspect: .portrait4x5)
        return PhotoRecipe(exposure: 0.3, whites: 0.2, blacks: -0.3, tint: 0.4, vibrance: 0.5,
                           clarity: 0.6, dehaze: 0.25, vignette: -0.4, grain: 0.3, sharpness: 0.5,
                           noiseReduction: 0.2, curves: curves, mixer: mixer, geometry: geometry)
    }

    // MARK: - レシピ

    func testRoundTripKeepsTheNewTools() throws {
        XCTAssertEqual(try roundTrip(everything()), everything())
    }

    /// 前の版で書いた下書き（新しい鍵が無い）も読める
    func testOldDraftsStillRead() throws {
        let old = try JSONDecoder().decode(PhotoRecipe.self, from: Data(#"{"v":1,"exposure":0.5,"contrast":0.2}"#.utf8))
        XCTAssertEqual(old, PhotoRecipe(exposure: 0.5, contrast: 0.2))
        XCTAssertTrue(old.curves.isIdentity)
        XCTAssertTrue(old.geometry.isIdentity)
    }

    /// 型の違う値は無編集に倒す（落ちて下書きを失わない）
    func testWrongTypesFallBackToZero() throws {
        let recipe = try JSONDecoder().decode(PhotoRecipe.self,
                                              from: Data(#"{"v":1,"exposure":0.5,"vignette":{"amount":1}}"#.utf8))
        XCTAssertEqual(recipe, PhotoRecipe(exposure: 0.5))
    }

    func testIdentityNeedsEveryToolAtZero() {
        XCTAssertTrue(PhotoRecipe().isIdentity)
        XCTAssertFalse(PhotoRecipe(grain: 0.1).isIdentity)
        var turned = PhotoRecipe()
        turned.geometry.quarterTurns = 1
        XCTAssertFalse(turned.isIdentity, "回しただけでも編集")
    }

    func testOneSidedToolsDoNotGoNegative() {
        let r = PhotoRecipe(grain: -0.5, sharpness: 2, noiseReduction: -1).sanitized
        XCTAssertEqual(r.grain, 0)
        XCTAssertEqual(r.sharpness, 1)
        XCTAssertEqual(r.noiseReduction, 0)
    }

    func testWithoutCropKeepsTheTurn() {
        let r = everything().withoutCrop
        XCTAssertNil(r.geometry.crop)
        XCTAssertEqual(r.geometry.quarterTurns, 1)
        XCTAssertEqual(r.geometry.straighten, 3.5)
    }

    // MARK: - フィルターの並び

    func testEveryNewToolAddsAStep() {
        let filters = PhotoRecipePlan.steps(for: everything()).map(\.filter)
        for name in ["CITemperatureAndTint", "CIVibrance", "CIToneCurve", "CIColorCubeWithColorSpace",
                     "CIUnsharpMask", "CISharpenLuminance", "CINoiseReduction", "CIVignetteEffect",
                     PhotoRecipePlan.grainFilter] {
            XCTAssertTrue(filters.contains(name), "\(name) が並びに無い")
        }
    }

    func testZeroAddsNoStep() {
        XCTAssertEqual(PhotoRecipePlan.steps(for: PhotoRecipe()), [])
        var geometryOnly = PhotoRecipe()
        geometryOnly.geometry.quarterTurns = 2
        XCTAssertEqual(PhotoRecipePlan.steps(for: geometryOnly), [], "形だけはフィルターを足さない")
    }

    /// 色かぶりは＋でマゼンタ寄り（色温度と同じ口に入る）
    func testTintGoesIntoTheTemperatureFilter() {
        let step = PhotoRecipePlan.steps(for: PhotoRecipe(tint: 0.5)).first { $0.filter == "CITemperatureAndTint" }
        XCTAssertEqual(step?.parameters["inputNeutral"], .vector([PhotoRecipePlan.neutralKelvin, 25]))
    }

    /// 明瞭度とシャープの半径は写真の大きさで変わる（書き出しと画面で見え方をそろえる）
    func testRadiusFollowsThePhotoSize() {
        let small = PhotoRecipePlan.steps(for: PhotoRecipe(clarity: 0.5), width: 1000, height: 800)
        let large = PhotoRecipePlan.steps(for: PhotoRecipe(clarity: 0.5), width: 4000, height: 3000)
        XCTAssertEqual(small.first?.parameters["inputRadius"], .number(20))
        XCTAssertEqual(large.first?.parameters["inputRadius"], .number(80))
    }

    /// 粒の濃さ × 大きさ ÷ 長い辺 が、どの大きさの絵でも同じ（同じ大きさに縮めて見ると、粒の強さがそろう）
    func testGrainStrengthFollowsThePhotoSize() throws {
        func grain(_ longSide: Double) throws -> (amount: Double, size: Double) {
            let step = try XCTUnwrap(PhotoRecipePlan.steps(for: PhotoRecipe(grain: 1), width: longSide, height: longSide / 2).first)
            guard case .number(let amount)? = step.parameters["amount"], case .number(let size)? = step.parameters["size"] else {
                XCTFail("粒子の段が無い")
                return (0, 0)
            }
            return (amount, size)
        }
        let post = try grain(1920)
        XCTAssertEqual(post.amount, 0.12, accuracy: 1e-9)
        XCTAssertEqual(post.size, 1.4, accuracy: 1e-9)
        for longSide in [168, 1200, 1371, 2400, 4096] as [Double] {
            let here = try grain(longSide)
            XCTAssertGreaterThanOrEqual(here.size, 1, "1画素より小さい粒は描けない")
            XCTAssertEqual(here.amount * here.size / longSide, post.amount * post.size / 1920, accuracy: 1e-9, "\(longSide)px")
        }
    }

    // MARK: - 色の表

    func testLookupTableIsIdentityWithoutChanges() {
        XCTAssertFalse(PhotoColorLUT.isNeeded(curves: .identity, mixer: .identity))
        let n = 5
        let table = PhotoColorLUT.table(curves: .identity, mixer: .identity, dimension: n)
        XCTAssertEqual(table.count, n * n * n * 4)
        // 赤の軸の真ん中（r=2, g=0, b=0）
        XCTAssertEqual(Double(table[2 * 4]), 0.5, accuracy: 1e-6)
        XCTAssertEqual(Double(table[2 * 4 + 1]), 0, accuracy: 1e-6)
    }

    func testMasterCurveIsNotInTheTable() {
        var curves = PhotoCurves.identity
        curves.master = PhotoToneCurve(ys: [0, 0.4, 0.6, 0.8, 1])
        XCTAssertFalse(PhotoColorLUT.isNeeded(curves: curves, mixer: .identity), "明るさの曲線は CIToneCurve で描く")
    }

    func testMixerLeavesOtherColorsAlone() {
        var mixer = PhotoColorMixer.identity
        mixer[.blue] = PhotoColorShift(hue: 0, saturation: 0, luminance: -1)
        let red = PhotoColorLUT.mix((0.8, 0.1, 0.1), mixer)
        XCTAssertEqual(red.0, 0.8, accuracy: 1e-6, "青を暗くしても赤は変わらない")
        let blue = PhotoColorLUT.mix((0.1, 0.2, 0.8), mixer)
        XCTAssertLessThan(blue.2, 0.8, "青は暗くなる")
    }

    func testCurveEvaluationKeepsTheEnds() {
        let curve = PhotoToneCurve(ys: [0.1, 0.3, 0.5, 0.7, 0.9])
        XCTAssertEqual(PhotoColorLUT.evaluate(curve, at: 0), 0.1, accuracy: 1e-9)
        XCTAssertEqual(PhotoColorLUT.evaluate(curve, at: 0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(PhotoColorLUT.evaluate(.identity, at: 0.37), 0.37, accuracy: 1e-9)
    }

    // MARK: - 形

    func testTurnSwapsTheSize() {
        let g = PhotoGeometry(quarterTurns: 1)
        let size = PhotoGeometryPlan.outputSize(width: 4000, height: 3000, geometry: g)
        XCTAssertEqual(size.width, 3000)
        XCTAssertEqual(size.height, 4000)
    }

    func testStraightenKeepsTheAspect() {
        let frame = PhotoGeometryPlan.frameSize(width: 4000, height: 3000, geometry: PhotoGeometry(straighten: 10))
        XCTAssertEqual(frame.width / frame.height, 4.0 / 3, accuracy: 1e-9)
        XCTAssertLessThan(frame.width, 4000, "傾けたら角の透明が入らない所まで狭める")
    }

    func testCropPlanIsWholePixels() throws {
        let g = PhotoGeometry(crop: PhotoCropRect(x: 0.25, y: 0, width: 0.5, height: 0.5))
        let plan = try XCTUnwrap(PhotoGeometryPlan.plan(width: 1000, height: 800, geometry: g))
        // 左上が原点の割合を、左下が原点の画素に直す
        XCTAssertEqual(plan.crop, .init(x: 250, y: 400, width: 500, height: 400))
        XCTAssertNil(PhotoGeometryPlan.plan(width: 1000, height: 800, geometry: .identity))
    }

    func testFittedSquareSitsInTheMiddle() {
        let crop = PhotoGeometryPlan.fitted(ratio: 1, frameWidth: 2000, frameHeight: 1000)
        XCTAssertEqual(crop.width, 0.5, accuracy: 1e-9)
        XCTAssertEqual(crop.height, 1, accuracy: 1e-9)
        XCTAssertEqual(crop.x, 0.25, accuracy: 1e-9)
    }

    func testMoveStaysInsideThePhoto() {
        let crop = PhotoCropRect(x: 0.5, y: 0.5, width: 0.4, height: 0.4)
        let moved = PhotoGeometryPlan.moved(crop, dx: 0.5, dy: -0.9)
        XCTAssertEqual(moved.x, 0.6, accuracy: 1e-9)
        XCTAssertEqual(moved.y, 0, accuracy: 1e-9)
    }

    func testCornerDragKeepsTheRatio() {
        let start = PhotoCropRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5)
        let next = PhotoGeometryPlan.dragged(start, corner: .bottomTrailing, dx: 0.2, dy: 0, ratio: 1,
                                             frameWidth: 1000, frameHeight: 1000)
        XCTAssertEqual(next.width, next.height, accuracy: 1e-9, "1:1 のまま")
        XCTAssertEqual(next.x, 0.1, accuracy: 1e-9, "向かいの隅は動かない")
        XCTAssertEqual(next.y, 0.1, accuracy: 1e-9)
    }

    func testCornerDragKeepsTheMinimumSide() {
        let start = PhotoCropRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let next = PhotoGeometryPlan.dragged(start, corner: .topLeading, dx: 0.9, dy: 0.9, ratio: nil,
                                             frameWidth: 1000, frameHeight: 1000)
        XCTAssertGreaterThanOrEqual(next.width, PhotoCropRect.minimumSide - 1e-9)
        XCTAssertGreaterThanOrEqual(next.height, PhotoCropRect.minimumSide - 1e-9)
    }

    func testTurnAndFlipMoveTheCrop() {
        let crop = PhotoCropRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        XCTAssertEqual(PhotoGeometryPlan.turnedClockwise(crop), PhotoCropRect(x: 0.4, y: 0.1, width: 0.4, height: 0.3))
        let flipped = PhotoGeometryPlan.flipped(crop)
        XCTAssertEqual(flipped.x, 0.6, accuracy: 1e-9)
    }

    func testAspectSwapAndChoice() {
        XCTAssertEqual(PhotoCropAspect.portrait4x5.swapped, .landscape5x4)
        XCTAssertEqual(PhotoCropAspect.square.swapped, .square)
        XCTAssertEqual(PhotoCropAspect.landscape16x9.choice, .portrait9x16)
    }
}

/// 編集画面の状態（札・項目・トーンカーブ・色ごと・切り抜き・保存）
final class PhotoEditScreenToolsTests: XCTestCase {

    func testTabsAndItems() {
        typealias Tab = PhotoEditScreen.Tab
        XCTAssertEqual(Tab.allCases.map(\.tabTitle), [L("フィルム", "Film"), L("明るさ", "Light"), L("色", "Color"),
                                                    L("効果", "Effects"), L("範囲", "Area"), L("切り抜き", "Crop")])
        XCTAssertTrue(Tab.adjust.items.contains(.board(.curve)))
        XCTAssertTrue(Tab.color.items.contains(.board(.mixer)))
        XCTAssertTrue(Tab.color.items.contains(.board(.grading)))
        XCTAssertEqual(Tab.effects.items.count, 11, "6つの項目と、その下に開く5つ")
        // つまみの項目は、どれか1つの札にだけある
        for adjustment in PhotoEditScreen.Adjustment.allCases {
            let tabs = Tab.allCases.filter { $0.items.contains(.adjustment(adjustment)) }
            XCTAssertEqual(tabs.count, 1, "\(adjustment) の札")
        }
    }

    /// 2026-12-16（頁28 案1）: トーンカーブと色ごとは道具の段の中で開き、「‹」で行の列に戻る。
    /// 札か形を替えたら閉じる（2026-12-29・縦に並べた行から開く形にした）
    func testToolBoardOpensInsideThePanelAndCloses() {
        var screen = PhotoEditScreen()
        screen.open(.curve)
        XCTAssertNil(screen.board, "フィルムの札に板は無い")
        screen.tab = .adjust
        XCTAssertNil(screen.board, "札を開いたときは行の列")
        screen.open(.mixer)
        XCTAssertNil(screen.board, "ほかの札の板は開かない")
        screen.open(.curve)
        XCTAssertEqual(screen.board, .curve)
        screen.dragCurve(point: 2, y: 0.6)
        screen.endDrag()
        XCTAssertEqual(screen.board, .curve, "動かしても開いたまま")
        screen.undo()
        XCTAssertEqual(screen.board, .curve, "取り消しても開いたまま")
        screen.closeBoard()
        XCTAssertNil(screen.board)
        screen.open(.curve)
        screen.tab = .color
        XCTAssertNil(screen.board, "色の札は自分の行を出す")
        screen.tab = .adjust
        XCTAssertNil(screen.board, "戻ってきたら行の列から")
    }

    /// 色ごとはつまみ1本を切り替える。切り替えても値は残る
    func testMixerPartSwitchKeepsValues() {
        var screen = PhotoEditScreen()
        XCTAssertEqual(screen.mixerPart, .hue)
        screen.mixerBand = .blue
        screen.dragMixer(.hue, slider: 30)
        screen.endDrag()
        screen.mixerPart = .luminance
        screen.dragMixer(screen.mixerPart, slider: -20)
        screen.endDrag()
        XCTAssertEqual(screen.mixerSlider(.hue), 30)
        XCTAssertEqual(screen.mixerSlider(.luminance), -20)
        XCTAssertEqual(screen.mixerSlider(.saturation), 0)
    }

    func testOneSidedSliders() {
        XCTAssertEqual(PhotoEditScreen.Adjustment.grain.sliderRange, 0...100)
        XCTAssertEqual(PhotoEditScreen.Adjustment.whites.sliderRange, -100...100)
        var screen = PhotoEditScreen()
        screen.drag(.grain, slider: 40)
        screen.endDrag()
        XCTAssertEqual(screen.current.grain, 0.4, accuracy: 1e-9)
        XCTAssertEqual(screen.slider(.grain), 40)
        screen.reset(.grain)
        XCTAssertEqual(screen.current.grain, 0)
    }

    func testCurveDragIsOneStep() {
        var screen = PhotoEditScreen()
        screen.tab = .adjust
        screen.curveChannel = .red
        screen.dragCurve(point: 2, y: 0.6)
        screen.dragCurve(point: 2, y: 0.7)
        screen.endDrag()
        XCTAssertEqual(screen.current.curves.red.ys[2], 0.7, accuracy: 1e-9)
        XCTAssertTrue(screen.current.curves.master.isIdentity)
        screen.undo()
        XCTAssertTrue(screen.current.curves.isIdentity, "引いた1回で1手")
        screen.redo()
        screen.resetCurve()
        XCTAssertTrue(screen.current.curves.red.isIdentity)
    }

    func testMixerChangesOnlyTheChosenBand() {
        var screen = PhotoEditScreen()
        screen.mixerBand = .green
        screen.dragMixer(.saturation, slider: -50)
        screen.endDrag()
        XCTAssertEqual(screen.current.mixer[.green].saturation, -0.5, accuracy: 1e-9)
        XCTAssertTrue(screen.isMixerBandChanged(.green))
        XCTAssertFalse(screen.isMixerBandChanged(.red))
        screen.resetMixerBand()
        XCTAssertTrue(screen.current.mixer.isIdentity)
    }

    func testAspectFitsTheFrame() throws {
        var screen = PhotoEditScreen()
        screen.imageSize = .init(width: 4000, height: 3000)
        screen.selectAspect(.square)
        let crop = try XCTUnwrap(screen.geometry.crop)
        XCTAssertEqual(crop.width * 4000, crop.height * 3000, accuracy: 1e-6, "画素で 1:1")
        XCTAssertTrue(screen.canSwapAspect == false)
        screen.selectAspect(.portrait4x5)
        XCTAssertTrue(screen.canSwapAspect)
        screen.swapAspect()
        XCTAssertEqual(screen.geometry.aspect, .landscape5x4)
    }

    func testTurnFlipStraightenAndReset() {
        var screen = PhotoEditScreen()
        screen.imageSize = .init(width: 4000, height: 3000)
        screen.selectAspect(.portrait4x5)
        screen.turnClockwise()
        XCTAssertEqual(screen.geometry.quarterTurns, 1)
        XCTAssertEqual(screen.geometry.aspect, .landscape5x4, "回したら比も入れ替わる")
        screen.flipHorizontally()
        XCTAssertTrue(screen.geometry.flipped)
        screen.dragStraighten(60)
        screen.endDrag()
        XCTAssertEqual(screen.geometry.straighten, 45, "幅に収める")
        XCTAssertTrue(screen.canResetGeometry)
        screen.resetGeometry()
        XCTAssertEqual(screen.geometry, .identity)
        XCTAssertFalse(screen.canResetGeometry)
    }

    func testCropTabShowsTheWholePhoto() {
        var screen = PhotoEditScreen()
        screen.imageSize = .init(width: 4000, height: 3000)
        screen.selectAspect(.square)
        screen.tab = .crop
        XCTAssertNil(screen.previewRecipe.geometry.crop, "枠の外も見せる")
        screen.tab = .adjust
        XCTAssertNotNil(screen.previewRecipe.geometry.crop)
        XCTAssertNotNil(screen.finished.geometry.crop, "仕上がりには切り抜きが入る")
    }

    func testWording() {
        XCTAssertEqual(PhotoEditScreen.degreesText(1.5), "+1.5°")
        XCTAssertEqual(PhotoEditScreen.degreesText(0), "0°")
        XCTAssertEqual(PhotoEditScreen.degreesText(-2), "−2.0°")
        XCTAssertEqual(PhotoEditScreen.saveButtonLabel, L("写真に保存", "Save to Photos"))
        for outcome in [ComposeGuide.SaveOutcome.saved, .denied, .restricted, .failed] {
            let message = PhotoEditScreen.saveMessage(for: outcome)
            XCTAssertFalse(message.isEmpty)
            XCTAssertFalse(message.contains("・"))
        }
    }
}
