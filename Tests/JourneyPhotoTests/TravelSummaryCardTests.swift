import XCTest
@testable import JourneyPhoto

/// マイページの旅の記録の札（2026-12-02 owner「マイページは確かにこのかんじいいね！」・札 #794・案 A）。
/// 旅した距離・国と地域・行った県を高さ 64 の札1枚にまとめ、押すと旅の記録の画面、行った県の列は行った県の画面。
/// 並び・読み上げ・0 のときの文・押した行き先を値で見張る
final class TravelSummaryCardTests: XCTestCase {

    private typealias Model = TravelSummaryCardModel

    private func input(_ km: Double?, _ countries: Int?, _ prefectures: Int?) -> Model.Input {
        Model.Input(kilometers: km, countries: countries, prefectures: prefectures)
    }

    // MARK: - 並び

    /// 🔴 自分のページは 距離 → 国と地域 → 行った県 の3列。数字・単位・名前は模型どおり
    func testMineHasThreeColumnsInOrder() {
        guard case .figures(let columns) = Model.content(input(32149, 4, 35), isMine: true) else {
            return XCTFail("数の列にならない")
        }
        XCTAssertEqual(columns.map(\.id), [.distance, .countries, .prefectures])
        XCTAssertEqual(columns[0], Model.Column(id: .distance, value: "32,149", unit: "km", label: "旅した距離"))
        XCTAssertEqual(columns[1], Model.Column(id: .countries, value: "4", unit: nil, label: "国と地域"))
        XCTAssertEqual(columns[2], Model.Column(id: .prefectures, value: "35", unit: "/ 47", label: "行った県"))
    }

    /// 🔴 人のページは行った県を出さない（本人の端末の記録）。距離と国の2列
    func testOthersHaveNoPrefectureColumn() {
        guard case .figures(let columns) = Model.content(input(820, 2, nil), isMine: false) else {
            return XCTFail("数の列にならない")
        }
        XCTAssertEqual(columns.map(\.id), [.distance, .countries])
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

    /// 札の高さは 64（模型）。大きな文字の設定では3つを縦に積む
    func testHeightAndStacking() {
        XCTAssertEqual(Model.height, 64)
        XCTAssertEqual(Model.height, JPHeight.tallRow)
        XCTAssertTrue(Model.stacks(isAccessibilitySize: true))
        XCTAssertFalse(Model.stacks(isAccessibilitySize: false))
    }

    // MARK: - 状態

    /// 🔴 読み込み中（数がまだ無い）は骨組み。0 の文を先に出さない
    func testLoadingIsASkeleton() {
        XCTAssertEqual(Model.content(nil, isMine: true), .loading)
        XCTAssertEqual(Model.content(nil, isMine: false), .loading)
    }

    /// 🔴 3つとも 0 なら、自分のページは 0 を3つ並べず「まだ旅の記録がありません」と、どうすれば埋まるか
    func testAllZeroShowsHowToFillIt() {
        XCTAssertEqual(Model.content(input(0, 0, 0), isMine: true), .zero)
        // 距離が 1 km 未満（表示が「0」）も 0 と数える
        XCTAssertEqual(Model.content(input(0.3, 0, 0), isMine: true), .zero)
        XCTAssertEqual(Model.zeroTitle, "まだ旅の記録がありません")
        XCTAssertEqual(Model.zeroMessage, "撮影地のある写真を投稿すると、ここに旅した距離が出ます")
    }

    /// 1つでも数があれば、0 も数で並べる（列の数と並びを変えない）
    func testPartialZeroKeepsTheColumns() {
        guard case .figures(let columns) = Model.content(input(0, 0, 3), isMine: true) else {
            return XCTFail("行った県だけある人が「まだありません」になった")
        }
        XCTAssertEqual(columns.map(\.value), ["0", "0", "3"])
    }

    /// 🔴 写真が読めなかったら、距離と国は「—」（0 と言わない）。0 の文にもしない
    func testFailedShowsDashesNotZero() {
        let failed = Model.Input(summary: nil, prefectures: 0)
        guard case .figures(let columns) = Model.content(failed, isMine: true) else {
            return XCTFail("読めなかった回が「まだありません」になった")
        }
        XCTAssertEqual(columns.map(\.value), ["—", "—", "0"])
    }

    /// 写真から作った数がそのまま入る（距離・国の数）
    func testInputFromSummary() {
        let summary = ProfileTravelRecord.Summary(photos: [])
        let made = Model.Input(summary: summary, prefectures: 5)
        XCTAssertEqual(made, input(0, 0, 5))
    }

    // MARK: - 読み上げ

    /// 🔴 札1つで3つの値をまとめて読む
    func testAccessibilityReadsAllValuesAtOnce() {
        let content = Model.content(input(32149, 4, 35), isMine: true)
        XCTAssertEqual(Model.accessibilityLabel(content),
                       "旅の記録、旅した距離 32,149 キロメートル、国と地域 4、行った県 35 / 47")
        XCTAssertEqual(Model.accessibilityLabel(Model.content(input(820, 2, nil), isMine: false)),
                       "旅の記録、旅した距離 820 キロメートル、国と地域 2")
        XCTAssertEqual(Model.accessibilityLabel(.zero),
                       "旅の記録、まだ旅の記録がありません。撮影地のある写真を投稿すると、ここに旅した距離が出ます")
        XCTAssertEqual(Model.accessibilityLabel(.loading), "旅の記録、読み込み中")
        let failed = Model.content(Model.Input(summary: nil, prefectures: 2), isMine: true)
        XCTAssertEqual(Model.accessibilityLabel(failed), "旅の記録、旅した距離 不明、国と地域 不明、行った県 2 / 47")
        XCTAssertEqual(Model.accessibilityHint, "旅の記録を開く")
        XCTAssertEqual(Model.visitedMapActionName, "行った県を開く")
    }

    // MARK: - 押した行き先

    /// 🔴 札（距離・国の列）は旅の記録の画面、行った県の列は行った県の画面
    func testDestinations() {
        XCTAssertEqual(Model.destination(of: .distance), .record)
        XCTAssertEqual(Model.destination(of: .countries), .record)
        XCTAssertEqual(Model.destination(of: .prefectures), .visitedMap)
    }

    // MARK: - 言葉

    /// 画面の文は「・」で区切らない・「撮りどき」を使わない（CLAUDE.md の言葉の決まり）
    func testWordingRules() {
        let texts = [Model.zeroTitle, Model.zeroMessage, Model.accessibilityHint, Model.visitedMapActionName,
                     TravelRecordScreenText.title, TravelRecordScreenText.emptyMessage(isMine: true),
                     TravelRecordScreenText.emptyMessage(isMine: false)]
            + Model.columns(input(1, 1, 1)).map(\.label)
        for text in texts {
            XCTAssertFalse(text.contains("・"), text)
            XCTAssertFalse(text.contains("·"), text)
            XCTAssertFalse(text.contains("撮りどき"), text)
        }
    }
}
