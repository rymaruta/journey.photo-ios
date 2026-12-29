import Foundation

/// 「くわしく」の上のバーの「…」の状態（**純**・2026-12-29・承認済みの見本 editpro）。
/// これまでの手順、ほかの写真に貼る、写真に保存。どれも道具の段の中で、同じ高さで開く
extension PhotoEditScreen {

    /// 「…」で開いている物（nil なら閉じている）
    enum More: Hashable {
        case menu, steps, paste
    }

    /// 「…」を押した。開いていれば閉じて、元の札の中身に戻る
    mutating func toggleMore() {
        if more == nil { openMore(.menu) } else { more = nil }
    }

    mutating func openMore(_ next: More) {
        guard mode == .detailed else { return }
        leaveTools()
        more = next
        // 既定で貼る物を1つも直していない（トーンカーブだけ直した）ときは、直した物を選んでおく
        if next == .paste, chosenPasteParts.isEmpty { paste.parts.formUnion(pasteableParts) }
    }

    // MARK: - これまでの手順

    var steps: [PhotoEditSteps.Row] { PhotoEditSteps.rows(history) }

    // MARK: - ほかの写真に貼る（決まりは `LookSpread`、貼るのは `UploadViewModel.pasteLook`）

    struct PasteEdit: Equatable {
        /// 選んである物（見本どおり、トーンカーブは初めは外す）
        var parts: Set<LookSpread.Part> = [.light, .color, .effects]
        var done: Done?

        /// 最後に貼った色と、貼った枚数
        struct Done: Equatable {
            let look: PhotoRecipe
            let parts: Set<LookSpread.Part>
            let count: Int
        }
    }

    /// この写真で直してあり、貼れる物
    var pasteableParts: Set<LookSpread.Part> { LookSpread.changedParts(in: current) }

    /// 貼る物（選んであり、直してある）
    var chosenPasteParts: Set<LookSpread.Part> { paste.parts.intersection(pasteableParts) }

    mutating func togglePastePart(_ part: LookSpread.Part) {
        guard pasteableParts.contains(part) else { return }
        paste.parts.formSymmetricDifference([part])
    }

    /// 今の色を今の選び方で貼り終えてあれば、その枚数（「5枚に貼りました」。色か選び方を変えたら、また貼れる）
    var pastedCount: Int? {
        guard let done = paste.done, done.look == LookSpread.look(of: current), done.parts == chosenPasteParts else { return nil }
        return done.count
    }

    mutating func didPaste(count: Int) {
        paste.done = .init(look: LookSpread.look(of: current), parts: chosenPasteParts, count: count)
    }

    mutating func didUndoPaste() { paste.done = nil }
}
