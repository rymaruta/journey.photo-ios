import Foundation
import Combine

/// 旅の一冊の「その日のことば」の状態（決まりは `DayWords` の注記・デザインの頁24 案4）。
///
/// 一冊を開いたときに自分のことばを1回読み、日ごとに「下書き → 残す」を受け持つ。
/// 下書きは端末の AI（`DayWordsDrafter`）、残すのはサーバー（`DayWordsService`）。
/// **下書きはサーバーに送らない**（「このまま残す」か「直して残す」を押したときだけ送る）
@MainActor
final class DayWordsModel: ObservableObject {

    /// サーバーとの口（試験は差し替える）
    struct Backend: Sendable {
        var load: @Sendable () async throws -> [String: String]
        var save: @Sendable (_ day: String, _ text: String) async throws -> [String: String]

        static func live(_ service: DayWordsService) -> Backend {
            Backend(load: { try await service.myWords() },
                    save: { day, text in try await service.save(day: day, text: text) })
        }
    }

    enum Phase: Equatable {
        /// 読んでいる（骨組みを出す。0件の形を先に出さない）
        case loading
        case ready
        /// 読めなかった（「もう一度」を出す。「まだありません」の形にしない）
        case failed
    }

    @Published private(set) var phase: Phase = .loading
    /// 残したことば（日付 → 文）
    @Published private(set) var words: [String: String] = [:]
    /// 出した下書き（まだ残していない）
    @Published private(set) var drafts: [String: String] = [:]
    /// 下書きを書いている日
    @Published private(set) var drafting: Set<String> = []
    /// 下書きを作れなかった日（手で書くボタンに替える）
    @Published private(set) var draftFailed: Set<String> = []
    /// 残している日
    @Published private(set) var saving: Set<String> = []
    /// 残せなかった日と、その一文
    @Published private(set) var saveErrors: [String: String] = [:]
    /// 下書きの回数の上限に達しているか（押したときに見る）
    @Published private(set) var blocked: OnDeviceAIQuota.Block?

    /// Pro か（上限だけが変わる）。一冊の画面が自分のプロフィールの控えから入れる
    var isPro = false {
        didSet { if blocked != nil { blocked = quota.blocked } }
    }

    private let drafter: DayWordsDrafter.Run
    private let defaults: UserDefaults
    private let now: () -> Date
    /// 見本の下書き（`-JPOnDeviceAI sample`）も数えるか。ふだんは数えない（画面写真の試験で上限に届かせない）
    var countsSample = false

    init(drafter: @escaping DayWordsDrafter.Run = DayWordsDrafter.live,
         defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.drafter = drafter
        self.defaults = defaults
        self.now = now
    }

    var quota: OnDeviceAIQuota { OnDeviceAIQuota(OnDeviceAIQuota.dayWords(isPro: isPro), defaults: defaults, now: now) }
    private var quotaOn: Bool { OnDeviceAI.mode != .sample || countsSample }

    // MARK: - 読む

    /// 自分のことばを読む。人が替わったら前の人の分を消してから読む
    func load(_ backend: Backend) async {
        phase = .loading
        let started = generation
        do {
            let loaded = try await backend.load()
            guard !Task.isCancelled, started == generation else { return }
            words = loaded
            phase = .ready
        } catch {
            guard !Task.isCancelled, started == generation else { return }
            phase = .failed
        }
    }

    /// いま持っている分の持ち主（`open`）
    private var owner: String?
    /// 人が替わるたびに進む番号。待っている間に替わっていたら、前の人の答えを入れない
    private var generation = 0

    /// 一冊の画面が出た。**写真を1枚見て戻っただけのときは、下書きも読めたことばも残す**（2026-12-22。
    /// 前は出るたびに空にしていたので、残す前の下書きが消え、作った回数だけが減っていた）。
    /// 人が替わったときだけ空にする。まだ読めていなければ読む。`owner` が nil なら読まない
    func open(owner next: String?, backend: Backend) async {
        if next != owner {
            reset()
            owner = next
        }
        guard next != nil, phase != .ready else { return }
        await load(backend)
    }

    /// サインアウトや人の替わりで、前の人の分を残さない
    func reset() {
        generation += 1
        owner = nil
        phase = .loading
        words = [:]
        drafts = [:]
        drafting = []
        draftFailed = []
        saving = []
        saveErrors = [:]
        blocked = nil
    }

    // MARK: - 下書き

    /// 端末の AI に下書きを頼む。上限に達していれば頼まずに `blocked` を立てる
    func draft(day: String, input: DayWords.Input) async {
        guard !drafting.contains(day), drafts[day] == nil else { return }
        if quotaOn, let block = quota.blocked {
            blocked = block
            return
        }
        drafting.insert(day)
        draftFailed.remove(day)
        let started = generation
        let text = await drafter(input)
        guard started == generation else { return }
        drafting.remove(day)
        guard let text, !text.isEmpty else {
            draftFailed.insert(day)
            return
        }
        drafts[day] = text
        // 数えるのは画面に出した回だけ
        if quotaOn { quota.count() }
    }

    /// 下書きをやめる（何も送らない）
    func dropDraft(day: String) {
        drafts[day] = nil
        saveErrors[day] = nil
    }

    // MARK: - 残す

    /// その日のことばを残す（空なら消す）。残せたら真。**下書きは残せたときだけ消す**（失敗しても文を失わない）
    @discardableResult
    func save(day: String, text: String, backend: Backend) async -> Bool {
        guard !saving.contains(day) else { return false }
        let cleaned = DayWords.clean(text)
        guard DayWords.fits(cleaned) else {
            saveErrors[day] = Self.tooLongLine
            return false
        }
        saving.insert(day)
        saveErrors[day] = nil
        let started = generation
        defer { if started == generation { saving.remove(day) } }
        do {
            let saved = try await backend.save(day, cleaned)
            guard started == generation else { return true }
            words = saved
            drafts[day] = nil
            return true
        } catch {
            guard started == generation else { return false }
            saveErrors[day] = Self.failureLine(error)
            return false
        }
    }

    /// 編集の画面が、前の失敗の一文を消す
    func clearError(day: String) { saveErrors[day] = nil }

    nonisolated static var tooLongLine: String {
        L("\(DayWords.maxChars)字までで書いてください", "Keep it within \(DayWords.maxChars) characters")
    }

    /// 残せなかったときの一文。サーバーの文や通信の失敗の文があればそれ（上限の「400日分まで」など）、無ければ決まった文
    nonisolated static func failureLine(_ error: Error) -> String {
        (error as? APIError)?.errorDescription ?? fallbackFailure
    }

    nonisolated static var fallbackFailure: String {
        L("残せませんでした。もう一度お試しください", "Couldn't save. Please try again.")
    }
}
