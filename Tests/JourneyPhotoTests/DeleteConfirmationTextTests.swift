import XCTest
@testable import JourneyPhoto

/// 取り消せない「消す」の確かめの文の決まり（札 #1108・`DeleteConfirmationText`）。
/// 題は「〜を削除しますか？」、本文は何が消えて何が残るか、ボタンは「削除する」。消すものを足したら `all` にも足す
final class DeleteConfirmationTextTests: XCTestCase {

    private var all: [DeleteConfirmationText] {
        [.adminPhoto, .comment(by: "みなと"), .drafts(1), .drafts(3), .album("京都"), .album(""), .highlight, .trunkLabel,
         .tripPlan("冬の白川郷"), .sharedTripPlan("鎌倉", canUndo: true), .sharedTripPlan("鎌倉", canUndo: false),
         .tripDay(2), .tripExpense, .dayWords, .conversation, .removedGroupConversation, .allMessageRequests,
         .askConversations(keepsOpen: true), .askConversations(keepsOpen: false)]
    }

    func testButtonIsTheSameEverywhere() {
        XCTAssertEqual(DeleteConfirmationText.confirm, "削除する")
        XCTAssertEqual(Labels.Common.delete, "削除", "メニューと払う操作は短い「削除」")
    }

    func testTitlesAskInOneForm() {
        for text in all + [.init(title: DeleteConfirmationText.photoTitle, message: PostBatch.deleteMessage)] {
            XCTAssertTrue(text.title.hasSuffix("削除しますか？"), text.title)
            XCTAssertFalse(text.message.isEmpty, "\(text.title): 何が消えるかを書いていない")
            XCTAssertTrue(text.message.hasSuffix("。"), text.message)
            for part in [text.title, text.message] {
                XCTAssertFalse(part.contains("捨て") || part.contains("・") || part.contains("·"), part)
            }
        }
    }

    /// 対象の名前と数が入る。名前の無いアルバムは「このアルバム」
    func testNamesTheTarget() {
        XCTAssertEqual(DeleteConfirmationText.album("京都").title, "「京都」を削除しますか？")
        XCTAssertEqual(DeleteConfirmationText.album("").title, "このアルバムを削除しますか？")
        XCTAssertEqual(DeleteConfirmationText.drafts(3).title, "3件の下書きを削除しますか？")
        XCTAssertEqual(DeleteConfirmationText.tripDay(2).title, "2日目と、その日の予定を削除しますか？")
        XCTAssertTrue(DeleteConfirmationText.tripPlan("冬の白川郷").message.contains("「冬の白川郷」"))
        XCTAssertTrue(DeleteConfirmationText.comment(by: "みなと").message.contains("みなとさん"))
    }

    /// 仲間からも消えることを言う。「元に戻す」が出る所だけ、戻せると言う
    func testSharedPlanSaysWhoLosesItAndWhetherItCanComeBack() {
        let home = DeleteConfirmationText.sharedTripPlan("鎌倉", canUndo: true)
        let detail = DeleteConfirmationText.sharedTripPlan("鎌倉", canUndo: false)
        XCTAssertEqual(home.title, "「鎌倉」を仲間全員から削除しますか？")
        XCTAssertEqual(home.title, detail.title)
        XCTAssertTrue(home.message.contains("元に戻す") && !home.message.contains("戻せません"), home.message)
        XCTAssertTrue(detail.message.contains("元に戻せません"), detail.message)
    }

    /// 残るものを言う（会話は相手に、ハイライトの元のストーリーと旅の写真は手元に残る）
    func testSaysWhatStays() {
        for text: DeleteConfirmationText in [.conversation, .highlight, .tripPlan("x"), .tripDay(1), .dayWords, .removedGroupConversation,
                                              .askConversations(keepsOpen: true)] {
            XCTAssertTrue(text.message.contains("残ります"), text.message)
        }
        // 会話を開いていないのに「いま開いている会話は残ります」と言わない
        XCTAssertFalse(DeleteConfirmationText.askConversations(keepsOpen: false).message.contains("残ります"))
        XCTAssertTrue(DeleteConfirmationText.album("x").message.contains("写真そのものは消えません"))
    }
}
