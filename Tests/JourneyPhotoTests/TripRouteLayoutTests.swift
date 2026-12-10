import XCTest
@testable import JourneyPhoto

/// 旅の一冊のたどった場所の図の置き方（`TripRouteLayout`）。札 #859 で図の中は番号の丸だけにした
final class TripRouteLayoutTests: XCTestCase {

    /// 点の横の位置: 1つなら真ん中、2つ以上なら左右の余白（inset）の間に等間隔（2026-10-18: 重い式を分けたときの見張り）
    func testPointsAreEvenlySpacedBetweenInsets() {
        XCTAssertEqual(TripRouteLayout.layout(count: 1, width: 300).points.map(\.x), [150])
        let xs = TripRouteLayout.layout(count: 4, width: 344).points.map(\.x)
        let inset = TripRouteLayout.inset
        XCTAssertEqual(xs.count, 4)
        for (i, expected) in [inset, inset + 256.0 / 3, inset + 512.0 / 3, 344 - inset].enumerated() {
            XCTAssertEqual(xs[i], expected, accuracy: 0.0001, "点 \(i)")
        }
        // 幅が余白より狭いときは全部左の余白に寄る（幅が負にならない）
        XCTAssertEqual(TripRouteLayout.layout(count: 3, width: 60).points.map(\.x), [inset, inset, inset])
        XCTAssertTrue(TripRouteLayout.layout(count: 0, width: 300).points.isEmpty)
    }

    /// 図の高さは点と線の分だけ（案の頁の 76）。前の地名の札の分（上下 32pt ずつ）は無い
    func testHeightIsOnlyTheDotBand() {
        XCTAssertEqual(TripRouteLayout.height, 76)
        XCTAssertEqual(TripRouteLayout.layout(count: 3, width: 350).height, TripRouteLayout.height)
    }

    /// 高さは交互（偶数番は低く・奇数番は高く）、番号の丸（18pt）が図の上下にはみ出さない
    func testDotsAlternateAndStayInside() {
        let half = TripStyle.routeDot / 2
        for count in 1...TripBookReading.routeStopLimit {
            let layout = TripRouteLayout.layout(count: count, width: 350)
            for (index, point) in layout.points.enumerated() {
                XCTAssertGreaterThanOrEqual(point.y - half, 0, "n=\(count) i=\(index)")
                XCTAssertLessThanOrEqual(point.y + half, layout.height, "n=\(count) i=\(index)")
                if index > 0 {
                    XCTAssertEqual(point.y - layout.points[index - 1].y,
                                   index.isMultiple(of: 2) ? TripRouteLayout.amplitude : -TripRouteLayout.amplitude)
                }
            }
        }
    }

    /// 上限の6か所でも、隣の丸どうしが重ならない（iPhone SE の幅）
    func testDotsDoNotOverlapAtTheLimit() {
        let xs = TripRouteLayout.layout(count: TripBookReading.routeStopLimit, width: 288).points.map(\.x)
        for index in xs.indices.dropFirst() {
            XCTAssertGreaterThan(xs[index] - xs[index - 1], TripStyle.routeDot)
        }
    }
}
