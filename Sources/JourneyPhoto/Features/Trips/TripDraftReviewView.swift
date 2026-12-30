import SwiftUI

/// 旅の下書きの見直し（案3・2026-12-11・板 15e。似た写真の束は 2026-12-22・板 Trv6New）。
/// 場所ごとに写真を並べ、押して載せる、外すを切り替える。似た写真は重ねて1つにし、いい1枚を選んでおく。
///
/// **この1画面で投稿まで終わる**（2026-12-28 owner「帰った後にアップする」「いちばん面倒なのは場所や題名や文」）。
/// 前は「N枚を載せる」で投稿の画面へ移り、題、撮影地、説明の欄が写真の数だけ縦に並んでいた。いまは:
///
/// - 撮影地は、場所ごとの束の観光スポットがそのまま付く。場所の分からない写真にだけ「たぶん 〇〇の近く」を出す
/// - 書くのは旅のひとこと1つだけ（なくてもよい）。旅の名前は入っていて、押すと直せる
/// - 「N枚を投稿」で読み込み、裏で送る（`TripPoster`）。写真ごとに直したい人は「1枚ずつ直す」で投稿の画面へ
///
/// グループの「写真を足す」は、選ぶところまで（`Mode.pick`）。
/// 何を並べて何を選ぶか、いつ替えてよいかは `TripReviewBoard`（画面の外の値）が決める
struct TripDraftReviewView: View {

    enum Mode {
        /// そのまま投稿する。`onEdit` は「1枚ずつ直す」を押した（画面を閉じてから、呼ぶ側が投稿の画面を開く）
        case post(onEdit: (TripPostPlan) -> Void, onStarted: () -> Void = {})
        /// 選ぶだけ（載せる順の写真の id）。画面を閉じてから、呼ぶ側が続ける
        case pick(([String]) -> Void)
    }

    let name: String?
    /// 観光スポットの索引。空で渡したら（「1年前」の輪から開いたとき）ここで読む
    let spots: [OfficialSpot]
    let mode: Mode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @StateObject private var poster = TripPoster()
    @State private var board: TripReviewBoard
    /// 見くらべている束
    @State private var comparing: SimilarShots.Stack?
    /// 「ほかの場所」を選んでいる組
    @State private var placing: TripReviewBoard.Lost?
    @State private var choosingFriends = false
    @State private var form = TripPostForm()
    @State private var posting: Task<Void, Never>?

    /// 似た写真の読み取りを待つ間（骨組みを出す）。過ぎたら今までの選びで出す
    private static let grace: Duration = .milliseconds(600)
    /// 観光スポットの索引を待つ上限（秒）。過ぎたら場所の名前なしで並べる（つながりにくい所で待たせ続けない）
    private static let indexLimit: Double = 5

    init(trip: LibraryTrip, name: String?, spots: [OfficialSpot] = [], mode: Mode) {
        self.name = name
        self.spots = spots
        self.mode = mode
        _board = State(initialValue: TripReviewBoard(trip: trip))
    }

    private var trip: LibraryTrip { board.trip }
    private var posts: Bool {
        if case .post = mode { return true }
        return false
    }

    var body: some View {
        reviewSheets
            .viewTypeBoundary()
            .task { await load() }
            .onDisappear(perform: stopPosting)
            .sensoryFeedback(.warning, trigger: board.refused) { _, now in now }
            // 本人が選び直したら、前の一言を下ろす
            .onChange(of: board.picks) { _, _ in poster.clearMessage() }
    }

    private var page: some View {
        VStack(spacing: 0) {
            topBar.viewTypeBoundary()
            // 読み込んでいる間は、選んだ写真を動かさない（閉じるのはいつでもできる）
            ScrollView { content.viewTypeBoundary() }
                .scrollDismissesKeyboard(.interactively)
                .allowsHitTesting(!poster.isWorking)
            bottomBar.viewTypeBoundary()
        }
        .background { Color.black.ignoresSafeArea() }
    }

    private var reviewSheets: some View {
        page
            .viewTypeBoundary()
            .sheet(item: $comparing) { stack in
                SimilarShotsCompareView(stack: stack, board: $board)
            }
            .sheet(item: $placing) { group in
                StoryPlaceSheet(initial: board.answers[group.id]?.name ?? "", near: group.guess?.coords,
                                note: TripAlbumDraft.otherPlaceNote, onPlace: { board.answer($0, for: group) })
            }
            .sheet(isPresented: $choosingFriends) {
                NavigationStack {
                    CloseFriendsView()
                        .toolbar { ToolbarItem(placement: .cancellationAction) { SheetCloseButton() } }
                }
            }
    }

    // MARK: - 読む

    /// 場所の並び・短い待ち・似た写真の読み取りを同時に進める。どれが先でも `TripReviewBoard` が出してよい形にそろえる。
    /// 画面を離れたら3つとも取り消される
    private func load() async {
        guard !board.isReady else { return }
        async let places: Void = loadPlaces()
        async let grace: Void = waitGrace()
        async let reading: Void = readSimilar()
        _ = await (places, grace, reading)
    }

    private func loadPlaces() async {
        // 索引は読み終えてから一度に並べる（並べたあとで場所の束が組み替わらないように）。
        // 読めなければ、場所の名前なしで並べる
        var index = spots
        if index.isEmpty {
            let service = environment.spots
            index = await AsyncTimeout.firstWithin(seconds: Self.indexLimit) { () async -> [OfficialSpot]? in
                try? await service.fetchIndex()
            } ?? []
        }
        // 場所に分けるのも、県を決めるのも、写真の形を引くのも、画面の処理の外（長い旅では数千枚になる）
        let trip = trip
        let spots = index
        async let shapes = DevelopPhotos.ratios(for: trip.shots.map(\.id))
        let found = await OffMain.run { () -> (places: [TripAlbumDraft.Place], lost: [TripAlbumDraft.LostGroup], prefecture: String?) in
            let places = TripAlbumDraft.places(trip, spots: spots)
            return (places, TripAlbumDraft.lostGroups(trip, places: places),
                    TripAlbumDraft.prefecture(trip, places: places, spots: spots))
        }
        let ratios = await shapes
        guard !Task.isCancelled else { return }
        form.open(trip: trip, name: name, prefecture: found.prefecture, userId: auth.userId)
        board.placesArrived(found.places, lost: found.lost, ratios: ratios)
    }

    private func waitGrace() async {
        guard (try? await Task.sleep(for: Self.grace)) != nil else { return }
        board.graceEnded()
    }

    private func readSimilar() async {
        let reading = await SimilarShotStore.shared.reading(for: trip)
        guard !Task.isCancelled else { return }
        withAnimation(reduceMotion || !board.isReady ? nil : .easeOut(duration: 0.25)) {
            board.readingArrived(reading, canRearrange: !voiceOver)
        }
    }

    // MARK: - 上の帯

    private var topBar: some View {
        HStack(spacing: 8) {
            // 閉じきるのを待たずに止める（閉じる動きの間に読み込みが終わると、やめたはずの写真が送られていた）
            SheetCloseButton(onContent: true) {
                stopPosting()
                dismiss()
            }
            .accessibilityIdentifier("tripDraft.close")
            Spacer(minLength: 0)
            if case .post(let onEdit, _) = mode {
                Button {
                    let plan = plan()
                    guard leavesOutHeld(plan) else { return }
                    dismiss()
                    onEdit(plan)
                } label: {
                    Text(TripAlbumDraft.onePhotoAtATime)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .padding(.horizontal, 8)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .disabled(!board.isReady || board.selected.isEmpty || poster.isWorking)
                .accessibilityIdentifier("tripDraft.edit")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, 6)
    }

    // MARK: - 場所ごと

    @ViewBuilder
    private var content: some View {
        if board.isReady {
            LazyVStack(alignment: .leading, spacing: 18) {
                heading.viewTypeBoundary()
                ForEach(board.sections) { section in
                    TripDraftSectionView(title: section.place.name, stacks: section.stacks, board: $board) { comparing = $0 }
                }
                lostSection.viewTypeBoundary()
                // とても大きな文字では、下の帯が画面を埋めないように、ひとことと公開範囲を写真の下へ流す
                if posts, typeSize.isAccessibilitySize {
                    TripPostFields(trip: trip, form: $form, onFriends: { choosingFriends = true })
                        .padding(.horizontal, JPSpace.gutter)
                    if let placeNote {
                        footnoteLine(placeNote)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, JPSpace.gutter)
                    }
                }
            }
            .padding(.bottom, 12)
            // 下へ送ったら「触った」。見ている所の並びを、後から替えない
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -8 } action: { scrolled in
                if scrolled { board.touch() }
            }
        } else {
            TripDraftSkeleton(count: min(trip.shots.count, 12))
        }
    }

    /// 旅の名前（押すと直せる）と、日付と、選んだ枚数
    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            if posts {
                TripNameButton(name: $form.name)
            } else {
                Text(DeviceTrips.tripTitle(of: trip, name: name))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(TripAlbumDraft.dateRange(trip))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
            Text(TripAlbumDraft.pickedLine(total: trip.shots.count, picked: board.pickedCount, hasStacks: board.hasStacks))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("tripDraft.picked")
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 場所の分からない写真。答えなければ、撮影地なしで投稿する（今までの下書きの候補に任せる）
    @ViewBuilder
    private var lostSection: some View {
        if !board.lost.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                TripDraftHeading(title: TripAlbumDraft.lostTitle, count: board.lost.flatMap(\.stacks).flatMap(\.ids).count)
                    .padding(.horizontal, JPSpace.gutter)
                ForEach(board.lost) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        TripDraftRows(title: TripAlbumDraft.lostTitle, stacks: group.stacks, board: $board) { comparing = $0 }
                        if posts {
                            TripLostPlaceRow(group: group, answer: board.answers[group.id],
                                             onAnswer: { board.answer($0, for: group) }, onOther: { placing = group })
                        }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                }
            }
        }
    }

    // MARK: - 下の帯

    private var bottomBar: some View {
        VStack(spacing: 8) {
            if posts, !typeSize.isAccessibilitySize {
                TripPostFields(trip: trip, form: $form, onFriends: { choosingFriends = true })
                    .disabled(poster.isWorking)
            }
            footnote
            mainButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.black.opacity(0.92))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }

    /// 主ボタンの上の一言（読めなかった写真、上限、位置を載せない人への断り）。言うことが無ければ出さない
    @ViewBuilder
    private var footnote: some View {
        if let line = footnoteText { footnoteLine(line) }
    }

    private func footnoteLine(_ line: String) -> some View {
        Text(line)
            .font(JPFont.caption)
            .foregroundStyle(line == poster.message ? WebTheme.danger : WebTheme.text3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("tripDraft.footer")
    }

    private var footnoteText: String? {
        if let message = poster.message { return message }
        guard board.isReady else { return nil }
        guard posts else {
            return TripAlbumDraft.footer(selected: board.selected.count, refused: board.refused, hasStacks: board.hasStacks)
        }
        if board.refused { return TripAlbumDraft.footer(selected: board.selected.count, refused: true) }
        // とても大きな文字では、場所の一言も写真の下へ流す（帯に残すのは、読めなかった知らせと上限だけ）
        return typeSize.isAccessibilitySize ? nil : placeNote
    }

    /// 撮影地がどう付くかの一言
    private var placeNote: String? {
        guard form.attachesLocation else { return board.picksNamedPlaces ? TripAlbumDraft.placesOffNote : nil }
        if board.namesTowns { return TripAlbumDraft.townsNote }
        return board.hidesTowns ? TripAlbumDraft.nearHomeNote : nil
    }

    private var mainButton: some View {
        Button(action: press) {
            Text(mainTitle).jpPillButton(posts ? .main(onPhoto: true) : .accent)
        }
        .buttonStyle(.plain)
        .disabled(board.selected.isEmpty || poster.isWorking)
        .opacity(board.selected.isEmpty ? 0.5 : 1)
        // 選び終えるまでは別の名前（UI テストが枚数の出る前のボタンを読まないように）
        .accessibilityIdentifier(board.isReady ? "tripDraft.post" : "tripDraft.choosing")
    }

    private var mainTitle: String {
        guard board.isReady else { return TripAlbumDraft.postTitleWhileChoosing }
        if let progress = poster.progress {
            return L("写真を読み込んでいます \(progress.done) / \(progress.total)",
                     "Loading photos \(progress.done) / \(progress.total)")
        }
        return posts ? TripAlbumDraft.postNowTitle(board.selected.count) : TripAlbumDraft.postTitle(board.selected.count)
    }

    // MARK: - 投稿する

    /// まだ送り始めていない投稿をやめる
    private func stopPosting() {
        posting?.cancel()
        poster.stop()
    }

    private func plan() -> TripPostPlan {
        TripPostPlan(trip: trip, shotIds: TripAlbumDraft.uploadOrder(trip, selected: board.selected),
                     places: board.places(attachesLocation: form.attachesLocation), withoutLocation: board.withoutLocation,
                     name: form.name, word: form.word, published: form.published, audience: form.audience,
                     groupId: form.groupId)
    }

    /// もう投稿の途中か下書きにある写真を外す。1枚も無ければ true（進んでよい）
    private func leavesOutHeld(_ plan: TripPostPlan) -> Bool {
        let taken = poster.alreadyHeld(plan, held: TripDraftShelf.shared.allHeldShotIds(for: auth.userId))
        if !taken.isEmpty { board.drop(taken) }
        return taken.isEmpty
    }

    private func press() {
        guard case .post(_, let onStarted) = mode else {
            let order = TripAlbumDraft.uploadOrder(trip, selected: board.selected)
            dismiss()
            if case .pick(let onPick) = mode { onPick(order) }
            return
        }
        guard !poster.isWorking else { return }
        let plan = plan()
        guard leavesOutHeld(plan) else { return }
        let userId = auth.userId
        let spots = environment.spots
        posting = Task {
            let outcome = await poster.post(plan, userId: userId) {
                let model = UploadViewModel.app(api: APIClient.app())
                model.fetchSpotIndex = { await spots.fetchIndexRows() }
                model.onSaved = { TabRouter.shared.notePosted($0) }
                return model
            }
            switch outcome {
            case .started:
                onStarted()
                dismiss()
            case .unreadable(let ids):
                board.drop(ids)
            case .failed:
                break
            }
        }
    }

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripDraftReviewView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("reviewSheets", D.type { (v: V) in v.reviewSheets }),
            ("page", D.type { (v: V) in v.page }),
            ("topBar", D.type { (v: V) in v.topBar }),
            ("content", D.type { (v: V) in v.content }),
            ("heading", D.type { (v: V) in v.heading }),
            ("lostSection", D.type { (v: V) in v.lostSection }),
            ("bottomBar", D.type { (v: V) in v.bottomBar }),
            ("TripDraftSectionView.body", TripDraftSectionView.Body.self),
            ("TripDraftRows.body", TripDraftRows.Body.self),
            ("TripPostFields.body", TripPostFields.Body.self),
            ("TripLostPlaceRow.body", TripLostPlaceRow.Body.self),
        ]
    }
}

/// 見直しの画面で決める、旅に1つずつのもの（名前、ひとこと、公開範囲、一冊の束）
struct TripPostForm: Equatable {
    var name = ""
    var word = ""
    var published = DevelopTrips.startsPublic
    var audience: Audience = .everyone
    /// 「地図に位置を載せる」（人ごとに覚えている値・`UploadLocationPreference`）
    private(set) var attachesLocation = UploadLocationPreference.defaultValue
    private(set) var groupId = UploadGrouping.newGroupId(fromTrip: true)

    /// 開いたときの値。同じ旅を前に載せていれば、その束と名前を使う（残りの写真が同じ一冊に入る）
    @MainActor
    mutating func open(trip: LibraryTrip, name: String?, prefecture: String?, userId: String?,
                       shelf: TripDraftShelf = .shared, names: TripBookNames = TripBookNames(),
                       location: UploadLocationPreference = UploadLocationPreference()) {
        attachesLocation = location.attachesLocation(userId: userId)
        // 今日撮った写真は旅ではないので、同じ日に載せた旅の一冊へは足さない
        if !TodayDraft.isToday(trip), let known = shelf.groupToContinue(trip, for: userId) { groupId = known }
        guard self.name.isEmpty else { return }
        self.name = names.all(for: userId)[groupId]
            ?? (TripHomecoming.isPlan(trip) ? name : nil)
            ?? TripAlbumDraft.defaultName(trip, prefecture: prefecture, place: name)
    }
}
