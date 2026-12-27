import Foundation

/// 旅行プランの一覧の「AI で作る」の段が、**次に開いたときに初めから同じ高さで場所を取る**ための控え（2026-12-27・札 #1099）。
///
/// 前は、カードと残りの回数の行が一覧より後に届いて上に割り込み、押そうとした一覧が下へ逃げていた。
/// 前回のカードの枚数と残りの回数を人ごとに覚えておき、読み終える前からその分を取る。
/// 数えるのはサーバー（`TripAIService`）で、ここの値は見せる高さを決めるためだけに使う
struct TripAIEntryMemory {

    struct Entry: Codable, Equatable {
        /// 前回出したカードの枚数。まだ一度も作っていなければ nil
        var cards: Int?
        /// 最後に聞いた今月の回数
        var usage: TripAIService.Usage?
    }

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private static let key = "journey-photo-trip-ai-entry"

    private func key(for userId: String) -> String { "\(Self.key):\(userId)" }

    func entry(for userId: String?) -> Entry {
        guard let userId, !userId.isEmpty, let data = defaults.data(forKey: key(for: userId)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else { return Entry() }
        return entry
    }

    func update(for userId: String?, _ change: (inout Entry) -> Void) {
        guard let userId, !userId.isEmpty else { return }
        let old = entry(for: userId)
        var new = old
        change(&new)
        guard new != old, let data = try? JSONEncoder().encode(new) else { return }
        defaults.set(data, forKey: key(for: userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(for: userId))
    }
}

/// 「AI で作る」の段のカードの出し方
enum TripAIEntryCards: Equatable {
    /// 作っている。`count` 枚分の骨組みで場所を取る
    case loading(count: Int)
    /// 台帳を読めなかった。骨組みと同じ高さの中で知らせる
    case failed(count: Int)
    case ready([TripAISuggestion])

    /// カードがある（作っている間も含む）。空の画面の文が「上のカード」と言ってよいか
    var hasCards: Bool {
        switch self {
        case .loading: return true
        case .failed: return false
        case .ready(let cards): return !cards.isEmpty
        }
    }

    /// 初めて開いた人に取っておく枚数（季節のカードは、台帳が読めればほぼ必ず1枚出る）
    static let firstCount = 1
    static let maxCount = 2

    /// - Parameters:
    ///   - made: 作り終えたカード（まだなら nil）
    ///   - failed: 台帳を読めなかった
    ///   - remembered: 前回出した枚数。**0 なら場所を取らない**（出さないと分かっている人の画面に空きを作らない）
    static func make(made: [TripAISuggestion]?, failed: Bool, remembered: Int?) -> TripAIEntryCards {
        if let made { return .ready(made) }
        let count = min(max(remembered ?? firstCount, 0), maxCount)
        guard count > 0 else { return .ready([]) }
        return failed ? .failed(count: count) : .loading(count: count)
    }
}

/// 残りの回数の行を出すか
enum TripAIRemainingBand {

    /// 残りが少なく、数える人だけに出す
    static func shows(_ usage: TripAIService.Usage) -> Bool {
        usage.remaining <= TripAILimits.warnAt && (usage.tier == "free" || usage.countsDevice)
    }

    /// 前に聞いた値から、開いた瞬間に出す行。月が替わっていたら（回数が戻っている）出さない
    static func remembered(_ usage: TripAIService.Usage?, now: Date = Date()) -> TripAIService.Usage? {
        guard let usage, shows(usage), usage.resetsOn == TripAIText.nextReset(now: now) else { return nil }
        return usage
    }

    /// 今の値が届いたあとの行。**一覧が出たあとに行を足さない**（`canGrow` が false）——次に開いたときと、
    /// 引っぱって更新したときに出る。使い切った人には、カードを押した先でも知らせる
    static func next(shown: TripAIService.Usage?, fetched: TripAIService.Usage, canGrow: Bool) -> TripAIService.Usage? {
        guard shows(fetched) else { return nil }
        return shown != nil || canGrow ? fetched : nil
    }
}
