import Foundation
import Combine

/// 写真から行き先を選ぶ画面の状態（`TripPickerView`・`TripPickerDraftView`）。
///
/// 札の山（`TripPicker.deck`）を1枚ずつめくり、**行きたい／見送る**を積む。
/// 積んだ順に「ひとつ戻す」で戻せる。下書きは選んだ場所から**毎回作り直す**
/// （地域で束ねる・日へ割り振るのは `TripPicker`）。
///
/// 「行きたい」への出し入れ（`WishlistSync`）は画面が呼ぶ。ここは**1本ずつ流す列**
/// （`enqueueWish`）だけを持つ——入れる途中で「ひとつ戻す」を押すと、外す要求が
/// 送信中の印（`isSending`）で捨てられ、戻したのに「行きたい」に残っていた、を防ぐ。
@MainActor
final class TripPickerModel: ObservableObject {

    enum Status: Equatable { case loading, loaded, failed }
    enum Choice: Equatable { case want, skip }

    struct Decision: Equatable {
        let spot: OfficialSpot
        let choice: Choice
        /// 決めた時点で**もう「行きたい」に入っていた**か。入っていたら、足しも外しもしない
        /// （山は開いた時点の写しで除くので、起動時の同期が済む前は入っている場所も出る。
        ///  「ひとつ戻す」で本人が前から入れていた場所を外さない）
        var wasWanted = false
    }

    @Published private(set) var status: Status = .loading
    @Published private(set) var deck: [OfficialSpot] = []
    /// めくった札。**並びは押した順**（「ひとつ戻す」は後ろから戻す）
    @Published private(set) var decisions: [Decision] = [] { didSet { onPickedChange?() } }
    /// 下書きで「このプランから外す」を押した場所（`spotId`）。**「行きたい」からは外さない**
    @Published private(set) var removed: Set<String> = [] { didSet { onPickedChange?() } }
    /// 選んだ場所（`picked`）が変わりうるとき（作る流れが下書きに映す・2026-11-10 札 #521）
    var onPickedChange: (() -> Void)?
    /// 詳細（写真・季節の文）を一度頼み終えた場所（`spotId`・`applyDetails`）。
    /// 頼み終えても写真が無い札は読み込み中の輪を止める（`TripPicker.cardFace`）
    @Published private(set) var detailTried: Set<String> = []
    /// 山を `fallbackExcluding` で作り直した（前に見た札を除くと空だった・`load`）
    @Published private(set) var restarted = false

    /// 下書きの保存の最中。**板を閉じさせない**——閉じた後に保存が届くと、失敗が誰にも見えず、
    /// 開き直した次の板を勝手に閉じて前のプランを開いていた
    @Published var saving = false

    /// この板の中で「行きたい」に足した場所（`spotId`）。**戻しても消さない**。
    /// 「前から入っていたか」を控えの `contains` だけで決めると、足す→戻す（外す要求が列で待つ）
    /// →また行きたい、で控えにまだ残っているため「前から」と読み、足さずに外していた
    private var addedHere: Set<String> = []
    /// 場所ごとに、足す要求を積んだ回数（印の世代）。**外し終えたときに消してよいかを決める**
    private var addGeneration: [String: Int] = [:]

    /// 決める前に呼ぶ。控えに入っていても、**この板で足したものは「前から」ではない**
    func wasWantedBefore(_ spotId: String, inWishlist: Bool) -> Bool {
        inWishlist && !addedHere.contains(spotId)
    }

    /// 「行きたい」に入れられなかった場所（`spotId`・圏外、上限）。もう一度足して入れば外れる
    @Published private(set) var wishFailed: Set<String> = []

    /// 足す要求の結果（列の順に届くので、最後の結果が残る）
    func noteWish(_ spotId: String, added: Bool) {
        if added { wishFailed.remove(spotId) } else { wishFailed.insert(spotId) }
    }

    /// 選んだ場所のうち「行きたい」に入った数（入れている途中も数える）。「入れました」と言う札に使う
    var wishedCount: Int { picked.filter { !wishFailed.contains($0.spotId) }.count }

    /// 足す要求を列に積んだ
    func markAdded(_ spotId: String) {
        addedHere.insert(spotId)
        addGeneration[spotId, default: 0] += 1
    }

    /// いまの印の世代（戻すときに控えて、外し終えたら `unmarkAdded` に渡す）
    func addedGeneration(_ spotId: String) -> Int { addGeneration[spotId] ?? 0 }

    /// 戻して「行きたい」から外せた。**次に控えに入っていたら、それは他で入れたもの**。
    ///
    /// 🔴 **戻した後にまた足していたら消さない。** 印は押した時点で付け、外した結果は列の
    /// 順で後から返る——行きたい→戻す→すぐ行きたい、で後の「行きたい」の印まで消し、次の
    /// 戻す→行きたいで「前から」と読んで足さずに外していた（a5d8fb4 の回帰）
    func unmarkAdded(_ spotId: String, generation: Int) {
        guard addGeneration[spotId] ?? 0 == generation else { return }
        addedHere.remove(spotId)
    }

    /// いまの札の位置（めくった数と同じ）
    var position: Int { decisions.count }

    var current: OfficialSpot? { deck.indices.contains(position) ? deck[position] : nil }
    /// 次の札（下に重ねて見せる・先に読み込ませる）
    var upcoming: OfficialSpot? { deck.indices.contains(position + 1) ? deck[position + 1] : nil }

    /// 選んだ場所（押した順）。下書きで外したものは入れない
    var picked: [OfficialSpot] {
        decisions.filter { $0.choice == .want && !removed.contains($0.spot.spotId) }.map(\.spot)
    }

    /// 選べる上限に届いたか（`TripPicker.pickMax`）
    var isFull: Bool { picked.count >= TripPicker.pickMax }

    /// 札の山を作る。**取れた後は作り直さない**（戻ってくるたびに混ぜ直すと、見た札がまた出る）
    ///
    /// - Parameters:
    ///   - fetch: 索引を取る口（`environment.spots.fetchIndex`）
    ///   - excluding: もう「行きたい」に入っている鍵。**開いた時点の写し**を渡す
    ///     （選んでいる間に入れた鍵で山を作り直さない）
    ///   - seed: 混ぜ方の種（画面は開くたびに新しく作る）
    ///   - fallbackExcluding: `excluding` で山が空になったときに使い直す鍵（撮影スポットを払う画面・2026-11-11:
    ///     前に見送った札を除いて空になったら、「行きたい」だけを除いて最初から）。使い直したら `restarted` が立つ
    func load(fetch: () async throws -> [OfficialSpot], excluding: Set<String>, seed: UInt64,
              fallbackExcluding: Set<String>? = nil) async {
        guard status != .loaded else { return }
        status = .loading
        do {
            let index = try await fetch()
            // 待っている間に別の読み込みが済んでいたら、そちらを残す
            guard status != .loaded else { return }
            deck = TripPicker.deck(from: index, excluding: excluding, seed: seed)
            if deck.isEmpty, let fallbackExcluding {
                deck = TripPicker.deck(from: index, excluding: fallbackExcluding, seed: seed)
                restarted = !deck.isEmpty
            }
            status = .loaded
        } catch {
            if Task.isCancelled { return }
            guard status != .loaded else { return }
            status = .failed
        }
    }

    // MARK: - 詳細（分けた置き場・2026-10-07）

    /// 詳細（写真・季節の文）を重ねる行。**いまの札から先の3枚と、選んだ場所**のうち、まだ索引だけの行
    var detailNeeds: [OfficialSpot] {
        let ahead = position < deck.count ? Array(deck[position..<min(deck.count, position + 3)]) : []
        return SpotDetailNeeds.indexOnly(ahead + picked)
    }

    /// 札と決めごとに詳細を重ねる。**並び・決めごとは変えない**（行の中身だけ差し替える）
    ///
    /// - Parameter fill: `environment.spots.withDetails`（全体・要る行 → 重ねた全体）
    func applyDetails(_ fill: ([OfficialSpot], [OfficialSpot]) async -> [OfficialSpot]) async {
        let needs = detailNeeds
        guard !needs.isEmpty else { return }
        let merged = await fill(deck, needs)
        // 詳細を一度頼んだ印。届いても写真が無かった行の札は、輪を回し続けずに面だけにする
        // （`TripPicker.cardFace`）
        detailTried.formUnion(needs.map(\.spotId))
        let byId = Dictionary(merged.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        deck = deck.map { byId[$0.spotId] ?? $0 }
        decisions = decisions.map {
            Decision(spot: byId[$0.spot.spotId] ?? $0.spot, choice: $0.choice, wasWanted: $0.wasWanted)
        }
    }

    /// いまの札を決める。**決めた場所**を返す（札が無い・上限で「行きたい」を足せないときは nil）
    @discardableResult
    func decide(_ choice: Choice, alreadyWanted: Bool = false) -> OfficialSpot? {
        guard let spot = current else { return nil }
        if choice == .want && isFull { return nil }
        decisions.append(Decision(spot: spot, choice: choice, wasWanted: choice == .want && alreadyWanted))
        return spot
    }

    /// ひとつ戻す。**戻した決めごと**を返す（行きたいだった場合、画面が「行きたい」から外す）
    @discardableResult
    func undo() -> Decision? {
        guard let last = decisions.popLast() else { return nil }
        removed.remove(last.spot.spotId)
        return last
    }

    /// 下書きから外す（札は戻さない・「行きたい」はそのまま）
    func remove(_ spotId: String) {
        removed.insert(spotId)
    }

    // MARK: - 「行きたい」への出し入れを1本ずつ流す

    private var wishQueue: Task<Void, Never>?

    /// 前の出し入れが終わってから `operation` を走らせる（押した順に届く）
    func enqueueWish(_ operation: @escaping @MainActor () async -> Void) {
        let previous = wishQueue
        wishQueue = Task { @MainActor in
            await previous?.value
            await operation()
        }
    }

    /// 流している出し入れが全部終わるまで待つ（試験用・保存の前に待つ）
    func waitForWishes() async {
        await wishQueue?.value
    }
}
