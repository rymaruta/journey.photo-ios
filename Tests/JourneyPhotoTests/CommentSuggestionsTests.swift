import XCTest
@testable import JourneyPhoto

/// コメント欄の「ひとことの候補」（2026-12-19 板「最高の案」の案6）
final class CommentSuggestionsTests: XCTestCase {

    /// 板の4つを、この順で
    func testPhrasesFollowTheBoard() {
        XCTAssertEqual(CommentSuggestions.phrases,
                       [L("行ってみたいです", "I'd love to go there"), L("どこから撮りましたか？", "Where did you take this from?"),
                        L("何時ごろですか？", "What time was it?"), L("すてきな色です", "Lovely colors")])
    }

    /// 欄が空のときだけ。空白と改行だけも空と見る（送信ボタンと同じ判定）
    func testShowsOnlyWhileEmpty() {
        XCTAssertTrue(CommentSuggestions.shows(text: "", isMine: false, replying: false))
        XCTAssertTrue(CommentSuggestions.shows(text: "  \n", isMine: false, replying: false))
        XCTAssertFalse(CommentSuggestions.shows(text: "き", isMine: false, replying: false))
    }

    /// 自分の写真・返信中には出さない
    func testHiddenOnOwnPhotoAndWhileReplying() {
        XCTAssertFalse(CommentSuggestions.shows(text: "", isMine: true, replying: false))
        XCTAssertFalse(CommentSuggestions.shows(text: "", isMine: false, replying: true))
    }

    /// 🔴 押すと欄に入るだけ。打ちかけの文があれば上書きしない
    func testFillDoesNotOverwriteADraft() {
        XCTAssertEqual(CommentSuggestions.filled("行ってみたいです", into: ""), "行ってみたいです")
        XCTAssertEqual(CommentSuggestions.filled("行ってみたいです", into: " \n"), "行ってみたいです")
        XCTAssertEqual(CommentSuggestions.filled("行ってみたいです", into: "きれい"), "きれい")
    }
}
