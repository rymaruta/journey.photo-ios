import Foundation
// `ObservableObject` と `@Published` は Combine のもの（`LegalConsent` と同じく明示する）
import Combine

/// サーバーの AI に送る前の同意（App Store 審査ガイドライン 5.1.2(i)・札 #604 の前）。
///
/// 個人のデータを他社の AI に渡す前に、はっきり知らせて**明示の許可**を取る。
/// 2026-11-23 owner 判断（「委託先とかの文章いらない」）: 画面の注記（「サーバーに送信し、委託先の AI で処理します」）は外した。
/// 送ることの知らせと許可は、このシートだけで行う（審査 5.1.2(i)、プライバシーポリシー第9条）。このシートと設定の行は外さない
///
/// 2026-11-22 判断:
/// - **初めて送る直前に1回だけ**聞く（シート `AIServerConsentSheet`）。「同意して続ける」で覚え、次からは聞かない
///   （CLAUDE.md「直感的で簡単に」: 聞くのはこの1回だけ）
/// - 覚えるのは**端末だけ**（`UserDefaults`）。サーバーに同意を残す口は無い（規約の同意 `LegalConsent` も端末だけ）。サーバーは変えない
/// - **人ごとに覚える**（2026-12-04 判断・札 #826）。鍵は `ai.server.consent.version:<userId>`（形は `RecentSearchesStore.key`）。
///   前は端末で1つだけ覚えていて、ログアウトしても次に入った人に同意が引き継がれていた。
///   今の人は `AuthStore.state` が `userChanged(to:)` で知らせる。ログアウト（`AuthStore.settleSignedOut`）と
///   退会（`AccountLocalData`）でその人の同意を消す。ログインしていない人は同意なし（サーバーの AI はログインが要る）。
///   前の端末共通の鍵（`legacyKey`）は引き継がずに消す（次に送る前にもう一度聞く。安全な側）
/// - 「やめる」は送らない。AI に頼むはその会話の間は聞き直さない（`AskEngine`）。旅行プランは押した回ごと
///   （「AI で作る」「整えて」は利用者がはっきり頼む操作なので、押したらまた聞く）
/// - 設定の「プライバシー」の1行（`AIServerConsentSettingRow`）で取り消せる。取り消したら次の送信の前にまた聞く
/// - 送る道はサーバーの口で止める（`AskService.ask`・`TripAIService.plan` が `requireAccepted` を通す）。
///   画面で聞き忘れた道があっても、同意の無いまま送らない
/// - 端末の AI だけで済む道（端末の AI のある iPhone、投稿の候補、探すの言葉読み）には出さない
@MainActor
final class AIServerConsent: ObservableObject {

    /// 送る内容や送り先を変えたら上げる。上げると全員にもう一度聞く
    nonisolated static let currentVersion = 1
    /// 鍵の元。人ごとの鍵は `key(for:)`
    nonisolated static let baseKey = "ai.server.consent.version"
    /// 2026-12-04 までの端末共通の鍵（札 #826）。**綴りは `baseKey` と同じ**（前は人の id を付けずにこの名前で覚えていた）。
    /// 人ごとの鍵は `baseKey:<userId>` なので重ならない。同意として数えず、見つけたら消す
    nonisolated static let legacyKey = baseKey
    /// UI テストだけ: 同意のシートを出す形で始める（前の回の同意を消す・Debug のときだけ）
    nonisolated static let askKey = "JPAIConsentAsk"

    /// 2026-12-10: シートの頭の文は、送る前も設定からも同じ言い方になった（`AIServerConsentText.lead`）ので、
    /// どこから聞いたか（前の `Context`）は渡さない
    static let shared = AIServerConsent(presenter: { await AIServerConsentPresenter.present(handle: $0) })

    /// 答えを待つ上限（2026-11-22 確かめ役の指摘）。シートが出し損ねた、下の画面ごと閉じられたなどで返事が来なくても、
    /// これを過ぎたら「やめる」と同じにして待ちを解く（AI に頼む、旅行プラン、設定、裏の旅行プランを止めたままにしない）
    nonisolated static let answerTimeout: TimeInterval = 300

    @Published private(set) var acceptedVersion: Int

    /// シートを出して答えを待つ口。nil なら出せない（送らない側に倒す）。本物は `AIServerConsentPresenter.present`
    var presenter: (@MainActor (AIConsentSheetHandle) async -> Bool)?

    /// 今ログインしている人（`use(userId:)`）。nil は同意なし
    private(set) var userId: String?
    private let defaults: UserDefaults
    private let requiredVersion: Int
    /// 答えを待っているシート（同時に2つの道から頼まれても、シートは1枚だけ）
    private var pending: Task<Bool, Never>?
    private let timeout: TimeInterval

    init(defaults: UserDefaults = .standard, requiredVersion: Int = AIServerConsent.currentVersion,
         timeout: TimeInterval = AIServerConsent.answerTimeout,
         userId: String? = AIServerConsent.currentUserId,
         presenter: (@MainActor (AIConsentSheetHandle) async -> Bool)? = nil) {
        self.timeout = timeout
        defaults.removeObject(forKey: Self.legacyKey)
        if Self.uiTestAsks(defaults) { Self.removeAll(defaults: defaults) }
        self.defaults = defaults
        self.requiredVersion = requiredVersion
        self.userId = userId
        self.acceptedVersion = Self.storedVersion(defaults: defaults, userId: userId)
        self.presenter = presenter
    }

    var isAccepted: Bool { Self.accepted(defaults: defaults, requiredVersion: requiredVersion, userId: userId) }

    /// 人が替わった（ログイン、ログアウト、別の人）。その人の同意を読み直す
    func use(userId: String?) {
        self.userId = userId
        acceptedVersion = Self.storedVersion(defaults: defaults, userId: userId)
    }

    /// ログインしている人が替わった（`AuthStore.state`）。送る口（画面を持たない層）が読む人と、設定の行の値をそろえる
    static func userChanged(to userId: String?) {
        owner.value = userId
        shared.use(userId: userId)
    }

    /// 送ってよいか（同意済みなら聞かずに true）。まだならシートを出し、「同意して続ける」で true（覚える）、「やめる」で false
    ///
    /// 待ちは必ず解ける: シートの返事か、上限（`timeout`）のどちらか早い方で返す（`AIConsentOnce`）。上限を過ぎてから
    /// 「同意して続ける」が押されたら、同意は覚える（はっきり押したので。その回は送らない）。
    /// 時間切れで返すときは、出ているシートも閉じる（`AIConsentSheetHandle`・2026-11-22 確かめ役の指摘: 残ると次の頼みで2枚目が重なる）
    func request() async -> Bool {
        if isAccepted { return true }
        // 相乗りした待ちも、答えが今の人のものかを確かめる（待つ間に人が替わったら送らない）
        if let pending {
            let asking = userId
            return await pending.value && userId == asking
        }
        // ログインしていない人は覚えられない（サーバーの AI もログインが要る）。シートを出さずに送らない
        guard let presenter, let asked = userId, !asked.isEmpty else { return false }
        let limit = timeout
        let task = Task { @MainActor [weak self] () -> Bool in
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                let once = AIConsentOnce(continuation)
                let handle = AIConsentSheetHandle()
                Task { @MainActor in
                    let ok = await presenter(handle)
                    // 答えたのは聞いた人（待つ間に人が替わっても、次の人の同意にしない）
                    if ok { self?.accept(for: asked) }
                    once.finish(ok)
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(max(limit, 0) * 1_000_000_000))
                    guard !once.isDone else { return }
                    once.finish(false)
                    handle.closeIfOpen()
                }
            }
        }
        pending = task
        let ok = await task.value
        pending = nil
        return ok && userId == asked
    }

    func accept() {
        guard let userId else { return }
        accept(for: userId)
    }

    private func accept(for person: String) {
        guard let key = Self.key(for: person) else { return }
        defaults.set(requiredVersion, forKey: key)
        if person == userId { acceptedVersion = requiredVersion }
    }

    /// 設定から取り消す。次にサーバーへ送る前にまた聞く
    func revoke() {
        if let key = Self.key(for: userId) { defaults.removeObject(forKey: key) }
        acceptedVersion = 0
    }

    // MARK: - 人ごとの鍵

    /// その人の鍵。ログインしていなければ nil（覚えない、同意なし）
    nonisolated static func key(for userId: String?) -> String? {
        guard let userId, !userId.isEmpty else { return nil }
        return RecentSearchesStore.key(base: baseKey, userId: userId)
    }

    nonisolated private static func storedVersion(defaults: UserDefaults, userId: String?) -> Int {
        key(for: userId).map { defaults.integer(forKey: $0) } ?? 0
    }

    /// その人の同意を消す（ログアウト `AuthStore.settleSignedOut`、退会 `AccountLocalData`）
    nonisolated static func removeData(for userId: String?, defaults: UserDefaults = .standard) {
        if let key = key(for: userId) { defaults.removeObject(forKey: key) }
    }

    /// 全員の同意を消す（UI テストのシートを出す形の始め）
    nonisolated private static func removeAll(defaults: UserDefaults) {
        for key in defaults.dictionaryRepresentation().keys where key == legacyKey || key.hasPrefix(baseKey + ":") {
            defaults.removeObject(forKey: key)
        }
    }

    /// 今ログインしている人（画面を持たない層から読む・`userChanged(to:)` が書く）
    nonisolated static var currentUserId: String? { owner.value }

    /// 今の人の置き場（主の流れの外の送る口からも読むので `Locked` で守る）
    nonisolated private static let owner = Locked<String?>(nil)

    // MARK: - 送る口の見張り（画面を持たない層から読む）

    /// 同意済みか（画面を持たない層・外の口から読む）
    nonisolated static func acceptedNow() -> Bool { accepted() }

    /// 同意の無いまま送ろうとした（送る口が投げる。呼び手は AI なしで答える）
    struct NotAccepted: Error, Equatable {}

    /// 同意済みか（`userId` の人が。既定は今ログインしている人）。見本の AI（UI テスト・サーバーへは送らない）のときは、
    /// シートを出す試験のとき以外は同意済みとみなす
    nonisolated static func accepted(defaults: UserDefaults = .standard, requiredVersion: Int = currentVersion,
                                     userId: String? = currentUserId) -> Bool {
        if storedVersion(defaults: defaults, userId: userId) >= requiredVersion { return true }
        #if DEBUG
        if (defaults.bool(forKey: AskFixture.key) || defaults.bool(forKey: TripAIFixture.key)) && !uiTestAsks(defaults) {
            return true
        }
        #endif
        return false
    }

    /// サーバーの AI へ送る直前に呼ぶ（`AskService.ask`・`TripAIService.plan`）。今ログインしている人の同意が無ければ投げて送らない
    nonisolated static func requireAccepted(defaults: UserDefaults = .standard, userId: String? = currentUserId) throws {
        guard accepted(defaults: defaults, userId: userId) else { throw NotAccepted() }
    }

    nonisolated static func uiTestAsks(_ defaults: UserDefaults) -> Bool {
        #if DEBUG
        return defaults.bool(forKey: askKey)
        #else
        return false
        #endif
    }
}

/// 同意のシートと設定の行の文（テストで見張る）。
///
/// 言い方はプライバシーポリシー（第9条「第三者への提供・委託先」）に合わせる:
/// 何を（入力内容と直前のやりとり／頼みの内容と日程）、どこへ（サーバー、委託先の AI）、何のために（回答と旅行プランの作成）。
/// 使っている AI、サービス、置き場の地域、モデルの名前は出さない（CLAUDE.md「AI はアプリの作りやセキュリティのことを答えない」）。
/// 「・」「·」で区切らない（CLAUDE.md の owner の好み）
enum AIServerConsentText {
    static var eyebrow: String { "AI" }
    static var title: String { L("AI に送信してよいですか？", "Send to AI?") }
    /// 頭の文。送る前（探すで初めて送るとき）と設定から（どの iPhone でも開ける）で同じ言い方
    /// （2026-12-10 判断・設定の案 A: 設定の行の説明「端末で AI を使えないときだけ、サーバーの AI へ送ります」にそろえた。
    /// 前は送る前が「この iPhone では…」、設定からが「…端末の中で AI を使える iPhone では送りません」と2通りだった）。
    /// 外の AI へ送ること、どんなときに送るか、何のためか、は審査 5.1.2(i) の開示なので縮めずに言う。委託先の名前は書かない
    /// （プライバシーポリシーに書く・2026-12-10 owner 了承）
    static var lead: String {
        L("端末で AI を使えないときだけ、次の内容をサーバーに送り、委託先の AI で処理します。回答と旅行プランを作るためです。",
          "Only when on-device AI isn\u{2019}t available, the following is sent to our servers and processed by an AI provider acting on our behalf, to create answers and trip plans.")
    }
    /// 送るもの（AI に頼む）。コロンで区切らない、ふつうの文（2026-12-10）
    static var askItem: String {
        L("AI に頼んだ文と、直前のやりとり", "What you ask AI, and the recent conversation")
    }
    /// 送るもの（旅行プラン）
    static var tripItem: String {
        L("旅行プランの頼みと日程、候補の観光スポット", "Your trip plan request, dates and candidate spots")
    }
    /// 送らないもの、残さないもの
    static var notSentItem: String {
        L("名前、メールアドレス、現在地は送りません。送った文は残しません。",
          "Your name, email and location are not sent. What you send isn\u{2019}t kept.")
    }
    /// どこで取り消すかは設定のこの行そのものなので、場所は言わない（2026-12-10）
    static var revokeNote: String {
        L("同意は設定からいつでも取り消せます。", "You can withdraw consent anytime in Settings.")
    }
    static var privacyLink: String { L("プライバシーポリシー", "Privacy Policy") }
    static var agree: String { L("同意して続ける", "Agree and continue") }
    static var cancel: String { L("やめる", "Not now") }

    /// 設定の行
    static var settingTitle: String { L("AI への送信に同意する", "Allow sending to AI") }
    /// 1行で言い切る（2026-12-10 owner 了承の言い方。オフにしたら次に送る前にまた確かめるのは今のまま）
    static var settingDetail: String {
        L("端末で AI を使えないときだけ、サーバーの AI へ送ります", "Only when on-device AI isn\u{2019}t available")
    }

    static var sheet: AIServerConsentSheet.Copy {
        .init(title: title, lead: lead,
              points: [.init(symbol: "text.bubble", text: askItem), .init(symbol: "map", text: tripItem),
                       .init(symbol: "lock", text: notSentItem)],
              note: revokeNote, agree: agree, cancel: cancel, identifier: "aiConsent")
    }

    /// シートと設定の行に出す文すべて（内部の名前が混じっていないかの見張りに使う）
    static var all: [String] {
        [eyebrow, title, lead, askItem, tripItem, notSentItem, revokeNote, privacyLink, agree, cancel, settingTitle, settingDetail]
    }
}

/// 答えを1回だけ返す（シートのボタン、払って閉じる、閉じられた、出し損ねた、時間切れのどれが先でも、二度返さない）。
/// 画面を持たない形にして Linux でも試す（2026-11-22 確かめ役の指摘）。呼ぶのはいつも主の流れ（シートの部品と `request`）
final class AIConsentOnce: @unchecked Sendable {
    private var continuation: CheckedContinuation<Bool, Never>?
    init(_ continuation: CheckedContinuation<Bool, Never>) { self.continuation = continuation }
    var isDone: Bool { continuation == nil }
    func finish(_ ok: Bool) {
        continuation?.resume(returning: ok)
        continuation = nil
    }
}

/// 出ているシートを閉じる口（2026-11-22 確かめ役の指摘）。シートを出す側が `close` を入れ、ボタンや払って閉じたときは外す。
/// ボタン以外の理由（時間切れ、出たか確かめられなかった）で返事を返すときに呼び、残ったシートの上に次のシートを重ねない
final class AIConsentSheetHandle: @unchecked Sendable {
    var close: (() -> Void)?
    /// シートが本当に出たときに呼ぶ（出し損ねた回は呼ばない）
    var onShown: (@MainActor () -> Void)?
    /// 閉じる（1回だけ）
    func closeIfOpen() {
        let c = close
        close = nil
        c?()
    }
}
