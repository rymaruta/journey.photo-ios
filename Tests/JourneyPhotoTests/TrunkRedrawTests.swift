import XCTest
@testable import JourneyPhoto

/// トランクの絵を、渡す値が同じなら描き直さない（2026-12-11・ひゃんさん「トランク全体の動作周り軽くしたい」）。
///
/// 重さが減ったかは Mac の UI テスト（`testMeasuresTrunkStick`）が数で見る。ここは `==` が
/// 「同じ値なら同じ、1つでも違えば違う」と答えるか、値を足したときに `==` へ足し忘れていないかを見る
@MainActor
final class TrunkRedrawTests: XCTestCase {

    private func label(_ id: String) -> TrunkLabel {
        TrunkLabel(id: id, photoId: id, kind: .place, place: .init(name: "京都", latin: "Kyoto", country: "日本"), seed: 77031, at: "")
    }

    private func box(stuck: [TrunkLabel]? = nil, posts: Int = 12, ownerName: String? = "ひゃん", bodyOnly: Bool = false,
                     hangsOnFront: Bool = false, parts: TrunkEquipped = .none, overrides: [String: TrunkPos] = [:],
                     hidden: String? = nil, wrinkles: [String: Double] = [:], pop: String? = nil, popScale: Double = 1,
                     tagsFrom: [TrunkLabel]? = nil, tagPicks: [TrunkTagPick] = [], model: TrunkModel = .allCases[0]) -> TrunkBoxView {
        // 並びは呼ぶたびに作り直す（親の画面が毎回新しい並びを渡すのと同じ）
        TrunkBoxView(model: model, posts: posts, stuck: stuck ?? [label("a"), label("b")], ownerName: ownerName,
                     bodyOnly: bodyOnly, hangsOnFront: hangsOnFront, parts: parts, overrides: overrides, hidden: hidden,
                     wrinkles: wrinkles, pop: pop, popScale: popScale, tagsFrom: tagsFrom, tagPicks: tagPicks)
    }

    /// 同じ値を新しく作り直して渡しても「同じ」（描き直さない）
    func testSameInputsAreEqual() {
        XCTAssertEqual(box(), box())
        XCTAssertEqual(box(overrides: ["a": TrunkPos(x: 10, y: 20, rot: 3)], wrinkles: ["a": 0.4]),
                       box(overrides: ["a": TrunkPos(x: 10, y: 20, rot: 3)], wrinkles: ["a": 0.4]))
        XCTAssertEqual(TrunkLabelView(label: label("a"), w: 80, h: 60, rot: 0), TrunkLabelView(label: label("a"), w: 80, h: 60, rot: 0))
    }

    /// 見た目に効く値が1つでも違えば「違う」（描き直す）。値ごとに1つずつ変える
    func testAnyChangedInputRedraws() {
        let base = box()
        let changed: [(String, TrunkBoxView)] = [
            ("model", box(model: .allCases[1])),
            ("posts", box(posts: 13)),
            ("stuck", box(stuck: [label("a")])),
            ("ownerName", box(ownerName: "別の名前")),
            ("bodyOnly", box(bodyOnly: true)),
            ("hangsOnFront", box(hangsOnFront: true)),
            ("parts", box(parts: TrunkEquipped(handle: "x"))),
            ("overrides", box(overrides: ["a": TrunkPos(x: 1, y: 2, rot: 0)])),
            ("hidden", box(hidden: "a")),
            ("wrinkles", box(wrinkles: ["a": 0.5])),
            ("pop", box(pop: "a")),
            ("popScale", box(popScale: 1.12)),
            ("tagsFrom", box(tagsFrom: [label("c")])),
            ("tagPicks", box(tagPicks: [.removed])),
        ]
        for (name, view) in changed { XCTAssertNotEqual(base, view, "\(name) が変わっても描き直さない") }
        // 値の数と、ここで変えた数が合う（値を足したら `==` とこの表に足す）
        XCTAssertEqual(Mirror(reflecting: base).children.count, changed.count, "TrunkBoxView に値を足したのに `==` で比べていない")

        let tag = TrunkLabelView(label: label("a"), w: 80, h: 60, rot: 0)
        let labels: [(String, TrunkLabelView)] = [
            ("spec", TrunkLabelView(spec: tag.spec.rotated(tag.spec.rot + 5), w: 80, h: 60, wrinkleSeed: tag.wrinkleSeed)),
            ("w", TrunkLabelView(label: label("a"), w: 81, h: 60, rot: 0)),
            ("h", TrunkLabelView(label: label("a"), w: 80, h: 61, rot: 0)),
            ("age", TrunkLabelView(label: label("a"), w: 80, h: 60, age: 0.3, rot: 0)),
            ("serial", TrunkLabelView(label: label("a"), w: 80, h: 60, rot: 0, serial: "12.11")),
            ("wrinkle", TrunkLabelView(label: label("a"), w: 80, h: 60, rot: 0, wrinkle: 0.4)),
            ("wrinkleSeed", TrunkLabelView(spec: tag.spec, w: 80, h: 60, wrinkleSeed: tag.wrinkleSeed + 1)),
        ]
        for (name, view) in labels { XCTAssertNotEqual(tag, view, "ラベルの \(name) が変わっても描き直さない") }
        XCTAssertEqual(Mirror(reflecting: tag).children.count, labels.count, "TrunkLabelView に値を足したのに `==` で比べていない")
    }

    /// 重い絵を置く所は `.equatable()` で置く（外すと、指で運ぶ毎コマ箱と手持ちの札を全部描き直す）。
    /// 投稿の画面を開くだけの道は見張らない（見張ると、タブや知らせの数が変わるたびにトランクの画面ごと描き直す）
    func testHeavyTrunkViewsAreWiredToSkipSameInputs() throws {
        let stick = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkStickView.swift")
        XCTAssertEqual(stick.components(separatedBy: ".equatable()").count - 1, 3, "貼る画面の箱・手持ちの札・運ぶ札のどれかが毎コマ描き直す")
        let theirs = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TheirTrunkView.swift")
        XCTAssertTrue(theirs.contains("tagPicks: trunk.tagPicks)\n                .equatable()"), "人のトランクでラベルを選ぶたびに箱を描き直す")
        let box = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/TrunkBoxView.swift")
        XCTAssertTrue(box.contains("tagsFrom: tagsFrom, tagPicks: tagPicks)\n            .equatable()"), "トランクを置く所（TrunkFigure）が毎回描き直す")
        for file in ["TrunkView", "TrunkOpenView", "TrunkGachaView"] {
            let code = try AppSources.code("Sources/JourneyPhoto/Features/Trunk/\(file).swift")
            XCTAssertFalse(code.contains("@ObservedObject private var tabRouter"), "\(file) がタブの動きを見張っている")
        }
    }
}
