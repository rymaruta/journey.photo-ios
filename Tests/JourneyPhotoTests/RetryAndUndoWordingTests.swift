import XCTest
@testable import JourneyPhoto

/// やり直しの言葉のそろえ（デザインの見直し・札 #1055・2026-12-23）。
///
/// - 失敗のあとのボタンは「もう一度」（`Labels.Common.retry`）
/// - 済んだことを戻すボタンは「元に戻す」
/// - 確かめのダイアログの題は「？」で終える
///
/// 画面は Linux で描けないので、`L("…")` の日本語に古い言い方が戻っていないことを、書いてあるもので見る
final class RetryAndUndoWordingTests: XCTestCase {

    /// 1つの語だけのボタンで、意味が違うので残した所（ファイル名: 語）。
    /// ここに足すのは、済んだことを戻すのでも、失敗のやり直しでもないものだけ
    private static let kept: [String: [String]] = [
        // 実行する前に数えている間の札（まだ済んでいない）
        "CountdownUndoBar.swift": ["取り消す"],
        // 編集の1手を戻す・進める
        "PhotoEditMiddleRow.swift": ["取り消す", "やり直す"],
        "StoryComposerView.swift": ["取り消す", "やり直す"],
        // 送った招待リンクを使えなくする
        "AlbumsView.swift": ["取り消す"],
        // 地図の囲みを描き直す
        "TripMapLasso.swift": ["やり直す"],
        // ほかの人が先に変えたとき、サーバーの版を読む（自分の直しは残らない）
        "TripPlanDetailView.swift": ["読み直す"],
    ]

    /// 全部の画面の `L("…")` のうち、`pattern` に合うもの（拾い方は `PlaceTermWordingTests` と同じ1回の読み）
    private func matches(_ pattern: String) throws -> [(file: String, text: String)] {
        let all = try PlaceTermWordingTests.allJapanese.get()
        XCTAssertGreaterThan(all.count, 500, "前提: `L(` を読めていない")
        return all.filter { $0.text.range(of: pattern, options: .regularExpression) != nil }
            .map { (String($0.at.prefix { $0 != ":" }), $0.text) }
    }

    func testRetryIsOneWording() throws {
        XCTAssertEqual(Labels.Common.retry, L("もう一度", "Try again"))
        let old = try matches("もう一度試す|もう一度読み込む|再試行|再読み込み|。読み直す$|でやり直す$")
        XCTAssertEqual(old.map { "\($0.file): \($0.text)" }, [], "やり直しのボタンは「もう一度」")
    }

    func testUndoIsOneWording() throws {
        XCTAssertEqual(TrunkText.undoTitle, L("元に戻す", "Undo"))
        XCTAssertEqual(VisitedMapText.undo, L("元に戻す", "Undo"))
        let found = try matches("^(取り消す|やり直す|読み直す)$")
        XCTAssertFalse(found.isEmpty, "前提: 残した言葉を拾えている")
        XCTAssertEqual(Dictionary(grouping: found, by: \.file).mapValues { Set($0.map(\.text)) },
                       Self.kept.mapValues(Set.init),
                       "済んだことを戻すのは「元に戻す」、失敗のやり直しは「もう一度」")
    }

    func testConfirmQuestionsEndWithAQuestionMark() throws {
        let bare = try matches("(ますか|ませんか)$")
        XCTAssertEqual(bare.map { "\($0.file): \($0.text)" }, [], "確かめの題は「？」で終える")
    }

    /// 場所の数は「か所」（件・地点・か国・県に割れていた）
    func testPlacesAreCountedInOneUnit() {
        XCTAssertEqual(StampBookText.countries(2), L("2か所", "2 countries"))
        XCTAssertEqual(MichiStampText.prefectures(3), L("3か所", "3 prefectures"))
        XCTAssertEqual(TrunkHome.countriesCaption(2), L("か所の国と地域", "countries & regions"))
        for key in ["spots", "wish", "place", "prefectures", "countries", "castle"] {
            XCTAssertEqual(BadgeCatalog.kind(key)?.unitJa, "か所", key)
        }
    }
}
