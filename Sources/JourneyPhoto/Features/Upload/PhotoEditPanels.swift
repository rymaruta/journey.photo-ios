import SwiftUI
import UIKit

/// 「明るさ」「色」「効果」の札の中身（2026-12-14）。今までの「調整」と同じ形——丸い印の横の列と、その下のつまみ。
/// トーンカーブ（`PhotoCurveEditor`）と色ごとの調整（`mixerPanel`）だけ、つまみの代わりに専用の板を出す。
///
/// 色の決まりは今の調整のまま: 変えた項目は印を真鍮＋右上に 8pt の真鍮の点、選んでいる項目は #1A1A1A の丸
struct PhotoEditToolPanel: View {
    @Binding var screen: PhotoEditScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(screen.tab.items) { item in
                        itemButton(item)
                    }
                }
                .padding(.horizontal, 10)
            }
            // 札を替えたら列の頭から（前の札の位置を引き継がない）
            .id(screen.tab)
            // 印と名前の横の帯（`PhotoEditView.typeLimit` の注記）。名前は長押しで大きく見せる
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            switch screen.item {
            case .adjustment(let adjustment)?:
                sliderRow(adjustment)
            case .curve?:
                PhotoCurveEditor(screen: $screen)
            case .mixer?:
                mixerPanel
            case nil:
                EmptyView()
            }
        }
    }

    // MARK: - 印

    private func itemButton(_ item: PhotoEditScreen.Item) -> some View {
        let selected = screen.item == item
        let changed = item.isChanged(in: screen.current)
        return Button {
            screen.item = item
        } label: {
            VStack(spacing: 5) {
                Image(systemName: item.symbol)
                    .jpSystemFont(19, weight: .semibold, relativeTo: .body)
                    // 変えた項目は真鍮（黒地の上）。選んでいるだけなら白、ふだんは灰
                    .foregroundStyle(changed ? WebTheme.accent : (selected ? WebTheme.foreground : PhotoEditView.idle))
                    .frame(width: 40, height: 40)
                    .background(selected ? PhotoEditView.selectedFill : Color.clear, in: Circle())
                Text(item.label)
                    .jpSystemFont(12, relativeTo: .caption)
                    .foregroundStyle(selected ? WebTheme.foreground : PhotoEditView.idle)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(minWidth: 76, minHeight: 64)
            .overlay(alignment: .topTrailing) {
                if changed {
                    // ストーリーの道具の C 案と同じ合図（真鍮の 8pt の点）
                    Circle()
                        .fill(WebTheme.accent)
                        .frame(width: StoryTool.dotSize, height: StoryTool.dotSize)
                        .padding(.top, 4)
                        .padding(.trailing, 14)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.accessibilityLabel(changed: changed))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.item.\(item.id)")
    }

    // MARK: - つまみ1本

    private func sliderRow(_ adjustment: PhotoEditScreen.Adjustment) -> some View {
        let value = screen.adjustmentSlider
        let text = adjustment.isOneSided ? "\(Int(value))" : PhotoEditScreen.valueText(value)
        return HStack(spacing: 12) {
            Slider(value: Binding(get: { value }, set: { screen.dragAdjustment($0) }),
                   in: adjustment.sliderRange,
                   onEditingChanged: { editing in if !editing { screen.endDrag() } })
                .tint(PhotoEditView.track)
                .accessibilityLabel(adjustment.label)
                .accessibilityValue(text)
            Text(text)
                .font(JPFont.number(15, weight: .regular, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.foreground)
                // 字が伸びたら幅も伸ばす
                .frame(minWidth: 44, alignment: .trailing)
                .fixedSize()
                .accessibilityHidden(true)
            PhotoEditResetButton(enabled: value != 0,
                                 accessibilityLabel: L("\(adjustment.label)を0に戻す", "Reset \(adjustment.label)")) {
                screen.resetAdjustment()
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 色ごとの調整

    /// 8色の丸（選ぶ）と、選んだ色の「色相」「彩度」「明るさ」の3本
    private var mixerPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(PhotoColorBand.allCases) { band in
                            bandButton(band)
                        }
                    }
                    .padding(.horizontal, 10)
                }
                PhotoEditResetButton(enabled: screen.isMixerBandChanged(screen.mixerBand),
                                     accessibilityLabel: L("\(screen.mixerBand.label)を0に戻す",
                                                           "Reset \(screen.mixerBand.label)")) {
                    screen.resetMixerBand()
                }
                .padding(.trailing, 16)
            }
            ForEach(PhotoEditScreen.MixerPart.allCases) { part in
                mixerRow(part)
            }
        }
    }

    private func bandButton(_ band: PhotoColorBand) -> some View {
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
        return HStack(spacing: 12) {
            Text(part.label)
                .jpSystemFont(13, relativeTo: .footnote)
                .foregroundStyle(PhotoEditView.idle)
                .frame(minWidth: 52, alignment: .leading)
                .fixedSize()
                .accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: { screen.dragMixer(part, slider: $0) }),
                   in: PhotoEditScreen.adjustmentSliderRange,
                   onEditingChanged: { editing in if !editing { screen.endDrag() } })
                .tint(PhotoEditView.track)
                .accessibilityLabel(L("\(screen.mixerBand.label)の\(part.label)", "\(screen.mixerBand.label) \(part.label)"))
                .accessibilityValue(PhotoEditScreen.valueText(value))
            Text(PhotoEditScreen.valueText(value))
                .font(JPFont.number(15, weight: .regular, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.foreground)
                .frame(minWidth: 44, alignment: .trailing)
                .fixedSize()
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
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
/// 枠そのものは写真の上（`PhotoCropOverlay`）で隅を引いて決める
struct PhotoEditCropPanel: View {
    @Binding var screen: PhotoEditScreen

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PhotoCropAspect.choices) { aspect in
                        aspectChip(aspect)
                    }
                }
                .padding(.horizontal, 16)
            }
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            straightenRow
            HStack(spacing: 2) {
                actionButton(symbol: "rotate.right", label: L("右に回す", "Rotate")) { screen.turnClockwise() }
                actionButton(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                             label: L("左右反転", "Flip")) { screen.flipHorizontally() }
                actionButton(symbol: "rectangle.portrait.rotate", label: L("縦横を入れ替え", "Swap"),
                             enabled: screen.canSwapAspect) { screen.swapAspect() }
                actionButton(symbol: "arrow.counterclockwise", label: L("元に戻す", "Reset"),
                             enabled: screen.canResetGeometry,
                             accessibilityLabel: L("切り抜きと回転を元に戻す", "Reset crop and rotation")) {
                    screen.resetGeometry()
                }
            }
            .padding(.horizontal, 10)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
        }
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
        let text = PhotoEditScreen.degreesText(value)
        return HStack(spacing: 12) {
            Text(L("傾き", "Straighten"))
                .jpSystemFont(13, relativeTo: .footnote)
                .foregroundStyle(PhotoEditView.idle)
                .fixedSize()
                .accessibilityHidden(true)
            Slider(value: Binding(get: { value }, set: { screen.dragStraighten($0) }),
                   in: PhotoGeometry.straightenRange,
                   onEditingChanged: { editing in if !editing { screen.endDrag() } })
                .tint(PhotoEditView.track)
                .accessibilityLabel(L("傾きの補正", "Straighten"))
                .accessibilityValue(text)
            Text(text)
                .font(JPFont.number(15, weight: .regular, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.foreground)
                .frame(minWidth: 56, alignment: .trailing)
                .fixedSize()
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
    }

    /// 回す・反転・入れ替え・元に戻す（印の上に名前。明るさの札の印と同じ並べ方）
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
                    .fixedSize()
            }
            .foregroundStyle(enabled ? WebTheme.foreground : WebTheme.faint)
            .frame(minWidth: 72, minHeight: 56)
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
