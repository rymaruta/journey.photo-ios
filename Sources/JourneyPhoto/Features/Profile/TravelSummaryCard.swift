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
/// 押した行き先（2026-12-02 判断）:
/// - **札を押すと旅の記録の画面**（`TravelRecordScreen`・今までの距離と国の節と、写真をつないだ線）
/// - **「行った県」の列を押すと行った県の画面**（`VisitedMapScreen`）。今まで札1枚で行けた所へ、同じ1回で行ける。
///   列は右端の › の隣にあり、県の数を見て押す人がそのまま地図へ行ける。旅の記録の画面の中にも「行った県」の札を置く
///   （列の押し分けに気づかなくても行ける）
/// - 読み上げは札1つで3つの値をまとめて読み、ダブルタップで旅の記録の画面、操作の一覧の「行った県を開く」で行った県
///
/// 行った県の列は**自分のページだけ**（端末の記録と自分の写真から作る本人の記録・`VisitedMapEntryCard` と同じ）。
/// 人のページは距離と国の2列で、0 のときは札ごと出さない（灰色の空き地を置かない・板 UserProfile F33）
struct TravelSummaryCard: View {

    /// nil は読み込み中（同じ形の骨組みを出し、読み終わっても札の高さが動かない）
    let summary: ProfileTravelRecord.Summary?
    /// 写真が読めなかった（距離と国は「—」）
    var failed = false
    /// 自分のページか（行った県の列と、0 のときの文はこちらだけ）
    let isMine: Bool
    /// 行った県の記録の持ち主（自分のページだけ使う）
    var userId: String?

    @ObservedObject private var photoPrefectures = VisitedPhotoPrefectures.shared
    @EnvironmentObject private var environment: AppEnvironment
    @State private var stored: VisitedPrefectures
    @State private var opened: TravelSummaryCardModel.Destination?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(summary: ProfileTravelRecord.Summary?, failed: Bool = false, isMine: Bool, userId: String? = nil) {
        self.summary = summary
        self.failed = failed
        self.isMine = isMine
        self.userId = userId
        // 端末の記録は開いた時点で読む（0 から数に跳ねない）。人が替わったら `.task(id:)` で読み直す
        _stored = State(initialValue: isMine ? VisitedMapEntryCard.load(for: userId) : VisitedPrefectures())
    }

    private var input: TravelSummaryCardModel.Input? {
        guard summary != nil || failed else { return nil }
        let prefectures = isMine
            ? VisitedMapEntryCard.shown(stored: stored, photoPrefectures: photoPrefectures.prefectures(for: userId)).visitedCount
            : nil
        return TravelSummaryCardModel.Input(summary: failed ? nil : summary, prefectures: prefectures)
    }

    var body: some View {
        let content = TravelSummaryCardModel.content(input, isMine: isMine)
        let stacked = TravelSummaryCardModel.stacks(isAccessibilitySize: typeSize.isAccessibilitySize)
        inner(content, stacked: stacked)
            .padding(.leading, JPSpace.m)
            .padding(.trailing, TravelSummaryCardModel.trailingPadding)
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
            .accessibilityHint(content == .loading ? "" : TravelSummaryCardModel.accessibilityHint)
            .accessibilityAddTraits(content == .loading ? [] : .isButton)
            .accessibilityAction { if content != .loading { open(.record) } }
            .modifier(VisitedMapAction(shows: isMine && content != .loading) { open(.visitedMap) })
            .accessibilityIdentifier("profile.travelSummary")
            .navigationDestination(item: $opened) { destination in
                switch destination {
                case .record:
                    TravelRecordScreen(summary: summary ?? ProfileTravelRecord.Summary(photos: []), isMine: isMine)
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

    @ViewBuilder
    private func figures(_ columns: [TravelSummaryCardModel.Column], stacked: Bool) -> some View {
        if stacked {
            // 大きな文字: 3つを縦に積む（数字を縮めずに読める大きさのまま）。› は右の真ん中
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    ForEach(columns, id: \.id) { column(ColumnView(column: $0), stacked: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                chevron
            }
        } else {
            HStack(spacing: 0) {
                TravelSummaryColumns(weights: columns.map { TravelSummaryCardModel.weight(of: $0.id) }) {
                    ForEach(columns, id: \.id) { column(ColumnView(column: $0), stacked: false) }
                }
                chevron
            }
        }
    }

    /// 1つの列。**行った県の列だけ**は押すと行った県の画面（読み上げでは札の操作の一覧から）。
    /// 押せる高さは横に並べるときは札の高さ（64）、縦に積むときは 44
    @ViewBuilder
    private func column(_ view: ColumnView, stacked: Bool) -> some View {
        if view.column.id == .prefectures {
            Button { open(TravelSummaryCardModel.destination(of: view.column.id)) } label: {
                view.frame(maxWidth: .infinity,
                           minHeight: stacked ? WebTheme.minTapTarget : TravelSummaryCardModel.height,
                           alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TravelSummaryColumnStyle())
        } else {
            // 押しは下の札（旅の記録の画面）へ通す
            view.frame(maxWidth: .infinity, alignment: .leading)
                .allowsHitTesting(false)
        }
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
        .allowsHitTesting(false)
    }
}

/// 列の中身（数字＋単位、その下に名前）
private struct ColumnView: View {
    let column: TravelSummaryCardModel.Column

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(column.value)
                    .font(JPFont.statNumber)
                    .foregroundStyle(WebTheme.foreground)
                if let unit = column.unit {
                    Text(unit)
                        .font(JPFont.mono(JPTypeScale.caption, relativeTo: .caption))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .lineLimit(1)
            // 6 桁の距離（123,456 km）でも1行に保つ。等幅の数字は折り返さない（板 03）
            .minimumScaleFactor(TravelSummaryCardModel.figureMinimumScale)
            Text(column.label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
                .minimumScaleFactor(TravelSummaryCardModel.figureMinimumScale)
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
/// 記録がまだ無いときは空の状態（何が無いか → どうすれば埋まるか → 押せる一手）
struct TravelRecordScreen: View {

    let summary: ProfileTravelRecord.Summary
    let isMine: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.xl) {
                if summary.isEmpty {
                    EmptyState(icon: "map",
                               title: TravelSummaryCardModel.zeroTitle,
                               message: TravelRecordScreenText.emptyMessage(isMine: isMine),
                               actionTitle: isMine ? MyPageEmpty.postTitle : nil,
                               actionIdentifier: "travelRecord.post",
                               action: isMine ? { TabRouter.shared.openPost(.photo) } : nil)
                } else {
                    TravelRecordSection(summary: summary, isMine: isMine)
                }
                if isMine { VisitedMapEntryCard() }
            }
            .padding(.vertical, JPSpace.m)
            .padding(.bottom, JPSpace.screenEnd)
        }
        .webScreen()
        .navigationTitle(TravelRecordScreenText.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 旅の記録の画面の言葉（画面を持たない・試験で見張る）
enum TravelRecordScreenText {
    static var title: String { L("旅の記録", "Travel log") }

    static func emptyMessage(isMine: Bool) -> String {
        isMine
            ? L("撮影地のある写真を投稿すると、旅した距離と国と地域がここに出ます",
                "Post photos with a location to see your distance and countries here.")
            : L("撮影地のある写真が増えると、旅した距離と国と地域がここに出ます",
                "Distance and countries appear here as photos with a location are posted.")
    }
}

/// 旅の記録の札の値（画面を持たない計算・Linux の `swift test` で見張る）
enum TravelSummaryCardModel {

    /// 札の高さ（模型の 64・`JPHeight.tallRow`）。大きな文字では伸びる
    static let height: CGFloat = JPHeight.tallRow
    /// 札の右の内側（模型 10）と › の箱の幅（模型の 18 の印）
    static let trailingPadding: CGFloat = 10
    static let chevronWidth: CGFloat = 18
    /// 数字と名前を1行に保つために縮めてよい下限
    static let figureMinimumScale: CGFloat = 0.7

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
    }

    /// 札に渡す数
    struct Input: Equatable {
        /// 写真から数えた距離（km）。nil は写真が読めなかった（「—」）
        var kilometers: Double?
        /// 国と地域の数。nil は写真が読めなかった（「—」）
        var countries: Int?
        /// 行った県の数。nil は列を出さない（人のページ）
        var prefectures: Int?

        init(kilometers: Double?, countries: Int?, prefectures: Int?) {
            self.kilometers = kilometers
            self.countries = countries
            self.prefectures = prefectures
        }

        /// - Parameter summary: nil は写真が読めなかった
        init(summary: ProfileTravelRecord.Summary?, prefectures: Int?) {
            self.init(kilometers: summary?.kilometers, countries: summary?.countries.count, prefectures: prefectures)
        }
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
        if isMine, let kilometers = input.kilometers, kilometers < 0.5,
           input.countries == 0, (input.prefectures ?? 0) == 0 {
            return .zero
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
        if let prefectures = input.prefectures {
            columns.append(Column(id: .prefectures, value: "\(prefectures)",
                                  unit: "/ \(VisitedPrefectures.total)",
                                  // 英語は狭い列に入る短い語（行った県の画面の題は "Prefectures visited"）
                                  label: L("行った県", "Prefectures")))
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
            return L("行った県 \(column.value) / \(VisitedPrefectures.total)",
                     "\(column.value) of \(VisitedPrefectures.total) prefectures visited")
        }
    }

    static var accessibilityHint: String { L("旅の記録を開く", "Opens your travel log") }
    static var visitedMapActionName: String { L("行った県を開く", "Open prefectures visited") }

    /// 列を押した行き先。行った県の列だけ行った県の画面、ほかは札と同じ旅の記録の画面
    static func destination(of id: ColumnID) -> Destination {
        id == .prefectures ? .visitedMap : .record
    }
}
