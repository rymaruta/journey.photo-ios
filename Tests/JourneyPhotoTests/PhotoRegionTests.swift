import XCTest
@testable import JourneyPhoto

/// 一部分だけ直す範囲（2026-12-29・くわしくの「範囲」）の計算と画面の状態
final class PhotoRegionTests: XCTestCase {

    // MARK: - 部品

    private func matte(_ width: Int = 40, _ height: Int = 30, _ value: (Int, Int) -> Float = { _, y in y < 12 ? 1 : 0 }) throws -> PhotoMatte {
        let values = (0..<height).flatMap { y in (0..<width).map { value($0, y) } }
        return try XCTUnwrap(PhotoMatte(values: values, width: width, height: height))
    }

    private func screen(_ recipe: PhotoRecipe = PhotoRecipe()) -> PhotoEditScreen {
        var screen = PhotoEditScreen(original: recipe)
        screen.imageSize = .init(width: 1200, height: 800)
        screen.tab = .region
        return screen
    }

    private func roundTrip(_ recipe: PhotoRecipe) throws -> PhotoRecipe {
        try JSONDecoder().decode(PhotoRecipe.self, from: JSONEncoder().encode(recipe))
    }

    // MARK: - レシピ

    func testRecipeKeepsRegions() throws {
        var circle = PhotoRegion(kind: .radial, x: 0.3, y: 0.7, radius: 0.25, feather: 0.2, inverted: true)
        circle.recipe.exposure = 0.6
        circle.recipe.clarity = -0.4
        var sky = PhotoRegion(kind: .sky, feather: 0, matte: try matte())
        sky.recipe.saturation = 0.3
        let line = PhotoRegion(kind: .linear, x: 0.4, y: 0.2, angle: 1.1)
        let recipe = PhotoRecipe(contrast: 0.2, regions: [circle, sky, line])
        XCTAssertEqual(try roundTrip(recipe), recipe)
        XCTAssertFalse(PhotoRecipe(regions: [circle]).isIdentity)
        XCTAssertTrue(PhotoRecipe(regions: [line]).isIdentity, "足しただけの範囲は絵を変えない")
    }

    /// 範囲の鍵が無い前の版の控えは、前と同じに読む。範囲を持たないレシピは、鍵を書かない
    func testOldRecipesReadTheSame() throws {
        let old = try JSONDecoder().decode(PhotoRecipe.self, from: Data(#"{"v":1,"exposure":0.5}"#.utf8))
        XCTAssertEqual(old, PhotoRecipe(exposure: 0.5))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(old), as: UTF8.self).contains("regions"))
    }

    /// 1つ読めなくても、ほかの範囲と編集は残す
    func testBrokenRegionsAreDroppedOneByOne() throws {
        let json = #"""
        {"v":1,"contrast":0.3,"regions":[{"kind":"star"},{"kind":"sky"},{"kind":"person","matte":{"w":4,"h":4,"d":"AA=="}},
         {"kind":"radial","x":9,"radius":-3,"feather":"?","dials":{"exposure":99,"grain":1}}, 5]}
        """#
        let recipe = try JSONDecoder().decode(PhotoRecipe.self, from: Data(json.utf8))
        XCTAssertEqual(recipe.contrast, 0.3)
        XCTAssertEqual(recipe.regions.map(\.kind), [.radial])
        let circle = try XCTUnwrap(recipe.regions.first)
        XCTAssertEqual(circle.x, 1)
        XCTAssertEqual(circle.radius, PhotoRegion.radiusRange.lowerBound)
        XCTAssertEqual(circle.recipe, PhotoRecipe(exposure: 2), "範囲で使わない項目は入れない")
    }

    func testAtMostFourRegions() {
        XCTAssertEqual(PhotoRecipe(regions: Array(repeating: PhotoRegion(kind: .radial), count: 7)).sanitized.regions.count, 4)
        XCTAssertNil(PhotoRegion(kind: .person).sanitized, "絵の無い人は描けない")
    }

    /// 場所に関わる物なので、ほかの写真と自分のフィルムには乗せない。写した先の範囲は残す
    func testRegionsStayWithThePhoto() throws {
        var mine = PhotoRegion(kind: .radial)
        mine.recipe.exposure = 0.5
        var theirs = PhotoRegion(kind: .linear)
        theirs.recipe.contrast = 0.5
        let edited = PhotoRecipe(saturation: 0.4, regions: [mine])
        XCTAssertEqual(LookSpread.look(of: edited), PhotoRecipe(saturation: 0.4))
        XCTAssertEqual(LookSpread.applied(edited, to: PhotoRecipe(regions: [theirs])), PhotoRecipe(saturation: 0.4, regions: [theirs]))
        XCTAssertFalse(LookSpread.offers(before: PhotoRecipe(), after: PhotoRecipe(regions: [mine])), "範囲だけの直しでは勧めない")

        var screen = screen(edited)
        XCTAssertEqual(screen.currentLook, PhotoRecipePlan.resolve(PhotoRecipe(saturation: 0.4)))
        let film = OwnPhotoFilm(id: "own-1", name: "A", look: screen.currentLook)
        screen.didSave(as: film)
        XCTAssertEqual(screen.current.savedDials["own-1"]?.regions, [])
        screen.selectOwnFilm(film)
        XCTAssertEqual(screen.current.regions, [mine], "フィルムを選んでも範囲は消えない")
        XCTAssertEqual(screen.current.saturation, 0)
    }

    /// 範囲の段は、写真全体の色の後、明瞭度と周辺光量の前。直していない範囲は段を足さない
    func testRegionStepsComeAfterTheColors() {
        var circle = PhotoRegion(kind: .radial)
        circle.recipe.exposure = 0.5
        let recipe = PhotoRecipe(exposure: 0.2, vignette: -0.5, curves: PhotoCurves(red: PhotoToneCurve(ys: [0.1, 0.25, 0.5, 0.75, 1])),
                                 regions: [PhotoRegion(kind: .linear), circle])
        var full = recipe
        full.clarity = 0.3
        let steps = PhotoRecipePlan.steps(for: full)
        XCTAssertEqual(steps.map(\.filter), ["CIExposureAdjust", "CIColorCubeWithColorSpace", PhotoRecipePlan.regionFilter,
                                             "CIUnsharpMask", "CIVignetteEffect"])
        XCTAssertEqual(steps[2].parameters, ["index": .number(1)])
    }

    // MARK: - 写真の上の場所

    private let shapes: [PhotoGeometry] = [
        .identity,
        PhotoGeometry(quarterTurns: 1),
        PhotoGeometry(quarterTurns: 3, flipped: true, straighten: 12, crop: PhotoCropRect(x: 0.1, y: 0.2, width: 0.6, height: 0.5)),
        PhotoGeometry(flipped: true, crop: PhotoCropRect(x: 0.4, y: 0, width: 0.6, height: 0.9)),
    ]

    func testMapGoesBothWays() throws {
        for geometry in shapes {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: geometry))
            let p = map.shown(0.31, 0.62), back = map.original(p.x, p.y)
            XCTAssertEqual(back.x, 0.31, accuracy: 1e-9)
            XCTAssertEqual(back.y, 0.62, accuracy: 1e-9)
        }
        // 右に回すと、左上は右上へ。左右反転は x だけ
        let turned = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: shapes[1])).shown(0, 0)
        XCTAssertEqual(turned.x, 1, accuracy: 1e-9)
        XCTAssertEqual(turned.y, 0, accuracy: 1e-9)
        let flipped = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: PhotoGeometry(flipped: true))).shown(0.2, 0.3)
        XCTAssertEqual(flipped.x, 0.8, accuracy: 1e-9)
        XCTAssertEqual(flipped.y, 0.3, accuracy: 1e-9)
        XCTAssertNil(PhotoFrameMap(width: 0, height: 800, geometry: .identity))
    }

    /// どの向きに回した写真でも、足した「まっすぐ」は見えている上の側を選び、丸は見えている中に収まる
    func testAddedShapesFitWhatIsShown() throws {
        for geometry in shapes {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: geometry))
            let line = PhotoRegionHandles.added(.linear, map: map)
            let middle = map.shown(line.x, line.y)
            XCTAssertEqual(middle.x, 0.5, accuracy: 1e-6)
            XCTAssertEqual(middle.y, 0.45, accuracy: 1e-6)
            let towards = map.moved((line.x, line.y), angle: line.angle, by: 0.1), up = map.shown(towards.x, towards.y)
            XCTAssertEqual(up.x, 0.5, accuracy: 1e-6, "\(geometry)")
            XCTAssertLessThan(up.y, 0.4, "\(geometry)")
            let circle = PhotoRegionHandles.added(.radial, map: map)
            let points = PhotoRegionHandles.lines(circle, map)[0].points
            XCTAssertTrue(points.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }, "\(geometry)")
        }
    }

    /// 点は指に付いてくる（回した写真、反転した写真でも）
    func testHandlesFollowTheFinger() throws {
        for geometry in shapes {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: geometry))
            for kind in [PhotoRegion.Kind.linear, .radial] {
                let start = PhotoRegionHandles.added(kind, map: map)
                let from = PhotoRegionHandles.center(start, map)
                let moved = PhotoRegionHandles.dragged(start, .center, from: from, to: (0.35, 0.3), map: map)
                let now = PhotoRegionHandles.center(moved, map)
                XCTAssertEqual(now.x, 0.35, accuracy: 1e-6)
                XCTAssertEqual(now.y, 0.3, accuracy: 1e-6)
                XCTAssertEqual(moved.radius, start.radius)
                XCTAssertEqual(moved.angle, start.angle, accuracy: 1e-9)
            }
            // 丸の縁を真ん中から外へ引くと、その点がそのまま縁になる
            let circle = PhotoRegionHandles.added(.radial, map: map)
            let side = PhotoRegionHandles.edgeSide(circle, map)
            let c = PhotoRegionHandles.center(circle, map), e = PhotoRegionHandles.edge(circle, map, side: side)
            let to = (x: c.x + (e.x - c.x) * 1.2, y: c.y + (e.y - c.y) * 1.2)
            let bigger = PhotoRegionHandles.dragged(circle, .edge, from: e, to: to, map: map)
            XCTAssertEqual(bigger.radius, circle.radius * 1.2, accuracy: 1e-6)
            let edge = PhotoRegionHandles.edge(bigger, map, side: side)
            XCTAssertEqual(edge.x, min(to.x, 1), accuracy: 1e-6)
            XCTAssertEqual(edge.y, min(to.y, 1), accuracy: 1e-6)
            // まっすぐの先の点を動かすと、線がその点の方を向く
            let line = PhotoRegionHandles.added(.linear, map: map)
            let arm = PhotoRegionHandles.edgeSide(line, map)
            let tip = PhotoRegionHandles.edge(line, map, side: arm)
            let tilted = PhotoRegionHandles.dragged(line, .edge, from: tip, to: (tip.x, tip.y + 0.15), map: map)
            let point = PhotoRegionHandles.edge(tilted, map, side: arm), m = PhotoRegionHandles.center(tilted, map)
            let size = PhotoGeometryPlan.outputSize(width: 1200, height: 800, geometry: geometry)
            XCTAssertEqual(atan2((point.y - m.y) * size.height, (point.x - m.x) * size.width),
                           atan2((tip.y + 0.15 - m.y) * size.height, (tip.x - m.x) * size.width), accuracy: 0.01, "\(geometry)")
        }
    }

    /// 切り抜いて見えなくなった範囲の点は縁に出し、そこから引き戻せる
    func testHiddenRegionCanBePulledBack() throws {
        let map = try XCTUnwrap(PhotoFrameMap(width: 1000, height: 1000, geometry: PhotoGeometry(crop: PhotoCropRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))))
        let circle = PhotoRegion(kind: .radial, x: 0.1, y: 0.8, radius: 0.1)
        let shown = PhotoRegionHandles.center(circle, map)
        XCTAssertEqual(shown.x, 0)
        let moved = PhotoRegionHandles.dragged(circle, .center, from: shown, to: (0.4, shown.y), map: map)
        XCTAssertEqual(PhotoRegionHandles.center(moved, map).x, 0.4, accuracy: 1e-9)
        XCTAssertEqual(moved.x, 0.7, accuracy: 1e-9)
    }

    // MARK: - 画面の状態

    func testAddAdjustUndo() throws {
        var s = screen()
        XCTAssertEqual(s.addableRegions, [.sky, .person, .linear, .radial])
        s.addRegion(.radial)
        XCTAssertEqual(s.selectedRegion?.kind, .radial)
        XCTAssertNotNil(s.tintedRegion, "選んだ直後は色で示す")
        s.dragRegion(.exposure, slider: 40)
        XCTAssertNil(s.tintedRegion, "直している間は色を重ねない")
        XCTAssertFalse(s.showsRegionHandles, "直している間は線も隠す")
        s.dragRegion(.exposure, slider: 50)
        s.endDrag()
        XCTAssertTrue(s.showsRegionHandles)
        XCTAssertEqual(s.regionSlider(.exposure), 50)
        XCTAssertEqual(s.selectedRegion?.recipe.exposure, 1, "写真全体の露出と同じ幅")
        XCTAssertEqual(s.current.exposure, 0, "写真全体のつまみは動かない")
        XCTAssertTrue(s.current.regions[0].changesPicture)
        s.undo()
        XCTAssertEqual(s.regionSlider(.exposure), 0, "つまみの動きは1手")
        s.undo()
        XCTAssertTrue(s.regions.isEmpty)
        XCTAssertNil(s.selectedRegionIndex)
        s.redo()
        s.redo()
        XCTAssertEqual(s.regionSlider(.exposure), 50)
        s.resetRegion(.exposure)
        XCTAssertEqual(s.regionSlider(.exposure), 0)
    }

    func testNamesLimitAndRemoval() throws {
        var s = screen()
        for kind in [PhotoRegion.Kind.radial, .linear, .radial] { s.addRegion(kind) }
        XCTAssertEqual((0..<3).map(s.regionLabel), [L("丸 1", "Circle 1"), L("まっすぐ", "Linear"), L("丸 2", "Circle 2")])
        s.addRegion(.linear)
        XCTAssertEqual(s.addableRegions, [], "4つまで")
        s.addRegion(.linear)
        XCTAssertEqual(s.regions.count, 4)
        s.selectRegion(0)
        s.invertRegion()
        XCTAssertEqual(s.regions.map(\.inverted), [true, false, false, false])
        s.removeRegion()
        XCTAssertEqual(s.regions.map(\.kind), [.linear, .radial, .linear])
        s.selectRegion(2)
        s.removeRegion()
        XCTAssertEqual(s.selectedRegionIndex, 1, "最後の1つを消したら、残りの最後を選ぶ")
        s.undo()
        XCTAssertEqual(s.regions.count, 3)
    }

    func testDraggingAHandleIsOneStep() throws {
        var s = screen()
        s.addRegion(.radial)
        let start = try XCTUnwrap(s.selectedRegion)
        s.dragRegionHandle(.center, start: start, from: (0.5, 0.6), to: (0.6, 0.6))
        s.dragRegionHandle(.center, start: start, from: (0.5, 0.6), to: (0.7, 0.5))
        XCTAssertNotNil(s.tintedRegion)
        s.endDrag()
        XCTAssertNil(s.tintedRegion)
        XCTAssertEqual(s.selectedRegion?.x ?? 0, 0.7, accuracy: 1e-9)
        s.undo()
        XCTAssertEqual(s.selectedRegion, start)
        s.nudgeRegion(dx: 0.05, dy: 0)
        XCTAssertEqual(s.selectedRegion?.x ?? 0, 0.55, accuracy: 1e-9)
        s.resizeRegion(up: true)
        XCTAssertEqual(s.selectedRegion?.radius ?? 0, start.radius * 1.2, accuracy: 1e-9)
    }

    /// 探した答えは、後から探した分だけを受け取る。見つからなければ足さず、一言を出す
    func testSearchTakesOnlyTheLatestAnswer() throws {
        let sky = try matte(), person = try matte(40, 30) { x, _ in x < 9 ? 1 : 0 }
        var s = screen()
        let first = try XCTUnwrap(s.beganRegionSearch(.sky))
        XCTAssertNil(s.beganRegionSearch(.sky), "同じ物を続けて押しても、探し直さない")
        let second = try XCTUnwrap(s.beganRegionSearch(.person))
        s.finishedRegionSearch(.found(sky), count: first)
        XCTAssertTrue(s.regions.isEmpty, "前に押した分の答え")
        s.finishedRegionSearch(.found(person), count: second)
        XCTAssertEqual(s.regions.map(\.kind), [.person])
        XCTAssertEqual(s.regions.first?.matte, person)
        XCTAssertFalse(s.addableRegions.contains(.person))
        XCTAssertFalse(s.showsRegionHandles, "人は場所を動かせない")

        let third = try XCTUnwrap(s.beganRegionSearch(.sky))
        s.finishedRegionSearch(.notFound, count: third)
        XCTAssertEqual(s.regionEdit.notice, L("空が見つかりませんでした", "Couldn't find any sky"))
        XCTAssertEqual(s.regions.count, 1)
        XCTAssertNil(s.regionEdit.search)
        s.selectRegion(0)
        XCTAssertNil(s.regionEdit.notice)

        let fourth = try XCTUnwrap(s.beganRegionSearch(.sky))
        s.tab = .crop
        s.finishedRegionSearch(.found(sky), count: fourth)
        XCTAssertEqual(s.regions.count, 1, "札を替えた後の答えは受け取らない")
    }

    func testFlashGoesAwayAndOnlyTheLatest() {
        var s = screen()
        s.addRegion(.linear)
        let old = s.regionEdit.flashCount
        s.selectRegion(0)
        s.finishRegionFlash(old)
        XCTAssertNotNil(s.previewJob.tint, "後から選んだ分は、前の時計で消さない")
        s.finishRegionFlash(s.regionEdit.flashCount)
        XCTAssertNil(s.previewJob.tint)
        s.selectRegion(0)
        s.press(.hold)
        XCTAssertNil(s.previewJob.tint, "元の写真を見せている間は重ねない")
        s.press(.ended)
        s.tab = .color
        XCTAssertNil(s.previewJob.tint)
    }

    /// 「かんたん」に範囲の札は無い。切り替えても範囲は残り、「くわしく」に印が付く
    func testSimpleModeHidesButKeepsRegions() {
        var s = screen()
        s.addRegion(.radial)
        s.dragRegion(.exposure, slider: 30)
        s.endDrag()
        s.switchMode(to: .simple)
        XCTAssertEqual(s.simpleTab, .light)
        XCTAssertFalse(PhotoEditScreen.SimpleTab.allCases.map(\.tab).contains(.region))
        XCTAssertEqual(s.regions.count, 1)
        XCTAssertTrue(s.marksDetailed)
    }

    // MARK: - 札の幅

    /// くわしくの6つの札: 幅 390 ではどれも 44 以上、幅 320 でも字の幅は残す
    func testSixTabsFit() {
        let text: [CGFloat] = [60, 45, 15, 30, 30, 60]
        let ideals = text.map { $0 + 4 + 2 * ProfileTabStyle.crowdedHitSlack }
        let wide = TabRowLayout.widths(ideals: ideals, available: 382, minimum: 44)
        XCTAssertTrue(wide.allSatisfy { $0 >= 44 }, "\(wide)")
        XCTAssertEqual(wide.reduce(0, +), 382, accuracy: 0.001)
        let narrow = TabRowLayout.widths(ideals: ideals, available: 312, minimum: 44)
        XCTAssertEqual(narrow.reduce(0, +), 312, accuracy: 0.001)
        for (width, ideal) in zip(narrow, ideals) { XCTAssertGreaterThanOrEqual(width, ideal) }
        XCTAssertGreaterThan(narrow[2], ideals[2] + 5, "いちばん小さい「色」から広げる")
    }

    // MARK: - 人

    func testPersonNeedsEnoughPeople() throws {
        func gray(_ side: Int) -> [UInt8] {
            // 1行に余り（12 バイト）が付いた絵
            (0..<60).flatMap { y in (0..<92).map { x in x >= 80 ? 200 : (x < side && y < side ? 255 : 0) } }
        }
        guard case .found(let m) = PhotoRegionSearch.person(gray: gray(20), width: 80, height: 60, bytesPerRow: 92, photo: (300, 600)) else {
            return XCTFail("人が見つからない")
        }
        XCTAssertEqual(m.width, 256)
        XCTAssertEqual(m.height, 512, "切り抜きの絵の縦横比は写真に合わせる")
        let bytes = try XCTUnwrap(m.bytes)
        XCTAssertEqual(bytes[10 * 256 + 10], 255)
        XCTAssertEqual(bytes[10 * 256 + 100], 0, "行の余りを絵として読まない")
        XCTAssertEqual(PhotoRegionSearch.person(gray: gray(2), width: 80, height: 60, bytesPerRow: 92, photo: (300, 600)), .notFound)
        XCTAssertEqual(PhotoRegionSearch.person(gray: [1], width: 80, height: 60, bytesPerRow: 92, photo: (1, 1)), .failed)
    }
}
