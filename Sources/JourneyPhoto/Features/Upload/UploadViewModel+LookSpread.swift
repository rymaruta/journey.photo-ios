import Foundation

/// 1枚の色を、ほかの写真にも（決まりは `LookSpread`・2026-12-22）
extension UploadViewModel {

    /// 帯の下に出すものの元。写真を足した、外した、また直したときも、数は今の並びから数え直す
    enum LookOffer {
        case offer(source: UUID, look: PhotoRecipe, previous: PhotoRecipe)
        /// 写す前のレシピ（戻すため）と、写したあとのレシピ
        case done(before: [UUID: PhotoRecipe], after: [UUID: PhotoRecipe])
    }

    /// 編集画面の「完了」。その1枚に入れて、色を変えていたら「ほかの写真も」を出す。
    /// 色を変えていない回（切り抜いただけなど）は、出ている「元に戻す」を残す
    func finishEdit(_ photoId: UUID, recipe: PhotoRecipe) {
        guard let before = items.first(where: { $0.id == photoId })?.recipe,
              applyEdit(photoId, recipe: recipe) else { return }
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
        case .done(_, let after):
            let count = untouched(after).count
            return count > 0 ? .done(count: count) : nil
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

    /// 「元に戻す」。写したあとに自分で直した写真は、そのまま残す
    func undoLookSpread() {
        guard case .done(let before, let after) = lookOffer else { return }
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
