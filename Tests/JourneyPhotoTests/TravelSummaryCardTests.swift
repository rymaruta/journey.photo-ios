import XCTest
@testable import JourneyPhoto

/// マイページの旅の記録の一行（2026-12-28・案「一行」）。出す項目と順、0・読み込み中・失敗、読み上げ、入らないときの分け方、
/// 小さい日本地図の色と形を値で見張る
final class TravelSummaryCardTests: XCTestCase {

    private typealias Model = TravelSummaryCardModel

    private func photo(_ id: String, lat: Double, lng: Double, day: Int, location: String) throws -> Photo {
        let fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"u1\"",
                      "\"date\":\"2026-05-0\(day)\"", "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}",
                      "\"location\":\"\(location)\""]
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    /// 京都と札幌（1つの国・約 1,000 km）
    private func japan() throws -> ProfileTravelRecord.Summary {
        ProfileTravelRecord.Summary(photos: [try photo("a", lat: 35.0, lng: 135.7, day: 1, location: "日本 京都"),
                                             try photo("b", lat: 43.06, lng: 141.35, day: 2, location: "日本 札幌")])
    }

    private let empty = ProfileTravelRecord.Summary(photos: [])

    private func texts(_ content: Model.Content) -> [String] {
        guard case .items(let items) = content else { return [] }
        return items.map(\.text)
    }

    // MARK: - 項目

    /// 🔴 県 → 国と地域 → 距離の順。0 の項目は出さない（海外だけの人に「0県」と言わない）
    func testItemsSkipZero() {
        XCTAssertEqual(Model.items(prefectures: 13, countries: 4, kilometers: 32258).map(\.text), ["13県", "4つの国と地域", "32,258 km"])
        XCTAssertEqual(Model.items(prefectures: 0, countries: 4, kilometers: 32258).map(\.text), ["4つの国と地域", "32,258 km"])
        XCTAssertEqual(Model.items(prefectures: 3, countries: 0, kilometers: 0).map(\.text), ["3県"])
        // 「0 km」になる距離は出さない
        XCTAssertEqual(Model.items(prefectures: 1, countries: 1, kilometers: 0.4).map(\.text), ["1県", "1つの国と地域"])
        // 10 からは「つ」を付けない
        XCTAssertEqual(Model.items(prefectures: 47, countries: 38, kilometers: 1_204_880).map(\.text),
                       ["47県", "38の国と地域", "1,204,880 km"])
        XCTAssertEqual(Model.items(prefectures: 0, countries: 9, kilometers: 0).map(\.text), ["9つの国と地域"])
    }

    /// 1行に入らないときは距離だけを下の行へ。空の行は作らない
    func testTwoRowsSendTheDistanceDown() {
        XCTAssertEqual(Model.twoRows(Model.items(prefectures: 13, countries: 4, kilometers: 32258)).map { $0.map(\.id) },
                       [[.prefectures, .countries], [.distance]])
        XCTAssertEqual(Model.twoRows(Model.items(prefectures: 13, countries: 0, kilometers: 0)).count, 1)
    }

    /// 高さは押せる最小の 44。詰めた間は、ふだんの間より狭い
    func testMetrics() {
        XCTAssertEqual(Model.height, 44)
        XCTAssertLessThan(Model.tightItemGap, Model.itemGap)
    }

    // MARK: - 状態

    /// 🔴 数がそろうまで骨組み（距離と国だけ先に出して、あとから県を足さない）
    func testLoadingUntilEveryFigureIsRead() throws {
        XCTAssertEqual(Model.content(summary: nil, failed: false, prefectures: .count(3)), .loading)
        XCTAssertEqual(Model.content(summary: try japan(), failed: false, prefectures: .pending), .loading)
        XCTAssertEqual(texts(Model.content(summary: try japan(), failed: false, prefectures: .count(2))).prefix(2),
                       ["2県", "1つの国と地域"])
        XCTAssertFalse(Model.showsChevron(.loading))
    }

    /// 🔴 行った県を数え終える前でも、写真が読めていれば開ける
    func testOpensBeforePrefecturesAreCounted() throws {
        XCTAssertEqual(Model.content(summary: try japan(), failed: false, prefectures: .pending), .loading)
        XCTAssertTrue(Model.opens(summary: try japan(), failed: false, isMine: true))
        XCTAssertTrue(Model.opens(summary: nil, failed: true, isMine: true))
        XCTAssertFalse(Model.opens(summary: nil, failed: false, isMine: true))
    }

    /// 🔴 読めなかったら、前の回の数が残っていても数を出さない。「まだ無い」とも言わない
    func testFailedShowsNoFigures() throws {
        XCTAssertEqual(Model.content(summary: try japan(), failed: true, prefectures: .count(2)), .failed)
        XCTAssertEqual(Model.content(summary: nil, failed: true, prefectures: .unknown), .failed)
        XCTAssertEqual(Model.failedMessage, "読み込めませんでした")
        XCTAssertFalse(Model.showsChevron(.failed), "右端は「もう一度」")
    }

    /// 全部 0 のときだけ、どうすれば埋まるかを書く。端末の記録だけある人は県を出す
    func testZero() {
        let zero = Model.content(summary: empty, failed: false, prefectures: .count(0))
        XCTAssertEqual(zero, .zero)
        XCTAssertTrue(Model.showsChevron(zero))
        XCTAssertEqual(Model.zeroMessage, "投稿すると、行った県に色がつきます")
        XCTAssertEqual(texts(Model.content(summary: empty, failed: false, prefectures: .count(3))), ["3県"])
    }

    /// 🔴 人のページは行った県を出さない（本人の記録）。国も距離も無ければ行ごと出さない。
    /// 数だけで、押しても旅の記録の画面（線と地図）は開かない（2026-12-31 owner）
    func testOthers() throws {
        XCTAssertEqual(Model.prefectureFigure(isMine: false, count: 12, read: true, failed: false), .hidden)
        XCTAssertEqual(texts(Model.content(summary: try japan(), failed: false, prefectures: .hidden)).first, "1つの国と地域")
        XCTAssertTrue(Model.showsForOthers(try japan()))
        XCTAssertFalse(Model.showsForOthers(empty))
        XCTAssertFalse(Model.opens(summary: try japan(), failed: false, isMine: false), "人のページから旅の記録の画面が開く")
        XCTAssertTrue(Model.opens(summary: try japan(), failed: false, isMine: true))
    }

    /// 🔴 行った県: 読み終えるまで骨組み、自分の写真が読めなかったときだけ「読めない」
    func testPrefectureFigure() {
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: false, failed: false), .pending)
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: false, failed: true), .unknown)
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: true, failed: false), .count(31))
    }

    /// 🔴 旅の記録の画面: 読めなかった回は失敗の状態（「まだありません」にしない）。空・読み込み中・記録
    func testScreenStates() throws {
        XCTAssertEqual(Model.screenState(summary: empty, failed: true), .failed)
        XCTAssertEqual(Model.screenState(summary: nil, failed: true), .failed)
        XCTAssertEqual(Model.screenState(summary: empty, failed: false), .empty)
        XCTAssertEqual(Model.screenState(summary: nil, failed: false), .loading)
        XCTAssertEqual(Model.screenState(summary: try japan(), failed: false), .record(try japan()))
    }

    // MARK: - 読み上げと言葉

    /// 🔴 1つの文で読む
    func testAccessibilityReadsOneSentence() {
        XCTAssertEqual(Model.accessibilityLabel(.items(Model.items(prefectures: 35, countries: 4, kilometers: 32149))),
                       "旅の記録、行った県 35 / 47、4つの国と地域、旅した距離 32,149 キロメートル")
        XCTAssertEqual(Model.accessibilityLabel(.loading), "旅の記録、読み込み中")
        XCTAssertEqual(Model.accessibilityLabel(.failed), "旅の記録、読み込めませんでした")
        XCTAssertEqual(Model.accessibilityLabel(.zero), "旅の記録、投稿すると、行った県に色がつきます")
        XCTAssertEqual(Model.accessibilityHint, "旅の記録を開く")
        XCTAssertEqual(Model.visitedMapActionName, "行った県を開く")
    }

    func testScreenWording() {
        XCTAssertEqual(TravelRecordScreenText.emptyTitle, "まだ旅の記録がありません")
        XCTAssertEqual(TravelRecordScreenText.failedTitle, "旅の記録を読み込めませんでした")
        XCTAssertEqual(TravelRecordScreenText.distanceCaption, "撮影地を直線で結んだ合計")
        XCTAssertEqual(TravelRecordScreenText.countriesLabel, "国と地域")
        XCTAssertEqual(VisitedMapText.ratio(35), "35 / 47")
    }

    // MARK: - 小さい日本地図

    /// 🔴 行った県だけに色。読み込み中・失敗は色をつけない（数を言わない間に、地図だけ答えを出さない）
    func testMapColorsVisitedPrefectures() {
        var record = VisitedPrefectures()
        record.add("北海道", day: "2026-01-01")
        record.setPhotoPrefectures(["沖縄県"])
        let shown = Model.Content.items(Model.items(prefectures: 2, countries: 1, kilometers: 0))
        XCTAssertEqual(Model.visited(record, content: shown), ["北海道", "沖縄県"])
        XCTAssertEqual(Model.visited(record, content: .loading), [])
        XCTAssertEqual(Model.visited(record, content: .failed), [])
    }

    /// 🔴 幅 33 に縮めても、47 の県が1つも消えない。先に取る場所の比は実際の形と合う。点は大きく減らす
    func testMapKeepsEveryPrefectureAtSmallSize() throws {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/japan-prefectures.json")
        let geometry = try XCTUnwrap(PrefectureMapGeometry.build(shapes: JSONDecoder().decode([ShareCardMap.Shape].self, from: data)))
        XCTAssertEqual(JapanLineMapShapes.aspect, geometry.size.height / geometry.size.width, accuracy: 0.02)
        let shapes = JapanLineMapShapes(geometry, width: JapanLineMap.width)
        XCTAssertEqual(Set(shapes.pieces.filter { !$0.polygons.isEmpty }.map(\.prefecture)), Set(RegionList.prefectures))
        let before = geometry.pieces.flatMap(\.polygons).map(\.count).reduce(0, +)
        let after = shapes.pieces.flatMap(\.polygons).map(\.count).reduce(0, +)
        XCTAssertLessThan(after * 2, before, "点が減っていない（\(before) → \(after)）")
        XCTAssertLessThanOrEqual(shapes.pieces.flatMap(\.polygons).joined().map(\.y).max() ?? 0,
                                 JapanLineMap.width * JapanLineMapShapes.aspect + 0.5, "下が切れる")
    }

    /// 行った県が変わったときだけ描き直す
    @MainActor
    func testMapRedrawsOnlyWhenPrefecturesChange() async {
        XCTAssertEqual(JapanLineMap(visited: ["東京都"]), JapanLineMap(visited: ["東京都"]))
        XCTAssertNotEqual(JapanLineMap(visited: ["東京都"]), JapanLineMap(visited: []))
    }
}
