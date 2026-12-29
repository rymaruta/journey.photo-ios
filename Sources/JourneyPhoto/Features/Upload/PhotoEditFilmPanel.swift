import SwiftUI
import UIKit

/// 札「フィルム」の中身（2026-12-29）。上に組の札の列、下に見本の列、その下に強さ。「かんたん」「くわしく」で同じ形。
///
/// - 開いたときは、選んであるフィルムの組を開き、その見本を見える所に置く。フィルムを替えても列は動かさない
/// - 「くわしく」では、見本の列に「今の色を残す」（`OwnFilmStore`）。残したものは両方の形の「自分の」の組に出る
/// - 自分のフィルムは長押しで名前を変える・削除する
struct PhotoEditFilmPanel: View {
    @Binding var screen: PhotoEditScreen
    /// 開いている組（札を行き来しても覚えておくので、画面が持つ）
    @Binding var shelf: PhotoFilmShelf
    @ObservedObject var preview: PhotoEditPreview
    @ObservedObject var store: OwnFilmStore
    /// 結果の一言（写真の上に3秒）
    let say: (String) -> Void

    /// 見本の大きさ（pt）
    static let thumbSize: CGFloat = 56

    /// 残した直後のフィルム（見える所まで列を送る）
    @State private var justSaved: String?
    @State private var renaming: OwnPhotoFilm?
    @State private var newName = ""
    @State private var removing: OwnPhotoFilm?

    private var canSave: Bool { screen.mode == .detailed }
    private var shelves: [PhotoFilmShelf] { PhotoFilmShelf.all(hasOwn: canSave || !store.films.isEmpty) }
    /// 札に出ていない組（自分のフィルムを全部消した など）は「おすすめ」に読み替える
    private var opened: PhotoFilmShelf { shelves.contains(shelf) ? shelf : .recommended }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            shelfRow.viewTypeBoundary()
            films.viewTypeBoundary()
            strengthRow
        }
        .onChange(of: shelf) { _, next in preview.shows(next, own: store.films) }
        .onChange(of: store.films) { _, films in preview.shows(shelf, own: films) }
        .modifier(OwnFilmDialogs(store: store, renaming: $renaming, newName: $newName, removing: $removing, say: say))
    }

    // MARK: - 組の札

    private var shelfRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(shelves) { item in
                        PhotoEditBoardChip(label: item.name, selected: opened == item, changed: false,
                                           accessibilityLabel: L("\(item.name)のフィルム", "\(item.name) films")) { shelf = item }
                            .accessibilityIdentifier(item.identifier)
                            .id(item.id)
                    }
                }
                .padding(.horizontal, 10)
            }
            .onAppear { proxy.scrollTo(opened.id, anchor: .center) }
            .onChange(of: opened) { _, next in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(next.id, anchor: .center) }
            }
        }
        // 大きくできない横の帯（`PhotoEditView.typeLimit`）。名前は長押しで大きく見せる
        .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    // MARK: - 見本

    private var films: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                // 2026-12-29: 列と見本を1つの型にすると深さ 27（実機の上限の目安は 24）。ここで切る
                filmList.viewTypeBoundary()
                .padding(.horizontal, 14)
                // 選んでいる輪（外へ 4pt）が切れないように
                .padding(.vertical, 4)
                .onAppear {
                    if let id = justSaved ?? selectedId { proxy.scrollTo(id, anchor: .center) }
                    justSaved = nil
                }
            }
            // 組を替えたら、列は頭から（選んであるフィルムの組なら、それが見える所から）
            .id(opened)
            .onChange(of: justSaved) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
                justSaved = nil
            }
        }
        .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    private var filmList: some View {
        HStack(alignment: .top, spacing: 8) {
            if canSave, opened == .own { saveTile }
            ForEach(opened.items(own: store.films)) { item in
                tile(item).id(item.id)
            }
            if canSave, opened == .own, store.films.isEmpty { emptyHint }
            if canSave, opened != .own { saveTile }
        }
    }

    /// 開いている組の中の、選んであるもの
    private var selectedId: String? {
        opened.items(own: store.films).first { $0.isSelected(in: screen.current) }?.id
    }

    @ViewBuilder
    private func tile(_ item: PhotoFilmItem) -> some View {
        let tile = PhotoEditFilmTile(name: item.name, image: preview.thumbs[item.id],
                                     selected: item.isSelected(in: screen.current),
                                     // 「おまかせ」は、この写真の色が決まるまで押せない
                                     enabled: item != .auto || preview.autoLook != nil) { choose(item) }
            .accessibilityIdentifier(item.identifier)
        if case .own(let film) = item {
            tile.contextMenu {
                Button {
                    newName = film.name
                    renaming = film
                } label: { Label(L("名前を変える", "Rename"), systemImage: "pencil") }
                Button(role: .destructive) { removing = film } label: { Label(Labels.Common.delete, systemImage: "trash") }
            }
        } else {
            tile
        }
    }

    private func choose(_ item: PhotoFilmItem) {
        switch item {
        case .auto: if let look = preview.autoLook { screen.selectAuto(look) }
        case .noFilm: screen.selectPreset(nil)
        case .preset(let preset): screen.selectPreset(preset.id)
        case .own(let film): screen.selectOwnFilm(film)
        }
    }

    // MARK: - 今の色を残す

    private var saveTile: some View {
        PhotoEditFilmTile(name: PhotoEditScreen.saveFilmLabel, symbol: "plus", selected: false, enabled: screen.canSaveFilm,
                          action: saveFilm)
            .accessibilityIdentifier("photoEdit.saveFilm")
    }

    private var emptyHint: some View {
        Text(L("作った色を残すと、\nほかの写真でも選べます", "Save a look you made\nto use on other photos"))
            .jpSystemFont(12, relativeTo: .caption)
            .foregroundStyle(PhotoEditView.hint)
            .frame(minHeight: Self.thumbSize)
            .padding(.leading, 4)
    }

    /// 今の色を残して「自分の」の組に出す。写真の見た目は変えない。同じ色がもうあれば、増やさずにそれを見せる
    private func saveFilm() {
        let look = screen.currentLook
        if let same = store.films.first(where: { $0.look == look }) {
            screen.didSave(as: same)
            show(same)
            say(PhotoEditScreen.sameFilmMessage(same.name))
            return
        }
        let outcome = store.add(look)
        if case .saved(let film) = outcome {
            screen.didSave(as: film)
            show(film)
        }
        say(PhotoEditScreen.saveFilmMessage(outcome))
    }

    private func show(_ film: OwnPhotoFilm) {
        shelf = .own
        justSaved = film.id
    }

    // MARK: - 強さ

    /// **フィルムを選んでいないときも場所は取っておく**（見えない、押せない、読み上げない）。
    /// 選ぶ・外すたびに道具の段の高さが変わると、写真の大きさが動く
    private var strengthRow: some View {
        let slider = screen.strengthSlider
        let strength = slider ?? 0
        return PhotoEditSliderRow(title: L("強さ", "Strength"), value: strength, range: PhotoEditScreen.strengthSliderRange,
                           valueText: "\(Int(strength))", isChanged: true,
                           spokenTitle: L("フィルムの強さ", "Film strength"), identifier: "photoEdit.strength",
                           onChange: { screen.dragStrength($0) }, onEnd: { screen.endDrag() })
            // フィルムを替えたら別のつまみ（動かしている途中の値を次に引き継がない）
            .id(screen.selectedPresetId)
            .opacity(slider == nil ? 0 : 1)
            .allowsHitTesting(slider != nil)
            .accessibilityHidden(slider == nil)
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("FilmPanel", Self.Body.self), ("FilmPanel.shelfRow", D.type { (v: Self) in v.shelfRow }),
                ("FilmPanel.films", D.type { (v: Self) in v.films }),
                ("FilmPanel.filmList", D.type { (v: Self) in v.filmList }), ("FilmTile", PhotoEditFilmTile.Body.self),
                ("FilmTile.face", D.type { (v: PhotoEditFilmTile) in v.face })]
    }
}

/// 見本1つ。絵の下に名前。選んでいるのは真鍮 2px の輪（黒い隙間 2px を挟んで外側に）と真鍮の名前
struct PhotoEditFilmTile: View {
    let name: String
    var image: UIImage?
    /// 絵の代わりの印（「今の色を残す」）
    var symbol: String?
    let selected: Bool
    let enabled: Bool
    let action: () -> Void

    /// 名前の幅の上限。自分のフィルムは20文字まで付けられるので、見本が横に広がりすぎないように末尾を「…」にする
    /// （全部の名前は読み上げと、長押しの大きな表示で出る）
    @ScaledMetric(relativeTo: .caption) private var nameWidth: CGFloat = 96

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                face.viewTypeBoundary()
                    .frame(width: PhotoEditFilmPanel.thumbSize, height: PhotoEditFilmPanel.thumbSize)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(selected ? WebTheme.accent : Color.clear, lineWidth: JPStroke.emphasis)
                            .padding(-4)
                    )
                WidthCapLayout(maxWidth: nameWidth) {
                    Text(name)
                        .jpSystemFont(12, weight: selected ? .semibold : .regular, relativeTo: .caption)
                        .foregroundStyle(selected ? WebTheme.accent : PhotoEditView.idle)
                        .lineLimit(1)
                }
            }
            .frame(minWidth: 66)
            .opacity(enabled ? 1 : 0.4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
    }

    @ViewBuilder
    fileprivate var face: some View {
        if let symbol {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                Image(systemName: symbol)
                    .jpSystemFont(19, weight: .medium, relativeTo: .body)
                    .foregroundStyle(WebTheme.foreground)
            }
        } else if let image {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            WebTheme.surface
        }
    }
}

/// 中身の幅のまま置き、`maxWidth` を超えるときだけその幅に収める。
/// 横に流す列の中では幅の提案が来ないので、`frame(maxWidth:)` では字が切り詰められるか決まらない
struct WidthCapLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let ideal = content.sizeThatFits(.unspecified)
        return ideal.width <= maxWidth ? ideal : content.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// 自分のフィルムの「名前を変える」と「削除」（削除は確かめる）
private struct OwnFilmDialogs: ViewModifier {
    let store: OwnFilmStore
    @Binding var renaming: OwnPhotoFilm?
    @Binding var newName: String
    @Binding var removing: OwnPhotoFilm?
    let say: (String) -> Void

    func body(content: Content) -> some View {
        content
            .alert(L("名前を変える", "Rename"), isPresented: shown($renaming), presenting: renaming) { film in
                TextField(L("フィルムの名前", "Film name"), text: $newName)
                Button(Labels.Common.save) {
                    if !store.rename(film.id, to: newName) { say(PhotoEditScreen.filmChangeFailed) }
                }
                Button(Labels.Common.cancel, role: .cancel) { }
            }
            .confirmationDialog(removing.map { L("「\($0.name)」を削除しますか？", "Delete “\($0.name)”?") } ?? "",
                                isPresented: shown($removing), titleVisibility: .visible, presenting: removing) { film in
                Button(Labels.Common.delete, role: .destructive) {
                    if !store.remove(film.id) { say(PhotoEditScreen.filmChangeFailed) }
                }
                Button(Labels.Common.cancel, role: .cancel) { }
            } message: { _ in
                Text(L("このフィルムを使った写真の色は変わりません。", "Photos that already use this film keep their look."))
            }
    }

    private func shown(_ film: Binding<OwnPhotoFilm?>) -> Binding<Bool> {
        Binding(get: { film.wrappedValue != nil }, set: { if !$0 { film.wrappedValue = nil } })
    }
}
