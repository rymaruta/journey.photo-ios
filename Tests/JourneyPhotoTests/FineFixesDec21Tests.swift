import XCTest
@testable import JourneyPhoto

/// 細かい直し（2026-12-21）: 打った文を確かめなしに消さない、上限の手前で残りを出す、押したあとに返事をする。
/// どれも値と動きで確かめる（ソースの文字は照らさない）
final class FineFixesDec21Tests: XCTestCase {

    // MARK: - 10. 上限の手前で「あと N 字」

    /// 残りが2割を切るまでは出さない。切ったら残りの字数（サーバーと同じ UTF-16 で数える）
    func testRemainingNoteShowsOnlyNearTheLimit() {
        XCTAssertNil(PostLimits.remainingNote("", limit: 60))
        XCTAssertNil(PostLimits.remainingNote(String(repeating: "あ", count: 47), limit: 60), "2割を切る前に数を出した")
        XCTAssertEqual(PostLimits.remainingNote(String(repeating: "あ", count: 48), limit: 60), L("あと12字", "12 characters left"))
        XCTAssertEqual(PostLimits.remainingNote(String(repeating: "あ", count: 60), limit: 60), L("あと0字", "0 characters left"))
        // 絵文字は2つに数える（サーバーの `length` と同じ）
        XCTAssertEqual(PostLimits.remainingNote(String(repeating: "😀", count: 25), limit: 60), L("あと10字", "10 characters left"))
        // 読み込んだ値が上限を超えていても、負の数は出さない
        XCTAssertEqual(PostLimits.remainingNote(String(repeating: "あ", count: 70), limit: 60), L("あと0字", "0 characters left"))
        XCTAssertNil(PostLimits.remainingNote("あ", limit: 0))
    }

    // MARK: - 5. 意見と通報のシートを閉じるとき

    /// 書いた文があれば確かめる。空白だけ・送っている最中・断られて残っている下書きは確かめない
    func testFeedbackSheetAsksBeforeDroppingText() {
        XCTAssertEqual(FeedbackSheet.leave(text: "", heldId: nil, isSending: false), .now)
        XCTAssertEqual(FeedbackSheet.leave(text: " \n ", heldId: nil, isSending: false), .now, "空白だけで確かめた")
        XCTAssertEqual(FeedbackSheet.leave(text: "地図が重い", heldId: nil, isSending: false), .confirm,
                       "書いた意見が確かめなしに消える")
        XCTAssertEqual(FeedbackSheet.leave(text: "地図が重い", heldId: nil, isSending: true), .wait)
        // 断られて残っている下書きは、閉じても次に開いたら欄に戻る（`keepOrForgetHeld`）
        XCTAssertEqual(FeedbackSheet.leave(text: "地図が重い", heldId: "fb-1", isSending: false), .now)
        XCTAssertEqual(SheetSwipe.from(FeedbackSheet.leave(text: "地図が重い", heldId: nil, isSending: false)), .ask,
                       "下へ払っても確かめが出ない")
    }

    func testReportSheetAsksBeforeDroppingNote() {
        XCTAssertEqual(ReportSheet.leave(note: "", done: false, isWorking: false), .now)
        XCTAssertEqual(ReportSheet.leave(note: "何度も同じ写真が届く", done: false, isWorking: false), .confirm,
                       "書いた補足が確かめなしに消える")
        XCTAssertEqual(ReportSheet.leave(note: "何度も同じ写真が届く", done: false, isWorking: true), .wait)
        XCTAssertEqual(ReportSheet.leave(note: "何度も同じ写真が届く", done: true, isWorking: false), .now,
                       "受け付けたあとに確かめた（補足は届いている）")
    }

    // MARK: - 10b. 画像の保存に失敗したときの文

    func testProfileImageFailureNamesTheSaveButton() {
        let text = ProfileEditView.imageSaveFailure(name: "カバー", reason: "通信を確認してください")
        XCTAssertTrue(text.contains("「\(Labels.Common.save)」"), "右上のボタンの名前と違う: \(text)")
        XCTAssertFalse(text.contains("「保存」で"))
        XCTAssertTrue(text.hasSuffix("\n通信を確認してください"))
    }

    // MARK: - 11. 旅行プランの会話の打ちかけ

    /// タブを替えて戻っても打ちかけが戻る。送れたら忘れる。ほかのプランや1対1の会話とは混ざらない
    func testTripChatKeepsTypingDraft() {
        let store = Locked(TypingDrafts())
        TypingDrafts.remember("明日は9時に駅で", on: .trip("plan-1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.trip("plan-1"), from: store), "明日は9時に駅で")
        XCTAssertEqual(TypingDrafts.recalled(.trip("plan-2"), from: store), "", "別のプランに出た")
        XCTAssertEqual(TypingDrafts.recalled(.dm("plan-1"), from: store), "", "同じ id の1対1の会話に出た")
        TypingDrafts.sent("明日は9時に駅で", on: .trip("plan-1"), in: store)
        XCTAssertEqual(TypingDrafts.recalled(.trip("plan-1"), from: store), "", "送ったのに残った")
    }

    // MARK: - 23. お金のメモ

    func testMoneyAmountHintOnlyWhenOutOfRange() {
        XCTAssertNil(TripMoneyEditSheet.amountHint(""), "打つ前に出した")
        XCTAssertNil(TripMoneyEditSheet.amountHint("12800"))
        XCTAssertNil(TripMoneyEditSheet.amountHint("10000000"))
        XCTAssertNotNil(TripMoneyEditSheet.amountHint("0"), "0円で黙って押せなくなる")
        XCTAssertNotNil(TripMoneyEditSheet.amountHint("10000001"), "上限を超えて黙って押せなくなる")
        XCTAssertEqual(TripMoneyEditSheet.amountHint("0"), L("1円から1,000万円まで", "From ¥1 up to ¥10,000,000"))
    }

    func testMoneySheetKnowsWhenSomethingWasTyped() {
        XCTAssertFalse(TripMoneyEditSheet.hasChanges(target: .add, title: "", amountText: " ", paidBy: "me"))
        XCTAssertTrue(TripMoneyEditSheet.hasChanges(target: .add, title: "宿", amountText: "", paidBy: "me"))
        XCTAssertTrue(TripMoneyEditSheet.hasChanges(target: .add, title: "", amountText: "3000", paidBy: "me"))
        let item = TripMoney.Expense(id: "e1", title: "宿", amount: 12_800, paidBy: "a", createdBy: nil, createdAt: nil)
        XCTAssertFalse(TripMoneyEditSheet.hasChanges(target: .edit(item), title: "宿", amountText: "12800", paidBy: "a"),
                       "開いたままで確かめた")
        XCTAssertTrue(TripMoneyEditSheet.hasChanges(target: .edit(item), title: "宿（2泊）", amountText: "12800", paidBy: "a"))
        XCTAssertTrue(TripMoneyEditSheet.hasChanges(target: .edit(item), title: "宿", amountText: "13000", paidBy: "a"))
        XCTAssertTrue(TripMoneyEditSheet.hasChanges(target: .edit(item), title: "宿", amountText: "12800", paidBy: "b"))
    }

    // MARK: - 6b. 観光スポットの札の季節の案内

    func testSeasonHintHasTwoLines() {
        XCTAssertEqual(TripPickerView.seasonHintLines, 2)
    }

    // MARK: - 13. アルバムの招待リンク

    func testInviteLinkAsksBeforeRevokeAndRecreate() {
        typealias Ask = AlbumsView.InviteAsk
        XCTAssertEqual(Ask.title(.revoke), L("招待リンクを取り消しますか？", "Revoke the invite link?"))
        XCTAssertEqual(Ask.message(.revoke), L("配ったリンクは開けなくなります。", "Links you've shared will no longer open."))
        // 作り直すの説明は、行にいつも出すのをやめて確かめへ移した
        XCTAssertEqual(Ask.message(.recreate), L("作り直すと、前のリンクは使えなくなります。",
                                                  "Recreating stops the previous link from working."))
        XCTAssertNotEqual(Ask.confirmTitle(.revoke), Ask.confirmTitle(.recreate))
        XCTAssertNotEqual(Ask(albumId: "a", kind: .revoke).id, Ask(albumId: "a", kind: .recreate).id)
    }

    // MARK: - 14. ブロックの解除を元に戻す

    func testUndoUnblockPutsThePersonBackInPlace() {
        func user(_ id: String) -> FollowUser { FollowUser(id: id, name: id, deleted: nil) }
        let list = [user("a"), user("c")]
        XCTAssertEqual(BlockedUsersText.restoring(user("b"), at: 1, in: list).map(\.id), ["a", "b", "c"], "前と同じ位置に戻らない")
        XCTAssertEqual(BlockedUsersText.restoring(user("b"), at: 9, in: list).map(\.id), ["a", "c", "b"])
        XCTAssertEqual(BlockedUsersText.restoring(user("b"), at: nil, in: list).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(BlockedUsersText.restoring(user("a"), at: 1, in: list).map(\.id), ["a", "c"], "二重に入った")
        XCTAssertEqual(BlockedUsersText.restoring(user("b"), at: 0, in: []).map(\.id), ["b"])
    }

    // MARK: - 8, 9. 会話の吹き出し

    func testBubbleSpeaksThePeerName() {
        XCTAssertEqual(DMBubble.speaker(mine: false, peerName: "ひゃん"), "ひゃん", "相手の吹き出しを「相手」と読む")
        XCTAssertEqual(DMBubble.speaker(mine: false, peerName: nil), L("相手", "Them"))
        XCTAssertEqual(DMBubble.speaker(mine: false, peerName: "  "), L("相手", "Them"))
        XCTAssertEqual(DMBubble.speaker(mine: true, peerName: "ひゃん"), L("あなた", "You"))
        XCTAssertEqual(DMBubble.copiedNotice, L("コピーしました", "Copied"))
    }

    // MARK: - 13b. 親しい友達の見出し

    func testCloseFriendsHeadingNamesTheList() {
        XCTAssertEqual(CloseFriendsText.followingTitle, L("フォロー中", "Following"))
        XCTAssertEqual(CloseFriendsText.chosenCount(3), L("3人を選択中", "3 selected"))
    }
}
