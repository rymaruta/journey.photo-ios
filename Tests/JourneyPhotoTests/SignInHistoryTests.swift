import XCTest
@testable import JourneyPhoto

/// ログインの画面を開く側（`SignInHistory`・2026-12-22）: この端末でログインしたことが無い人は登録の側
@MainActor
final class SignInHistoryTests: XCTestCase {

    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private var history: SignInHistory { SignInHistory(defaults: defaults) }

    private func store(signedIn: Bool, userId: String? = "u1") -> AuthStore {
        let auth = AuthStore(gateway: AuthStoreGateway(
            isSignedIn: { signedIn },
            currentUserId: {
                guard let userId else { throw URLError(.notConnectedToInternet) }
                return userId
            },
            currentUsername: { "name-u1" },
            isSessionExpired: { false },
            signOut: { .signedOut },
            deleteUser: {},
            latch: .forTesting()
        ))
        auth.trailDefaults = defaults
        auth.signInHistory = history
        return auth
    }

    func testFirstTimerOpensOnSignUp() async {
        let auth = store(signedIn: false)
        await auth.restore()
        XCTAssertNil(auth.userId)
        XCTAssertEqual(history.entry, .signUp, "入れたばかりの人に「ログイン」の側で開く")
    }

    /// ログイン中の人に印が付き、ログアウトしても残る
    func testSignedInStaysMarkedAfterSignOut() async {
        let auth = store(signedIn: true)
        await auth.restore()
        XCTAssertEqual(history.entry, .signIn)
        await auth.signOut()
        XCTAssertNil(auth.userId)
        XCTAssertEqual(history.entry, .signIn, "ログアウトで印が消えた")
    }

    /// 退会したら登録の側へ。ログインの記録が残っていても、次の起動で付け直さない
    func testDeletedAccountOpensOnSignUpEvenAfterRelaunch() async throws {
        let auth = store(signedIn: true)
        await auth.restore()
        try await auth.deleteCognitoUser()
        XCTAssertEqual(history.entry, .signUp)
        XCTAssertNotNil(ExitTrail.session(defaults: defaults), "下ごしらえ: 前に使った跡が残っている")
        await store(signedIn: false).restore()
        XCTAssertEqual(history.entry, .signUp, "退会した人に、前の跡から印を付け直した")
    }

    /// 印の無い版から上げた人: いまログアウト中でも、前に使った跡があればログインの側
    func testEarlierUseIsAdoptedOnLaunch() async {
        ExitTrail.keepSignOut(.user, defaults: defaults)
        await store(signedIn: false).restore()
        XCTAssertEqual(history.entry, .signIn)
    }

    /// 人ごとのいいねの控え（1件も無くても同期が書く）も跡。ログインしていない人の控えは跡ではない
    func testOnlyAccountFavoritesCountAsEarlierUse() {
        let favorites = FavoritesStore(defaults: defaults)
        favorites.use(userId: nil)
        favorites.set("p1", favorite: true)
        history.adoptEarlierUse()
        XCTAssertEqual(history.entry, .signUp, "ログインしていない人の控えで「使ったことがある」とした")
        XCTAssertNil(defaults.object(forKey: SignInHistory.key), "跡が無い回に「無い」と書いた（控えを読めない起動で固まる）")

        favorites.use(userId: "u1")
        favorites.replace(with: [], for: "u1")
        history.adoptEarlierUse()
        XCTAssertEqual(history.entry, .signIn)
    }

    /// 端末に残すのは真偽だけ
    func testKeepsOnlyABool() {
        history.noteSignedIn()
        XCTAssertEqual(defaults.object(forKey: SignInHistory.key) as? Bool, true)
    }

    /// 確認コード待ちの人が、登録の側からメールとパスワードだけで進んでも、前に入れた名前が残る
    func testSigningUpAgainWithoutNameKeepsThePendingName() {
        let pending = PendingVerificationStore(defaults: defaults)
        pending.remember(email: "taro@example.com", username: "old", displayName: "たろう")
        pending.remember(email: "Taro@example.com ", username: "new", displayName: "")
        XCTAssertEqual(pending.username(for: "taro@example.com"), "new", "確認コードは新しい登録に送られている")
        XCTAssertEqual(pending.displayName(for: "taro@example.com"), "たろう")
        pending.remember(email: "taro@example.com", username: "new2", displayName: "じろう")
        XCTAssertEqual(pending.displayName(for: "taro@example.com"), "じろう")
    }
}
