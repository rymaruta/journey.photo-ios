import SwiftUI

/// 「47都道府県」の画面（札 #797・2026-12-02・案A の模型の「47都道府県」）。探すの「47都道府県から選ぶ」から開く。
///
/// - 47の県を**写真の札**で北から並べる（最初の画面の札と同じ `PlaceTile`・3列）。押すとその県の一覧（`PlaceSpotListView`）
/// - 地方は9つ（`PrefectureAreas`）。中部の中は小見出しで 北陸、甲信越、東海。北海道と沖縄は横長の札1枚（見出しなし）
/// - 上に地方へ移動するチップ（`JumpList`）。印と跳び方の決まりはそちらの注記
/// - 頭の右に「一覧で見る」（県と国の見出しで閉じた一覧・`OfficialSpotIndexView`）
/// - 最後に「海外」（跳ぶチップにも「海外」・2026-12-23）: 国の札6枚（地域が偏らない選び方・`CountryTally.featured`）と、
///   「すべての国と地域」（`CountryGridView`）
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
    @StateObject private var index = SpotIndexHolder()
    @StateObject private var covers = CountryCoverHolder()

    /// 海外の段とチップの鍵（画面には出さない・地方の名前と重ならない）
    static let abroad = "abroad"

    private var source: [OfficialSpot] { index.spots ?? spots }

    /// 県ごとの観光スポットの数と海外の国ごとの数（公開中だけ）。**索引が替わったときだけ、主スレッドの外で数える**
    /// （流すたびに全件を数え直さない）。数える前は nil（札は骨格）
    @State private var tally: PrefectureTally?

    private var counts: [String: Int]? { tally?.prefectures }
    private var hasAbroad: Bool { (tally?.world.total ?? 0) > 0 }

    /// 跳ぶチップの並び（地方と、観光スポットがあれば海外）
    private var jumps: [JumpItem] {
        let areas = PrefectureAreas.all.map { JumpItem(id: $0.name, title: $0.title) }
        return hasAbroad ? areas + [JumpItem(id: Self.abroad, title: L("海外", "Overseas"))] : areas
    }

    var body: some View {
        let counts = counts
        JumpList(items: jumps, name: "prefectures", spokenBar: L("地方へ移動", "Go to region")) {
            header(total: counts.map { $0.values.reduce(0, +) })
            if source.isEmpty && index.failed {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                            isBusy: index.loading) {
                    Task { await index.load(environment: environment, force: true) }
                }
                .padding(.bottom, JPSpace.s)
                .accessibilityIdentifier("prefectures.retry")
            }
        } content: {
            ForEach(PrefectureAreas.all) { area in
                JumpSection(id: area.name) { areaBlock(area, counts: counts) }
            }
            if let world = tally?.world, hasAbroad {
                JumpSection(id: Self.abroad) { overseas(world) }
            }
            HStack {
                Spacer()
                PlaceCoverCreditsButton(credits: PlaceCover.prefectures.map(\.photoCredit)
                                        + covers.credits(tally?.world.featured ?? []))
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.l)
        }
        .webScreen()
        .navigationTitle(L("47都道府県", "47 prefectures"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Text("").accessibilityHidden(true) }
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    OfficialSpotIndexView(spots: source, photos: photos, photosKnown: photosKnown)
                } label: {
                    Text(L("一覧で見る", "All spots"))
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

    // MARK: - 頭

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

    // MARK: - 地方の段

    @ViewBuilder
    private func areaBlock(_ area: PrefectureAreas.Area, counts: [String: Int]?) -> some View {
        if area.isSolo, let p = area.prefectures.first {
            tile(p, counts: counts, shape: .wide)
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.l)
        } else {
            JumpSectionTitle(title: area.title, count: counts.map { counts in
                PlaceTile.spotCount(area.prefectures.reduce(0) { $0 + (counts[$1] ?? 0) })
            })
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
    private func overseas(_ world: CountryTally) -> some View {
        JumpSectionTitle(title: L("海外", "Overseas"), count: CountryText.count(world.total))
        CountryTileGrid {
            ForEach(world.featured) { row in
                CountryTileLink(row: row, covers: covers, spots: source, photos: photos, photosKnown: photosKnown)
            }
        }
        NavigationLink {
            CountryGridView(spots: source, photos: photos, photosKnown: photosKnown)
        } label: {
            Text(L("すべての国と地域", "All countries and regions")).jpPillButton(.outline)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.l)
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
