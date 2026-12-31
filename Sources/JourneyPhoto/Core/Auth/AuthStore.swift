import Foundation
// Linux では URLCache が別モジュールに居る（iOS では何も起きない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
// `ObservableObject` と `@Published` は Combine のもの。SwiftUI を読む
// ファイルは再輸出で使えるが、ここは読んでいないので明示する
import Combine
import Amplify
import AWSCognitoAuthPlugin

/// ログイン状態を画面に配る。
@MainActor
final class AuthStore: ObservableObject {

    enum State: Equatable {
        case unknown
        case signedOut
        case signedIn(userId: String)
    }

    @Published private(set) var state: State = .unknown {
        // 自分の顔は「無い」を覚えない（顔写真を入れた直後に頭文字のまま残らない・`FaceImage.setOwner`）。
        // サーバーの AI への同意も今の人のものを見る（札 #826・`AIServerConsent.userChanged`）。
        // 送れなかったメッセージの箱も今の人のものに替える（会話の画面が開くより先に・`DMOutbox.userChanged`）
        didSet {
            guard oldValue != state else { return }
            // この端末でログインしたことがある（ログインの画面を開く側・`SignInHistory`）
            if userId != nil {
                signInHistory.noteSignedIn()
                // どの入り方でも、入れたら登録の続きは要らない（Apple・Google で入った回も）
                signUpResume.forget()
            }
            FaceImage.setOwner(userId: userId)
            AIServerConsent.userChanged(to: userId)
            PhotoPlaceConsent.shared.use(userId: userId)
            DMOutbox.shared.userChanged(to: userId, mayReturn: signedOutByExpiry || isSignedOutUncertain)
            // 送れていない旅行プランの直しも同じ（`TripPlanUnsentCenter`）
            TripPlanUnsentCenter.shared.userChanged(to: userId, mayReturn: signedOutByExpiry || isSignedOutUncertain)
        }
    }
    @Published var errorMessage: String?
    @Published private(set) var isWorking = false
    /// 管理者か（ID トークンの `cognito:groups` に admin）。**メニューの「管理」の
    /// 出し分けだけ**に使う——権限の判断はサーバーがする（`IdTokenClaims`）
    @Published private(set) var isAdmin = false
    /// 自分のプロフィールを**画面の外から**書き換えた回数（ログイン直後の表示名など）。
    /// マイページは `.task(id: userId)` で1度しか読まないので、同時に走った読み込みが
    /// 先に返ると名前の無い古い値のまま残る。これが増えたら読み直す
    @Published private(set) var profileRevision = 0

    func noteProfileChanged() { profileRevision += 1 }

    var userId: String? {
        if case .signedIn(let id) = state { return id }
        return nil
    }

    /// まだ分かっていない（起動直後の確認中）。
    ///
    /// **`userId == nil` だけで判断しない。** 確認が終わる前に
    /// 「ログインしてください」を出すと、ログイン済みの人にも一瞬それが
    /// 見える（Web 側の「確かめられなかった回に案内を出さない」と同じ話）。
    var isResolving: Bool { state == .unknown }

    /// ログアウトの扱いだが、**本当にログアウトしたかは分からない**
    /// （起動時に Amplify はログイン中と答えたのに、本人の ID が取れなかった）。
    /// 通知の宛先はこの回に触らない——触ると、圏外で起動しただけの人の端末を
    /// APNs から外してしまう
    private(set) var isSignedOutUncertain = false
    /// 直近のログアウトが**期限切れ**によるものか（本人が押したのではない）。
    /// 期限切れは同じ人がすぐ入り直すことが多いので、裏で送っていたストーリーの
    /// 残りを捨てない（`StoryUploadCenter`）——別の人が入れば `userChanged` が捨てる。
    ///
    /// 🔴 **端末に残す。** メモリだけだと、期限切れのあとアプリを終了して開き直した回が「本人が押した」と同じになり、
    /// 送れなかったストーリーが消えた。下ろすのは、本人が押したログアウト・退会・誰かのログイン
    private(set) var signedOutByExpiry: Bool {
        get { trailDefaults.bool(forKey: Self.signedOutByExpiryKey) }
        set {
            if newValue {
                trailDefaults.set(true, forKey: Self.signedOutByExpiryKey)
            } else {
                trailDefaults.removeObject(forKey: Self.signedOutByExpiryKey)
            }
        }
    }
    private static let signedOutByExpiryKey = "journey-photo-signed-out-by-expiry"

    private var expiryObserver: NSObjectProtocol?
    private var deletionObserver: NSObjectProtocol?

    /// 退会の途中で止まったアカウント（サーバーのデータは消え、Cognito の利用者が残っている）。
    /// 立ったら画面の根が「退会の手続きが途中です」を出す（`JourneyPhotoApp`）
    @Published private(set) var deletionPending = false
    /// その残りを済ませている最中か（知らせを出し直さない・二重に走らせない）
    @Published private(set) var isFinishingDeletion = false
    /// 残りを済ませられなかった理由（もう一度押してもらう）
    @Published private(set) var deletionFailure: String?
    /// Cognito に頼む口（試験で差し替える）
    private let gateway: AuthStoreGateway
    /// 期限切れのログアウトを走らせている最中か（`expireSession`）
    private var isExpiring = false
    /// 本人が押したログアウトを走らせている最中か（`startSigningOut`）。
    ///
    /// 🔴 **2026-10-07 判断: 印は画面ではなくここに持つ。** メニュー（`SiteMenuView`）は
    /// 押すと先に閉じる作りで、画面の `@State` では2発目を止められなかった
    /// （閉じる動きの間にもう一度押せて、通知の宛先外しとログアウトが2本走る）。
    /// 設定（`SettingsView`）も同じ印を見る——どこから押しても1本だけ
    @Published private(set) var isSigningOut = false
    /// サインアウト・退会で空にする通信の控え。`APIClient`（既定の設定）と
    /// `AsyncImage` はどちらも `URLCache.shared` を使う（試験で差し替える）
    var responseCache: URLCache = .shared
    /// 起動の確かめ（通信）を待つ上限の秒数（`launchCheck`。試験で短くする）
    var launchCheckLimit: Double = 3
    /// ログアウトした時と道を残す置き場（`ExitTrail.keepSignOut`・札 #617。試験で差し替える）
    var trailDefaults: UserDefaults = .standard
    /// サーバーの AI への同意の置き場（`AIServerConsent`。ログアウト・退会でその人の分を消す。試験で差し替える）
    var consentDefaults: UserDefaults = .standard
    /// 探すの「AI に頼む」の履歴の置き場（`AskHistoryStore`。ログアウトでその人の分を消す。試験で差し替える）
    var askHistoryDefaults: UserDefaults = .standard
    /// ログイン画面の Apple・Google のボタンの前回の答え（`ExternalSignInMemory`。ログアウト・退会で消す。試験で差し替える）
    var externalSignInMemory = ExternalSignInMemory()
    /// この端末でログインしたことがあるかの印（ログアウトでは残し、退会で外す。試験で差し替える）
    var signInHistory = SignInHistory()
    /// 確認コード待ちの登録の続き（アプリが終わっても続けられるように・`SignUpResumeStore`。試験で差し替える）
    var signUpResume = SignUpResumeStore.shared

    /// UI テストの見本の通信（`-JPPreviewLocalBackend`）のときだけ見本の認証（`PreviewBackend.authGateway`・Debug のみ）
    init(gateway: AuthStoreGateway = PreviewBackend.authGateway ?? .live) {
        // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）
        defer { PerfRecorder.shared.event("AuthStore.init") }   // 作り終えた時刻（始めは1つ前の出来事から読む）
        self.gateway = gateway
        // ログインの期限切れ（`AuthGateway.idToken`）を受けてログアウトに倒す
        expiryObserver = NotificationCenter.default.addObserver(
            forName: .authSessionExpired, object: nil, queue: .main
        ) { [weak self] note in
            // どの道で切れたか（`AuthGateway.announceSessionExpired`）。添えられていなければトークンの道
            let raw = note.userInfo?[AuthGateway.sessionExpiredCauseKey] as? String
            let cause = raw.flatMap(ExitTrail.SignOutCause.init(rawValue:)) ?? .expiredToken
            let detail = note.userInfo?[AuthGateway.sessionExpiredDetailKey] as? String
            Task { @MainActor in await self?.expireSession(cause: cause, detail: detail) }
        }
        deletionObserver = NotificationCenter.default.addObserver(
            forName: .accountDeletionPending, object: nil, queue: .main
        ) { [weak self] note in
            // 鍵の人の添えられていない知らせは受けない（誰の 410 か分からない）
            guard let gone = note.userInfo?[AuthGateway.accountGoneUserIdKey] as? String else { return }
            Task { @MainActor in self?.noteDeletionPending(userId: gone) }
        }
    }

    /// どこかの口が退会済み（410）だった（`APIClient.attempt`）。
    ///
    /// 🔴 **410 を受けた鍵の人が、いまログイン中の人と同じときだけ立てる（2026-10-21 判断）。**
    /// 前の人の要求の 410 が、ログアウトして別の人が入ったあとに届くことがある——
    /// 人を見ずに立てると、**生きている別の人**に「退会の手続きが途中です」が出て、
    /// 「完了する」でその人のアカウントを消してしまう。未ログインでも立てない。
    /// もう立っている・済ませている最中は何もしない（画面の口が一斉に 410 になっても1回）
    func noteDeletionPending(userId gone: String) {
        guard let current = userId, current == gone else { return }
        guard !deletionPending, !isFinishingDeletion, !isDeletingFromScreen else { return }
        deletionPending = true
    }

    /// 退会の画面（`DeleteAccountView`）が退会を走らせてから閉じるまでか。
    ///
    /// 🔴 **2026-10-21 判断: この間は 410 の知らせを受けない。** 退会の画面はサーバーのデータを
    /// 消したあと Cognito を消す。Cognito だけ落ちると、画面は自分で「もう一度押してください」を
    /// 出して押し直しを待つ——その間に別の口が 410 を受けて「退会の手続きが途中です」も立つと、
    /// 画面とアラートの両方に「完了する」が出る。画面が閉じたあとの 410 は今までどおり受ける
    /// （画面を閉じて残ったアカウントは、次の 410 でアラートが拾う）
    private(set) var isDeletingFromScreen = false

    /// 退会の画面が退会を始めた（`true`）・閉じた（`false`）
    func setDeletingFromScreen(_ active: Bool) {
        isDeletingFromScreen = active
    }

    /// 「退会の手続きが途中です」の「完了する」。**門は押したその場で閉じる**
    /// （Task の中で閉じると、描き直しの前に2回押せて2本走る——`DeleteAccountView` と同じ）
    func startFinishingDeletion(deleteServerData: @escaping @MainActor () async throws -> Void,
                                releaseDevice: @escaping @MainActor () async -> Void) {
        guard deletionPending, !isFinishingDeletion else { return }
        isFinishingDeletion = true
        Task { await finishPendingDeletion(deleteServerData: deleteServerData, releaseDevice: releaseDevice) }
    }

    /// 退会の途中で止まったアカウントの残りを済ませる。
    ///
    /// 🔴 **サーバーの退会（`DELETE /user/account`）からやり直す。** 410 は墓石が書けた
    /// ことしか言わない——墓石の後の掃除（フォロー・お知らせ・いいねなど）が途中で
    /// 切れた回もある。Cognito だけ消すと、その残りを消せる人がいなくなる。サーバーは
    /// やり直しを想定している（`account.ts` の `deleteAccount`——済んだ分は飛ばし、
    /// 残りを消す）。落ちたら Cognito に進まない（もう一度押してもらう）。
    /// そのあと退会の後半（`completeAccountDeletion`）を走らせる。
    ///
    /// - Parameters:
    ///   - deleteServerData: サーバーの退会（`AccountService.deleteAccount`）
    ///   - releaseDevice: 端末の通知の宛先の後片付け（`PushCenter.signingOut(accountDeleted:)`）
    func finishPendingDeletion(deleteServerData: @MainActor () async throws -> Void,
                               releaseDevice: @MainActor () async -> Void,
                               localDefaults: UserDefaults = .standard) async {
        guard deletionPending else { isFinishingDeletion = false; return }
        isFinishingDeletion = true
        deletionFailure = nil
        defer { isFinishingDeletion = false }
        // **消す前に控える**（消したあとは誰だったか分からない）
        let id = userId
        let username = try? await gateway.currentUsername()
        do {
            try await deleteServerData()
        } catch {
            deletionFailure = L("アカウントの削除を完了できませんでした。通信できる所でもう一度お試しください",
                                "Couldn't finish deleting your account. Please try again with a connection.")
            return
        }
        await releaseDevice()
        do {
            try await completeAccountDeletion(userId: id, username: username, localDefaults: localDefaults)
            deletionPending = false
        } catch {
            deletionFailure = L("アカウントの削除を完了できませんでした。通信できる所でもう一度お試しください",
                                "Couldn't finish deleting your account. Please try again with a connection.")
        }
    }

    /// ログインの期限が切れた。**ログイン中の見た目のまま何もできない**状態を作らない
    ///
    /// 🔴 **何通来ても1回だけ走らせる。** 画面の口が一斉に 401 になると、期限切れの
    /// 知らせが同時に何通も届く。`userId` を見るだけだと、1本目がログアウトを待って
    /// いる間（まだ `.signedIn`）に2本目も通り、ログアウトが並んで走っていた。
    /// 印は**最初の await より前に**立てる（MainActor の上なので、ここまでは割り込まれない）
    ///
    /// - Parameters:
    ///   - cause: どの道で切れたか（端末の中の記録だけに使う・`ExitTrail.keepSignOut`・札 #617）
    ///   - detail: エラーの種類・口の形（人の情報は入れない）
    func expireSession(cause: ExitTrail.SignOutCause = .expiredToken, detail: String? = nil) async {
        // 本人が押したログアウトの途中なら任せる（重なると「期限切れ」として終わり、積んだ画面や送りかけの物が残った）
        guard userId != nil, !isExpiring, !isSigningOut else { return }
        isExpiring = true
        defer { isExpiring = false }
        await signOut(byExpiry: true, cause: cause, detail: detail)
        errorMessage = L("ログインの期限が切れました。もう一度ログインしてください。",
                         "Your session has expired. Please sign in again.")
    }

    /// 起動時に一度。**「確かめられなかった」と「ログインしていない」を
    /// 混ぜない**——圏外なだけの人をログイン画面に飛ばさないため、
    /// 判定できない回は `.unknown` のままにする。
    func restore() async {
        #if DEBUG
        // **絵を撮るためだけの、鍵を持たないログイン**（Debug のみ・owner 承認済み）。
        //
        // CI の巡回はログインしない（資格情報が無い）ので、マイページは
        // **実機の絵を1枚も撮れていなかった**——`docs/MOCK_PARITY.md` が
        // その1画面だけ ❌ にしていた理由。
        //
        // ここで入れるのは**利用者 ID だけ**で、トークンは1つも作らない:
        //
        //  - 公開の写真から「この人のぶん」を選り分ける画面（作品の格子・
        //    訪問した国・数え）は**本物のデータで描かれる**
        //  - 鍵の要る口（ハイライト・行きたい場所・投稿）は 401 になり、
        //    画面はその「取れなかった」側を出す。**嘘の中身は出ない**
        //
        // **Release には入らない**（`#if DEBUG`）。TestFlight に上げる
        // ビルドは Release なので、出荷物にこの口は無い。既存の
        // `-JPSiteBaseURL`（`AppConfig`）とまったく同じ形。
        // 渡す値は公開 API が返している `userId` そのもので、資格情報ではない。
        if let previewId = PreviewSession.userId {
            state = .signedIn(userId: previewId)
            isAdmin = PreviewSession.admin
            return
        }
        #endif
        // 🔴 **前のログアウトで端末の中のログインを消せなかったなら、ログイン中に戻さない**
        // （`SignOutLatch` の「2026-10-02 判断」）。Amplify は控えが残っているので
        // 「ログイン中」と答えるが、本人はログアウトを押している。もう一度消してみて、
        // 消えても消えなくても未ログインとして始める。**消せない回が上限に達したら諦めて、
        // 印の無かった頃と同じく Amplify の答えに従う**（閉じ込めない・同じ注記）
        // 起動のときに鍵束が開いておらず、Amplify の設定を後に回した回は、開くのを待ってから確かめる
        // （`AuthGateway.configure` の「2026-11-15 判断」・札 #617）。待つ間は確認中（`.unknown`）のまま
        await gateway.prepare()
        // 印の無い版から上げた人（いまログアウト中でも、前に使っていれば「ログイン」の側で開く）
        signInHistory.adoptEarlierUse()
        if gateway.latch.isSet, !gateway.latch.giveUpIfExhausted() {
            _ = await gateway.signOut()
            ExitTrail.keepSignOut(.launchLatch, defaults: trailDefaults)
            state = .signedOut
            isAdmin = false
            return
        }
        let (check, id) = await launchCheck()
        guard check != .notSignedIn else {
            // **前の起動ではログイン中だったのに「ログインしていない」**と答えた回だけ残す（ふだんの未ログインは数えない）
            if ExitTrail.session(defaults: trailDefaults)?.signedIn == true {
                ExitTrail.keepSignOut(.launchNotSignedIn, defaults: trailDefaults)
            }
            state = .signedOut
            isAdmin = false
            return
        }
        // **期限切れは起動時に見つける。** ログイン中の見た目のまま始めない。
        // 圏外などで判定できない回は `false`（ログイン中のまま進む）。
        // **ID が取れなかった回も見る**——見ないと、期限切れなのに「本当に
        // ログアウトしたか分からない」扱いになり、通知の宛先を外さない
        if check == .expired {
            // まだ `.unknown` で `userId` が nil なので、取れた id の人の控え（AI の同意と頼みの履歴）を名指しで消す（札 #826）
            await signOut(byExpiry: true, cause: .expiredLaunch, leaving: id)
            errorMessage = L("ログインの期限が切れました。もう一度ログインしてください。",
                             "Your session has expired. Please sign in again.")
            return
        }
        if let id {
            signedOutByExpiry = false
            state = .signedIn(userId: id)
            await refreshAdmin()
        } else {
            ExitTrail.keepSignOut(.launchNoUserId, defaults: trailDefaults)
            isSignedOutUncertain = true
            state = .signedOut
            isAdmin = false
        }
    }

    /// 起動の確かめの答え
    private enum LaunchCheck { case notSignedIn, expired, signedIn }

    /// ログインしているか、期限が切れていないかと、端末の控えの人。**通信は `launchCheckLimit` 秒までしか待たない。**
    ///
    /// トークンが切れていると、確かめは Cognito への通信になる。電波が弱いと1分ほど返らず、その間はマイページも投稿も
    /// 読み込み中のままだった（2026-12-28）。待ち切れなければ、端末の控えの人でログイン中として始める（圏外の起動と同じ）。
    /// 本当に期限が切れていれば、次にトークンを取るとき（`AuthGateway.idToken`）に分かり、`expireSession` に進む。
    /// 控えにも居なければ、答えを最後まで待つ
    private func launchCheck() async -> (LaunchCheck, userId: String?) {
        let gateway = gateway
        // 別の仕事にして、待つのをやめても通信は続ける（取り直したトークンはこのあとの画面が使う）
        let asking = Task { () -> LaunchCheck in
            guard await gateway.isSignedIn() else { return .notSignedIn }
            return await gateway.isSessionExpired() ? .expired : .signedIn
        }
        let answer = await AsyncTimeout.firstWithin(seconds: launchCheckLimit) { await asking.value }
        if answer == .notSignedIn { return (.notSignedIn, nil) }
        let id = try? await gateway.currentUserId()
        if let answer { return (answer, id) }
        if id != nil { return (.signedIn, id) }
        return (await asking.value, nil)
    }

    /// ID トークンから管理者かを読み直す。**取れなければ管理を出さない**
    ///
    /// ログイン中になったことと、入った時刻（`auth_time`）も端末の記録に控える（`ExitTrail.noteSignedIn`・札 #617）。
    /// トークンが取れない回（圏外）は、前に控えた時刻を残す。
    /// 待つ間にログアウトが始まった・人が替わった回は何も書かない（「ログアウトした」の控えを「ログイン中」に戻すと、
    /// 次の起動で `launch.notSignedIn` を余分に数える）
    private func refreshAdmin() async {
        let asked = userId
        let token = try? await gateway.idToken()
        guard userId == asked, !isExpiring, !isSigningOut else { return }
        isAdmin = token.map { IdTokenClaims.isAdmin(jwt: $0) } ?? false
        let authTime = token.flatMap(IdTokenClaims.authTime(fromJWT:))
            ?? ExitTrail.session(defaults: trailDefaults)?.authTime
        ExitTrail.noteSignedIn(authTime: authTime, defaults: trailDefaults)
    }

    /// 直近の失敗の種類。**文言でも綴りでもなく、型で分岐する。**
    @Published private(set) var lastFailure: AuthFailure = .none

    /// 直近の失敗が「まだ確認していないアカウント」か。
    var lastFailureWasUnconfirmed: Bool { lastFailure == .userNotConfirmed }

    /// 直近の失敗が「もう登録されているメールアドレス」か。
    var lastFailureWasExistingAccount: Bool {
        lastFailure == .usernameExists || lastFailure == .aliasExists
    }

    func signIn(email: String, password: String) async {
        // 🔴 **「本当にログアウトしたか分からない」まま入り直すときは、先に Amplify の
        // 中の古いログインを外す。** この状態では `AuthGateway.signOut()` を呼んで
        // いないので Amplify はログイン中のままで、`signIn` は「既にログイン中」
        // （invalidState）で断り、アプリを強制終了するまで誰もログインできなかった
        // **`run` の中で外す**（二度押し止め・くるくるの内側）——外に置くと、圏外で
        // 外すのを待つ間にもう一度押され、2本目の外しが1本目のログインを消しうる
        await run {
            // 前のログアウトで端末の中のログインを消せなかった回（`SignOutLatch`）も同じ
            if self.isSignedOutUncertain || self.gateway.latch.isSet {
                _ = await self.gateway.signOut()
            }
            // **invalidState を「前のログインが残っている」と読むのはログインの時だけ。**
            // ほかの操作（登録・パスワード変更など）の invalidState は別の理由なので、
            // `AuthFailure` では読み替えない（前と同じ汎用の文のまま）
            do {
                _ = try await self.gateway.signIn(email, password)
            } catch let error as AuthError {
                if case .invalidState = error { throw SignInIncomplete.leftoverSession }
                throw error
            }
            try await self.completeSignIn()
        }
        // 🔴 **ログインでは「アカウントが無い」と「違います」を同じ文にする**（Web の signIn と
        // 同じ）。分けると、アカウントの有無をログイン画面で確かめられる。種類（`lastFailure`）
        // は残す——ほかの流れ（送り直し・退会）の文は変えない
        if lastFailure == .userNotFound {
            errorMessage = AuthMessage.text(for: .notAuthorized)
        }
    }

    /// ログインが通ったあと（メールでも Apple でも同じ）。ログイン中にし、端末の印を外す
    private func completeSignIn() async throws {
        let id = try await gateway.currentUserId()
        isSignedOutUncertain = false
        signedOutByExpiry = false
        gateway.latch.clear()
        state = .signedIn(userId: id)
        await refreshAdmin()
    }

    /// 「Apple でサインイン」（札 #601）。Apple の標準シートで受け取った資格情報をサーバーに渡し
    /// （`start`＝`AppleSignInService.start`）、返ってきた Cognito のユーザー名に CUSTOM_AUTH でログインする
    /// （答えはサーバーが出した使い捨ての券）。
    ///
    /// - Returns: サーバーの答え（新しいアカウントを作ったか）。失敗したら nil（`errorMessage` に理由）
    @discardableResult
    func signInWithApple(_ credential: AppleSignInCredential,
                         start: @escaping @Sendable (AppleSignInCredential) async throws -> FederatedSignInStart)
        async -> FederatedSignInStart? {
        await signInFederated(failedMessage: Self.appleSignInFailed) { try await start(credential) }
    }

    /// 「Google でログイン」（札 #715）。流れは Apple と同じ（`start`＝`GoogleSignInService.start`）
    @discardableResult
    func signInWithGoogle(_ credential: GoogleSignInCredential,
                          start: @escaping @Sendable (GoogleSignInCredential) async throws -> FederatedSignInStart)
        async -> FederatedSignInStart? {
        await signInFederated(failedMessage: Self.googleSignInFailed) { try await start(credential) }
    }

    /// 外のアカウントのログインの共通の流れ。前のログインが残っているときの扱いはメールのログインと同じ（`signIn` の注記）
    private func signInFederated(failedMessage: String,
                                 start: @escaping @Sendable () async throws -> FederatedSignInStart) async -> FederatedSignInStart? {
        var started: FederatedSignInStart?
        await run {
            if self.isSignedOutUncertain || self.gateway.latch.isSet {
                _ = await self.gateway.signOut()
            }
            let answer: FederatedSignInStart
            do {
                answer = try await start()
            } catch let unlinked as FederatedSignInUnlinked {
                // 本人が「サインインの方法」で解除した ID（サーバーの 409・`code`）。サーバーの文をログイン画面に出す
                throw unlinked
            } catch where FederatedSignInBusy.matches(error) {
                // 2つの端末で同時に押した（サーバーの 409）。英語の画面にも出せる文にする
                throw FederatedSignInBusy()
            }
            do {
                _ = try await self.gateway.signInWithTicket(answer.username, answer.challengeAnswer)
            } catch let error as AuthError {
                if case .invalidState = error { throw SignInIncomplete.leftoverSession }
                throw error
            }
            try await self.completeSignIn()
            started = answer
        }
        // 🔴 Cognito の「違います」をそのまま出さない（「メールアドレスかパスワードが違います」は外のアカウントでは意味が通らない）
        if started == nil, [.notAuthorized, .userNotFound].contains(lastFailure) {
            errorMessage = failedMessage
        }
        return started
    }

    // 2026-11-23 判断（owner「この辺りの日本語長すぎる」）: 1文で言えることは1文。前置きは削る
    static let appleSignInFailed = L("サインインできませんでした。もう一度お試しください",
                                     "Couldn't verify your Apple sign-in. Please try again.")
    static let googleSignInFailed = L("ログインできませんでした。もう一度お試しください",
                                      "Couldn't verify your Google sign-in. Please try again.")
    /// 同じ ID のログインが別の端末で途中（サーバーの 409）
    nonisolated static let federatedBusy = L("ほかの端末でログイン中です。少し待ってからお試しください",
                                 "Sign-in is already in progress on another device. Please wait a moment and try again.")

    /// 本人が押したログアウト（メニュー・設定の両方がここを通る）。
    /// **門は押したその場で閉じる**（`Task` の中で閉じると、描き直しの前に2回押せる——
    /// `startFinishingDeletion` と同じ形）。
    ///
    /// - Parameter releaseDevice: 通知の宛先を外す（`PushCenter.signingOut`）。
    ///   **ログアウトの前に呼ぶ**——あとだと認証が通らず外せない
    /// - Parameter limit: 宛先を外すのを待つ上限（秒）。2026-12-26 判断: 前は終わるまで待ったので、電波が悪い・通知の窓口が
    ///   返らないと、押してメニューが閉じたあと何も起きなかった。過ぎたら先にログアウトを済ませる。外すほうは裏で続き、
    ///   外せなければ印が残って、あとで片づく（`PushCenter.signingOut`）
    @discardableResult
    func startSigningOut(limit: TimeInterval = 8, releaseDevice: @escaping @MainActor () async -> Void) -> Task<Void, Never>? {
        guard userId != nil, !isSigningOut else { return nil }
        isSigningOut = true
        return Task {
            defer { isSigningOut = false }
            await Self.waitUpTo(limit, for: releaseDevice)
            await signOut(cause: .user)
        }
    }

    /// `work` が終わるか、`limit` 秒が過ぎるまで待つ。過ぎても `work` は止めない
    /// （タスクの組で待つと、取り消しを見ない `work` が終わるまで抜けられない）
    static func waitUpTo(_ limit: TimeInterval, for work: @escaping @MainActor () async -> Void) async {
        let gate = OnceGate()
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            gate.waiter = waiter
            Task { @MainActor in
                await work()
                gate.open()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(max(0, limit) * 1_000_000_000))
                gate.open()
            }
        }
    }

    /// 先に終わったほうの1回だけ通す
    @MainActor
    private final class OnceGate {
        var waiter: CheckedContinuation<Void, Never>?
        func open() {
            waiter?.resume()
            waiter = nil
        }
    }

    /// - Parameters:
    ///   - cause: どの道でログアウトしたか（端末の中の記録だけに使う・`ExitTrail.keepSignOut`・札 #617）
    ///   - detail: エラーの種類・口の形（人の情報は入れない）
    ///   - leaving: 出ていく人。nil なら今ログインしている人（起動の確かめの途中は `userId` が nil なので渡す）
    func signOut(byExpiry: Bool = false, cause: ExitTrail.SignOutCause = .user, detail: String? = nil,
                 leaving: String? = nil) async {
        let leaving = leaving ?? userId
        ExitTrail.keepSignOut(cause, detail: detail, defaults: trailDefaults)
        // 雑誌の Vol. の番号のために覚えた自分の写真の一覧を手放す（`MagazineVolume`・2026-11-19）
        MagazineVolume.forget()
        // 探すの「AI に頼む」の履歴（答えの控えと、最近の検索に混ぜた頼みの文）はログアウトで消す（札 #652・2026-11-20 owner 承認）
        AskHistoryStore(defaults: askHistoryDefaults).forgetOnSignOut(userId: leaving)
        isSignedOutUncertain = false
        signedOutByExpiry = byExpiry
        // 端末から消せなくても**画面はログアウトの扱いにする**（ここで止めると、押したのに
        // 何も起きない）。次の起動でログイン中に戻さないのは `SignOutLatch` の役目
        _ = await gateway.signOut()
        settleSignedOut(leaving: leaving)
    }

    /// サインアウトした扱いにする（サインアウトと退会の両方）。
    ///
    /// **前の画面の失敗（パスワード変更など）をログイン画面に持ち越さない。** 退会の道は
    /// これを通っていなかったので、パスワード変更で間違えたあと退会すると、ログイン画面に
    /// 「いまのパスワードが違います」が赤字で残っていた
    /// - Parameter leaving: 出ていく人。nil なら今ログインしている人
    func settleSignedOut(leaving: String? = nil) {
        // 退会の途中の知らせは、その人がログインしている間だけのもの
        deletionPending = false
        deletionFailure = nil
        // 共有のために書いた旅の一冊の画像（表紙の写真を含む）を次の人に残さない
        TripBookCard.removeAll()
        // 旅の写真から引いた地名の控え（その人の旅先が分かる）も次の人に残さない
        LibraryTripModel.forgetPlaceNames()
        // 端末の写真の一冊の要約（写真の撮影日時と位置）と地名も次の人に残さない（2026-10-16）
        DeviceTripShelfStore.shared.setSignedIn(false)
        DeviceTripShelfStore.shared.forget()
        // 自分の棚の一冊の控え（旅の題・撮った県と期間・札 #857）も次の人に残さない
        TripBookshelf.BookMemo.mine.clear()
        // 棚の白い本のために覚えた旅行プランも次の人に残さない
        TripPlanMemory.shared.clear()
        // **通信の控え（URLCache）も次の人に残さない**（2026-10-03）。API の応答
        // （`/user/profile`・`/user/photos` の下書きと限定写真の署名つき URL・
        // `/user/notifications` は Cache-Control を付けずに返る）と限定写真の画像が、
        // 端末の Caches に残りうる。退会の「端末の控えも消す」（`AccountLocalData`）とも
        // 食い違っていた。公開の写真も消えるが、次に開いたときに取り直すだけ
        responseCache.removeAllCachedResponses()
        // 縮めて展開した絵の控え（`DownsampledRemoteImage.memory`・2026-10-28）と人の顔の控え（`FaceImage.memory`・
        // 2026-11-28）も同じ理由で空にする（限定写真・下書きの絵がメモリに残り、次の人の格子に出うる）
        DownsampledRemoteImage.removeAllMemory()
        // AI で作っている旅行プランを止め、知らせ・開く先・控え（候補と理由）を次の人に残さない（札 #621）
        TripAIJobs.shared.signOut()
        // 旅行プランの出発の時刻の覚え（プランの番号と日付）も次の人に残さない（札 #677）
        TripStartStore.shared.forgetAll()
        // 「旅のいま」で着いた場所と、最後に「着いた」を押した所も同じ（2026-12-22）
        TripNowProgress.shared.forgetAll()
        // 旅のスタンプ帳の前回の帳面（自分の写真と撮った場所・同じ起動の間だけの覚え）も次の人に残さない（札 #712）
        StampBookModel.forget()
        // Google でログインした人の、部品（GoogleSignIn-iOS）の中のログインも外す（札 #715・2026-11-23 確かめ役の3回目）。
        // 外さないと、次に「Google でログイン」を押したとき、前の人の Google アカウントが選ばれたまま出る
        gateway.forgetProviderSessions()
        // ログイン画面の Apple・Google のボタンの前回の答えも消す（2026-11-23 判断。次の人は「覚えが無い」から始める）
        externalSignInMemory.forget()
        // 管理画面の入口の確認（5分の猶予）も次の人に引き継がない（`AdminEntryGate`・2026-12-18）
        DeviceOwnerAuthMemory.shared.forget()
        // サーバーの AI への同意も次の人に引き継がない（札 #826・2026-12-04 判断）。同じ人が入り直したら、次に送る前にまた聞く
        AIServerConsent.removeData(for: leaving ?? userId, defaults: consentDefaults)
        PhotoPlaceConsent.signedOut(leaving ?? userId, defaults: consentDefaults)
        state = .signedOut
        isAdmin = false
        errorMessage = nil
        lastFailure = .none
    }

    /// 退会の最後の一歩: Cognito の利用者を消す（`AuthGateway.deleteUser`）。
    /// 消せたらサインアウトの扱いにする。**失敗は投げる**——呼び手が
    /// 「データは消えたがアカウントが残っている」と言い分ける
    ///
    /// **「もう居ない」は消せた扱い。** Cognito 側で消えたのに返事だけ落ちた回は、
    /// 押し直すと手元のトークンで DeleteUser を呼び直して `userNotFound` が返る。
    /// 失敗として投げると「もう一度押して」が永久に続き、抜けられない
    func deleteCognitoUser() async throws {
        do {
            try await gateway.deleteUser()
        } catch let error as AuthError where AuthFailure(error).meansUserAlreadyGone {
            // 消えている。下のサインアウトへ進む
        }
        _ = await gateway.signOut()
        ExitTrail.keepSignOut(.accountDeleted, defaults: trailDefaults)
        signedOutByExpiry = false
        // 消したアカウントではもう入れない。次に開くのは登録の側（画面が替わる前に外す）
        signInHistory.noteAccountDeleted()
        settleSignedOut()
    }

    /// 退会の後半（サーバーのデータを消した後）: Cognito の利用者を消し、端末に残った本人の
    /// 控え（`AccountLocalData`）を消す。**退会の画面と「退会の途中で止まったアカウント」
    /// （410・`finishPendingDeletion`）の両方がここを通る**——片方だけ直して食い違わないように。
    ///
    /// 控えを消すのは Cognito まで消せた回だけ（途中で落ちたらアカウントは残っている）。
    /// 失敗は投げる
    func completeAccountDeletion(userId: String?, username: String?,
                                 localDefaults: UserDefaults = .standard) async throws {
        try await deleteCognitoUser()
        if let userId {
            AccountLocalData.remove(userId: userId, username: username, defaults: localDefaults)
        }
    }

    /// - Returns: 確認コード送信に使う UUID。失敗したら nil。
    func signUp(email: String, password: String) async -> String? {
        var username: String?
        await run {
            username = try await gateway.signUp(email, password)
        }
        if let username { signUpResume.remember(email: email, username: username) }
        return username
    }

    /// 確認コードを送り直す。**届かない／消したときの出口**が無いと、
    /// 登録の途中で詰んだ人はアカウントを作り直すしかなくなる。
    /// - Parameter email: 送り先（送れたら続きを覚え直す）
    func resendSignUpCode(username: String, email: String) async -> Bool {
        var ok = false
        await run {
            try await gateway.resendSignUpCode(username)
            ok = true
        }
        if ok {
            signUpResume.remember(email: email, username: username)
        } else if lastFailure.isPermanent {
            signUpResume.forget(username: username)
        }
        return ok
    }

    /// ログインしたままパスワードを変える。
    func changePassword(current: String, new: String) async -> Bool {
        var ok = false
        await run {
            try await AuthGateway.changePassword(current: current, new: new)
            ok = true
        }
        // この画面にメールアドレスの欄は無い（共通の「メールアドレスかパスワードが違います」は合わない）。
        // **期限切れも同じ種類（`.notAuthorized`）に畳まれる**ので、先に見分ける——
        // 見分けないと、正しいパスワードを何度打っても「違います」と出る
        if lastFailure == .notAuthorized {
            if await gateway.isSessionExpired() {
                await expireSession(cause: .expiredPassword)
            } else {
                errorMessage = L("いまのパスワードが違います", "Your current password is incorrect")
            }
        }
        return ok
    }

    /// パスワードの再設定を始める（メールにコードが届く）。
    func startPasswordReset(email: String) async -> Bool {
        var ok = false
        await run {
            try await AuthGateway.resetPassword(email: email)
            ok = true
        }
        // 🔴 **無いアカウントでも「送りました」と同じに進める**（Web の forgotPassword と同じ）。
        // 断ると、再設定の画面でアカウントの有無を確かめられる
        if !ok, lastFailure == .userNotFound {
            ok = true
            lastFailure = .none
            errorMessage = nil
        }
        return ok
    }

    /// 届いたコードで新しいパスワードを決める。
    func confirmPasswordReset(email: String, code: String, newPassword: String) async -> Bool {
        var ok = false
        await run {
            try await AuthGateway.confirmResetPassword(
                email: email, newPassword: newPassword, code: code
            )
            ok = true
        }
        // 🔴 **無いアカウントは「コードが違います」と同じ文にする。** 1段目（`startPasswordReset`）で
        // 隠しても、ここで「アカウントが見つかりません」と出ると有無が分かる
        if lastFailure == .userNotFound {
            errorMessage = AuthMessage.text(for: .codeMismatch)
        }
        return ok
    }

    func confirmSignUp(username: String, code: String) async -> Bool {
        var ok = false
        await run {
            try await gateway.confirmSignUp(username, code)
            ok = true
        }
        // 🔴 **「もう確認済み」は成功として扱う**（Web の `confirmSignUp` と同じ）。確認は
        // 済んだのに返事が届かなかった回（圏外・PostConfirmation の失敗）に押し直すと
        // Cognito は NotAuthorized を返し、「メールアドレスかパスワードが違います」で
        // 確認画面から出られなくなっていた
        if !ok, lastFailure.meansAlreadyConfirmed {
            ok = true
            lastFailure = .none
            errorMessage = nil
        }
        // 確認が済んだ・別のアカウントが確認済みで、このコードを入れる画面に続きは無い
        if ok || lastFailure == .aliasExists { signUpResume.forget(username: username, verified: ok) }
        // 別のアカウントがこのメールで確認済み（同じ人が登録し直した）。次の手を言う
        if lastFailure == .aliasExists {
            errorMessage = L("このメールアドレスはすでに登録されています。そのアカウントでログインするか、パスワードを再設定してください",
                             "This email is already registered. Sign in to that account or reset its password.")
        }
        return ok
    }

    private func run(_ work: () async throws -> Void) async {
        // 🔴 **走っている間は2本目を始めない。** ボタンは `isWorking` で止めているが、
        // 立てるのは押した後の Task の中なので、同じフレームで2回押すと2本走っていた
        // （登録では未確認のアカウントが2つできうる）。2本目は何もせずに戻る
        guard !isWorking else { return }
        isWorking = true
        errorMessage = nil
        lastFailure = .none
        defer { isWorking = false }
        do {
            try await work()
        } catch let incomplete as SignInIncomplete {
            lastFailure = incomplete.failure
            errorMessage = AuthMessage.text(for: lastFailure)
        } catch let error as AuthError {
            // **文言だけでなく、種類も残す。** 画面は「未確認だから確認へ送る」
            // のような分岐をしたい——文言で判定すると、言い回しを直すたびに
            // 静かに壊れる
            lastFailure = AuthFailure(error)
            errorMessage = AuthMessage.text(for: lastFailure)
        } catch {
            lastFailure = .other
            errorMessage = error.localizedDescription
        }
    }
}

/// `AuthStore` が Cognito に頼む口。**試験で差し替える**——Amplify は Linux の試験では
/// 動かない（模型）ので、ログアウトの並び・結果の扱いを見るにはここを替える。
/// 本番は `AuthGateway` そのまま
struct AuthStoreGateway: Sendable {
    var isSignedIn: @Sendable () async -> Bool
    var currentUserId: @Sendable () async throws -> String
    var currentUsername: @Sendable () async throws -> String
    var isSessionExpired: @Sendable () async -> Bool
    var signOut: @Sendable () async -> SignOutOutcome
    var deleteUser: @Sendable () async throws -> Void
    /// 起動の確かめの前に済ませること（鍵束が開くのを待って Amplify を設定する・`AuthGateway.configureWhenKeychainOpens`）。
    /// 試験の口は何もしない
    var prepare: @Sendable () async -> Void = {}
    /// 前のログアウトで端末の中のログインを消せなかった印（`SignOutLatch`）。
    /// 本番の `signOut`（`AuthGateway.signOut`）が同じ印を進め・外す
    var latch: SignOutLatch = SignOutLatch()
    var signIn: @Sendable (_ email: String, _ password: String) async throws -> Bool = { email, password in
        try await AuthGateway.signIn(email: email, password: password)
    }
    /// 外のアカウントの部品の中のログインを外す（ログアウト・退会のとき・`GoogleSignInClient.signOut`）。試験で差し替える
    var forgetProviderSessions: @MainActor @Sendable () -> Void = { GoogleSignInClient.signOut() }
    /// 登録する（`AuthGateway.signUp`）。返すのは確認コードの送り先の ID
    var signUp: @Sendable (_ email: String, _ password: String) async throws -> String = { email, password in
        try await AuthGateway.signUp(email: email, password: password)
    }
    /// 登録の確認コードを確かめる・送り直す（`AuthGateway.confirmSignUp`・`resendSignUpCode`）。UI テストの見本の認証で差し替える
    /// （確認コードの画面の6桁で自動で確かめる流れ・2026-11-23）
    var confirmSignUp: @Sendable (_ username: String, _ code: String) async throws -> Void = { username, code in
        try await AuthGateway.confirmSignUp(username: username, code: code)
    }
    var resendSignUpCode: @Sendable (_ username: String) async throws -> Void = { username in
        try await AuthGateway.resendSignUpCode(username: username)
    }
    /// Apple・Google でのログインの最後の段（`AuthGateway.signInWithTicket`）。試験で差し替える
    var signInWithTicket: @Sendable (_ username: String, _ challengeAnswer: String) async throws -> Bool = { username, answer in
        try await AuthGateway.signInWithTicket(username: username, challengeAnswer: answer)
    }
    /// ID トークン（`AuthGateway.idToken`。期限が切れていれば知らせて nil）。試験で差し替える
    var idToken: @Sendable () async throws -> String? = { try await AuthGateway.idToken() }

    static let live = AuthStoreGateway(
        isSignedIn: { await AuthGateway.isSignedIn() },
        currentUserId: { try await AuthGateway.currentUserId() },
        currentUsername: { try await AuthGateway.currentUsername() },
        isSessionExpired: { await AuthGateway.isSessionExpired() },
        signOut: { await AuthGateway.signOut() },
        deleteUser: { try await AuthGateway.deleteUser() },
        prepare: { await AuthGateway.configureWhenKeychainOpens() }
    )
}

/// ログインが「続きの段」で止まった（`AuthGateway.outcome`）
enum SignInIncomplete: Error, Equatable {
    case passwordResetRequired
    case unsupportedStep
    /// 端末に前のログインが残っていて、Amplify が断った（invalidState・`AuthStore.signIn`）
    case leftoverSession

    var failure: AuthFailure {
        switch self {
        case .passwordResetRequired: return .passwordResetRequired
        case .unsupportedStep: return .signInIncomplete
        case .leftoverSession: return .alreadySignedIn
        }
    }
}

/// 失敗の種類。
///
/// **`String(describing:)` の中身で判定しない。** Amplify Swift が持っている
/// のは `AWSCognitoAuthError`（**lowerCamel**——`userNotConfirmed`）で、
/// JS SDK の `UserNotConfirmedException` とは綴りが違う。Web から写した
/// 文字列で照合していたので、**どの分岐も一度も当たらない**状態だった。
enum AuthFailure: Equatable {
    case none
    case userNotConfirmed
    case usernameExists
    case aliasExists
    case invalidPassword
    case invalidParameter
    case notAuthorized
    case userNotFound
    case codeMismatch
    case codeExpired
    case limitExceeded
    case network
    /// パスワードの再設定が要る（管理者が再設定した・漏えいの疑いで止められた）
    case passwordResetRequired
    /// アプリで続けられないログインの段（新しいパスワードの設定・多要素認証など）
    case signInIncomplete
    /// 端末に前のログインが残っていて、ログインを断られた（ログインの操作での Amplify の
    /// `invalidState`・`SignInIncomplete.leftoverSession`）。**前のログインを渡さない**
    /// （`SignOutLatch` の「2026-10-02 判断」）
    case alreadySignedIn
    case other

    init(_ error: AuthError) {
        if let cognito = error.underlyingError as? AWSCognitoAuthError {
            switch cognito {
            case .userNotConfirmed: self = .userNotConfirmed
            case .usernameExists: self = .usernameExists
            case .aliasExists: self = .aliasExists
            case .invalidPassword: self = .invalidPassword
            case .invalidParameter: self = .invalidParameter
            case .userNotFound: self = .userNotFound
            case .codeMismatch: self = .codeMismatch
            case .codeExpired: self = .codeExpired
            case .limitExceeded, .requestLimitExceeded, .failedAttemptsLimitExceeded:
                self = .limitExceeded
            case .network: self = .network
            default: self = .other
            }
            return
        }
        // 種別が入っていない回もある（`AuthError` そのものの種類で見る）
        switch error {
        case .notAuthorized: self = .notAuthorized
        case .sessionExpired: self = .notAuthorized
        default: self = .other
        }
    }

    /// 確認コードを送ったときの「もう確認済み」（Cognito は NotAuthorized で返す）。
    /// 確認の押し直しでは**成功**として扱う
    var meansAlreadyConfirmed: Bool { self == .notAuthorized }

    /// 相手の利用者がもう存在しない（退会の押し直しで「消せた」とみなす）。
    var meansUserAlreadyGone: Bool { self == .userNotFound }

    /// 控えを捨ててよい失敗か（**この控えはもう使えない**ときだけ）。
    var isPermanent: Bool {
        self == .notAuthorized || self == .userNotFound || self == .invalidParameter
    }
}

/// Cognito の英文をそのまま出さない。
///
/// Web 側の反省がそのまま当てはまる: `InvalidParameterException` の
/// `message` は "Member must satisfy regular expression pattern: ..." の
/// ような英文で、**読んでも直し方が分からない**。
enum AuthMessage {

    static let passwordRule =
        L("パスワードは8文字以上で、英大文字、小文字、数字、記号（!@#$%など）をそれぞれ1文字以上含める必要があります",
          "Password must be at least 8 characters and include an uppercase letter, a lowercase letter, a number and a symbol (!@#$% etc.)")

    static func text(for failure: AuthFailure) -> String {
        switch failure {
        case .usernameExists, .aliasExists:
            return L("このメールアドレスはすでに登録されています", "This email is already registered")
        case .invalidPassword:
            return passwordRule
        case .invalidParameter:
            return L("メールアドレスの形式か、\(passwordRule)", "Check the email address, or: \(passwordRule)")
        case .notAuthorized:
            return L("メールアドレスかパスワードが違います", "Wrong email or password")
        case .userNotFound:
            return L("そのメールアドレスのアカウントが見つかりません", "No account for that email")
        case .userNotConfirmed:
            return L("メールに届いた確認コードで登録を完了してください", "Finish sign up with the code we emailed you")
        case .codeMismatch:
            return L("確認コードが違います", "That code is wrong")
        case .codeExpired:
            return L("確認コードの有効期限が切れています。再送してください", "That code expired. Send a new one.")
        case .limitExceeded:
            return L("回数が多すぎます。しばらく待ってからお試しください", "Too many attempts. Please wait and try again.")
        case .network:
            return Labels.Common.unreachable
        case .passwordResetRequired:
            // Web と同じ案内（`lib/auth/cognito.ts`）
            return L("パスワードの再設定が必要です。「パスワードを忘れた」から再設定してください",
                     "You need to reset your password. Use \"Forgot password?\" to set a new one.")
        case .signInIncomplete:
            return L("このアカウントはアプリからログインを完了できません。Web からログインしてください",
                     "This account can't finish signing in from the app. Please sign in on the web.")
        case .alreadySignedIn:
            return L("前のログインがこの端末から消せていません。アプリを終了して開き直してから、もう一度ログインしてください",
                     "A previous sign-in couldn't be cleared from this device. Quit and reopen the app, then sign in again.")
        case .none, .other:
            return L("うまくいきませんでした。しばらくしてからもう一度お試しください", "That didn't work. Please try again in a moment.")
        }
    }
}
