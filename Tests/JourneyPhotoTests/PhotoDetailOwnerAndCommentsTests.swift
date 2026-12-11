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

    /// 写真の札は全体に公開した写真だけ。題が無ければ撮影地を題に
    func testDraftOnlyForShareablePhotos() {
        XCTAssertNil(AuthorMessage.draft(photoId: "p1", title: "朝", location: nil, imageURL: nil, canQuote: false))
        XCTAssertEqual(AuthorMessage.draft(photoId: "p1", title: "", location: "伏見稲荷大社", imageURL: nil,
                                           canQuote: true)?.title, "伏見稲荷大社")
        XCTAssertEqual(AuthorMessage.draft(photoId: "p1", title: "千本鳥居の朝", location: "伏見稲荷大社",
                                           imageURL: nil, canQuote: true)?.photoId, "p1")
    }

    // MARK: - 会話の欄の上の写真の札

    /// 承認前（まだ会話が無い・自分が始めて返事待ち）は付けられない（`dm.ts` の `requestPhoto`）。読み終える前も付けない
    func testAttachesOnlyAfterAcceptance() {
        XCTAssertTrue(DMPhotoDraftRules.attaches(loaded: true, isNew: false, remaining: nil))
        XCTAssertFalse(DMPhotoDraftRules.attaches(loaded: true, isNew: true, remaining: 3), "まだ会話が無いのに付けた")
        XCTAssertFalse(DMPhotoDraftRules.attaches(loaded: true, isNew: true, remaining: nil), "まだ会話が無いのに付けた")
        XCTAssertFalse(DMPhotoDraftRules.attaches(loaded: true, isNew: false, remaining: 2), "返事待ちの会話に付けた")
        XCTAssertFalse(DMPhotoDraftRules.attaches(loaded: false, isNew: false, remaining: nil), "読み終える前に付けた")
    }

    /// 送る1通に写真を結び、押し直し（同じ鍵）でも写真が付いたまま。届いたら札を下ろす
    func testSlotKeepsPhotoOnRetryAndClearsWhenSent() {
        var slot = DMPhotoDraftSlot()
        XCTAssertTrue(slot.showsCard(attaches: true))
        slot.claim(clientId: "k1", photoId: "p1", attaches: true)
        XCTAssertEqual(slot.photoId(for: "k1"), "p1")
        XCTAssertNil(slot.photoId(for: "k2"), "別の1通に写真が付いた")
        XCTAssertFalse(slot.showsCard(attaches: true), "送っている間も欄の上に札が残った")
        XCTAssertEqual(slot.photoId(for: "k1"), "p1", "押し直しで写真が外れた")
        slot.succeeded("k1")
        XCTAssertFalse(slot.showsCard(attaches: true))
        slot.claim(clientId: "k2", photoId: "p1", attaches: true)
        XCTAssertNil(slot.photoId(for: "k2"), "届いたあとの2通目にも写真を付けた")
    }

    /// 承認前の会話では札を結ばない
    func testSlotDoesNotClaimBeforeAcceptance() {
        var slot = DMPhotoDraftSlot()
        slot.claim(clientId: "k1", photoId: "p1", attaches: false)
        XCTAssertNil(slot.photoId(for: "k1"))
        XCTAssertTrue(slot.showsBlockedNote(loaded: true, attaches: false))
    }

    /// 写真を断られたら札を下ろして一言に替える。ほかの断り（URL など）なら札を欄の上に戻す
    func testSlotAfterRefusal() {
        var slot = DMPhotoDraftSlot()
        slot.claim(clientId: "k1", photoId: "p1", attaches: true)
        slot.returned("k1", code: "requestUrl")
        XCTAssertTrue(slot.showsCard(attaches: true), "URL の断りで写真の札が消えた")
        slot.claim(clientId: "k2", photoId: "p1", attaches: true)
        slot.returned("k2", code: "requestPhoto")
        XCTAssertFalse(slot.showsCard(attaches: true))
        XCTAssertTrue(slot.showsBlockedNote(loaded: true, attaches: true))
        XCTAssertNil(slot.photoId(for: "k2"))
    }

    /// × で外したら札も一言も出さない
    func testSlotRemove() {
        var slot = DMPhotoDraftSlot()
        slot.remove()
        XCTAssertFalse(slot.showsCard(attaches: true))
        XCTAssertFalse(slot.showsBlockedNote(loaded: true, attaches: false))
    }

    /// 承認前の会話で題を欄に入れるのは、欄が空のときに1回だけ（打ちかけの文を上書きしない）
    func testPrefillOnlyOnceAndOnlyWhenEmpty() {
        var slot = DMPhotoDraftSlot()
        let text = slot.prefill(current: "", title: "千本鳥居の朝")
        XCTAssertEqual(text, DMPhotoDraftRules.fallbackText(title: "千本鳥居の朝"))
        XCTAssertTrue(text?.contains("千本鳥居の朝") == true)
        XCTAssertNil(slot.prefill(current: "", title: "千本鳥居の朝"), "2回入れた")
        XCTAssertTrue(slot.saysTitleAdded(current: text ?? "", title: "千本鳥居の朝"))
        var typed = DMPhotoDraftSlot()
        XCTAssertFalse(typed.saysTitleAdded(current: "こんにちは", title: "千本鳥居の朝"), "入れていないのに入れたと言う")
        XCTAssertNil(typed.prefill(current: "こんにちは", title: "千本鳥居の朝"), "打ちかけの文を上書きした")
        XCTAssertFalse(typed.saysTitleAdded(current: "こんにちは", title: "千本鳥居の朝"))
        var untitled = DMPhotoDraftSlot()
        XCTAssertNil(untitled.prefill(current: "", title: ""), "題の無い写真で空の「」を入れた")
    }

    /// 焦点を移すのは開いた直後の1回だけ
    func testFocusOnce() {
        var slot = DMPhotoDraftSlot()
        XCTAssertTrue(slot.focusOnce())
        XCTAssertFalse(slot.focusOnce())
    }
}
