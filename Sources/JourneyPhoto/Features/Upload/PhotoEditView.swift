import SwiftUI
import UIKit

/// 写真の編集画面（Phase 2・2026-10-02）。投稿画面の帯のサムネを押すと開く（写真ごと）。
///
/// デザインは Artifact「写真の編集 — 画面の候補」の 1（owner 2026-10-02: 比べ方は**長押し**・
/// プリセット名は今のまま）。デザインシステム「黒塗りの真鍮」に合わせて:
/// - 上: 左「キャンセル」（白）、中央に取り消し・やり直し（白、押せないときは薄く）、
///   右「完了」（真鍮・太字。黒地のヘッダーの文字ボタン）
/// - 写真は黒地に収める（fit）。**長押しの間だけ元の写真（無編集）**、左上に「編集前」の札（黒 62% に白 13pt）。
///   写真の上は白だけ
/// - タブ「フィルム」「調整」。選んでいるタブは真鍮の字と下線（黒地）
/// - フィルム: 「なし」＋プリセット8つ。64pt の見本、選んでいるのは真鍮 2px の輪＋名前を真鍮。強さ 0〜100
/// - 調整: 6項目。変えた項目はアイコンを真鍮＋右上に 8pt の真鍮の点（ストーリーの道具の C 案と同じ合図）、
///   選んでいる項目は #1A1A1A の丸。つまみ −100〜+100、値、「0に戻す」
///
/// 状態と判定は `PhotoEditScreen`（純・Linux で試験）。描くのは `PhotoEditPreview`
/// （画面の処理の外で・最新だけ）。**元の画素は変えない**——返すのはレシピだけ
struct PhotoEditView: View {

    /// 編集の元を読む口（画面の処理の外で呼ぶ・`PendingPhoto.editSourceReader`）
    let source: @Sendable () -> Data
    /// 「完了」。確定したレシピを返す
    let onDone: (PhotoRecipe) -> Void
    /// 「キャンセル」（編集を捨てる）
    let onCancel: () -> Void
    /// 帯の編集済みサムネ（編集済みの写真で開き直したとき）。編集後の最初の絵が届くまで仮に出す
    /// （`PhotoEditScreen.photoShown`）
    let placeholder: Image?
    /// 上の帯の下に出す一言（投稿済みの写真を編集し直すとき・`PhotoRecolor.note`）。投稿の途中は nil
    let note: String?

    @State private var screen: PhotoEditScreen
    @StateObject private var preview = PhotoEditPreview()
    @State private var confirmDiscard = false
    /// 写真に保存している途中か
    @State private var saving = false
    /// 写真に保存した結果の一言（写真の上に3秒出す）
    @State private var saveMessage: String?
    /// 写真に指が触れているか。**`@GestureState` で持つ**——ジェスチャーが途中で取り消されたとき
    /// （着信・通知・別のジェスチャーに奪われた）は `onEnded` が届かないことがあるが、
    /// `@GestureState` は取り消しでも自動で false に戻る。false になったら `.ended` を送る
    @GestureState private var touching = false
    /// 右下の「元の写真」の印に指が触れているか（写真の `touching` と同じ理由で `@GestureState`）
    @GestureState private var holdingOriginal = false
    @Environment(\.displayScale) private var displayScale

    init(recipe: PhotoRecipe, source: @escaping @Sendable () -> Data, placeholder: Image? = nil,
         note: String? = nil,
         onDone: @escaping (PhotoRecipe) -> Void, onCancel: @escaping () -> Void) {
        self.source = source
        self.placeholder = placeholder
        self.note = note
        self.onDone = onDone
        self.onCancel = onCancel
        _screen = State(initialValue: PhotoEditScreen(original: recipe))
    }

    /// 板の色（黒地の上の灰。デザインシステムの値）
    static let selectedFill = Color(red: 0x1A / 255.0, green: 0x1A / 255.0, blue: 0x1A / 255.0)
    static let idle = Color(red: 0xB8 / 255.0, green: 0xB8 / 255.0, blue: 0xB8 / 255.0)
    static let hint = Color(red: 0x99 / 255.0, green: 0x99 / 255.0, blue: 0x99 / 255.0)
    /// つまみの塗り（板の outline #666666。#3A3A3A は黒地で見えにくかった）
    static let track = WebTheme.outline
    /// プリセットの見本の大きさ（pt）
    private static let thumbSize: CGFloat = 64
    /// 道具の段の高さ。**どの札でも、どの項目でも同じ高さ**にして、写真の大きさを変えない
    /// （2026-12-16・デザインの頁28 案1。前は 150 の最小で、トーンカーブで 234、色ごとで 248 まで伸びていた）。
    /// 中身はどれもこの中に収める（いちばん高いのはトーンカーブの 158）。字が大きいときだけ伸びて、写真の欄が縮む
    static let panelHeight: CGFloat = 160
    /// **文字の大きさの上限（2026-10-17 判断）。** 字は文字サイズの設定に付いてくる
    /// （それまで `.system(size:)` の固定だった）が、写真を主役に残すため、
    /// 写真の欄を押しつぶす「さらに大きな文字」の段では止める。
    ///
    /// 2026-11-14 判断（人間工学の点検「追加の点検 4」・HIG「少なくとも 200%」）: 前は画面まるごとに置いていた上限を、
    /// **写真の上の字（「編集前」「元の写真」）と、大きくできない帯（上のバー・下のタブ・フィルムと調整の横の帯）だけ**に
    /// 残した。帯の押せる字は長押しで大きく見せる（`accessibilityShowsLargeContentViewer`・系統の上のバー・下の札と同じ形）。
    /// 説明の一言・強さと値・「0に戻す」は上限を外した（字が伸びたら道具の段が伸び、写真の欄が縮む）
    static let typeLimit = DynamicTypeSize.xxxLarge

    var body: some View {
        VStack(spacing: 0) {
            header
            if let note {
                // 黒地の上の薄い灰（板の text-3 #999999・黒に 7.37）。本文系の最小 12pt
                Text(note)
                    .jpSystemFont(12, relativeTo: .caption)
                    .foregroundStyle(Self.hint)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .accessibilityIdentifier("photoEdit.note")
            }
            // 写真に保存できなかった知らせ。写真に重ねない
            PhotoSaveNotice(.edit, padding: EdgeInsets(top: 0, leading: JPSpace.gutter, bottom: JPSpace.xs, trailing: JPSpace.gutter))
            photo
                // 2026-11-12（説明なしで分かる 項目7）: 「写真を長押しすると、編集前と比べられます」の一言を外した。
                // 比べる口は写真の右下の「元の写真」の印（`originalButton`）。写真の長押しも近道として残す
                .padding(.bottom, 8)
            tabs
            Group {
                switch screen.tab {
                case .film: filmPanel
                case .adjust, .color, .effects: PhotoEditToolPanel(screen: $screen)
                case .crop: PhotoEditCropPanel(screen: $screen)
                }
            }
            .frame(minHeight: Self.panelHeight, alignment: .top)
            .padding(.top, 10)
        }
        // 色の背景は安全域の外まで塗る（`background(_:ignoresSafeAreaEdges:)` の既定）
        .background(Color.black)
        .preferredColorScheme(.dark)
        // 切り抜きの札では枠の外も見せる（`PhotoEditScreen.previewRecipe`）
        .onChange(of: screen.previewRecipe) { _, recipe in
            preview.request(recipe)
        }
        .onChange(of: preview.pixelSize) { _, size in
            screen.imageSize = size
        }
        .confirmationDialog(L("編集を保存せずに閉じますか？", "Close without saving your edits?"),
                            isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(L("保存せずに閉じる", "Close without saving"), role: .destructive) { onCancel() }
            Button(L("編集を続ける", "Keep editing"), role: .cancel) { }
        }
    }

    // MARK: - 上

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                if screen.asksBeforeDiscard { confirmDiscard = true } else { onCancel() }
            } label: {
                Text(L("キャンセル", "Cancel"))
                    .jpSystemFont(17, relativeTo: .body)
                    .foregroundStyle(WebTheme.foreground)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("photoEdit.cancel")
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                historyButton(symbol: "arrow.uturn.backward", label: L("取り消す", "Undo"),
                              enabled: screen.canUndo) { screen.undo() }
                historyButton(symbol: "arrow.uturn.forward", label: L("やり直す", "Redo"),
                              enabled: screen.canRedo) { screen.redo() }
                saveButton
            }
            Spacer(minLength: 0)
            Button {
                onDone(screen.finished)
            } label: {
                Text(L("完了", "Done"))
                    .jpSystemFont(17, weight: .semibold, relativeTo: .body)
                    // 黒地のヘッダーの文字ボタンなので真鍮（owner の好み: デザインの箇所は白より真鍮）
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("photoEdit.done")
        }
        .padding(.horizontal, 6)
        .frame(height: 52)
        // 大きくできない上のバー（高さ 52）。字は上限で止め、長押しで大きく見せる（`typeLimit` の注記）
        .dynamicTypeSize(...Self.typeLimit)
    }

    /// 「写真に保存」（2026-12-14・ひゃんさん「保存する時もね」）。編集した写真を端末の写真に足す。
    /// 投稿しなくても残せる。押すのは1回（今までは端末に残す道が無かった）
    private var saveButton: some View {
        Button {
            saveToPhotos()
        } label: {
            ZStack {
                if saving {
                    ProgressView().tint(WebTheme.foreground)
                } else {
                    Image(systemName: "square.and.arrow.down")
                        .jpSystemFont(19, weight: .medium, relativeTo: .body)
                        .foregroundStyle(WebTheme.foreground)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(saving)
        .accessibilityLabel(PhotoEditScreen.saveButtonLabel)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.save")
    }

    /// 編集を当てた写真を書き出し（長い辺 4096・撮影情報と位置なし）、端末の写真に足す
    private func saveToPhotos() {
        guard !saving else { return }
        saving = true
        let recipe = screen.finished
        let source = source
        Task { @MainActor in
            let data = await Task.detached(priority: .userInitiated) {
                try? PhotoRenderer.shared.exportForLibrary(data: source(), recipe: recipe)
            }.value
            let outcome: ComposeGuide.SaveOutcome
            if let data {
                outcome = await PhotoSaveCenter.shared.save([.photo(data)], key: "edit", from: .edit)
            } else {
                outcome = .failed
            }
            saving = false
            // 許可の無い回は `PhotoSaveNotice` が言う（読み上げも）
            if outcome != .denied { showSaveMessage(PhotoEditScreen.saveMessage(for: outcome)) }
        }
    }

    private func showSaveMessage(_ text: String) {
        saveMessage = text
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(ToastCenter.duration * 1_000_000_000))
            if saveMessage == text { saveMessage = nil }
        }
    }

    private func historyButton(symbol: String, label: String, enabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .jpSystemFont(19, weight: .medium, relativeTo: .body)
                .foregroundStyle(WebTheme.foreground)
                .opacity(enabled ? 1 : 0.35)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    // MARK: - 写真

    private var photo: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color.black
                photoContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if screen.tab == .crop, !screen.showsBeforeLabel, let aspect = cropImageAspect {
                    PhotoCropOverlay(screen: $screen, imageAspect: aspect)
                }
                if let saveMessage {
                    // 写真の上なので白（「編集前」の札と同じ形）。上の真ん中
                    Text(saveMessage)
                        .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(Color.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .top)
                        .accessibilityHidden(true)
                }
                if screen.showsBeforeLabel {
                    // 写真の上なので白（真鍮は写真の上では読めない）
                    Text(L("編集前", "Original"))
                        .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(12)
                        .accessibilityHidden(true)
                }
            }
            // 右下の「元の写真」（2026-11-12・説明なしで分かる 項目7）。押している間だけ元の写真
            .overlay(alignment: .bottomTrailing) { originalButton }
            // 写真の上の字（「編集前」「元の写真」）は上限で止める（`typeLimit` の注記）
            .dynamicTypeSize(...Self.typeLimit)
            .contentShape(Rectangle())
            // **触れている間を取る**（距離 0 の DragGesture）。`onLongPressGesture` は長押しと認めた瞬間に
            // 終わるので、離すまで編集前を出し続けられない。触れてから `holdDelay` たったら時計を送り、
            // 判定は `PhotoEditScreen.press`（純）に任せる。離したら必ず戻す——離した・取り消された、の
            // どちらでも `touching` が false に戻るので、それを `onChange` で拾って `.ended` を送る
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { _ in
                        guard screen.pressedAt == nil else { return }
                        screen.press(.began(at: Date()))
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: UInt64(PhotoEditScreen.holdDelay * 1_000_000_000))
                            // 素早いタップで触れた・離したが1回の描き直しにまとまると `onChange` が来ない。
                            // もう触れていなければ時計を送らず、触れた印も消す（編集前を出したまま残さない）
                            guard touching else { screen.press(.ended); return }
                            screen.press(.tick(now: Date()))
                        }
                    }
                    // 離した合図は2つの道で送る（`.ended` は何度来ても同じ結果）
                    .onEnded { _ in screen.press(.ended) }
            )
            .onChange(of: touching) { _, now in
                if !now { screen.press(.ended) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(screen.showsBeforeLabel ? L("元の写真", "Original photo")
                                                        : L("編集中の写真", "Photo being edited"))
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("photoEdit.photo")
            // 読み上げでは長押しが届かない。操作で切り替える（`PhotoEditScreen.toggleCompare`・2026-10-17）
            .accessibilityAction(named: screen.compareActionName) {
                screen.toggleCompare()
                UIAccessibility.post(notification: .announcement, argument: screen.compareAnnouncement)
            }
            // 枠の大きさが 0 の回は待ち、次に大きさが取れたときに始める（`PhotoEditLoadSteps`）
            .onAppear { startPreview(box: proxy.size) }
            .onChange(of: proxy.size) { _, size in startPreview(box: size) }
            .onDisappear {
                preview.stop()
                PhotoSaveCenter.shared.close(.edit)
            }
        }
    }

    /// 切り抜きの枠を重ねる絵の縦横比。**いま出ている絵の比**（描き直しの途中でも枠が絵からずれない）。
    /// 絵がまだ無ければ写真の大きさから
    private var cropImageAspect: Double? {
        if let edited = preview.edited, edited.size.height > 0 { return Double(edited.size.width / edited.size.height) }
        guard let frame = screen.cropFrameSize, frame.height > 0 else { return nil }
        return frame.width / frame.height
    }

    /// 写真の右下の「元の写真」の印。**押している間だけ元の写真（無編集）**、離したら戻る。
    /// 写真の上なので白（「編集前」の札と同じ黒 62% の丸）。見た目は札、当たりは 44。
    /// 読み上げは写真の操作「編集前を見る」が受け持つ（写真の要素は中を1つにまとめている）
    @ViewBuilder
    private var originalButton: some View {
        // 切り抜きの札では出さない（枠の右下の隅と重なる。比べるのは写真の長押しで）
        if screen.tab != .crop { originalButtonBody }
    }

    private var originalButtonBody: some View {
        HStack(spacing: JPSpace.xxs) {
            Image(systemName: "photo")
                .accessibilityHidden(true)
            Text(PhotoEditScreen.originalButtonLabel)
        }
        .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
        .foregroundStyle(Color.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.black.opacity(holdingOriginal ? 0.8 : 0.62), in: Capsule())
        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
        .padding(8)
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($holdingOriginal) { _, state, _ in state = true }
                .onChanged { _ in
                    guard !screen.showsBeforeLabel else { return }
                    screen.press(.holdOriginal(at: Date()))
                }
                .onEnded { _ in screen.press(.ended) }
        )
        .onChange(of: holdingOriginal) { _, now in
            if !now { screen.press(.ended) }
        }
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.original")
    }

    private func startPreview(box: CGSize) {
        preview.start(source: source, box: box, scale: Double(displayScale),
                      thumbPoints: Double(Self.thumbSize), current: screen.previewRecipe)
    }

    /// 写真の欄の中身（`PhotoEditScreen.photoShown`）
    @ViewBuilder
    private var photoContent: some View {
        switch screen.photoShown(hasEdited: preview.edited != nil, hasBefore: preview.before != nil,
                                 hasPlaceholder: placeholder != nil, failed: preview.failed,
                                 renderFailed: preview.renderFailed) {
        case .edited:
            if let edited = preview.edited {
                Image(uiImage: edited).resizable().aspectRatio(contentMode: .fit)
            }
        case .before:
            if let before = preview.before {
                Image(uiImage: before).resizable().aspectRatio(contentMode: .fit)
            }
        case .beforeRenderFailed:
            if let before = preview.before {
                Image(uiImage: before).resizable().aspectRatio(contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        // 写真の上なので白（「編集前」の札と同じ形）
                        Text(L("編集後の写真を表示できませんでした", "Couldn't show the edited photo"))
                            .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.black.opacity(0.62), in: Capsule())
                            .padding(12)
                    }
            }
        case .placeholder:
            // 帯の編集済みサムネ（長い辺 360px なので仮）。編集後の絵が届いたら差し替わる。
            // 写真の上なので、読み込み中の合図は白
            ZStack {
                placeholder?.resizable().aspectRatio(contentMode: .fit)
                ProgressView().tint(Color.white)
            }
        case .spinner:
            // 黒地の上なので真鍮（デザインシステム: 真鍮は黒い地の上だけ）
            ProgressView().tint(WebTheme.accent)
        case .failed:
            // 手元の写真を読めないときは、もう一度読んでも同じなので、次にすることを言う
            VStack(spacing: JPSpace.xs) {
                Text(L("写真を読み込めませんでした", "Couldn't load the photo"))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                Text(L("閉じて、写真を選び直してください", "Close this and choose the photo again."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, JPSpace.gutter)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("photoEdit.loadFailed")
        }
    }

    // MARK: - タブ

    /// フィルム / 調整。2026-10-31 判断（#426）: マイページと同じ札（`ProfileTabBar`——下線がばねで滑る・
    /// 当たりを札の間の半分まで広げる・押している間は白）。以前はここだけ自前の札（幅いっぱいの2つ割り・
    /// 下線は瞬時に入れ替わる）だった。**中身は横にめくらない**——フィルムの列は横に流れ、調整はつまみを
    /// 横に動かすので、払いで札を替えると指の意味が分からなくなる（札を押して替える）
    private var tabs: some View {
        ProfileTabBar(tabs: PhotoEditScreen.Tab.allCases, selection: $screen.tab, movesContent: false)
            // 大きくできない下のタブ（`typeLimit` の注記）
            .dynamicTypeSize(...Self.typeLimit)
    }

    // MARK: - フィルム

    private var filmPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    presetButton(id: nil, name: L("なし", "None"))
                    ForEach(PhotoPresets.all) { preset in
                        presetButton(id: preset.id, name: preset.name)
                    }
                }
                .padding(.horizontal, 16)
                // 選んでいる輪（外へ 4pt）が切れないように
                .padding(.vertical, 4)
            }
            // 見本の絵の幅に名前を置く横の帯（`typeLimit` の注記）。名前は長押しで大きく見せる
            .dynamicTypeSize(...Self.typeLimit)
            if let strength = screen.strengthSlider {
                HStack(spacing: 14) {
                    Text(L("強さ", "Strength"))
                        .jpSystemFont(13, relativeTo: .footnote)
                        .foregroundStyle(Self.idle)
                    Slider(value: Binding(get: { strength }, set: { screen.dragStrength($0) }),
                           in: PhotoEditScreen.strengthSliderRange,
                           onEditingChanged: { editing in if !editing { screen.endDrag() } })
                        .tint(Self.track)
                        .accessibilityLabel(L("フィルムの強さ", "Film strength"))
                        .accessibilityValue("\(Int(strength))")
                    Text("\(Int(strength))")
                        .font(JPFont.number(15, weight: .regular, relativeTo: .subheadline))
                        .foregroundStyle(WebTheme.foreground)
                        // 上限を外したので、字が伸びたら幅も伸ばす（34 に押し込めると「…」になる）
                        .frame(minWidth: 34, alignment: .trailing)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
            }
        }
    }

    private func presetButton(id: String?, name: String) -> some View {
        let selected = screen.selectedPresetId == id
        return Button {
            screen.selectPreset(id)
        } label: {
            VStack(spacing: 6) {
                Group {
                    if let thumb = preview.thumbs[id ?? PhotoEditPreview.noneKey] {
                        Image(uiImage: thumb).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        WebTheme.surface
                    }
                }
                .frame(width: Self.thumbSize, height: Self.thumbSize)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                // 選んでいるのは真鍮 2px の輪（黒い隙間 2px を挟んで外側に）
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(selected ? WebTheme.accent : Color.clear, lineWidth: 2)
                        .padding(-4)
                )
                Text(name)
                    .jpSystemFont(12, weight: selected ? .semibold : .regular, relativeTo: .caption)
                    .foregroundStyle(selected ? WebTheme.accent : Self.idle)
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(minWidth: 70)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
    }
}
