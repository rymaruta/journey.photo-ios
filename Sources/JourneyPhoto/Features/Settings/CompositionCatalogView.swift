import SwiftUI
import PhotosUI
import UIKit

/// 撮影画面と同じ37種類を、撮影前にも学べる読み物として見せる。
/// 図は実際の写真ではなく、カメラに出るガイド線の配置例。
///
/// **v2（2026-10-14・板 Compositions）**: 大見出しは明朝 30 の「構図一覧」。節の見出しは真鍮の眉ラベルと消えていく線
/// （`JPEyebrowLine`）、行は札に入れず 64 の素の行に白 8% の区切り線。
///
/// 2026-12-10 判断（設定の案 A）: 上のバーの題「撮影ガイド」をやめた（大見出しと2つの名前が同時に出て、説明の画面の
/// 戻るボタンも「撮影ガイド」になっていた）。題も戻るボタンも「構図一覧」。左右の端は設定と同じ 16、行は設定の行と同じ字
/// （題 15・説明 13 の text-2・矢印 13 の白 35%・`JPRowStyle`）
struct CompositionCatalogView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Text(CompositionCatalogText.title)
                    .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                    .foregroundStyle(WebTheme.text)
                    .accessibilityAddTraits(.isHeader)
                Text(CompositionCatalogText.lead)
                    .font(JPFont.footnote)
                    .lineSpacing(3)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                // 段へ飛ぶチップ（2026-12-16・頁29 案4「一覧は種類で絞れる」。構図のシートと同じ部品）。
                // 一覧の左右の端（16）に合わせるので、チップの列の内側の余白の分だけ外へ出す
                CompositionSectionChips { section in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo(section.id, anchor: .top) }
                }
                .padding(.horizontal, -JPSpace.gutter)
                .padding(.top, JPSpace.xxs)
                ForEach(CompositionSection.allCases) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        JPEyebrowLine(section.title)
                            .padding(.top, JPSpace.xl)
                            .padding(.bottom, JPSpace.xxs)
                        ForEach(section.kinds) { kind in
                            NavigationLink { CompositionExplanationView(kind: kind) } label: {
                                HStack(spacing: 14) {
                                    CompositionThumbnail(kind: kind, cornerRadius: 8)
                                        .frame(width: 44)
                                    VStack(alignment: .leading, spacing: JPRowStyle.titleDetailGap) {
                                        Text(kind.name).font(JPFont.bodyEmphasis)
                                            .foregroundStyle(WebTheme.text)
                                        Text(CompositionExample.scene(for: kind))
                                            .font(JPRowStyle.detailFont).foregroundStyle(JPRowStyle.detailColor)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 4)
                                    // 2026-10-17 owner: 右に作例写真（構図のシートの札と同じ形）
                                    CompositionExampleThumb(kind: kind)
                                    Image(systemName: JPRowStyle.Trailing.chevron.symbol ?? "chevron.right")
                                        .font(.system(size: JPRowStyle.chevronSize, weight: .semibold))
                                        .foregroundStyle(Color.white.opacity(JPRowStyle.chevronOpacity))
                                        .accessibilityHidden(true)
                                }
                                .padding(.vertical, 10)
                                .frame(minHeight: JPHeight.tallRow)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(JPRowButtonStyle())
                            .accessibilityIdentifier("composition.catalog.\(kind.rawValue)")
                        }
                    }
                    .id(section.id)
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.section)
        }
        }
        .webScreen()
        // 題は戻るボタン（説明の画面の「< 構図一覧」）のために持つが、バーの中央には出さない（設定の下の画面と同じ）
        .navigationTitle(CompositionCatalogText.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
    }
}

/// 構図一覧の言葉（設定の行と画面の題で同じ名前・2026-12-10）
enum CompositionCatalogText {
    static var title: String { L("構図一覧", "Composition guide") }
    /// 1行で言い切る（「左の図はガイド線、右は写真」は行の絵で分かるので省いた・2026-12-10）
    static var lead: String { L("撮りたい場面に合う構図を選べます。", "Pick a composition that fits your scene.") }
}

struct CompositionExplanationView: View {
    let kind: CompositionKind
    @State private var variant = 0
    @State private var showGuideLines = true
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var exampleImage: UIImage?
    /// 選んだ写真を読んでいる最中（iCloud から落とすこともある・`PickedPhoto`）
    @State private var isReadingPhoto = false
    @ToastSender private var toasts
    /// 開いている解説の段。最初は「どういう構図か」だけ開く（長い文を一度に並べない）
    @State private var openParts: Set<CompositionLesson.Part> = [.what]
    /// 「この構図で撮る」（2026-12-22）。撮る画面と、そこから投稿までの流れは観光スポットの頁と同じ部品
    @StateObject private var composeLauncher = ComposeGuideLauncher()
    /// 撮る画面で「投稿する」を押した1枚
    @State private var pendingCapture: CameraCapture?
    @State private var showUpload = false

    private static let pictureId = "composition.explanation.picture"

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                // 板 v2: 明朝 30 の題の右に、難しさの札（12・text-2・白 14% の線）
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(kind.name)
                        .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                        .foregroundStyle(WebTheme.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(kind.difficulty.label)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .padding(.horizontal, JPSpace.xs)
                        .padding(.vertical, 1)
                        .overlay(RoundedRectangle(cornerRadius: JPRadius.s).strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
                }

                // 作例の配置図。写真（端末の中だけで扱う）が選ばれた場合は写真の上に同じガイド線を重ねる。
                VStack(alignment: .leading, spacing: 12) {
                    ZStack {
                        LinearGradient(colors: [Color(red: 0.20, green: 0.29, blue: 0.32),
                                                Color(red: 0.09, green: 0.12, blue: 0.14)],
                                       startPoint: .top, endPoint: .bottom)
                        if let exampleImage {
                            Image(uiImage: exampleImage)
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        } else if UIImage(named: "composition-ai-\(kind.rawValue)") != nil {
                            Image("composition-ai-\(kind.rawValue)")
                                .resizable()
                                .scaledToFill()
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                        } else {
                            Image(systemName: CompositionExample.symbol(for: kind))
                                .font(.system(size: 86, weight: .ultraLight))
                                .foregroundStyle(Color.white.opacity(0.35))
                        }
                        if showGuideLines {
                            CompositionOverlay(kind: kind, variant: variant, lineOpacity: 0.7,
                                               levelDegrees: 0, shadowed: false)
                        }
                    }
                    .aspectRatio(0.75, contentMode: .fit)
                    .frame(maxWidth: 270)
                    // 板 v2: 写真の札の角 14
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                    .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
                        .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                    .frame(maxWidth: .infinity)
                    .id(Self.pictureId)
                    Text(exampleImage != nil
                         ? L("端末内の写真（アップロードされません）", "Photo on your device (not uploaded)")
                         : (UIImage(named: "composition-ai-\(kind.rawValue)") != nil
                            ? CompositionExample.bundledCaption
                            : L("線の配置図（写真ではありません）", "Guide line layout (illustration, not a photo)")))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                    Toggle(L("ガイド線を表示", "Show guide lines"), isOn: $showGuideLines)
                        .font(JPFont.body)
                        // 板 v2: 軌道は暗い真鍮（brass-deep）。白いつまみが乗って入切が見える（`JPToggleRow` と同じ）
                        .tint(WebTheme.accentDeep)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .accessibilityIdentifier("composition.explanation.showLines")
                    if kind.hasVariants {
                        Button {
                            variant = kind.nextVariant(after: variant)
                        } label: {
                            Label(L("向き：\(kind.variantName(variant))", "Orientation: \(kind.variantName(variant))"),
                                  systemImage: "rotate.right")
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityIdentifier("composition.explanation.variant")
                    }
                }

                explanationSection(L("どんな構図？", "How it works"), text: CompositionExample.explanation(for: kind))
                explanationSection(L("こんな場面で", "Example scene"), text: CompositionExample.scene(for: kind))
                explanationSection(L("撮るときのコツ", "Shooting tip"), text: kind.tip)
                lessonSection
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.section)
        }
        // 下まで読んでから写真を選んでも、重ねた絵が見える所へ戻す
        .onChange(of: selectedPhoto) { _, item in
            if item != nil { proxy.scrollTo(Self.pictureId, anchor: .center) }
        }
        }
        .webScreen()
        .safeAreaInset(edge: .bottom) { actions }
        .composeGuidePresenter(composeLauncher, spotName: nil,
                               onPost: { capture in pendingCapture = capture },
                               onDismiss: { if SpotComposePost.opensUpload(pendingCapture) { showUpload = true } })
        .sheet(isPresented: $showUpload, onDismiss: {
            // 撮った1枚は次の投稿に持ち越さない
            pendingCapture = nil
            TabRouter.shared.postSheetClosed()
        }) {
            NavigationStack {
                UploadView(initialCapture: pendingCapture, onSaved: { TabRouter.shared.notePosted($0) })
            }
        }
        .navigationTitle(kind.name)
        .navigationBarTitleDisplayMode(.inline)
        // 画面を離れたら読むのをやめる（知らせも出さない）。戻ってきたら、選んだままの写真を読み直す
        .task(id: selectedPhoto) {
            guard let selectedPhoto else { return }
            await show(selectedPhoto)
        }
    }

    /// 選んだ写真を読んで、構図の線の下に敷く。読めなければ知らせる（前は黙って何も起きなかった）
    private func show(_ item: PhotosPickerItem) async {
        await PickedPhoto.take(viewer: { nil }, setReading: { isReadingPhoto = $0 },
                               read: { await PickedPhoto.read(item) },
                               unreadable: { finishPick(nil) },
                               use: { data in
                                   let image = await Task.detached(priority: .userInitiated) {
                                       try? ReferencePhotoLoader.previewJPEG(from: data)
                                   }.value
                                   guard !Task.isCancelled else { return }
                                   finishPick(image.flatMap { UIImage(data: $0) })
                               })
    }

    private func finishPick(_ image: UIImage?) {
        if let image {
            exampleImage = image
        } else {
            toasts.show(L("写真を読み込めませんでした", "Couldn't load the photo"), kind: .failure)
        }
        // 選択を戻す。戻さないと、同じ写真をもう一度選んでも何も起きない
        selectedPhoto = nil
    }

    /// 主ボタンは、いちばんしたい「この構図で撮る」。写真のある画面なので白（CLAUDE.md）。
    /// 自分の写真で確かめるのは下の字だけのボタン
    private var actions: some View {
        VStack(spacing: 0) {
            Button(action: shoot) {
                Label(L("この構図で撮る", "Shoot with this composition"), systemImage: "camera")
                    .jpPillButton(.main(onPhoto: true))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("composition.explanation.shoot")
            if isReadingPhoto {
                // 読んでいる間は、写真の編集の「写真を読み込んでいます…」と同じ形の1行に替える
                HStack(spacing: JPSpace.xs) {
                    ProgressView()
                    Text(L("写真を読み込んでいます…", "Loading the photo…"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
            } else {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    Text(L("自分の写真で構図を確認", "Try with your photo"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("composition.explanation.choosePhoto")
            }
        }
        .jpBottomBar()
    }

    /// 構図を覚えてから撮る画面を開く（撮る画面は最後に選んだ構図で始まる）
    private func shoot() {
        CompositionPreferences().choose(kind, variant: variant)
        composeLauncher.open(make: { ComposeGuide.Launch(sample: nil, samples: []) })
    }

    /// 解説の節（板 v2: 真鍮の眉と消えていく線 → 本文 15・text-2。札に入れない）
    private func explanationSection(_ title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            JPEyebrowLine(title)
            Text(text)
                .font(JPFont.body)
                .lineSpacing(5)
                .foregroundStyle(WebTheme.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, JPSpace.xs)
    }

    /// 詳しい解説（2026-10-16 owner「構図の説明が軽い」・`CompositionLessons`）。
    ///
    /// 2026-10-16 判断: 一覧は軽いまま、この画面の下に6つの段を折りたたみで置く。段の見出しは明朝 18
    /// （明朝の下限）・押せる高さ 44・右に開閉の山形（text-3）。本文は 15 の text-2、手順の番号は SF の
    /// 等幅数字で text-3（数は合図ではないので真鍮にしない・CLAUDE.md の実例）。真鍮は黒地の上の眉ラベルだけ
    private var lessonSection: some View {
        let lesson = CompositionLessons.lesson(for: kind)
        return VStack(alignment: .leading, spacing: 0) {
            JPEyebrowLine(L("詳しい解説", "In depth"))
                .padding(.bottom, JPSpace.xxs)
            ForEach(CompositionLesson.Part.allCases, id: \.self) { part in
                lessonRow(part, lesson: lesson)
            }
        }
        .padding(.top, JPSpace.m)
    }

    private func lessonRow(_ part: CompositionLesson.Part, lesson: CompositionLesson) -> some View {
        let isOpen = openParts.contains(part)
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isOpen { openParts.remove(part) } else { openParts.insert(part) }
                }
            } label: {
                HStack(spacing: JPSpace.s) {
                    Text(part.title)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(isOpen ? L("開いています", "Expanded") : L("閉じています", "Collapsed"))
            .accessibilityIdentifier("composition.lesson.\(part)")
            if isOpen {
                lessonBody(part, lesson: lesson)
                    .padding(.bottom, JPSpace.s)
            }
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
    }

    @ViewBuilder
    private func lessonBody(_ part: CompositionLesson.Part, lesson: CompositionLesson) -> some View {
        switch part {
        case .steps:
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                ForEach(Array(lesson.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Text("\(index + 1)")
                            .font(JPFont.mono(JPTypeScale.body, medium: true, relativeTo: .subheadline))
                            .foregroundStyle(WebTheme.text3)
                            .frame(minWidth: 16, alignment: .leading)
                            .accessibilityHidden(true)
                        lessonText(step)
                            .accessibilityLabel(L("手順\(index + 1)、\(step)", "Step \(index + 1), \(step)"))
                    }
                }
            }
        case .what: lessonText(lesson.what)
        case .why: lessonText(lesson.why)
        case .scenes: lessonText(lesson.scenes)
        case .mistakes: lessonText(lesson.mistakes)
        case .versus: lessonText(lesson.versus)
        }
    }

    private func lessonText(_ text: String) -> some View {
        Text(text)
            .font(JPFont.body)
            .lineSpacing(5)
            .foregroundStyle(WebTheme.text2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 一覧と詳細で同じ作例・解説を使い、撮影時の線と食い違わないようにする。
enum CompositionExample {
    /// 作例の絵の下の札。入っている作例は**すべて実際の写真**（出典と許諾は
    /// `Tools/composition-examples/photo-sources.json`、確認の記録は `docs/composition-ai-review.json`・source: photo）。
    ///
    /// 2026-10-14 判断（owner）: 文字どおりの形を描いた AI の絵（Z の字の道・線だけの絵）は写真の作例に
    /// なっていなかったので、無料で商用に使え表記の要らない写真（CC0・パブリックドメイン）に替えた。
    /// 2026-10-15 判断（owner「他もお願い」）: 残りの21枚も写真に替え、AI の絵はもう入っていない。
    /// 「AI生成」の札と、写真の構図を分けていた集合（photoKinds）は外した。AI の絵（source: individual）を
    /// 戻すと `CompositionAIExampleTests` が落ちる
    /// 2026-12-07 判断（札 #844）: 「作例写真」は撮る人の言葉なので、何の写真かをそのまま言う
    static var bundledCaption: String { L("この構図で撮った写真", "Photo using this composition") }

    static func scene(for kind: CompositionKind) -> String {
        switch kind {
        case .thirds: return L("灯台を縦の線に、水平線を下の線に", "A lighthouse on a vertical line, the horizon on the lower line")
        case .iphone: return L("砂浜を歩く人を交点に置く", "Place a person walking on the beach at an intersection")
        case .halves: return L("湖の島と映り込みを半分ずつ写す", "Split a lake island and its reflection in half")
        case .symmetry: return L("桟橋を中心の軸で左右に揃える", "Center a pier on the axis")
        case .hinomaru: return L("空に浮かぶ気球を画面の中央に", "Center a hot-air balloon in the sky")
        case .horizon: return L("白い砂丘の上に空を広く見せる", "Show more of the sky above white dunes")
        case .grid4, .squareGrid, .grid6x4:
            return L("建物の窓や柱の並びを整える", "Align rows of windows or columns")
        case .tianzige: return L("水辺の建物と映り込みを十字で釣り合わせる", "Balance a waterside building and its reflection on the cross")
        case .mizige: return L("回廊の線が中心の奥へ集まる", "Corridor lines converging on the center")
        case .phiGrid: return L("広い景色の小さな人影を内寄りの交点に", "Place a small figure at an inner intersection")
        case .goldenSpiral: return L("らせん階段の巻き込む先を渦の目に", "A spiral staircase curling into the eye")
        case .fibonacciGrid: return L("階段をたどって奥の扉へ", "Follow stairs toward a distant door")
        case .goldenTriangle: return L("斜面と人物を対角に並べる", "Arrange a slope and person diagonally")
        case .diagonals, .diagonal45, .obliqueThirds: return L("斜めに延びる道や稜線", "A sloping road or mountain ridge")
        case .thirdsDiagonals: return L("桟橋の先に座る人を交点に", "A person at the end of a pier, on a crossing")
        case .dynamicSymmetry: return L("斜面を登る人を線の交わる点に", "Hikers on a slope where the lines cross")
        case .armature: return L("橋のケーブルが斜めに集まる", "Bridge cables converging on the diagonals")
        case .rootRectangle: return L("√2に切り出す塔と山", "A pagoda and mountain framed for a √2 crop")
        case .triangle: return L("とがった山を三角に収める", "A pointed mountain inside the triangle")
        case .radial: return L("一点へ集まる線路や光", "Tracks or light converging at one point")
        case .tunnel: return L("鳥居や木のトンネルの奥へ", "Into a tunnel of torii gates or trees")
        case .frameWithin: return L("窓の向こうに見える海と小舟", "The sea and boats seen through a window")
        case .negativeSpace: return L("広い海に小さな灯台を置く", "A small lighthouse in a wide sea")
        case .lShape: return L("一本の木と地平線でL字を作る", "A lone tree and the horizon forming an L")
        case .zShape: return L("折り返す道を手前から奥へたどる", "Follow a winding road from near to far")
        case .sCurve: return L("S字に曲がる川の流れ", "An S-shaped river")
        case .cCurve: return L("湾曲する海岸線", "A curved coastline")
        case .square: return L("中央の建物を正方形に収める", "A building composed inside a square")
        case .ratio4x5: return L("縦長に切り出す街並み", "A street scene framed for 4:5")
        case .ratio9x16: return L("縦いっぱいに伸びる塔", "A tall tower in a 9:16 frame")
        case .ratio16x9: return L("横に広がる山並み", "A mountain panorama in 16:9")
        case .otherRatios: return L("雪の旧市街を比率で切り出す", "Frame a snowy old town for the chosen ratio")
        case .level: return L("海の水平線の傾きを確かめる", "Check that the sea horizon is level")
        }
    }

    static func explanation(for kind: CompositionKind) -> String {
        switch kind {
        case .thirds, .iphone: return L("画面を縦横それぞれ三等分します。主役を交点に置くと、周りの景色も伝えやすくなります。",
                                         "Divide the frame into thirds. An intersection leaves room for context.")
        case .halves: return L("中央の十字で画面を分けます。対になる形や明暗を比べたいときに使います。",
                                "Split the frame at the center to compare paired shapes or tones.")
        case .symmetry: return L("中央の縦線、横線を対称軸にします。両側の形や余白が釣り合う位置を探します。",
                                  "Use the center line as an axis and balance both sides.")
        case .hinomaru: return L("主役を中央に置きます。背景を整理すると、視線が迷わず主役に集まります。",
                                 "Center the subject and simplify the background to draw attention to it.")
        case .horizon: return L("水平線を上か下の三分割線へ。見せたい方に画面の三分の二を使います。",
                                "Place the horizon on an upper or lower third and give more room to the stronger half.")
        case .grid4, .squareGrid, .grid6x4: return L("細かい格子で傾きや間隔を確認します。線を全部使う必要はありません。",
                                                        "Use the grid to check alignment and spacing; you need not match every line.")
        case .tianzige: return L("外枠と中心の十字で、主役と四隅の重さを見比べます。",
                                 "Use the outer frame and cross to balance the center and corners.")
        case .mizige: return L("中心へ集まる十字と対角線を見て、形の流れを整えます。",
                                "Use the cross and diagonals to organize lines toward the center.")
        case .phiGrid: return L("黄金比で分けた線です。三分割より中心に近い交点を目安にします。",
                                "Golden-ratio divisions put the intersections nearer the center than thirds.")
        case .goldenSpiral: return L("曲線の終点に主役を置き、周囲の流れを渦に沿わせます。",
                                    "Place the subject at the spiral's eye and let surrounding lines lead toward it.")
        case .fibonacciGrid: return L("小さくなる区画へ視線を導きます。段階的に奥へ続く景色に向きます。",
                                     "Lead the eye through successively smaller areas toward the subject.")
        case .goldenTriangle: return L("対角線と両端から下ろした線で画面を分けます。交点を主役の目安にします。",
                                      "Use the diagonal and its crossing lines to locate the subject.")
        case .diagonals, .diagonal45: return L("画面を斜めに横切る線を使います。道や斜面の方向を強調できます。",
                                                  "A diagonal emphasizes the direction of a road or slope.")
        case .thirdsDiagonals: return L("三分割の交点に主役を置き、斜めの線でそこへ視線を導きます。",
                                       "Position the subject on thirds and use diagonals to lead toward it.")
        case .obliqueThirds: return L("斜めの帯で画面を分けるアプリ独自の補助線です。傾いた輪郭の整理に使います。",
                                      "An app-specific slanted-thirds guide to organize angled outlines.")
        case .dynamicSymmetry: return L("長方形の対角線と逆対角線が交わる点を使います。複数の方向を整理できます。",
                                        "Intersecting diagonals help organize several directions within a rectangle.")
        case .armature: return L("対角線、ひし形、角から中点への線を重ねます。形が多い場面では一部だけを目安に。",
                                 "A network of diagonals and midpoints; use only the lines that help a busy scene.")
        case .rootRectangle: return L("√2比率の切り出し枠とその中の対角線です。明るい範囲に主役を収めます。",
                                     "Compose within a √2 crop, using its diagonals as placement cues.")
        case .triangle: return L("三角の形か、三つの主役を結んで三角形を作ります。上向きは安定、逆向きは緊張感が出ます。",
                                 "Use a triangular shape, or link three subjects into a triangle: upright feels stable, inverted more tense.")
        case .radial: return L("線が一点へ集まる場所を探します。中心を変えると主役を端にも置けます。",
                               "Find lines converging at one point; move the center to position the subject.")
        case .tunnel: return L("アーチのような形で奥の主役を囲みます。手前と奥の距離も伝えられます。",
                               "Surround a distant subject with an arch to show depth.")
        case .frameWithin: return L("窓や門などを手前の枠にします。その中に奥の景色を収めます。",
                                    "Use a window or gate as a foreground frame around a distant scene.")
        case .negativeSpace: return L("主役を小さく置き、周囲の空間を広く残します。余白も写真の一部です。",
                                      "Keep the subject small and let the surrounding empty area contribute.")
        case .lShape: return L("二つの線が直角に曲がる形を探し、視線の行き止まりに主役を置きます。",
                               "Find two lines bending at a right angle and place the subject near their meeting point.")
        case .zShape: return L("視線が折り返しながら奥へ進む線を探します。",
                               "Look for a zigzag that carries the eye deeper into the scene.")
        case .sCurve: return L("ゆるやかな二つの曲がりで、手前から奥へ視線を導きます。",
                               "Two gentle bends guide the eye from foreground to distance.")
        case .cCurve: return L("大きな一つの曲線で主役の周りを包みます。",
                               "A single broad curve wraps around the subject.")
        case .square, .ratio4x5, .ratio9x16, .ratio16x9, .otherRatios:
            return L("明るい部分が切り出し後の目安です。暗い部分は構図に含めず、撮影画像自体は切り抜きません。",
                     "The bright area previews a crop. The camera still saves the full, uncropped photo.")
        case .level: return L("傾きに応じて線が動き、水平に近づくと太くなります。景色の水平を揃える補助です。",
                              "The line responds to tilt and thickens near level, helping keep horizons straight.")
        }
    }

    static func symbol(for kind: CompositionKind) -> String {
        switch kind.section {
        case .classic: return "mountain.2"
        case .golden: return "point.topleft.down.curvedto.point.bottomright.up"
        case .diagonal: return "road.lanes"
        case .shape: return "tree"
        case .ratio: return "building.2"
        case .device: return "camera"
        }
    }
}
