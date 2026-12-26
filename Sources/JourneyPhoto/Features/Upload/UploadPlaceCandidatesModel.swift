import Foundation
import SwiftUI

/// 投稿画面の、撮影地の候補の持ち物（写真ごとの探し具合と、候補から入れた名前・2026-12-26）。
///
/// - 写真を選んだ時から裏で1枚ずつ探す。投稿は待たせない（画面を閉じれば `.task` ごと止まる）
/// - 見つけた候補はそのまま動かさない（押そうとした札が入れ替わらない）。見つからなかった写真だけ、写真を足したら静かに探し直す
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
    /// 写真を AI に見せることを許した回数（増えたら `.task(id:)` が走り直す）
    @Published private var allowed = 0

    /// 1枚を探す上限（秒）。過ぎたら札を下げる
    static let limit: Double = 15

    /// 探す写真か。位置情報が無く、撮影地が空のとき。探し始めたら、字を打っても続ける
    private func wants(_ item: PendingPhoto) -> Bool {
        guard item.prepared.coords == nil else { return false }
        return searches[item.id] != nil || item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `.task(id:)` の鍵。探す写真、同じ投稿の写真、「地図に位置を載せる」が変わったら探し直す
    func key(shown: [PendingPhoto], in items: [PendingPhoto], attaches: Bool) -> [String] {
        ["\(attaches)", "\(allowed)"] + shown.filter(wants).map(\.id.uuidString) + ["|"] + items.map(\.id.uuidString)
    }

    /// この写真の欄の下に、候補の置き場を組むか
    func tracks(_ id: UUID) -> Bool { searches[id] != nil }

    func area(for item: PendingPhoto, attaches: Bool) -> PlaceCandidates.Area {
        // 選んだ場所が残っている間だけ「候補から入れました」（書き換えると欄が座標と結びを外す。同じ字に打ち直しても戻らない）
        let keeps = item.pickedCoords != nil || item.pickedSpot != nil
        return PlaceCandidates.area(searches[item.id], location: item.location, picked: keeps ? picked[item.id] : nil,
                                    attaches: attaches)
    }

    /// 探し終えて1つも無かったか（「AI に写真を見せて探す」を出してよい）
    func foundNothing(for item: PendingPhoto, attaches: Bool) -> Bool {
        attaches && searches[item.id] == .done([]) && item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 写真を AI に見せることを許した。見つからなかった写真を、続きから探す
    func allowedAI(in items: [PendingPhoto]) {
        for item in items where foundNothing(for: item, attaches: true) { searches[item.id] = .searching }
        allowed += 1
    }

    /// 候補を押した。`item` は押す前の写真（「変える」で戻す）
    func notePicked(_ candidate: PlaceCandidate, for item: PendingPhoto) {
        picked[item.id] = candidate.name
        clearedBefore[item.id] = item.locationClearedByUser
    }

    /// 「変える」: 押す前に戻す。**本人が撮影地を空にした扱いにしない**（すると「1つの投稿」で、ほかの写真に
    /// 自動で入った撮影地と位置まで空で上書きする）
    func undoPick(_ item: inout PendingPhoto) {
        item.dropPickedPlace(clearedByUser: clearedBefore[item.id] ?? false)
        picked[item.id] = nil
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
        /// 下書きの間に無かった写真を、これから AI に見せられるか（まだ見せていなくて、頼める）
        var continuesWithAI: (UUID) -> Bool = { _ in false }
    }

    /// 探す（まだ探していない写真と、前は見つからなかったがほかの写真を足した写真だけ）
    func refresh(shown: [PendingPhoto], in items: [PendingPhoto], attaches: Bool, limit: Double = limit,
                 using finder: Finder) async {
        let ids = items.map(\.id)
        let present = Set(ids)
        // 外した写真、替えた写真の分は捨てる
        if !searches.keys.allSatisfy(present.contains) { searches = searches.filter { present.contains($0.key) } }
        guard attaches else { return }
        // 下書きの間に探して、無かった写真: 探している札を出さない
        for item in shown where wants(item) && searches[item.id] == nil && finder.saved(item.id)?.isEmpty == true
            && !finder.continuesWithAI(item.id) {
            settle(item.id, [], with: ids)
        }
        let wanted = shown.filter { item in
            guard wants(item) else { return false }
            switch searches[item.id] {
            case nil, .searching: return true
            case .done(let found): return found.isEmpty && searchedWith[item.id] != ids
            }
        }
        // 置き場は先に全部取る（あとから1枚ずつ押し下げない）
        for item in wanted where searches[item.id] == nil { searches[item.id] = .searching }
        for item in wanted {
            if let saved = finder.saved(item.id), !saved.isEmpty {
                let restored = await finder.restore(saved)
                if Task.isCancelled { return }
                if !restored.isEmpty {
                    fromDraft.insert(item.id)
                    // 今の索引に無くて落ちた候補があっても、下書きの控えは減らさない（答えとして渡さない）
                    settle(item.id, restored, with: ids)
                    continue
                }
            }
            let outcome = await AsyncTimeout.firstWithin(seconds: limit) { await finder.find(item) }
            // 画面を閉じた・写真が替わった。探しかけのまま残し、次の回で続ける
            if Task.isCancelled { return }
            // 途中までの札は出す。答えとして残すのは、最後まで調べられた回だけ
            settle(item.id, outcome?.found ?? [], with: ids)
            if let outcome, outcome.isComplete { finder.answered(outcome, item.id) }
        }
        await loadPhotos(finder.details)
    }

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
