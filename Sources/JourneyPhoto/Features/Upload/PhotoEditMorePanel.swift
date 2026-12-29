import SwiftUI
import UIKit

/// 編集画面から、ほかの写真に貼る口（投稿画面が渡す・`UploadViewModel.pasteLook`）
struct PhotoEditPaste {
    /// 貼る先の枚数。0 なら「貼る」の行を出さない
    let count: Int
    /// 色と、貼る部分。貼った枚数を返す
    let paste: (PhotoRecipe, Set<LookSpread.Part>) -> Int
    let undo: () -> Void
}

/// 「くわしく」の上のバーの「…」の中身（2026-12-29・承認済みの見本 editpro）。
/// 道具の段の中身の代わりに、同じ高さ（`PhotoEditView.panelHeight`）の中で開く。状態は `PhotoEditScreen+More.swift`（純）
struct PhotoEditMorePanel: View {
    @Binding var screen: PhotoEditScreen
    let more: PhotoEditScreen.More
    /// ほかの写真に貼れない画面（投稿済みの写真の色の編集）では nil
    let paste: PhotoEditPaste?
    let save: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            switch more {
            case .menu: menu.viewTypeBoundary()
            case .steps: steps.viewTypeBoundary()
            case .paste: pasteBoard.viewTypeBoundary()
            }
        }
        // 縦に流す列は与えただけ伸びるので、高さを決める（写真の大きさを変えない・`PhotoEditToolPanel.rows` と同じ）
        .frame(height: PhotoEditView.panelHeight)
    }

    // MARK: - はじめの3つ

    private var menu: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                menuRow(Self.stepsTitle, symbol: "chevron.right", identifier: "photoEdit.more.steps") { screen.openMore(.steps) }
                    .viewTypeBoundary()
                if let paste, paste.count > 0 {
                    menuRow(L("この色をほかの写真に貼る", "Paste this look to other photos"), symbol: "chevron.right",
                            identifier: "photoEdit.more.paste") { screen.openMore(.paste) }
                        .viewTypeBoundary()
                }
                menuRow(PhotoEditScreen.saveButtonLabel, symbol: "square.and.arrow.down", identifier: "photoEdit.more.save") {
                    screen.toggleMore()
                    save()
                }
                .viewTypeBoundary()
            }
        }
    }

    private static var stepsTitle: String { L("これまでの手順", "Edit history") }

    fileprivate func menuRow(_ title: String, symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                Text(title)
                    .jpSystemFont(14, relativeTo: .subheadline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: symbol)
                    .jpSystemFont(14, weight: .semibold, relativeTo: .subheadline)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(PhotoEditView.idle)
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    // MARK: - これまでの手順

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            back(Self.stepsTitle, compact: false).padding(.horizontal, 12)
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    // 50 手まで並ぶので、見えている分だけ組む
                    LazyVStack(spacing: 0) {
                        ForEach(screen.steps) { step in
                            stepRow(step).viewTypeBoundary()
                        }
                    }
                }
                // 取り消した手が上に残っているとき、今の手が隠れない所から始める
                .onAppear { proxy.scrollTo(screen.history.position, anchor: .center) }
            }
        }
    }

    fileprivate func stepRow(_ step: PhotoEditSteps.Row) -> some View {
        Button {
            screen.goToStep(step.id)
        } label: {
            HStack(spacing: JPSpace.s) {
                Text(step.name)
                    .jpSystemFont(14, weight: step.isCurrent ? .semibold : .regular, relativeTo: .subheadline)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if step.isCurrent {
                    Text(L("今ここ", "Now"))
                        .jpSystemFont(12, weight: .semibold, relativeTo: .caption)
                        .fixedSize()
                }
            }
            .foregroundStyle(step.isCurrent ? WebTheme.accent : PhotoEditView.idle)
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(step.isCurrent ? "" : L("押すと、この手順の写真にします", "Shows the photo at this step"))
        .accessibilityAddTraits(step.isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("photoEdit.step.\(step.id)")
    }

    private func back(_ title: String, compact: Bool) -> some View {
        PhotoEditBoardBack(title: title, compact: compact, spoken: L("\(title)を閉じて、前の一覧に戻る", "Close \(title)")) {
            screen.openMore(.menu)
        }
        .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    // MARK: - ほかの写真に貼る

    private var pasteBoard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                pasteTopRow(compact: false).viewTypeBoundary()
                pasteTopRow(compact: true).viewTypeBoundary()
            }
            .padding(.horizontal, 12)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    partGrid.viewTypeBoundary()
                    pasteNote.viewTypeBoundary()
                }
            }
        }
    }

    fileprivate func pasteTopRow(compact: Bool) -> some View {
        let done = screen.pastedCount, enabled = done == nil && !screen.chosenPasteParts.isEmpty
        return HStack(spacing: 4) {
            back(L("貼るもの", "Paste"), compact: compact)
            Spacer(minLength: 0)
            Button(action: pasteNow) {
                Text(done.map(LookSpread.pastedTitle) ?? LookSpread.pasteTitle(paste?.count ?? 0))
                    .jpSystemFont(14, weight: .semibold, relativeTo: .subheadline)
                    .foregroundStyle(enabled ? WebTheme.accent : PhotoEditView.idle)
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!enabled)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("photoEdit.paste.apply")
        }
    }

    /// 2列。いちばん大きい文字の段では1列
    @ViewBuilder
    private var partGrid: some View {
        let parts = LookSpread.Part.allCases
        if typeSize.isAccessibilitySize {
            ForEach(parts) { partRow($0).viewTypeBoundary() }
        } else {
            ForEach([0, 2], id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(Array(parts[start..<start + 2])) { partRow($0).viewTypeBoundary() }
                }
            }
        }
    }

    /// 直していない物は薄くして、選べなくする（貼っても何も変わらない）
    fileprivate func partRow(_ part: LookSpread.Part) -> some View {
        let available = screen.pasteableParts.contains(part), chosen = screen.chosenPasteParts.contains(part)
        return Button {
            screen.togglePastePart(part)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: chosen ? "checkmark.square.fill" : "square")
                    .jpSystemFont(19, relativeTo: .body)
                    .foregroundStyle(chosen ? WebTheme.accent : (available ? PhotoEditView.idle : WebTheme.faint))
                Text(part.label)
                    .jpSystemFont(14, relativeTo: .subheadline)
                    .foregroundStyle(available ? WebTheme.foreground : WebTheme.faint)
                    .multilineTextAlignment(.leading)
                    // 大きい文字では折り返す（「トーンカーブ」が途中で切れない）
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, JPSpace.gutter)
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!available)
        .accessibilityLabel(part.label)
        .accessibilityValue(available ? "" : L("この写真では直していません", "Not edited in this photo"))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("photoEdit.paste.\(part.rawValue)")
    }

    /// 貼った後は「元に戻す」、貼る前は貼らない物の説明
    @ViewBuilder
    private var pasteNote: some View {
        if screen.pastedCount != nil, let paste {
            PhotoEditResetButton(enabled: true, title: LookSpread.undoTitle,
                                 accessibilityLabel: L("ほかの写真に貼った色を元に戻す", "Undo pasting")) {
                paste.undo()
                screen.didUndoPaste()
                say(L("元に戻しました", "Undone"))
            }
            .accessibilityIdentifier("photoEdit.paste.undo")
            .padding(.horizontal, JPSpace.gutter - 4)
        } else {
            Text(screen.pasteableParts.isEmpty
                 ? L("この写真の色を直すと、ほかの写真に貼れます", "Edit this photo's look to paste it")
                 : L("フィルムは「色」に入ります。切り抜きと範囲は貼りません", "Film is part of Color. Crop and areas aren't pasted."))
                .jpSystemFont(12, relativeTo: .caption)
                .foregroundStyle(PhotoEditView.idle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.gutter)
                .padding(.vertical, 4)
        }
    }

    private func pasteNow() {
        guard let paste, screen.pastedCount == nil, !screen.chosenPasteParts.isEmpty else { return }
        let count = paste.paste(screen.finished, screen.chosenPasteParts)
        guard count > 0 else { return }
        screen.didPaste(count: count)
        say(LookSpread.pastedTitle(count))
    }

    private func say(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("MorePanel", Self.Body.self), ("MorePanel.menu", D.type { (v: Self) in v.menu }),
                ("MorePanel.menuRow", D.type { (v: Self) in v.menuRow("", symbol: "", identifier: "") {} }),
                ("MorePanel.steps", D.type { (v: Self) in v.steps }),
                ("MorePanel.stepRow", D.type { (v: Self) in v.stepRow(.init(id: 0, name: "", isCurrent: true)) }),
                ("MorePanel.pasteBoard", D.type { (v: Self) in v.pasteBoard }),
                ("MorePanel.pasteTopRow", D.type { (v: Self) in v.pasteTopRow(compact: false) }),
                ("MorePanel.partGrid", D.type { (v: Self) in v.partGrid }),
                ("MorePanel.partRow", D.type { (v: Self) in v.partRow(.light) }),
                ("MorePanel.pasteNote", D.type { (v: Self) in v.pasteNote })]
    }
}
