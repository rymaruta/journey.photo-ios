import Foundation

/// **送っている途中と、送れなかった1通の箱**（1対1とグループの会話・2026-12-21）。
///
/// 前は送る1通を会話の画面だけが持っていたので、送れないまま会話から戻ると、写真も場所も文も跡なく消えた。
/// - 会話ごとに覚え、開き直したら「送れませんでした」と「もう一度送る」のまま戻す。鍵（`DMOutgoing.clientId`）も同じなので、
///   送り直しても二重に入らない（サーバーは1対1もグループも、同じ鍵の1通を二度入れない）
/// - 画面を離れたあとに送れた・送れなかった結果もここに書く。開いている画面は `settlements` で受け取る
/// - 覚えるのは**アプリを開いている間だけ**（端末に保存しない）。**別の人が入ったら捨てる**（`TypingDrafts` と同じ）
@MainActor
final class DMOutbox {
    typealias Place = TypingDrafts.Place

    /// 片づいた1通
    struct Settled: Equatable, Sendable {
        enum Outcome: Equatable, Sendable {
            case delivered(DMMessage)
            case failed
            /// 断られて外した。打った文は欄に戻す（`toField`）
            case withdrawn(toField: Bool, reason: String?)
        }
        let clientId: String
        let outcome: Outcome
    }

    private struct Watcher {
        let place: Place
        let continuation: AsyncStream<Settled>.Continuation
    }

    /// アプリを開いている間の箱（どの画面からも同じもの）
    static let shared = DMOutbox()

    private var boxes: [Place: [DMOutgoing]] = [:]
    private var watchers: [UUID: Watcher] = [:]
    private var owner: String?

    init() {}

    /// その会話の、まだ届いていない通（古い順）
    func items(on place: Place) -> [DMOutgoing] { boxes[place] ?? [] }

    /// 送り始めた（送り直しも）。同じ鍵の1通は置き換える
    func put(_ item: DMOutgoing, on place: Place) {
        var items = boxes[place] ?? []
        if let i = items.firstIndex(where: { $0.clientId == item.clientId }) {
            items[i] = item
        } else {
            items.append(item)
        }
        boxes[place] = items
    }

    func delivered(_ clientId: String, on place: Place, message: DMMessage) {
        remove([clientId], on: place)
        notify(place, Settled(clientId: clientId, outcome: .delivered(message)))
    }

    func failed(_ clientId: String, on place: Place, reason: String) {
        // 箱に無い（人が替わった・会話を消した・別の読み直しで届いていた）ものは戻さない
        guard let i = boxes[place]?.firstIndex(where: { $0.clientId == clientId }) else { return }
        boxes[place]?[i].phase = .failed(reason)
        notify(place, Settled(clientId: clientId, outcome: .failed))
    }

    func withdrawn(_ clientId: String, on place: Place, toField: Bool = false, reason: String? = nil) {
        remove([clientId], on: place)
        notify(place, Settled(clientId: clientId, outcome: .withdrawn(toField: toField, reason: reason)))
    }

    /// 忘れる（読んだ会話に入っていた・自分で消した）
    func remove(_ clientIds: Set<String>, on place: Place) {
        let rest = items(on: place).filter { !clientIds.contains($0.clientId) }
        boxes[place] = rest.isEmpty ? nil : rest
    }

    /// 会話を消した・グループから抜けた
    func removeAll(on place: Place) { boxes[place] = nil }

    /// 今の人を知らせる（`RootView`）。別の人が入ったら捨てる（ログアウトの nil では捨てない）
    func userChanged(to next: String?) {
        guard let next else { return }
        if let owner, owner != next { boxes = [:] }
        owner = next
    }

    /// その会話で片づいた通を、開いている間に流す。**呼んだ時点から取りこぼさない**
    func settlements(on place: Place) -> AsyncStream<Settled> {
        let (stream, continuation) = AsyncStream<Settled>.makeStream()
        let id = UUID()
        watchers[id] = Watcher(place: place, continuation: continuation)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeWatcher(id) }
        }
        return stream
    }

    private func removeWatcher(_ id: UUID) { watchers[id] = nil }

    private func notify(_ place: Place, _ settled: Settled) {
        for watcher in watchers.values where watcher.place == place { watcher.continuation.yield(settled) }
    }
}
