import XCTest
@testable import JourneyPhoto

/// ホームの写真と写真の全画面で押したいいね・保存を、ログインのあとに済ませる（`SignInReactions`・2026-12-22）
@MainActor
final class SignInReactionsTests: XCTestCase {

    private let favorites = FavoritesStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    private let saved = SavedPhotosStore(defaults: UserDefaults(suiteName: UUID().uuidString)!)
    private let counts = LikeCountStore()
    private let toasts = ToastCenter()
    private var sent: [String] = []

    private func perform(_ followUp: SignInFollowUp, me: String = "me", error: Error? = nil) async {
        await SignInReactions.perform(
            followUp, me: me, favorites: favorites, savedPhotos: saved, likeCounts: counts, toasts: toasts,
            like: { id in
                self.sent.append("like:\(id)")
                if let error { throw error }
                return SocialService.LikeResult(liked: true, likes: 3)
            },
            save: { id in
                self.sent.append("save:\(id)")
                if let error { throw error }
            })
    }

    // MARK: - いつ渡すか

    /// 一覧を読み終わるまで待つ（先に送ると、いいね済みかどうか分からない）。渡すのは1回だけ
    func testWaitsForTheListsThenRunsOnce() async {
        let reactions = SignInReactions()
        var ran: [SignInFollowUp] = []
        XCTAssertNil(reactions.handOver(.like(photoId: "p1"), me: "me"), "読み終わる前に送った")
        await reactions.listsRead(for: "me") { followUp, _ in ran.append(followUp) }?.value
        XCTAssertEqual(ran, [.like(photoId: "p1")])
        XCTAssertNil(reactions.listsRead(for: "me") { _, _ in XCTFail("2回送った") })
    }

    /// 一覧のほうが先に読み終わっても取りこぼさない
    func testRunsWhenTheListsWereReadFirst() async {
        let reactions = SignInReactions()
        var ran: [SignInFollowUp] = []
        reactions.listsRead(for: "me") { followUp, _ in ran.append(followUp) }
        await reactions.handOver(.save(photoId: "p1"), me: "me")?.value
        XCTAssertEqual(ran, [.save(photoId: "p1")])
    }

    /// 別の人の回には渡さない。前の人の「読み終えた」でも走らせない
    func testNeverRunsForSomeoneElse() {
        let reactions = SignInReactions()
        reactions.handOver(.like(photoId: "p1"), me: "a")
        XCTAssertNil(reactions.listsRead(for: "b") { _, _ in }, "A さんのいいねを B さんで付けた")
        XCTAssertNil(reactions.listsRead(for: "a") { _, _ in }, "捨てた続きが戻ってきた")

        XCTAssertNil(reactions.handOver(.like(photoId: "p2"), me: "b"), "A さんの一覧で決めた")
        reactions.signedOut()
        XCTAssertNil(reactions.listsRead(for: "b") { _, _ in }, "ログアウトのあとも続きが残っている")
        reactions.signedOut()
        XCTAssertNil(reactions.handOver(.like(photoId: "p3"), me: "b"), "ログアウトの前の「読み終えた」で走った")
        XCTAssertNil(reactions.handOver(.like(photoId: "p3"), me: nil))
    }

    // MARK: - 済ませ方

    func testLikesAndSavesThePressedPhoto() async {
        favorites.use(userId: "me")
        saved.use(userId: "me")
        await perform(.like(photoId: "p1"))
        await perform(.save(photoId: "p2"))
        XCTAssertEqual(sent, ["like:p1", "save:p2"])
        XCTAssertTrue(favorites.contains("p1"))
        XCTAssertEqual(counts.entry(for: "p1")?.count, 3)
        XCTAssertFalse(counts.isSending("p1"))
        XCTAssertTrue(saved.contains("p2"))
        XCTAssertEqual(toasts.current?.text, "保存しました", "ホームの札に保存の印は無いので、知らせが要る")
    }

    /// 前からいいね・保存済みなら何も送らず、外しもしない
    func testNeverRemovesWhatIsAlreadyThere() async {
        favorites.use(userId: "me")
        saved.use(userId: "me")
        favorites.set("p1", favorite: true)
        saved.set("p1", saved: true)
        await perform(.like(photoId: "p1"))
        await perform(.save(photoId: "p1"))
        XCTAssertEqual(sent, [])
        XCTAssertTrue(favorites.contains("p1"))
        XCTAssertTrue(saved.contains("p1"))
    }

    /// 控えがまだ別の人のものなら送らない
    func testDoesNotWriteIntoAnotherPersonsStore() async {
        favorites.use(userId: "other")
        saved.use(userId: nil)
        await perform(.like(photoId: "p1"))
        await perform(.save(photoId: "p1"))
        XCTAssertEqual(sent, [])
        XCTAssertFalse(favorites.contains("p1"))
        XCTAssertFalse(saved.contains("p1"))
    }

    /// 消えた写真: 付いたように見せず、断られたと知らせる
    func testMissingPhotoIsRolledBack() async {
        favorites.use(userId: "me")
        saved.use(userId: "me")
        let gone = APIError.server(status: 404, message: "写真が見つかりません")
        await perform(.like(photoId: "gone"), error: gone)
        XCTAssertFalse(favorites.contains("gone"))
        XCTAssertEqual(toasts.current?.kind, .failure)
        toasts.dismiss()
        await perform(.save(photoId: "gone"), error: gone)
        XCTAssertFalse(saved.contains("gone"))
        XCTAssertEqual(toasts.current?.kind, .failure)
    }

    /// 押した頼みは、登録の側で開き直しても続きを持っている
    func testRequestCarriesTheFollowUp() {
        let ask = SignInPrompt.request(SignInPrompt.like, signUpReason: SignInPrompt.likeSignUp,
                                       followUp: .like(photoId: "p1"), userId: nil, isResolving: false)
        XCTAssertEqual(ask.map(SignInPromptOpening.opened(from:))?.followUp, .like(photoId: "p1"))
    }
}
