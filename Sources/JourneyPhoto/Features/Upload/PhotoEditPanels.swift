import SwiftUI
import UIKit

/// 「くわしく」の「明るさ」「色」「効果」の札の中身（2026-12-29・SPEC「くわしくの画面」）。
/// つまみを縦に並べ、入りきらない分は縦に流す。変えた項目は名前と値が真鍮。
///
/// - トーンカーブ（`PhotoCurveEditor`）、色ごと（`PhotoMixerBoard`）、影と光の色（`PhotoGradingBoard`）は行の1つで、押すと専用の板に替わる。
///   板は行の列の**代わりに**同じ高さの中で開き、左上の「‹」で戻る（2026-12-16・デザインの頁28 案1）
/// - 道具を足すときは `PhotoEditScreen.Tab.items` に1行足す（ここは並びをそのまま描く）
struct PhotoEditToolPanel: View {
    @Binding var screen: PhotoEditScreen

    var body: some View {
        Group {
            switch screen.board {
            case .curve?:
                PhotoCurveEditor(screen: $screen).transition(.opacity)
            case .mixer?:
                PhotoMixerBoard(screen: $screen).transition(.opacity)
            case .grading?:
                PhotoGradingBoard(screen: $screen).transition(.opacity)
            case nil:
                rows.viewTypeBoundary().transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: screen.board)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            if screen.showsClipping { PhotoClippingLegend() }
            list.viewTypeBoundary()
        }
        // 縦に流す列は与えただけ伸びるので、高さを決める（写真の大きさを札でも、色の説明の有無でも変えない）
        .frame(height: PhotoEditView.panelHeight)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    ForEach(screen.rows) { item in
                        row(item).viewTypeBoundary()
                    }
                }
                .padding(.bottom, JPSpace.xs)
            }
            // 開いた行が段の下に隠れていたら、見える所まで流す
            .onChange(of: screen.openDetails) { old, now in
                guard let last = now.subtracting(old).first?.children.last else { return }
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(PhotoEditScreen.Item.adjustment(last).id) }
            }
        }
        // 札を替えたら列の頭から（前の札の位置を引き継がない）
        .id(screen.tab)
    }

    @ViewBuilder
    private func row(_ item: PhotoEditScreen.Item) -> some View {
        switch item {
        case .adjustment(let adjustment):
            PhotoAdjustmentRow(screen: $screen, adjustment: adjustment, title: adjustment.label, identifier: item.identifier,
                               showsDetails: true)
        case .board(let board):
            boardRow(board, item: item)
        case .whitePicker:
            whitePickerRow
        }
    }

    /// 白い所を選ぶ行。押すと、写真を押すのを待つ（もう一度押すとやめる）
    private var whitePickerRow: some View {
        let pick = screen.whitePick
        return Button {
            screen.toggleWhitePicker()
        } label: {
            HStack(spacing: JPSpace.s) {
                Text(pick.label)
                    .jpSystemFont(13, relativeTo: .footnote)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "eyedropper")
                    .jpSystemFont(15, weight: .medium, relativeTo: .subheadline)
            }
            .foregroundStyle(pick.isOn ? WebTheme.accent : PhotoEditView.idle)
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(pick.isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(PhotoEditScreen.Item.whitePicker.identifier)
    }

    /// 専用の板を開く行
    private func boardRow(_ board: PhotoEditScreen.Board, item: PhotoEditScreen.Item) -> some View {
        let changed = item.isChanged(in: screen.current)
        return Button {
            screen.open(board)
        } label: {
            HStack(spacing: JPSpace.s) {
                Text(item.label)
                    .jpSystemFont(13, relativeTo: .footnote)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
            }
            .foregroundStyle(changed ? WebTheme.accent : PhotoEditView.idle)
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.accessibilityLabel(changed: changed))
        .accessibilityIdentifier(item.identifier)
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("ToolPanel", Self.Body.self), ("ToolPanel.rows", D.type { (v: Self) in v.rows }),
                ("ToolPanel.list", D.type { (v: Self) in v.list }), ("ClippingLegend", PhotoClippingLegend.Body.self),
                ("ToolPanel.whitePickerRow", D.type { (v: Self) in v.whitePickerRow }),
                ("ToolPanel.row", D.type { (v: Self) in v.row(.board(.curve)) }), ("MixerBoard", PhotoMixerBoard.Body.self),
                ("SimpleLightPanel", PhotoEditSimpleLightPanel.Body.self),
                ("SimpleLightPanel.button", D.type { (v: PhotoEditSimpleLightPanel) in v.button(.exposure) }),
                ("CropPanel", PhotoEditCropPanel.Body.self),
                ("CropPanel.angleRows", D.type { (v: PhotoEditCropPanel) in v.angleRows }),
                ("CropPanel.actions", D.type { (v: PhotoEditCropPanel) in v.actions }), ("CurveEditor", PhotoCurveEditor.Body.self),
                ("CurveEditor.topRow", D.type { (v: PhotoCurveEditor) in v.topRow(compact: false) }),
                ("CurveEditor.handle", D.type { (v: PhotoCurveEditor) in v.handle(0, size: .zero) }),
                ("MixerBoard.mixerTopRow", D.type { (v: PhotoMixerBoard) in v.mixerTopRow(compact: false) }),
                ("MixerBoard.bandButton", D.type { (v: PhotoMixerBoard) in v.bandButton(.blue) })]
            + PhotoGradingBoard.typeSegments() + PhotoCropOverlay.typeSegments() + PhotoEditRegionPanel.typeSegments()
            + PhotoRegionOverlay.typeSegments()
    }
}

/// 写真の上の白飛びと黒つぶれの印の説明。写真には字を重ねず、道具の段に書く
struct PhotoClippingLegend: View {
    var body: some View {
        (Text(L("赤", "Red")).foregroundStyle(Self.blownInk)
            + Text(L("は白く飛んだ所、", " is blown out, "))
            + Text(L("青", "blue")).foregroundStyle(Self.crushedInk)
            + Text(L("は黒くつぶれた所", " is crushed")))
            .jpSystemFont(12, relativeTo: .caption)
            .foregroundStyle(PhotoEditView.idle)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, 2)
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    /// 印の色を、黒地の上の字で読める明るさにしたもの
    private static let blownInk = Color(red: 1, green: 0x6A / 255.0, blue: 0x5E / 255.0)
    private static let crushedInk = Color(red: 0x6F / 255.0, green: 0xA0 / 255.0, blue: 1)
}

/// 調整1つのつまみの行（「くわしく」の行と、「かんたん」の4つ）
struct PhotoAdjustmentRow: View {
    @Binding var screen: PhotoEditScreen
    let adjustment: PhotoEditScreen.Adjustment
    let title: String
    let identifier: String
    /// 細かい所を開けるようにするか（「くわしく」の行だけ）
    var showsDetails = false

    var body: some View {
        let value = screen.slider(adjustment)
        PhotoEditSliderRow(title: title, value: value, range: adjustment.sliderRange,
                           valueText: adjustment.isOneSided ? "\(Int(value))" : PhotoEditScreen.valueText(value),
                           isChanged: value != 0, spokenTitle: adjustment.parent == nil ? nil : adjustment.spokenLabel,
                           identifier: identifier,
                           onChange: { screen.drag(adjustment, slider: $0) }, onEnd: { screen.endDrag() },
                           onReset: { screen.reset(adjustment) }, details: details, isNested: adjustment.parent != nil)
    }

    private var details: PhotoEditSliderRow.Details? {
        guard showsDetails, !adjustment.children.isEmpty else { return nil }
        return .init(isOpen: screen.openDetails.contains(adjustment), isChanged: screen.hasChangedDetails(adjustment)) {
            screen.toggleDetails(adjustment)
        }
    }
}

/// 「かんたん」の「明るさと色」（2026-12-29）。4つの丸い印から選び、下のつまみ1本で動かす。
/// 動かすのは「くわしく」と同じ項目で、名前だけやさしい言葉（`simpleLabel`）
struct PhotoEditSimpleLightPanel: View {
    @Binding var screen: PhotoEditScreen

    var body: some View {
        VStack(spacing: JPSpace.xs) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(PhotoEditScreen.Adjustment.simple) { adjustment in
                    button(adjustment).viewTypeBoundary()
                }
            }
            .padding(.horizontal, 10)
            // 大きくできない横の並び（`PhotoEditView.typeLimit`）。名前は長押しで大きく見せる
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            PhotoAdjustmentRow(screen: $screen, adjustment: screen.simpleAdjustment, title: screen.simpleAdjustment.simpleLabel,
                               identifier: "photoEdit.slider")
                // 印を替えたら別のつまみ（動かしている途中の値を次の項目に引き継がない）
                .id(screen.simpleAdjustment)
        }
    }

    fileprivate func button(_ adjustment: PhotoEditScreen.Adjustment) -> some View {
        let selected = screen.simpleAdjustment == adjustment
        let changed = adjustment.isChanged(in: screen.current)
        return Button {
            screen.simpleAdjustment = adjustment
        } label: {
            VStack(spacing: 5) {
                Image(systemName: adjustment.simpleSymbol)
                    .jpSystemFont(22, weight: .medium, relativeTo: .title3)
                    // 変えた項目は真鍮（黒地の上）。選んでいるだけなら白、ふだんは灰
                    .foregroundStyle(changed ? WebTheme.accent : (selected ? WebTheme.foreground : PhotoEditView.idle))
                    .frame(width: 52, height: 52)
                    .background(selected ? PhotoEditView.selectedFill : Color.clear, in: Circle())
                Text(adjustment.simpleLabel)
                    .jpSystemFont(12, relativeTo: .caption)
                    .foregroundStyle(selected ? WebTheme.foreground : PhotoEditView.idle)
                    .lineLimit(1)
                    .minimumScaleFactor(WebTheme.minimumScale(forTextSize: 12))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed ? L("\(adjustment.simpleLabel)、変えてあります", "\(adjustment.simpleLabel), adjusted")
                                    : adjustment.simpleLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.item.\(adjustment.rawValue)")
    }
}

/// 色ごとの板
struct PhotoMixerBoard: View {
    @Binding var screen: PhotoEditScreen

    /// 上: 「‹ 色ごと」と「色相」「彩度」「明るさ」の切り替え、選んだ色を0に戻す。中: 8色の丸。下: つまみ1本。
    /// 2026-12-16（頁28 案1）: 3本を並べると段が 248pt になったので、切り替えて1本だけ出す
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                mixerTopRow(compact: false).viewTypeBoundary()
                mixerTopRow(compact: true).viewTypeBoundary()
                // 幅 320 で大きい文字のとき（名前は長押しで大きく見せる）
                mixerTopRow(compact: true).viewTypeBoundary().dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .padding(.horizontal, 12)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(PhotoColorBand.allCases) { band in
                        bandButton(band).viewTypeBoundary()
                    }
                }
                .padding(.horizontal, 10)
            }
            mixerRow(screen.mixerPart)
        }
    }

    fileprivate func mixerTopRow(compact: Bool) -> some View {
        HStack(spacing: 4) {
            PhotoEditBoardBack(title: PhotoEditScreen.Board.mixer.label, compact: compact) {
                screen.closeBoard()
            }
            ForEach(PhotoEditScreen.MixerPart.allCases) { part in
                PhotoEditBoardChip(label: part.label, selected: screen.mixerPart == part,
                                   changed: screen.mixerSlider(part) != 0,
                                   accessibilityLabel: L("\(screen.mixerBand.label)の\(part.label)",
                                                         "\(screen.mixerBand.label) \(part.label)")) {
                    screen.mixerPart = part
                }
            }
            Spacer(minLength: 0)
            PhotoEditResetButton(enabled: screen.isMixerBandChanged(screen.mixerBand),
                                 accessibilityLabel: L("\(screen.mixerBand.label)を0に戻す",
                                                       "Reset \(screen.mixerBand.label)")) {
                screen.resetMixerBand()
            }
        }
    }

    fileprivate func bandButton(_ band: PhotoColorBand) -> some View {
        let selected = screen.mixerBand == band
        let changed = screen.isMixerBandChanged(band)
        return Button {
            screen.mixerBand = band
        } label: {
            Circle()
                .fill(Self.swatch(band))
                .frame(width: 24, height: 24)
                // 選んでいる色は真鍮 2px の輪（黒い隙間 2px を挟んで外側に・フィルムの見本と同じ形）
                .overlay(Circle().strokeBorder(selected ? WebTheme.accent : Color.clear, lineWidth: 2).padding(-4))
                .overlay(alignment: .topTrailing) {
                    if changed {
                        Circle()
                            .fill(WebTheme.accent)
                            .frame(width: StoryTool.dotSize, height: StoryTool.dotSize)
                            .offset(x: 8, y: -8)
                            .accessibilityHidden(true)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed ? L("\(band.label)、変えてあります", "\(band.label), adjusted") : band.label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// 色の丸の色（色相の真ん中・少し落とした鮮やかさ）。写真の色の見本なので、ここだけ UI の黒と白から外れる
    static func swatch(_ band: PhotoColorBand) -> Color {
        Color(hue: band.hue / 360, saturation: 0.72, brightness: 0.92)
    }

    private func mixerRow(_ part: PhotoEditScreen.MixerPart) -> some View {
        let value = screen.mixerSlider(part)
        return PhotoEditSliderRow(title: screen.mixerBand.label, value: value, range: PhotoEditScreen.adjustmentSliderRange,
                                  valueText: PhotoEditScreen.valueText(value), isChanged: value != 0,
                                  spokenTitle: L("\(screen.mixerBand.label)の\(part.label)", "\(screen.mixerBand.label) \(part.label)"),
                                  onChange: { screen.dragMixer(part, slider: $0) }, onEnd: { screen.endDrag() },
                                  onReset: { screen.dragMixer(part, slider: 0); screen.endDrag() })
            // 色か項目を替えたら別のつまみ（動かしている途中の値を次に引き継がない）
            .id("\(screen.mixerBand.rawValue)-\(part.rawValue)")
    }
}

/// 専用の板（トーンカーブ・色ごと）の左上の「‹ トーンカーブ」。押すと行の列に戻る。
/// 幅が足りない画面では「‹」だけにする（`ViewThatFits` で行ごと選ぶ）
struct PhotoEditBoardBack: View {
    let title: String
    let compact: Bool
    /// 読み上げ（nil なら「（名前）を閉じて、項目の一覧に戻る」）
    var spoken: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2) {
                Image(systemName: "chevron.left")
                    .jpSystemFont(15, weight: .semibold, relativeTo: .subheadline)
                if !compact {
                    Text(title)
                        .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(WebTheme.foreground)
            .padding(.leading, 4)
            .padding(.trailing, compact ? 4 : 8)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken ?? L("\(title)を閉じて、項目の一覧に戻る", "Close \(title)"))
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.board.back")
    }
}

/// 専用の板の中の切り替えの札（トーンカーブの線、色ごとの色相・彩度・明るさ）。
/// 選んでいるのは真鍮の字と #1A1A1A の丸、変えてあるものは右上に真鍮の点
struct PhotoEditBoardChip: View {
    let label: String
    var leading: Color?
    let selected: Bool
    let changed: Bool
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let leading {
                    Circle().fill(leading).frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(label)
                    .jpSystemFont(12, weight: selected ? .semibold : .regular, relativeTo: .caption)
                    .foregroundStyle(selected ? WebTheme.accent : PhotoEditView.idle)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 9)
            .frame(minHeight: 28)
            .background(selected ? PhotoEditView.selectedFill : Color.clear, in: Capsule())
            .overlay(alignment: .topTrailing) {
                if changed {
                    Circle().fill(WebTheme.accent)
                        .frame(width: StoryTool.dotSize, height: StoryTool.dotSize)
                        .accessibilityHidden(true)
                }
            }
            // 「白黒」のような短い名前でも、当たりは 44pt
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed ? L("\(accessibilityLabel)、変えてあります", "\(accessibilityLabel), adjusted")
                                    : accessibilityLabel)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
    }
}

/// 「0に戻す」の文字ボタン（つまみ・色ごと・トーンカーブ・切り抜きで同じ形）
struct PhotoEditResetButton: View {
    let enabled: Bool
    var title: String = L("0に戻す", "Reset")
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .jpSystemFont(13, relativeTo: .footnote)
                .foregroundStyle(enabled ? WebTheme.foreground : WebTheme.faint)
                .padding(.horizontal, 4)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// 「切り抜き」の札の中身（2026-12-14）。縦横比の札、傾きのつまみ、回す・反転・元に戻す。
/// 「くわしく」では、傾きの下に縦と横の遠近のつまみが並ぶ（2026-12-29・`PhotoPerspective`）。
/// 枠そのものは写真の上（`PhotoCropOverlay`）で隅を引いて決める
struct PhotoEditCropPanel: View {
    @Binding var screen: PhotoEditScreen
    /// ボタンの名前の大きさ（設定に付いて伸びる）。縮める下限の計算に使う
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 12
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: screen.mode == .detailed ? 0 : 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PhotoCropAspect.choices) { aspect in
                        aspectChip(aspect)
                    }
                }
                .padding(.horizontal, 16)
            }
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            if screen.mode == .detailed {
                angleRows.viewTypeBoundary()
            } else {
                straightenRow
            }
            actions.viewTypeBoundary()
        }
    }

    /// 傾き、縦の遠近、横の遠近。上の札（44）と下のボタン（56）の間に収め、縦に流す（1行半見せて、続きがあると分かるように）。
    /// 縦に流す列は与えただけ伸びるので、高さを決める（写真の大きさを変えない）。いちばん大きい文字の段だけ、1行が入る高さに伸ばす
    fileprivate var angleRows: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                straightenRow
                ForEach(PhotoEditScreen.Perspective.allCases) { kind in
                    perspectiveRow(kind)
                }
            }
        }
        .frame(height: typeSize.isAccessibilitySize ? 112 : PhotoEditView.panelHeight - 44 - 56)
    }

    private func perspectiveRow(_ kind: PhotoEditScreen.Perspective) -> some View {
        let value = screen.perspectiveSlider(kind)
        return PhotoEditSliderRow(title: kind.label, value: value, range: PhotoEditScreen.adjustmentSliderRange,
                                  valueText: PhotoEditScreen.valueText(value), isChanged: value != 0,
                                  spokenTitle: kind.spokenLabel, identifier: "photoEdit.perspective.\(kind.rawValue)",
                                  onChange: { screen.dragPerspective(kind, slider: $0) }, onEnd: { screen.endDrag() },
                                  onReset: { screen.dragPerspective(kind, slider: 0); screen.endDrag() })
    }

    /// 回す、反転、入れ替え、元に戻す。幅を4つに等しく分ける（幅 320 で大きい文字でも、4文字ずつなら入る）
    fileprivate var actions: some View {
        HStack(spacing: 2) {
            actionButton(symbol: "rotate.right", label: L("右に回す", "Rotate")) { screen.turnClockwise() }
            actionButton(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                         label: L("左右反転", "Flip")) { screen.flipHorizontally() }
            actionButton(symbol: "rectangle.portrait.rotate", label: L("入れ替え", "Swap"),
                         enabled: screen.canSwapAspect,
                         accessibilityLabel: L("縦横を入れ替え", "Swap width and height")) { screen.swapAspect() }
            actionButton(symbol: "arrow.counterclockwise", label: L("元に戻す", "Reset"),
                         enabled: screen.canResetGeometry,
                         accessibilityLabel: L("切り抜きと回転を元に戻す", "Reset crop and rotation")) {
                screen.resetGeometry()
            }
        }
        .padding(.horizontal, 10)
        .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    /// 縦横比の札。今の向き（縦長・横長）に合わせた比を出す（4:5 を選んで縦横を入れ替えたら 5:4 と書く）
    private func aspectChip(_ aspect: PhotoCropAspect) -> some View {
        let current = screen.geometry.aspect
        let selected = current.choice == aspect
        let shown = selected ? current : aspect
        return Button {
            screen.selectAspect(shown)
        } label: {
            Text(shown.label)
                .font(JPFont.number(13, weight: selected ? .semibold : .regular, relativeTo: .footnote))
                .foregroundStyle(selected ? WebTheme.accent : PhotoEditView.idle)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(selected ? PhotoEditView.selectedFill : Color.clear, in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("縦横比 \(shown.label)", "Aspect \(shown.label)"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
    }

    private var straightenRow: some View {
        let value = screen.straightenSlider
        return PhotoEditSliderRow(title: L("傾き", "Straighten"), value: value, range: PhotoGeometry.straightenRange, step: 0.1,
                                  valueText: PhotoEditScreen.degreesText(value), isChanged: value != 0,
                                  spokenTitle: L("傾きの補正", "Straighten"),
                                  onChange: { screen.dragStraighten($0) }, onEnd: { screen.endDrag() },
                                  onReset: { screen.dragStraighten(0); screen.endDrag() })
    }

    /// 回す・反転・入れ替え・元に戻す（印の上に名前。「かんたん」の印と同じ並べ方）
    private func actionButton(symbol: String, label: String, enabled: Bool = true, accessibilityLabel: String? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .jpSystemFont(19, weight: .semibold, relativeTo: .body)
                    .frame(width: 40, height: 32)
                Text(label)
                    .jpSystemFont(12, relativeTo: .caption)
                    .lineLimit(1)
                    .minimumScaleFactor(WebTheme.minimumScale(forTextSize: labelSize))
            }
            .foregroundStyle(enabled ? WebTheme.foreground : WebTheme.faint)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel ?? label)
        .accessibilityAddTraits(.isButton)
        .accessibilityShowsLargeContentViewer()
    }
}
