import Foundation

/// 1枚の色を、同じ投稿のほかの写真にも入れる決まり（純・2026-12-22・板「旅がもっとしたくなる8案」の案3）。
///
/// 前は1枚ずつ編集を開いて同じ色を選び直していた（10枚で約30回）。
/// - 写すのは**色だけ**。切り抜き、回転、傾き、一部分だけ直す範囲は写真ごとのものなので、写す先の今の値を残す
/// - 「おまかせ」と「自分のフィルム」は、見た目（`PhotoLook`）ごと写す。「同じ色にする」なので、写した先で決め直さない
/// - **自分で色を直した写真は変えない。** 写す先は、色が無編集の写真と、前に同じ色を写した写真
///
/// 2026-12-29: 編集画面（くわしく）の「この色をほかの写真に貼る」も、ここの決まりで写す。違いは2つ。
/// - 貼る物を選べる（`Part`）。この写真で直していない物は貼らない（貼る先の直しを 0 で消さない）
/// - 枚数を見て自分で押すので、色を直してある写真にも貼る。戻すのは同じ「元に戻す」
enum LookSpread {

    /// 貼る物の分け方。くわしくの札と同じ分け方で、フィルムは「色」に入る
    enum Part: String, CaseIterable, Identifiable {
        case light, color, effects, curve

        var id: String { rawValue }

        var label: String {
            switch self {
            case .light: return PhotoEditScreen.Tab.adjust.tabTitle
            case .color: return PhotoEditScreen.Tab.color.tabTitle
            case .effects: return PhotoEditScreen.Tab.effects.tabTitle
            case .curve: return PhotoEditScreen.Board.curve.label
            }
        }

        /// この分け方に入るつまみ（札に並ぶ行。細かい所も）
        fileprivate var adjustments: [PhotoEditScreen.Adjustment] {
            let tab: PhotoEditScreen.Tab
            switch self {
            case .light: tab = .adjust
            case .color: tab = .color
            case .effects: tab = .effects
            case .curve: return []
            }
            return tab.items.compactMap { if case .adjustment(let a) = $0 { return a } else { return nil } }
        }

        /// `source` のこの部分を `target` に写す
        fileprivate func copy(from source: PhotoRecipe, to target: inout PhotoRecipe) {
            for item in adjustments { target = item.setting(item.value(in: source), in: target) }
            switch self {
            case .color: (target.preset, target.mixer, target.grading) = (source.preset, source.mixer, source.grading)
            case .curve: target.curves = source.curves
            case .light, .effects: break
            }
        }
    }

    /// 帯の下に出すもの
    enum Bar: Equatable {
        /// 「ほかの9枚も同じ色にする」
        case offer(count: Int)
        /// 「9枚を同じ色にしました」と「元に戻す」
        case done(count: Int)
        /// 編集画面で貼った。「9枚に貼りました」と「元に戻す」
        case pasted(count: Int)
    }

    /// 色だけにしたレシピ（自分のフィルムに残した控えも外す。残しただけでは色は変わっていない）
    static func look(of recipe: PhotoRecipe) -> PhotoRecipe {
        recipe.sanitized.withoutSavedDials.withoutPlace
    }

    /// 写したあとのレシピ（`parts` だけ。場所に関わる物は写す先のまま）。
    /// つまみごと写すので、フィルムに残した控え（`PhotoRecipe.savedDials`）も同じ部分だけ写す
    static func applied(_ look: PhotoRecipe, to recipe: PhotoRecipe,
                        parts: Set<Part> = Set(Part.allCases)) -> PhotoRecipe {
        let source = look.sanitized
        var next = recipe.sanitized
        let before = next.savedDials
        for part in parts { part.copy(from: source, to: &next) }
        next.savedDials = [:]
        for id in Set(before.keys).union(source.savedDials.keys) {
            var dials = before[id] ?? .identity
            for part in parts { part.copy(from: source.savedDials[id] ?? .identity, to: &dials) }
            if dials.hasDials { next.savedDials[id] = dials }
        }
        return next.sanitized
    }

    /// このレシピで直してある部分。「粒の大きさ」のように親の効き方だけを変える項目は、フィルムが持つ粒子に
    /// 効くこともあるので、フィルムも足した見た目で見る（`PhotoEditScreen.hasDetailedChanges` と同じ条件）
    static func changedParts(in recipe: PhotoRecipe) -> Set<Part> {
        let source = recipe.sanitized, look = PhotoRecipePlan.resolve(source)
        return Set(Part.allCases.filter { part in
            var only = PhotoRecipe()
            part.copy(from: source, to: &only)
            return !only.isIdentity || part.adjustments.contains { $0.isChanged(in: source) && $0.matters(in: look) }
        })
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

    static func pasteTitle(_ count: Int) -> String {
        count == 1 ? L("もう1枚に貼る", "Paste to the other photo")
                   : L("ほかの\(count)枚に貼る", "Paste to the other \(Plural.count(count, "photo"))")
    }

    static func pastedTitle(_ count: Int) -> String {
        L("\(count)枚に貼りました", "Pasted to \(Plural.count(count, "photo"))")
    }

    static var undoTitle: String { L("元に戻す", "Undo") }
}
