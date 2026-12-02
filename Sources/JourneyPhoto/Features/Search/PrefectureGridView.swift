import SwiftUI

/// 「47都道府県」の画面（札 #797・2026-12-02・案A の模型の「47都道府県」）。探すの「47都道府県から選ぶ」から開く。
///
/// - 47の県を**写真の札**で北から並べる（最初の画面の札と同じ `PlaceTile`・3列）。押すとその県の一覧（`PlaceSpotListView`）
/// - 地方は9つ（`PrefectureAreas`）。中部の中は小見出しで 北陸、甲信越、東海。北海道と沖縄は横長の札1枚（見出しなし）
/// - 上に地方へ移動するチップ（横に送る・流しても上に残る）。**今見ている地方のチップに印**を付け、印のチップが見える所まで帯を送る
/// - 地方の段は**遅延させない1つの並び**に入れる（札の並びの中は遅延のまま）。跳ぶ先の目印がいつも木にあり、遠い沖縄へも1回で着く
/// - 頭の右に「全国の一覧」（県と国の見出しで閉じた一覧・`OfficialSpotIndexView(.all)`）、最後に「海外」（跳ぶチップにも「海外」）
/// - 索引を読めなかったときは、その場に「もう一度」（`ErrorBanner`）
/// - 戻ったら見ていた位置のまま（画面が持ち続ける）
///
/// 押す回数: 前は 探す → 地方のチップ → 県の札（6つに入らない県も同じ）。今は 探す → 「47都道府県から選ぶ」→ 県の札
/// （最初の画面の6つにある県は 探す → 札 の2回）
struct PrefectureGridView: View {

    let spots: [OfficialSpot]
    let photos: [Photo]
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var index = SpotIndexHolder()
    /// 今見ている地方（チップの印）
    @State private var current = PrefectureAreas.all[0].name
    /// 地方の見出しの位置（窓の中の上端）。**流すたびに画面を描き直さない**ように箱に入れる
    @State private var tops = AreaTops()
    /// 跳ぶチップの帯の高さ（跳んだ先の見出しを帯の下に出す）
    @State private var barHeight: CGFloat = 58
    @State private var viewport: CGFloat = 800
    /// 跳ぶチップの帯の位置（印のチップを帯の真ん中へ送る。この帯だけを動かす）
    @State private var chipFocus: String?
    /// 跳んだあとの合わせ直し（続けて押したら前の分は取り消す）
    @State private var settle: Task<Void, Never>?

    static let space = "prefectureGrid.space"

    @MainActor final class AreaTops {
        var values: [String: CGFloat] = [:]
        var end: CGFloat = .infinity
        /// チップで跳んだ時刻（跳んでいる間は流れの印を動かさない）
        var jumpedAt: Date?
    }

    private var source: [OfficialSpot] { index.spots ?? spots }

    /// 県ごとの観光スポットの数と海外の数（公開中だけ）。**索引が替わったときだけ、主スレッドの外で数える**
    /// （流すたびに全件を数え直さない）。数える前は nil（札は骨格）
    @State private var tally: PrefectureTally?

    private var counts: [String: Int]? { tally?.prefectures }
    private var abroadCount: Int { tally?.abroad ?? 0 }

    var body: some View {
        let counts = counts
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    header(total: counts.map { $0.values.reduce(0, +) })
                    if source.isEmpty && index.failed {
                        ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                                    isBusy: index.loading) {
                            Task { await index.load(environment: environment, force: true) }
                        }
                        .padding(.bottom, JPSpace.s)
                        .accessibilityIdentifier("prefectures.retry")
                    }
                    Section {
                        // 2026-12-02 判断（Mac の回 2107、2122）: 地方の段は遅延させない1つの並びに入れる。
                        // 遅延の並びに段を1つずつ置くと、まだ描いていない段の目印へは送れず、沖縄のチップを押しても
                        // 東海と近畿の所で止まった（回 2122 の要素の木: 沖縄のチップに印が付き、札の並びは動いていない）。
                        // 札の並び（`PlaceTileGrid`）の中は遅延のままなので、写真は見える所の分だけ読む
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(PrefectureAreas.all) { area in
                                areaBlock(area, counts: counts)
                            }
                            overseas
                            HStack {
                                Spacer()
                                PlaceCoverCreditsButton(covers: PlaceCover.prefectures)
                            }
                            .padding(.horizontal, JPSpace.gutter)
                            .padding(.top, JPSpace.l)
                            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { y in
                                tops.end = y
                                track()
                            }
                        }
                    } header: {
                        jumpBar(proxy)
                    }
                }
                .padding(.bottom, JPSpace.screenEnd)
            }
            .coordinateSpace(.named(Self.space))
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { viewport = $0 }
            .accessibilityIdentifier("prefectures.list")
        }
        .webScreen()
        .navigationTitle(L("47都道府県", "47 prefectures"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    OfficialSpotIndexView(scope: .all, spots: source, photos: photos, photosKnown: photosKnown)
                } label: {
                    Text(L("全国の一覧", "All spots"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("prefectures.all")
            }
        }
        .task { if spots.isEmpty { await index.load(environment: environment) } }
        .task(id: "\(index.generation)|\(spots.count)") {
            let rows = source
            guard !rows.isEmpty else { return }
            let next = await OffMain.run { PrefectureTally(rows) }
            guard !Task.isCancelled else { return }
            tally = next
        }
    }

    // MARK: - 頭と跳ぶチップ

    private func header(total: Int?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("47都道府県", "47 prefectures"))
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            if let total {
                Text(PlaceSpotListView.countLine(total))
                    .font(JPFont.footnote.monospacedDigit())
                    .foregroundStyle(WebTheme.text2)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.s)
        .accessibilityElement(children: .combine)
    }

    /// 跳ぶチップの帯。印のチップを帯の真ん中へ送るのは**この帯の位置**（`scrollPosition`）で行う。
    /// 2026-12-02 判断: 帯の中で `ScrollViewProxy.scrollTo` を使うと、外の縦の並びも一緒に動かそうとし、
    /// 跳んでいる途中の縦の送りとぶつかる（回 2122: 沖縄のチップに印が付いたのに、縦の並びが動かなかった）
    private func jumpBar(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                ForEach(PrefectureAreas.all) { area in
                    PillChip(title: area.title, selected: area.name == current) {
                        jump(to: area.name, proxy)
                    }
                    .id(area.name)
                    .accessibilityIdentifier("prefectures.jump.\(area.name)")
                }
                // 海外（観光スポットがあるときだけ・最後の段へ跳ぶ）
                if abroadCount > 0 {
                    PillChip(title: L("海外", "Overseas"), selected: current == Self.abroad) {
                        jump(to: Self.abroad, proxy)
                    }
                    .id(Self.abroad)
                    .accessibilityIdentifier("prefectures.jump.abroad")
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, JPSpace.gutter)
        }
        .scrollPosition(id: $chipFocus, anchor: .center)
        .onChange(of: current) { _, name in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { chipFocus = name }
        }
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xxs)
        .background(WebTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("地方へ移動", "Go to region"))
    }

    /// 海外の段とチップの鍵（画面には出さない・地方の名前と重ならない）
    static let abroad = "abroad"

    /// 跳ぶチップの並び（地方と、観光スポットがあれば海外）
    private var jumpNames: [String] {
        PrefectureAreas.all.map(\.name) + (abroadCount > 0 ? [Self.abroad] : [])
    }

    /// 跳ぶ。段の頭の目印（`area.`・チップの帯の高さだけ上）へ送り、帯の下に見出しを出す。
    /// 札の並びの中は遅延なので、描いていない札の行の高さは見積もり。少し待ってもう1回、同じ目印へ合わせる
    /// （全国の一覧の跳ぶチップと同じ・`OfficialSpotIndexView.jumpChips`）
    private func jump(to name: String, _ proxy: ScrollViewProxy) {
        tops.jumpedAt = Date()
        current = name
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
            proxy.scrollTo("area." + name, anchor: .top)
        }
        settle?.cancel()
        settle = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            tops.jumpedAt = Date()
            proxy.scrollTo("area." + name, anchor: .top)
        }
    }

    /// 流れに合わせて今の地方を決める（チップで跳んだ直後は動かさない）
    private func track() {
        // 2回の合わせ（0.35 秒後に 0.2 秒）が終わるまでは、流れで印を動かさない
        if let at = tops.jumpedAt, Date().timeIntervalSince(at) < 1.0 { return }
        let next = PrefectureAreas.current(tops: tops.values, line: barHeight + 24,
                                           atEnd: tops.end < viewport, names: jumpNames)
        if next != current { current = next }
    }

    // MARK: - 地方の段

    @ViewBuilder
    private func areaBlock(_ area: PrefectureAreas.Area, counts: [String: Int]?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 跳んだ先の目印（チップの帯の高さだけ上に置き、見出しを帯の下に出す）
            Color.clear
                .frame(height: barHeight)
                .id("area." + area.name)
                .padding(.top, -barHeight)
                .accessibilityHidden(true)
            if area.isSolo, let p = area.prefectures.first {
                tile(p, counts: counts, shape: .wide)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.l)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                    Text(area.title)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.text)
                        .accessibilityAddTraits(.isHeader)
                    if let counts {
                        Text(PlaceTile.spotCount(area.prefectures.reduce(0) { $0 + (counts[$1] ?? 0) }))
                            .font(JPFont.caption.monospacedDigit())
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.l)
                .padding(.bottom, 10)
                if area.subareas.isEmpty {
                    PlaceTileGrid { ForEach(area.prefectures, id: \.self) { tile($0, counts: counts) } }
                } else {
                    ForEach(area.subareas) { sub in
                        Text(sub.title)
                            .font(JPFont.caption.weight(.semibold))
                            .foregroundStyle(WebTheme.text3)
                            .padding(.horizontal, JPSpace.gutter)
                            .padding(.top, sub == area.subareas.first ? JPSpace.s : JPSpace.m)
                            .padding(.bottom, JPSpace.xs)
                            .accessibilityAddTraits(.isHeader)
                        PlaceTileGrid { ForEach(sub.prefectures, id: \.self) { tile($0, counts: counts) } }
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { y in
            tops.values[area.name] = y
            track()
        }
    }

    private func tile(_ prefecture: String, counts: [String: Int]?, shape: PlaceTile.Shape = .square) -> some View {
        NavigationLink {
            PlaceSpotListView(kind: .prefecture(prefecture), spots: source, photos: photos, photosKnown: photosKnown)
        } label: {
            PlaceTile(title: PrefectureAreas.displayName(prefecture), count: counts.map { $0[prefecture] ?? 0 },
                      cover: PlaceCover.prefecture(prefecture), shape: shape, loading: !index.failed)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("prefectures.tile.\(prefecture)")
    }

    // MARK: - 海外

    @ViewBuilder
    private var overseas: some View {
        let n = abroadCount
        if n > 0 { overseasBlock(n) }
    }

    @ViewBuilder
    private func overseasBlock(_ n: Int) -> some View {
        // 跳んだ先の目印（地方の段と同じ）
        Color.clear
            .frame(height: barHeight)
            .id("area." + Self.abroad)
            .padding(.top, -barHeight)
            .accessibilityHidden(true)
            .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(Self.space)).minY }) { y in
                tops.values[Self.abroad] = y + barHeight
                track()
            }
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Text(L("海外", "Overseas"))
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            Text(PlaceTile.spotCount(n))
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.l)
        .padding(.bottom, 10)
        NavigationLink {
            OfficialSpotIndexView(scope: .abroad, spots: source, photos: photos, photosKnown: photosKnown)
        } label: {
            Text(L("海外の国と地域", "Countries and regions")).jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityIdentifier("prefectures.abroad")
    }
}

/// 観光スポットの索引を、探すの外から開いた画面が自分で読む（控えがあれば通信しない・`OfficialSpotService.fetchIndex`）
@MainActor
final class SpotIndexHolder: ObservableObject {
    @Published private(set) var spots: [OfficialSpot]?
    @Published private(set) var failed = false
    @Published private(set) var loading = false
    /// 中身が替わった回数（一覧を作り直す合図。配列を比べずに済む）
    @Published private(set) var generation = 0

    func load(environment: AppEnvironment, force: Bool = false) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            spots = try await environment.spots.fetchIndex(force: force)
            generation += 1
            failed = false
        } catch {
            if !(error is CancellationError) { failed = true }
        }
    }

    /// 詳細を重ねた索引に入れ替える（一覧の行の写真）
    func replace(_ next: [OfficialSpot]) {
        spots = next
        generation += 1
    }
}
