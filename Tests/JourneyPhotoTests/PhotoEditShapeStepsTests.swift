import XCTest
@testable import JourneyPhoto

/// 「くわしく」の2段目の「形と手順」（2026-12-29）: 遠近の直し、これまでの手順、ほかの写真に貼る
final class PhotoEditShapeStepsTests: XCTestCase {

    // MARK: - 遠近

    private let sizes = [(1200.0, 800.0), (900, 1600), (1000, 1000), (3000, 700)]

    private func geometries(crop: PhotoCropRect? = nil) -> [PhotoGeometry] {
        var all: [PhotoGeometry] = []
        for vertical in [-1.0, -0.4, 0, 0.2, 1] {
            for horizontal in [-1.0, 0, 0.3, 1] {
                for (turns, flipped, straighten) in [(0, false, 0.0), (1, false, -8), (2, true, 45), (3, true, 3)] {
                    all.append(PhotoGeometry(quarterTurns: turns, flipped: flipped, straighten: straighten,
                                             vertical: vertical, horizontal: horizontal, crop: crop))
                }
            }
        }
        return all
    }

    /// どう直しても、仕上がりの四隅は元の写真の中（黒い余白が出ない）。縦横比は元のまま、大きさは元を超えない
    func testNoEmptyCorners() throws {
        for (width, height) in sizes {
            for g in geometries() where g.hasPerspective {
                let plan = try XCTUnwrap(PhotoGeometryPlan.plan(width: width, height: height, geometry: g))
                let back = try XCTUnwrap(plan.transform.inverted)
                for (x, y) in [(plan.crop.x, plan.crop.y), (plan.crop.x + plan.crop.width, plan.crop.y),
                               (plan.crop.x, plan.crop.y + plan.crop.height), (plan.crop.x + plan.crop.width, plan.crop.y + plan.crop.height)] {
                    let p = back.apply(x, y), room = min(p.x, p.y, width - p.x, height - p.y)
                    XCTAssertGreaterThanOrEqual(room, 0, "\(width)×\(height) \(g)")
                }
                let frame = PhotoGeometryPlan.frameSize(width: width, height: height, geometry: g)
                let turned = PhotoGeometryPlan.turnedSize(width: width, height: height, quarterTurns: g.quarterTurns)
                XCTAssertEqual(frame.width / frame.height, turned.width / turned.height, accuracy: 1e-9)
                XCTAssertLessThanOrEqual(frame.width, turned.width + 1e-9)
                XCTAssertLessThanOrEqual(plan.crop.width, turned.width)
                XCTAssertGreaterThan(frame.width, turned.width * 0.15, "残りが小さすぎる \(width)×\(height) \(g)")
            }
        }
    }

    /// 枠はどの向きにも、これ以上大きくできない（置き場所をずらしても入らない）
    func testTheFrameIsTheLargest() {
        for g in [PhotoGeometry(vertical: 0.5), PhotoGeometry(straighten: 6, vertical: -0.7, horizontal: 0.4), PhotoGeometry(horizontal: 1)] {
            let (w, h) = (1200.0, 900.0)
            var p = PhotoPerspective.projection(vertical: g.vertical, horizontal: g.horizontal, longSide: w)
            p = p.then(.rotation(-g.straighten * .pi / 180))
            let frame = PhotoPerspective.fitted(width: w, height: h, by: p)
            guard let back = p.inverted else { return XCTFail() }
            func fits(_ x: Double, _ y: Double, _ scale: Double) -> Bool {
                [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].allSatisfy { corner in
                    let q = back.apply(x + corner.0 * scale * w / 2, y + corner.1 * scale * h / 2)
                    return abs(q.x) <= w / 2 + 1e-6 && abs(q.y) <= h / 2 + 1e-6
                }
            }
            let scale = frame.width / w, x = frame.x + frame.width / 2, y = frame.y + frame.height / 2
            XCTAssertTrue(fits(x, y, scale), "\(g)")
            for dx in stride(from: -90.0, through: 90, by: 6) {
                for dy in stride(from: -90.0, through: 90, by: 6) { XCTAssertFalse(fits(x + dx, y + dy, scale * 1.01), "\(g) \(dx) \(dy)") }
            }
        }
    }

    /// 見上げて撮った壁が、まっすぐ立ち、縦横の比も元に戻る（カメラを回した変形。四隅を引っぱるだけでは比が崩れる）
    func testATiltedWallStandsUpright() {
        let long = 1600.0, f = long * 26 / 36, tilt = 0.6 * 25 * .pi / 180
        /// 正面を向いたカメラの (x, y) に写る点を、上へ `tilt` だけ向けたカメラで撮ったときの位置
        func shot(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            let up = y * cos(tilt) - f * sin(tilt), depth = f * cos(tilt) + y * sin(tilt)
            return (f * x / depth, f * up / depth)
        }
        XCTAssertLessThan(shot(200, 700).x, shot(200, 100).x - 5, "前提: 上がすぼまる")
        let p = PhotoPerspective.projection(vertical: 0.6, horizontal: 0, longSide: long)
        for (x, y) in [(-200.0, 100.0), (200, 100), (200, 700), (-200, 700)] {
            let q = p.apply(shot(x, y).x, shot(x, y).y)
            XCTAssertEqual(q.x, x, accuracy: 1e-6)
            XCTAssertEqual(q.y, y, accuracy: 1e-6)
        }
    }

    /// ＋で広がる側: 縦は上、横は右
    func testSigns() throws {
        func size(_ g: PhotoGeometry, at x: Double, _ y: Double) throws -> Double {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1000, height: 1000, geometry: g))
            let a = map.shown(x, y), b = map.shown(x + 0.01, y + 0.01)
            return hypot(b.x - a.x, b.y - a.y)
        }
        XCTAssertGreaterThan(try size(PhotoGeometry(vertical: 0.5), at: 0.5, 0.3), try size(PhotoGeometry(vertical: 0.5), at: 0.5, 0.7))
        XCTAssertGreaterThan(try size(PhotoGeometry(horizontal: 0.5), at: 0.7, 0.5), try size(PhotoGeometry(horizontal: 0.5), at: 0.3, 0.5))
    }

    /// 回す、左右反転は、今見えている絵がそのまま回り、裏返る（傾きと遠近を直した後でも）
    func testTurnAndFlipKeepThePicture() throws {
        // 枠を画素に丸める分のずれが目立たないよう、大きい写真で比べる
        for (width, height) in sizes.map({ ($0.0 * 10, $0.1 * 10) }) {
            for g in geometries(crop: PhotoCropRect(x: 0.1, y: 0.2, width: 0.5, height: 0.6)) {
                let map = try XCTUnwrap(PhotoFrameMap(width: width, height: height, geometry: g))
                let turned = try XCTUnwrap(PhotoFrameMap(width: width, height: height, geometry: g.turnedClockwise))
                let flipped = try XCTUnwrap(PhotoFrameMap(width: width, height: height, geometry: g.flippedHorizontally))
                for (x, y) in [(0.45, 0.5), (0.55, 0.42)] {
                    let p = map.shown(x, y), t = turned.shown(x, y), f = flipped.shown(x, y)
                    XCTAssertEqual(t.x, 1 - p.y, accuracy: 0.005, "\(width)×\(height) \(g)")
                    XCTAssertEqual(t.y, p.x, accuracy: 0.005, "\(width)×\(height) \(g)")
                    XCTAssertEqual(f.x, 1 - p.x, accuracy: 0.005, "\(width)×\(height) \(g)")
                    XCTAssertEqual(f.y, p.y, accuracy: 0.005, "\(width)×\(height) \(g)")
                }
            }
        }
    }

    /// 小さい見本と大きい書き出しで、同じ所が写る
    func testSameShapeAtEverySize() throws {
        let g = PhotoGeometry(straighten: 3, vertical: 0.6, horizontal: -0.3, crop: PhotoCropRect(x: 0.2, y: 0.1, width: 0.6, height: 0.8))
        let small = try XCTUnwrap(PhotoFrameMap(width: 900, height: 600, geometry: g))
        let large = try XCTUnwrap(PhotoFrameMap(width: 4500, height: 3000, geometry: g))
        for x in stride(from: 0.0, through: 1, by: 0.25) {
            for y in stride(from: 0.0, through: 1, by: 0.25) {
                let a = small.original(x, y), b = large.original(x, y)
                XCTAssertEqual(a.x, b.x, accuracy: 0.004)
                XCTAssertEqual(a.y, b.y, accuracy: 0.004)
            }
        }
    }

    /// 範囲の点と線: 行き来しても同じ所に戻り、写真の外の点が、見えている写真の中へ飛び込まない
    func testRegionHandlesUnderPerspective() throws {
        for g in geometries() where g.hasPerspective {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: g))
            let p = map.shown(0.5, 0.5), back = map.original(p.x, p.y)
            XCTAssertEqual(back.x, 0.5, accuracy: 1e-7)
            XCTAssertEqual(back.y, 0.5, accuracy: 1e-7)
            for x in stride(from: -1.5, through: 2.5, by: 0.25) {
                for y in stride(from: -1.5, through: 2.5, by: 0.25) where !(0...1).contains(x) || !(0...1).contains(y) {
                    let q = map.shown(x, y)
                    XCTAssertFalse((0...1).contains(q.x) && (0...1).contains(q.y), "\(g) \(x) \(y) → \(q)")
                }
            }
            for angle in stride(from: -3.0, through: 3, by: 0.75) {
                let region = PhotoRegion(kind: .linear, x: 0.5, y: 0.5, angle: angle)
                let line = try XCTUnwrap(PhotoRegionHandles.lines(region, map).first { !$0.isSoftEdge })
                // 線は真ん中の点を通り、見えている写真の端から端まで届く
                let c = map.shown(0.5, 0.5), a = line.points[0], b = line.points[1]
                let ab = hypot(b.x - a.x, b.y - a.y)
                XCTAssertEqual(((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / ab, 0, accuracy: 1e-6)
                XCTAssertLessThan((a.x - c.x) * (b.x - c.x) + (a.y - c.y) * (b.y - c.y), 0, "真ん中の点をはさむ")
                for end in [a, b] { XCTAssertFalse((0...1).contains(end.x) && (0...1).contains(end.y), "\(g) \(angle)") }
            }
        }
    }

    /// 大きい丸の縁が写真のずっと外（カメラの後ろ）にあっても、点はその向きの縁に出る（反対側へ飛ばない）
    func testFarEdgeStaysOnItsSide() throws {
        for (vertical, horizontal) in [(1.0, 1.0), (-1, 1), (1, -1), (0, 1), (0.3, -1)] {
            let map = try XCTUnwrap(PhotoFrameMap(width: 1200, height: 800, geometry: PhotoGeometry(vertical: vertical, horizontal: horizontal)))
            // 広がる側（奥行きの浅い側）の端に置く
            let right = horizontal > 0
            let circle = PhotoRegion(kind: .radial, x: right ? 0.95 : 0.05, y: 0.5, radius: 1.2)
            XCTAssertEqual(PhotoRegionHandles.edge(circle, map, side: right ? 0 : 1).x, right ? 1 : 0, "\(vertical) \(horizontal)")
        }
    }

    func testPerspectiveIsSavedAndOldRecipesReadTheSame() throws {
        let recipe = PhotoRecipe(geometry: PhotoGeometry(straighten: 2, vertical: 0.35, horizontal: -0.2))
        XCTAssertEqual(try JSONDecoder().decode(PhotoRecipe.self, from: JSONEncoder().encode(recipe)), recipe)
        XCTAssertFalse(recipe.isIdentity)
        XCTAssertFalse(PhotoRecipe(geometry: PhotoGeometry(horizontal: 0.1)).isIdentity)
        let old = try JSONDecoder().decode(PhotoRecipe.self, from: Data(#"{"v":1,"geometry":{"turns":1,"angle":3}}"#.utf8))
        XCTAssertEqual(old.geometry, PhotoGeometry(quarterTurns: 1, straighten: 3))
        let text = String(decoding: try JSONEncoder().encode(PhotoRecipe(geometry: PhotoGeometry(quarterTurns: 1))), as: UTF8.self)
        XCTAssertFalse(text.contains("vertical"), "使っていない欄は書かない")
        let wild = try JSONDecoder().decode(PhotoRecipe.self, from: Data(#"{"geometry":{"vertical":9,"horizontal":"x"}}"#.utf8))
        XCTAssertEqual(wild.geometry, PhotoGeometry(vertical: 1))
        // 場所に関わる物なので、色と一緒に写さない
        XCTAssertTrue(recipe.withoutPlace.isIdentity)
        XCTAssertEqual(LookSpread.applied(PhotoRecipe(exposure: 1, geometry: recipe.geometry), to: .identity), PhotoRecipe(exposure: 1))
    }

    func testPerspectiveOnTheScreen() throws {
        var s = PhotoEditScreen()
        s.imageSize = .init(width: 1200, height: 900)
        s.tab = .crop
        s.selectAspect(.square)
        s.dragPerspective(.vertical, slider: 20)
        s.dragPerspective(.vertical, slider: 40.3)
        s.endDrag()
        XCTAssertEqual(s.perspectiveSlider(.vertical), 40)
        XCTAssertEqual(s.geometry.vertical, 0.4)
        XCTAssertEqual(s.perspectiveSlider(.horizontal), 0)
        let size = PhotoGeometryPlan.outputSize(width: 1200, height: 900, geometry: s.geometry)
        XCTAssertEqual(size.width / size.height, 1, accuracy: 1e-6, "選んだ比のまま")
        s.switchMode(to: .simple)
        XCTAssertTrue(s.marksDetailed, "「かんたん」では直せない所")
        s.undo()
        XCTAssertEqual(s.geometry.vertical, 0, "1手で戻る")
        XCTAssertEqual(s.geometry.aspect, .square)
        s.redo()
        s.resetGeometry()
        XCTAssertEqual(s.geometry, .identity)
    }
}
