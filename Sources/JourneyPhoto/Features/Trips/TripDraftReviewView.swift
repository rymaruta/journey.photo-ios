import SwiftUI

/// 旅の下書きの見直し（案3・2026-12-11・板 15e。似た写真の束は 2026-12-22・板 Trv6New）。
/// 場所ごとに写真を並べ、押して載せる、外すを切り替える。似た写真は重ねて1つにし、いい1枚を選んでおく。
///
/// 「N枚を載せる」で閉じ、選んだ写真を今の投稿の画面に並べて開く（題と公開範囲はそこで決める・
/// `DevelopPhotos.openUploadScreen`）。この画面からは何も送らない。
///
/// 何を並べて何を選ぶか、いつ替えてよいかは `TripReviewBoard`（画面の外の値）が決める
struct TripDraftReviewView: View {

    let name: String?
    /// 観光スポットの索引。空で渡したら（「1年前」の輪から開いたとき）ここで読む
    let spots: [OfficialSpot]
    /// 「載せる」を押した（載せる順の写真の id）。画面を閉じてから呼ぶ側が投稿の画面を開く
    let onPost: ([String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @EnvironmentObject private var environment: AppEnvironment
    @State private var board: TripReviewBoard
    /// 見くらべている束
    @State private var comparing: SimilarShots.Stack?

    /// 似た写真の読み取りを待つ間（骨組みを出す）。過ぎたら今までの選びで出す
    private static let grace: Duration = .milliseconds(600)
    /// 観光スポットの索引を待つ上限（秒）。過ぎたら場所の名前なしで並べる（つながりにくい所で待たせ続けない）
    private static let indexLimit: Double = 5

    init(trip: LibraryTrip, name: String?, spots: [OfficialSpot] = [], onPost: @escaping ([String]) -> Void) {
        self.name = name
        self.spots = spots
        self.onPost = onPost
        _board = State(initialValue: TripReviewBoard(trip: trip))
    }

    private var trip: LibraryTrip { board.trip }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView { content }
            bottomBar
        }
        .background { Color.black.ignoresSafeArea() }
        .task { await load() }
        .sensoryFeedback(.warning, trigger: board.refused) { _, now in now }
        .sheet(item: $comparing) { stack in
            SimilarShotsCompareView(stack: stack, board: $board)
        }
    }

    // MARK: - 読む

    /// 場所の並び・短い待ち・似た写真の読み取りを同時に進める。どれが先でも `TripReviewBoard` が出してよい形にそろえる。
    /// 画面を離れたら3つとも取り消される
    private func load() async {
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
        guard !Task.isCancelled else { return }
        board.placesArrived(TripAlbumDraft.places(trip, spots: index))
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
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Color.black.opacity(0.55), in: Circle())
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("戻る", "Back"))
            .accessibilityIdentifier("tripDraft.close")
            VStack(alignment: .leading, spacing: 1) {
                Text(DeviceTrips.tripTitle(of: trip, name: name))
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Text(TripAlbumDraft.reviewSubtitle(trip))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - 場所ごと

    @ViewBuilder
    private var content: some View {
        if board.isReady {
            LazyVStack(alignment: .leading, spacing: 18) {
                Text(TripAlbumDraft.pickedLine(total: trip.shots.count, picked: board.pickedCount, hasStacks: board.hasStacks))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, JPSpace.gutter)
                    .accessibilityIdentifier("tripDraft.picked")
                ForEach(board.sections) { section in
                    TripDraftSectionView(section: section, board: $board) { comparing = $0 }
                }
            }
            .padding(.vertical, 12)
            // 下へ送ったら「触った」。見ている所の並びを、後から替えない
            .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView).minY < -8 } action: { scrolled in
                if scrolled { board.touch() }
            }
        } else {
            TripDraftSkeleton(count: min(trip.shots.count, 12))
        }
    }

    // MARK: - 下の帯

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Text(TripAlbumDraft.footer(selected: board.selected.count, refused: board.refused, hasStacks: board.hasStacks))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // 選び終えるまでは場所だけ取る（出たときに帯が跳ねない）
                .opacity(board.isReady ? 1 : 0)
                .accessibilityHidden(!board.isReady)
                .accessibilityIdentifier("tripDraft.footer")
            Button {
                let order = TripAlbumDraft.uploadOrder(trip, selected: board.selected)
                dismiss()
                onPost(order)
            } label: {
                Text(board.isReady ? TripAlbumDraft.postTitle(board.selected.count) : TripAlbumDraft.postTitleWhileChoosing)
                    .jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .disabled(board.selected.isEmpty)
            .opacity(board.selected.isEmpty ? 0.5 : 1)
            // 選び終えるまでは別の名前（UI テストが枚数の出る前のボタンを読まないように）
            .accessibilityIdentifier(board.isReady ? "tripDraft.post" : "tripDraft.choosing")
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.black.opacity(0.92))
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1) }
    }
}
