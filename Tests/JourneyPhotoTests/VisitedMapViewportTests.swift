import XCTest
@testable import JourneyPhoto

/// 行った県マップの拡大・移動の計算と、画面の文言（札 #503）。
final class VisitedMapViewportTests: XCTestCase {

    private let content = CGSize(width: 1000, height: 1100)
    private let container = CGSize(width: 360, height: 400)

    func testScreenAndUnitPointsAreInverse() {
        var v = VisitedMapViewport()
        v = v.zoomed(to: 3, around: CGPoint(x: 100, y: 120), content: content, container: container)
        for u in [CGPoint(x: 0, y: 0), CGPoint(x: 500, y: 550), CGPoint(x: 900, y: 80)] {
            let s = v.screenPoint(forUnit: u, content: content, container: container)
            let back = v.unitPoint(forScreen: s, content: content, container: container)
            XCTAssertEqual(back.x, u.x, accuracy: 0.001)
            XCTAssertEqual(back.y, u.y, accuracy: 0.001)
        }
    }

    /// ピンチは指の下の絵の点を動かさない（端に近すぎて収め直されない点で確かめる）
    func testZoomKeepsThePointUnderTheFinger() {
        let start = VisitedMapViewport()
        let focal = CGPoint(x: 180, y: 200)
        let before = start.unitPoint(forScreen: focal, content: content, container: container)
        let zoomed = start.zoomed(to: 2.5, around: focal, content: content, container: container)
        let after = zoomed.unitPoint(forScreen: focal, content: content, container: container)
        XCTAssertEqual(after.x, before.x, accuracy: 0.01)
        XCTAssertEqual(after.y, before.y, accuracy: 0.01)
        XCTAssertEqual(zoomed.zoom, 2.5)
    }

    func testZoomIsClampedAndPanStaysInside() {
        var v = VisitedMapViewport().zoomed(to: 99, around: .zero, content: content, container: container)
        XCTAssertEqual(v.zoom, VisitedMapViewport.maxZoom)
        v = v.zoomed(to: 0.1, around: .zero, content: content, container: container)
        XCTAssertEqual(v.zoom, VisitedMapViewport.minZoom)
        XCTAssertEqual(v.pan, .zero, "1 倍では動かせない")

        let z2 = VisitedMapViewport().zoomed(to: 2, around: CGPoint(x: 180, y: 200), content: content, container: container)
        let far = z2.panned(by: CGSize(width: 9999, height: -9999), content: content, container: container)
        let s = far.scale(content: content, container: container)
        XCTAssertLessThanOrEqual(abs(far.pan.width), (content.width * s - container.width) / 2 + 0.001)
        XCTAssertLessThanOrEqual(abs(far.pan.height), (content.height * s - container.height) / 2 + 0.001)
    }

    func testStepButtons() {
        var v = VisitedMapViewport()
        XCTAssertFalse(v.canZoomOut)
        XCTAssertTrue(v.canZoomIn)
        v = v.stepped(1, content: content, container: container)
        XCTAssertEqual(v.zoom, VisitedMapViewport.step, accuracy: 0.001)
        XCTAssertTrue(v.isZoomed)
        v = v.stepped(-1, content: content, container: container)
        XCTAssertEqual(v.zoom, 1, accuracy: 0.001)
        for _ in 0..<20 { v = v.stepped(1, content: content, container: container) }
        XCTAssertFalse(v.canZoomIn)
    }

    func testToleranceShrinksWhenZoomedIn() {
        let one = VisitedMapViewport()
        let three = VisitedMapViewport().zoomed(to: 3, around: .zero, content: content, container: container)
        XCTAssertGreaterThan(one.tolerance(content: content, container: container),
                             three.tolerance(content: content, container: container))
    }

    // MARK: - 文言

    func testReadAloudForms() {
        XCTAssertEqual(VisitedMapText.prefectureAccessibility("東京都", count: 5), "東京都、5回")
        XCTAssertEqual(VisitedMapText.prefectureAccessibility("東京都", count: 0), "東京都、未")
        XCTAssertEqual(VisitedMapText.prefectureAccessibility("東京都", count: 1, fromPhotos: true), "東京都、1回、写真から")
        XCTAssertEqual(VisitedMapText.changeAnnouncement("東京都", count: 6, visited: 31), "東京都、6回。行った県 31")
        XCTAssertEqual(VisitedMapText.tapHint, "ダブルタップで詳しく見る")
        XCTAssertEqual(VisitedMapText.entryAccessibility(31), "行った県、31 / 47")
        XCTAssertEqual(VisitedMapText.entryAccessibility(31, stamps: 12), "行った県、31 / 47、スタンプ 12")
        XCTAssertEqual(VisitedMapText.ratio(31), "31 / 47")
    }

    func testRoundsLine() {
        XCTAssertNil(VisitedMapText.roundsLine(completed: 0, inProgress: (1, 12)))
        XCTAssertEqual(VisitedMapText.roundsLine(completed: 1, inProgress: (2, 0)), "1周そろった")
        XCTAssertEqual(VisitedMapText.roundsLine(completed: 2, inProgress: (3, 12)), "2周そろった\u{2002}3周目 12 / 47")
    }

    // MARK: - 地図・一覧の指の判定（札 #510・レビュー 2026-11-10 の 3・4・7）

    /// 🔴 0.5 秒後の長押しは、同じ指が地図に乗ったまま・動かさず・ピンチしていないときだけ。
    /// ScrollView に指を取られた（`fingerDown` が false）ら出さない
    func testLongPressFiresOnlyWhileTheFingerStaysOnTheMap() {
        XCTAssertEqual(VisitedMapTouch.longPressSeconds, 0.5)
        XCTAssertTrue(VisitedMapTouch.firesLongPress(sameTouch: true, fingerDown: true, moved: false, pinched: false))
        XCTAssertFalse(VisitedMapTouch.firesLongPress(sameTouch: true, fingerDown: false, moved: false, pinched: false),
                       "スクロールに指を取られたのに長押しになる")
        XCTAssertFalse(VisitedMapTouch.firesLongPress(sameTouch: false, fingerDown: true, moved: false, pinched: false))
        XCTAssertFalse(VisitedMapTouch.firesLongPress(sameTouch: true, fingerDown: true, moved: true, pinched: false))
        XCTAssertFalse(VisitedMapTouch.firesLongPress(sameTouch: true, fingerDown: true, moved: false, pinched: true))
    }

    /// 🔴 指を離したとき（2026-11-29 判断（札 #763））: 押した＝札を開く（長く押していても同じ）。
    /// 長押しで札を開き終えた／動かした／ピンチした／押し始めが分からない＝何もしない
    func testReleaseOutcome() {
        typealias T = VisitedMapTouch
        XCTAssertEqual(T.onRelease(moved: false, pinched: false, longPressFired: false, heldSeconds: 0.1), .open)
        XCTAssertEqual(T.onRelease(moved: false, pinched: false, longPressFired: false, heldSeconds: 0.5), .open)
        XCTAssertEqual(T.onRelease(moved: false, pinched: false, longPressFired: false, heldSeconds: nil), .none)
        XCTAssertEqual(T.onRelease(moved: false, pinched: false, longPressFired: true, heldSeconds: 0.6), .none)
        XCTAssertEqual(T.onRelease(moved: true, pinched: false, longPressFired: false, heldSeconds: 0.1), .none)
        XCTAssertEqual(T.onRelease(moved: false, pinched: true, longPressFired: false, heldSeconds: 0.1), .none)
    }

    /// 札 #572: 地図の祝いの眉は、バッジの縁の刻印（PREFECTURES）と同じ言葉にしない
    func testCelebrationEyebrowDoesNotCollideWithBadgeStamp() {
        let eyebrow = VisitedMapText.celebrationEyebrow(.allVisited)
        XCTAssertFalse(eyebrow.uppercased().contains("PREFECTURES"), eyebrow)
        XCTAssertFalse(eyebrow.contains("都道府県"), eyebrow)
        XCTAssertFalse(eyebrow.contains("47"), eyebrow)
    }

    /// 禁止語を使わない（全文言を走査する）
    func testNoForbiddenWordsInCopy() throws {
        var all: [String] = [
            VisitedMapText.title, VisitedMapText.breakdown(fromPhotos: 13, byHand: 34),
            VisitedMapText.tapHint, VisitedMapText.removeOne,
            VisitedMapText.recentDates, VisitedMapText.noDates, VisitedMapText.addVisit, VisitedMapText.removeVisit,
            VisitedMapText.minusOne, VisitedMapText.plusOne, VisitedMapText.photoFloorNote,
            VisitedMapText.visitedLine(2), VisitedMapText.photoCountLine(5),
            VisitedMapText.stamps, VisitedMapText.noStampsHere,
            VisitedMapText.stampsUnavailable, VisitedMapText.stampCount(12),
            VisitedMapText.badgeNote(count: 13, nextTier: "銀", remaining: 17),
            VisitedMapText.undo, VisitedMapText.undoStep,
            VisitedMapText.nearby, VisitedMapText.legendNone,
            VisitedMapText.loadingPhotos, VisitedMapText.emptyTitle,
            VisitedMapText.emptyBody, VisitedMapText.postPhoto, VisitedMapText.failedPhotosTitle,
            VisitedMapText.failedPhotosMessage, VisitedMapText.mapUnavailable, VisitedMapText.retry,
            VisitedMapText.allVisited47, VisitedMapText.allVisitedConfirmTitle, VisitedMapText.allVisitedConfirmBody,
            VisitedMapText.clearAll, VisitedMapText.clearAllConfirmTitle, VisitedMapText.clearAllConfirmBody,
            VisitedMapText.privateNote, VisitedMapText.mapAccessibility,
            VisitedMapText.openFromBadge,
        ]
        for c in [VisitedPrefectures.Celebration.allVisited, .roundCompleted(2)] {
            all += [VisitedMapText.celebrationEyebrow(c), VisitedMapText.celebrationTitle(c), VisitedMapText.celebrationBody(c)]
        }
        for text in all {
            for word in VisitedMapText.forbiddenWords {
                XCTAssertFalse(text.contains(word), "「\(word)」は使わない: \(text)")
            }
        }
    }

    /// 画面のソースにも禁止語を書かない（画面の文は `VisitedMapText` から出す）
    func testScreenSourcesHaveNoForbiddenWords() throws {
        let dir = AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Features/Profile")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("VisitedMap") }
        for file in files {
            let text = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
            for line in text.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                for word in VisitedMapText.forbiddenWords {
                    XCTAssertFalse(line.contains(word), "\(file) に「\(word)」: \(line)")
                }
            }
        }
    }
}
