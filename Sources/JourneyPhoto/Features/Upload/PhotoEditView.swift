import SwiftUI
import UIKit

/// 写真の編集画面（Phase 2・2026-10-02）。投稿画面の帯のサムネを押すと開く（写真ごと）。
///
/// 2026-12-29 に「かんたん」と「くわしく」の2つの形にした（owner 承認「はい、かんたんのほうはプリセットも豊富に」）。上から:
/// - 上のバー: 左「キャンセル」、真ん中に光の分布（「くわしく」だけ。押すと白飛びと黒つぶれを写真の上に色で示す）、
///   右に「写真に保存」（「くわしく」では「…」。押すと道具の段に、これまでの手順、ほかの写真に貼る、写真に保存が並ぶ・`PhotoEditMorePanel`）と
///   「完了」（真鍮・太字）
/// - 写真（`PhotoEditPhotoArea`）。黒地に収め、上には何も重ねない
/// - 写真のすぐ下の段（`PhotoEditMiddleRow`）: 取り消す、やり直す ／ かんたん｜くわしく ／ 元の写真
/// - 札と、その中身。かんたん: フィルム、明るさと色、切り抜き。くわしく: フィルム、明るさ、色、効果、範囲、切り抜き。
///   道具の段の高さ（`panelHeight`）は形も札も同じで、切り替えても写真の大きさは変わらない
///
/// 形を切り替えても、直した内容と履歴は同じ1つのレシピのまま。状態と判定は `PhotoEditScreen`（純・Linux で試験）。
/// 描くのは `PhotoEditPreview`（画面の処理の外で・最新だけ）。**元の画素は変えない**——返すのはレシピだけ
struct PhotoEditView: View {

    /// 編集の元を読む口（画面の処理の外で呼ぶ・`PendingPhoto.editSourceReader`）
    let source: @Sendable () -> Data
    /// 「完了」。確定したレシピを返す
    let onDone: (PhotoRecipe) -> Void
    /// 「キャンセル」（編集を捨てる）。編集前の見た目のレシピを返す（`PhotoEditScreen.cancelled`）
    let onCancel: (PhotoRecipe) -> Void
    /// 直しが変わるたびに、今のレシピを渡す（書きかけに残す・`UploadViewModel.noteEditing`）。要らなければ nil
    let onEditing: ((PhotoRecipe) -> Void)?
    /// 帯の編集済みサムネ（編集済みの写真で開き直したとき）。編集後の最初の絵が届くまで仮に出す
    /// （`PhotoEditScreen.photoShown`）
    let placeholder: Image?
    /// 上の帯の下に出す一言（投稿済みの写真を編集し直すとき・`PhotoRecolor.note`）。投稿の途中は nil
    let note: String?
    /// 同じ投稿のほかの写真に、この色を貼る口（投稿済みの写真の編集では nil）
    let paste: PhotoEditPaste?

    @State private var screen: PhotoEditScreen
    /// 札「フィルム」で開いている組
    @State private var shelf: PhotoFilmShelf
    @StateObject private var preview = PhotoEditPreview()
    @StateObject private var saveScreen = PhotoSaveScreen(.edit)
    @State private var confirmDiscard = false
    /// 写真に保存している途中か
    @State private var saving = false
    /// 結果の一言（写真の上に3秒出す）
    @State private var message: String?
    @Environment(\.displayScale) private var displayScale

    init(recipe: PhotoRecipe, source: @escaping @Sendable () -> Data, placeholder: Image? = nil,
         note: String? = nil, paste: PhotoEditPaste? = nil, onEditing: ((PhotoRecipe) -> Void)? = nil,
         onDone: @escaping (PhotoRecipe) -> Void, onCancel: @escaping (PhotoRecipe) -> Void) {
        self.source = source
        self.placeholder = placeholder
        self.note = note
        self.paste = paste
        self.onEditing = onEditing
        self.onDone = onDone
        self.onCancel = onCancel
        // 最後に使った形で開き、選んであるフィルムの組を開いておく
        _screen = State(initialValue: PhotoEditScreen(original: recipe, mode: PhotoEditModePreference().mode))
        _shelf = State(initialValue: PhotoFilmShelf.shelf(for: recipe.sanitized.preset?.id, own: OwnFilmStore.shared.films))
    }

    /// 板の色（黒地の上の灰。デザインシステムの値）
    static let selectedFill = Color(red: 0x1A / 255.0, green: 0x1A / 255.0, blue: 0x1A / 255.0)
    static let idle = Color(red: 0xB8 / 255.0, green: 0xB8 / 255.0, blue: 0xB8 / 255.0)
    static let hint = Color(red: 0x99 / 255.0, green: 0x99 / 255.0, blue: 0x99 / 255.0)
    /// つまみの溝（板の outline #666666。#3A3A3A は黒地で見えにくかった）
    static let track = WebTheme.outline
    /// 道具の段の高さ。**どちらの形でも、どの札でも同じ高さ**にして、写真の大きさを変えない
    /// （2026-12-16・デザインの頁28 案1。2026-12-29 に組の札の列が入ったので 160 から 172 にした）。
    /// 中身はどれもこの中に収める（フィルムの札でちょうど 172）。字が大きいときだけ伸びて、写真の欄が縮む
    static let panelHeight: CGFloat = 172
    /// **文字の大きさの上限（2026-10-17 判断）。** 字は文字サイズの設定に付いてくる
    /// （それまで `.system(size:)` の固定だった）が、写真を主役に残すため、
    /// 写真の欄を押しつぶす「さらに大きな文字」の段では止める。
    ///
    /// 2026-11-14 判断（人間工学の点検「追加の点検 4」・HIG「少なくとも 200%」）: 前は画面まるごとに置いていた上限を、
    /// **写真の上の字（「編集前」など）と、大きくできない帯（上のバー、写真のすぐ下の段、札、フィルムと「明るさと色」の横の帯）だけ**に
    /// 残した。帯の押せる字は長押しで大きく見せる（`accessibilityShowsLargeContentViewer`・系統の上のバー・下の札と同じ形）。
    /// 説明の一言とつまみの行は上限を外した（字が伸びたら道具の段が伸び、写真の欄が縮む）
    static let typeLimit = DynamicTypeSize.xxxLarge

    var body: some View {
        VStack(spacing: 0) {
            header.viewTypeBoundary()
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
                    .viewTypeBoundary()
            }
            // 写真に保存できなかった知らせ。写真に重ねない
            PhotoSaveNotice(.edit, padding: EdgeInsets(top: 0, leading: JPSpace.gutter, bottom: JPSpace.xs, trailing: JPSpace.gutter))
            PhotoEditPhotoArea(screen: $screen, preview: preview, placeholder: placeholder, message: message, start: startPreview)
            PhotoEditMiddleRow(screen: $screen)
            tabs.viewTypeBoundary()
            panel.viewTypeBoundary()
        }
        // 数字を入れるキーボードが出ても、写真の大きさを変えない
        .ignoresSafeArea(.keyboard)
        // UI テストで狭い画面の幅にする（ふだんは画面いっぱい）
        .frame(maxWidth: PreviewSession.photoEditWidth ?? .infinity)
        .frame(maxWidth: .infinity)
        // 色の背景は安全域の外まで塗る（`background(_:ignoresSafeAreaEdges:)` の既定）
        .background(Color.black)
        .preferredColorScheme(.dark)
        .onAppear { preview.showsLight = screen.mode == .detailed }
        .onChange(of: screen.mode) { _, mode in preview.showsLight = mode == .detailed }
        .onChange(of: screen.showsClipping) { _, on in preview.marksClipping = on }
        // 切り抜きの札では枠の外も見せる（`PhotoEditScreen.previewRecipe`）
        .onChange(of: screen.previewJob) { _, job in
            preview.request(job)
        }
        .onChange(of: preview.pixelSize) { _, size in
            screen.imageSize = size
        }
        .confirmationDialog(L("編集を保存せずに閉じますか？", "Close without saving your edits?"),
                            isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button(L("保存せずに閉じる", "Close without saving"), role: .destructive) { onCancel(screen.cancelled) }
            Button(L("編集を続ける", "Keep editing"), role: .cancel) { }
        }
    }

    // MARK: - 上

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                if screen.asksBeforeDiscard { confirmDiscard = true } else { onCancel(screen.cancelled) }
            } label: {
                Text(L("キャンセル", "Cancel"))
                    .jpSystemFont(17, relativeTo: .body)
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityShowsLargeContentViewer()
            .accessibilityIdentifier("photoEdit.cancel")
            Spacer(minLength: 4)
            if screen.mode == .detailed {
                PhotoEditLightGraph(graph: preview.light, isOn: screen.showsClipping) { screen.toggleClipping() }
                    .viewTypeBoundary()
                Spacer(minLength: 4)
            }
            if screen.mode == .detailed { moreButton.viewTypeBoundary() } else { saveButton.viewTypeBoundary() }
            Button {
                onDone(screen.finished)
            } label: {
                Text(L("完了", "Done"))
                    .jpSystemFont(17, weight: .semibold, relativeTo: .body)
                    // 黒地のヘッダーの文字ボタンなので真鍮（owner の好み: デザインの箇所は白より真鍮）
                    .foregroundStyle(WebTheme.accent)
                    .fixedSize()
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
        barButton(symbol: "square.and.arrow.down", isOn: false, label: PhotoEditScreen.saveButtonLabel) { saveToPhotos() }
            .disabled(saving)
            .accessibilityIdentifier("photoEdit.save")
    }

    /// 「…」。もう一度押すと閉じる。写真に保存している間は、ここに読み込み中の合図を出す
    private var moreButton: some View {
        let isOpen = screen.more != nil
        return barButton(symbol: "ellipsis", isOn: isOpen, label: L("ほかの操作", "More")) { screen.toggleMore() }
            .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("photoEdit.more")
    }

    private func barButton(symbol: String, isOn: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                if saving {
                    ProgressView().tint(WebTheme.foreground)
                } else {
                    Image(systemName: symbol)
                        .jpSystemFont(19, weight: .medium, relativeTo: .body)
                        .foregroundStyle(isOn ? WebTheme.accent : WebTheme.foreground)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer()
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
            if outcome != .denied { say(PhotoEditScreen.saveMessage(for: outcome)) }
        }
    }

    /// 結果の一言を、写真の上に3秒出して読み上げる
    private func say(_ text: String) {
        message = text
        UIAccessibility.post(notification: .announcement, argument: text)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(ToastCenter.duration * 1_000_000_000))
            if message == text { message = nil }
        }
    }

    // MARK: - 写真

    private func startPreview(box: CGSize) {
        OwnFilmStore.shared.load()
        preview.start(source: source, box: box, scale: Double(displayScale),
                      thumbPoints: Double(PhotoEditFilmPanel.thumbSize), current: screen.previewJob,
                      shelf: shelf, own: OwnFilmStore.shared.films)
    }

    /// 読み上げの操作で、編集前と編集後を切り替える（`PhotoEditScreen.toggleCompare`）
    static func toggleCompare(_ screen: inout PhotoEditScreen) {
        screen.toggleCompare()
        UIAccessibility.post(notification: .announcement, argument: screen.compareAnnouncement)
    }

    // MARK: - 札と中身

    /// 2026-10-31 判断（#426）: マイページと同じ札（`ProfileTabBar`）。**中身は横にめくらない**——フィルムの列は横に流れ、
    /// つまみも横に動かすので、払いで札を替えると指の意味が分からなくなる（札を押して替える）
    private var tabs: some View {
        Group {
            if screen.mode == .simple {
                ProfileTabBar(tabs: PhotoEditScreen.SimpleTab.allCases, selection: $screen.simpleTab, movesContent: false)
            } else {
                ProfileTabBar(tabs: PhotoEditScreen.Tab.allCases, selection: $screen.tab, movesContent: false)
            }
        }
        // 大きくできない札（`typeLimit` の注記）
        .dynamicTypeSize(...Self.typeLimit)
    }

    private var panel: some View {
        Group {
            if let more = screen.more {
                PhotoEditMorePanel(screen: $screen, more: more, paste: paste, save: saveToPhotos)
            } else {
                tools.viewTypeBoundary()
            }
        }
        .environment(\.allowsPhotoEditNumberEntry, screen.mode == .detailed)
        .frame(minHeight: Self.panelHeight, alignment: .top)
        .padding(.top, JPSpace.xs)
        .onChange(of: screen.current) { _, _ in onEditing?(screen.finished) }
    }

    /// 開いている札の道具
    private var tools: some View {
        Group {
            switch screen.tab {
            case .film:
                PhotoEditFilmPanel(screen: $screen, shelf: $shelf, preview: preview, store: .shared, say: say)
            case .crop:
                PhotoEditCropPanel(screen: $screen)
            case .region:
                PhotoEditRegionPanel(screen: $screen, preview: preview)
            case .adjust, .color, .effects:
                if screen.mode == .simple {
                    PhotoEditSimpleLightPanel(screen: $screen)
                } else {
                    PhotoEditToolPanel(screen: $screen)
                }
            }
        }
    }

    /// 型の深さを測る並び（`ScreenTypeStackTests`）。分けた部品の `body` も一緒に
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoEditView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("header", D.type { (v: V) in v.header }),
            ("saveButton", D.type { (v: V) in v.saveButton }),
            ("moreButton", D.type { (v: V) in v.moreButton }),
            ("tabs", D.type { (v: V) in v.tabs }),
            ("panel", D.type { (v: V) in v.panel }),
            ("tools", D.type { (v: V) in v.tools }),
        ] + PhotoEditPhotoArea.typeSegments() + PhotoEditMiddleRow.typeSegments() + PhotoEditFilmPanel.typeSegments()
            + PhotoEditToolPanel.typeSegments() + PhotoEditSliderRow.typeSegments() + PhotoEditMorePanel.typeSegments()
            + [("LightGraph", PhotoEditLightGraph.Body.self)]
    }
}

/// 光の分布（「くわしく」の上のバーの真ん中）。赤、緑、青を重ねて見せる。左が暗い所、右が明るい所。
/// 押すと、白く飛んだ所と黒くつぶれた所を写真の上に色で示し、もう一度押すと消える（2026-12-29）。
/// 数えるのは `PhotoEditPreview`（画面の処理の外）
struct PhotoEditLightGraph: View {
    /// まだ数えていなければ nil
    let graph: PhotoLightGraph?
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            GeometryReader { proxy in
                ZStack {
                    if let graph {
                        Self.shape(graph.red, in: proxy.size).fill(Self.redInk).blendMode(.plusLighter)
                        Self.shape(graph.green, in: proxy.size).fill(Self.greenInk).blendMode(.plusLighter)
                        Self.shape(graph.blue, in: proxy.size).fill(Self.blueInk).blendMode(.plusLighter)
                    }
                }
                .compositingGroup()
            }
            .frame(minWidth: WebTheme.minTapTarget, maxWidth: 100)
            .frame(height: 30)
            // 示している間は真鍮の枠（黒地の上）
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(isOn ? WebTheme.accent : Color.clear, lineWidth: 1.5).padding(-3))
            .frame(height: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("光の分布", "Histogram"))
        .accessibilityValue(graph?.spoken ?? "")
        .accessibilityHint(isOn ? L("押すと、写真の上の印を消します", "Hides the marks on the photo")
                                : L("押すと、白く飛んだ所と黒くつぶれた所を写真の上に色で示します", "Marks blown and crushed areas on the photo"))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("photoEdit.light")
    }

    /// 重なった所が灰色から白に見える、少し落とした3色
    private static let redInk = Color(red: 0xE0 / 255.0, green: 0x3A / 255.0, blue: 0x2E / 255.0)
    private static let greenInk = Color(red: 0x2F / 255.0, green: 0xA8 / 255.0, blue: 0x4F / 255.0)
    private static let blueInk = Color(red: 0x2F / 255.0, green: 0x6F / 255.0, blue: 0xE0 / 255.0)

    static func shape(_ columns: [Double], in size: CGSize) -> Path {
        Path { path in
            guard columns.count > 1 else { return }
            path.move(to: CGPoint(x: 0, y: size.height))
            for (i, column) in columns.enumerated() {
                path.addLine(to: CGPoint(x: size.width * CGFloat(i) / CGFloat(columns.count - 1),
                                         y: size.height * CGFloat(1 - column)))
            }
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
        }
    }
}
