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
/// - 消すとき: 確認が済んだ、ログインした、別の登録を始めた（上書き）、24時間たった、本人が確認コードの画面から戻った・
///   メールアドレスを変えた
/// - `current` は描くたびに呼ばれるので、ファイルを読むのは1回だけ
@MainActor
final class SignUpResumeStore {

    #if DEBUG
    static let shared = SignUpResumeStore(preview: PreviewSession.signUpResume)
    #else
    static let shared = SignUpResumeStore()
    #endif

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
            forget()
            return nil
        }
        return held
    }

    /// コードを送った。前の続きは上書きする
    func remember(email: String, username: String, now: Date = Date()) {
        let resume = SignUpResume(email: email.trimmingCharacters(in: .whitespacesAndNewlines),
                                  username: username, codeSentAt: now)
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

    func forget() {
        held = nil
        loaded = true
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// その登録の続きだけを消す（別のメールの続きを巻き込まない）
    func forget(username: String) {
        guard current()?.username == username else { return }
        forget()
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
