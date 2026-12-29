import SwiftUI

/// マイページと人のページの「旅の記録」の一行（2026-12-28・案「一行」）。
///
/// 2026-12-02 の札（高さ 64・3つの列）は、owner の「枠めっちゃとってしまってスリムじゃなくなってしまう」で枠と地をやめ、
/// **高さ 44 の一行**にした: 小さい日本地図 →「13県　4つの国と地域　32,258 km」→ ›
///
/// - 地図は行った県が真鍮、まだの県は灰（`JapanLineMap`）。字は 15 の semibold・等幅数字
/// - **0 の項目は出さない。** 全部 0 なら「投稿すると、行った県に色がつきます」
/// - 数が全部そろうまでは灰の地図と骨組み1本（後から数が足されて跳ねない）
/// - 自分の写真が読めなければ「読み込めませんでした」と、右に「もう一度」
/// - 入らないときは、間を詰める → 距離を下の行へ送る → 1項目ずつ縦に並べる（字は縮めない・切らない）
/// - どこを押しても旅の記録の画面（`TravelRecordScreen`）。行った県の画面へは、その中の札から1回。
///   読み上げは1つの文で、操作の一覧の「行った県を開く」からも行ける
///
/// 行った県と地図は**自分のページだけ**（端末の記録と自分の写真から作る本人の記録・`VisitedMapEntryCard` と同じ）。
/// 人のページは国と距離だけで、どちらも無ければ呼ぶ側が行ごと出さない（`TravelSummaryCardModel.showsForOthers`）
struct TravelSummaryCard: View {

    /// nil は読み込み中（同じ高さの骨組みを出す）
    let summary: ProfileTravelRecord.Summary?
    /// 写真が読めなかった
    var failed = false
    /// 自分のページか（地図・行った県と、0 のときの文はこちらだけ）
    let isMine: Bool
    /// 行った県の記録の持ち主（自分のページだけ使う）
    var userId: String?
    /// 読み直し（この行と、旅の記録の画面の「もう一度」）。読み直している間は `retrying`
    var retrying = false
    var retry: (() -> Void)?
    /// 自分の写真（行った県と、旅の記録の画面の「2026年の旅」を作る）と、公開一覧。人のページでは渡さない
    var myPhotos: [Photo] = []
    var publicPhotos: [Photo] = []

    @ObservedObject private var photoPrefectures = VisitedPhotoPrefectures.shared
    @EnvironmentObject private var environment: AppEnvironment
    @State private var stored: VisitedPrefectures
    /// 開いている画面の箱（押した時だけ立つ・`PageBox`）
    @State private var opened: PageBox<TravelPage>?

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

    var body: some View {
        let record = VisitedMapEntryCard.shown(stored: stored, photoPrefectures: photoPrefectures.prefectures(for: userId))
        let figure = TravelSummaryCardModel.prefectureFigure(isMine: isMine, count: record.visitedCount,
                                                             read: photoPrefectures.hasRead(for: userId), failed: failed)
        let content = TravelSummaryCardModel.content(summary: summary, failed: failed, prefectures: figure)
        // 行った県を数え終える前（骨組み）でも、旅の記録の画面に出す写真が読めていれば開ける
        let opens = TravelSummaryCardModel.opens(summary: summary, failed: failed)
        TravelSummaryLine(content: content, opens: opens, visited: isMine ? TravelSummaryCardModel.visited(record, content: content) : nil,
                          retrying: retrying, retry: retry, open: { open(.record(isMine: isMine)) })
            .padding(.horizontal, ProfileV2.gutter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(TravelSummaryCardModel.accessibilityLabel(content))
            .accessibilityHint(opens ? TravelSummaryCardModel.accessibilityHint(isMine: isMine) : "")
            .accessibilityAddTraits(opens ? .isButton : [])
            .accessibilityAction { if opens { open(.record(isMine: isMine)) } }
            .modifier(NamedAction(name: TravelSummaryCardModel.visitedMapActionName,
                                  action: isMine && opens ? { open(.visitedMap) } : nil))
            .modifier(NamedAction(name: Labels.Common.retry, action: content == .failed && !retrying ? retry : nil))
            .accessibilityIdentifier("profile.travelSummary")
            .boxedDestination(item: $opened, input: pageInput)
            .task(id: userId) {
                guard isMine else { return }
                stored = VisitedMapEntryCard.load(for: userId)
                // スタンプ帳（投稿の直後のスタンプの知らせに使う）を先に作っておく。行った県の数はこれを待たない
                await StampBookModel.shared.loadIfNeeded(userId: userId, environment: environment)
            }
            // 写真で分かった県は、距離と国と同じ自分の写真から出す（読み終えるまでは nil）
            .readsPhotoPrefectures(from: summary == nil ? nil : myPhotos, for: isMine ? userId : nil)
            // 行った県の画面で記録を変えて戻ったとき、数を新しくする
            .onAppear { if isMine { stored = VisitedMapEntryCard.load(for: userId) } }
    }

    private var pageInput: TravelPageInput {
        TravelPageInput(summary: summary, failed: failed, retrying: retrying, myPhotos: myPhotos, publicPhotos: publicPhotos,
                        retry: Uncompared(retry))
    }

    private func open(_ page: TravelPage) {
        opened = .opening(page, over: opened, with: pageInput)
    }
}

/// 一行から開く画面（`PageBox`。写真の配列を持つ画面を直に積まない・2026-12-29）
enum TravelPage: BoxedPage {
    /// 旅の記録の画面（行のどこを押しても）
    case record(isMine: Bool)
    /// 行った県の画面（読み上げの操作の一覧から）
    case visitedMap

    func page(_ input: TravelPageInput) -> some View {
        switch self {
        case .record(let isMine): Self.recordScreen(input, isMine: isMine)
        case .visitedMap: VisitedMapScreen()
        }
    }

    @MainActor
    static func recordScreen(_ input: TravelPageInput, isMine: Bool) -> TravelRecordScreen {
        TravelRecordScreen(summary: input.summary, failed: input.failed, isMine: isMine, retrying: input.retrying,
                           retry: input.retry.value, myPhotos: input.myPhotos, publicPhotos: input.publicPhotos)
    }
}

extension PageBox where Target == TravelPage {
    /// 行った県の画面だけを開く所の箱（旅の記録の中の札・バッジの棚・ホーム）。渡す中身は無い
    static func visitedMap(over current: PageBox?) -> PageBox { opening(.visitedMap, over: current, with: TravelPageInput()) }
}

/// 旅の記録の画面に渡す、開いたあとにも変わる中身
struct TravelPageInput: Equatable {
    var summary: ProfileTravelRecord.Summary?
    var failed = false
    var retrying = false
    var myPhotos: [Photo] = []
    var publicPhotos: [Photo] = []
    var retry = Uncompared<(() -> Void)?>(nil)
}

/// 一行の見た目
private struct TravelSummaryLine: View {
    let content: TravelSummaryCardModel.Content
    /// 押せるか
    let opens: Bool
    /// 地図に色をつける県。nil なら地図を出さない（人のページ）
    let visited: Set<String>?
    let retrying: Bool
    let retry: (() -> Void)?
    let open: () -> Void

    var body: some View {
        HStack(spacing: JPSpace.xs) {
            Button(action: open) {
                HStack(spacing: TravelSummaryCardModel.mapGap) {
                    if let visited { JapanLineMap(visited: visited).equatable() }
                    middle.frame(maxWidth: .infinity, alignment: .leading)
                    if TravelSummaryCardModel.showsChevron(content) {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                .frame(minHeight: TravelSummaryCardModel.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(TravelSummaryPressStyle())
            .disabled(!opens)
            if content == .failed, let retry {
                Button(action: retry) {
                    Text(Labels.Common.retry)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TravelSummaryPressStyle())
                .disabled(retrying)
            }
        }
    }

    @ViewBuilder
    private var middle: some View {
        switch content {
        case .loading:
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4)
                .frame(maxWidth: TravelSummaryCardModel.boneWidth)
                .frame(height: 14)
        case .failed:
            note(TravelSummaryCardModel.failedMessage)
        case .zero:
            note(TravelSummaryCardModel.zeroMessage)
        case .items(let items):
            TravelSummaryItems(items: items)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(JPFont.body)
            .foregroundStyle(WebTheme.text2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 項目の並び。入る形を上から選ぶ（字は縮めない・切らない）
private struct TravelSummaryItems: View {
    let items: [TravelSummaryCardModel.Item]

    var body: some View {
        let rows = TravelSummaryCardModel.twoRows(items)
        ViewThatFits(in: .horizontal) {
            row(items, spacing: TravelSummaryCardModel.itemGap)
            row(items, spacing: TravelSummaryCardModel.tightItemGap)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(rows, id: \.self) { row($0, spacing: TravelSummaryCardModel.itemGap) }
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(items, id: \.id) { item in
                    text(item).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func row(_ items: [TravelSummaryCardModel.Item], spacing: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            ForEach(items, id: \.id) { text($0).lineLimit(1) }
        }
    }

    private func text(_ item: TravelSummaryCardModel.Item) -> Text {
        Text(item.text)
            .font(JPFont.number(JPTypeScale.body, weight: .semibold, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.foreground)
    }
}

/// 押している間は字と地図を薄く（枠が無いので、これで押したことを見せる）
private struct TravelSummaryPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// 読み上げの操作の一覧に足す（`action` が nil なら足さない）
private struct NamedAction: ViewModifier {
    let name: String
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        if let action {
            content.accessibilityAction(named: name, action)
        } else {
            content
        }
    }
}

/// 旅の記録の画面（一行を押した先）。今まで見出しの下にあった旅の記録の節（距離・国と地域・写真をつないだ線と、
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
                               title: TravelRecordScreenText.emptyTitle,
                               message: TravelRecordScreenText.emptyMessage(isMine: isMine),
                               actionTitle: TravelRecordScreenText.emptyActionTitle(isMine: isMine),
                               actionIdentifier: "travelRecord.post",
                               action: isMine ? { TabRouter.shared.openPost(.photo) } : nil)
                case .record(let shown):
                    TravelRecordSection(summary: shown, isMine: isMine)
                }
                if isMine {
                    if let recap { YearRecapEntryCard(summary: recap, publicPhotos: publicPhotos) }
                    VisitedMapEntryCard(photos: summary == nil ? nil : myPhotos, failed: failed)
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
    /// 国の数の名前（一行と同じ言い方）
    static var countriesLabel: String { L("国と地域", "Countries") }
    static var emptyTitle: String { L("まだ旅の記録がありません", "No travel log yet") }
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

/// 旅の記録の一行の値（画面を持たない計算・Linux の `swift test` で見張る）
enum TravelSummaryCardModel {

    /// 行の高さ（押せる最小）。2行になる・大きな文字では伸びる
    static let height: CGFloat = WebTheme.minTapTarget
    /// 地図と字の間・項目の間・入らないときに詰めた間・骨組みの長さ
    static let mapGap: CGFloat = 10
    static let itemGap: CGFloat = 14
    static let tightItemGap: CGFloat = JPSpace.xs
    static let boneWidth: CGFloat = 210

    enum ItemID: String, Hashable {
        case prefectures, countries, distance
    }

    /// 1つの項目（見える字と、読み上げの字）
    struct Item: Hashable {
        let id: ItemID
        let text: String
        let spoken: String
    }

    /// 行った県の数に出すもの（旅の記録の画面の「行った県」の札も同じ決まり・`VisitedMapEntryCard`）
    enum Prefectures: Equatable {
        /// 出さない（人のページ）
        case hidden
        /// 写真で分かった県をまだ読み終えていない（骨組み）
        case pending
        /// 自分の写真を読めなかった（圏外など）。端末の記録だけの数を出さない
        case unknown
        case count(Int)
    }

    /// 行った県の数。人のページは出さない。自分のページは、写真で分かった県を読み終えるまで骨組み。
    /// 読めなかったと言うのは自分の写真が読めなかったときだけ（2026-12-28 判断: 取り消された回は、また出たときに読み直す）
    /// - Parameters:
    ///   - read: 写真で分かった県をこの人の分で読み終えた
    ///   - failed: 自分の写真が読めなかった
    static func prefectureFigure(isMine: Bool, count: Int, read: Bool, failed: Bool) -> Prefectures {
        guard isMine else { return .hidden }
        if read { return .count(count) }
        return failed ? .unknown : .pending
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

    /// 一行に出すもの
    enum Content: Equatable {
        /// 読み込み中（数が全部そろうまで）
        case loading
        /// 自分の写真が読めなかった
        case failed
        /// 全部 0
        case zero
        case items([Item])
    }

    /// 🔴 **読めなかった回は数を使わない**（前の回の数が残っていても出さない）。行った県を読み終える前は、
    /// 距離と国だけを先に出さない（あとから県が足されて跳ねる）
    static func content(summary: ProfileTravelRecord.Summary?, failed: Bool, prefectures: Prefectures) -> Content {
        if failed { return .failed }
        guard let summary else { return .loading }
        let visited: Int
        switch prefectures {
        case .pending: return .loading
        case .unknown: return .failed
        case .hidden: visited = 0
        case .count(let count): visited = count
        }
        let items = items(prefectures: visited, countries: summary.countries.count, kilometers: summary.kilometers)
        return items.isEmpty ? .zero : .items(items)
    }

    /// 開けるか。写真が読めた（または読めなかったと分かった）ときから。行った県の数は待たない
    static func opens(summary: ProfileTravelRecord.Summary?, failed: Bool) -> Bool { summary != nil || failed }

    /// 0 でない項目だけを、県 → 国と地域 → 距離の順に。距離は整数の km で出すので、0.5 km 未満は 0 と同じ
    static func items(prefectures: Int, countries: Int, kilometers: Double) -> [Item] {
        var items: [Item] = []
        if prefectures > 0 {
            items.append(Item(id: .prefectures,
                              text: L("\(prefectures)県", prefectures == 1 ? "1 prefecture" : "\(prefectures) prefectures"),
                              spoken: L("行った県 \(prefectures) / \(VisitedPrefectures.total)",
                                        "\(prefectures) of \(VisitedPrefectures.total) prefectures visited")))
        }
        if countries > 0 {
            // 「9つの」までは「つ」、10からは「10の」
            let text = L(countries < 10 ? "\(countries)つの国と地域" : "\(countries)の国と地域",
                         countries == 1 ? "1 country" : "\(countries) countries")
            items.append(Item(id: .countries, text: text, spoken: text))
        }
        if kilometers >= 0.5 {
            let value = TravelDistance.formatted(kilometers)
            items.append(Item(id: .distance, text: "\(value) km",
                              spoken: L("旅した距離 \(value) キロメートル", "distance \(value) kilometers")))
        }
        return items
    }

    /// 1行に入らないときの2行（距離を下の行へ送る）
    static func twoRows(_ items: [Item]) -> [[Item]] {
        [items.filter { $0.id != .distance }, items.filter { $0.id == .distance }].filter { !$0.isEmpty }
    }

    /// 人のページに出すか（国も距離も無い人は、行ごと出さない）
    static func showsForOthers(_ summary: ProfileTravelRecord.Summary) -> Bool {
        content(summary: summary, failed: false, prefectures: .hidden) != .zero
    }

    /// 地図に色をつける県。数を出していない間（読み込み中・失敗）は色をつけない
    static func visited(_ record: VisitedPrefectures, content: Content) -> Set<String> {
        guard case .items = content else { return [] }
        return Set(zip(RegionList.prefectures, record.counts).filter { $0.1 >= 1 }.map(\.0))
    }

    /// 右端の ›。読み込み中は骨組みだけ、失敗は「もう一度」が右端なので出さない
    static func showsChevron(_ content: Content) -> Bool {
        switch content {
        case .loading, .failed: return false
        case .zero, .items: return true
        }
    }

    // MARK: - 言葉

    static var zeroMessage: String { L("投稿すると、行った県に色がつきます", "Post to color in places you've been") }
    static var failedMessage: String { L("読み込めませんでした", "Couldn't load") }

    /// 読み上げ（1つの文）。例「旅の記録、行った県 35 / 47、4つの国と地域、旅した距離 32,149 キロメートル」
    static func accessibilityLabel(_ content: Content) -> String {
        let head = TravelRecordScreenText.title
        switch content {
        case .loading: return L("\(head)、読み込み中", "\(head), loading")
        case .failed: return L("\(head)、\(failedMessage)", "\(head), \(failedMessage)")
        case .zero: return L("\(head)、\(zeroMessage)", "\(head). \(zeroMessage)")
        case .items(let items):
            return L("\(head)、\(items.map(\.spoken).joined(separator: "、"))",
                     "\(head), \(items.map(\.spoken).joined(separator: ", "))")
        }
    }

    /// 読み上げの案内（人のページは「your」と言わない）
    static func accessibilityHint(isMine: Bool) -> String {
        L("旅の記録を開く", isMine ? "Opens your travel log" : "Opens the travel log")
    }
    static var visitedMapActionName: String { L("行った県を開く", "Open prefectures visited") }
}
