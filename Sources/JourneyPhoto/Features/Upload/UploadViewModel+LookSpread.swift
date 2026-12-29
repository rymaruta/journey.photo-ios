import Foundation

/// 1枚の色を、ほかの写真にも（決まりは `LookSpread`・2026-12-22）
extension UploadViewModel {

    /// 帯の下に出すものの元。写真を足した、外した、また直したときも、数は今の並びから数え直す
    enum LookOffer {
        case offer(source: UUID, look: PhotoRecipe, previous: PhotoRecipe)
        /// 写す前のレシピ（戻すため）と、写したあとのレシピ。`pasted` は、編集画面で貼ったときの元の写真と色
        case done(before: [UUID: PhotoRecipe], after: [UUID: PhotoRecipe], pasted: Pasted? = nil)
    }

    struct Pasted {
        let source: UUID
        let look: PhotoRecipe
    }

    /// 編集画面の「完了」。その1枚に入れて、色を変えていたら「ほかの写真も」を出す。
    /// 色を変えていない回（切り抜いただけなど）と、編集画面で貼ってから変えていない回は、出ている「元に戻す」を残す
    func finishEdit(_ photoId: UUID, recipe: PhotoRecipe) {
        guard var before = items.first(where: { $0.id == photoId })?.recipe,
              applyEdit(photoId, recipe: recipe) else { return }
        // 編集画面で貼ったなら、貼った色から変えたかを見る。まとめて貼り直せる写真が無ければ、「元に戻す」を残す
        if case .done(_, _, let pasted?) = lookOffer, pasted.source == photoId {
            before = pasted.look
            guard !lookTargets(source: photoId, look: recipe, previous: before).isEmpty else { return }
        }
        if LookSpread.offers(before: before, after: recipe) {
            lookOffer = .offer(source: photoId, look: recipe, previous: before)
        } else if case .offer = lookOffer {
            lookOffer = nil
        }
    }

    /// 今出すもの。写せる写真が無い（送っている間、もう全部同じ色）なら nil
    var lookBar: LookSpread.Bar? {
        switch lookOffer {
        case nil: return nil
        case .offer(let source, let look, let previous):
            let count = lookTargets(source: source, look: look, previous: previous).count
            return count > 0 ? .offer(count: count) : nil
        case .done(_, let after, let pasted):
            let count = untouched(after).count
            guard count > 0 else { return nil }
            return pasted == nil ? .done(count: count) : .pasted(count: count)
        }
    }

    /// 「ほかの N 枚も同じ色にする」。**レシピは先に全部入れる**（すぐ投稿しても全部に入る）。帯の絵は左から順に描く
    func spreadLook() {
        guard case .offer(let source, let look, let previous) = lookOffer else { return }
        let ids = lookTargets(source: source, look: look, previous: previous)
        var before: [UUID: PhotoRecipe] = [:]
        var after: [UUID: PhotoRecipe] = [:]
        for item in items where ids.contains(item.id) {
            before[item.id] = item.recipe
            after[item.id] = LookSpread.applied(look, to: item.recipe)
        }
        applyInOrder(after)
        lookOffer = .done(before: before, after: after)
    }

    // MARK: - 編集画面から貼る（くわしくの「…」・2026-12-29）

    /// 貼る先の数（編集中の1枚のほかの、直せる写真）
    func pasteTargetCount(from source: UUID) -> Int { pasteTargets(from: source).count }

    /// 編集中の1枚の色を、選んだ部分だけほかの写真に貼る。貼った枚数を返す。
    /// 編集画面を閉じた後の帯にも「元に戻す」が出る（`lookBar`）。もう一度貼ったら、戻るのは最初に貼る前
    func pasteLook(from source: UUID, look: PhotoRecipe, parts: Set<LookSpread.Part>) -> Int {
        let targets = pasteTargets(from: source)
        guard !targets.isEmpty, !parts.isEmpty else { return 0 }
        var before: [UUID: PhotoRecipe] = [:]
        if case .done(let first, let after, let pasted?) = lookOffer, pasted.source == source {
            let same = untouched(after)
            before = first.filter { same.contains($0.key) }
        }
        var after: [UUID: PhotoRecipe] = [:]
        for item in targets {
            before[item.id] = before[item.id] ?? item.recipe
            after[item.id] = LookSpread.applied(look, to: item.recipe, parts: parts)
        }
        applyInOrder(after)
        lookOffer = .done(before: before, after: after, pasted: Pasted(source: source, look: look))
        return targets.count
    }

    private func pasteTargets(from source: UUID) -> [PendingPhoto] {
        guard items.contains(where: { $0.id == source }) else { return [] }
        return items.filter { $0.id != source && editLockReason(for: $0.id) == nil }
    }

    /// 「元に戻す」。写したあとに自分で直した写真は、そのまま残す
    func undoLookSpread() {
        guard case .done(let before, let after, _) = lookOffer else { return }
        let ids = untouched(after)
        applyInOrder(before.filter { ids.contains($0.key) })
        lookOffer = nil
    }

    private func lookTargets(source: UUID, look: PhotoRecipe, previous: PhotoRecipe) -> Set<UUID> {
        guard items.contains(where: { $0.id == source }) else { return [] }
        return Set(items.filter {
            $0.id != source && editLockReason(for: $0.id) == nil
                && LookSpread.takes($0.recipe, look: look, previous: previous)
        }.map(\.id))
    }

    /// 写したまま、まだ直していない写真（戻せるもの）
    private func untouched(_ after: [UUID: PhotoRecipe]) -> Set<UUID> {
        Set(items.filter { after[$0.id]?.withoutSavedDials == $0.recipe.withoutSavedDials && editLockReason(for: $0.id) == nil }.map(\.id))
    }

    private func applyInOrder(_ recipes: [UUID: PhotoRecipe]) {
        var previous: Task<Void, Never>?
        for id in items.map(\.id) {
            guard let recipe = recipes[id] else { continue }
            applyEdit(id, recipe: recipe, after: previous)
            previous = stripRender(id) ?? previous
        }
    }
}
