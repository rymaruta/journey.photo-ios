import Foundation
import Combine

/// 撮影地を探すために、写真を AI のサーバーへ送ってよいか（2026-12-26 owner 承認・審査 5.1.2(i)）。
///
/// 文を送る同意（`AIServerConsent`）とは別に聞く。送る物が写真で、許したあとは自動で送るため。
///
/// - 聞くのは、撮影地の欄の下の「AI に写真を見せて探す」を押したときと、こちらから1回だけ（撮影地の見つからない写真が
///   下書きにあるとき・`DraftPlaceOffer`・2026-12-27）。「見せて探す」を押すまで1枚も送らない
/// - こちらから聞くのは1人1回。シートが一度でも出た人（押して開いた、払って閉じた）には、こちらからは出さない。
///   シートを出せなかった回は数えない。許した人は、許しと一緒に忘れる（ログアウトして入り直したら、また1回聞ける）
/// - 許したあとは、選んだ写真も下書きの写真も自動で送る（シートの文に書いてある）
/// - 「iPhone の中だけで探す」を押したら二度と聞かない。設定でいつでも変えられる。払って閉じただけなら、答えていない
/// - 人ごとに、端末だけに覚える。ログアウトで消すのは「許した」だけ（「使わない」は残し、入り直しても聞かない）。退会で全部消す
/// - 送る直前に `requireAccepted` を通す（`PhotoPlaceService`）。画面が聞き忘れても送らない
@MainActor
final class PhotoPlaceConsent: ObservableObject {

    enum Answer: Equatable, Sendable { case unanswered, accepted, declined }

    /// 送る内容や送り先を変えたら上げる。上げると、許した人にもう一度聞く
    nonisolated static let currentVersion = 1
    nonisolated static let baseKey = "ai.photoPlace.consent"
    /// シートを見せた版（こちらから聞くのは1回だけ）
    nonisolated static let shownKey = "ai.photoPlace.shown"
    nonisolated private static let declinedValue = -1

    static let shared = PhotoPlaceConsent(presenter: { handle, onDecline in
        await AIServerConsentPresenter.present(handle: handle, copy: PhotoPlaceConsentText.sheet, onDecline: onDecline)
    })

    typealias Presenter = @MainActor (AIConsentSheetHandle, @escaping @MainActor () -> Void) async -> Bool

    @Published private(set) var answer: Answer
    /// 許した時に呼ぶ（下書きの写真を探し直す）
    var onAccept: (() -> Void)?
    /// 「使わない」と答えた、許しを取り消した時に呼ぶ（落とした部品を消す・`PlacePartsCenter`）
    var onDecline: (() -> Void)?
    private(set) var userId: String?
    private let defaults: UserDefaults
    private let presenter: Presenter
    private var isAsking = false

    init(defaults: UserDefaults = .standard, userId: String? = AIServerConsent.currentUserId, presenter: @escaping Presenter) {
        if PreviewSession.asksPhotoPlace { Self.removeData(for: PreviewSession.userId, defaults: defaults) }
        self.defaults = defaults
        self.userId = userId
        self.presenter = presenter
        answer = Self.answer(of: userId, defaults: defaults)
    }

    /// 人が替わった（ログイン、ログアウト、別の人）
    func use(userId: String?) {
        self.userId = userId
        answer = Self.answer(of: userId, defaults: defaults)
    }

    /// こちらから聞いてよいか。まだ答えていなくて、シートを一度も見せていない人だけ
    var mayOffer: Bool {
        guard !isAsking, answer == .unanswered, let key = PerUserFlag.key(base: Self.shownKey, userId: userId) else { return false }
        return defaults.integer(forKey: key) < Self.currentVersion
    }

    /// 聞く。許したら true。出ている間にもう一度頼まれても、2枚目は出さない
    func request() async -> Bool {
        guard let asked = userId, !asked.isEmpty, !isAsking else { return false }
        if answer == .accepted { return true }
        isAsking = true
        defer { isAsking = false }
        let handle = AIConsentSheetHandle()
        handle.onShown = { [weak self] in self?.noteShown(to: asked) }
        let ok = await presenter(handle) { [weak self] in self?.set(Self.declinedValue, for: asked) }
        // 答えたのは聞いた人（待つ間に人が替わっても、次の人の答えにしない）
        if ok { set(Self.currentVersion, for: asked) }
        guard ok, userId == asked else { return false }
        onAccept?()
        return true
    }

    /// 設定でオフにした。以後送らない、聞かない
    func decline() {
        guard let userId else { return }
        set(Self.declinedValue, for: userId)
    }

    private func noteShown(to person: String) {
        guard let key = PerUserFlag.key(base: Self.shownKey, userId: person) else { return }
        defaults.set(Self.currentVersion, forKey: key)
    }

    private func set(_ value: Int, for person: String) {
        guard let key = PerUserFlag.key(base: Self.baseKey, userId: person) else { return }
        defaults.set(value, forKey: key)
        guard person == userId else { return }
        answer = Self.answer(of: person, defaults: defaults)
        if answer == .declined { onDecline?() }
    }

    nonisolated static func answer(of userId: String?, defaults: UserDefaults = .standard) -> Answer {
        guard let key = PerUserFlag.key(base: baseKey, userId: userId) else { return .unanswered }
        let value = defaults.integer(forKey: key)
        if value == declinedValue { return .declined }
        return value >= currentVersion ? .accepted : .unanswered
    }

    /// 写真を送る直前に呼ぶ。許していなければ投げて送らない
    nonisolated static func requireAccepted(userId: String?, defaults: UserDefaults = .standard) throws {
        guard answer(of: userId, defaults: defaults) == .accepted else { throw AIServerConsent.NotAccepted() }
    }

    nonisolated static func signedOut(_ userId: String?, defaults: UserDefaults) {
        if answer(of: userId, defaults: defaults) == .accepted { removeData(for: userId, defaults: defaults) }
    }

    nonisolated static func removeData(for userId: String?, defaults: UserDefaults) {
        for base in [baseKey, shownKey] {
            if let key = PerUserFlag.key(base: base, userId: userId) { defaults.removeObject(forKey: key) }
        }
    }
}

/// 聞くシート、欄の下の口、設定の行の文。
/// どこへ送るか、許したあとは自動で送ること、送らない物は、審査 5.1.2(i) の開示なので縮めない。使っている AI の名前は出さない
enum PhotoPlaceConsentText {
    /// 欄の下の口
    static var link: String { L("AI に写真を見せて探す", "Show the photo to AI to find the place") }
    static var title: String { L("写真を AI に見せて、撮影地を探しますか？", "Show photos to AI to find where they were taken?") }
    static var lead: String {
        L("位置情報の無い写真で、iPhone の中で分からなかったときだけ、その写真を小さくしてサーバーに送り、委託先の AI で撮影地を探します。",
          "Only when a photo has no location and your iPhone can\u{2019}t tell where it was taken, a smaller copy is sent to our servers and processed by an AI provider acting on our behalf.")
    }
    static var automatic: String {
        L("このあとは、選んだ写真も下書きの写真も、聞かずに自動で送ります",
          "From then on, photos you pick and photos in your drafts are sent automatically, without asking again")
    }
    static var notSent: String {
        L("写真の位置情報、題、説明、名前は送りません。送った写真は残しません",
          "Location, title, description and your name are not sent. The photo isn\u{2019}t kept")
    }
    static var suggests: String { L("候補を出すだけで、勝手に入れません", "It only suggests places. Nothing is filled in for you") }
    static var note: String { L("設定からいつでもやめられます。", "You can turn this off anytime in Settings.") }
    static var agree: String { L("見せて探す", "Show and search") }
    static var cancel: String { L("iPhone の中だけで探す", "Search on this iPhone only") }

    static var settingTitle: String { L("撮影地を探すときに写真を AI に見せる", "Show photos to AI to find places") }
    static var settingDetail: String {
        L("位置情報が無く、iPhone の中で分からない写真だけを自動で送ります",
          "Automatically sends only photos with no location that your iPhone can\u{2019}t place")
    }

    static var sheet: AIServerConsentSheet.Copy {
        .init(title: title, lead: lead,
              points: [.init(symbol: "photo.on.rectangle", text: automatic), .init(symbol: "lock", text: notSent),
                       .init(symbol: "hand.tap", text: suggests)],
              note: note, agree: agree, cancel: cancel, identifier: "photoPlaceConsent", isTall: true)
    }
}
