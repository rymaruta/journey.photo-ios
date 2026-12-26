import Combine
import Foundation

/// 確認コード待ちの登録の続き（2026-12-26 判断）。
///
/// コードを見にメールのアプリへ移っている間にアプリが終わると、開き直したとき、名前もメールもパスワードも空の登録から
/// 始まっていた。ログインの画面（`SignInView`）を次に開いたとき、確認コードの画面から続けるための控え。
///
/// `PendingVerificationStore`（鍵がメールの指紋）は、メールを打ち直すまで引けないので、こちらはメールそのものを持つ。
/// **パスワードは持たない**——確認のあとは、メールを入れたログインの欄へつなぐ
struct SignUpResume: Codable, Equatable {
    let email: String
    /// 登録の ID（コードの送り先・`AuthGateway.signUp` が返す UUID）
    let username: String
    /// 最後にコードを送った時刻
    let codeSentAt: Date

    /// 続けられるか。コードの期限（24時間）を過ぎた控えは使わない
    func isFresh(now: Date) -> Bool {
        PendingVerification.isFresh(savedAt: codeSentAt, now: now)
    }
}

/// 続きの置き場。端末に1つだけ。
///
/// - 置き場は Application Support のファイル。鍵を開けるまで読めない守りを付け、バックアップから外す。
///   UserDefaults にはメールを平文で置かない決まり（`PendingVerification.key`）で、鍵束（Keychain）はアプリを消しても残る
/// - 消すとき: 確認が済んだ、ログインした、別の登録を始めた（上書き）、24時間たった、本人が続きの画面で「ログイン」か
///   「メールアドレスを変える」を押した。閉じる・戻る・下へ払うでは残す
/// - 消えた・替わったことは `ended` で伝える。ログインの画面は、マイページのタブとシートなど同時に2つ以上あることがある
/// - `current` は描くたびに呼ばれるので、ファイルを読むのは1回だけ
@MainActor
final class SignUpResumeStore: ObservableObject {

    #if DEBUG
    static let shared = SignUpResumeStore(preview: PreviewSession.signUpResume)
    #else
    static let shared = SignUpResumeStore()
    #endif

    /// 続きが終わった知らせ
    struct Ended: Equatable {
        let username: String
        /// 確認が済んで終わった回のメール（やめた・替わった・ログインした回は nil）
        let verifiedEmail: String?
    }

    /// 開いたままの確認コードの画面が、`ended` を受けてすること
    enum Follow: Equatable {
        case stay
        /// ログインの欄へ。確認が済んでいたら、そのメールを入れる
        case signIn(verifiedEmail: String?)
        /// 別の登録に替わった。その続きに替える
        case resume(SignUpResume)
    }

    /// いちばん最後に終わった続き。**描いている最中に呼ばれる `current` では書き換えない**（期限切れは伝えない——
    /// 開いている画面からは、まだコードを送り直せる）
    @Published private(set) var ended: Ended?

    private let fileURL: URL
    private var held: SignUpResume?
    private var loaded = false

    init(root: URL? = nil) {
        let root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        fileURL = root.appendingPathComponent("sign-up-resume.json")
    }

    #if DEBUG
    /// UI テストの見本（`-JPPreviewResumeSignUp`）。ファイルには書かない（次の試験に残さない）
    convenience init(preview: SignUpResume?) {
        self.init()
        guard let preview else { return }
        held = preview
        loaded = true
    }
    #endif

    /// 続きがあれば返す。期限を過ぎていたら、その場で消す
    func current(now: Date = Date()) -> SignUpResume? {
        load()
        guard let held else { return nil }
        guard held.isFresh(now: now) else {
            clear()
            return nil
        }
        return held
    }

    /// コードを送った。前の続きは上書きする
    func remember(email: String, username: String, now: Date = Date()) {
        let resume = SignUpResume(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                  username: username, codeSentAt: now)
        load()
        let replaced = held.flatMap { $0.username == username ? nil : Ended(username: $0.username, verifiedEmail: nil) }
        ended = replaced
        held = resume
        loaded = true
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(resume)
            #if os(iOS)
            try data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: fileURL, options: .atomic)
            #endif
            OfflineTripStore.excludeFromBackup(fileURL)
        } catch {
            // 書けなくても、開いている間の登録は続けられる
            DevLog.print("[sign-up] 続きを書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
        }
    }

    /// 送り直せないまま、前に届いたコードで続ける回も覚える。時刻は前に送ったとき（`PendingVerificationStore`）のまま——
    /// コードは新しくないので、期限を延ばさない
    func rememberEarlierCode(email: String, in pending: PendingVerificationStore, now: Date = Date()) {
        guard let username = pending.username(for: email, now: now),
              let savedAt = pending.savedAt(for: email) else { return }
        remember(email: email, username: username, now: savedAt)
    }

    func forget() {
        load()
        if let held { ended = Ended(username: held.username, verifiedEmail: nil) }
        clear()
    }

    /// その登録の続きだけを消す（別のメールの続きを巻き込まない）
    /// - Parameter verified: 確認が済んだ
    func forget(username: String, verified: Bool = false) {
        guard let held = current(), held.username == username else { return }
        ended = Ended(username: username, verifiedEmail: verified ? held.email : nil)
        clear()
    }

    /// - Parameters:
    ///   - showing: その画面が待っている登録
    ///   - acting: その画面で確かめている・送り直している最中（自分で次へ進むので動かさない）
    func follow(showing: String?, acting: Bool) -> Follow {
        guard let ended, let showing, ended.username == showing, !acting else { return .stay }
        if let next = current(), next.username != showing { return .resume(next) }
        return .signIn(verifiedEmail: ended.verifiedEmail)
    }

    private func clear() {
        held = nil
        loaded = true
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func load() {
        guard !loaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loaded = true
            return
        }
        // 在るのに読めない（端末の鍵を一度も開けていない）回は、次に読み直す
        guard let data = try? Data(contentsOf: fileURL) else { return }
        loaded = true
        held = try? JSONDecoder().decode(SignUpResume.self, from: data)
    }
}
