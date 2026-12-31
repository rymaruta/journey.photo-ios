import SwiftUI

/// ストーリーの「場所」のシート。投稿の撮影地の欄と**同じ部品**（`PlaceSearchField`）で、打った数文字から候補を出す
/// （押したら決めて閉じる）。写真の位置があれば、打つ前から近くの撮影スポットが並ぶ。
///
/// - 候補に無い名前は、打って右下のキーか右上の「完了」で決める
/// - 座標は欄からは受け取らない。送る座標は作る画面が決める（`StorySpotSuggestion.Place.coordsToSend`）
/// - 写真の位置は**近くの候補を先に出すためだけ**に使う（「撮影地の位置を付ける」がオフなら渡さない）
struct StoryPlaceSheet: View {

    /// 開いたときの撮影地（空＝まだ付けていない）
    let initial: String
    /// 写真の位置（近くの候補を先に出す）。送らない
    let near: Photo.Coords?
    /// 欄の下の説明（位置を送るかどうか・`StoryLocationText.placeEditorNote`）
    let note: String
    /// 決めた撮影地（空＝外す）
    var onSet: (String) -> Void = { _ in }
    /// 決めた撮影地を、選んだ観光スポットや地名の座標ごと受け取る（旅の見直しの「ほかの場所」）。空＝外すは nil
    var onPlace: ((TripShotPlace?) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    /// 欄が候補の座標と観光スポットを書く先。ストーリーでは**使わない**（送る座標は作る画面が決める）
    @State private var pickedCoords: Photo.Coords?
    @State private var pickedSpot: UploadSpotTarget?

    init(initial: String, near: Photo.Coords?, note: String, onSet: @escaping (String) -> Void = { _ in },
         onPlace: ((TripShotPlace?) -> Void)? = nil) {
        self.initial = initial
        self.near = near
        self.note = note
        self.onSet = onSet
        self.onPlace = onPlace
        _draft = State(initialValue: initial)
    }

    private var trimmed: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            header
            // 候補が画面より長くなるので送れるようにする
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.m) {
                    VStack(alignment: .leading, spacing: 6) {
                        // サーバーが 200 で切る（`sanitizeText(location, 200)`）。欄で止める（前の窓と同じ）
                        PlaceSearchField(location: Binding(
                                            get: { draft },
                                            set: { draft = PostLimits.limited(old: draft, new: $0, limit: PostLimits.location) }),
                                         coords: $pickedCoords,
                                         near: near,
                                         pickedSpot: $pickedSpot,
                                         boxed: true,
                                         fieldIdentifier: "story.place.field",
                                         autoFocus: true,
                                         onPick: { name in finish(name) })
                            .submitLabel(.done)
                            .onSubmit { finish(trimmed) }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(note)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                        // 位置の細かい扱いはポリシーの3節（`StoryLocationText.placeEditorNote`）
                        MoreInfoLink(.privacyLocation)
                    }
                    if !initial.isEmpty {
                        Button {
                            finish("")
                        } label: {
                            Text(L("撮影地を外す", "Remove place"))
                                .font(JPFont.footnote)
                                .foregroundStyle(WebTheme.text2)
                                .webTappable()
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("story.place.remove")
                    }
                }
            }
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.top, JPSpace.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WebTheme.background)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: JPSpace.s) {
            SheetCloseButton(onContent: true)
            Text(L("撮影地", "Place"))
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            // 右上は決める操作だけ（板 03「戻る、閉じるは 3 型だけ」）。黒地のヘッダーの文字の操作は真鍮
            Button {
                finish(trimmed)
            } label: {
                Text(L("完了", "Done"))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(trimmed.isEmpty ? WebTheme.text3 : WebTheme.accent)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(trimmed.isEmpty)
            .accessibilityIdentifier("story.place.set")
        }
    }

    private func finish(_ value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        // 空のまま「完了」を押しただけ（まだ付けていない）なら何も変えずに閉じる
        if !(text.isEmpty && initial.isEmpty) {
            onSet(text)
            if Self.changesPlace(text, initial: initial, spot: pickedSpot, coords: pickedCoords) {
                onPlace?(text.isEmpty ? nil : TripShotPlace(name: text, spot: pickedSpot, coords: pickedCoords))
            }
        }
        dismiss()
    }

    /// 答えを替えるか。**開いたときの名前のまま「完了」を押しただけなら替えない**——この画面は名前しか受け取っていないので、
    /// 渡し直すと、付いていた観光スポットと位置が消える
    nonisolated static func changesPlace(_ text: String, initial: String, spot: UploadSpotTarget?, coords: Photo.Coords?) -> Bool {
        text != initial.trimmingCharacters(in: .whitespacesAndNewlines) || spot != nil || coords != nil
    }
}
