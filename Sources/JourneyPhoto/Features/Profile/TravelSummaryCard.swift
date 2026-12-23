import SwiftUI

/// マイページと人のページの「旅の記録」の札（2026-12-02 owner「マイページは確かにこのかんじいいね！」・札 #794・
/// 案の頁「1 アプリのマイページ」の案 A https://claude.ai/artifact/9W7Djk86PyxtPCuduP3vay）。
///
/// 以前は見出しの下に、旅の記録の節（眉ラベル・距離 28pt・国の並び・畳んだ線）と「行った県」の札（行 64）が
/// 縦に続き、写真の格子が最初の画面のいちばん下にしか出なかった。いまは**高さ 64 の札1枚**にまとめる:
///
/// - 黒い札（surface-1・角 14・白 8% の縁）に、旅した距離・国と地域・行った県の3つの列と右端の ›
/// - 数字は SF の等幅数字 20 の白（`JPFont.statNumber`・数の段と同じ）、単位（km・/ 47）と名前は text-3
/// - 列の幅は模型どおり 1.3 : 1 : 1（距離がいちばん長い）。大きな文字の設定では3つを縦に積む
///
/// 押した行き先（2026-12-02 判断・確かめ役の指摘で仕切りを足した）:
/// - **仕切りの線（白 8%）の左（距離と国と地域）を押すと旅の記録の画面**（`TravelRecordScreen`・今までの距離と国の節と、
///   写真をつないだ線）
/// - **仕切りの右（行った県と右端の ›）を押すと行った県の画面**（`VisitedMapScreen`）。今まで札1枚で行けた所へ、同じ1回で
///   行ける。› は右端の1つだけ（案 A の模型と板）。› はすぐ左の行った県と同じ当たりの中にある。
///   旅の記録の画面の中にも「行った県」の札を置く（列の押し分けに気づかなくても行ける）
/// - 読み上げは札1つで3つの値をまとめて読み、ダブルタップで旅の記録の画面、操作の一覧の「行った県を開く」で行った県
/// - 行った県の数は、写真で分かった県を読み終えるまで骨組みにする（「0 / 47」から数が跳ねない）
///
/// 行った県の列は**自分のページだけ**（端末の記録と自分の写真から作る本人の記録・`VisitedMapEntryCard` と同じ）。
/// 人のページは距離と国の2列で、0 のときは札ごと出さない（灰色の空き地を置かない・板 UserProfile F33）
struct TravelSummaryCard: View {

    /// nil は読み込み中（同じ形の骨組みを出し、読み終わっても札の高さが動かない）
    let summary: ProfileTravelRecord.Summary?
    /// 写真が読めなかった（距離と国は「—」。押した先の画面は失敗の状態と「もう一度」）
    var failed = false
    /// 自分のページか（行った県の列と、0 のときの文はこちらだけ）
    let isMine: Bool
    /// 行った県の記録の持ち主（自分のページだけ使う）
    var userId: String?
    /// 読み直し（旅の記録の画面の「もう一度」）。読み直している間は `retrying`
    var retrying = false
    var retry: (() -> Void)?
    /// 自分の写真（旅の記録の画面の「2026年の旅」を作る）と、公開一覧。人のページでは渡さない
    var myPhotos: [Photo] = []
    var publicPhotos: [Photo] = []

    @ObservedObject private var photoPrefectures = VisitedPhotoPrefectures.shared
    @EnvironmentObject private var environment: AppEnvironment
    @State private var stored: VisitedPrefectures
    @State private var opened: TravelSummaryCardModel.Destination?
    /// 写真で分かった県を読みに行き終えたか（読めなかった回も終わり。終わるまで行った県の列は骨組み）
    @State private var photoCheckDone = false
    @Environment(\.dynamicTypeSize) private var typeSize

    init(summary: ProfileTravelRecord.Summary?, failed: Bool = false, isMine: Bool, userId: String? = nil,
         retrying: Bool = false, retry: (() -> Void)? = nil, myPhotos: [Photo] = [], publicPhotos: [Photo] = []) {
        self.summary = summary
        self.failed = failed
        self.isMine = isMine
        self.userId = userId
        self.retrying = retrying
        self.retry = retry
        self.myPhotos = myPhotos
        self.publicPhotos = publicPhotos
        // 端末の記録は開いた時点で読む（0 から数に跳ねない）。人が替わったら `.task(id:)` で読み直す
        _stored = State(initialValue: isMine ? VisitedMapEntryCard.load(for: userId) : VisitedPrefectures())
    }

    private var input: TravelSummaryCardModel.Input? {
        let count = VisitedMapEntryCard.shown(stored: stored, photoPrefectures: photoPrefectures.prefectures(for: userId)).visitedCount
        let figure = TravelSummaryCardModel.prefectureFigure(isMine: isMine, count: count,
                                                             read: photoPrefectures.hasRead(for: userId),
                                                             checkDone: photoCheckDone)
        return TravelSummaryCardModel.input(summary: summary, failed: failed, prefectures: figure)
    }

    var body: some View {
        let content = TravelSummaryCardModel.content(input, isMine: isMine)
        let stacked = TravelSummaryCardModel.stacks(isAccessibilitySize: typeSize.isAccessibilitySize)
        inner(content, stacked: stacked)
            .padding(.leading, JPSpace.m)
            .padding(.vertical, stacked ? JPSpace.s : 0)
            .frame(maxWidth: .infinity, minHeight: TravelSummaryCardModel.height, alignment: .leading)
            // 札の地と縁は、札を押すボタンの見た目（押している間は少し明るく）。中の字は押しを下へ通す
            .background {
                Button { open(.record) } label: { Color.clear }
                    .buttonStyle(TravelSummaryCardStyle())
                    .disabled(content == .loading)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ProfileV2.gutter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TravelSummaryCardModel.accessibilityLabel(content))
            .accessibilityHint(content == .loading ? "" : TravelSummaryCardModel.accessibilityHint(isMine: isMine))
            .accessibilityAddTraits(content == .loading ? [] : .isButton)
            .accessibilityAction { if content != .loading { open(.record) } }
            .modifier(VisitedMapAction(shows: TravelSummaryCardModel.opensVisitedMap(isMine: isMine) && content != .loading) {
                open(.visitedMap)
            })
            .accessibilityIdentifier("profile.travelSummary")
            .navigationDestination(item: $opened) { destination in
                switch destination {
                case .record:
                    TravelRecordScreen(summary: summary, failed: failed, isMine: isMine, retrying: retrying, retry: retry,
                                       myPhotos: myPhotos, publicPhotos: publicPhotos)
                case .visitedMap:
                    VisitedMapScreen()
                }
            }
            .task(id: userId) {
                guard isMine else { return }
                stored = VisitedMapEntryCard.load(for: userId)
                // 写真で分かった県は、スタンプ帳を読んだときに出る（`VisitedPhotoPrefectures`）。この起動でまだ読んでいなければ
                // ここで読む（前のマイページの「行った県」の札と同じ。読まないと、札の数が行った県の画面より少なく出る・Mac run 2063）
                await StampBookModel.shared.loadIfNeeded(userId: userId, environment: environment)
                // UI テストのときだけ（`-JPPreviewNoTravel`・Release では必ず false）: 旅の記録が0の人は写真の県も0県として
                // 読み終えた形にする。見本の利用者は鍵が無くスタンプ帳を読めず「—」になり、0 の姿を撮れない（Mac run 2101）
                if PreviewSession.forcesNoTravel { VisitedPhotoPrefectures.shared.update([], for: userId) }
                // 読めなかった回も、ここで骨組みをやめて「—」にする（ずっと骨組みのままにしない。端末の記録だけの数は出さない）
                photoCheckDone = true
            }
            // 行った県の画面で記録を変えて戻ったとき、数を新しくする
            .onAppear { if isMine { stored = VisitedMapEntryCard.load(for: userId) } }
    }

    private func open(_ destination: TravelSummaryCardModel.Destination) {
        opened = destination
    }

    @ViewBuilder
    private func inner(_ content: TravelSummaryCardModel.Content, stacked: Bool) -> some View {
        switch content {
        case .loading:
            loading
        case .zero:
            zero
        case .figures(let columns):
            figures(columns, stacked: stacked)
        }
    }

    // MARK: - 数の列

    /// 距離と国と地域（仕切りの左）と、行った県（仕切りの右・自分のページだけ）
    @ViewBuilder
    private func figures(_ columns: [TravelSummaryCardModel.Column], stacked: Bool) -> some View {
        let left = columns.filter { TravelSummaryCardModel.destination(of: $0.id) == .record }
        let right = columns.first { TravelSummaryCardModel.destination(of: $0.id) == .visitedMap }
        if stacked {
            // 大きな文字: 縦に積む。仕切りは横の線、行った県は下の段（押せる高さ 44）
            VStack(alignment: .leading, spacing: JPSpace.s) {
                HStack(spacing: JPSpace.s) {
                    VStack(alignment: .leading, spacing: JPSpace.s) {
                        ForEach(left, id: \.id) { ColumnView(column: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if TravelSummaryCardModel.leftShowsChevron(hasPrefectures: right != nil) { chevron }
                }
                .padding(.trailing, TravelSummaryCardModel.trailingPadding)
                .allowsHitTesting(false)
                if let right {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                        .allowsHitTesting(false)
                    visitedMapButton {
                        HStack(spacing: JPSpace.s) {
                            ColumnView(column: right).frame(maxWidth: .infinity, alignment: .leading)
                            chevron
                        }
                        .padding(.trailing, TravelSummaryCardModel.trailingPadding)
                        .frame(minHeight: WebTheme.minTapTarget)
                    }
                }
            }
        } else if let right {
            TravelSummaryColumns(weights: [TravelSummaryCardModel.weight(of: .distance) + TravelSummaryCardModel.weight(of: .countries),
                                           TravelSummaryCardModel.weight(of: .prefectures)]) {
                leftSide(left, chevron: TravelSummaryCardModel.leftShowsChevron(hasPrefectures: true))
                visitedMapButton {
                    HStack(spacing: 0) {
                        // 仕切り（白 8%・札の高さの半分）。押す所が分かれていることを形で見せる
                        Rectangle().fill(WebTheme.hairline)
                            .frame(width: JPStroke.hairline, height: TravelSummaryCardModel.dividerHeight)
                        ColumnView(column: right)
                            .padding(.leading, TravelSummaryCardModel.dividerGap)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        chevron
                    }
                    .padding(.trailing, TravelSummaryCardModel.trailingPadding)
                    .frame(minHeight: TravelSummaryCardModel.height)
                }
            }
        } else {
            leftSide(left, chevron: TravelSummaryCardModel.leftShowsChevron(hasPrefectures: false))
        }
    }

    /// 仕切りの左（距離と国と地域）。押しは下の札（旅の記録の画面）へ通す。
    /// › は札の右端の1つだけ（案 A の模型と板・2026-12-02 確かめ役）。行った県の列が無い人のページだけ、ここが右端
    private func leftSide(_ columns: [TravelSummaryCardModel.Column], chevron showsChevron: Bool) -> some View {
        HStack(spacing: 0) {
            TravelSummaryColumns(weights: columns.map { TravelSummaryCardModel.weight(of: $0.id) }) {
                ForEach(columns, id: \.id) { column in
                    ColumnView(column: column).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if showsChevron { chevron }
        }
        .padding(.trailing, TravelSummaryCardModel.trailingPadding)
        .allowsHitTesting(false)
    }

    /// 行った県の画面へ行くボタン（仕切りから札の右の端まで）
    private func visitedMapButton<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        Button { open(.visitedMap) } label: {
            label().contentShape(Rectangle())
        }
        .buttonStyle(TravelSummaryColumnStyle())
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WebTheme.text3)
            .frame(width: TravelSummaryCardModel.chevronWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: - 0 のとき・読み込み中

    /// 3つとも 0（まだ旅の記録が無い）。数の 0 を3つ並べず、どうすれば埋まるかを書く（自分のページだけ）
    private var zero: some View {
        HStack(spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(TravelSummaryCardModel.zeroTitle)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                Text(TravelSummaryCardModel.zeroMessage)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, JPSpace.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            chevron
        }
        .padding(.trailing, TravelSummaryCardModel.trailingPadding)
        .allowsHitTesting(false)
    }

    /// 読み込み中の骨組み（数の列と同じ形・灰は骨組みの `surface4`。0.3 秒より早く出たら見えない程度の灰）
    private var loading: some View {
        HStack(spacing: 0) {
            TravelSummaryColumns(weights: [1.3, 1, 1]) {
                ForEach([CGFloat(72), 28, 52], id: \.self) { width in
                    VStack(alignment: .leading, spacing: 6) {
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: width, height: 18)
                        RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 56, height: 10)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Color.clear.frame(width: TravelSummaryCardModel.chevronWidth, height: 1)
        }
        .padding(.trailing, TravelSummaryCardModel.trailingPadding)
        .allowsHitTesting(false)
    }
}

/// 列の中身（数字＋単位、その下に名前）
private struct ColumnView: View {
    let column: TravelSummaryCardModel.Column

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(column.pending ? "00" : column.value)
                    .font(JPFont.statNumber)
                    .foregroundStyle(WebTheme.foreground)
                    // 読み終えるまでは、数字と同じ大きさの骨組み（後から幅と高さが動かない）
                    .opacity(column.pending ? 0 : 1)
                    .overlay {
                        if column.pending {
                            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4)
                        }
                    }
                if let unit = column.unit {
                    Text(unit)
                        .font(JPFont.mono(JPTypeScale.caption, relativeTo: .caption))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .lineLimit(1)
            // 6 桁の距離（123,456 km）でも1行に保つ。等幅の数字は折り返さない（板 03）
            .minimumScaleFactor(TravelSummaryCardModel.figureMinimumScale)
            // 名前は縮めない（12pt を割らない）。入らなければ2行に折り返す
            Text(column.label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 列を決まった比で横に割る（模型の flex 1.3 : 1 : 1）。幅の割り方は `TravelSummaryCardModel.widths`
private struct TravelSummaryColumns: Layout {
    let weights: [CGFloat]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 300
        let widths = TravelSummaryCardModel.widths(total: width, weights: weights)
        var height: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let w = index < widths.count ? widths[index] : 0
            height = max(height, subview.sizeThatFits(ProposedViewSize(width: w, height: nil)).height)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = TravelSummaryCardModel.widths(total: bounds.width, weights: weights)
        var x = bounds.minX
        for (index, subview) in subviews.enumerated() {
            let w = index < widths.count ? widths[index] : 0
            let size = subview.sizeThatFits(ProposedViewSize(width: w, height: nil))
            // 縦は札の真ん中にそろえる
            subview.place(at: CGPoint(x: x, y: bounds.minY + (bounds.height - size.height) / 2),
                          proposal: ProposedViewSize(width: w, height: size.height))
            x += w
        }
    }
}

/// 札の地と縁。押している間は地を一段明るく（押したことがすぐ分かる）
private struct TravelSummaryCardStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RoundedRectangle(cornerRadius: JPRadius.m)
            .fill(configuration.isPressed ? WebTheme.surface3 : WebTheme.card)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }
}

/// 行った県の列。押している間は字を薄く（札の地とは別に、どこを押したか分かる）
private struct TravelSummaryColumnStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// 読み上げの操作の一覧に「行った県を開く」を足す（自分のページだけ）
private struct VisitedMapAction: ViewModifier {
    let shows: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if shows {
            content.accessibilityAction(named: TravelSummaryCardModel.visitedMapActionName, action)
        } else {
            content
        }
    }
}

/// 旅の記録の画面（札を押した先）。今まで見出しの下にあった旅の記録の節（距離・国と地域・写真をつないだ線と、
/// 押すと出る数え方の説明）を、そのまま1画面に置く。自分のページは下に「行った県」の札（行った県の画面の入口）。
/// 記録がまだ無いときは空の状態（何が無いか → どうすれば埋まるか → 押せる一手）。写真が読めなかったときは
/// 失敗の状態（何が起きたか → どうすればよいか → その場で「もう一度」）。「まだありません」と言わない
struct TravelRecordScreen: View {

    let summary: ProfileTravelRecord.Summary?
    var failed = false
    let isMine: Bool
    var retrying = false
    var retry: (() -> Void)?
    var myPhotos: [Photo] = []
    var publicPhotos: [Photo] = []

    /// その年のふり返り（写真が変わったときだけ数える）
    @State private var recap: YearRecap.Summary?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.xl) {
                switch TravelSummaryCardModel.screenState(summary: summary, failed: failed) {
                case .failed:
                    ErrorBanner(title: TravelRecordScreenText.failedTitle, message: ErrorBanner.defaultMessage,
                                isBusy: retrying, retry: retry)
                case .loading:
                    JPLoadingState(kind: .rows)
                        .padding(.horizontal, ProfileV2.gutter)
                case .empty:
                    EmptyState(icon: "map",
                               title: TravelSummaryCardModel.zeroTitle,
                               message: TravelRecordScreenText.emptyMessage(isMine: isMine),
                               actionTitle: TravelRecordScreenText.emptyActionTitle(isMine: isMine),
                               actionIdentifier: "travelRecord.post",
                               action: isMine ? { TabRouter.shared.openPost(.photo) } : nil)
                case .record(let shown):
                    TravelRecordSection(summary: shown, isMine: isMine)
                }
                if isMine {
                    if let recap { YearRecapEntryCard(summary: recap, publicPhotos: publicPhotos) }
                    VisitedMapEntryCard()
                }
            }
            .padding(.vertical, JPSpace.m)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .webScreen()
        .navigationTitle(TravelRecordScreenText.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: myPhotos) {
            guard isMine, let today = HomeTopCard.today(Date(), in: .current) else { return }
            recap = YearRecap.latest(today: today, myPhotos: myPhotos, timeZone: .current)
        }
    }
}

/// 旅の記録の画面の言葉（画面を持たない・試験で見張る）
enum TravelRecordScreenText {
    static var title: String { L("旅の記録", "Travel log") }
    /// 距離の数字の下の1行（押さなくても数え方が分かる・2026-12-02 確かめ役）
    static var distanceCaption: String { L("撮影地を直線で結んだ合計", "Straight lines between photo locations") }
    /// 国の数の名前（札と同じ言い方）
    static var countriesLabel: String { L("国と地域", "Countries") }
    static var failedTitle: String { L("旅の記録を読み込めませんでした", "Couldn't load the travel log") }

    static func emptyMessage(isMine: Bool) -> String {
        isMine
            ? L("撮影地のある写真を投稿すると、旅した距離と国と地域がここに出ます",
                "Post photos with a location to see your distance and countries here.")
            : L("撮影地のある写真が増えると、旅した距離と国と地域がここに出ます",
                "Distance and countries appear here as photos with a location are posted.")
    }

    /// 空のときの一手。人のページには出さない（その人の代わりに投稿はできない）
    static func emptyActionTitle(isMine: Bool) -> String? {
        isMine ? MyPageEmpty.postTitle : nil
    }
}

/// 旅の記録の札の値（画面を持たない計算・Linux の `swift test` で見張る）
enum TravelSummaryCardModel {

    /// 札の高さ（模型の 64・`JPHeight.tallRow`）。大きな文字では伸びる
    static let height: CGFloat = JPHeight.tallRow
    /// 札の右の内側（模型 10）と › の箱の幅（模型の 18 の印）
    static let trailingPadding: CGFloat = 10
    static let chevronWidth: CGFloat = 18
    /// 数字を1行に保つために縮めてよい下限（名前は縮めない・12pt を割らない）
    static let figureMinimumScale: CGFloat = 0.7
    /// 行った県の前の仕切りの高さ（札 64 の半分）と、仕切りから数字までの間
    static let dividerHeight: CGFloat = 32
    static let dividerGap: CGFloat = 12

    /// 押した行き先
    enum Destination: Hashable {
        /// 旅の記録の画面（札の全体）
        case record
        /// 行った県の画面（行った県の列）
        case visitedMap
    }

    enum ColumnID: String, Hashable {
        case distance, countries, prefectures
    }

    /// 1つの列（数字・単位・名前）
    struct Column: Equatable {
        let id: ColumnID
        let value: String
        let unit: String?
        let label: String
        /// まだ読み終えていない（数字の所を骨組みにする）
        var pending = false
    }

    /// 行った県の列に出すもの
    enum Prefectures: Equatable {
        /// 列を出さない（人のページ）
        case hidden
        /// 写真で分かった県をまだ読み終えていない（骨組み）
        case pending
        /// 写真で分かった県を読めなかった（スタンプ帳の失敗・圏外）。端末の記録だけの数を出さず「—」（距離と国と同じ）
        case unknown
        case count(Int)
    }

    /// 行った県の列。人のページは出さない。自分のページは、写真で分かった県を読み終えるまで骨組み、
    /// 読みに行き終えても読めていなければ「—」
    /// - Parameters:
    ///   - read: 写真で分かった県をこの人の分で読み終えた
    ///   - checkDone: 読みに行き終えた（読めなかった回も含む）
    static func prefectureFigure(isMine: Bool, count: Int, read: Bool, checkDone: Bool) -> Prefectures {
        guard isMine else { return .hidden }
        if read { return .count(count) }
        return checkDone ? .unknown : .pending
    }

    /// 仕切りの左に › を置くか。行った県の列がある（自分のページ）ときは右端の1つだけなので置かない
    static func leftShowsChevron(hasPrefectures: Bool) -> Bool { !hasPrefectures }

    /// 札に渡す数
    struct Input: Equatable {
        /// 写真から数えた距離（km）。nil は写真が読めなかった（「—」）
        var kilometers: Double?
        /// 国と地域の数。nil は写真が読めなかった（「—」）
        var countries: Int?
        var prefectures: Prefectures

        init(kilometers: Double?, countries: Int?, prefectures: Prefectures) {
            self.kilometers = kilometers
            self.countries = countries
            self.prefectures = prefectures
        }

        /// - Parameter summary: nil は写真が読めなかった
        init(summary: ProfileTravelRecord.Summary?, prefectures: Prefectures) {
            self.init(kilometers: summary?.kilometers, countries: summary?.countries.count, prefectures: prefectures)
        }
    }

    /// 札に渡す数。読み込み中（数がまだ無く、失敗でもない）なら nil。
    /// 🔴 **読めなかった回は数を使わない**（前の回の数が残っていても「—」。0 や古い数を事実のように出さない）
    static func input(summary: ProfileTravelRecord.Summary?, failed: Bool, prefectures: Prefectures) -> Input? {
        guard summary != nil || failed else { return nil }
        return Input(summary: failed ? nil : summary, prefectures: prefectures)
    }

    /// 旅の記録の画面に出すもの
    enum ScreenState: Equatable {
        case failed
        case loading
        case empty
        case record(ProfileTravelRecord.Summary)
    }

    /// 🔴 読めなかった回は失敗の状態（「まだありません」と言わない）
    static func screenState(summary: ProfileTravelRecord.Summary?, failed: Bool) -> ScreenState {
        if failed { return .failed }
        guard let summary else { return .loading }
        return summary.isEmpty ? .empty : .record(summary)
    }

    enum Content: Equatable {
        /// 読み込み中（骨組み）
        case loading
        /// 3つとも 0（自分のページ・どうすれば埋まるかを書く）
        case zero
        case figures([Column])
    }

    /// 札に出すもの。`input` が nil なら読み込み中。
    /// **0 の文は自分のページで、3つとも 0（読めた上で）のときだけ**。1つでも数があれば、0 もそのまま数で並べる
    /// （列の数と並びを変えない）。人のページは 0 なら呼ぶ側が札ごと出さない
    static func content(_ input: Input?, isMine: Bool) -> Content {
        guard let input else { return .loading }
        // 距離は整数の km で出す（0.4 km は「0」）。読めなかった数（nil）は 0 と数えない
        // 行った県を読み終える前（骨組み）は、0 と決めない
        if isMine, let kilometers = input.kilometers, kilometers < 0.5, input.countries == 0 {
            switch input.prefectures {
            case .count(0): return .zero
            // 距離と国が 0 で行った県を読んでいる間は、札全体を骨組みにする。数の 0 を並べてから「まだ旅の記録が
            // ありません」へ切り替えない（読み終えたら1回で替わる・2026-12-02 確かめ役）
            case .pending: return .loading
            default: break
            }
        }
        return .figures(columns(input))
    }

    /// 列（距離・国と地域・行った県の順）
    static func columns(_ input: Input) -> [Column] {
        var columns = [
            Column(id: .distance, value: input.kilometers.map(TravelDistance.formatted) ?? unknown,
                   unit: "km", label: L("旅した距離", "Distance")),
            Column(id: .countries, value: input.countries.map { "\($0)" } ?? unknown,
                   unit: nil, label: L("国と地域", "Countries")),
        ]
        // 英語は狭い列に入る短い語（行った県の画面の題は "Prefectures visited"）
        let label = L("行った県", "Prefectures")
        let unit = "/ \(VisitedPrefectures.total)"
        switch input.prefectures {
        case .hidden:
            break
        case .pending:
            columns.append(Column(id: .prefectures, value: unknown, unit: unit, label: label, pending: true))
        case .unknown:
            columns.append(Column(id: .prefectures, value: unknown, unit: unit, label: label))
        case .count(let count):
            columns.append(Column(id: .prefectures, value: "\(count)", unit: unit, label: label))
        }
        return columns
    }

    /// 読めなかった数
    static let unknown = "—"

    /// 列の幅の比（模型の flex 1.3 : 1 : 1）
    static func weight(of id: ColumnID) -> CGFloat {
        id == .distance ? 1.3 : 1
    }

    /// 幅を比で割る（端数は最後の列に寄せず、そのまま小数で持つ）
    static func widths(total: CGFloat, weights: [CGFloat]) -> [CGFloat] {
        let sum = weights.reduce(0, +)
        guard sum > 0, total > 0 else { return weights.map { _ in 0 } }
        return weights.map { total * $0 / sum }
    }

    /// 大きな文字の設定（アクセシビリティの大きさ）では3つを縦に積む
    static func stacks(isAccessibilitySize: Bool) -> Bool { isAccessibilitySize }

    // MARK: - 言葉

    static var zeroTitle: String { L("まだ旅の記録がありません", "No travel log yet") }
    static var zeroMessage: String {
        L("撮影地のある写真を投稿すると、ここに旅した距離が出ます",
          "Post photos with a location to see how far you've traveled.")
    }

    /// 読み上げ（3つの値をまとめて読む）。例「旅の記録、旅した距離 32,149 キロメートル、国と地域 4、行った県 35 / 47」
    static func accessibilityLabel(_ content: Content) -> String {
        let head = TravelRecordScreenText.title
        switch content {
        case .loading:
            return L("\(head)、読み込み中", "\(head), loading")
        case .zero:
            return L("\(head)、\(zeroTitle)。\(zeroMessage)", "\(head). \(zeroTitle). \(zeroMessage)")
        case .figures(let columns):
            let parts = columns.map(spoken)
            return L("\(head)、\(parts.joined(separator: "、"))", "\(head), \(parts.joined(separator: ", "))")
        }
    }

    private static func spoken(_ column: Column) -> String {
        let unknownWord = L("不明", "unknown")
        switch column.id {
        case .distance:
            guard column.value != unknown else { return L("旅した距離 \(unknownWord)", "distance \(unknownWord)") }
            return L("旅した距離 \(column.value) キロメートル", "distance \(column.value) kilometers")
        case .countries:
            guard column.value != unknown else { return L("国と地域 \(unknownWord)", "countries \(unknownWord)") }
            return L("国と地域 \(column.value)", "\(column.value) countries and regions")
        case .prefectures:
            guard !column.pending else { return L("行った県 読み込み中", "prefectures loading") }
            guard column.value != unknown else { return L("行った県 不明", "prefectures unknown") }
            return L("行った県 \(column.value) / \(VisitedPrefectures.total)",
                     "\(column.value) of \(VisitedPrefectures.total) prefectures visited")
        }
    }

    /// 読み上げの案内（人のページは「your」と言わない）
    static func accessibilityHint(isMine: Bool) -> String {
        L("旅の記録を開く", isMine ? "Opens your travel log" : "Opens the travel log")
    }
    /// 行った県の画面へ行けるか（行った県は本人の記録なので自分のページだけ）
    static func opensVisitedMap(isMine: Bool) -> Bool { isMine }
    static var visitedMapActionName: String { L("行った県を開く", "Open prefectures visited") }

    /// 列を押した行き先。行った県の列だけ行った県の画面、ほかは札と同じ旅の記録の画面
    static func destination(of id: ColumnID) -> Destination {
        id == .prefectures ? .visitedMap : .record
    }
}
