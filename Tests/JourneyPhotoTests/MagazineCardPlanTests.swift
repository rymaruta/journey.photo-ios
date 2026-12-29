import XCTest
@testable import JourneyPhoto

/// 雑誌の写真の枠と字の置き場を、比率 × 写真の形 × 字の中身のすべての組で見る（見方は `ShareCardPlanTests` と同じ）
final class MagazineCardPlanTests: XCTestCase {
    typealias M = MagazineCard
    typealias P = ShareCardPlanTests

    func testMagazineNeverOverlapsOrOverflows() {
        for (ratioName, ratio) in P.ratios {
            for (shapeName, aspect) in P.shapes {
                for (contentName, credit) in P.contents {
                    for edge in [M.Edge.top, .bottom] {
                        let frame = M.Frame.post(ratio), texts = M.texts(for: credit)
                        let full = M.isFullBleed(aspect: aspect, in: frame)
                        let head = M.headTexts(texts, full: full, in: frame, measure: P.measure)
                        let layout = M.layout(aspect: aspect, in: frame, head: head.metrics, hasExif: texts.hasExif, edge: edge)
                        let lines = M.lines(texts, head: head, layout: layout, measure: P.measure)
                        let label = "雑誌 \(ratioName) \(shapeName) \(contentName) \(edge)"
                        P.check(P.boxes(lines.map(\.line)), ratio: ratio, label)
                        if let rule = M.rule(lines, layout: layout) {
                            for item in lines { XCTAssertFalse(rule.intersects(item.line.box), "線が \(item.line.text) に掛かる \(label)") }
                        }
                        guard !layout.full else { continue }
                        for item in lines {
                            XCTAssertFalse(item.line.box.intersects(layout.photo), "\(item.line.text) が写真に掛かる \(label)")
                        }
                    }
                }
            }
        }
    }

    /// 比 × 写真の形ごとの写真の枠（決めた表）
    func testPhotoFramesMatchTheTable() {
        // 雑誌（題は1行・撮影地と日付・撮影の値のある中身。3:2 は長い題で縮んだ1行、ほかは大きさのまま）
        P.checkFrames("雑誌", [(.portrait, [[0, 376, 1080, 810], [0, 419, 1080, 720], [0, -45, 1080, 1440]]),
                     (.story, [[0, 708, 1080, 810], [0, 684, 1080, 720], [158, 708, 765, 1020]]),
                     (.square, [[144, 413, 793, 595], [91, 410, 898, 598], [317, 413, 446, 595]])]) { ratio, aspect in
            let frame = M.Frame.post(ratio)
            let size = M.titleSize(full: M.isFullBleed(aspect: aspect, in: frame), frame: frame)
            let head = M.Head(titleSize: aspect == 1.5 ? min(size, 73) : size, titleLines: 1, hasSub: true)
            return M.layout(aspect: aspect, in: frame, head: head).photo
        }
    }
}
