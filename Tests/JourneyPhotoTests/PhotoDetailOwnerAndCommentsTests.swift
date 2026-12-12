import XCTest
@testable import JourneyPhoto

/// 写真を開いたところの「新しいコメント2件」（札 #875 の 5・`CommentPreview`）と、
/// 作者の行の「メッセージ」から写真つきの会話へ（札 #875 の 2・#767・`AuthorMessage`・`DMPhotoDraftSlot`）。
/// どれも動きで確かめる（ソースの文字を照らさない）
@MainActor
final class PhotoDetailOwnerAndCommentsTests: XCTestCase {

    private func comment(_ id: String, uid: String = "u", replyTo: String? = nil) -> PhotoComment {
        PhotoComment(id: id, uid: uid, name: "名前\(id)", text: "本文\(id)", t: nil, deleted: nil,
                     replyTo: replyTo.map { PhotoComment.ReplyTo(id: $0, uid: "u", name: "相手", deleted: nil) })
    }

    // MARK: - 新しいコメント2件

    /// 読み終える前（写真を送った直後で一覧が空）に「0件」を出さない。骨組み
    func testLoadingNeverShowsZero() {
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: false, unavailable: false,
                                         visible: [], visibleCount: nil)
        XCTAssertEqual(stage, .loading)
    }

    /// 読めなかったら「0件」ではなく失敗（帯と「もう一度」）
    func testFailureIsNotEmpty() {
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: false, unavailable: true,
                                         visible: [], visibleCount: nil)
        XCTAssertEqual(stage, .failed)
    }

    /// 読み終えて 0件のときだけ空
    func testEmptyOnlyAfterLoading() {
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: true, unavailable: false,
                                         visible: [], visibleCount: 0)
        XCTAssertEqual(stage, .empty)
    }

    /// 新しい順の2件（サーバーは新しい順）。総数が多ければ「すべて見る」に総数
    func testShowsNewestTwoAndSeeAll() {
        let list = [comment("c6"), comment("c5"), comment("c4"), comment("c3"), comment("c2"), comment("c1")]
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: true, unavailable: false,
                                         visible: list, visibleCount: 6)
        XCTAssertEqual(stage, .items([list[0], list[1]], more: 6))
    }

    /// 返信は畳む（大元のコメントだけを2件）。返信も数に入るので「すべて見る」は出る
    func testFoldsReplies() {
        let list = [comment("r1", replyTo: "c2"), comment("c2"), comment("c1")]
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: true, unavailable: false,
                                         visible: list, visibleCount: 3)
        XCTAssertEqual(stage, .items([list[1], list[2]], more: 3))
    }

    /// 1件だけなら「すべて見る」は出さない（全部出ている）
    func testOneCommentHasNoSeeAll() {
        let list = [comment("c1")]
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: true, unavailable: false,
                                         visible: list, visibleCount: 1)
        XCTAssertEqual(stage, .items(list, more: nil))
    }

    /// 読み直しの間（中身が入っている印を外した間）も、手元の一覧があれば出したまま（ちらつかせない）
    func testKeepsItemsWhileReloading() {
        let list = [comment("c1")]
        let stage = CommentPreview.stage(acceptsComments: true, loadedForShown: false, unavailable: false,
                                         visible: list, visibleCount: 1)
        XCTAssertEqual(stage, .items(list, more: nil))
    }

    /// 下書き（コメントを受け付けない）には出さない
    func testHiddenForDrafts() {
        let stage = CommentPreview.stage(acceptsComments: false, loadedForShown: true, unavailable: false,
                                         visible: [comment("c1")], visibleCount: 1)
        XCTAssertEqual(stage, .hidden)
    }

    // MARK: - 作者の行の「メッセージ」

    /// 今の DM の決まりのまま: ログイン中・自分以外・ブロックの関係なし・フォロー中と分かっているときだけ
    func testMessageFollowsDMRules() {
        func shows(viewer: String? = "me", owner: String = "you", mine: Bool = false, following: Bool? = true,
                   blocked: Set<String> = [], preview: Bool = false) -> Bool {
            AuthorMessage.shows(postPreview: preview, viewerId: viewer, ownerId: owner, isMine: mine,
                                isFollowing: following, blocked: blocked)
        }
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(viewer: nil), "ログインしていないのに出た")
        XCTAssertFalse(shows(mine: true), "自分の写真に出た")
        XCTAssertFalse(shows(owner: "me"), "自分あてに出た")
        XCTAssertFalse(shows(following: false), "フォローしていない人に出た（サーバーが断る）")
        XCTAssertFalse(shows(following: nil), "フォローが分からない間に出た")
        XCTAssertFalse(shows(blocked: ["you"]), "ブロックした人に出た")
        XCTAssertFalse(shows(preview: true), "投稿の前のプレビューに出た")
    }

    /// 写真の札は全体に公開した写真だけ。札の題は写真の題、無ければ撮影地の短い呼び名
    func testDraftOnlyForShareablePhotos() {
        XCTAssertNil(AuthorMessage.draft(photoId: "p1", ownerId: "you", title: "朝", location: nil, imageURL: nil, canQuote: false))
        XCTAssertEqual(AuthorMessage.draft(photoId: "p1", ownerId: "you", title: "", location: "瀋陽市, 遼寧省, 中国", imageURL: nil,
                                           canQuote: true)?.cardTitle, "瀋陽市")
        XCTAssertEqual(AuthorMessage.draft(photoId: "p1", ownerId: "you", title: "千本鳥居の朝", location: "伏見稲荷大社",
                                           imageURL: nil, canQuote: true)?.photoId, "p1")
    }

    /// 承認前の会話で欄の頭に入れる文（2026-12-11 判断）: 題 → 撮影地の短い呼び名 → 「この写真」。
    /// 撮影地の文字（「瀋陽市, 遼寧省, 中国」）をそのまま入れない
    func testLeadUsesTitleThenShortPlaceThenThisPhoto() {
        func lead(_ title: String, _ location: String?) -> String? {
            AuthorMessage.draft(photoId: "p1", ownerId: "you", title: title, location: location, imageURL: nil, canQuote: true)?.lead
        }
        XCTAssertEqual(lead("千本鳥居の朝", "瀋陽市, 遼寧省, 中国"),
                       L("「千本鳥居の朝」の写真について、", "About your photo \"千本鳥居の朝\": "))
        XCTAssertEqual(lead("", "瀋陽市, 遼寧省, 中国"),
                       L("瀋陽市で撮った写真について、", "About your photo taken in 瀋陽市: "))
        XCTAssertEqual(lead("", nil), L("この写真について、", "About this photo: "))
        XCTAssertEqual(lead("  ", "  "), L("この写真について、", "About this photo: "), "空白だけの題と撮影地で「」を入れた")
    }

    /// 撮影地のいちばん短い呼び名: 先頭の欠片から括弧と番地を落とす
    func testShortPlaceName() {
        XCTAssertEqual(DMPhotoDraftRules.placeName("瀋陽市, 遼寧省, 中国"), "瀋陽市")
        XCTAssertEqual(DMPhotoDraftRules.placeName("蔵王キツネ村（宮城県白石市）"), "蔵王キツネ村")
        XCTAssertEqual(DMPhotoDraftRules.placeName("Louvre (Paris, France)"), "Louvre")
        XCTAssertEqual(DMPhotoDraftRules.placeName("京都府京都市"), "京都府京都市")
        XCTAssertEqual(DMPhotoDraftRules.placeName("4-2-8, 芝公園, 港区"), "芝公園")
        XCTAssertNil(DMPhotoDraftRules.placeName(nil))
        XCTAssertNil(DMPhotoDraftRules.placeName(" , "))
    }

    // MARK: - 会話の欄の上の写真の札

    /// 札を付けられるかは「＋」と同じ門（`DMAttach.canAttach`）。承認前（まだ会話が無い・自分が始めて返事待ち）と
    /// 送れない会話では付けない（`dm.ts` の `requestPhoto`）
    func testCardUsesTheSameGateAsPlus() {
        let slot = DMPhotoDraftSlot()
        func card(canSend: Bool = true, isNew: Bool = false, remaining: Int? = nil, inFlight: Bool = false) -> Bool {
            slot.showsCard(canAttach: DMAttach.canAttach(canSend: canSend, isNew: isNew, remaining: remaining),
                           inFlight: inFlight)
        }
        XCTAssertTrue(card())
        XCTAssertFalse(card(isNew: true, remaining: 3), "まだ会話が無いのに付けた")
        XCTAssertFalse(card(remaining: 2), "返事待ちの会話に付けた")
        XCTAssertFalse(card(canSend: false), "送れない会話に付けた")
        XCTAssertFalse(card(inFlight: true), "送っている間も欄の上に札が残った")
    }

    /// 🔴 相手自身の写真なら、承認前（まだ会話が無い・自分が始めて返事待ち）でも札を付けて送る（2026-12-12 判断・札 #883・
    /// サーバーの `dm.ts` の `isRecipientsVisiblePhoto`）。題を欄に入れる一言は出さない。相手の写真でなければ今までどおり
    func testPeersOwnPhotoAttachesBeforeAcceptance() {
        let slot = DMPhotoDraftSlot()
        let draft = DMPhotoDraft(photoId: "p1", ownerId: "You-1", photoTitle: "千本鳥居の朝", location: nil, imageURL: nil)
        XCTAssertTrue(draft.isOwned(by: "you-1"), "持ち主の比べ方が大文字小文字を区別した")
        XCTAssertFalse(draft.isOwned(by: "them-2"))
        XCTAssertFalse(draft.isOwned(by: nil))
        func gate(canSend: Bool = true, isNew: Bool = false, remaining: Int? = nil, peer: String?) -> Bool {
            DMPhotoDraftRules.canAttach(canSend: canSend, isNew: isNew, remaining: remaining,
                                        ownedByPeer: draft.isOwned(by: peer))
        }
        for (isNew, remaining) in [(true, 3), (false, 2), (false, 1)] {
            let canAttach = gate(isNew: isNew, remaining: remaining, peer: "you-1")
            XCTAssertTrue(slot.showsCard(canAttach: canAttach, inFlight: false),
                          "相手自身の写真なのに承認前で札を付けない（isNew: \(isNew), 残り \(remaining)）")
            XCTAssertFalse(slot.showsBlockedNote(loaded: true, canSend: true, canAttach: canAttach, inFlight: false),
                           "相手自身の写真なのに「写真を送れません」と言い、題を欄に入れる")
            XCTAssertFalse(gate(isNew: isNew, remaining: remaining, peer: "them-2"), "相手の写真でないのに承認前で付けた")
        }
        XCTAssertFalse(gate(canSend: false, remaining: 0, peer: "you-1"), "3通を使い切った会話に付けた")
        XCTAssertTrue(gate(peer: "them-2"), "承認済みの会話で付けない")
        XCTAssertEqual(draft.quote().ownerId, "You-1", "送った直後の札の持ち主が写真の持ち主でない")
    }

    /// 写真は会話の控えが持つ（`log.begin(photo:)`）。押し直し（同じ鍵）でも同じ写真で送る
    func testRetryKeepsThePhoto() {
        let draft = DMPhotoDraft(photoId: "p1", ownerId: "you", photoTitle: "千本鳥居の朝", location: "伏見稲荷大社", imageURL: nil)
        var log = DMThreadLog()
        XCTAssertTrue(log.begin(text: "何時ごろですか？", clientId: "k1", photo: draft.quote()))
        log.fail("k1", reason: "圏外")
        let again = log.retryItem("k1")
        XCTAssertEqual(again?.photo?.id, "p1", "押し直しで写真が外れた")
        XCTAssertEqual(again?.text, "何時ごろですか？")
        XCTAssertEqual(draft.quote().title, "千本鳥居の朝")
    }

    /// 🔴 写真の札を付けて欄から送れたら、打ちかけの文を忘れる（打った文の1通。`attached` を立てない）。
    /// 前は `begin(photo:)` が `attached` を立て、送れたあとも文が下書きとして欄に戻っていた（2026-12-11 確かめ役）
    func testSentPhotoDraftForgetsTypingDraft() {
        let draft = DMPhotoDraft(photoId: "p1", ownerId: "you", photoTitle: "千本鳥居の朝", location: nil, imageURL: nil)
        var log = DMThreadLog()
        XCTAssertTrue(log.begin(text: "何時ごろですか？", clientId: "k1", photo: draft.quote()))
        XCTAssertTrue(DMSendRules.forgetsTypingDraft(log.outgoing.first), "写真の札つきで送れたのに文を忘れない")
        // 「＋」から送った1通は欄の文ではない（忘れない）
        XCTAssertTrue(log.begin(text: "", clientId: "k2", attached: true, photo: draft.quote()))
        XCTAssertFalse(DMSendRules.forgetsTypingDraft(log.outgoing.last))
    }

    /// 写真の札があれば文が空でも送れる。送れない会話・圏外・送っている最中は送れない
    func testSendEnabledWithPhotoAndEmptyText() {
        func enabled(canSend: Bool = true, offline: Bool = false, sending: Bool = false, draft: String = "",
                     photo: Bool = false) -> Bool {
            DMSendRules.sendEnabled(canSend: canSend, offline: offline, sending: sending, draft: draft, hasPhoto: photo)
        }
        XCTAssertTrue(enabled(photo: true), "写真の札があるのに文が空だと送れない")
        XCTAssertFalse(enabled(), "文も写真も無いのに送れる")
        XCTAssertFalse(enabled(draft: "  \n"), "空白だけで送れる")
        XCTAssertTrue(enabled(draft: "こんにちは"))
        XCTAssertFalse(enabled(canSend: false, photo: true))
        XCTAssertFalse(enabled(offline: true, photo: true))
        XCTAssertFalse(enabled(sending: true, photo: true))
    }

    /// 写真が見られなくなった 404（`photoNotFound`）は、会話ごと見られない扱いにしない
    func testPhotoNotFoundDoesNotCloseTheConversation() {
        typealias R = DMSendRules
        XCTAssertEqual(R.refusal(status: 404, code: "photoNotFound", draftPhoto: true, attached: false), .photoDraft)
        XCTAssertEqual(R.refusal(status: 404, code: "photoNotFound", draftPhoto: false, attached: true), .attached)
        XCTAssertEqual(R.refusal(status: 404, code: "notFound", draftPhoto: true, attached: false), .unavailable)
        XCTAssertEqual(R.refusal(status: 404, code: nil, draftPhoto: false, attached: false), .unavailable)
        XCTAssertEqual(R.refusal(status: 400, code: "requestPhoto", draftPhoto: true, attached: false), .photoDraft)
        XCTAssertEqual(R.refusal(status: 400, code: "requestUrl", draftPhoto: false, attached: false), .toField)
        XCTAssertEqual(R.refusal(status: 500, code: nil, draftPhoto: true, attached: false), .retry)
    }

    /// 会話の相手かどうかは大文字小文字を区別しない
    func testConversationPeerIgnoresCase() {
        XCTAssertTrue(AuthorMessage.isConversationPeer("ABC-1", ownerId: "abc-1"))
        XCTAssertFalse(AuthorMessage.isConversationPeer("abc-2", ownerId: "abc-1"))
        XCTAssertFalse(AuthorMessage.isConversationPeer(nil, ownerId: "abc-1"))
        XCTAssertFalse(AuthorMessage.isConversationPeer("", ownerId: ""))
    }

    /// 届いたら札を下ろす
    func testCardClearsWhenSent() {
        var slot = DMPhotoDraftSlot()
        slot.succeeded()
        XCTAssertFalse(slot.showsCard(canAttach: true, inFlight: false))
        XCTAssertFalse(slot.showsBlockedNote(loaded: true, canSend: true, canAttach: false, inFlight: false))
    }

    /// 承認前で写真を断られたら一言に替える。写真が見られなくなったら札を下ろす。ほかの断り（URL など）なら札を戻す
    func testSlotAfterRefusal() {
        var slot = DMPhotoDraftSlot()
        slot.refused(code: "requestUrl")
        XCTAssertTrue(slot.showsCard(canAttach: true, inFlight: false), "URL の断りで写真の札が消えた")
        slot.refused(code: "requestPhoto")
        XCTAssertFalse(slot.showsCard(canAttach: true, inFlight: false))
        XCTAssertTrue(slot.showsBlockedNote(loaded: true, canSend: true, canAttach: true, inFlight: false))
        var gone = DMPhotoDraftSlot()
        gone.refused(code: "photoNotFound")
        XCTAssertFalse(gone.showsCard(canAttach: true, inFlight: false))
        XCTAssertFalse(gone.showsBlockedNote(loaded: true, canSend: true, canAttach: false, inFlight: false))
        XCTAssertEqual(DMPhotoDraftRules.refusalText(code: "photoNotFound"),
                       L("この写真は送れなくなりました", "This photo can no longer be sent."))
        XCTAssertNil(DMPhotoDraftRules.refusalText(code: "requestUrl"))
    }

    /// 送れない会話（承認前の3通を使い切った・退会した相手）では、一言も出さない（欄に題も入れない）
    func testNoNoteWhenCannotSend() {
        let slot = DMPhotoDraftSlot()
        XCTAssertTrue(slot.showsBlockedNote(loaded: true, canSend: true, canAttach: false, inFlight: false))
        XCTAssertFalse(slot.showsBlockedNote(loaded: true, canSend: false, canAttach: false, inFlight: false))
        XCTAssertFalse(slot.showsBlockedNote(loaded: false, canSend: true, canAttach: false, inFlight: false),
                       "読み終える前に一言を出した")
    }

    /// まだ会話が無いときの一言は1つ（1通目の決まりと写真の一言をまとめる）
    func testFirstMessageNoteIsOne() {
        let added = DMPhotoDraftRules.firstMessageNote(name: "さき", titleAdded: true, language: "ja")
        XCTAssertEqual(added, "さきさんが承認するまで、送れるのは3通までで、リンクは送れません。"
                       + "この写真は、相手が返信するまで送れません。どの写真の話かを文の頭に入れました")
        XCTAssertEqual(DMPhotoDraftRules.firstMessageNote(name: "さき", titleAdded: false, language: "ja"),
                       "さきさんが承認するまで、送れるのは3通までで、リンクは送れません。この写真は、相手が返信するまで送れません",
                       "入れていないのに入れたと言う")
        XCTAssertTrue(DMPhotoDraftRules.firstMessageNote(name: "Saki", titleAdded: true, language: "en").contains("photo"))
    }

    /// 🔴 承認前の一言は写真全般ではなく「この写真は」と言う（相手自身の写真なら送れるので・2026-12-12 札 #883）
    func testBlockedNoteSaysThisPhoto() {
        for added in [true, false] {
            let note = DMPhotoDraftRules.blockedNote(titleAdded: added, language: "ja")
            XCTAssertTrue(note.hasPrefix("この写真は、相手が返信するまで送れません"), note)
            XCTAssertFalse(note.contains("写真を送れません"), "写真全般を送れないと言っている: \(note)")
            XCTAssertEqual(note.contains("文の頭に入れました"), added)
            XCTAssertTrue(DMPhotoDraftRules.blockedNote(titleAdded: added, language: "en").hasPrefix("This photo"))
        }
    }

    /// 🔴 写真の頁から持ってきた1通が承認前で断られたら、欄の上の赤い一言は出さない（承認前の一言だけ・同じことを2行で
    /// 言わない・2026-12-12 確かめ役）。写真が見られなくなったときと、ほかの断りは今までどおり
    func testRequestPhotoRefusalSaysItOnce() {
        XCTAssertNil(DMPhotoDraftRules.actionText(code: "requestPhoto", fallback: "承認されるまでは、相手の写真のほかは送れません"))
        XCTAssertEqual(DMPhotoDraftRules.actionText(code: "photoNotFound", fallback: "x"),
                       L("この写真は送れなくなりました", "This photo can no longer be sent."))
        XCTAssertEqual(DMPhotoDraftRules.actionText(code: "requestUrl", fallback: "URLは送れません"), "URLは送れません")
        XCTAssertNil(DMPhotoDraftRules.actionText(code: "busy", fallback: nil))
    }

    /// 🔴 1通目の前の決まりは「文字3通」と言わない（2026-12-12・札 #883）。相手自身の写真を付けて送れるので、
    /// 写真の札を出しているときに「文字」と言うとずれる。承認前の残りの案内と、3通を超えたときの断りも同じ言い方
    func testRequestRuleDoesNotSayTextOnly() {
        for language in ["ja", "en"] {
            let notes = [DMText.firstMessageNote(name: "B", language: language),
                         DMPhotoDraftRules.firstMessageNote(name: "B", titleAdded: true, language: language),
                         DMText.requestNote(name: "B", remaining: 3, language: language) ?? "",
                         DMText.requestNote(name: "B", remaining: 0, language: language) ?? "",
                         DMText.refusal(status: 429, code: "requestLimit", fallback: "x", language: language)]
            for note in notes {
                XCTAssertFalse(note.contains("文字"), "「文字」と言っている: \(note)")
                XCTAssertFalse(note.contains("text message"), "text messages と言っている: \(note)")
            }
        }
        XCTAssertEqual(DMText.firstMessageNote(name: "B", language: "ja"), "Bさんが承認するまで、送れるのは3通までで、リンクは送れません")
    }

    /// × で外したら札も一言も出さない
    func testSlotRemove() {
        var slot = DMPhotoDraftSlot()
        slot.remove()
        XCTAssertFalse(slot.showsCard(canAttach: true, inFlight: false))
        XCTAssertFalse(slot.showsBlockedNote(loaded: true, canSend: true, canAttach: false, inFlight: false))
    }

    /// 承認前の会話で題を欄に入れるのは、欄が空のときに1回だけ（打ちかけの文を上書きしない）
    func testPrefillOnlyOnceAndOnlyWhenEmpty() {
        var slot = DMPhotoDraftSlot()
        let lead = DMPhotoDraftRules.lead(photoTitle: "千本鳥居の朝", place: nil)
        let text = slot.prefill(current: "", lead: lead)
        XCTAssertEqual(text, lead)
        XCTAssertNil(slot.prefill(current: "", lead: lead), "2回入れた")
        XCTAssertTrue(slot.saysTitleAdded(current: text ?? "", lead: lead))
        var typed = DMPhotoDraftSlot()
        XCTAssertFalse(typed.saysTitleAdded(current: "こんにちは", lead: lead), "入れていないのに入れたと言う")
        XCTAssertNil(typed.prefill(current: "こんにちは", lead: lead), "打ちかけの文を上書きした")
        XCTAssertFalse(typed.saysTitleAdded(current: "こんにちは", lead: lead))
        var empty = DMPhotoDraftSlot()
        XCTAssertNil(empty.prefill(current: "", lead: ""), "空の文を入れた")
    }

    /// 焦点を移すのは開いた直後の1回だけ
    func testFocusOnce() {
        var slot = DMPhotoDraftSlot()
        XCTAssertTrue(slot.focusOnce())
        XCTAssertFalse(slot.focusOnce())
    }
}
