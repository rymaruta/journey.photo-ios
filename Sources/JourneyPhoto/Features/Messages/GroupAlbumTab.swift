import SwiftUI

/// グループの会話の上の「会話 | 写真」（2026-12-11・札 #875 の 6・案「使いづらい画面の案」の 6。owner 承認 2026-12-11）。
///
/// 写真の側は、そのグループの共同アルバム。グループの仲間と写真を集め始めるまでの押す回数は
/// 今 7 回（≡、共同アルバム、作る、名前、作る、招待リンクを共有、送り先）→ 3 回（グループ、写真、写真を足す）。
/// 招待リンクは使わない——入れるのはグループのメンバーだけ（相互フォローの門はグループの決まりのまま）。
enum GroupScreenTab: String, CaseIterable, PagedTab {
    case chat
    case photos

    var tabTitle: String {
        switch self {
        case .chat: return L("会話", "Chat")
        case .photos: return L("写真", "Photos")
        }
    }

    var tabIdentifier: String { "group.tab.\(rawValue)" }
}

/// 写真の側の決まり（画面から分けて、単体テストで確かめる）
enum GroupAlbumRules {
    /// 投稿が続けて保存される間は待ち、最後の1枚から少し置いて1回だけ会話に知らせる（1枚ずつ「足しました」を出さない）
    static let announceDelay: Duration = .seconds(2)
    /// 1回に知らせる写真の数の上限（サーバーの `GROUP_ALBUM_ANNOUNCE_MAX` と同じ）
    static let announceMax = 30

    /// 札の名前の右の数（見えている写真の数）。**読めるまでは出さない**（「0」と出してから跳ねない・CLAUDE.md「よく出る指摘」）。
    /// 0 枚のときも出さない（空の状態が言う）
    static func tabDetail(_ tab: GroupScreenTab, shownCount: Int?) -> String? {
        guard tab == .photos, let shownCount, shownCount > 0 else { return nil }
        return "\(shownCount)"
    }

    /// 足したあとの一言（「3枚を足しました。会話にも知らせました」）
    static func addedNotice(count: Int, announced: Bool, language: String = Locale.preferredAppLanguage) -> String {
        if announced {
            let en = count == 1 ? "Added 1 photo and let the group know in the chat" : "Added \(count) photos and let the group know in the chat"
            return L("\(count)枚を足しました。会話にも知らせました", en, language: language)
        }
        return L("\(count)枚を足しました", count == 1 ? "Added 1 photo" : "Added \(count) photos", language: language)
    }

    /// 知らせる写真（重ねない・古い順・上限まで）
    static func pending(_ ids: [String], adding id: String) -> [String] {
        guard !ids.contains(id) else { return ids }
        return Array((ids + [id]).suffix(announceMax))
    }
}

/// 写真の側の中身（会話の画面が持つ。札を替えても、読めた写真と足している途中の写真を失わない）
@MainActor
final class GroupAlbumModel: ObservableObject {

    enum Phase: Equatable { case idle, loading, loaded, failed }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var page: GroupAlbumPage?
    /// 足したあとの一言（会話の画面が上に出す）
    @Published private(set) var notice: GroupConversationNotice?
    /// 札の右の数（見えている写真の数・読めていなければ nil）。会話の画面は打つたびに描き直すので、
    /// そこで写真の並びを数え直さない（CLAUDE.md「描くたびに重い計算をしない」）。写真の側が見えている数を置く
    @Published private(set) var shownCount: Int?

    /// 今足して、まだ会話に知らせていない写真
    private var added: [String] = []
    private var announceTask: Task<Void, Never>?

    /// 開いた（札を押した・もう一度）。まだ結んでいなければ、ここで作って結ぶ（**前からあるグループも初めての1回で**）
    func load(_ groupId: String, environment: AppEnvironment) async {
        if page == nil { phase = .loading }
        do {
            var next = try await environment.groups.album(groupId)
            if next.album == nil { next = try await environment.groups.openAlbum(groupId) }
            guard !Task.isCancelled else { return }
            show(next)
        } catch {
            guard !Task.isCancelled else { return }
            // 一度読めていれば中身を残す（圏外の間は「前に見た写真」を出す）
            phase = page == nil ? .failed : .loaded
        }
    }

    /// 投稿の画面で1枚保存できた。続けて保存される分を待って、1回だけ会話に知らせる
    func noteAdded(_ photo: Photo, groupId: String, environment: AppEnvironment) {
        added = GroupAlbumRules.pending(added, adding: photo.id)
        announceTask?.cancel()
        announceTask = Task { [weak self] in
            try? await Task.sleep(for: GroupAlbumRules.announceDelay)
            guard !Task.isCancelled else { return }
            await self?.announce(groupId, environment: environment)
        }
    }

    private func announce(_ groupId: String, environment: AppEnvironment) async {
        let ids = added
        guard !ids.isEmpty else { return }
        added = []
        do {
            let next = try await environment.groups.openAlbum(groupId, addedPhotoIds: ids)
            show(next)
            notice = GroupConversationNotice(text: GroupAlbumRules.addedNotice(count: ids.count, announced: next.announced))
        } catch {
            // 写真はもう足せている。一言だけ出して、格子は読み直す
            notice = GroupConversationNotice(text: GroupAlbumRules.addedNotice(count: ids.count, announced: false))
            await load(groupId, environment: environment)
        }
    }

    private func show(_ next: GroupAlbumPage) {
        page = next
        phase = .loaded
        shownCount = next.album == nil ? nil : next.photos.count
    }

    /// 写真の側が、この端末で落とした分（通報した写真・ブロックした人）を引いた数を置く
    func noteShown(_ count: Int) {
        guard page?.album != nil, shownCount != count else { return }
        shownCount = count
    }

    func clearNotice(_ shown: GroupConversationNotice) {
        if notice == shown { notice = nil }
    }
}

/// 会話の画面の上に出す一言（作った直後の知らせ・足した写真）
struct GroupConversationNotice: Equatable {
    let id = UUID()
    let text: String
}

/// 写真の側（共同アルバムの格子と「写真を足す」）
struct GroupAlbumTab: View {

    let groupId: String
    /// 投稿の画面の「入れるアルバム」に出す名前（グループの名前）
    let title: String
    @ObservedObject var model: GroupAlbumModel

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var hidden: ModerationStore
    @State private var adding = false

    var body: some View {
        // 通報した写真・ブロックした人の写真は落とす（サーバーもブロックの間柄は外すが、この端末で今した分も）。描くたびに1回だけ
        let photos = hidden.visible(model.page?.photos ?? [])
        VStack(spacing: 0) {
            if connectivity.isOffline {
                DMOfflineStrip(text: model.page == nil
                               ? L("圏外です。つながると写真を読み込みます", "You're offline. Photos will load once you reconnect.")
                               : L("前に見た写真だけを出しています", "Showing the photos you saw before"))
                    .padding(.top, JPSpace.xs)
            }
            content(photos)
        }
        .safeAreaInset(edge: .bottom) {
            if model.page?.album != nil && model.phase == .loaded && !photos.isEmpty {
                addButton(L("写真を足す", "Add photos")).jpBottomBar()
            }
        }
        .task(id: groupId) { if model.phase == .idle { await model.load(groupId, environment: environment) } }
        .onChange(of: photos.count, initial: true) { _, count in model.noteShown(count) }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, model.phase == .failed { Task { await model.load(groupId, environment: environment) } }
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                UploadView(initialAlbum: model.page?.album.map { Album(id: $0.id, title: title, createdAt: nil, memberCount: nil,
                                                                       inviteToken: nil, inviteExpiresAt: nil) },
                           onSaved: { [model, environment, groupId] photo in
                               // マイページ・ホームにも先に並べる（ほかの投稿の入口と同じ）
                               TabRouter.shared.notePosted(photo)
                               model.noteAdded(photo, groupId: groupId, environment: environment)
                           })
            }
        }
        // 外側に名前を付けない（中の格子と「写真を足す」の名前を上書きしてしまう・Mac run 2365 で格子が見つからなかった）
    }

    @ViewBuilder
    private func content(_ photos: [Photo]) -> some View {
        switch model.phase {
        case .idle, .loading:
            JPLoadingState(kind: .grid)
                .frame(maxHeight: .infinity, alignment: .top)
        case .failed:
            ScrollView {
                // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・`DMOfflineStrip.showsFailure`）
                if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                    ErrorBanner(title: L("写真を読み込めませんでした", "Couldn't load the photos"),
                                message: ErrorBanner.defaultMessage) {
                        Task { await model.load(groupId, environment: environment) }
                    }
                    .padding(.top, JPSpace.emptyTop)
                }
            }
            .frame(maxHeight: .infinity)
        case .loaded:
            if photos.isEmpty {
                ScrollView {
                    VStack(spacing: JPSpace.m) {
                        EmptyState(title: L("まだ写真がありません", "No photos yet"),
                                   message: L("旅の写真を足すと、仲間みんなで見られます",
                                              "Add your trip photos and everyone in the group can see them."))
                        addButton(L("最初の写真を足す", "Add the first photo"))
                            .padding(.horizontal, JPSpace.xl)
                    }
                    .padding(.top, JPSpace.emptyTop)
                }
                .frame(maxHeight: .infinity)
                .accessibilityIdentifier("group.photos.empty")
            } else {
                grid(photos)
            }
        }
    }

    /// 3 列・縦長 4:5・すき間 4・角なし（板の写真の格子）。押すと写真の詳細（保存の道は今の写真の詳細の決まりのまま）
    private func grid(_ photos: [Photo]) -> some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: WebTheme.gridSpacing), count: 3),
                      spacing: WebTheme.gridSpacing) {
                ForEach(photos) { photo in
                    PhotoZoomLink(photo: photo) {
                        // 公開の一覧から来たのではない（個別ページが無いかもしれない・`InviteView` と同じ）
                        PhotoDetailView(photo: photo, fromPublicFeed: false, context: photos)
                    } label: {
                        PhotoFrame(photo: photo, aspect: 4.0 / 5.0, corner: 0)
                            .background(WebTheme.card)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PhotoSpoken.label(photo))
                }
            }
            .photoZoomScope(photos)
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("group.photos.grid")
    }

    /// 写真の無い黒地の画面の主ボタン（真鍮の塗りに墨・板の案と「写真を追加で選ぶ」と同じ）
    private func addButton(_ text: String) -> some View {
        Button { adding = true } label: {
            Label(text, systemImage: "photo.on.rectangle").jpPillButton(.accent)
        }
        .buttonStyle(.plain)
        .disabled(model.page?.album == nil)
        .accessibilityIdentifier("group.photos.add")
    }
}
