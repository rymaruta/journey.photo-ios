import SwiftUI

/// 写真のすぐ下の段（2026-12-29・高さ 52）。取り消す、やり直す ／ かんたん｜くわしく ／ 元の写真（押している間だけ）。
///
/// 狭い画面と大きい文字では、余白を詰め、最後は「元の写真」を印だけにする（`ViewThatFits`。読み上げの名前は同じ）
struct PhotoEditMiddleRow: View {
    @Binding var screen: PhotoEditScreen
    /// 「元の写真」に指が触れているか。**`@GestureState` で持つ**——着信などでジェスチャーが取り消されると `onEnded` が
    /// 届かないことがあるが、`@GestureState` は取り消しでも自動で false に戻る。false になったら `.ended` を送る
    @GestureState private var holdingOriginal = false

    static let height: CGFloat = 52

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(segmentPadding: 13, side: 88, showsWord: true).viewTypeBoundary()
            row(segmentPadding: 9, side: 0, showsWord: true).viewTypeBoundary()
            row(segmentPadding: 8, side: 0, showsWord: false).viewTypeBoundary()
        }
        .frame(height: Self.height)
        // 大きくできない段。字は上限で止め、長押しで大きく見せる（`PhotoEditView.typeLimit`）
        .dynamicTypeSize(...PhotoEditView.typeLimit)
        .onChange(of: holdingOriginal) { _, now in screen.press(now ? .hold : .ended) }
    }

    private func row(segmentPadding: CGFloat, side: CGFloat, showsWord: Bool) -> some View {
        HStack(spacing: 0) {
            historyButton(symbol: "arrow.uturn.backward", label: L("取り消す", "Undo"), enabled: screen.canUndo) { screen.undo() }
            historyButton(symbol: "arrow.uturn.forward", label: L("やり直す", "Redo"), enabled: screen.canRedo) { screen.redo() }
            Spacer(minLength: 0)
            PhotoEditModeSwitch(screen: $screen, padding: segmentPadding)
            Spacer(minLength: 0)
            originalButton(showsWord: showsWord).viewTypeBoundary()
                .frame(minWidth: side, alignment: .trailing)
        }
        .padding(.horizontal, 6)
    }

    private func historyButton(symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .jpSystemFont(19, weight: .medium, relativeTo: .body)
                .foregroundStyle(WebTheme.foreground)
                .opacity(enabled ? 1 : 0.35)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer()
    }

    /// 押している間だけ元の写真（無編集）、離したら戻る。待たずに比べる。
    /// 読み上げでは押し続けられないので、押すたびに切り替える（写真の操作「編集前を見る」と同じ）
    private func originalButton(showsWord: Bool) -> some View {
        Group {
            if showsWord {
                Text(PhotoEditScreen.originalButtonLabel)
                    .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                    .lineLimit(1)
                    .fixedSize()
            } else {
                Image(systemName: "photo")
                    .jpSystemFont(19, weight: .medium, relativeTo: .body)
            }
        }
        .foregroundStyle(holdingOriginal ? WebTheme.accent : WebTheme.foreground)
        .padding(.horizontal, 6)
        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).updating($holdingOriginal) { _, state, _ in state = true })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(screen.showsBeforeLabel ? screen.compareActionName : PhotoEditScreen.originalButtonLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { PhotoEditView.toggleCompare(&screen) }
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.original")
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("MiddleRow", Self.Body.self),
                ("MiddleRow.row", D.type { (v: Self) in v.row(segmentPadding: 0, side: 0, showsWord: true) }),
                ("MiddleRow.originalButton", D.type { (v: Self) in v.originalButton(showsWord: true) }),
                ("ModeSwitch", PhotoEditModeSwitch.Body.self), ("ModeSwitch.button", D.type { (v: PhotoEditModeSwitch) in v.button(.simple) })]
    }
}

/// 「かんたん」「くわしく」の切り替え。選んでいるほうは白い地に黒い字。「かんたん」では直せない所を直してあるときは、
/// 「くわしく」に真鍮の点（`PhotoEditScreen.marksDetailed`。読み上げでも言う）。替えても直した内容は変わらない
struct PhotoEditModeSwitch: View {
    @Binding var screen: PhotoEditScreen
    let padding: CGFloat
    /// 字の大きさ（設定に付いて伸びる）。縮める下限の計算に使う（`ProfileTabBar` と同じ）
    @ScaledMetric(relativeTo: .footnote) private var labelSize: CGFloat = 13

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PhotoEditMode.allCases) { mode in
                button(mode).viewTypeBoundary()
            }
        }
        .padding(.horizontal, 3)
        .background(PhotoEditView.selectedFill, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("編集の形", "Editing mode"))
    }

    fileprivate func button(_ mode: PhotoEditMode) -> some View {
        let selected = screen.mode == mode
        return Button {
            screen.switchMode(to: mode)
            // 次に開いたとき同じ形で始める
            PhotoEditModePreference().mode = mode
        } label: {
            Text(mode.label)
                .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(selected ? Color.black : PhotoEditView.idle)
                .lineLimit(1)
                .minimumScaleFactor(WebTheme.minimumScale(forTextSize: labelSize))
                .padding(.horizontal, padding)
                .frame(minHeight: 38)
                .background(selected ? WebTheme.foreground : Color.clear, in: Capsule())
                .overlay(alignment: .topTrailing) {
                    if mode == .detailed, screen.marksDetailed {
                        Circle()
                            .fill(WebTheme.accent)
                            .frame(width: StoryTool.dotSize, height: StoryTool.dotSize)
                            .padding(.top, 3)
                            .padding(.trailing, 2)
                    }
                }
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(screen.modeAccessibilityLabel(mode))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier(mode.identifier)
    }
}
