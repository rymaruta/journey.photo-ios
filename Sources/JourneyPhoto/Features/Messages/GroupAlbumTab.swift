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

    /// 会話を見ている札か。**写真を見ている間は、会話を読まず、開いている会話にも数えない**（2026-12-25）。
    /// 会話を読むとサーバーが既読にするので、前は写真を見ている間に届いた通が、帯も印も無いまま既読になっていた
    var readsChat: Bool { self == .chat }
}

/// 写真の側の決まり（画面から分けて、単体テストで確かめる）
enum GroupAlbumRules {
    /// 1回に知らせる写真の数の上限（サーバーの `GROUP_ALBUM_ANNOUNCE_MAX` と同じ）
    static let announceMax = 30

    /// 札の名前の右の数（見えている写真の数）。**読めるまでは出さない**（「0」と出してから跳ねない・CLAUDE.md「よく出る指摘」）。
    /// 頁が残っている間（全部を読んでいない）も、0 枚のときも出さない
    static func tabDetail(_ tab: GroupScreenTab, shownCount: Int?) -> String? {
        guard tab == .photos, let shownCount, shownCount > 0 else { return nil }
        return "\(shownCount)"
    }

    /// 足したあとの一言（「3枚を足しました。会話にも知らせました」）。数はサーバーが会話に知らせた枚数。0 なら出さない
    static func addedNotice(announcedCount: Int, language: String = Locale.preferredAppLanguage) -> String? {
        guard announcedCount > 0 else { return nil }
        let en = announcedCount == 1 ? "Added 1 photo and let the group know in the chat" : "Added \(announcedCount) photos and let the group know in the chat"
        return L("\(announcedCount)枚を足しました。会話にも知らせました", en, language: language)
    }

    /// 知らせる写真（今の投稿で上がった写真・重ねない・上限まで）
    static func announced(_ photos: [Photo]) -> [String] {
        var ids: [String] = []
        for photo in photos where !ids.contains(photo.id) { ids.append(photo.id) }
        return Array(ids.prefix(announceMax))
    }

    /// 空の頁（見せられない写真ばかり）が続いたときに、続けて読む回数の上限（サーバーも1回に読む数に上限がある）
    static let emptyPageFollowMax = 3

    /// 読み直した最初の頁に、前に読んでいた続きをつなぐ（札を開き直しても、下の方の写真と見ていた位置を失わない）。
    ///
    /// 🔴 **つなぎ目は写真の id で探す**（2026-12-11 確かめ役。前は「前の最初の頁の枚数」で切っていて、新しい写真が増えると
    /// 最初の頁から押し出された写真が抜けた）。新しい最初の頁の最後の写真を前の並びで探し、その後ろだけをつなぐ。
    /// 見つからなければ（前の並びと重ならない）、新しい最初の頁だけにする（抜けた写真を、続きで読み直せる形に戻す）。
    /// 最初の頁で全部（`firstNext` が無い）なら、それだけ。重なった写真は1枚にする
    static func merged(first: [Photo], firstNext: String?, previous: [Photo], previousNext: String?)
        -> (photos: [Photo], next: String?) {
        guard firstNext != nil, let anchor = first.last?.id,
              let at = previous.firstIndex(where: { $0.id == anchor }) else { return (first, firstNext) }
        let rest = previous[previous.index(after: at)...]
        guard !rest.isEmpty else { return (first, firstNext) }
        var seen = Set(first.map(\.id))
        var joined = first
        for photo in rest where seen.insert(photo.id).inserted { joined.append(photo) }
        return (joined, previousNext)
    }
}

/// 写真の側の中身（会話の画面が持つ。札を替えても、読めた写真と見ていた位置を失わない）
@MainActor
final class GroupAlbumModel: ObservableObject {

    enum Phase: Equatable { case idle, loading, loaded, failed }

    @Published private(set) var phase: Phase = .idle
    /// 結んだアルバム（読めていなければ nil）
    @Published private(set) var albumId: String?
    /// 読んだ写真（新しい順・頁をつないだもの）
    @Published private(set) var photos: [Photo] = []
    /// 続きの頁の位置（写真の id・無ければ全部読んだ）
    @Published private(set) var next: String?
    @Published private(set) var loadingMore = false
    /// 続きの頁を読めなかった（格子の下に「もう一度」を出す。黙って止まると続きを読む道が引っぱるだけになる・2026-12-12）
    @Published private(set) var moreFailed = false
    /// 足したあとの一言（会話の画面が上に出す）
    @Published private(set) var notice: GroupConversationNotice?
    /// 見ていた写真（格子の `scrollPosition(id:)`）。札を替えて戻っても、この写真の所から見せる
    @Published var scrolledId: String?
    /// 札の右の数（見えている写真の数・全部を読めていなければ nil）。会話の画面は打つたびに描き直すので、
    /// そこで写真の並びを数え直さない（CLAUDE.md「描くたびに重い計算をしない」）。写真の側が見えている数を置く
    @Published private(set) var shownCount: Int?
    /// 最初の頁を読み終えた回数（読み直すたびに、下の `share` の札を決め直す合図。続きの頁では増やさない）
    @Published private(set) var loads = 0

    /// 仲間と同じ日に撮った自分の写真の札（`GroupPhotoShare`・2026-12-22）と、投稿の画面を開く口。
    /// 会話の画面はこれを見張らない（札が変わっても会話ごと描き直さない）
    let share = GroupPhotoShareModel()

    /// 開いた（札を押した・開き直した・引っぱった・もう一度）。まだ結んでいなければ、ここで作って結ぶ
    /// （**前からあるグループも初めての1回で**）。読めていれば中身を出したまま静かに読み直す
    func load(_ groupId: String, groups: GroupService) async {
        if albumId == nil && photos.isEmpty { phase = .loading }
        moreFailed = false
        do {
            var first = try await groups.album(groupId)
            if first.album == nil { first = try await groups.openAlbum(groupId) }
            let filled = try await self.filled(first, groupId: groupId, groups: groups)
            guard !Task.isCancelled else { return }
            show(filled)
        } catch {
            guard !Task.isCancelled else { return }
            // 一度写真を出せていれば中身を残す（圏外の間は「前に見た写真」を出す）。出せる写真が無いまま読めなかったら、
            // 「まだ写真がありません」ではなく失敗と「もう一度」（続きが残っているのに空と言わない・2026-12-11 確かめ役）
            phase = photos.isEmpty ? .failed : .loaded
        }
    }

    /// 下の端まで来た: 続きの頁を読む。続きは**手元の並びの最後の写真**より古いものから。
    /// 新しく並んだ写真が0枚（見せられない写真ばかり・重なりを除いたら0枚）なら、空の頁と同じく続けて読む（上限まで）
    func loadMore(_ groupId: String, groups: GroupService) async {
        guard next != nil, !loadingMore, phase == .loaded else { return }
        loadingMore = true
        moreFailed = false
        defer { loadingMore = false }
        var before = photos.last?.id ?? next
        for _ in 0...GroupAlbumRules.emptyPageFollowMax {
            guard let cursor = before else { break }
            let more: GroupAlbumPage
            do {
                more = try await groups.album(groupId, before: cursor)
            } catch {
                if !Task.isCancelled { moreFailed = true }
                break
            }
            guard more.album != nil else { break }
            var seen = Set(photos.map(\.id))
            let added = more.photos.filter { seen.insert($0.id).inserted }
            photos += added
            next = more.next
            // 次に読むのはサーバーが読み終えた位置から（同じ所を読み直さない）
            before = more.next
            if !added.isEmpty { break }
        }
        refreshCount()
    }

    /// 最初の頁が空（見せられない写真ばかり）で続きがあれば、見せる前に読み進める（上限まで）。
    /// 空のまま見せると「まだ写真がありません」で止まる（2026-12-11 確かめ役）。
    /// 空の頁のまま続きを読めなかったら投げる（呼ぶ側が失敗と「もう一度」を出す）
    func filled(_ first: GroupAlbumPage, groupId: String, groups: GroupService) async throws -> GroupAlbumPage {
        guard first.album != nil, first.photos.isEmpty, first.next != nil else { return first }
        var next = first.next
        var found: [Photo] = []
        for _ in 0..<GroupAlbumRules.emptyPageFollowMax {
            guard let before = next else { break }
            let more = try await groups.album(groupId, before: before)
            found = more.photos
            next = more.next
            if !found.isEmpty { break }
        }
        return GroupAlbumPage(album: first.album, photos: found, next: next, announcedCount: first.announcedCount)
    }

    /// 投稿の画面が全部を送り終えた: 上がった写真を1回だけ会話に知らせ、格子を読み直す
    func announce(_ saved: [Photo], groupId: String, groups: GroupService) async {
        let ids = GroupAlbumRules.announced(saved)
        guard !ids.isEmpty else { return }
        do {
            let first = try await groups.openAlbum(groupId, addedPhotoIds: ids)
            if let text = GroupAlbumRules.addedNotice(announcedCount: first.announcedCount) {
                notice = GroupConversationNotice(text: text)
            }
            show(try await filled(first, groupId: groupId, groups: groups))
        } catch {
            // 写真はもう足せている。格子だけ読み直す
            await load(groupId, groups: groups)
        }
    }

    private func show(_ first: GroupAlbumPage) {
        let joined = GroupAlbumRules.merged(first: first.photos, firstNext: first.next, previous: photos, previousNext: next)
        albumId = first.album?.id
        photos = joined.photos
        next = joined.next
        phase = .loaded
        loads += 1
        refreshCount()
    }

    private func refreshCount() {
        shownCount = albumId == nil || next != nil ? nil : photos.count
    }

    /// 写真の側が、この端末で落とした分（通報した写真・ブロックした人）を引いた数を置く。頁が残っていれば出さない
    func noteShown(_ count: Int) {
        let value: Int? = albumId == nil || next != nil ? nil : count
        if shownCount != value { shownCount = value }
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

/// 写真の側（共同アルバムの格子と、下の「写真を足す」）
struct GroupAlbumTab: View {

    let groupId: String
    /// 投稿の画面の「入れるアルバム」に出す名前（グループの名前）
    let title: String
    @ObservedObject var model: GroupAlbumModel
    /// 仲間と同じ日に撮った自分の写真の札（`GroupAlbumModel.share`）
    @ObservedObject private var share: GroupPhotoShareModel

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var hidden: ModerationStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 「写真」を開いたときの支度を済ませた（写真の詳細から戻っただけでは、見ている格子に触らない）
    @State private var appeared = false
    /// 見直している一冊。「N枚を載せる」で閉じきってから投稿の画面へ進むなら `picked`
    @State private var reviewing: LibraryTrip?
    @State private var picked: (ids: [String], trip: LibraryTrip)?

    init(groupId: String, title: String, model: GroupAlbumModel) {
        self.groupId = groupId
        self.title = title
        self.model = model
        share = model.share
    }

    /// 自分の写真（載せた写真を札から外すのに使う）
    private var readOwnPhotos: GroupPhotoShareModel.OwnPhotos {
        { [photos = environment.photos] in try? await photos.myPhotos() }
    }

    var body: some View {
        // 通報した写真・ブロックした人の写真は落とす（サーバーもブロックの間柄は外すが、この端末で今した分も）。描くたびに1回だけ
        let photos = hidden.visible(model.photos)
        VStack(spacing: 0) {
            if connectivity.isOffline {
                DMOfflineStrip(text: model.albumId == nil
                               ? L("圏外です。つながると写真を読み込みます", "You're offline. Photos will load once you reconnect.")
                               : L("前に見た写真だけを出しています", "Showing the photos you saw before"))
                    .padding(.top, JPSpace.xs)
            }
            content(photos)
        }
        // 主な操作は画面の下半分に（空のときも同じ帯・CLAUDE.md「直感的で簡単に」）
        .safeAreaInset(edge: .bottom) {
            if model.albumId != nil && model.phase == .loaded && share.isSettled {
                addButton(photos.isEmpty ? L("最初の写真を足す", "Add the first photo") : L("写真を足す", "Add photos"))
                    .jpBottomBar()
            }
        }
        .onAppear { opened(photos) }
        .onDisappear { share.left() }
        // 札を開くたびに読み直す（読めていれば中身を出したまま静かに）
        .task(id: groupId) {
            share.readOwnPhotos(readOwnPhotos)
            await model.load(groupId, groups: environment.groups)
        }
        .task(id: model.loads) {
            guard model.loads > 0 else { return }
            await share.refresh(load: model.loads, groupId: groupId, photos: hidden.visible(model.photos),
                                me: auth.userId, read: readOwnPhotos)
        }
        .onChange(of: photos.count, initial: true) { _, count in model.noteShown(count) }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, model.phase == .failed { Task { await model.load(groupId, groups: environment.groups) } }
        }
        .sheet(item: $share.upload) { uploadScreen($0) }
        // 見直しの画面が閉じきってから、選んだ写真を読んで投稿の画面を開く（ホームの旅の下書きと同じ順）
        .fullScreenCover(item: $reviewing, onDismiss: openPicked) { trip in
            TripDraftReviewView(trip: trip, name: title) { ids in picked = (ids, trip) }
        }
        // 外側に名前を付けない（中の格子と「写真を足す」の名前を上書きしてしまう・Mac run 2365 で格子が見つからなかった）
    }

    /// 「写真」を開いた（札を替えて戻った回も）。格子を初めて描く前に呼ばれる
    private func opened(_ photos: [Photo]) {
        guard !appeared else { return }
        appeared = true
        // いちばん上を見ていたなら、上の札ごと頭から見せる（最初の写真に合わせると札が隠れる）
        if let top = photos.first?.id, model.scrolledId == top { model.scrolledId = nil }
        share.opened()
    }

    private func openPicked() {
        guard let picked else { return }
        self.picked = nil
        share.open(picked.ids, of: picked.trip)
    }

    /// 投稿の画面（行き先はこのグループのアルバム）。札から来たときは、選んだ写真を並べて開く
    private func uploadScreen(_ upload: GroupPhotoShareModel.Upload) -> some View {
        NavigationStack {
            UploadView(initialPhotos: upload.photos,
                       startPrivate: DevelopTrips.uploadStartsPrivate(hasTripPhotos: !upload.photos.isEmpty,
                                                                   chosePublic: DevelopTrips.startsPublic),
                       openingNotice: upload.notice,
                       initialAlbum: model.albumId.map { Album(id: $0, title: title, createdAt: nil, memberCount: nil,
                                                               inviteToken: nil, inviteExpiresAt: nil) },
                       // マイページ・ホームにも先に並べる（ほかの投稿の入口と同じ）
                       onSaved: { TabRouter.shared.notePosted($0) },
                       // 全部を送り終えたときに1回だけ、会話に知らせる
                       onSubmitFinished: { [model, environment, groupId] saved in
                           model.share.posted(saved)
                           Task { await model.announce(saved, groupId: groupId, groups: environment.groups) }
                       })
        }
    }

    private var skeleton: some View {
        JPLoadingState(kind: .grid)
            .frame(maxHeight: .infinity, alignment: .top)
    }

    /// 仲間と同じ日に撮った自分の写真の札（格子と一緒に流れる）
    @ViewBuilder
    private var shareCard: some View {
        if let offer = share.offer {
            GroupPhotoShareCard(trip: offer.trip, step: share.step, limited: GroupPhotoShareModel.isLimited,
                                onChoose: { reviewing = offer.trip },
                                onRetry: { share.retry() },
                                onClose: {
                                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                        share.close(groupId: groupId, me: auth.userId)
                                    }
                                })
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.s)
                .padding(.bottom, JPSpace.xxs)
        }
    }

    @ViewBuilder
    private func content(_ photos: [Photo]) -> some View {
        switch model.phase {
        case .idle, .loading:
            skeleton
        case .failed:
            ScrollView {
                // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・`DMOfflineStrip.showsFailure`）
                if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                    ErrorBanner(title: L("写真を読み込めませんでした", "Couldn't load the photos"),
                                message: ErrorBanner.defaultMessage) {
                        Task { await model.load(groupId, groups: environment.groups) }
                    }
                    .padding(.top, JPSpace.emptyTop)
                }
            }
            .frame(maxHeight: .infinity)
        case .loaded:
            if !share.isSettled {
                skeleton
            } else if photos.isEmpty {
                ScrollView {
                    EmptyState(title: L("まだ写真がありません", "No photos yet"),
                               message: L("写真を足すと、みんなで見られます。",
                                          "Add your trip photos and everyone in the group can see them."))
                        .padding(.top, JPSpace.emptyTop)
                }
                .refreshable { await model.load(groupId, groups: environment.groups) }
                .frame(maxHeight: .infinity)
                .accessibilityIdentifier("group.photos.empty")
            } else {
                grid(photos)
            }
        }
    }

    /// 3 列・縦長 4:5・すき間 4・角なし（板の写真の格子）。押すと写真の詳細（保存の道は今の写真の詳細の決まりのまま）。
    /// 見ていた写真は `GroupAlbumModel.scrolledId` に覚え、札を替えて戻ってもそこから見せる（見えない格子を組んだまま置かない）
    private func grid(_ photos: [Photo]) -> some View {
        ScrollView {
            shareCard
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
                    .id(photo.id)
                    .onAppear {
                        if photo.id == photos.last?.id { Task { await model.loadMore(groupId, groups: environment.groups) } }
                    }
                }
            }
            .scrollTargetLayout()
            .photoZoomScope(photos)
            if model.loadingMore {
                ProgressView().padding(.vertical, JPSpace.m)
            } else if model.moreFailed {
                RetryButton(compact: true) { Task { await model.loadMore(groupId, groups: environment.groups) } }
                    .padding(.vertical, JPSpace.s)
            }
        }
        .scrollPosition(id: $model.scrolledId, anchor: .top)
        .refreshable {
            share.pulled()
            await model.load(groupId, groups: environment.groups)
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("group.photos.grid")
    }

    /// 写真の無い黒地の画面の主ボタン（真鍮の塗りに墨・板の案と「写真を追加で選ぶ」と同じ）。
    /// 上に「選んで足す」の札が出ている間は、線の副ボタンにする（主ボタンを2つ並べない・板 Tz1New）
    private func addButton(_ text: String) -> some View {
        Button { share.add() } label: {
            Label(text, systemImage: "photo.on.rectangle")
                .jpPillButton(share.offer == nil ? .accent : .outline, height: JPHeight.primaryButton)
        }
        .buttonStyle(.plain)
        .disabled(model.albumId == nil)
        .accessibilityIdentifier("group.photos.add")
    }
}
