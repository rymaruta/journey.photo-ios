import Foundation

/// 1枚の色を、同じ投稿のほかの写真にも入れる決まり（純・2026-12-22・板「旅がもっとしたくなる8案」の案3）。
///
/// 前は1枚ずつ編集を開いて同じ色を選び直していた（10枚で約30回）。
/// - 写すのは**色だけ**。切り抜き、回転、傾きは写真ごとのものなので、写す先の今の値を残す
/// - 「おまかせ」と「自分のフィルム」は、見た目（`PhotoLook`）ごと写す。「同じ色にする」なので、写した先で決め直さない
/// - **自分で色を直した写真は変えない。** 写す先は、色が無編集の写真と、前に同じ色を写した写真
enum LookSpread {

    /// 帯の下に出すもの
    enum Bar: Equatable {
        /// 「ほかの9枚も同じ色にする」
        case offer(count: Int)
        /// 「9枚を同じ色にしました」と「元に戻す」
        case done(count: Int)
    }

    /// 色だけにしたレシピ（自分のフィルムに残した控えも外す。残しただけでは色は変わっていない）
    static func look(of recipe: PhotoRecipe) -> PhotoRecipe {
        var look = recipe.sanitized.withoutSavedDials
        look.geometry = .identity
        return look
    }

    /// 写したあとのレシピ。つまみごと写すので、フィルムに残した控えも一緒に写す
    static func applied(_ look: PhotoRecipe, to recipe: PhotoRecipe) -> PhotoRecipe {
        var next = look.sanitized
        next.geometry = recipe.sanitized.geometry
        return next
    }

    /// この直しのあとに「ほかの写真も」を出すか。色を変えていない（切り抜いただけ）回と、色を元に戻した回は出さない
    static func offers(before: PhotoRecipe, after: PhotoRecipe) -> Bool {
        let look = look(of: after)
        return !look.isIdentity && look != Self.look(of: before)
    }

    /// 写す先か。`previous` は、直す前にその1枚に入っていた色（前に写した写真を、続けて新しい色にする）
    static func takes(_ recipe: PhotoRecipe, look: PhotoRecipe, previous: PhotoRecipe) -> Bool {
        let now = Self.look(of: recipe)
        guard now != Self.look(of: look) else { return false }
        return now.isIdentity || now == Self.look(of: previous)
    }

    static func offerTitle(_ count: Int) -> String {
        count == 1 ? L("もう1枚も同じ色にする", "Use this look on the other photo")
                   : L("ほかの\(count)枚も同じ色にする", "Use this look on the other \(Plural.count(count, "photo"))")
    }

    static func doneTitle(_ count: Int) -> String {
        count == 1 ? L("もう1枚も同じ色にしました", "Applied to the other photo")
                   : L("ほかの\(count)枚も同じ色にしました", "Applied to the other \(Plural.count(count, "photo"))")
    }

    static var undoTitle: String { L("元に戻す", "Undo") }
}
