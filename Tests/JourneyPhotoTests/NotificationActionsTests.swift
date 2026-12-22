import XCTest
import UserNotifications
@testable import JourneyPhoto

/// 知らせを押さえたときのボタン（2026-12-21・最高の案 21b）。押したボタンと知らせの中身から、することを決める
final class NotificationActionsTests: XCTestCase {
    typealias A = NotificationActions

    private let comment: [AnyHashable: Any] = ["type": "comment", "photoId": "p1", "commentId": "c1", "byId": "u1",
                                               "aps": ["category": "JP_COMMENT"]]

    /// 種類の名前はサーバーの `PUSH_CATEGORIES`（`notify.ts`）と同じ綴り。変えるとボタンが出なくなる
    func testCategoryNamesMatchTheServer() {
        XCTAssertEqual(A.Category.comment, "JP_COMMENT")
        XCTAssertEqual(A.Category.follow, "JP_FOLLOW")
        XCTAssertEqual(A.Category.dm, "JP_DM")
        let names = A.categories().map(\.identifier).sorted()
        XCTAssertEqual(names, ["JP_COMMENT", "JP_DM", "JP_FOLLOW"])
    }

    /// 送るボタンは端末のロックを外してから。開くボタンはアプリを前に出す
    func testSendingButtonsNeedUnlockAndOpenButtonsComeForward() throws {
        let actions = A.categories().flatMap(\.actions)
        let sending = [A.ActionID.replyComment, A.ActionID.likeComment, A.ActionID.followBack, A.ActionID.replyDM]
        let opening = [A.ActionID.openPhoto, A.ActionID.openProfile, A.ActionID.openConversation]
        for id in sending {
            let action = try XCTUnwrap(actions.first { $0.identifier == id }, id)
            XCTAssertTrue(action.options.contains(.authenticationRequired), "\(id) がロック中に動く")
            XCTAssertFalse(action.options.contains(.foreground), "\(id) がアプリを開く")
        }
        for id in opening {
            let action = try XCTUnwrap(actions.first { $0.identifier == id }, id)
            XCTAssertTrue(action.options.contains(.foreground), "\(id) がアプリを開かない")
        }
        XCTAssertTrue(actions.first { $0.identifier == A.ActionID.replyComment } is UNTextInputNotificationAction)
        XCTAssertTrue(actions.first { $0.identifier == A.ActionID.replyDM } is UNTextInputNotificationAction)
    }

    func testCommentReplyAndLike() {
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.replyComment, userInfo: comment, text: "  朝7時です \n"),
                       .replyComment(photoId: "p1", commentId: "c1", text: "朝7時です"))
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.likeComment, userInfo: comment, text: nil),
                       .likeComment(photoId: "p1", commentId: "c1"))
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.openPhoto, userInfo: comment, text: nil), .open)
    }

    /// 空の返信、値の足りない知らせ、パスに入れられない値は送らない
    func testNothingIsSentWithoutTheNeededValues() {
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.replyComment, userInfo: comment, text: "   "), .none)
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.replyComment, userInfo: comment, text: nil), .none)
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.likeComment, userInfo: ["photoId": "p1"], text: nil), .none)
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.likeComment,
                              userInfo: ["photoId": "../x", "commentId": "c1"], text: nil), .none)
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.followBack, userInfo: ["type": "follow"], text: nil), .none)
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.replyDM, userInfo: ["type": "dm"], text: "やあ"), .none)
    }

    func testFollowBackAndDMReply() {
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.followBack, userInfo: ["type": "follow", "byId": "u9"], text: nil),
                       .followBack(userId: "u9"))
        let dm: [AnyHashable: Any] = ["type": "dm", "convId": "u1_u2", "byId": "u1"]
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.replyDM, userInfo: dm, text: "八条口で大丈夫"),
                       .replyDM(conversationId: "u1_u2", text: "八条口で大丈夫"))
        XCTAssertEqual(A.step(actionIdentifier: A.ActionID.openConversation, userInfo: dm, text: nil), .open)
    }

    /// ふつうに押したのは今までどおり（行き先を開く）
    func testDefaultTapStillOpens() {
        XCTAssertEqual(A.step(actionIdentifier: UNNotificationDefaultActionIdentifier, userInfo: comment, text: nil), .open)
    }

    /// 長すぎる返信は入力欄と同じく上限で切る（コメントもメッセージも 500）
    func testLongReplyIsCutToTheLimit() {
        let long = String(repeating: "あ", count: 600)
        guard case let .replyComment(_, _, text) = A.step(actionIdentifier: A.ActionID.replyComment, userInfo: comment, text: long)
        else { return XCTFail("返信にならない") }
        XCTAssertEqual(text.utf16.count, 500)
        guard case let .replyDM(_, dmText) = A.step(actionIdentifier: A.ActionID.replyDM,
                                                    userInfo: ["type": "dm", "convId": "a_b"], text: long)
        else { return XCTFail("メッセージにならない") }
        XCTAssertEqual(dmText.utf16.count, DMRules.textMax)
    }

    /// 送れなかった知らせには行き先の値だけを写し、`aps` や知らない値は写さない
    func testFailureNoteCarriesOnlyTheDestination() {
        let info = A.failureUserInfo(comment.merging(["secret": "x"]) { a, _ in a })
        XCTAssertEqual(info, ["type": "comment", "photoId": "p1", "commentId": "c1", "byId": "u1"])
        XCTAssertNotNil(A.failureBody(.replyComment(photoId: "p", commentId: "c", text: "t")))
        XCTAssertNil(A.failureBody(.open))
        XCTAssertNil(A.failureBody(.none))
        for body in [A.failureBody(.replyComment(photoId: "p", commentId: "c", text: "t")),
                     A.failureBody(.replyDM(conversationId: "a_b", text: "t")),
                     A.failureBody(.likeComment(photoId: "p", commentId: "c")),
                     A.failureBody(.followBack(userId: "u"))].compactMap({ $0 }) {
            XCTAssertFalse(body.contains("・"), body)
        }
    }

    /// 送れなかったコメントの返信は、知らせを押すと文と相手が欄の書きかけに戻る（2026-12-22）。打ちかけの文は上書きしない
    func testFailedCommentReplyComesBackToTheField() {
        let step = A.step(actionIdentifier: A.ActionID.replyComment, userInfo: comment, text: "ありがとう")
        let info: [AnyHashable: Any] = A.failureUserInfo(comment, step: step)
        let store = Locked(TypingDrafts())
        A.restoreReply(info, in: store)
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: store), "ありがとう")
        XCTAssertEqual(TypingDrafts.recalledReply(.comment("p1"), from: store), "c1")

        let busy = Locked(TypingDrafts())
        TypingDrafts.remember("書きかけ", on: .comment("p1"), in: busy)
        A.restoreReply(info, in: busy)
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: busy), "書きかけ")

        let plain = Locked(TypingDrafts())
        A.restoreReply(comment, in: plain)
        XCTAssertEqual(TypingDrafts.recalled(.comment("p1"), from: plain), "", "ふつうの知らせで欄に何か入った")
    }

    #if canImport(Darwin)
    /// OS が探す名前で、押したときの受け口がある（引数の形が違うと、警告だけで黙って呼ばれなくなる）
    @MainActor
    func testTapHandlerIsVisibleToTheSystem() {
        let name = "userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:"
        XCTAssertTrue(AppDelegate.instancesRespond(to: NSSelectorFromString(name)))
    }
    #endif
}
