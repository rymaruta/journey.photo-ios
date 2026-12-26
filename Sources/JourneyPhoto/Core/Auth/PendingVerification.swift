import Foundation

/// 「登録したが、まだ確認コードを入れていない」人の控え。
///
/// **これが無いと、確認前にアプリを閉じた人は永久に入れない。**
/// Cognito のユーザー名は UUID（`AuthGateway.signUp`）で、確認コードの
/// 送り直しにはその UUID が要る。画面の `@State` にしか無かったので、
/// アプリを閉じた時点で消えていた:
///
///     登録 → アプリを閉じる → 開く → ログイン
///       → UserNotConfirmed（「コードで完了してください」と出るが入口が無い）
///     → 登録し直す → 「すでに登録されています」
///     → パスワード再設定も効かない（未確認のアカウントには送られない）
///
/// Web 版は同じ穴を `localStorage` の控えで塞いでいる
/// （`app/signup/page.tsx` の `savePending` / `lib/utils/pendingName.ts`）。
/// 同じ約束をそのまま写す——**24時間で切れる**・**メールアドレスごと**・
/// **小文字に揃える**。
enum PendingVerification {

    /// 控えの寿命。Web の `PENDING_TTL` と同じ24時間。
    static let ttl: TimeInterval = 24 * 60 * 60

    /// **小文字に揃える。** Cognito のメールエイリアスは大小を区別しないので、
    /// `Taro@Example.com` で登録して `taro@example.com` でログインが成立する。
    /// 生の入力を鍵にすると、その場合だけ控えを拾えず**行き止まりに戻る**。
    ///
    /// **2026-10-16 判断: 鍵にメールアドレスをそのまま入れない。** UserDefaults は端末のバックアップにも
    /// 載る平文の plist なので、`jp_verify_<メール>` だと鍵の一覧だけでメールアドレスが読めた。
    /// 揃えたメールアドレスの SHA-1（16 進）を鍵にする（アプリの中で控えを引くためだけの指紋。
    /// 署名や秘密には使わない・CryptoKit は Linux の模型に無いので `SHA1` を使い回す）。
    /// 前の形の鍵は `PendingVerificationStore.migrateLegacyKeys` が移し替える
    static func key(for email: String) -> String {
        let normalized = normalize(email)
        let digest = SHA1.digest(Array((hashSalt + normalized).utf8))
        return keyPrefix + digest.map { String(format: "%02x", $0) }.joined()
    }

    /// 鍵の頭（ハッシュの形）。前の形（`legacyKeyPrefix`）と重ならない綴りにする
    static let keyPrefix = "jp_pending_"
    /// 前の形の鍵の頭（`jp_verify_<メール>`・2026-10-16 まで）
    static let legacyKeyPrefix = "jp_verify_"
    /// 指紋の前に付ける字（同じ形のほかの控えと指紋が重ならないように）
    private static let hashSalt = "journeyphoto.pending-verification|"

    /// メールアドレスを揃える（前後の空白を落とし小文字に）
    static func normalize(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 前の形の鍵（移し替えのためだけ）
    static func legacyKey(for email: String) -> String {
        legacyKeyPrefix + normalize(email)
    }

    /// 控えが生きているか。
    static func isFresh(savedAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(savedAt) < ttl && now >= savedAt.addingTimeInterval(-ttl)
    }
}

/// 端末に残す控え。
struct PendingVerificationStore {

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private struct Entry: Codable {
        let username: String
        let savedAt: Date
        /// 登録のときに入れた表示名。**確認が済むまで預かる**
        /// （確認前にアプリを閉じても、名前を打ち直させない）
        var displayName: String?
        /// 登録の ID を使い終えた（確認が済んだ・ログインできた・別アカウントが確認済み）。
        /// **ID そのものは消さない**——退会のとき `forget(username:)` が ID で探して消す
        var signUpDone: Bool?
    }

    func remember(email: String, username: String, displayName: String? = nil, now: Date = Date()) {
        // 名前を入れずに登録し直した回は、前に預かった名前を残す（確認の前にアプリを閉じた人が、もう一度登録の側から
        // メールとパスワードだけで進むと、名前が消えていた・2026-12-22）
        let name = displayName?.isEmpty == false ? displayName : self.displayName(for: email, now: now)
        let entry = Entry(username: username, savedAt: now, displayName: name)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        // 前の形の鍵が残っていれば消す（メールアドレスを平文で残さない）
        defaults.removeObject(forKey: PendingVerification.legacyKey(for: email))
        defaults.set(data, forKey: PendingVerification.key(for: email))
    }

    /// そのメールアドレスの控えの鍵。**前の形の鍵（メールそのまま）が残っていれば、ここで移し替える**
    /// （起動のときの `migrateLegacyKeys` より前に引かれても取りこぼさない）
    private func entryKey(for email: String) -> String {
        let key = PendingVerification.key(for: email)
        let legacy = PendingVerification.legacyKey(for: email)
        if let data = defaults.data(forKey: legacy) {
            if defaults.object(forKey: key) == nil { defaults.set(data, forKey: key) }
            defaults.removeObject(forKey: legacy)
        }
        return key
    }

    /// 前の形の鍵（`jp_verify_<メール>`）を全部ハッシュの鍵へ移し、前の鍵を消す（2026-10-16）。
    ///
    /// 起動のたびに呼ぶ（`AppDelegate`）。前の鍵はメールアドレスそのものなので、それを揃え直して
    /// 新しい鍵を作れる。**読めない値・切れた控えは移さずに消す**（切れた控えは使い道が無く、
    /// メールアドレスを残す理由にならない）。新しい鍵に既に値があればそちらを残す
    func migrateLegacyKeys(now: Date = Date()) {
        for (key, value) in defaults.dictionaryRepresentation()
        where key.hasPrefix(PendingVerification.legacyKeyPrefix) {
            defer { defaults.removeObject(forKey: key) }
            let email = String(key.dropFirst(PendingVerification.legacyKeyPrefix.count))
            guard !email.isEmpty, let data = value as? Data,
                  let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  PendingVerification.isFresh(savedAt: entry.savedAt, now: now) else { continue }
            let newKey = PendingVerification.key(for: email)
            if defaults.object(forKey: newKey) == nil { defaults.set(data, forKey: newKey) }
        }
    }

    /// 生きている控えだけ返す。切れていたらその場で捨てる。
    /// 使い終えた控え（名前だけ預かっている・`signUpDone`）と、ID の空の控えは nil
    func username(for email: String, now: Date = Date()) -> String? {
        let key = entryKey(for: email)
        guard let data = defaults.data(forKey: key),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return nil }
        guard PendingVerification.isFresh(savedAt: entry.savedAt, now: now) else {
            defaults.removeObject(forKey: key)
            return nil
        }
        return entry.signUpDone == true || entry.username.isEmpty ? nil : entry.username
    }

    /// 最後にコードを送った時刻
    func savedAt(for email: String) -> Date? {
        defaults.data(forKey: entryKey(for: email))
            .flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }?.savedAt
    }

    /// **登録の ID を使い終えた印を付ける**（預かった表示名は残す・ID で退会の後始末が探せる）。
    ///
    /// 確認が済んだ・そのメールでログインできた・同じメールの別のアカウントが確認済み
    /// （aliasExists）と分かった回に使う。ID を残すと、確認済みの人がパスワードを打ち
    /// 間違えたときに「確認」へ誘い、押すと確認済み・別アカウントへの送り直しに進んでいた。
    /// 名前は、入ったアカウントの名前が空なら入れる（`SignInView` のログイン後）ので残す
    ///
    /// - Parameter signedInAs: いまログインしているアカウントの ID（分かれば）。控えの ID を
    ///   それに書き換える——同じメールの別アカウント（aliasExists）に入った回、退会の後始末
    ///   （`forget(username:)`、ID で探す）が控えに当たらず、メールと名前が端末に残った
    func forgetSignUp(email: String, signedInAs: String? = nil) {
        let key = entryKey(for: email)
        guard let data = defaults.data(forKey: key),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return }
        guard let name = entry.displayName, !name.isEmpty else {
            defaults.removeObject(forKey: key)
            return
        }
        let kept = Entry(username: signedInAs ?? entry.username, savedAt: entry.savedAt,
                         displayName: name, signUpDone: true)
        guard let encoded = try? JSONEncoder().encode(kept) else { return }
        defaults.set(encoded, forKey: key)
    }

    /// 預かっている表示名（**メールアドレスごと**——共有の端末で、
    /// 次にログインした別人の名前にしない。Web の `pendingNameKey` と同じ理由）。
    func displayName(for email: String, now: Date = Date()) -> String? {
        let key = entryKey(for: email)
        guard let data = defaults.data(forKey: key),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              PendingVerification.isFresh(savedAt: entry.savedAt, now: now) else { return nil }
        return entry.displayName
    }

    func forget(email: String) {
        defaults.removeObject(forKey: PendingVerification.key(for: email))
        defaults.removeObject(forKey: PendingVerification.legacyKey(for: email))
    }

    /// その登録（Cognito のユーザー名＝UUID）の控えを消す。
    ///
    /// **退会のときに使う。** 退会の画面はメールアドレスを知らないので、
    /// 控えの中身（ユーザー名）で探す。確認のあと名前を入れられなかった回
    /// （`SignInView.applyDisplayName`）は、使い終えた印（`signUpDone`）付きで控えが残っている
    func forget(username: String) {
        // 新しい形（ハッシュ）と前の形（メールそのまま・移し替える前に退会した回）の両方を探す
        for (key, value) in defaults.dictionaryRepresentation()
        where key.hasPrefix(PendingVerification.keyPrefix) || key.hasPrefix(PendingVerification.legacyKeyPrefix) {
            guard let data = value as? Data,
                  let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  entry.username == username else { continue }
            defaults.removeObject(forKey: key)
        }
    }
}

/// ログインに失敗したあと、確認への入口を出すか。
///
/// 🔴 **確認の済んでいない人が、確認画面へ戻れなかった。** 登録はメールアドレスを別名に
/// しているので、未確認のうちは別名でログインできず、Cognito は `UserNotConfirmed` ではなく
/// 「違います」（NotAuthorized）や「見つかりません」（UserNotFound）で答えることがある
/// （本物の Cognito では確かめていない）。その回は `lastFailureWasUnconfirmed` が当たらず、
/// 入口（`verificationOffer`）も一度も出ていなかった。
/// **この端末に登録の ID の控えがあるときだけ**出す（端末の控えを見るだけなので、アカウントの
/// 有無は漏れない）。ログイン・確認・aliasExists で控えに使い終えた印を付けるので、確認済みの
/// 人に古い控えで出ることはない（`PendingVerificationStore.forgetSignUp`）
enum SignInRecovery {
    static func offersVerification(after failure: AuthFailure, hasPendingSignUp: Bool) -> Bool {
        guard hasPendingSignUp else { return false }
        return failure == .notAuthorized || failure == .userNotFound
    }

    /// 送り直しで「この登録はもう使えない」と断られた（見つからない・無効）回の案内。
    /// 「見つかりません」「違います」をそのまま出すと、送り直しの答えとして意味が通らず、
    /// ログインの画面でアカウントの有無を見せない方針（`AuthStore.signIn`）とも食い違う
    static let unusableSignUpNotice = L(
        "この登録はもう使えません。もう一度登録するか、パスワードをお忘れの場合は「パスワードを忘れた」から再設定してください。",
        "This sign-up can no longer be used. Sign up again, or use \"Forgot password?\" if you forgot your password.")

    /// 送り直しの断られ方から選ぶ（Cognito は、確認済みの利用者への送り直しを InvalidParameter で断る）
    static func notice(forUnusable failure: AuthFailure) -> String {
        failure == .invalidParameter ? alreadyConfirmedNotice : unusableSignUpNotice
    }

    /// 登録で「すでに登録されています」と断られ、控えの登録にも送り直せなかった回（Web の
    /// `app/signup/page.tsx` と同じ文）
    static let existingAccountMessage = L(
        "このメールアドレスはすでに登録されています。ログインするか、「パスワードを忘れた」から再設定してください。",
        "This email is already registered. Sign in, or use \"Forgot password?\" to reset your password.")

    /// 送り直しで InvalidParameter（Cognito が確認済みの利用者への送り直しを断る答え）が返った
    /// 回の案内。確認済みの人に「メールアドレスの形式か…」（invalidParameter の文）を出さない
    static let alreadyConfirmedNotice = L(
        "この登録は確認が済んでいるようです。パスワードをお忘れの場合は「パスワードを忘れた」から再設定してください。",
        "This sign-up seems to be verified already. If you forgot your password, use \"Forgot password?\".")
}
