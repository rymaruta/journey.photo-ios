import XCTest
@testable import JourneyPhoto

/// 似た写真の束ね方と、束の1枚の選び方（`SimilarShots`・2026-12-22）
final class SimilarShotsTests: XCTestCase {

    private let base = Date(timeIntervalSince1970: 1_797_800_000)

    private func shot(_ id: String, _ seconds: Double) -> LibraryShot {
        LibraryShot(id: id, date: base.addingTimeInterval(seconds), lat: 36.56, lng: 136.65)
    }

    /// 見た目を1本の線の上の位置で表す（2枚の遠さは位置の差）
    private func groups(_ shots: [LibraryShot], looks: [String: Double]) -> [[String]] {
        SimilarShots.groups(shots) { a, b in
            guard let a = looks[a], let b = looks[b] else { return nil }
            return abs(a - b)
        }
    }

    // MARK: - どれを読むか

    func testReadsOnlyShotsTakenNearAnother() {
        let shots = [shot("a", 0), shot("b", 60), shot("alone", 1000), shot("c", 5000), shot("d", 5179), shot("e", 5360)]
        XCTAssertEqual(SimilarShots.candidates(shots, limit: 200).map(\.id), ["a", "b", "c", "d"],
                       "近い時間に1枚しか無い写真まで読んでいる")
    }

    /// 上限を超えたら、間を空けずに撮った続きを先に読む。並びは日時順のまま
    func testCandidateLimitKeepsTheTightestRuns() {
        let slow = (0..<4).map { shot("s\($0)", Double($0) * 100) }
        let fast = (0..<4).map { shot("f\($0)", 10_000 + Double($0) * 2) }
        XCTAssertEqual(SimilarShots.candidates(slow + fast, limit: 6).map(\.id), ["s0", "s1", "f0", "f1", "f2", "f3"])
        XCTAssertEqual(SimilarShots.candidates(slow + fast, limit: 5).map(\.id), ["f0", "f1", "f2", "f3"],
                       "1枚だけ入れても束にならない")
    }

    // MARK: - 束ねる

    func testGroupsNeedBothTimeAndLook() {
        let shots = [shot("a", 0), shot("b", 3), shot("other", 6), shot("late", 400)]
        let looks = ["a": 0, "b": 0.1, "other": 0.9, "late": 0]
        XCTAssertEqual(groups(shots, looks: looks), [["a", "b"]], "見た目の違う写真か、時間の離れた写真が束に入った")
    }

    /// 続けて撮った写真は少し動いていても束に入れ、間が空いた写真はもっと似ているときだけ
    func testLooserRightAfterAnotherShot() {
        let looks = ["a": 0, "b": 0.45]
        XCTAssertEqual(groups([shot("a", 0), shot("b", 5)], looks: looks), [["a", "b"]])
        XCTAssertEqual(groups([shot("a", 0), shot("b", 60)], looks: looks), [])
        XCTAssertEqual(groups([shot("a", 0), shot("b", 60)], looks: ["a": 0, "b": 0.3]), [["a", "b"]])
    }

    /// 少しずつ向きを変えた写真が、鎖のようにつながって1つにならない
    func testDoesNotChainThroughSmallSteps() {
        let shots = (0..<6).map { shot("p\($0)", Double($0) * 4) }
        let looks = Dictionary(uniqueKeysWithValues: (0..<6).map { ("p\($0)", Double($0) * 0.25) })
        XCTAssertEqual(groups(shots, looks: looks), [["p0", "p1", "p2"], ["p3", "p4", "p5"]])
    }

    /// 2つの景色を交互に撮っても、それぞれの束になる
    func testInterleavedScenesStaySeparate() {
        let shots = [shot("a1", 0), shot("b1", 5), shot("a2", 10), shot("b2", 15)]
        XCTAssertEqual(groups(shots, looks: ["a1": 0, "a2": 0.1, "b1": 1, "b2": 1.1]), [["a1", "a2"], ["b1", "b2"]])
    }

    /// 読めなかった写真は、どの束にも入れない
    func testUnreadShotIsNeverGrouped() {
        XCTAssertEqual(groups([shot("a", 0), shot("x", 2), shot("b", 4)], looks: ["a": 0, "b": 0]), [["a", "b"]])
    }

    // MARK: - 場所ごとの束

    func testStacksDoNotCrossPlacesAndKeepOrder() {
        let reading = SimilarShots.Reading(groups: [["a", "b", "c"]], sharpness: ["a": 1, "b": 2, "c": 3])
        XCTAssertEqual(SimilarShots.stacks(["x", "a", "b"], reading: reading, preferred: ["x", "a", "b", "c"]),
                       [.init(ids: ["x"], best: "x"), .init(ids: ["a", "b"], best: "b")])
        XCTAssertEqual(SimilarShots.stacks(["c"], reading: reading, preferred: ["c"]), [.init(ids: ["c"], best: "c")])
        XCTAssertEqual(SimilarShots.stacks(["a", "b"], reading: nil, preferred: []).map(\.ids), [["a"], ["b"]])
    }

    /// 旅では位置のある写真から選ぶ（位置の無い写真は、初めから選べない）
    func testBestPrefersShotsThatCanBePicked() {
        let reading = SimilarShots.Reading(groups: [["a", "b"]], sharpness: ["a": 1, "b": 9])
        XCTAssertEqual(SimilarShots.stacks(["a", "b"], reading: reading, preferred: ["a"]).map(\.best), ["a"])
        XCTAssertEqual(SimilarShots.stacks(["a", "b"], reading: reading, preferred: []).map(\.best), ["b"])
    }

    // MARK: - 束の1枚

    func testBestIsTheClearestShot() {
        let reading = SimilarShots.Reading(sharpness: ["a": 0.2, "b": 0.8, "c": 0.8])
        XCTAssertEqual(SimilarShots.best(of: ["a", "b", "c"], reading: reading), "b", "同じなら先に撮った方")
    }

    /// 1人でも目を閉じている写真より、みんなの写りがよい写真。少しぶれが少ないだけでは負けない
    func testFacesDecideAmongClearShots() {
        let reading = SimilarShots.Reading(sharpness: ["blink": 1, "good": 0.8, "blurred": 0.3],
                                           faces: ["blink": .init(count: 2, lowest: 0.2), "good": .init(count: 2, lowest: 0.6),
                                                   "blurred": .init(count: 2, lowest: 0.9)])
        XCTAssertEqual(SimilarShots.best(of: ["blink", "good", "blurred"], reading: reading), "good")
    }

    /// 顔の写りがほぼ同じなら、ぶれの少ない方
    func testNearlyEqualFacesFallBackToSharpness() {
        let reading = SimilarShots.Reading(sharpness: ["a": 0.7, "b": 1],
                                           faces: ["a": .init(count: 1, lowest: 0.51), "b": .init(count: 1, lowest: 0.50)])
        XCTAssertEqual(SimilarShots.best(of: ["a", "b"], reading: reading), "b")
    }

    /// 1人が横を向いて顔が足りない写真は選ばない
    func testMissingFaceLoses() {
        let faces: [String: SimilarShots.Faces] = ["a": .init(count: 1, lowest: 0.9), "b": .init(count: 2, lowest: 0.5),
                                                   "c": .init(count: 2, lowest: 0.6)]
        let reading = SimilarShots.Reading(sharpness: ["a": 1, "b": 1, "c": 1], faces: faces)
        XCTAssertEqual(SimilarShots.best(of: ["a", "b", "c"], reading: reading), "c")
    }

    /// 顔を読み切れなかった束は、ぶれだけで選ぶ（読めた1枚をひいきしない）
    func testPartlyReadFacesAreIgnored() {
        let reading = SimilarShots.Reading(sharpness: ["a": 1, "b": 0.9], faces: ["b": .init(count: 1, lowest: 0.9)])
        XCTAssertEqual(SimilarShots.best(of: ["a", "b"], reading: reading), "a")
    }

    func testUnreadStackTakesTheMiddle() {
        XCTAssertEqual(SimilarShots.best(of: ["a", "b", "c"], reading: SimilarShots.Reading()), "b")
    }

    // MARK: - ぶれ

    /// 同じ絵をぼかすと下がる。明暗の差が小さい絵（霧）でも、ぼけていなければ大きく下がらない
    func testSharpnessDropsWithBlurNotWithLowContrast() {
        let side = 32
        func image(_ value: (Int, Int) -> Double) -> [UInt8] {
            (0..<side * side).map { UInt8(value($0 % side, $0 / side)) }
        }
        func stripe(_ x: Int) -> Double { (x / 4) % 2 == 0 ? 220 : 30 }
        let crisp = image { x, _ in stripe(x) }
        let blurred = image { x, _ in (-3...3).map { stripe(max(0, min(side - 1, x + $0))) }.reduce(0, +) / 7 }
        let foggy = image { x, _ in 125 + (stripe(x) - 125) * 0.5 }
        let score = { SimilarShots.sharpness(gray: $0, width: side, height: side) }
        XCTAssertLessThan(score(blurred), score(crisp) * SimilarShots.clearRatio)
        XCTAssertGreaterThan(score(foggy), score(crisp) * SimilarShots.clearRatio)
        XCTAssertEqual(score(image { _, _ in 90 }), 0, accuracy: 0.0001)
        XCTAssertEqual(SimilarShots.sharpness(gray: [1, 2], width: 2, height: 1), 0)
    }
}
