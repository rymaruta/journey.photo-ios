import SwiftUI
import UIKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// SNSに出す前に比率と焼き込まれる情報を確認する画面。
struct SignatureShareCardSheet: View {
    let photoData: Data
    let credit: SignatureShareCardRenderer.Credit
    let shareText: String
    let avatarURL: URL?
    /// 上に置く部品（「投稿 | ストーリー」の切り替え・`SocialShareSheet`・2026-11-12）
    var header: AnyView? = nil
    /// 投稿の完了で出すとき（1.1.83・資料「SNS をもっと SNS に」①・`PostedShareCard`）。nil なら写真の詳細の ⋯ から
    var posted: Posted? = nil

    /// 投稿の完了で出すときの足し。頭に「投稿しました」、下に「ストーリーに載せる」「リンクをコピー」「閉じる」
    struct Posted {
        let photoId: String
        /// 写真の短縮リンク（「リンクをコピー」）
        let link: URL?
        /// ストーリーの札に描く題（`SharedPhotoStoryCard.titleLine`）
        let storyTitle: String
        /// 閉じたとき（そこで共有したか・`PostedCardHabit`）
        var onFinish: ((Bool) -> Void)? = nil
        /// 保存できた写真（雑誌の Vol. の番号を数えるとき、まだ自分の一覧に無ければ足す・`MagazineCard.volume`）
        var photo: Photo? = nil
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ToastSender private var toasts
    /// 自分の写真の一覧（雑誌の Vol. の番号を数える・`MagazineVolume`）
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    /// 「ストーリーに載せる」で開く作る画面（写真の詳細の「送る」と同じ `StoryComposerView(sharing:)`）
    @State private var storySeed: StoryShareSeed?
    @State private var preparingStory = false
    /// この画面で共有したか（カードを共有・ストーリーに載せる・リンクをコピー）。閉じたときに `Posted.onFinish` へ
    @State private var didShare = false
    @State private var ratio: SignatureShareCardRenderer.Ratio = .portrait
    /// カードの型。前に選んだものを次も使う（2026-11-05 owner「ユーザが選べるように」）
    /// 2026-11-05: `@AppStorage` は使わない（Linux の SwiftUI 模型に無く、他の画面も UserDefaults を直に読む）
    private static let styleDefaultsKey = "signatureShare.style"
    @State private var styleRaw = UserDefaults.standard.string(forKey: SignatureShareCardSheet.styleDefaultsKey)
        ?? SignatureShareCardRenderer.Style.band.rawValue
    private var style: SignatureShareCardRenderer.Style {
        ShareCardStyleChoice.style(rawValue: styleRaw)
    }

    /// 撮った日を絵に出すか（「日付」の入切・`ShareCardDateChoice`）。型をまたいで覚える
    @State private var showsDate = ShareCardDateChoice.load()
    /// 雑誌の Vol. の番号（自分の何番目の投稿か）。読み終えるまで雑誌は描かない（番号が後から足されて絵が変わらないように）。
    /// 分からなければ nil のまま（「Vol.」を出さない）
    @State private var volume: Int?
    @State private var volumeLoaded = false
    /// 見本の中身（入切だけを写す。Vol. の番号は付けない）
    private var thumbnailCredit: SignatureShareCardRenderer.Credit {
        ShareCardDateChoice.credit(credit, showsDate: showsDate)
    }
    /// 描くときの中身（入切と Vol. を写したもの）
    private var drawnCredit: SignatureShareCardRenderer.Credit {
        var drawn = ShareCardDateChoice.credit(credit, showsDate: showsDate)
        drawn.volume = volume
        return drawn
    }

    /// 作った画像の置き場所の鍵（比率と型と日付の入切の組）
    private struct CardKey: Hashable {
        let ratio: SignatureShareCardRenderer.Ratio
        let style: SignatureShareCardRenderer.Style
        var showsDate = true
        /// 雑誌の Vol. の番号（雑誌のときだけ・ほかの型は nil にそろえる）
        var volume: Int? = nil
    }
    @State private var output: Data?
    // 同じ共有画面内で比率を戻したときはJPEGの再生成を避ける。
    // 最大 3 比率 × 5 型のみ保持し、画面を閉じると破棄する。
    @State private var renderedByKey: [CardKey: Data] = [:]
    @State private var preparing = true
    @State private var showShare = false
    @State private var retryCount = 0
    @State private var avatarData: Data?
    @State private var avatarFetchAttempted = false
    /// 型の小さな見本（自分の写真で作った 4:5・型の名前ごと）。開いたプレビューができてから、後ろで順に作る
    @State private var thumbnails: [String: UIImage] = [:]

    var body: some View {
        NavigationStack {
            sheetContent
            .viewTypeBoundary()
            .background(Color.black)
            .foregroundStyle(.white)
            .navigationTitle(posted == nil ? ShareCardWording.title : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // 投稿の完了では「閉じる」は下に置く（資料の模型・頭は「投稿しました」の見出し）
                if posted == nil {
                    // 閉じるは左上（2026-11-13 owner 承認・#187・右上は決める操作だけ）
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                }
            }
            .toolbar(posted == nil ? .visible : .hidden, for: .navigationBar)
            .fullScreenCover(item: $storySeed) { seed in
                NavigationStack { StoryComposerView(sharing: seed) }
            }
            .onDisappear { posted?.onFinish?(didShare) }
            .onChange(of: styleRaw) { _, newValue in
                UserDefaults.standard.set(newValue, forKey: Self.styleDefaultsKey)
            }
            .onChange(of: showsDate) { _, newValue in
                ShareCardDateChoice.save(newValue)
                // 日付を描く型の見本は作り直す（2026-11-18 確かめ役: 入切を替えても見本が古いままだった）
                for option in ShareCardStyleChoice.order where ShareCardDateChoice.drawsDate(option) {
                    thumbnails.removeValue(forKey: option.rawValue)
                }
            }
            .task(id: style == .magazine) {
                // 雑誌の Vol. の番号。**雑誌を選んだときだけ**自分の写真の一覧を読む（2026-11-19 まとめ役の判断・
                // 読んだ一覧はアプリを使っている間だけ覚える `MagazineVolume.Memo`）。上限の時間を過ぎたら出さない
                guard style == .magazine, !volumeLoaded else { return }
                guard let read = await LoadOnce.finished({
                    await MagazineVolume.load(photoId: credit.photoId, justPosted: posted?.photo,
                                              owner: auth.userId, photos: environment.photos)
                }) else { return }
                volume = read.value
                volumeLoaded = true
            }
            // 番号を読み終えたことで描き直すのは雑誌のときだけ（ほかの型は描き直さない）
            .task(id: "\(ratio.rawValue)-\(styleRaw)-\(showsDate)-\(retryCount)" + (style == .magazine ? "-\(volumeLoaded)" : "")) {
                let selectedRatio = ratio
                let selectedStyle = style
                // 雑誌は Vol. の番号を読み終えてから描く（読み終えたら task がもう一度来る）
                if selectedStyle == .magazine, !volumeLoaded {
                    preparing = true
                    output = nil
                    return
                }
                // 日付を描かない型では入切で描き直さない（鍵をそろえる）
                let dated = ShareCardDateChoice.drawsDate(selectedStyle) ? showsDate : true
                let key = CardKey(ratio: selectedRatio, style: selectedStyle, showsDate: dated,
                                  volume: selectedStyle == .magazine ? volume : nil)
                if let cached = renderedByKey[key] {
                    output = cached
                    preparing = false
                    return
                }
                preparing = true
                output = nil
                if !avatarFetchAttempted, let avatarURL {
                    // 型や比率を替えて取り消された回は、次の回が読み直す（前は頭文字の丸のままになった）
                    guard let read = await LoadOnce.finished({ await Self.avatar(at: avatarURL) }) else { return }
                    avatarData = read.value
                    avatarFetchAttempted = true
                }
                let result = await SignatureShareCardRenderer.render(photoData, credit: drawnCredit,
                    ratio: selectedRatio, style: selectedStyle, avatarData: avatarData)
                guard !Task.isCancelled else { return }
                if let result { renderedByKey[key] = result }
                output = result
                preparing = false
            }
            .task(id: showsDate) {
                // 見本は 4:5・顔なしで。先に今のプレビューを作らせ（最大 3 秒待つ）、見本は後ろで1つずつ（144×180 に縮めて持つ）
                for _ in 0..<30 where preparing {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                for option in ShareCardStyleChoice.order where thumbnails[option.rawValue] == nil {
                    if Task.isCancelled { return }
                    // 見本は Vol. の番号なしで描く（番号のために一覧を読まない・2026-11-19 まとめ役の判断）
                    guard let data = await SignatureShareCardRenderer.render(photoData, credit: thumbnailCredit,
                                                                             ratio: .portrait, style: option),
                          let image = UIImage(data: data)?.preparingThumbnail(of: ShareCardStyleTile.pixelSize)
                    else { continue }
                    thumbnails[option.rawValue] = image
                }
            }
            .sheet(isPresented: $showShare) {
                if let output {
                    ShareSheet(images: [output], text: shareText)
                        .ignoresSafeArea()
                }
            }
        }
    }

    /// 顔の写真を読む。読めなければ nil（頭文字の丸で描く）
    private static func avatar(at url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 4
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode),
              data.count < 5_000_000, UIImage(data: data) != nil else { return nil }
        return data
    }

    /// 送って読む形にしたときの、見本の高さ。ふだんは残った高さいっぱいなので nil。
    /// アクセシビリティの文字の大きさでは、見出しとボタンだけで画面の高さを超え、見本の高さが 0 になる（2026-12-30）
    static func previewHeight(_ size: DynamicTypeSize) -> CGFloat? { size.isAccessibilitySize ? 320 : nil }

    /// シートの中身。大きい文字では縦に送れる形にする
    private var sheetContent: some View {
        Group {
            if Self.previewHeight(typeSize) == nil {
                column.viewTypeBoundary()
            } else {
                ScrollView { column.viewTypeBoundary() }
            }
        }
    }

    /// 上から: 見出し → 型の並び → 見本 → 共有
    private var column: some View {
        VStack(spacing: 16) {
            if let header { header }
            if posted != nil { postedHeader.viewTypeBoundary() }
            // 型は横に流れる小さな見本の並び（2026-11-14 判断・owner「更にブラッシュアップさせたいな」）。
            // 前は名前だけのチップで、押すまで形が分からなかった。いまは自分の写真で作った各型の 4:5 の見本に名前を添える
            // （インスタのフィルターの並びと同じ形）。押す回数は前と同じ1回。既定は帯のまま
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: JPSpace.xs) {
                        ForEach(ShareCardStyleChoice.order, id: \.rawValue) { option in
                            ShareCardStyleTile(title: ShareCardStyleChoice.title(option),
                                               image: thumbnails[option.rawValue],
                                               selected: style == option) {
                                styleRaw = option.rawValue
                            }
                            .id(option.rawValue)
                            .accessibilityIdentifier("signatureShare.style.\(option.rawValue)")
                        }
                    }
                    .padding(.horizontal)
                }
                // 前に選んだ型が並びの外（後ろの方）にあっても、開いたときに見えるようにする
                .onAppear { reader.scrollTo(style.rawValue, anchor: .center) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ShareCardWording.style)
            .accessibilityIdentifier("signatureShare.style")

            Picker(ShareCardWording.ratio, selection: $ratio) {
                Text("4:5").tag(SignatureShareCardRenderer.Ratio.portrait)
                Text("9:16").tag(SignatureShareCardRenderer.Ratio.story)
                Text("1:1").tag(SignatureShareCardRenderer.Ratio.square)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            // 日付を描く型（写真の色・雑誌）を選んでいるときだけ、日付の入切を1つ（2026-11-18 判断・`ShareCardDateChoice`）
            if ShareCardDateChoice.showsToggle(style: style, credit: credit) {
                JPToggleRow(title: ShareCardDateChoice.label, isOn: $showsDate)
                    .padding(.horizontal)
                    .accessibilityIdentifier("signatureShare.date")
            }

            Group {
                if let output, let image = UIImage(data: output) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(ShareCardWording.preview)
                } else if preparing {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(ShareCardWording.preparing)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                    }
                } else {
                    failedView.viewTypeBoundary()
                }
            }
            .frame(maxWidth: .infinity, minHeight: Self.previewHeight(typeSize) ?? 0,
                   maxHeight: Self.previewHeight(typeSize) ?? .infinity)
            .padding(.horizontal)
            .accessibilityIdentifier("signatureShare.preview")

            Button {
                showShare = true
                didShare = true
            } label: {
                Text(ShareCardWording.share)
                    .frame(maxWidth: .infinity)
            }
            .webPrimaryButton()
            .disabled(output == nil || preparing)
            .accessibilityIdentifier("signatureShare.share")
            .padding(.horizontal)
            .padding(.bottom, posted == nil ? 16 : 0)
            if let posted { postedActions(posted).viewTypeBoundary() }
        }
    }

    /// 作れなかったとき。ほかの画面の失敗と同じ形（`ErrorBanner`）。低い画面や大きな文字で見本の場所に入らなければ送って読める
    var failedView: some View {
        let banner = ErrorBanner(title: ShareCardWording.failed, message: ShareCardWording.failedHint,
                                 retryIdentifier: "signatureShare.retry") {
            // 作れなかった組は `renderedByKey` に入っていないので、数を上げるだけで作り直す
            retryCount += 1
        }
        return ViewThatFits(in: .vertical) {
            banner
            ScrollView { banner }
        }
    }
}

// MARK: - 投稿の完了（1.1.83・資料「SNS をもっと SNS に」①・2026-11-12）

extension SignatureShareCardSheet {

    /// 頭: 真鍮の眉「投稿しました」（黒地の上の合図）と明朝の一行「カードにして、ほかの SNS にも」
    var postedHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow: PostedShareCardText.eyebrow)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            Text(PostedShareCardText.title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.top, 20)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("postedCard.header")
    }

    /// 下: 「ストーリーに載せる」「リンクをコピー」（線の副ボタン 44 を2つ並べる）と「閉じる」（文字のボタン）。
    /// 確かめは出さない（閉じれば何も起きない・CLAUDE.md「聞くのは最小に」）。
    /// 2026-11-14: 大きい文字で2つが横に収まらなければ縦に積む（板 06「大きい文字」・字を「…」で切らない）。
    /// 縦に積んでも1行に収まらない大きさ（AX5 の「ストーリーに載せる」・Mac run 1273 の 120e2）は字を少し縮める
    func postedActions(_ posted: Posted) -> some View {
        VStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { postedShareButtons(posted) }
                VStack(spacing: 8) { postedShareButtons(posted) }
            }
            Button(L("閉じる", "Close")) { dismiss() }
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text2)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
                .buttonStyle(.plain)
                .accessibilityIdentifier("postedCard.close")
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    /// 「ストーリーに載せる」と「リンクをコピー」。ストーリーの絵を作っている間は、字の代わりに回る印を出す
    /// （押した手ごたえ・二度押しを受けない・板 06「送っている間は印を出す」）
    @ViewBuilder
    func postedShareButtons(_ posted: Posted) -> some View {
        Button { Task { await prepareStory(posted) } } label: {
            ZStack {
                Text(SendSheetLayout.storyLabel)
                    .opacity(preparingStory ? 0 : 1)
                if preparingStory {
                    ProgressView()
                        .tint(WebTheme.text)
                        .accessibilityHidden(true)
                }
            }
            .minimumScaleFactor(0.7)
            .jpOutlineButton(fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(preparingStory)
        .accessibilityLabel(SendSheetLayout.storyLabel)
        .accessibilityValue(preparingStory ? L("準備しています", "Preparing") : "")
        .accessibilityIdentifier("postedCard.story")
        if let link = posted.link {
            Button {
                UIPasteboard.general.string = link.absoluteString
                didShare = true
                toasts.show(L("リンクをコピーしました", "Link copied"))
            } label: {
                Text(L("リンクをコピー", "Copy link"))
                    .minimumScaleFactor(0.7)
                    .jpOutlineButton(fullWidth: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("postedCard.copyLink")
        }
    }

    /// 写真を札にしたストーリーの絵を作り、作る画面を開く（写真の詳細の `prepareStory` と同じ絵・`SharedPhotoStoryCard`）。
    /// 写真は投稿に使った絵（手元にある）なので読み直さない。顔はカードのために読んだものを使う
    func prepareStory(_ posted: Posted) async {
        guard !preparingStory else { return }
        preparingStory = true
        defer { preparingStory = false }
        let raw = photoData
        let face = avatarData
        let handle = SharedPhotoStoryCard.handleLine(username: credit.username, displayName: credit.name)
        let title = posted.storyTitle
        let card = await Task.detached(priority: .userInitiated) {
            SharedPhotoStoryCard.render(photo: raw, avatar: face, handle: handle, title: title)
        }.value
        guard let card else {
            toasts.show(L("ストーリーの絵を作れませんでした", "Couldn't make the story image"), kind: .failure)
            return
        }
        didShare = true
        storySeed = StoryShareSeed(photoId: posted.photoId, cardData: card)
    }
}

/// 投稿の完了のカードの言葉（試験で見る）
enum PostedShareCardText {
    static var eyebrow: String { L("投稿しました", "Posted") }
    static var title: String { L("カードにして SNS に載せる", "Make a card for social apps") }
}

/// 共有のカードの呼び名（試験で見る）。2026-12-21 判断: 同じ物が「SNS共有画像」「共有画像」「この画像」「カード」と
/// 呼び分けられていたので「カード」にそろえた。入口と題は「SNS に載せる」、主ボタンは「カードを共有」
enum ShareCardWording {
    static var title: String { L("SNS に載せる", "Share to social apps") }
    static var share: String { L("カードを共有", "Share card") }
    static var preparing: String { L("カードを作っています…", "Making your card…") }
    static var failed: String { L("カードを作れませんでした", "Couldn\u{2019}t make the card") }
    static var failedHint: String { L("別の比率を選ぶか、もう一度お試しください", "Choose another ratio or try again") }
    static var preview: String { L("カードの見本", "Card preview") }
    static var style: String { L("カードの型", "Card style") }
    static var ratio: String { L("カードの比率", "Card ratio") }
}

/// 共有画像の型の並びと名前（試験で見る）。名前は短く（1語）。
/// 2026-12-29: 13 から 5 に減らした（owner 承認。消したのはフェード・表紙・展示札・切符・シネマ・額装・縦書き・暦）
enum ShareCardStyleChoice {
    static let order: [SignatureShareCardRenderer.Style] = [.band, .printed, .photoColor, .film, .magazine]

    /// 前に選んだ型。無くした型（"fade" など）や知らない値を覚えていれば、既定の帯
    static func style(rawValue: String) -> SignatureShareCardRenderer.Style {
        SignatureShareCardRenderer.Style(rawValue: rawValue) ?? .band
    }

    static func title(_ style: SignatureShareCardRenderer.Style) -> String {
        switch style {
        case .band: return L("帯", "Band")
        case .printed: return L("プリント", "Print")
        case .photoColor: return L("写真の色", "Photo color")
        case .film: return L("フィルム", "Film")
        case .magazine: return L("雑誌", "Magazine")
        }
    }
}

/// 共有画像の「日付」の入切（2026-11-18 判断・まとめ役）。
///
/// 写真の詳細はわざと撮影日を出していない（`PhotoDetailView` の撮影情報）。日付を描く型では、撮った日が外に出る。そこで:
/// - **既定は出す**（設定を入口にしない）
/// - **日付を描く型を選んでいて、撮った日のある写真のときだけ**、プレビューの近くに入切を1つ出す（押す回数1・
///   ストーリーの `TravelStory.DateLevel` と同じ考え方）
/// - 入切は型をまたいで端末に覚える（後から足す日付を描く型も `drawsDate` に足せば同じ入切を使う）
enum ShareCardDateChoice {
    static let defaultsKey = "signatureShare.showsDate"

    /// 日付を描く型
    static func drawsDate(_ style: SignatureShareCardRenderer.Style) -> Bool {
        style == .photoColor || style == .magazine
    }

    /// 入切を出すか（日付を描く型で、撮った日のある写真）
    static func showsToggle(style: SignatureShareCardRenderer.Style, credit: SignatureShareCardRenderer.Credit) -> Bool {
        drawsDate(style) && credit.takenDay != nil
    }

    /// 覚えた入切（初めては出す）
    static func load(defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: defaultsKey) == nil ? true : defaults.bool(forKey: defaultsKey)
    }

    static func save(_ showsDate: Bool, defaults: UserDefaults = .standard) {
        defaults.set(showsDate, forKey: defaultsKey)
    }

    /// 描くときに渡す中身（入切を写す）
    static func credit(_ credit: SignatureShareCardRenderer.Credit, showsDate: Bool) -> SignatureShareCardRenderer.Credit {
        var copy = credit
        copy.showsDate = showsDate
        return copy
    }

    static var label: String { L("日付", "Date") }
}

/// 共有画像の型の小さな見本（2026-11-14 判断）。自分の写真で作った 4:5 の見本と名前。
/// 選んだものは真鍮の輪とチェックと太字（色だけに頼らない・owner の好み「選んでいるものは真鍮」）。押せる所は 44 以上
struct ShareCardStyleTile: View {
    let title: String
    let image: UIImage?
    let selected: Bool
    let action: () -> Void

    /// 見本の大きさ（4:5）
    static let size = CGSize(width: 48, height: 60)
    /// 見本の画像を縮めて持つ画素の大きさ（3 倍の画面でも粗くならない）
    static let pixelSize = CGSize(width: 144, height: 180)

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6).fill(WebTheme.card)
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .frame(width: Self.size.width, height: Self.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(selected ? WebTheme.accent : WebTheme.hairline, lineWidth: selected ? 2 : 1)
                )
                .padding(3)
                HStack(spacing: 2) {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(JPFont.caption.weight(selected ? .semibold : .regular))
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(selected ? WebTheme.accent : WebTheme.text2)
            }
            .frame(minWidth: 60, minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

extension SignatureShareCardSheet {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SignatureShareCardSheet
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("sheetContent", D.type { (v: V) in v.sheetContent }),
            ("column", D.type { (v: V) in v.column }),
            ("failedView", D.type { (v: V) in v.failedView }),
            ("postedHeader", D.type { (v: V) in v.postedHeader }),
            ("postedActions", D.type { (v: V, a: Posted) in v.postedActions(a) }),
            ("postedShareButtons", D.type { (v: V, a: Posted) in v.postedShareButtons(a) }),
        ]
    }
}
