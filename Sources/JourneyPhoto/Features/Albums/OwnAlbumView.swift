import SwiftUI

/// 自分のアルバムの中身を読む（頁を読み進める決まりは `AlbumPaging`）
@MainActor
final class OwnAlbumModel: ObservableObject {

    enum Phase: Equatable {
        case loading, loaded
        /// 読めなかった。`gone` はサーバーが「無い」（404）と答えた回
        case failed(gone: Bool)
    }

    @Published private(set) var phase: Phase = .loading
    /// サーバーが返したアルバム（読めるまでは nil。一覧の行の名前を使う）
    @Published private(set) var album: Album?
    @Published private(set) var page = AlbumPaging.Page(photos: [], next: nil)
    @Published private(set) var loadingMore = false
    @Published private(set) var moreFailed = false
    private var generation = AlbumPaging.Generation()

    /// 開いた・引っぱった・もう一度・写真を足した。読めていれば中身を出したまま静かに読み直す
    func load(_ id: String, albums: AlbumService) async {
        let mine = generation.begin()
        if album == nil { phase = .loading }
        do {
            let first = try await albums.own(id: id)
            let filled = try await AlbumPaging.filled(.init(photos: first.photos, next: first.next)) { before in
                try await Self.read(id, before: before, albums: albums)
            }
            guard !Task.isCancelled, !generation.isStale(mine) else { return }
            generation.show(mine)
            page = AlbumPaging.merged(first: filled, previous: page)
            // 続きが無くなったら、続きの「もう一度」も出さない（押しても何も起きない）。残っていれば消さない
            // （格子の最後の写真はもう見えていて、続きを読む合図が来ないことがある）
            if page.next == nil { moreFailed = false }
            album = first.album
            phase = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            // 一度読めていれば、中身を残す
            guard album == nil else { return }
            if case .server(404, _)? = error as? APIError { phase = .failed(gone: true) } else { phase = .failed(gone: false) }
        }
    }

    /// 格子の最後まで来た: 続きの頁を読む
    func loadMore(_ id: String, albums: AlbumService) async {
        guard page.next != nil, !loadingMore, phase == .loaded else { return }
        loadingMore = true
        moreFailed = false
        defer { loadingMore = false }
        let more = await AlbumPaging.more(current: { (page, generation.shown) }) { before in
            try await Self.read(id, before: before, albums: albums)
        }
        page = more.page
        moreFailed = more.failed
    }

    private static func read(_ id: String, before: String, albums: AlbumService) async throws -> AlbumPaging.Page {
        let more = try await albums.own(id: id, before: before)
        return .init(photos: more.photos, next: more.next)
    }

    /// 開けなかったときの見出しと説明。「無い」（404）は、別の端末で消した回と、口がまだ配られていない回の
    /// どちらもありうるので、消えたと言い切らない
    static func failure(gone: Bool, language: String = Locale.preferredAppLanguage) -> (title: String, message: String) {
        gone
            ? (L("アルバムを開けませんでした", "Couldn't open the album", language: language),
               L("削除されたか、いまは開けない状態です。時間をおいて、もう一度お試しください。",
                 "It may have been deleted, or it can't be opened right now. Please try again later.", language: language))
            : (L("写真を読み込めませんでした", "Couldn't load the photos", language: language), ErrorBanner.defaultMessage)
    }
}

/// 自分が作ったアルバムの中（2026-12-27・札 #1099）。一覧（`AlbumsView`）の行を押すと開く。
/// 前は中を見る道が招待リンクしか無く、リンクが無い・期限が切れたアルバムは自分でも開けなかった。
/// 写真の並びは招待の画面と同じ部品（`AlbumPhotosContent`）
struct OwnAlbumView: View {

    /// 一覧の行のアルバム（読めるまでの題）
    let album: Album

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @StateObject private var model = OwnAlbumModel()
    /// ブロック・通報した写真を落とすための控え（`albumModeration`）
    @State private var dropped = ModerationSnapshot()
    @State private var showUpload = false

    private var shownAlbum: Album { model.album ?? album }

    var body: some View {
        let photos = dropped.visible(model.page.photos)
        VStack(spacing: 0) {
            if connectivity.isOffline {
                DMOfflineStrip(text: model.phase == .loaded
                               ? L("前に見た写真だけを出しています", "Showing the photos you saw before")
                               : L("圏外です。つながると写真を読み込みます", "You're offline. Photos will load once you reconnect."))
                    .padding(.top, JPSpace.xs)
            }
            content(photos).viewTypeBoundary()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // 主な操作は画面の下に（空のときも同じ帯・グループの写真 `GroupAlbumTab` と同じ形）
        .safeAreaInset(edge: .bottom) {
            if model.phase == .loaded {
                AlbumAddButton(empty: photos.isEmpty, identifier: "album.own.add") { showUpload = true }.jpBottomBar()
            }
        }
        .viewTypeBoundary()
        .webScreen()
        .navigationTitle(AlbumText.title(shownAlbum.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { barTitle }
        .albumModeration($dropped)
        // **読めていれば読み直さない。** 写真の詳細から戻るたびに走り、押した元の写真が動くと詳細が閉じる（`InviteView` と同じ）
        .task { if model.phase != .loaded { await load() } }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, model.phase != .loaded { Task { await load() } }
        }
        .sheet(isPresented: $showUpload) { uploadScreen }
    }

    private func load() async { await model.load(album.id, albums: environment.albums) }

    /// 題は中の明朝の見出しが受け持つ。見出しが無い間（読み込み中・失敗）だけ、上の帯に出す
    private var barTitle: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text(AlbumText.title(shownAlbum.title))
                .font(.headline)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
                .opacity(model.phase == .loaded ? 0 : 1)
                .accessibilityHidden(model.phase == .loaded)
        }
    }

    @ViewBuilder
    private func content(_ photos: [Photo]) -> some View {
        switch model.phase {
        case .loading:
            // 圏外の間は、上の帯だけ（骨組みを出したまま待たせない）
            if !connectivity.isOffline { JPLoadingState(kind: .grid) }
        case .failed(let gone):
            // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない）
            if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                let text = OwnAlbumModel.failure(gone: gone)
                ErrorBanner(title: text.title, message: text.message) { Task { await load() } }
                    .padding(.top, JPSpace.emptyTop)
            }
        case .loaded:
            loaded(photos)
        }
    }

    private func loaded(_ photos: [Photo]) -> some View {
        ScrollView {
            AlbumPhotosContent(standing: .own, title: shownAlbum.title, members: shownAlbum.members, photos: photos,
                               photoCount: model.page.next == nil ? photos.count : nil,
                               onEnd: { loadMore() })
            if model.loadingMore {
                ProgressView().padding(.vertical, JPSpace.m)
            } else if model.moreFailed {
                RetryButton(compact: true) { loadMore() }
                    .padding(.vertical, JPSpace.s)
            }
        }
        .contentMargins(.bottom, JPSpace.screenEnd, for: .scrollContent)
        .refreshable { await load() }
        .accessibilityIdentifier("album.own.scroll")
    }

    private func loadMore() { Task { await model.loadMore(album.id, albums: environment.albums) } }

    /// 投稿の画面（行き先はこのアルバム）。全部を送り終えたら読み直す
    private var uploadScreen: some View {
        NavigationStack {
            UploadView(initialAlbum: shownAlbum,
                       onSaved: { TabRouter.shared.notePosted($0) },
                       onSubmitFinished: { [model, environment, album] _ in
                           Task { await model.load(album.id, albums: environment.albums) }
                       })
        }
    }

    /// 部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = OwnAlbumView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("content", D.type { (v: V) in v.content([]) }),
            ("loaded", D.type { (v: V) in v.loaded([]) }),
            ("addButton", AlbumAddButton.Body.self),
            ("uploadScreen", D.type { (v: V) in v.uploadScreen }),
        ]
    }
}

/// 共同アルバムの下の帯の「写真を足す」（自分のアルバムと、参加しているアルバムで同じ形）。
/// 写真のある画面の主ボタンは白、無ければ真鍮（`JPPillStyle.main`）
struct AlbumAddButton: View {
    let empty: Bool
    let identifier: String
    let action: () -> Void

    /// ボタンの文
    nonisolated static func title(empty: Bool) -> String {
        empty ? L("最初の写真を足す", "Add the first photo") : L("写真を足す", "Add photos")
    }

    var body: some View {
        Button(action: action) {
            Label(Self.title(empty: empty), systemImage: "photo.on.rectangle")
                .jpPillButton(.main(onPhoto: !empty))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}
