import XCTest
@testable import JourneyPhoto

/// 「この一冊を送る」の絵の、横長の表紙の置き方（`TripBookCard.wideLayout`・2026-12-28）。
///
/// 固定したいのは:
///  1. 5対4より横長の写真は、左右も上下も切らない。5対4ちょうどと縦長は前からの置き方のまま
///  2. 題が2行でも、地域の行があっても、字は写真に重ならず、下の余白の中に収まる
///  3. 0や数でない大きさ、極端に細長い写真でも、枠の外に出ない
final class TripBookWideCardTests: XCTestCase {

    /// SF Pro の行の高さ（字の 1.193 倍）と、しっぽり明朝 B1（1.448 倍）。実機の字の形に近い値
    private func heights(region: Bool) -> TripBookCard.WideHeights {
        TripBookCard.WideHeights(eyebrow: TripBookCard.Font.eyebrow * 1.193,
                                 region: region ? TripBookCard.Font.region * 1.193 : 0,
                                 period: TripBookCard.Font.period * 1.193,
                                 stats: TripBookCard.Font.stats * 1.193, titleRatio: 1.448)
    }

    /// 和文は1字 = 大きさ、英字はその半分
    private func measure(_ text: String, _ size: CGFloat) -> CGFloat {
        text.reduce(CGFloat(0)) { $0 + ($1.isASCII ? 0.5 : 1) * size }
    }

    private func layout(_ image: CGSize, title: String = "小樽運河の旅", region: Bool = true) -> TripBookCard.WideLayout? {
        TripBookCard.wideLayout(image: image, title: title, heights: heights(region: region), measure: measure)
    }

    func testWidePhotoIsNotCropped() throws {
        let placed = try XCTUnwrap(layout(CGSize(width: 3000, height: 2000)))
        XCTAssertEqual(placed.photo, CGRect(x: 0, y: 0, width: 1080, height: 720))
        XCTAssertFalse(placed.title.truncated)
        // iPhone の横の写真（4対3）も
        XCTAssertEqual(try XCTUnwrap(layout(CGSize(width: 4032, height: 3024))).photo,
                       CGRect(x: 0, y: 0, width: 1080, height: 810))
    }

    /// 境目: 5対4ちょうど、正方形、縦長は前からの置き方（nil）。少しでも横長なら新しい置き方
    func testOnlyWiderThanFiveByFour() {
        XCTAssertNil(layout(CGSize(width: 2500, height: 2000)))
        XCTAssertNil(layout(CGSize(width: 2000, height: 2000)))
        XCTAssertNil(layout(CGSize(width: 2000, height: 2500)))
        XCTAssertNotNil(layout(CGSize(width: 2501, height: 2000)))
    }

    /// 大きさが0、負、数でない写真は、前からの置き方に任せる
    func testBrokenSizesFallBack() {
        for image in [CGSize.zero, CGSize(width: 3000, height: 0), CGSize(width: 0, height: 2000),
                      CGSize(width: -3000, height: -2000), CGSize(width: CGFloat.nan, height: 2000),
                      CGSize(width: 3000, height: CGFloat.nan), CGSize(width: CGFloat.infinity, height: 2000)] {
            XCTAssertNil(TripBookCard.widePhotoHeight(image: image), "\(image)")
            XCTAssertNil(layout(image), "\(image)")
        }
    }

    /// 題の長さ、地域の有無、写真の形のどの組み合わせでも、字は写真の下から順に並び、重ならず、下の余白に入らない
    func testTextNeverTouchesThePhotoOrLeavesTheCard() throws {
        let titles = ["金沢の旅", "上高地 河童橋から明神池の旅", "あいうえおかきくけこさしすせそたちつてとの旅",
                      "Trip to Shirakawa-go Gassho Village Observatory"]
        let canvas = Double(TripBookCard.size.height)
        for aspect in [1.2501, 1.3, 4.0 / 3, 1.5, 1.6, 16.0 / 9, 2.0, 21.0 / 9, 3, 6, 40, 5000] {
            for title in titles {
                for region in [true, false] {
                    let name = "\(aspect) \(title) \(region)"
                    let h = heights(region: region)
                    let placed = try XCTUnwrap(layout(CGSize(width: aspect * 1000, height: 1000), title: title, region: region), name)
                    XCTAssertEqual(placed.photo.minX, 0, name)
                    XCTAssertEqual(placed.photo.width, TripBookCard.size.width, name)
                    XCTAssertGreaterThanOrEqual(placed.photo.minY, 0, name)
                    XCTAssertGreaterThanOrEqual(placed.photo.height, 1, name)
                    XCTAssertGreaterThanOrEqual(placed.eyebrowTop, placed.photo.maxY + TripBookCard.Wide.gapAfterPhoto - 0.01, name)
                    XCTAssertGreaterThan(placed.titleTop, placed.eyebrowTop + h.eyebrow, name)
                    XCTAssertFalse(placed.title.lines.isEmpty, name)
                    XCTAssertLessThanOrEqual(placed.title.lines.count, TripBookCard.titleMaxLines, name)
                    XCTAssertTrue(placed.title.lines.allSatisfy { measure($0, placed.title.size) <= 936 }, name)
                    let titleBottom = placed.titleTop + TripBookCard.wideTitleHeight(
                        size: Double(placed.title.size), lines: placed.title.lines.count, ratio: h.titleRatio)
                    XCTAssertGreaterThan(placed.regionTop, titleBottom, name)
                    let blockBottom = region ? placed.regionTop + h.region : titleBottom
                    XCTAssertGreaterThanOrEqual(placed.periodTop, blockBottom + TripBookCard.Wide.gapBeforePeriod - 0.01, name)
                    XCTAssertGreaterThan(placed.statsTop, placed.periodTop + h.period, name)
                    XCTAssertLessThanOrEqual(placed.statsTop + h.stats, canvas - TripBookCard.margin + 0.01, name)
                }
            }
        }
    }

    /// 5対4に近い写真でも、2行の題を「…」で切らない
    func testTwoLineTitleFitsBesideTheTallestWidePhoto() throws {
        let title = "上高地 河童橋から明神池の旅"
        for image in [CGSize(width: 1251, height: 1000), CGSize(width: 4032, height: 3024)] {
            let placed = try XCTUnwrap(layout(image, title: title))
            XCTAssertFalse(placed.title.truncated)
            XCTAssertEqual(placed.title.lines.joined(separator: " "), title)
        }
        // 5対4をわずかに超える写真では、1行の題も高さに合わせて少し縮める（写真に重ねない）
        let tallest = try XCTUnwrap(layout(CGSize(width: 1251, height: 1000)))
        XCTAssertLessThan(tallest.title.size, TripBookCard.Font.title)
        XCTAssertGreaterThan(tallest.title.size, 90)
    }

    /// 細長い写真は下げて、題と期間の間を空けすぎない。わずかに余るだけなら上の端に付ける（細い黒い筋を出さない）
    func testSlimPhotoMovesDownInsteadOfLeavingAHole() throws {
        XCTAssertEqual(try XCTUnwrap(layout(CGSize(width: 3000, height: 2000), region: false)).photo.minY, 0)
        let slim = try XCTUnwrap(layout(CGSize(width: 1920, height: 1080)))
        XCTAssertGreaterThanOrEqual(slim.photo.minY, TripBookCard.Wide.minimumDrop)
        let hole = slim.periodTop - (slim.regionTop + heights(region: true).region)
        XCTAssertLessThanOrEqual(hole, TripBookCard.Wide.gapBeforePeriod + TripBookCard.Wide.spread + 1)
        for step in 0...400 {
            let image = CGSize(width: 1260 + Double(step) * 10, height: 1000)
            let y = try XCTUnwrap(layout(image)).photo.minY
            XCTAssertTrue(y == 0 || y >= TripBookCard.Wide.minimumDrop, "細い筋 \(image) \(y)")
        }
    }

    /// 字の高さが思ったより大きくて入らないときは、重ねずに前からの置き方へ戻す
    func testFallsBackWhenTheTextCannotFit() {
        let tall = TripBookCard.WideHeights(eyebrow: 200, region: 200, period: 200, stats: 200, titleRatio: 1.448)
        XCTAssertNil(TripBookCard.wideLayout(image: CGSize(width: 3000, height: 2000), title: "金沢の旅",
                                             heights: tall, measure: measure))
    }

    func testRuleSitsBetweenTheTwoLabels() throws {
        let rule = try XCTUnwrap(TripBookCard.wideRule(eyebrowWidth: 116, footerWidth: 186, top: 776, height: 34))
        XCTAssertEqual(rule.minX, 72 + 116 + 20)
        XCTAssertEqual(rule.maxX, 1080 - 72 - 186 - 20)
        XCTAssertEqual(rule.midY, 793)
        XCTAssertNil(TripBookCard.wideRule(eyebrowWidth: 500, footerWidth: 400, top: 0, height: 34))
    }
}
