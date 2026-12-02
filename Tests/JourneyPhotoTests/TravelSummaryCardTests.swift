import XCTest
@testable import JourneyPhoto

/// マイページの旅の記録の札（2026-12-02 owner「マイページは確かにこのかんじいいね！」・札 #794・案 A）。
/// 旅した距離・国と地域・行った県を高さ 64 の札1枚にまとめ、仕切りの左は旅の記録の画面、右（行った県）は行った県の画面。
/// 並び・読み上げ・0 のときの文・読めなかったとき・押した行き先・自分のページだけの決まりを値で見張る
final class TravelSummaryCardTests: XCTestCase {

    private typealias Model = TravelSummaryCardModel

    private func input(_ km: Double?, _ countries: Int?, _ prefectures: Model.Prefectures) -> Model.Input {
        Model.Input(kilometers: km, countries: countries, prefectures: prefectures)
    }

    private func photo(_ id: String, lat: Double, lng: Double, day: Int, location: String) throws -> Photo {
        let fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"u1\"",
                      "\"date\":\"2026-05-0\(day)\"", "\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}",
                      "\"location\":\"\(location)\""]
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    // MARK: - 並び

    /// 🔴 自分のページは 距離 → 国と地域 → 行った県 の3列。数字・単位・名前は模型どおり
    func testMineHasThreeColumnsInOrder() {
        guard case .figures(let columns) = Model.content(input(32149, 4, .count(35)), isMine: true) else {
            return XCTFail("数の列にならない")
        }
        XCTAssertEqual(columns.map(\.id), [.distance, .countries, .prefectures])
        XCTAssertEqual(columns[0], Model.Column(id: .distance, value: "32,149", unit: "km", label: "旅した距離"))
        XCTAssertEqual(columns[1], Model.Column(id: .countries, value: "4", unit: nil, label: "国と地域"))
        XCTAssertEqual(columns[2], Model.Column(id: .prefectures, value: "35", unit: "/ 47", label: "行った県"))
    }

    /// 列の幅は 1.3 : 1 : 1（距離がいちばん広い）。足すと札の中の幅ちょうど
    func testColumnWidthsFollowTheMockRatio() {
        let weights = [Model.ColumnID.distance, .countries, .prefectures].map(Model.weight(of:))
        XCTAssertEqual(weights, [1.3, 1, 1])
        let widths = Model.widths(total: 330, weights: weights)
        XCTAssertEqual(widths.reduce(0, +), 330, accuracy: 0.0001)
        XCTAssertEqual(widths[0] / widths[1], 1.3, accuracy: 0.0001)
        XCTAssertEqual(Model.widths(total: 0, weights: weights), [0, 0, 0])
        XCTAssertEqual(Model.widths(total: 300, weights: []), [])
    }

    /// 札の高さは 64（模型）。仕切りは札の半分の高さ。大きな文字の設定では縦に積む
    func testHeightAndStacking() {
        XCTAssertEqual(Model.height, 64)
        XCTAssertEqual(Model.height, JPHeight.tallRow)
        XCTAssertEqual(Model.dividerHeight, Model.height / 2)
        XCTAssertTrue(Model.stacks(isAccessibilitySize: true))
        XCTAssertFalse(Model.stacks(isAccessibilitySize: false))
    }

    // MARK: - 自分のページだけ（isMine）

    /// 🔴 人のページは行った県を出さない（本人の端末の記録）。距離と国の2列。行った県の画面へも行かない
    func testOthersHaveNoPrefectureColumn() {
        XCTAssertEqual(Model.prefectureFigure(isMine: false, count: 12, read: true, checkDone: false), .hidden)
        XCTAssertEqual(Model.prefectureFigure(isMine: false, count: 12, read: false, checkDone: false), .hidden)
        guard case .figures(let columns) = Model.content(input(820, 2, .hidden), isMine: false) else {
            return XCTFail("数の列にならない")
        }
        XCTAssertEqual(columns.map(\.id), [.distance, .countries])
        XCTAssertFalse(Model.opensVisitedMap(isMine: false))
        XCTAssertTrue(Model.opensVisitedMap(isMine: true))
    }

    /// 🔴 0 の文は自分のページだけ（人のページは 0 なら札ごと出さないので、文で埋めない）
    func testZeroTextIsOnlyForMine() {
        XCTAssertEqual(Model.content(input(0, 0, .count(0)), isMine: true), .zero)
        XCTAssertNotEqual(Model.content(input(0, 0, .hidden), isMine: false), .zero)
    }

    /// 🔴 人のページの案内は「your」と言わない。空の画面に「写真を投稿」を出さない
    func testOthersWordingAndAction() {
        XCTAssertEqual(L("旅の記録を開く", "Opens the travel log", language: "en"), "Opens the travel log")
        XCTAssertEqual(Model.accessibilityHint(isMine: true), "旅の記録を開く")
        XCTAssertEqual(Model.accessibilityHint(isMine: false), "旅の記録を開く")
        XCTAssertEqual(TravelRecordScreenText.emptyActionTitle(isMine: true), "写真を投稿")
        XCTAssertNil(TravelRecordScreenText.emptyActionTitle(isMine: false))
    }

    // MARK: - 状態

    /// 🔴 読み込み中（数がまだ無い）は骨組み。0 の文を先に出さない
    func testLoadingIsASkeleton() {
        XCTAssertNil(Model.input(summary: nil, failed: false, prefectures: .count(0)))
        XCTAssertEqual(Model.content(nil, isMine: true), .loading)
        XCTAssertEqual(Model.content(nil, isMine: false), .loading)
    }

    /// 🔴 3つとも 0 なら、自分のページは 0 を3つ並べず「まだ旅の記録がありません」と、どうすれば埋まるか
    func testAllZeroShowsHowToFillIt() {
        XCTAssertEqual(Model.content(input(0, 0, .count(0)), isMine: true), .zero)
        // 距離が 1 km 未満（表示が「0」）も 0 と数える
        XCTAssertEqual(Model.content(input(0.3, 0, .count(0)), isMine: true), .zero)
        XCTAssertEqual(Model.zeroTitle, "まだ旅の記録がありません")
        XCTAssertEqual(Model.zeroMessage, "撮影地のある写真を投稿すると、ここに旅した距離が出ます")
    }

    /// 1つでも数があれば、0 も数で並べる（列の数と並びを変えない）
    func testPartialZeroKeepsTheColumns() {
        guard case .figures(let columns) = Model.content(input(0, 0, .count(3)), isMine: true) else {
            return XCTFail("行った県だけある人が「まだありません」になった")
        }
        XCTAssertEqual(columns.map(\.value), ["0", "0", "3"])
    }

    /// 🔴 写真で分かった県を読み終えるまで、行った県は骨組み（「0 / 47」から跳ねない）。0 の文にもしない
    func testPrefecturesWaitForThePhotoPrefectures() {
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: false, checkDone: false), .pending)
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: true, checkDone: false), .count(31))
        guard case .figures(let columns) = Model.content(input(12, 1, .pending), isMine: true) else {
            return XCTFail("読み終える前に数の列にならない")
        }
        XCTAssertTrue(columns[2].pending)
        XCTAssertNotEqual(columns[2].value, "0", "読み終える前に 0 と出す")
        XCTAssertFalse(columns[0].pending)
    }

    /// 🔴 写真が読めなかったら、前の回の数が残っていても距離と国は「—」（0 や古い数と言わない）。0 の文にもしない
    func testFailedShowsDashesNotZero() throws {
        let photos = [try photo("a", lat: 35.0, lng: 135.7, day: 1, location: "日本 京都"),
                      try photo("b", lat: 43.06, lng: 141.35, day: 2, location: "日本 札幌")]
        let old = ProfileTravelRecord.Summary(photos: photos)
        XCTAssertGreaterThan(old.kilometers, 0, "見本に距離が無い")
        let failed = try XCTUnwrap(Model.input(summary: old, failed: true, prefectures: .count(0)))
        guard case .figures(let columns) = Model.content(failed, isMine: true) else {
            return XCTFail("読めなかった回が「まだありません」になった")
        }
        XCTAssertEqual(columns.map(\.value), ["—", "—", "0"])
        // 読めた回は数のまま
        let fine = try XCTUnwrap(Model.input(summary: old, failed: false, prefectures: .count(0)))
        XCTAssertEqual(fine.kilometers, old.kilometers)
    }

    /// 🔴 旅の記録の画面: 読めなかった回は失敗の状態（「まだありません」にしない）。空・読み込み中・記録
    func testScreenStates() throws {
        let empty = ProfileTravelRecord.Summary(photos: [])
        XCTAssertEqual(Model.screenState(summary: empty, failed: true), .failed)
        XCTAssertEqual(Model.screenState(summary: nil, failed: true), .failed)
        XCTAssertEqual(Model.screenState(summary: empty, failed: false), .empty)
        XCTAssertEqual(Model.screenState(summary: nil, failed: false), .loading)
        let photos = [try photo("a", lat: 35.0, lng: 135.7, day: 1, location: "日本 京都"),
                      try photo("b", lat: 43.06, lng: 141.35, day: 2, location: "日本 札幌")]
        let record = ProfileTravelRecord.Summary(photos: photos)
        XCTAssertEqual(Model.screenState(summary: record, failed: false), .record(record))
        XCTAssertEqual(TravelRecordScreenText.failedTitle, "旅の記録を読み込めませんでした")
    }

    // MARK: - 読み上げ

    /// 🔴 札1つで3つの値をまとめて読む
    func testAccessibilityReadsAllValuesAtOnce() {
        let content = Model.content(input(32149, 4, .count(35)), isMine: true)
        XCTAssertEqual(Model.accessibilityLabel(content),
                       "旅の記録、旅した距離 32,149 キロメートル、国と地域 4、行った県 35 / 47")
        XCTAssertEqual(Model.accessibilityLabel(Model.content(input(820, 2, .hidden), isMine: false)),
                       "旅の記録、旅した距離 820 キロメートル、国と地域 2")
        XCTAssertEqual(Model.accessibilityLabel(.zero),
                       "旅の記録、まだ旅の記録がありません。撮影地のある写真を投稿すると、ここに旅した距離が出ます")
        XCTAssertEqual(Model.accessibilityLabel(.loading), "旅の記録、読み込み中")
        XCTAssertEqual(Model.accessibilityLabel(Model.content(input(820, 2, .pending), isMine: true)),
                       "旅の記録、旅した距離 820 キロメートル、国と地域 2、行った県 読み込み中")
        let failed = Model.content(Model.input(summary: nil, failed: true, prefectures: .count(2)), isMine: true)
        XCTAssertEqual(Model.accessibilityLabel(failed), "旅の記録、旅した距離 不明、国と地域 不明、行った県 2 / 47")
        XCTAssertEqual(Model.visitedMapActionName, "行った県を開く")
    }

    // MARK: - 押した行き先

    /// 🔴 仕切りの左（距離・国）は旅の記録の画面、右（行った県）は行った県の画面
    func testDestinations() {
        XCTAssertEqual(Model.destination(of: .distance), .record)
        XCTAssertEqual(Model.destination(of: .countries), .record)
        XCTAssertEqual(Model.destination(of: .prefectures), .visitedMap)
    }

    // MARK: - 言葉

    /// 言葉をそろえる: 「31 / 47」の形（/ の前後に空き）・距離は「旅した距離」
    func testWordingIsConsistent() {
        XCTAssertEqual(VisitedMapText.ratio(35), "35 / 47")
        XCTAssertEqual(VisitedMapText.entryAccessibility(35), "行った県、35 / 47")
        XCTAssertEqual(Model.columns(input(1, 1, .count(1)))[0].label, "旅した距離")
        XCTAssertNotEqual(TravelRecordScreenText.title, "これまでの旅", "画面の題と眉ラベルが同じ")
    }

    /// 画面の文は「・」で区切らない・「撮りどき」を使わない（CLAUDE.md の言葉の決まり）
    func testWordingRules() {
        let texts = [Model.zeroTitle, Model.zeroMessage, Model.accessibilityHint(isMine: true), Model.visitedMapActionName,
                     TravelRecordScreenText.title, TravelRecordScreenText.failedTitle,
                     TravelRecordScreenText.emptyMessage(isMine: true), TravelRecordScreenText.emptyMessage(isMine: false)]
            + Model.columns(input(1, 1, .count(1))).map(\.label)
        for text in texts {
            XCTAssertFalse(text.contains("・"), text)
            XCTAssertFalse(text.contains("·"), text)
            XCTAssertFalse(text.contains("撮りどき"), text)
        }
    }

    // MARK: - 2026-12-02 確かめ役の4つ

    /// 🔴 › は右端の1つだけ（行った県の列があるとき、仕切りの左に置かない）。人のページは左側が右端なので置く
    func testSingleChevron() {
        XCTAssertFalse(Model.leftShowsChevron(hasPrefectures: true))
        XCTAssertTrue(Model.leftShowsChevron(hasPrefectures: false))
    }

    /// 🔴 旅の記録の画面: 距離の下に数え方の1行。国は札と同じ「国と地域」
    func testRecordScreenWording() throws {
        XCTAssertEqual(TravelRecordScreenText.distanceCaption, "撮影地を直線で結んだ合計")
        XCTAssertEqual(TravelRecordScreenText.countriesLabel, Model.columns(input(1, 1, .hidden))[1].label)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let view = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/Features/Profile/TravelRecordView.swift"),
                              encoding: .utf8)
        XCTAssertTrue(view.contains("Text(TravelRecordScreenText.distanceCaption)"), "距離の下に数え方の1行が無い")
        XCTAssertTrue(view.contains("Text(TravelRecordScreenText.countriesLabel)"), "国の名前が札とそろっていない")
        XCTAssertFalse(view.contains("の国と地域"))
    }

    /// 🔴 距離と国が 0 で行った県を読んでいる間は、札全体を骨組み（0 を並べてから「まだありません」へ替えない）
    func testZeroWhileLoadingPrefecturesIsSkeleton() {
        XCTAssertEqual(Model.content(input(0, 0, .pending), isMine: true), .loading)
        XCTAssertEqual(Model.content(input(0, 0, .count(0)), isMine: true), .zero)
    }

    /// 🔴 写真の県を読めなかったら（スタンプ帳の失敗・圏外）、端末の記録だけの数を出さず「—」
    func testPrefecturesUnknownWhenPhotoReadFailed() {
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: false, checkDone: true), .unknown)
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: false, checkDone: false), .pending)
        XCTAssertEqual(Model.prefectureFigure(isMine: true, count: 31, read: true, checkDone: true), .count(31))
        guard case .figures(let columns) = Model.content(input(820, 2, .unknown), isMine: true) else {
            return XCTFail("数の列にならない")
        }
        XCTAssertEqual(columns[2].value, "—")
        XCTAssertFalse(columns[2].pending)
        XCTAssertEqual(Model.accessibilityLabel(.figures(columns)),
                       "旅の記録、旅した距離 820 キロメートル、国と地域 2、行った県 不明")
        // 0 の文にもしない（読めなかった数は 0 と数えない）
        XCTAssertNotEqual(Model.content(input(0, 0, .unknown), isMine: true), .zero)
    }
}
