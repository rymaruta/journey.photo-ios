import XCTest
@testable import JourneyPhoto

/// 経路の画面の地図の枠: 現在地、行き先の名前、道すじの全体が、× とロゴに隠れずに入る
final class SpotRouteFrameTests: XCTestCase {

    private typealias F = SpotRouteFrame
    private let here = Photo.Coords(lat: 35.86, lng: 137.75), there = Photo.Coords(lat: 36.13, lng: 138.04)

    /// 枠の中での点の位置（pt）
    private func spot(_ c: Photo.Coords, _ r: F.Rect, _ canvas: F.Canvas) -> (x: Double, y: Double) {
        ((F.x(c.lng) - r.x) / r.width * canvas.width, (F.y(c.lat) - r.y) / r.height * canvas.height)
    }

    private func check(_ destination: Photo.Coords, _ origin: Photo.Coords, line: [Photo.Coords], canvas: F.Canvas,
                       _ what: String) throws {
        let r = try XCTUnwrap(F.rect(destination: destination, origin: origin, line: line, canvas: canvas), what)
        XCTAssertEqual(r.width / r.height, canvas.width / canvas.height, accuracy: 0.001, "\(what): 縦横の比がずれて、枠が切れる")
        let d = spot(destination, r, canvas)
        let label = (left: d.x - canvas.labelWidth / 2, right: d.x + canvas.labelWidth / 2,
                     top: d.y - F.pinRadius - F.labelGap - canvas.labelHeight)
        XCTAssertGreaterThanOrEqual(label.left, 0, what)
        XCTAssertLessThanOrEqual(label.right, canvas.width, what)
        XCTAssertGreaterThanOrEqual(label.top, canvas.safeTop, "\(what): 名前が時計の下に入る")
        XCTAssertFalse(label.left < canvas.closeRight && label.top < canvas.closeBottom, "\(what): 名前が × に隠れる")
        for c in line + [origin] {
            let p = spot(c, r, canvas)
            XCTAssertTrue((0...canvas.width).contains(p.x) && (canvas.safeTop...(canvas.height - 20)).contains(p.y),
                          "\(what): \(p) が枠の外")
            XCTAssertFalse(p.x < canvas.closeRight && p.y < canvas.closeBottom, "\(what): \(p) が × に隠れる")
        }
    }

    func testEverythingFitsInEveryDirection() throws {
        let canvases = [F.Canvas(width: 390, height: 410, safeTop: 47, labelWidth: 86, labelHeight: 18),
                        F.Canvas(width: 375, height: 300, safeTop: 20, labelWidth: 180, labelHeight: 60)]
        // 行き先が右上、左上（× の側）、左下、右下、真上、真横
        let ends = [(0.27, 0.29), (0.27, -0.29), (-0.27, -0.29), (-0.27, 0.29), (0.3, 0), (0, -0.3), (0.002, 0.003)]
        for canvas in canvases {
            for (dy, dx) in ends {
                let end = Photo.Coords(lat: here.lat + dy, lng: here.lng + dx)
                let bulge = Photo.Coords(lat: here.lat + dy / 2 + dx * 0.4, lng: here.lng + dx / 2 - dy * 0.4)
                try check(end, here, line: [here, bulge, end], canvas: canvas, "\(canvas.width) \(dy),\(dx)")
            }
        }
    }

    /// 低い地図（大きな字）で名前が2行以上: × をよける余地が無ければ、よけずに寄ったままにする（世界全体まで引かない）
    func testLowMapDoesNotZoomOutToTheWorld() throws {
        // 最後の行は、× をよけても入りはするが、点が潰れるほど引く高さ
        for (height, label, north) in [(201.0, 60.0, 0.0), (201, 90, 0), (210, 60, 0.05)] {
            let west = Photo.Coords(lat: here.lat + north, lng: here.lng - 0.3)
            let canvas = F.Canvas(width: 375, height: height, safeTop: 20, labelWidth: 180, labelHeight: label)
            let r = try XCTUnwrap(F.rect(destination: west, origin: here, line: [here, west], canvas: canvas))
            XCTAssertLessThan(r.width, 1, "\(height) \(label): 枠が世界より広い")
            XCTAssertLessThan(r.width * 360, 1, "\(height) \(label): 0.3度の2点なのに引きすぎ")
            for c in [here, west] {
                let p = spot(c, r, canvas)
                XCTAssertTrue((0...canvas.width).contains(p.x) && (canvas.safeTop...canvas.height).contains(p.y))
            }
        }
    }

    /// もっと低い地図（小さな端末の画面表示「拡大」と大きな字）で名前が3行: 名前の全部は入らないので、入る所まで詰める。
    /// × をよけない1回目でも、世界全体まで引かない
    func testNameTallerThanTheMapDoesNotZoomOutToTheWorld() throws {
        // 高さ 180 は、名前の全部が入りはするが、点が潰れるほど引く
        for height in [150.0, 173, 180, 190] {
            for (north, east) in [(0.0, 0.3), (0, -0.3), (0.25, 0), (-0.25, 0), (0.2, -0.2)] {
                let end = Photo.Coords(lat: here.lat + north, lng: here.lng + east)
                let canvas = F.Canvas(width: 320, height: height, safeTop: 20, labelWidth: 180, labelHeight: 93)
                let what = "\(height) \(north),\(east)"
                let r = try XCTUnwrap(F.rect(destination: end, origin: here, line: [here, end], canvas: canvas), what)
                XCTAssertLessThan(r.width * 360, 6, "\(what): 0.3度の2点なのに引きすぎ")
                for c in [here, end] {
                    let p = spot(c, r, canvas)
                    XCTAssertTrue((0...canvas.width).contains(p.x) && (canvas.safeTop...canvas.height).contains(p.y), what)
                }
            }
            // 行き先だけのときも同じ
            let canvas = F.Canvas(width: 320, height: height, safeTop: 20, labelWidth: 180, labelHeight: 93)
            let alone = try XCTUnwrap(F.rect(destination: there, origin: nil, line: [], canvas: canvas))
            XCTAssertEqual(alone.width * 360, F.aloneSpan, accuracy: 0.0005, "\(height)")
        }
    }

    /// 日付変更線をまたいでも、地球を1周する枠にならない
    func testAcrossTheDateLine() throws {
        let canvas = F.Canvas(width: 390, height: 410, safeTop: 47)
        let hawaii = Photo.Coords(lat: 21.3, lng: -157.8)
        let line = F.straight(from: here, to: hawaii)
        let r = try XCTUnwrap(F.rect(destination: hawaii, origin: here, line: line, canvas: canvas))
        XCTAssertLessThan(r.width, 0.5)
    }

    /// 行き先だけ: 真ん中に、観光スポットの地図と同じ寄せ方
    func testDestinationAlone() throws {
        let canvas = F.Canvas(width: 390, height: 470, safeTop: 47)
        let r = try XCTUnwrap(F.rect(destination: there, origin: nil, line: [], canvas: canvas))
        XCTAssertEqual(r.width * 360, F.aloneSpan, accuracy: 0.0005)
        XCTAssertEqual(spot(there, r, canvas).x, 195, accuracy: 1)
    }

    func testNoRoomGivesNoFrame() {
        XCTAssertNil(F.rect(destination: there, origin: here, line: [], canvas: F.Canvas(width: 0, height: 0)))
    }

    func testStraightLineIsTheShortWay() {
        let line = F.straight(from: here, to: Photo.Coords(lat: 48.86, lng: 2.35))
        XCTAssertEqual(line.first, here)
        XCTAssertEqual(line.count, 33)
        XCTAssertGreaterThan(line.map(\.lat).max() ?? 0, 55, "地球の上のいちばん短い道（北を回る）になっていない")
        XCTAssertEqual(F.straight(from: here, to: here), [here, here])
    }

    func testThinningKeepsBothEnds() {
        let long = (0..<5000).map { Photo.Coords(lat: Double($0) / 1000, lng: 0) }
        let thin = F.thinned(long)
        XCTAssertEqual(thin.count, 300)
        XCTAssertEqual(thin.first, long.first)
        XCTAssertEqual(thin.last, long.last)
    }
}
