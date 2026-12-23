import SwiftUI

/// 観光スポットの見出しで閉じた一覧（札 #524・2026-11-11。2026-12-02 札 #797 で全国と海外の2つにした）。
///
/// - **全国の一覧**（`.all`）: 「47都道府県」の「全国の一覧」・スタンプ帳の「すべて」から。県・国ごとの見出しで区切り、
///   上の地方と海外の地域のチップで跳べる（県は北から・`SpotPrefectureIndex.nationalSections`）
/// - **海外の国と地域**（`.abroad`）: 「47都道府県」の最後の「海外」から。国の見出しで区切り、上の地域のチップで跳べる
/// - **見出しを押すと閉じる・開く**（2026-11-30 owner「閉じれないからスクロールするしかない」）。開いたときは閉じておき、
///   見たい県・国だけを開く。開け閉めと見ていた位置は範囲ごとに覚える（決まりと理由は `SpotIndexFolds`）
///
/// 上に探す欄（`SearchBox`）を置き、**名前・読み・別名**で絞る（地図・探すと同じ `OfficialSpotIndex.matches`。
/// `RegionList.sections` の `query`・`aliases` から通す）。行は「場所から探す」の一覧と同じ場所の札の行（`PlaceSpotRow`）。
/// 県の一覧（1県だけ）は「場所から探す」の一覧（`PlaceSpotListView`）に移した（季節のチップと並びを持つ）。
///
/// 並び: 位置を**もう許している人だけ**県の中を近い順（`CurrentLocation.locateIfAllowed`・尋ねない）。
/// 許していない人は名前の順（`OfficialSpotList.rows`）。
///
/// 行の写真の詳細は、頭から見えた所までだけ読む（`SpotDetailNeeds.ListDepth`・地図の一覧と同じ）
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
    /// 詳細を重ねた索引（最初は受け取ったまま）
    @State private var detailed: [OfficialSpot]?
    @State private var depth = SpotDetailNeeds.ListDepth()
    /// 出す段（入力が変わったときだけ作る・`Inputs`）。作る前は nil（「見つかりませんでした」と言わない）
    @State private var built: [RegionList.Section]?
    /// 見出しの開け閉めと見ていた位置（範囲ごとに端末に覚える・`SpotIndexFolds`）
    @State private var folds = SpotIndexFolds()
    /// 探す欄で絞っている間だけの開け閉め（覚えない・字を替えたら既定に戻す）
    @State private var filterFolds = SpotIndexFolds()
    /// 開き直したときに、覚えた位置へ1度だけ戻したか
    @State private var restored = false
    /// 描いている見出しと行の、一覧の窓の中での上下の位置（覚える位置を決める）。
    /// **流すたびに画面を描き直さない**ように箱に入れる（読むのは画面を離れるときだけ）
    @State private var top = TopId()
    @Environment(\.scenePhase) private var scenePhase
    private let foldStore = SpotIndexFoldStore()

    /// 2026-11-30 判断（run 1997・2005 の数字）:
    /// - 行の `onAppear` で集めた id は、`LazyVStack` が窓の上の外に持っている行も含み、約1画面上に戻った（run 1997）
    /// - `scrollPosition(id:)` は、この入れ子の並び（段の `ForEach` の中に見出しと行の `ForEach`）では一度も書かれなかった
    ///   （run 2005: `writes=0`、アイスランドへ跳んだ後も `top=nil`）
    /// だから、見出しと行が自分の位置（一覧の窓の座標）を箱に書き、いちばん上に半分以上見えているものを選ぶ
    /// （`SpotIndexFolds.topmost`）。消えた id は次に位置が届いたときに外す——画面を離れるときは行が一斉に消えるが、
    /// そのあとに届く位置は無いので、離れる直前の位置が残る
    @MainActor final class TopId {
        private var frames: [String: ClosedRange<Double>] = [:]
        private var gone: Set<String> = []

        var id: String? { SpotIndexFolds.topmost(frames) }

        func place(_ id: String, minY: Double, maxY: Double) {
            if !gone.isEmpty {
                for key in gone { frames[key] = nil }
                gone.removeAll()
            }
            frames[id] = minY...max(minY, maxY)
        }

        func leave(_ id: String) {
            gone.insert(id)
        }
    }

    /// 一覧の窓の座標の名前
    static let listSpace = "spotIndex.list.space"

    /// 段を作り直す材料。**body のたびに全件を束ね直さない**（確かめ役の指摘・2026-11-11）
    private struct Inputs: Equatable {
        let query: String
        let here: Photo.Coords?
        let detailed: [OfficialSpot]?
        let aliases: [String: [String]]
    }

    private var inputs: Inputs {
        Inputs(query: query, here: here, detailed: detailed, aliases: aliases)
    }

    private func rebuild() {
        built = Self.shown(SpotPrefectureIndex.listSections(spots: detailed ?? spots, query: query, aliases: aliases,
                                                            from: here), scope: scope)
    }

    private var here: Photo.Coords? {
        if case .located(let latitude, let longitude) = location.state {
            return Photo.Coords(lat: latitude, lng: longitude)
        }
        return nil
    }

    private var title: String {
        switch scope {
        case .all: return L("全国の一覧", "All spots")
        case .abroad: return L("海外の国と地域", "Countries and regions")
        }
    }

    private var filtering: Bool { !MapSearch.fold(query).isEmpty }

    /// 段が開いているか。絞っている間は絞っている間の開け閉め
    private func isOpen(_ section: RegionList.Section, among count: Int) -> Bool {
        let fallback = SpotIndexFolds.defaultOpen(sectionCount: count, filtering: filtering)
        return (filtering ? filterFolds : folds).isOpen(section.id, default: fallback)
    }

    private func toggle(_ section: RegionList.Section, among count: Int) {
        let fallback = SpotIndexFolds.defaultOpen(sectionCount: count, filtering: filtering)
        if filtering {
            filterFolds.toggle(section.id, default: fallback)
        } else {
            folds.toggle(section.id, default: fallback)
            foldStore.save(folds, for: scope)
        }
    }

    /// 見ていた位置を覚える（画面を離れたとき・アプリが裏へ回ったとき）。絞っている間の位置は覚えない
    private func saveAnchor(_ sections: [RegionList.Section]) {
        guard built != nil, !filtering else { return }
        folds.anchor = top.id
        foldStore.save(folds, for: scope)
    }

    var body: some View {
        let source = detailed ?? spots
        let sections = built ?? []
        // 開いている段の行（閉じた段の行は描かないので、丸写真の詳細も読まない）
        let rows = sections.filter { isOpen($0, among: sections.count) }.flatMap(\.spots)
        let needs = SpotDetailNeeds.mapSpotList(rows, through: depth.depth(query: query, category: nil))
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    SearchBox(prompt: L("観光スポットの名前で絞る", "Filter photo spots by name"),
                              text: $query, identifier: "spotIndex.field")
                        .padding(.horizontal, JPSpace.gutter)
                    jumpChips(SpotPrefectureIndex.jumps(sections), proxy: proxy)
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
                            ForEach(sections) { section in
                                let open = isOpen(section, among: sections.count)
                                // 県・国の見出し。押すと閉じる・開く（地図の「リスト」と同じ部品）。跳ぶ先と覚える位置の目印
                                RegionFoldHeader(title: section.title, count: RegionList.countLabel(section),
                                                 open: open, identifier: "spotIndex.section") {
                                    toggle(section, among: sections.count)
                                }
                                .id(section.id)
                                .modifier(TracksTop(id: section.id, box: top))
                                ForEach(open ? section.spots : []) { row in
                                    NavigationLink {
                                        OfficialSpotView(spot: row.spot, spots: source, photos: photos,
                                                         photosKnown: photosKnown)
                                    } label: {
                                        PlaceSpotRow(spot: row.spot, km: row.km)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("spotIndex.row")
                                    .spotWishFlag(row.spot)
                                    .id(row.id)
                                    .modifier(TracksTop(id: row.id, box: top))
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
                .coordinateSpace(.named(Self.listSpace))
                .scrollDismissesKeyboard(.immediately)
                .accessibilityIdentifier("spotIndex.list")
                // 開き直したとき: 覚えた位置へ1度だけ戻す（閉じた段の中の行なら、その段の見出しへ）
                .task(id: built != nil) {
                    guard built != nil, !restored else { return }
                    restored = true
                    guard let target = SpotIndexFolds.restoreTarget(folds.anchor, in: sections,
                                                                    isOpen: { isOpen($0, among: sections.count) })
                    else { return }
                    // 段を描き終えてから跳ぶ
                    await Task.yield()
                    proxy.scrollTo(target, anchor: .top)
                }
            }
        }
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // 許可済みのときだけ・まだ一度も取っていないときだけ（戻るたびに取り直して並びを動かさない）
        .onAppear { location.locateIfAllowed() }
        .onAppear {
            guard built == nil else { return }
            // 覚えた開け閉めは段を作る前に読む（既定の形を一瞬出してから閉じ直さない）
            folds = foldStore.load(scope)
            rebuild()
        }
        .onChange(of: inputs) { _, _ in rebuild() }
        // 絞る字を替えたら、絞っている間の開け閉めは既定（開く）に戻す
        .onChange(of: query) { _, _ in filterFolds = SpotIndexFolds() }
        .onDisappear { saveAnchor(built ?? []) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { saveAnchor(built ?? []) } }
        .task {
            // 別名は控えから返る（無ければ1度だけ取る）。取れなければ名前と読みだけで当てる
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

    /// この画面に出す段（全国は観光スポットのある段を北から、海外は国と国の分からない海外の段）
    nonisolated static func shown(_ sections: [RegionList.Section], scope: Scope) -> [RegionList.Section] {
        let national = SpotPrefectureIndex.nationalSections(sections)
        switch scope {
        case .all: return national
        case .abroad:
            return national.filter { section in
                switch section.key {
                case .country, .abroad: return true
                case .prefecture, .unknown: return false
                }
            }
        }
    }

    /// 地方へ移動するチップ（探すの種類のチップと同じ `PillChip`・横に送る）。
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

/// 見出しと行が、一覧の窓の中での自分の上下の位置を箱に書く（`OfficialSpotIndexView.TopId`・覚える位置を決める）。
/// 箱は画面を描き直さないので、流している間に一覧の body は走らない
private struct TracksTop: ViewModifier {
    let id: String
    let box: OfficialSpotIndexView.TopId

    func body(content: Content) -> some View {
        content
            .background {
                GeometryReader { geometry in
                    let frame = geometry.frame(in: .named(OfficialSpotIndexView.listSpace))
                    Color.clear
                        .onAppear { box.place(id, minY: frame.minY, maxY: frame.maxY) }
                        .onChange(of: frame.minY) { _, _ in box.place(id, minY: frame.minY, maxY: frame.maxY) }
                }
            }
            .onDisappear { box.leave(id) }
    }
}
