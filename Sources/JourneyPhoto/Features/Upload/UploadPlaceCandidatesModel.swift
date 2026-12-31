import Foundation
import SwiftUI

/// 投稿画面の、撮影地の候補の持ち物（写真ごとの探し具合と、候補から入れた名前・2026-12-26）。
///
/// - 写真を選んだ時から裏で1枚ずつ探す。投稿は待たせない（画面を閉じれば `.task` ごと止まる）
/// - 見つけた候補はそのまま動かさない（押そうとした札が入れ替わらない）。答えの無かった写真だけ、写真を足したら静かに探し直す。
///   その日の所（`PlaceCandidate.Source.sameDay`）しか無い写真も答えが無かったと数え、新しく見つけた分は後ろに足す
@MainActor
final class UploadPlaceCandidatesModel: ObservableObject {

    @Published private(set) var searches: [UUID: PlaceCandidates.Search] = [:]
    /// 候補から入れた名前。欄がこのままの間は「候補から入れました　変える」
    @Published private(set) var picked: [UUID: String] = [:]
    /// 候補を押す前に、本人が撮影地を空にしていたか
    private var clearedBefore: [UUID: Bool] = [:]
    /// 下書きの間に見つけてあった候補の写真（言い方だけ替える）
    private(set) var fromDraft = Set<UUID>()
    /// 候補が見つからなかったときの、同じ投稿の写真
    private var searchedWith: [UUID: [UUID]] = [:]
    /// 探したときに読めた写真の広さ（`LibraryAccess.breadth`）
    private var searchedBreadth: [UUID: Int] = [:]
    /// 探し直す回数（増えたら `.task(id:)` が走り直す）
    @Published private var round = 0
    /// まだ「無かった」と決まっていない写真（圏外、休みで AI に頼めなかった、端末の中を調べ切れなかった）
    private var unsettled = Set<UUID>()
    /// そのうち、端末の中を調べ切れていない写真（「見つかりませんでした」と言わない）
    private var unfinished = Set<UUID>()
    /// 静かに探し直す写真と、頼んだときの `round`。探し終えるまで残す（途中で止められたら、次の回で続ける）
    private var retrying: [UUID: Int] = [:]
    /// 1枚選んだあとの具合（読んでいる、札が出なかった）
    @Published private var choices: [UUID: PlaceCandidates.Choice] = [:]
    /// 選んだ回の番号（選び直したら、前の1枚の答えは捨てる）
    private var choiceTickets: [UUID: Int] = [:]
    /// 選んだ写真の近くの札を出している写真。ほかの答えが届いても動かさない
    private var answeredByChoice = Set<UUID>()
    /// その日の札を並べ直す写真（時計のずれが分かった、ほかの写真で1枚選んだ）と、頼んだときの `round`
    private var rearranging: [UUID: Int] = [:]
    /// 札の並びと、時計のずれ
    private struct Arrangement {
        /// 札を探したときのずれ
        var found: TimeInterval = 0
        /// いまの並びのずれ
        var shown: TimeInterval = 0
        /// 並べ直す前の札（まだ並べ直していなければ nil）
        var base: [PlaceCandidate]?
    }
    private var arrangements: [UUID: Arrangement] = [:]
    /// 字を打っている間に届いた候補。打ち終わってから出す（打っている欄を動かさない）
    private var late: [UUID: [PlaceCandidate]] = [:]

    /// AI に頼んでいる最中の写真。画面を閉じたら、まだ送っていない分を止める
    /// （送り始めた1枚の答えは `PhotoPlaceAI` が最後まで受け取る）
    private let asking = Locked<[UUID: Task<PlaceCandidates.AIAnswer, Never>]>([:])
    /// 投稿した、やめた。閉じる動きの間も、もう頼まない
    private(set) var isClosed = false

    /// 端末の中で1枚を探す上限（秒）。過ぎたら札を下げる
    static let limit: Double = 15
    /// AI の答えを待って、探している札を出しておく上限（秒）。過ぎても答えは受け取り、あとから出す
    static let aiLimit: Double = 15
    /// 頼めなかった写真を探し直すまでの、いちばん短い間（秒）
    static let retryDelay: Double = 120

    /// 探す写真か。位置情報が無く、撮影地が空のとき。探し始めたら、字を打っても続ける
    private func wants(_ item: PendingPhoto) -> Bool {
        guard item.prepared.coords == nil else { return false }
        return searches[item.id] != nil || item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `.task(id:)` の鍵。探す写真、同じ投稿の写真、「地図に位置を載せる」が変わったら探し直す
    func key(shown: [PendingPhoto], in items: [PendingPhoto], attaches: Bool) -> [String] {
        ["\(attaches)", "\(round)"] + shown.filter(wants).map(\.id.uuidString) + ["|"] + items.map(\.id.uuidString)
    }

    /// この写真の欄の下に、候補の置き場を組むか
    func tracks(_ id: UUID) -> Bool { searches[id] != nil }

    func area(for item: PendingPhoto, attaches: Bool) -> PlaceCandidates.Area {
        // 選んだ場所が残っている間だけ「候補から入れました」（書き換えると欄が座標と結びを外す。同じ字に打ち直しても戻らない）
        let keeps = item.pickedCoords != nil || item.pickedSpot != nil
        let area = PlaceCandidates.area(searches[item.id], location: item.location, picked: keeps ? picked[item.id] : nil,
                                        attaches: attaches)
        return choices[item.id] == .reading && attaches && area != .picked ? .searching : area
    }

    /// 1枚選んだが札が出なかったときの一言（撮影地に字があるとき、「地図に位置を載せる」がオフのときは出さない）
    func choiceNote(for item: PendingPhoto, attaches: Bool) -> String? {
        guard attaches, Self.isBlank(item) else { return nil }
        return choices[item.id].flatMap(PlaceCandidateText.note)
    }

    private static func isBlank(_ item: PendingPhoto) -> Bool {
        item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 探し終えて1つも無かったか（「同じ場所で撮った写真を選ぶ」と「AI に写真を見せて探す」を出してよい）
    func foundNothing(for item: PendingPhoto, attaches: Bool) -> Bool {
        attaches && searches[item.id] == .done([]) && item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 「撮影地が見つかりませんでした」と言ってよいか（調べ切れなかった写真では言わない）
    func isNotFound(_ item: PendingPhoto, attaches: Bool) -> Bool {
        foundNothing(for: item, attaches: attaches) && !unfinished.contains(item.id)
    }

    /// まだ答えが無くて（`PlaceCandidates.isUnanswered`）、撮影地が空の写真か
    private func isUnanswered(_ item: PendingPhoto) -> Bool {
        guard case .done(let found) = searches[item.id] else { return false }
        return PlaceCandidates.isUnanswered(found) && item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 答えの無い写真を、もう一度探す。その日の札が出ている写真は、札を出したまま静かに
    private func searchAgain(_ items: [PendingPhoto]) {
        for item in items {
            if searches[item.id] == .done([]) { searches[item.id] = .searching } else { retrying[item.id] = round }
        }
        round += 1
    }

    /// 写真を AI に見せることを許した。見つからなかった写真を、続きから探す
    func allowedAI(in items: [PendingPhoto]) { searchAgain(items.filter(isUnanswered)) }

    /// 写真への許可が広がった（「許可」を押した、設定から戻った）。見つからなかった写真だけ探し直す。広がっていなければ何もしない
    func lookAgain(access: StoryCameraRules.LibraryAccess, in items: [PendingPhoto]) {
        let narrow = items.filter { isUnanswered($0) && access.breadth > searchedBreadth[$0.id] ?? 0 }
        if !narrow.isEmpty { searchAgain(narrow) }
    }

    /// 写真への許可をまだ聞いていない人が、写真から探すボタンを押した。**ここだけが、候補のために許可を聞く。**
    /// 許されたら、見つからなかった写真を探し直す
    /// - Returns: 読めるようになったか。偽なら、呼んだ側が OS の写真選びを開く（許可が要らない）
    func askLibrary(in items: () -> [PendingPhoto], request: () async -> StoryCameraRules.LibraryAccess = {
        StoryCameraRules.libraryAccess(await PhotoLibrary.requestAccess())
    }) async -> Bool {
        let access = await request()
        lookAgain(access: access, in: items())
        return access.breadth > 0
    }

    /// 欄の下のボタンを押した。まだ許可を聞いていない人には聞き、許されたら探し直す
    /// - Returns: OS の写真選びを開くか（許可が要らない。許さなかった人と、探し直せなかったときも開く）
    func opensPicker(for item: PendingPhoto, access: StoryCameraRules.LibraryAccess, in items: () -> [PendingPhoto],
                     request: () async -> StoryCameraRules.LibraryAccess = {
                         StoryCameraRules.libraryAccess(await PhotoLibrary.requestAccess())
                     }) async -> Bool {
        guard access == .notDetermined else { return true }
        let isAllowed = await askLibrary(in: items, request: request)
        return !(isAllowed && searches[item.id] == .searching)
    }

    /// 電波が戻った、休みが明けた、前面に戻った。決まっていない写真だけ、何も出さずに探し直す
    func lookAgain() {
        guard !unsettled.isEmpty else { return }
        for id in unsettled { retrying[id] = round }
        round += 1
    }

    /// 待つ口（試験は差し替える）
    var sleep: (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    /// 休みが明けるまで待って探し直す（画面を閉じれば `.task` ごと止まる）
    func lookAgainLater(after wait: Double?) async {
        guard !unsettled.isEmpty, let wait else { return }
        await sleep(max(wait + 1, Self.retryDelay))
        if !Task.isCancelled { lookAgain() }
    }

    /// 投稿画面を閉じる
    func close() {
        isClosed = true
        asking.value.values.forEach { $0.cancel() }
    }

    /// 遅れている答えを待つ。待っている間に画面が閉じたら、まだ送っていない分を止める
    func finishAsking() async {
        await stoppingAsks { for task in self.asking.value.values { _ = await task.value } }
    }

    private func stoppingAsks(_ work: () async -> Void) async {
        await withTaskCancellationHandler(operation: work) { [asking] in asking.value.values.forEach { $0.cancel() } }
    }

    /// 打ち終わった。待たせていた候補を出す（撮影地に字があれば、その字に合う物だけが見える・`PlaceCandidates.area`）
    func showLate(in items: [PendingPhoto]) {
        let waiting = late
        late = [:]
        for item in items {
            guard let found = waiting[item.id], case .done(let shown) = searches[item.id], PlaceCandidates.isUnanswered(shown) else { continue }
            searches[item.id] = .done(PlaceCandidates.adding(found, after: shown))
            // 札の写真を読みに行く
            round += 1
        }
    }

    /// 候補を押した。`item` は押す前の写真（「変える」で戻す）
    func notePicked(_ candidate: PlaceCandidate, for item: PendingPhoto) {
        picked[item.id] = candidate.label
        choices[item.id] = nil
        clearedBefore[item.id] = item.locationClearedByUser
    }

    /// 「変える」: 押す前に戻す。**本人が撮影地を空にした扱いにしない**（すると「1つの投稿」で、ほかの写真に
    /// 自動で入った撮影地と位置まで空で上書きする）
    func undoPick(_ item: inout PendingPhoto) {
        item.dropPickedPlace(clearedByUser: clearedBefore[item.id] ?? false)
        picked[item.id] = nil
    }

    // MARK: - 1枚で教える、時計のずれ

    /// 同じ場所で撮った写真を1枚選んだ。その近くの場所を札にし、ほかの写真のその日の札にも足す。**撮影地は入れない**
    /// - Parameters:
    ///   - read: 選んだ写真の位置と時刻を読む
    ///   - items: 同じ投稿の、欄を出している写真
    ///   - attaches: 「地図に位置を載せる」
    func choose(for item: PendingPhoto, in items: () -> [PendingPhoto], attaches: () -> Bool, search: PlaceCandidateSearch,
                using finder: Finder, read: () async -> PlaceCandidates.ChosenRead) async {
        let id = item.id, ticket = (choiceTickets[id] ?? 0) + 1
        choiceTickets[id] = ticket
        choices[id] = .reading
        /// 読んでいる間に欄が無くなった（外した、「1つの投稿」に切り替えた）、オフにした回は、薄い札を残さずにやめる
        func isCurrent() -> Bool {
            guard choiceTickets[id] == ticket else { return false }
            if !isClosed, attaches(), items().contains(where: { $0.id == id }) { return true }
            choices[id] = nil
            return false
        }
        let chosen = await read()
        guard isCurrent() else { return }
        guard case .photo(let photo) = chosen else {
            choices[id] = chosen == .noPosition ? .noPosition : .unreadable
            return
        }
        let (found, isAll) = await search.near(photo)
        guard isCurrent() else { return }
        // 前に選んだ写真の札が残るときは、その写真を覚えたままにする（札と違う写真から、時計のずれを読まない）
        if !found.isEmpty || !answeredByChoice.contains(id) { search.hints.choose(photo, for: id) }
        guard !found.isEmpty else {
            choices[id] = isAll ? .noPlace : .unreadable
            // 電波が戻ったら、選び直さなくても、選んだ写真の近くを探す（もう答えの札がある写真は、探し直さない）
            if !isAll, items().contains(where: { $0.id == id && (searches[id] == .searching || isUnanswered($0)) }) { unsettled.insert(id) }
            return
        }
        choices[id] = nil
        answeredByChoice.insert(id)
        asking.value[id]?.cancel()
        fromDraft.remove(id)
        late[id] = nil
        arrangements[id] = nil
        unsettled.remove(id)
        unfinished.remove(id)
        retrying[id] = nil
        rearranging[id] = nil
        settle(id, found, with: items().map(\.id))
        finder.answered(.init(found: found, libraryBreadth: searchedBreadth[id] ?? 0), id)
        rearrange(items()) { _ in true }
        await loadPhotos(finder.details)
    }

    /// 撮影地を決めた写真から時計のずれを読み、同じ機種の、撮影地が空の写真の札を並べ直す。**撮影地は入れない**
    func learnClock(from candidate: PlaceCandidate, for item: PendingPhoto, in items: () -> [PendingPhoto],
                    hints: UploadPlaceHintsModel) async {
        let clock = await hints.clock(of: item, at: candidate, in: items())
        guard picked[item.id] == candidate.label, !isClosed else { return }
        // 選び直した場所からずれが読めなければ、前に選んだ場所から読んだずれも消す
        if let clock { hints.remember(clock) } else { hints.forgetClock(from: item.id) }
        rearrange(items().filter { $0.id != item.id }) { self.isOutdated($0, hints) }
    }

    /// 「変える」を押した写真から分かったずれを消し、並びを戻す。`items` は撮影地を空にしたあとの写真
    func forgetClock(of item: PendingPhoto, in items: [PendingPhoto], hints: UploadPlaceHintsModel) {
        hints.forgetClock(from: item.id)
        rearrange(items) { self.isOutdated($0, hints) }
    }

    private func isOutdated(_ item: PendingPhoto, _ hints: UploadPlaceHintsModel) -> Bool {
        (arrangements[item.id]?.shown ?? 0) != hints.clockShift(for: item)
    }

    /// 撮影地が空の写真のうち、札のある写真は並べ直し、1つも無かった写真は探し直す
    private func rearrange(_ items: [PendingPhoto], where needs: (PendingPhoto) -> Bool) {
        var isChanged = false
        for item in items where Self.isBlank(item) && !answeredByChoice.contains(item.id) && needs(item) {
            guard let search = searches[item.id] else { continue }
            if search == .done([]) { searches[item.id] = .searching }
            rearranging[item.id] = round
            isChanged = true
        }
        if isChanged { round += 1 }
    }

    /// その日の札を、いまの時計のずれで引き直す
    private func rearrangeDay(_ item: PendingPhoto, using finder: Finder) async {
        guard case .done = searches[item.id], !answeredByChoice.contains(item.id) else { return }
        let shift = finder.clockShift(item), isMoved = shift != arrangements[item.id]?.found ?? 0
        let day = await finder.day(item, isMoved)
        // 待つ間に届いた札（遅れた AI の答えなど）を落とさないよう、並べる元はここで読む
        guard !Task.isCancelled, case .done(let shown) = searches[item.id], !answeredByChoice.contains(item.id) else { return }
        var next = arrangements[item.id] ?? Arrangement()
        let base = next.base ?? shown
        next.shown = shift
        next.base = base
        arrangements[item.id] = next
        let cards = isMoved ? PlaceCandidates.leading(day: day, in: base) : PlaceCandidates.adding(day: day, to: base)
        if cards != shown { searches[item.id] = .done(cards) }
    }

    /// 外から借りる口
    struct Finder {
        var find: (PendingPhoto) async -> PlaceCandidates.Outcome
        /// 下書きの間に探してあった分（探していなければ nil）
        var saved: (UUID) -> [DraftPlaceStore.Place]? = { _ in nil }
        /// それを候補に戻す
        var restore: ([DraftPlaceStore.Place]) async -> [PlaceCandidate] = { _ in [] }
        /// 札の写真を読む
        var details: ([OfficialSpot]) async -> [OfficialSpot] = { $0 }
        /// 最後まで探せた写真の答え（下書きに保存するときに添える）
        var answered: (PlaceCandidates.Outcome, UUID) -> Void = { _, _ in }
        /// 写真を AI に見せる（許した人だけ）。無ければ端末の中だけ
        var askAI: ((PendingPhoto) async -> PlaceCandidates.AIAnswer)?
        /// いま頼めるか（休んでいない）
        var canAskAI: () -> Bool = { false }
        /// 下書きの間に、AI にも見せてあったか
        var savedAskedAI: (UUID) -> Bool = { _ in false }
        /// 下書きの間に探したときの、読めた写真の広さ（`LibraryAccess.breadth`）
        var savedBreadth: (UUID) -> Int = { _ in 0 }
        /// 写真への許可の段
        var libraryAccess: () -> StoryCameraRules.LibraryAccess = { PhotoLibrary.access }
        /// その写真の時計のずれ
        var clockShift: (PendingPhoto) -> TimeInterval = { _ in 0 }
        /// 並べ直すための、その日の所（`PlaceCandidateSearch.day`）
        var day: (PendingPhoto, Bool) async -> [PlaceCandidate] = { _, _ in [] }
        /// 下の欄を打っているか
        var isTyping: () -> Bool = { false }
    }

    /// 探す（まだ探していない写真と、前は見つからなかったがほかの写真を足した写真だけ）
    func refresh(shown: [PendingPhoto], in items: [PendingPhoto], attaches: Bool, limit: Double = limit, aiLimit: Double = aiLimit,
                 using finder: Finder) async {
        await stoppingAsks { await self.search(shown: shown, in: items, attaches: attaches, limit: limit, aiLimit: aiLimit, using: finder) }
    }

    private func search(shown: [PendingPhoto], in items: [PendingPhoto], attaches: Bool, limit: Double, aiLimit: Double,
                        using finder: Finder) async {
        let ids = items.map(\.id)
        let present = Set(ids)
        // 外した写真、替えた写真の分は捨てる
        if !searches.keys.allSatisfy(present.contains) { searches = searches.filter { present.contains($0.key) } }
        unsettled.formIntersection(present)
        unfinished.formIntersection(present)
        rearranging = rearranging.filter { present.contains($0.key) }
        guard attaches else {
            retrying = [:]
            return
        }
        let quiet = retrying, marks = rearranging
        // 下書きの間に探して、無かった写真: 探している札を出さない
        for item in shown where wants(item) && searches[item.id] == nil && finder.saved(item.id)?.isEmpty == true {
            let breadth = finder.savedBreadth(item.id)
            // 開いたあとで許可が広がり、それから欄を出した写真（まとめて書いていた2枚目など）。まだその広さでは探していない
            if finder.libraryAccess().breadth > breadth { continue }
            let owed = finder.askAI != nil && !finder.savedAskedAI(item.id)
            if owed, finder.canAskAI() { continue }
            settle(item.id, [], with: ids)
            searchedBreadth[item.id] = breadth
            if owed { unsettled.insert(item.id) }
        }
        let wanted = shown.filter { item in
            guard wants(item) else { return false }
            switch searches[item.id] {
            case nil, .searching: return true
            case .done(let found):
                return (found.isEmpty && searchedWith[item.id] != ids)
                    || (isUnanswered(item) && (searchedWith[item.id] != ids || quiet[item.id] != nil))
            }
        }
        let wantedIds = Set(wanted.map(\.id))
        retrying = retrying.filter { wantedIds.contains($0.key) }
        // 置き場は先に全部取る（あとから1枚ずつ押し下げない）
        for item in wanted where searches[item.id] == nil { searches[item.id] = .searching }
        // まだ何も出ていない写真が先（何十枚もあるとき、足した1枚を、静かに探し直す写真の後ろで待たせない）
        let first = wanted.filter { searches[$0.id] == .searching }, firstIds = Set(first.map(\.id))
        for item in shown where marks[item.id] != nil && !firstIds.contains(item.id) {
            await rearrangeDay(item, using: finder)
            if Task.isCancelled { return }
            if rearranging[item.id] == marks[item.id] { rearranging[item.id] = nil }
        }
        for item in first + wanted.filter({ !firstIds.contains($0.id) }) {
            defer {
                // 途中で止められた写真と、待つ間にまた頼まれた写真は、次の回で続ける
                if !Task.isCancelled, retrying[item.id] == quiet[item.id] { retrying[item.id] = nil }
                if !Task.isCancelled, firstIds.contains(item.id), rearranging[item.id] == marks[item.id] { rearranging[item.id] = nil }
            }
            // 下書きの間に見つけてあった札は、はじめの1回だけ戻す（その日の札だけの写真は、あとでまたここを通る）
            if searches[item.id] == .searching, let saved = finder.saved(item.id), !saved.isEmpty {
                var restored = await finder.restore(saved)
                if Task.isCancelled { return }
                // 待つ間に、本人が1枚選んで札が出た
                if answeredByChoice.contains(item.id) { continue }
                // 許可の無い iPhone（機種変更で写した下書き、許可を戻した人）では、本人の写真を読みに行かない（許可の窓が出る）
                if finder.libraryAccess().breadth == 0 { for index in restored.indices { restored[index].photoId = nil } }
                if !restored.isEmpty {
                    fromDraft.insert(item.id)
                    // 今の索引に無くて落ちた候補があっても、下書きの控えは減らさない（答えとして渡さない）
                    settle(item.id, restored, with: ids)
                    // その日の札だけのときは、許可が広がったか、AI にまだ見せていなければ、札を出したまま続きを探す
                    guard PlaceCandidates.isUnanswered(restored) else { continue }
                    let breadth = finder.savedBreadth(item.id)
                    let owed = finder.askAI != nil && !finder.savedAskedAI(item.id)
                    if finder.libraryAccess().breadth <= breadth, !(owed && finder.canAskAI()) {
                        searchedBreadth[item.id] = breadth
                        if owed { unsettled.insert(item.id) }
                        continue
                    }
                    // 途中で止められたら、次の回で続ける
                    searchedWith[item.id] = nil
                }
            }
            let breadth = finder.libraryAccess().breadth, shift = finder.clockShift(item)
            var device = await AsyncTimeout.firstWithin(seconds: limit) { await finder.find(item) }
            // 画面を閉じた・写真が替わった。探しかけのまま残し、次の回で続ける
            if Task.isCancelled { return }
            // 待つ間に、本人が1枚選んで札が出た
            if answeredByChoice.contains(item.id) { continue }
            if searches[item.id] == .searching { arrangements[item.id] = Arrangement(found: shift, shown: shift) }
            searchedBreadth[item.id] = breadth
            device?.libraryBreadth = breadth
            if let device, device.isComplete, !device.missedDay { unfinished.remove(item.id) } else { unfinished.insert(item.id) }
            // 下書きの間に AI にも見せてあった写真は、見せ直さない（許可が広がって、端末の中だけを探し直した回）
            if let askAI = finder.askAI, !finder.savedAskedAI(item.id), let device, device.isEmptyHanded {
                // その日の札は、AI を待たずに出す
                if !device.found.isEmpty {
                    show(device.found, for: item.id, with: ids, using: finder)
                    // AI の答えを受け取るまでは探し終えていない（途中で止められたら、次の回で続ける）
                    searchedWith[item.id] = nil
                    await loadPhotos(finder.details)
                    if Task.isCancelled { return }
                }
                await ask(item, day: device.found, with: ids, aiLimit: aiLimit, using: finder, askAI)
                if Task.isCancelled { return }
                continue
            }
            // 途中までの札は出す。答えとして残すのは、最後まで調べられた回だけ
            show(device?.found ?? [], for: item.id, with: ids, using: finder)
            if let device, device.isComplete {
                if device.missedDay, device.isEmptyHanded { unsettled.insert(item.id) } else { unsettled.remove(item.id) }
                finder.answered(device, item.id)
            } else if PlaceCandidates.isUnanswered(device?.found ?? []) {
                unsettled.insert(item.id)
            }
        }
        await loadPhotos(finder.details)
    }

    /// AI に見せる。待ち切れなければ札を下げ、遅れて届いた答えはあとから出す。`day` はその日の所の候補（答えはその後ろに足す）
    private func ask(_ item: PendingPhoto, day: [PlaceCandidate], with ids: [UUID], aiLimit: Double, using finder: Finder,
                     _ askAI: @escaping (PendingPhoto) async -> PlaceCandidates.AIAnswer) async {
        guard !isClosed, !Task.isCancelled else { return }
        let task = Task { await askAI(item) }
        asking.value[item.id] = task
        let answer = await AsyncTimeout.firstWithin(seconds: aiLimit) { await task.value }
        if answer != nil || Task.isCancelled { asking.value[item.id] = nil }
        // 探し直す次の回が、同じ1枚の答えを受け取る（`PhotoPlaceAI` は送り直さない）
        if Task.isCancelled { return task.cancel() }
        note(answer ?? .notAsked, day: day, for: item.id, with: ids, using: finder)
        guard answer == nil else { return }
        Task { [weak self] in
            let late = await task.value
            self?.asking.value[item.id] = nil
            guard case .found(let found) = late else { return }
            self?.note(.found(found), day: day, for: item.id, with: ids, using: finder)
            await self?.loadPhotos(finder.details)
        }
    }

    private func note(_ answer: PlaceCandidates.AIAnswer, day: [PlaceCandidate], for id: UUID, with ids: [UUID], using finder: Finder) {
        // 待つ間に、本人が1枚選んで札が出た
        guard !answeredByChoice.contains(id) else { return }
        switch answer {
        case .found(let answers):
            let found = PlaceCandidates.merged(day, answers)
            // その日の所を引き切れていなければ、端末の中だけをあとで探し直す（AI の答えは控えにあるので、見せ直さない）
            let missedDay = unfinished.contains(id)
            if missedDay, PlaceCandidates.isUnanswered(found) { unsettled.insert(id) } else { unsettled.remove(id) }
            show(found, for: id, with: ids, using: finder)
            finder.answered(.init(found: found, askedAI: true, libraryBreadth: searchedBreadth[id] ?? 0, missedDay: missedDay), id)
        case .notAsked:
            // 「無かった」と決めない。端末の中には無かったことだけを下書きに残す
            unsettled.insert(id)
            show(day, for: id, with: ids, using: finder)
            finder.answered(.init(found: day, libraryBreadth: searchedBreadth[id] ?? 0, missedDay: unfinished.contains(id)), id)
        }
    }

    /// 札を出す。もう「無い」と見せたあとや、その日の札を出したあとに見つかった候補は、下の欄を打っている間だけ待たせる
    private func show(_ found: [PlaceCandidate], for id: UUID, with ids: [UUID], using finder: Finder) {
        guard case .done(let shown) = searches[id] else {
            if !found.isEmpty { dropNote(id) }
            return settle(id, found, with: ids)
        }
        searchedWith[id] = ids
        let next = PlaceCandidates.adding(found, after: shown)
        guard next != shown else { return }
        dropNote(id)
        if let base = arrangements[id]?.base { arrangements[id]?.base = PlaceCandidates.adding(found, after: base) }
        if finder.isTyping() { late[id] = next } else { searches[id] = .done(next) }
    }

    /// 1枚選んだあとの一言を下げる（読んでいる間は残す）
    private func dropNote(_ id: UUID) { if choices[id] != .reading { choices[id] = nil } }

    private func settle(_ id: UUID, _ found: [PlaceCandidate], with ids: [UUID]) {
        searchedWith[id] = ids
        searches[id] = .done(found)
    }

    /// 札の写真（索引の行は写真を持たない）。名前を先に出し、写真は読めたら入る
    private func loadPhotos(_ details: ([OfficialSpot]) async -> [OfficialSpot]) async {
        var needs: [OfficialSpot] = []
        for case .done(let found) in searches.values {
            for case .spot(let spot) in found.map(\.place) where spot.isIndexOnly { needs.append(spot) }
        }
        guard !needs.isEmpty else { return }
        let detailed = Dictionary(await details(needs).map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        guard !Task.isCancelled else { return }
        for (id, search) in searches {
            guard case .done(let found) = search, !found.isEmpty else { continue }
            searches[id] = .done(found.map { candidate in
                guard case .spot(let spot) = candidate.place, let full = detailed[spot.spotId] else { return candidate }
                var next = candidate
                next.place = .spot(full)
                return next
            })
        }
    }
}

extension PlaceCandidates.ChosenRead {
    /// 選んだ写真のファイル（`data`。読めなければ nil）から、位置と時刻を読む。`id` は写真ライブラリの印で、
    /// 読む許可があるときだけ残す（無いのに札の絵として読みに行くと、許可の窓が出る）
    init(_ data: Data?, id: String?) async {
        guard let data else {
            self = .unreadable
            return
        }
        let hint = await OffMain.run { ImagePreparer.placeHint(of: data) }
        self.init(hint, id: PhotoLibrary.access.breadth > 0 ? id : nil)
    }

    init(_ hint: PhotoPlaceHint?, id: String?) {
        guard let coords = hint?.exactCoords else {
            self = .noPosition
            return
        }
        self = .photo(.init(coords: coords, takenAt: hint?.takenAt, photoId: id))
    }
}
