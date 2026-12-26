import Amplify
import AWSCognitoAuthPlugin
import XCTest
@testable import JourneyPhoto

/// 確認コードを入れる前にアプリが終わっても、開き直したら確認コードの画面から続ける（`SignUpResume`・2026-12-26）
@MainActor
final class SignUpResumeTests: XCTestCase {

    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(UUID().uuidString)")
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!
    private let email = "hanako@example.com"

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// アプリを開き直した形（置き場を作り直すと、覚えは端末のファイルだけ）
    private func relaunched() -> SignUpResumeStore { SignUpResumeStore(root: root) }

    private nonisolated static func fail(_ error: AWSCognitoAuthError?) throws {
        if let error { throw AuthError.service("", "", error) }
    }

    private func auth(confirm: AWSCognitoAuthError? = nil, resend: AWSCognitoAuthError? = nil,
                      signUp: AWSCognitoAuthError? = nil) -> AuthStore {
        let auth = AuthStore(gateway: AuthStoreGateway(
            isSignedIn: { false }, currentUserId: { "u1" }, currentUsername: { "id-1" }, isSessionExpired: { false },
            signOut: { .signedOut }, deleteUser: {}, latch: .forTesting(),
            signIn: { _, _ in true },
            signUp: { _, _ in try Self.fail(signUp); return "id-1" },
            confirmSignUp: { _, _ in try Self.fail(confirm) },
            resendSignUpCode: { _ in try Self.fail(resend) }))
        auth.trailDefaults = defaults
        auth.signInHistory = SignInHistory(defaults: defaults)
        auth.signUpResume = relaunched()
        return auth
    }

    private func signedUp() async {
        _ = await auth().signUp(email: " \(email) ", password: "Secret-1234")
    }

    // MARK: 続ける

    /// 登録してアプリが終わり、開き直すと、同じ登録の確認コードの画面から始まる
    func testRelaunchContinuesAtTheCode() async throws {
        await signedUp()
        let resume = try XCTUnwrap(relaunched().current(), "開き直すと、登録の続きが無い")
        XCTAssertEqual(resume.email, email)
        XCTAssertEqual(resume.username, "id-1")
        // ログインの側を頼まれても同じ
        for entry in [SignInEntry.signUp, .signIn] {
            let start = SignInView.Start(entry: entry, resume: resume)
            XCTAssertEqual(start.mode, .signUp)
            XCTAssertEqual(start.codeSentAt, resume.codeSentAt, "送り直しの待ち時間が続きから数えられない")
            XCTAssertNotNil(start.notice, "続きだと言っていない")
        }
    }

    func testNothingToContinueOpensTheAskedSide() {
        XCTAssertNil(relaunched().current())
        XCTAssertEqual(SignInView.Start(entry: .signUp, resume: nil).mode, .signUp)
        XCTAssertEqual(SignInView.Start(entry: .signIn, resume: nil).mode, .signIn)
        XCTAssertNil(SignInView.Start(entry: .signIn, resume: nil).notice)
    }

    /// 時計を戻した端末で、送り直しの待ち時間が終わらなくならない
    func testClockTurnedBackDoesNotBlockResend() {
        let now = Date()
        let resume = SignUpResume(email: email, username: "id-1", codeSentAt: now.addingTimeInterval(3600))
        XCTAssertNil(SignInView.Start(entry: .signUp, resume: resume, now: now).codeSentAt)
    }

    // MARK: 残す物

    /// パスワードは端末に残さない。残すのはメールと登録の ID と時刻だけで、UserDefaults にはメールを書かない
    func testPasswordIsNotKept() async throws {
        await signedUp()
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: try XCTUnwrap(files.first)))
        XCTAssertEqual(Set(try XCTUnwrap(object as? [String: Any]).keys), ["email", "username", "codeSentAt"])
        XCTAssertFalse(defaults.dictionaryRepresentation().description.contains(email))
    }

    // MARK: 消す

    /// 24時間で切れ、ファイルも消える。直前までは続けられる
    func testExpiresAfterADay() async throws {
        let sent = Date()
        relaunched().remember(email: email, username: "id-1", now: sent)
        XCTAssertNotNil(relaunched().current(now: sent.addingTimeInterval(PendingVerification.ttl - 1)))
        XCTAssertNil(relaunched().current(now: sent.addingTimeInterval(PendingVerification.ttl)))
        XCTAssertNil(relaunched().current(now: sent), "期限を過ぎたのに、端末に残っている")
    }

    func testVerifiedSignUpIsForgotten() async {
        await signedUp()
        let done = await auth().confirmSignUp(username: "id-1", code: "482913")
        XCTAssertTrue(done)
        XCTAssertNil(relaunched().current())
    }

    /// 同じメールの別のアカウントが確認済み。どのコードも通らない
    func testAlreadyRegisteredElsewhereIsForgotten() async {
        await signedUp()
        _ = await auth(confirm: .aliasExists).confirmSignUp(username: "id-1", code: "482913")
        XCTAssertNil(relaunched().current())
    }

    /// 違うコード、期限切れ、圏外では残す（もう一度アプリが終わっても続けられる）
    func testFailedCodesKeepTheContinuation() async {
        await signedUp()
        for error in [AWSCognitoAuthError.codeMismatch, .codeExpired, .network, .limitExceeded] {
            _ = await auth(confirm: error).confirmSignUp(username: "id-1", code: "000000")
            XCTAssertEqual(relaunched().current()?.username, "id-1", "\(error)")
        }
    }

    /// Apple や Google、ほかのメールで入った回も消える
    func testSigningInForgets() async {
        await signedUp()
        await auth().signIn(email: "other@example.com", password: "x")
        XCTAssertNil(relaunched().current())
    }

    /// 別のメールで登録し直したら、続きは新しいほうだけ。登録できなかった回は前の続きを残す
    func testAnotherSignUpReplaces() async {
        relaunched().remember(email: "old@example.com", username: "old")
        _ = await auth(signUp: .invalidPassword).signUp(email: email, password: "x")
        XCTAssertEqual(relaunched().current()?.username, "old")
        await signedUp()
        XCTAssertEqual(relaunched().current()?.email, email)
        XCTAssertEqual(relaunched().current()?.username, "id-1")
    }

    // MARK: 送り直す

    /// 送り直せたら、期限を新しいコードから数え直す
    func testResendExtends() async throws {
        let old = Date().addingTimeInterval(-3600 * 23)
        relaunched().remember(email: email, username: "id-1", now: old)
        let sent = await auth().resendSignUpCode(username: "id-1", email: email)
        XCTAssertTrue(sent)
        XCTAssertGreaterThan(try XCTUnwrap(relaunched().current()).codeSentAt, old.addingTimeInterval(3600))
    }

    /// 確認済み・消えた登録と分かったら消す。圏外と回数の上限では消さない。ほかの登録の答えでは消さない
    func testResendForgetsOnlyUnusableSignUps() async {
        await signedUp()
        for error in [AWSCognitoAuthError.network, .limitExceeded] {
            _ = await auth(resend: error).resendSignUpCode(username: "id-1", email: email)
            XCTAssertNotNil(relaunched().current(), "\(error)")
        }
        _ = await auth(resend: .userNotFound).resendSignUpCode(username: "id-2", email: "b@example.com")
        XCTAssertNotNil(relaunched().current(), "別の登録の答えで消した")
        _ = await auth(resend: .invalidParameter).resendSignUpCode(username: "id-1", email: email)
        XCTAssertNil(relaunched().current())
    }

    /// 送り直しで分かった使えない登録に、パスワードの決まりなどの意味の通らない文を出さない
    func testUnusableSignUpNotice() {
        XCTAssertEqual(SignInRecovery.notice(forUnusable: .invalidParameter), SignInRecovery.alreadyConfirmedNotice)
        XCTAssertEqual(SignInRecovery.notice(forUnusable: .userNotFound), SignInRecovery.unusableSignUpNotice)
    }

    /// その文は読み上げでも伝える（ログインの欄へ画面が替わるため）
    func testUnusableSignUpIsAnnounced() {
        var spoken: [String] = []
        let shown = SignInView.unusableNotice(for: .invalidParameter) { spoken.append($0) }
        XCTAssertEqual(spoken, [shown])
        XCTAssertEqual(shown, SignInRecovery.alreadyConfirmedNotice)
    }

    /// 送り直せず、前のコードで続ける回も覚える。期限は前に送ったときから数え、延ばさない
    func testEarlierCodeIsRememberedWithoutExtending() throws {
        let now = Date()
        let sent = now.addingTimeInterval(-3600 * 23)
        let pending = PendingVerificationStore(defaults: defaults)
        relaunched().rememberEarlierCode(email: email, in: pending, now: now)
        XCTAssertNil(relaunched().current(now: now), "登録の控えが無いのに続きを作った")
        pending.remember(email: email, username: "id-1", now: sent)
        relaunched().rememberEarlierCode(email: email, in: pending, now: now)
        let resume = try XCTUnwrap(relaunched().current(now: now), "アプリが終わると、前のコードで続けられない")
        XCTAssertEqual(resume.username, "id-1")
        XCTAssertEqual(resume.codeSentAt.timeIntervalSince(sent), 0, accuracy: 0.01)
        XCTAssertNil(relaunched().current(now: now.addingTimeInterval(3600)), "期限が延びた")
    }

    // MARK: 出口

    /// 続きから開いた画面は、開いた元の「閉じる」「戻る」のあるバーを残し、払って閉じられ、ログインの欄へも行ける。
    /// いま登録した本人の画面は今までどおり（バーを隠し、左上の丸だけ）
    func testResumedCodeScreenKeepsItsExits() {
        let resumed = SignInView.CodeExits(resumed: true)
        XCTAssertTrue(resumed.bar, "画面いっぱいで開くと、閉じる口が無い")
        XCTAssertTrue(resumed.signInLine, "マイページで、ログインの欄へ行けない")
        XCTAssertFalse(resumed.backButton, "戻るが2つ並ぶ")
        XCTAssertEqual(resumed.swipe, .close)
        let fresh = SignInView.CodeExits(resumed: false)
        XCTAssertFalse(fresh.bar)
        XCTAssertTrue(fresh.backButton)
        XCTAssertFalse(fresh.signInLine)
        XCTAssertEqual(fresh.swipe, .hold)
    }

    // MARK: ほかに開いているログインの画面（マイページのタブとシートなど）

    /// 確認が済んだら、メールを入れたログインの欄へ
    func testOtherScreenFollowsVerification() async {
        await signedUp()
        let auth = auth()
        XCTAssertEqual(auth.signUpResume.follow(showing: "id-1", acting: false), .stay, "終わっていないのに動いた")
        _ = await auth.confirmSignUp(username: "id-1", code: "482913")
        XCTAssertEqual(auth.signUpResume.follow(showing: "id-1", acting: false), .signIn(verifiedEmail: email))
        XCTAssertEqual(auth.signUpResume.follow(showing: "id-1", acting: true), .stay, "確かめている本人の画面を動かした")
        XCTAssertEqual(auth.signUpResume.follow(showing: nil, acting: false), .stay)
        XCTAssertEqual(auth.signUpResume.follow(showing: "id-2", acting: false), .stay)
    }

    /// やめた・ログインした・使えない登録だった回もログインの欄へ（メールは入れない）
    func testOtherScreenFollowsLeaving() async {
        for leave in [{ $0.signUpResume.forget() },
                      { await $0.signIn(email: "b@example.com", password: "x") }] as [@MainActor (AuthStore) async -> Void] {
            await signedUp()
            let auth = auth()
            await leave(auth)
            XCTAssertEqual(auth.signUpResume.follow(showing: "id-1", acting: false), .signIn(verifiedEmail: nil))
        }
        await signedUp()
        let auth = auth(resend: .userNotFound)
        _ = await auth.resendSignUpCode(username: "id-1", email: email)
        XCTAssertEqual(auth.signUpResume.follow(showing: "id-1", acting: false), .signIn(verifiedEmail: nil))
    }

    /// 別の登録に替わったら、その続きへ。送り直しただけ（同じ登録）では動かさない
    func testOtherScreenFollowsAnotherSignUp() throws {
        let store = relaunched()
        store.remember(email: "old@example.com", username: "old")
        store.remember(email: "old@example.com", username: "old")
        XCTAssertEqual(store.follow(showing: "old", acting: false), .stay)
        store.remember(email: email, username: "id-1")
        XCTAssertEqual(store.follow(showing: "old", acting: false), .resume(try XCTUnwrap(store.current())))
        XCTAssertEqual(store.follow(showing: "id-1", acting: false), .stay)
    }

    // MARK: 登録のあとの続き（#1084）と合わせて

    /// 開き直してホームの札から入り、コードのあとログインすると、押した札の画面へ進む
    func testCardContinuesAfterResumedSignUp() async {
        await signedUp()
        let auth = auth()
        let next = SignUpNextStep()
        next.remember(.post)
        _ = await auth.confirmSignUp(username: "id-1", code: "482913")
        XCTAssertNil(auth.userId, "パスワードが無いのにログインした")
        XCTAssertEqual(next.waiting, .post, "コードのあとの、ログインの前に続きを忘れた")
        await auth.signIn(email: email, password: "Secret-1234")
        XCTAssertEqual(next.take(previous: nil, userId: auth.userId), .post)
    }
}
