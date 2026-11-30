import SwiftUI

/// 撮影スポットの一覧（探すの「撮影スポット」の段から開く・札 #524・2026-11-11）。
///
/// - **県の一覧**（`.prefecture`）: 段の県の札から。その県の撮影スポットを並べる
/// - **全国の一覧**（`.all`）: 段の「すべて見る」から。県ごとの見出しで区切り、上の地方のチップで跳べる
///   （県は北から・`SpotPrefectureIndex.nationalSections`）
///
/// どちらも上に探す欄（`SearchBox`）を置き、**名前・読み・別名**で絞る（地図・探すと同じ
/// `OfficialSpotIndex.matches`。`RegionList.sections` の `query`・`aliases` から通す）。
/// 県の決め方・行の部品（`OfficialSpotRow`）・行き先（`OfficialSpotView`）は地図の「スポット」「リスト」と同じ。
///
/// 並び: 位置を**もう許している人だけ**近い順（`CurrentLocation.locateIfAllowed`・尋ねない）。
/// 許していない人は名前の順（`OfficialSpotList.rows`）。
///
/// 行の写真（丸）の詳細は、頭から見えた所までだけ読む（`SpotDetailNeeds.ListDepth`・地図の一覧と同じ）
struct OfficialSpotIndexView: View {

    /// 一覧の範囲（画面を持たない層の `SpotIndexScope`・地図の区分も同じ型を持つ）
    typealias Scope = SpotIndexScope

    let scope: Scope
    /// 探すが持っている撮影スポットの索引（`OfficialSpotService.fetchIndex`）
    let spots: [OfficialSpot]
    /// 写真の枚数を数える公開写真（探すの一覧）
    let photos: [Photo]
    /// 写真の数を言ってよいか（`SpotScreen.photosKnown`）
    let photosKnown: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @StateObject private var location = CurrentLocation()
    @State private var query = ""
    @State private var aliases: [String: [String]] = [:]
    @State private var links = SpotPhotoLinks.empty
    /// 詳細を重ねた索引（最初は受け取ったまま）
    @State private var detailed: [OfficialSpot]?
    @State private var depth = SpotDetailNeeds.ListDepth()
    /// 写真の枚数（撮影スポット id → 枚数）。**写真か結びが変わったときだけ**数え直す（`SpotPrefectureIndex.PhotoCounter`）
    @State private var counter = SpotPrefectureIndex.PhotoCounter()
    private var counts: [String: Int] { counter.counts }
    /// 出す段（入力が変わったときだけ作る・`Inputs`）。作る前は nil（「見つかりませんでした」と言わない）
    @State private var built: [RegionList.Section]?
    /// みんなの「行きたい」（県の一覧の頭の3つ・2026-11-11 撮影スポットを払うの②）
    @State private var wants: SpotWants.File?

    /// 段を作り直す材料。**body のたびに全件を束ね直さない**（確かめ役の指摘・2026-11-11）
    private struct Inputs: Equatable {
        let query: String
        let here: Photo.Coords?
        let detailed: [OfficialSpot]?
        let aliases: [String: [String]]
        let counts: [String: Int]
    }

    private var inputs: Inputs {
        Inputs(query: query, here: here, detailed: detailed, aliases: aliases, counts: counts)
    }

    private func rebuild() {
        built = Self.shown(SpotPrefectureIndex.listSections(spots: detailed ?? spots, query: query, aliases: aliases,
                                                            counts: counts, from: here), scope: scope)
    }

    private var here: Photo.Coords? {
        if case .located(let latitude, let longitude) = location.state {
            return Photo.Coords(lat: latitude, lng: longitude)
        }
        return nil
    }

    /// 県の一覧の頭の「今月いちばん行きたい」3つ（並びの既定は変えない・数が無ければ置かない）
    @ViewBuilder
    private func wantsTop(rows: [OfficialSpotList.Row], source: [OfficialSpot]) -> some View {
        let top = SpotWants.areaTop(wants, slugs: rows.map(\.spot.slug))
        if !top.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                JPEyebrowLine(L("今月いちばん行きたい", "Most wanted this month"))
                    .padding(.bottom, JPSpace.xs)
                ForEach(Array(top.enumerated()), id: \.element.slug) { index, entry in
                    if let row = rows.first(where: { $0.spot.slug == entry.slug }) {
                        NavigationLink {
                            OfficialSpotView(spot: row.spot, spots: source, photos: photos, photosKnown: photosKnown)
                        } label: {
                            HStack(spacing: JPSpace.s) {
                                Text("\(index + 1)")
                                    .font(JPFont.rowTitle)
                                    .foregroundStyle(WebTheme.accent)
                                    .frame(width: 24)
                                Text(row.spot.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(WebTheme.foreground)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                Text(SpotWants.count(entry.n))
                                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                                    .foregroundStyle(WebTheme.text2)
                            }
                            .frame(minHeight: JPHeight.row)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("spotIndex.wantsTop")
                    }
                }
            }
            .padding(.bottom, JPSpace.l)
        }
    }

    private var title: String {
        switch scope {
        case .prefecture(let name), .country(let name): return name
        case .region(let name):
            let english = PrefectureRegions.all.first { $0.name == name }.map(PrefectureRegions.englishName) ?? name
            return L(name, english)
        case .all: return L("観光スポット", "Photo spots")
        }
    }

    var body: some View {
        let source = detailed ?? spots
        let sections = built ?? []
        let rows = sections.flatMap(\.spots)
        let needs = SpotDetailNeeds.mapSpotList(rows, through: depth.depth(query: query, category: nil))
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    SearchBox(prompt: L("観光スポットの名前で絞る", "Filter photo spots by name"),
                              text: $query, identifier: "spotIndex.field")
                        .padding(.horizontal, JPSpace.gutter)
                    if scope == .all {
                        jumpChips(SpotPrefectureIndex.jumps(sections), proxy: proxy)
                    }
                }
                .padding(.top, JPSpace.xs)
                .padding(.bottom, JPSpace.s)
                .background(WebTheme.background)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if built == nil {
                            JPLoadingState(kind: .rows)
                        } else if spots.isEmpty {
                            EmptyState(icon: "mappin", message: L("公開中の観光スポットはまだありません", "No photo spots yet"))
                        } else if sections.isEmpty {
                            EmptyState(icon: "mappin", message: L("見つかりませんでした", "No results"))
                        } else {
                            if Self.isPrefecture(scope) {
                                wantsTop(rows: rows, source: source)
                                JPEyebrowLine(here != nil ? L("観光スポット\u{2002}近い順", "Photo spots\u{2002}nearest first")
                                                          : L("観光スポット", "Photo spots"),
                                              trailing: SpotPrefectureIndex.countLabel(rows.count))
                                    .padding(.bottom, JPSpace.xs)
                            }
                            ForEach(sections) { section in
                                // 県の見出しは全国と地方の一覧（県の一覧は見出しが題と同じなので置かない）
                                if !Self.isPrefecture(scope) {
                                    // 県の見出し（真鍮の眉と消える線・黒地の上）。跳ぶ先の目印
                                    JPEyebrowLine(section.title, trailing: SpotPrefectureIndex.countLabel(section.spots.count))
                                        .padding(.top, JPSpace.l)
                                        .padding(.bottom, JPSpace.xs)
                                        .id(section.id)
                                }
                                ForEach(section.spots) { row in
                                    NavigationLink {
                                        OfficialSpotView(spot: row.spot, spots: source, photos: photos,
                                                         photosKnown: photosKnown)
                                    } label: {
                                        OfficialSpotRow(row: row, photosKnown: photosKnown)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("spotIndex.row")
                                    .onAppear {
                                        guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return }
                                        let next = depth.seen(index, query: query, category: nil)
                                        if next != depth { depth = next }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.xs)
                    .padding(.bottom, JPSpace.xl)
                }
                .scrollDismissesKeyboard(.immediately)
                .accessibilityIdentifier("spotIndex.list")
            }
        }
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // 許可済みのときだけ・まだ一度も取っていないときだけ（戻るたびに取り直して並びを動かさない）
        .onAppear { location.locateIfAllowed() }
        .onAppear { if built == nil { counter.refresh(photos, links: links); rebuild() } }
        .onChange(of: inputs) { _, _ in rebuild() }
        // 写真が後から届いた（探すの読み込みが一覧を開いた後に終わった）・結びが変わったら数え直す
        .onChange(of: SpotPrefectureIndex.PhotoCounter.key(photos, links: links)) { _, _ in
            counter.refresh(photos, links: links)
        }
        .task { wants = await environment.spotWants.file() }
        .task {
            // 別名と写真の結びは控えから返る（無ければ1度だけ取る）。取れなければ名前と spotId だけで当てる
            links = await environment.spots.fetchPhotoLinks()
            aliases = await environment.spots.fetchAliases()
        }
        // 見えた所までの行の詳細（丸の写真）。重ねたら鍵が空になって止まる
        .task(id: SpotDetailNeeds.key(needs)) {
            guard !needs.isEmpty else { return }
            let merged = await environment.spots.withDetails(source, for: needs)
            guard !Task.isCancelled else { return }
            detailed = SpotDetailNeeds.overlay(detailed ?? spots, with: merged)
        }
    }

    /// 1つの県・国だけの一覧か（見出しが題と同じなので、段の見出しを置かない）
    nonisolated static func isPrefecture(_ scope: Scope) -> Bool {
        switch scope {
        case .prefecture, .country: return true
        case .region, .all: return false
        }
    }

    /// この画面に出す段（県の一覧はその県だけ、全国は撮影スポットのある段を北から）
    nonisolated static func shown(_ sections: [RegionList.Section], scope: Scope) -> [RegionList.Section] {
        let national = SpotPrefectureIndex.nationalSections(sections)
        switch scope {
        case .all: return national
        case .region(let name): return SpotPrefectureIndex.regionSections(national, region: name)
        case .prefecture(let name): return national.filter { $0.key == .prefecture(name) }
        case .country(let name): return national.filter { $0.key == .country(name) }
        }
    }

    /// 地方へ跳ぶチップ（探すの種類のチップと同じ `PillChip`・横に送る）。
    ///
    /// 2026-11-11 判断（確かめ役の指摘）: **選んだ印を付けない。** 押すと見出しへ移るだけの「行き先」で、
    /// 絞り込みではない。印を残すと、指で送ったあとも別の地方を指したまま残る
    private func jumpChips(_ jumps: [SpotPrefectureIndex.Jump], proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(jumps) { jump in
                    PillChip(title: jump.title, selected: false) {
                        withAnimation { proxy.scrollTo(jump.target, anchor: .top) }
                        // 遠い段（海外の地域・南の地方）は、描いていない行の高さが見積もりで、1回では着ききらないことがある。
                        // 少し待ってもう1回、同じ見出しへ合わせる（2026-11-29）
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 400_000_000)
                            proxy.scrollTo(jump.target, anchor: .top)
                        }
                    }
                    // 跳ぶ先の見出しの字（読み上げ・UI テストが着いたかを見る）
                    .accessibilityValue(jump.targetTitle)
                    .accessibilityIdentifier("spotIndex.jump")
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
        .padding(.vertical, -PillChip.tapSlack)
    }
}
