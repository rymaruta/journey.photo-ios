import Foundation

/// **送っている途中と、送れなかった1通の箱**（1対1とグループの会話・2026-12-21）。
///
/// 前は送る1通を会話の画面だけが持っていたので、送れないまま会話から戻ると、写真も場所も文も跡なく消えた。
/// - 会話ごとに覚え、開き直したら「送れませんでした」と「もう一度送る」のまま戻す。鍵（`DMOutgoing.clientId`）も同じなので、
///   送り直しても二重に入らない（サーバーは1対1もグループも、同じ鍵の1通を二度入れない）
/// - 画面を離れたあとに送れた・送れなかった結果もここに書く。開いている画面は `settlements` で受け取る
/// - **アプリが終了しても残す**（2026-12-22・人ごとの端末のファイル・`DMOutboxStore`）。前はメモリだけで、終了すると消えた。
///   開き直したら「送れませんでした」で戻し、**自動では送らない**
/// - **人が替わるときの決まりは、送信待ちのストーリー（`StoryUploadCenter`）と同じ**（`userChanged`）: 本人が押したログアウトと退会、
///   別の人のログインで消す。期限切れと、圏外の起動で誰か分からなかった回は残す（同じ人が入り直せば続きから）
/// - ブロックした相手の会話の分は残す（会話ごと見えず、送れない。サーバーの会話と同じく、解除で戻る）。
///   消した会話・断ったリクエスト・抜けたグループの分は消す（`removeAll`）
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
    static let shared = DMOutbox(store: PreviewSession.localBackend ? nil : DMOutboxStore())

    private var boxes: [Place: [DMOutgoing]] = [:]
    private var watchers: [UUID: Watcher] = [:]
    /// 今の人。nil の間（起動して誰か分かる前）に入った通は、分かったときにその人の分として書く
    private var owner: String?
    /// まだ端末に書かない通（`put(savesNow:)`）
    private var unsaved: Set<String> = []
    /// 端末のファイル。nil なら開いている間だけ（試験・UI テストの見本の通信）
    private let store: DMOutboxStore?
    /// 今の人のファイルが在るのに読めなかった（端末のロックを一度も解いていない）。空で上書きしない
    private var isStoreUnreadable = false

    init(store: DMOutboxStore? = nil) {
        self.store = store
    }

    /// その会話の、まだ届いていない通（古い順）
    func items(on place: Place) -> [DMOutgoing] { boxes[place] ?? [] }

    /// 送り始めた（送り直しも）。同じ鍵の1通は置き換える。
    /// `savesNow` が偽なら、`save(_:)` を呼ぶまで端末に書かない（旅行プランの共有を待つ間の知らせの1通。
    /// ここで終了したら、共有していないのに「共有しました」を送り直せる形で戻してしまう）
    func put(_ item: DMOutgoing, on place: Place, savesNow: Bool = true) {
        if savesNow { unsaved.remove(item.clientId) } else { unsaved.insert(item.clientId) }
        var items = boxes[place] ?? []
        if let i = items.firstIndex(where: { $0.clientId == item.clientId }) {
            items[i] = item
        } else {
            items.append(item)
        }
        boxes[place] = items
        save()
    }

    /// 待っていた1通を端末に書く（`put(savesNow: false)` のあと、送ってよくなった）
    func save(_ clientId: String) {
        guard unsaved.remove(clientId) != nil else { return }
        save()
    }

    func delivered(_ clientId: String, on place: Place, message: DMMessage) {
        remove([clientId], on: place)
        notify(place, Settled(clientId: clientId, outcome: .delivered(message)))
    }

    func failed(_ clientId: String, on place: Place, reason: String) {
        // 箱に無い（人が替わった・会話を消した・別の読み直しで届いていた）ものは戻さない
        guard let i = boxes[place]?.firstIndex(where: { $0.clientId == clientId }) else { return }
        boxes[place]?[i].phase = .failed(reason)
        save()
        notify(place, Settled(clientId: clientId, outcome: .failed))
    }

    func withdrawn(_ clientId: String, on place: Place, toField: Bool = false, reason: String? = nil) {
        remove([clientId], on: place)
        notify(place, Settled(clientId: clientId, outcome: .withdrawn(toField: toField, reason: reason)))
    }

    /// 忘れる（読んだ会話に入っていた・自分で消した）
    func remove(_ clientIds: Set<String>, on place: Place) {
        let before = items(on: place)
        let rest = before.filter { !clientIds.contains($0.clientId) }
        // 読み直しのたびに呼ばれるので、変わらない回は書かない
        guard rest.count != before.count else { return }
        boxes[place] = rest.isEmpty ? nil : rest
        unsaved.subtract(clientIds)
        save()
    }

    /// 会話を消した・リクエストを断った・グループから抜けた
    func removeAll(on place: Place) {
        guard let dropped = boxes.removeValue(forKey: place) else { return }
        unsaved.subtract(dropped.map(\.clientId))
        save()
    }

    /// 今の人を知らせる（`AuthStore.state`・通知から書いた返信）。
    /// - ログアウト（nil）: `mayReturn`（期限切れ・圏外の起動で誰か分からなかった）なら残し、本人が押したなら消す
    /// - 別の人: 前の人の分を消して、その人の分を読む。同じ人の入り直しは何もしない
    func userChanged(to next: String?, mayReturn: Bool = false) {
        guard let next else {
            guard !mayReturn else { return }
            forget()
            owner = nil
            store?.removeAll()
            return
        }
        guard next != owner else { return }
        // 誰か分かる前に入った通（起動してすぐ、通知から書いた返信）は、この人の分
        let early = owner == nil ? boxes : [:]
        forget()
        owner = next
        store?.removeAll(keeping: next)
        do {
            boxes = try store?.load(for: next) ?? [:]
        } catch {
            isStoreUnreadable = true
        }
        for (place, items) in early {
            let known = Set(items.map(\.clientId))
            boxes[place] = self.items(on: place).filter { !known.contains($0.clientId) } + items
        }
        save()
    }

    private func forget() {
        boxes = [:]
        unsaved = []
        isStoreUnreadable = false
    }

    /// 期限と件数で絞り、今の人のファイルに書く
    private func save() {
        boxes = DMOutboxStore.trimmed(boxes)
        guard let store, let owner, !isStoreUnreadable else { return }
        store.save(boxes.mapValues { items in items.filter { !unsaved.contains($0.clientId) } }, for: owner)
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
