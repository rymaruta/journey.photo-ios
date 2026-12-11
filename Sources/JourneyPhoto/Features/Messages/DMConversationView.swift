import SwiftUI
import UIKit

/// 1対1の会話（画面案「会話」「状態（会話）」・札 #505・2026-11-10）。
///
/// - 自分の吹き出しは白（広い面は白）、相手は surface-8。時刻は 12pt。既読・送信済みの表示は出さない
/// - 送る1通には鍵（`clientId`）を1回だけ付け、押し直しも同じ鍵で送る（サーバーが二重に入れない・`DMThreadLog`）
/// - 承認前（自分が始めた・相手がまだ話していない）は残りの通数を欄の上に。3通使い切ったら欄を止める
/// - URL を断られたら入力を残し、欄の上に理由（アイコン＋文・縁も赤。色だけにしない）
/// - リクエストとして届いた会話は、上に案内の帯（承認／削除）。返信した時点で承認になる
/// - 相手が退会: 過去のやりとりは読める。送信欄の代わりに理由と「会話を削除」
/// - ブロック中（した側）は「ブロックを解除」、された側・消えた会話は「この会話は表示できません」
/// - 圏外: 上に帯。送信は押せない。送れなかった1通は破線の縁＋「もう一度送る」
/// - 開いている間は `?since=` で読み直す（`DMRules.pollInterval`・前面にいる間だけ）
/// - **まだ会話が無い相手**（プロフィールの「メッセージ」・受信箱の「新しいメッセージ」から・2026-11-10 判断）は、
///   `GET` の 404 `notFound` を「これから始まる」と読み、空の会話の画面から1通目を送れる（サーバーは送れば会話を作る）。
///   欄の上には送る前に決まり（文字3通まで・リンク不可）を出す（`DMText.firstMessageNote`）
///
/// **2026-11-11 作り直し（札 #541・owner 承認の案C「黒塗りに真鍮の縁」）**:
/// - 自分の吹き出しは accent-soft の塗り＋真鍮 1pt の縁＋白の字（`DMBubbleColors`）。続けて送った吹き出しは付け根の側の角を
///   6 に詰めて1かたまりに（`DMText.joinsPrevious`）。最大幅は会話の幅の 78%（固定の 304 をやめた）
/// - 本文の URL は押せるリンク（真鍮の下線・`DMLinks`・開く先は Safari）。承認前は今までどおりサーバーが URL を断る
/// - 送った写真の札（`DMPhotoQuote`・幅 220 の 4:5・押すと写真の詳細）。ストーリーへの返信の写真は 104×138
/// - 送るボタンは真鍮の塗りに墨（板「写真の無い画面の主ボタン＝送信」・今までは白）。入力欄の縁は outline #666666
///   （白 20% は黒地 1.66:1 で部品の縁の 3:1 に届かなかった）。リクエストの帯の「承認」も真鍮の塗り・「削除」の縁は outline
/// - 日付の区切りは両側に細い線（白 8%）・見出しの顔 32（未見のストーリーは真鍮の輪）・名前 17
struct DMConversationView: View {

    let conversationId: String
    /// 会話を始める相手（プロフィール・新しいメッセージから）。**これがあるときだけ** 404 を空の会話として開く——
    /// 受信箱から開いた会話の 404 は今までどおり「表示できません」（消した・ブロックの関係）
    var startingWith: DMPeerSeed? = nil
    /// リクエストの一覧で「承認」を押して開いた（2026-11-16 判断・使い勝手の見直し A8）。開いたら帯を出さず、
    /// 読み終えたら書く欄にキーボードを出して「承認しました」を知らせる（`DMAcceptArrival`）
    var openedAfterAccept = false

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var store: DMInboxStore
    @EnvironmentObject private var wishlist: WishlistStore
    /// 読んだ会話の通知を通知センターから消す（2026-11-10 札 #505・`PushCenter.removeDelivered`）
    @EnvironmentObject private var push: PushCenter
    /// 前面で届いたこの会話の通知（帯を出さずに読み直す・`NotificationRouter.noteDMArrival`）
    @ObservedObject private var router = NotificationRouter.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Phase: Equatable {
        case loading
        case loaded
        case failed
        /// 404（消した・ブロックされた・ブロックした）。ブロックした側かは `hidden` で見分ける
        case unavailable
    }

    @State private var phase: Phase = .loading
    @State private var meta: DMConversation?
    @State private var log = DMThreadLog()
    /// 欄の文。**開いたときは、この会話の打ちかけの文から始める**（戻っても消さない・`TypingDrafts`・2026-11-30）
    @State private var draft = ""
    /// 欄の上の断りの文（URL・上限など）。次に打ち始めたら消す
    @State private var fieldError: String?
    /// 断られて欄に戻した本文。**戻したこと自体は「打ち始めた」に数えない**（2026-11-10 run 937 の数:
    /// 送った 1・断られた 1・断りの文が消えた 1——欄に戻した変化で、出したばかりの断りの文を消していた）
    @State private var restoredDraft: String?
    /// 送るために欄を空にした（その変化では打ちかけの文を忘れない・送れたときだけ忘れる・`TypingDrafts.fieldChanged`）
    @State private var clearedToSend = false
    @State private var working = false
    @State private var showDeleteConfirm = false
    @State private var showBlockConfirm = false
    @State private var showReport = false
    @State private var showProfile = false
    @State private var actionError: String?
    /// 「タップでストーリーを見る」で開いたストーリー（全画面）
    @State private var openedStory: Story?
    @State private var openingStory = false
    /// 写真の札を押して開いた写真（写真の詳細を積む）。一覧に無ければ開けない（単体の口は無い）
    @State private var openedPhoto: Photo?
    @State private var openedPhotoIsPublic = true
    @State private var openingPhoto = false
    /// 会話の幅（吹き出しの最大幅＝この 78%）
    @State private var threadWidth: CGFloat = 0
    /// 引用札の見せ方に使う時刻。**開いている間に期限が来たら進めて描き直す**（「タップで見る」を残さない）
    @State private var cardClock = Date()
    @FocusState private var fieldFocused: Bool
    /// この画面で承認した（帯の「承認」・一覧の「承認」から開いた）。**読み直しが古い `request` を返しても帯を戻さない**
    /// （承認の応答は通っている。一覧から開いた回は会話を読むのが承認の直後になる）
    @State private var acceptedHere = false
    /// 「承認しました」の知らせ（出すたびに id を替える・`DMActionToast.duration` で消す）
    @State private var acceptedNotice: UUID?
    /// 一覧の「承認」から開いた回の、欄へのキーボードと知らせを済ませたか（戻ってきた回にまた出さない）
    @State private var acceptArrivalDone = false
    /// まだ会話が無い（`startingWith` で開き、`GET` が 404 `notFound` だった）。1通目が通って会話を読めたら false
    @State private var isNew = false
    /// まだ会話を読めていない間に送れた通数（承認前の残りを、読めるまで手元で数える）
    @State private var newSent = 0
    /// UI テストのときだけ（`-JPPreviewDM`）: 送った・断られた・断りの文が消えた回数を見えない要素に出す（`dm.probe`）
    @State private var probe = (sends: 0, refusals: 0, errorCleared: 0)
    /// 同じく UI テストのときだけ（2026-11-16・86m5b の事実取り）: 読み直しの回数、取り消した通、読み直しで戻ってきた取り消した通の数、
    /// 取り消しの結果、いまの通の数
    @State private var unsendProbe = (polls: 0, unsent: [String](), readded: 0, outcome: "-")
    /// この会話から旅行プランを作る（2026-11-12・資料 2a の段①と段②・`DMTripViews.swift`）
    @StateObject private var trip = DMTripModel()
    @StateObject private var tripPlans = TripPlansModel()
    @State private var showTrip = false
    /// 文から撮影スポットを拾えなかった吹き出し（候補のシートを開く）
    @State private var tripCandidates: DMTripCandidateTarget?
    /// 候補を選んだ: シートが閉じ切ってから下書きを開く
    @State private var openTripAfterSheet = false
    /// 作る流れで保存したプラン。**板が閉じ切ってから積む**（`SavedSpotsMapView` と同じ）
    @State private var pendingTripId: String?
    @State private var createdTripId: String?
    /// 1対1に人を足す（2026-11-20・札 #582・案の推奨 C）: 選ぶ画面 → 相手と選んだ人でグループを作る → その会話を積む
    @State private var showAddPeople = false
    @State private var pickedGroup: GroupReady?
    @State private var openedGroup: GroupOpen?
    /// 欄の左の「＋」のトレイ（2026-12-11・札 #875・`DMAttach`）。開いている札と、札ごとの読み込み。
    /// 旅行プランは上の `tripPlans`（同じ一覧の口）を使う
    @State private var attachOpen = false
    @State private var attachTab: DMAttach.Tab = .photo
    @State private var attachPhotos: DMAttach.Load<Photo> = .loading
    @State private var attachSpots: DMAttach.Load<DMAttach.Spot> = .loading

    /// 受信箱の行（読み込む前の見出しの名前に使う）
    private var seed: DMThread? { store.inbox.items.first { $0.id == conversationId } }
    private var peerId: String? {
        meta?.peerId ?? seed?.peerId ?? startingWith?.id
            ?? auth.userId.flatMap { DMRules.peer(of: conversationId, me: $0) }
    }
    private var isDeletedPeer: Bool { meta?.deleted == true || seed?.isDeleted == true }
    private var peerName: String {
        DMText.name(rawPeerName, deleted: isDeletedPeer)
    }
    /// サーバーの表示名のまま（顔の頭文字のもと・`DMAvatar`）。退会した人は nil
    private var rawPeerName: String? {
        isDeletedPeer ? nil : (meta?.name ?? seed?.name ?? startingWith?.name)
    }
    private var username: String? {
        isDeletedPeer ? nil : (meta?.username ?? seed?.username ?? startingWith?.username)
    }
    /// 作ったプランを「[名前] と共有する」相手（2026-11-12・札 #553）。**承認済みの会話だけ**——承認前の
    /// リクエスト（受け取った側も送った側も）では出さない（サーバーも承認済みの会話の相手にしか共有させない）
    private var tripSharePeer: TripSharePeer? {
        // 旅行プランの入口（`tripOffered`）と同じく、受け取った承認前のリクエストでは出さない。加えて、自分が送って
        // まだ承認されていない会話でも出さない（サーバーが断る・`tripShare.ts` の `canShareDirectly`）
        guard tripOffered, let peerId, !isNew, !isDeletedPeer, meta?.state == .inbox, remaining == nil else { return nil }
        return TripSharePeer(id: peerId, name: peerName)
    }

    /// 相手からのリクエスト（自分が受け取った・まだ承認していない）
    private var isIncomingRequest: Bool {
        DMAcceptArrival.showsRequestBand(state: meta?.state ?? seed?.state, acceptedHere: acceptedHere,
                                         openedAfterAccept: openedAfterAccept)
    }
    /// 旅行プランの入口（帯・長押しの「旅行プランに入れる」・索引の読み込み）を出すか。
    /// **承認前のリクエストには出さない**（2026-11-12 確かめ役の指摘・まだ話していない相手の写真や文を集めない）
    private var tripOffered: Bool { !isIncomingRequest }
    /// 承認前の残り（自分が始めて、相手がまだ話していない間だけ）。まだ会話が無い間は手元で数える
    private var remaining: Int? {
        isNew ? max(0, DMRules.requestLimit - newSent) : meta?.requestRemaining
    }
    private var canSend: Bool {
        phase == .loaded && !isDeletedPeer && (meta?.canSend ?? true) && remaining != 0
    }
    /// 「＋」を押せるか（承認前は押せない・`DMAttach.canAttach`）
    private var canAttach: Bool {
        DMAttach.canAttach(canSend: canSend, isNew: isNew, remaining: remaining)
    }
    /// 写真の札から写真の詳細を積んでいるか（戻ったら開いた写真を外す）
    private var photoIsOpen: Binding<Bool> {
        Binding(get: { openedPhoto != nil }, set: { open in
            if !open { openedPhoto = nil }
        })
    }
    private var iBlockedPeer: Bool { peerId.map { hidden.blockedUserIds.contains($0) } ?? false }
    /// 「人を足す」を出すか。**グループの口があるサーバーで、承認済みの会話だけ**（承認前のリクエスト・退会した相手・
    /// まだ会話が無い相手には出さない・2026-11-20 判断）
    private var canAddPeople: Bool {
        mayAddPeople && peerId.map { store.mutual.status(of: $0) == .yes } == true
    }

    /// 相互フォローを読む前の条件（読むかどうかもこれで決める）。2026-11-20 owner 判断: 相手と相互フォローでなければ
    /// 「人を足す」を出さない（分からない間も出さない）
    private var mayAddPeople: Bool {
        store.groupsAvailable && peerId != nil && !isNew && !isDeletedPeer && !iBlockedPeer
            && meta?.state == .inbox && remaining == nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if connectivity.isOffline && phase != .unavailable {
                DMOfflineStrip(text: L("圏外です。つながると送れます", "You're offline. You can send once you reconnect."))
                    .padding(.top, JPSpace.xs)
            }
            switch phase {
            case .loading:
                ScrollView { JPLoadingState(kind: .bubbles).padding(.horizontal, JPSpace.gutter) }
                    .frame(maxHeight: .infinity)
                composer.disabled(true)
            case .failed:
                ScrollView {
                    // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・つながったら読み直す・`DMOfflineStrip.showsFailure`）
                    if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                        ErrorBanner(title: L("会話を読み込めませんでした", "Couldn't load the conversation"),
                                    message: DMText.loadFailedMessage) {
                            Task { await load() }
                        }
                        .padding(.top, JPSpace.emptyTop)
                    }
                }
            case .unavailable:
                unavailableState
            case .loaded:
                if isIncomingRequest { requestBand }
                thread
                // 場所が1つでも出た会話にだけ（リクエストの帯と重ねない・送れない会話にも出す——読めた写真から作れる）
                if tripOffered, !tripFound.isEmpty {
                    DMTripBand(count: tripFound.count) { showTrip = true }
                }
                if attachOpen && canAttach {
                    attachTray.transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
                footer
            }
        }
        // 承認した直後の知らせ（上に出す。下は書く欄とキーボード・2026-11-16 判断 A8・模型 MBEk の A8）
        .overlay(alignment: .top) {
            if let acceptedNotice {
                DMActionToast(text: DMText.acceptedNotice)
                    .padding(.top, JPSpace.xs)
                    .transition(.opacity)
                    .accessibilityIdentifier("dm.acceptedNotice")
                    .task(id: acceptedNotice) {
                        try? await Task.sleep(for: DMActionToast.duration)
                        if !Task.isCancelled, self.acceptedNotice == acceptedNotice { self.acceptedNotice = nil }
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if PreviewSession.dm {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .accessibilityIdentifier("dm.probe")
                    .accessibilityValue("sends=\(probe.sends) refusals=\(probe.refusals) errorCleared=\(probe.errorCleared)"
                                        + " polls=\(unsendProbe.polls) unsent=\(unsendProbe.unsent.joined(separator: "+"))"
                                        + " readded=\(unsendProbe.readded) outcome=\(unsendProbe.outcome) count=\(log.messages.count)")
            }
        }
        .webScreen()
        .navigationTitle(peerName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header }
            ToolbarItem(placement: .topBarTrailing) {
                // まだ会話が無い間は出さない（通報・削除する会話が無い）
                if phase == .loaded && !isNew { moreMenu }
            }
        }
        .navigationDestination(isPresented: $showProfile) {
            if let peerId { UserProfileView(userId: peerId, fromConversation: true) }
        }
        .navigationDestination(isPresented: photoIsOpen) {
            if let openedPhoto { PhotoDetailView(photo: openedPhoto, fromPublicFeed: openedPhotoIsPublic) }
        }
        .navigationDestination(item: $createdTripId) { planId in
            TripPlanDetailView(planId: planId, model: tripPlans, sharePeer: tripSharePeer)
        }
        .navigationDestination(item: $openedGroup) { open in
            GroupConversationView(groupId: open.groupId, seed: open.seed, notice: open.notice, onLeft: { openedGroup = nil })
        }
        .sheet(isPresented: $showAddPeople, onDismiss: {
            guard let ready = pickedGroup else { return }
            pickedGroup = nil
            openedGroup = GroupOpen.created(ready)
            Task { await store.refreshGroups(service: environment.groups, owner: auth.userId) }
        }) {
            NavigationStack {
                if let peerId {
                    DMNewMessageView(mode: .extend(peer: DMPeerSeed(id: peerId, name: peerName, username: username)),
                                     onPick: { _ in },
                                     onGroup: { ready in
                                         pickedGroup = ready
                                         showAddPeople = false
                                     })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showTrip, onDismiss: {
            guard let planId = pendingTripId else { return }
            pendingTripId = nil
            createdTripId = planId
        }) {
            DMTripCreateView(peerName: peerName, found: tripFound, plans: tripPlans) { planId in
                pendingTripId = planId
                showTrip = false
            }
        }
        .sheet(item: $tripCandidates, onDismiss: {
            if openTripAfterSheet {
                openTripAfterSheet = false
                showTrip = true
            }
        }) { target in
            DMTripCandidatesSheet(text: target.text, trip: trip, near: tripFound.compactMap(\.place.coords).first) { spot in
                trip.add([spot], source: .picked)
                openTripAfterSheet = true
                tripCandidates = nil
            }
        }
        // 写真の撮影地を撮影スポットに当てる索引と、座標を引く公開の写真（写真のある会話だけ・控えを使う口）
        // 読めなかった回は、電波が戻ったら読み直す（id に圏外かどうかを入れる）
        .task(id: "\(tripOffered && log.messages.contains(where: \.hasPhoto))#\(connectivity.isOffline)") {
            if tripOffered, log.messages.contains(where: \.hasPhoto) { await trip.load(environment: environment) }
        }
        // 相互フォローを読む（「人を足す」を出すか。控えが新しければ読まない）
        .task(id: "\(conversationId)#\(mayAddPeople)") {
            if mayAddPeople { await store.refreshMutual(social: environment.social, owner: auth.userId) }
        }
        .task(id: conversationId) {
            await load()
            // 一覧の「承認」から開いた: 読めたら欄にキーボードと知らせ（一度だけ・2026-11-16 判断 A8）
            if DMAcceptArrival.focusesOnOpen(openedAfterAccept: openedAfterAccept, done: acceptArrivalDone,
                                             loaded: phase == .loaded) {
                acceptArrivalDone = true
                arriveAccepted()
            }
        }
        // 開いている間だけ読み直す（前面・電波あり）
        .task(id: "\(conversationId)#\(scenePhase == .active)") { await poll() }
        // 引用札の期限が来たら描き直す（`since` の読み直しでは古い通の札は届き直さない・2026-11-10 再確認の指摘）
        .task(id: DMStoryCardState.nextExpiry(log.messages, after: cardClock)) {
            guard let at = DMStoryCardState.nextExpiry(log.messages, after: cardClock) else { return }
            try? await Task.sleep(for: .seconds(max(0, at.timeIntervalSinceNow) + 1))
            if !Task.isCancelled { cardClock = Date() }
        }
        // 開いている会話を知らせる（この会話の通知は前面で帯を出さない）
        .onAppear { router.conversationOpened(conversationId) }
        // 打ちかけの文を欄に戻す（会話から戻って開き直したとき。積んだ画面から戻っただけなら欄はそのまま）
        .onAppear { if draft.isEmpty { draft = TypingDrafts.recalled(.dm(conversationId)) } }
        .onDisappear { router.conversationClosed(conversationId) }
        // この会話の通知が前面で届いた: 10秒を待たずに読み直す
        .onChange(of: router.dmArrival) { _, arrival in
            guard arrival.conversationId == conversationId, phase == .loaded else { return }
            Task { await refreshSince() }
        }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, phase == .failed { Task { await load() } }
        }
        // 欄を押して打ち始めたら「＋」のトレイは閉じる（キーボードと重ねない）
        .onChange(of: fieldFocused) { _, focused in if focused { setAttachOpen(false) } }
        .onChange(of: draft) { old, new in
            let kept = PostLimits.limited(old: old, new: new, limit: DMRules.textMax)
            if kept != new { draft = kept }
            // 打ちかけの文を覚える。送るために空にした回は忘れない（送れたら `deliver` が忘れる）
            TypingDrafts.fieldChanged(kept, on: .dm(conversationId), clearedToSend: clearedToSend)
            clearedToSend = false
            if new == restoredDraft { return }
            restoredDraft = nil
            if fieldError != nil, !new.isEmpty, new != old {
                fieldError = nil
                probe.errorCleared += 1
            }
        }
        .dmDeleteConfirm(isPresented: $showDeleteConfirm) { Task { await removeConversation() } }
        .alert(BlockConfirmationText.title(peerName), isPresented: $showBlockConfirm) {
            Button(L("ブロック", "Block"), role: .destructive) { Task { await block() } }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(BlockConfirmationText.message)
        }
        .fullScreenCover(item: $openedStory) { story in
            StoryViewerView(stories: [story], startIndex: 0, viewerId: auth.userId)
        }
        .sheet(isPresented: $showReport, onDismiss: afterReport) {
            ReportSheet(photoId: "", ownerId: peerId,
                        conversation: ReportSheet.Conversation(id: conversationId, name: peerName))
        }
    }

    // MARK: - 見出し

    /// 顔 32（未見のストーリーは真鍮の輪・押すとストーリー）・名前 17・@ユーザー名 12（2026-11-11 案C）。
    /// 名前を押すと相手のプロフィール（退会した人は行かない）。顔と名前は別のボタン（ボタンの中にボタンを入れない）
    private var header: some View {
        HStack(spacing: 6) {
            if let peerId {
                DMStoryFace(userId: peerId, deleted: isDeletedPeer, name: peerName, faceName: rawPeerName, username: username,
                            size: DMLook.headerAvatar) {
                    if !isDeletedPeer { showProfile = true }
                }
            }
            headerName
        }
    }

    private var headerName: some View {
        Button {
            if !isDeletedPeer, peerId != nil { showProfile = true }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(peerName)
                        .font(JPFont.headline)
                        .foregroundStyle(isDeletedPeer ? WebTheme.text3 : WebTheme.text)
                        .lineLimit(1)
                    if let username {
                        Text("@\(username)")
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDeletedPeer)
        .accessibilityLabel(isDeletedPeer ? peerName : L("\(peerName) のプロフィール", "\(peerName)'s profile"))
        .accessibilityIdentifier("dm.header")
    }

    /// 「…」: 相手のプロフィール／通報／ブロック／会話を削除（破壊的な2つは系統の赤）
    private var moreMenu: some View {
        Menu {
            if canAddPeople {
                // 1対1に人を足すとグループになる（この会話はそのまま残る・2026-11-20 判断）
                Button { showAddPeople = true } label: { Label(L("人を足す", "Add people"), systemImage: "person.badge.plus") }
                    .accessibilityIdentifier("dm.addPeople")
            }
            if !isDeletedPeer {
                Button { showProfile = true } label: { Label(L("相手のプロフィール", "View profile"), systemImage: "person") }
            }
            Button { showReport = true } label: { Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol) }
            if !isDeletedPeer {
                Button(role: .destructive) { showBlockConfirm = true } label: {
                    Label(L("ブロック", "Block"), systemImage: "hand.raised")
                }
            }
            Button(role: .destructive) { showDeleteConfirm = true } label: {
                Label(DMText.deleteConversation, systemImage: "trash")
            }
        } label: {
            Image(systemName: "ellipsis").webToolbarIcon().appHeaderHitArea()
        }
        .accessibilityLabel(L("その他の操作", "More"))
        .accessibilityIdentifier("dm.more")
    }

    // MARK: - 中身

    /// リクエストの会話の案内の帯（画面案: 真鍮 8% の地・承認／削除）
    private var requestBand: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Text(L("\(peerName)さんからのリクエストです。返信すると承認したことになり、受信箱に移ります。",
                   "\(peerName) sent you a request. Reply to accept it and move it to your inbox."))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: JPSpace.xs) {
                Button { Task { await accept() } } label: {
                    // 写真の無い画面の主ボタン＝真鍮の塗りに墨（7.11:1・2026-11-11 案C。今までは白）
                    Text(L("承認", "Accept"))
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accentText)
                        .padding(.horizontal, 18)
                        .frame(height: JPHeight.inlineButton)
                        .background(WebTheme.accentFill, in: Capsule())
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.band.accept")
                Button { Task { await declineRequest() } } label: {
                    // 縁は outline（帯の地に 3:1 以上。白 28% は 2.45:1 で部品の縁に届かなかった）
                    Text(Labels.Common.delete)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .padding(.horizontal, 18)
                        .frame(height: JPHeight.inlineButton)
                        .overlay(Capsule().strokeBorder(WebTheme.outline, lineWidth: JPStroke.hairline))
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.band.decline")
            }
            .disabled(working || connectivity.isOffline)
        }
        .padding(.horizontal, 14)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.accent.opacity(DMLook.requestBandAccentOpacity), in: RoundedRectangle(cornerRadius: JPRadius.m))
        .padding(.horizontal, JPSpace.gutter)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dm.requestBand")
    }

    private var thread: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if isNew && log.messages.isEmpty && log.outgoing.isEmpty { newIntro }
                    let messages = log.messages
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        let next = index + 1 < messages.count ? messages[index + 1] : nil
                        if DMText.startsDay(current: message, previous: previous),
                           let date = ServerDate.parse(message.t) {
                            DMDayDivider(text: DMText.dayLabel(date))
                        }
                        if message.isStoryReply { unsendMenu(storyCard(for: message), for: message) }
                        if message.hasPhoto { photoCard(for: message) }
                        // 撮影スポットの頁のリンクは札にする（1.1.83・資料⑤・`DMSpotShare`）。吹き出しには残りの文だけ
                        let spotSlug = message.hasPhoto ? nil
                            : DMSpotShare.slug(in: message.text, siteBase: AppConfig.siteBaseURL)
                        if let spotSlug {
                            // 札が作れなかったときは拾ったリンクだけを出す（文全体は下の吹き出しに残る）
                            DMSpotCard(slug: spotSlug, mine: message.mine,
                                       fallback: DMSpotShare.link(in: message.text, siteBase: AppConfig.siteBaseURL)
                                           ?? message.text)
                        }
                        let time = DMText.timeLabel(current: message, next: next)
                        if let text = spotSlug == nil ? message.bubbleText
                            : DMSpotShare.remainder(message.text, siteBase: AppConfig.siteBaseURL) {
                            DMBubble(text: text, mine: message.mine, time: time,
                                     joinsPrevious: DMText.joinsPrevious(current: message, previous: previous),
                                     maxWidth: DMLook.bubbleMaxWidth(container: threadWidth))
                                .contextMenu { bubbleMenu(message, text: text) }
                                .id(message.id)
                        } else if let time {
                            // 写真だけの通は吹き出しを出さず、時刻だけ写真の下に
                            DMTimeLabel(text: time, mine: message.mine).id(message.id)
                        } else {
                            Color.clear.frame(height: 0).id(message.id)
                        }
                    }
                    ForEach(log.outgoing) { item in
                        outgoingRow(item).id(item.clientId)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomId)
                }
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xxs)
                .padding(.bottom, JPSpace.s)
            }
            .scrollDismissesKeyboard(.interactively)
            // 吹き出しの最大幅（会話の幅の 78%）のために幅を読む
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { width in
                threadWidth = width
            }
            .onAppear { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            // 「＋」のトレイで会話が縮んでも、最後の通を見せたままにする（模型: 会話が上へ押し上がる）
            .onChange(of: attachOpen) { _, _ in proxy.scrollTo(Self.bottomId, anchor: .bottom) }
            .onChange(of: log.messages.count + log.outgoing.count) { old, new in
                // 通が減ったとき（送信の取り消し）は動きを付けずに送る（`DMBottomScroll`・2026-11-18 判断）
                if DMBottomScroll.animates(from: old, to: new) {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
                } else {
                    proxy.scrollTo(Self.bottomId, anchor: .bottom)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("dm.conversation")
    }

    private static let bottomId = "dm.bottom"

    // MARK: - 旅行プラン（2026-11-12・資料 2a）

    /// 下書きに出す場所（写真が先・吹き出しから入れた場所が後）
    private var tripFound: [DMTripPlaces.Found] {
        trip.places(log.messages, blocked: hidden.blockedUserIds)
    }

    /// 吹き出しの長押し（段②）: 「旅行プランに入れる」と「コピー」。自分の通には「送信を取り消す」（2026-11-12）
    @ViewBuilder
    private func bubbleMenu(_ message: DMMessage, text: String) -> some View {
        if tripOffered {
            Button { Task { await addToTrip(text) } } label: {
                Label(L("旅行プランに入れる", "Add to a trip"), systemImage: "plus")
            }
        }
        Button { UIPasteboard.general.string = text } label: {
            Label(L("コピー", "Copy"), systemImage: "doc.on.doc")
        }
        if message.mine { unsendButton(message) }
    }

    /// 「送信を取り消す」（2026-11-12・owner の要望）。**確かめのダイアログは出さない**——押したらすぐ消え、
    /// 文字だけの通は文を入力欄に戻す（`DMUnsend`）。メニューの末尾に置く（よく使うコピーを先に）
    private func unsendButton(_ message: DMMessage) -> some View {
        Button { Task { await unsend(message) } } label: {
            Label(L("送信を取り消す", "Unsend"), systemImage: "arrow.uturn.backward")
        }
        .accessibilityIdentifier("dm.unsend")
    }

    /// 写真・ストーリーへの返信の札の長押し。**自分の通にだけ**メニューを付ける（相手の札は今までどおり押すだけ）
    @ViewBuilder
    private func unsendMenu<Content: View>(_ content: Content, for message: DMMessage) -> some View {
        if message.mine {
            content.contextMenu { unsendButton(message) }
        } else {
            content
        }
    }

    /// 文の中の撮影スポットを索引で拾って下書きに入れ、下書きを開く。拾えなければ候補のシート
    private func addToTrip(_ text: String) async {
        guard tripOffered else { return }
        await trip.load(environment: environment)
        let spots = trip.spots(in: text)
        if spots.isEmpty {
            tripCandidates = DMTripCandidateTarget(text: text)
        } else {
            trip.add(spots, source: .text)
            showTrip = true
        }
    }

    /// まだ会話が無い相手の、空の会話の上（2026-11-10 判断・板の人の行と同じ並び: 顔 64・名前 17・@ユーザー名 12）。
    /// 写真の無い画面なので、字は白と text-3 だけ（真鍮の合図は置かない）
    private var newIntro: some View {
        VStack(spacing: JPSpace.xs) {
            if let peerId {
                DMAvatar(userId: peerId, name: rawPeerName, username: username, size: DMLook.newIntroAvatar)
            }
            VStack(spacing: 2) {
                Text(peerName)
                    .font(JPFont.headline)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.center)
                if let username {
                    Text("@\(username)")
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
            }
            Text(L("まだメッセージはありません", "No messages yet"))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .padding(.top, JPSpace.xxs)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, JPSpace.section)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("dm.newIntro")
    }

    /// ストーリーへの返信の引用札（画面案「会話」: 止め絵＋「[名前] さんのストーリー」＋「タップでストーリーを見る」、
    /// 終わっていれば破線の枠＋「ストーリーは終了しました」）。札の中身が分からない通（古い通・口が古い）は
    /// 枠だけ出し、「終了」とは言い切らない（`DMStoryCardState`）
    @ViewBuilder
    private func storyCard(for message: DMMessage) -> some View {
        let state = DMStoryCardState.of(message, now: cardClock)
        if let storyId = state.liveStoryId {
            Button { Task { await openStory(storyId) } } label: { storyCardFace(message, state: state) }
                .buttonStyle(.plain)
                .disabled(openingStory)
                .accessibilityHint(L("ストーリーを開きます", "Opens the story"))
                .accessibilityIdentifier("dm.storyCard.live")
        } else {
            storyCardFace(message, state: state)
        }
    }

    /// 2026-11-11 案C: 眉ラベル（黒地の上なので真鍮）の下に、写真を 104×138（角 14）で大きく。写真の上の名前は白。
    /// 終わった・分からないは破線の枠（終わったときだけ「ストーリーは終了しました」）
    private func storyCardFace(_ message: DMMessage, state: DMStoryCardState) -> some View {
        let owner = message.mine ? peerName : L("あなた", "You")
        return VStack(alignment: message.mine ? .trailing : .leading, spacing: 6) {
            Text(eyebrow: L("ストーリーへの返信", "STORY REPLY"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            storyThumb(state, owner: owner)
                .frame(width: DMLook.storyThumbWidth,
                       height: state.liveStoryId != nil ? DMLook.storyThumbHeight : 72)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .frame(maxWidth: .infinity, alignment: message.mine ? .trailing : .leading)
        .padding(.top, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DMText.storyCardSpoken(owner: owner, mine: message.mine, state: state))
    }

    /// 札の絵（見られる写真は止め絵＋下に持ち主の名前（白）・動画は再生の印・終わった／分からないは破線の枠）
    @ViewBuilder
    private func storyThumb(_ state: DMStoryCardState, owner: String) -> some View {
        switch state {
        case .live(_, let image, _):
            ZStack(alignment: .bottomLeading) {
                if let image {
                    RemoteImage(url: image)
                } else {
                    WebTheme.surface4
                    Image(systemName: "play.fill")
                        .font(JPFont.headline)
                        .foregroundStyle(WebTheme.foreground)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
                Text(owner)
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                    .padding(JPSpace.xs)
            }
        case .ended:
            RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .overlay(
                    Text(DMText.storyEnded)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .multilineTextAlignment(.center)
                        .padding(6)
                        .accessibilityIdentifier("dm.storyCard.ended")
                )
        case .unknown, .none:
            RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(WebTheme.outline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .overlay(Image(systemName: "circle.dashed").font(JPFont.footnote).foregroundStyle(WebTheme.text3))
        }
    }

    // MARK: - 送った写真（2026-11-11・札 #541）

    /// 送った写真の札（`DMPhotoCard`・グループの会話と同じ部品）。自分の通にだけ「送信を取り消す」の長押し
    private func photoCard(for message: DMMessage) -> some View {
        DMPhotoCard(message: message, blocked: hidden.blockedUserIds, opening: openingPhoto, menuEnabled: message.mine,
                    onOpen: { quote in Task { await openPhoto(quote) } },
                    menu: { unsendButton(message) })
    }

    /// 写真の札を押した: 写真を探して詳細を積む（`DMPhotoOpen`）。どこにも無ければ開けないと言う
    private func openPhoto(_ quote: DMPhotoQuote) async {
        guard !openingPhoto else { return }
        openingPhoto = true
        defer { openingPhoto = false }
        if let found = await DMPhotoOpen.find(quote, environment: environment, me: auth.userId) {
            openedPhotoIsPublic = found.isPublic
            openedPhoto = found.photo
        } else {
            actionError = DMPhotoOpen.notFoundMessage
        }
    }

    /// 「タップでストーリーを見る」: ストーリーの一覧（`GET /stories`）からその1本を探して開く（単体の口は無い）。
    /// 一覧に無ければ（見られなくなった・終わった）札を「終了」に倒す
    private func openStory(_ storyId: String) async {
        guard !openingStory else { return }
        openingStory = true
        defer { openingStory = false }
        guard let stories = try? await environment.stories.list() else {
            actionError = L("ストーリーを開けませんでした", "Couldn't open the story")
            return
        }
        if let found = stories.first(where: { $0.id == storyId }) {
            openedStory = found
        } else {
            log.markStoryEnded(storyId)
        }
    }

    // MARK: - 下（送信欄・退会の理由）

    @ViewBuilder
    private var footer: some View {
        if isDeletedPeer {
            VStack(spacing: JPSpace.xs) {
                Text(L("このユーザーは退会したため、メッセージを送れません。",
                       "This user has deleted their account, so you can't send messages."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                // 2026-11-14 判断（前回の点検の残り・板「危険の色は danger #F0565A（削除、通報）」）: 危険の線のボタン
                // （`JPOutlineTone.danger`）。前は白の線のボタンで、消す操作に見えなかった。確かめのダイアログは今のまま。
                // 2026-11-21 判断（札 #679）: 線から赤の塗りに白の字へ（iOS のふつうの「削除」・アプリ全体でそろえた）
                Button { showDeleteConfirm = true } label: {
                    Text(L("会話を削除", "Delete conversation")).jpOutlineButton(.regular, tone: .danger, fullWidth: true)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dm.deleted.remove")
            }
            .jpBottomBar()
        } else {
            composer
        }
    }

    /// 送信欄（画面案: 欄 44・送る丸 44。承認前の残り・断りの文は欄の上）。形はグループの会話と同じ部品（`DMComposer`）
    private var composer: some View {
        DMComposer(draft: $draft, focus: $fieldFocused, canType: canSend, sendEnabled: sendEnabled,
                   hasError: fieldError != nil,
                   fieldLabel: remaining == 0 ? L("承認されるまで送れません", "You can't send until they accept")
                                              : L("\(peerName)さんへのメッセージ", "Message to \(peerName)"),
                   attach: DMComposerAttach(open: attachOpen && canAttach, enabled: canAttach,
                                            toggle: { setAttachOpen(!attachOpen) }),
                   onSend: { Task { await send() } }) {
            if let actionError {
                noteRow(actionError, error: true)
            }
            if let fieldError {
                noteRow(fieldError, error: true)
                    .accessibilityIdentifier("dm.fieldError")
            } else if isNew && newSent == 0 {
                // 1通目を送る前に決まりを言う（通数とリンク・2026-11-10 判断）
                noteRow(DMText.firstMessageNote(name: peerName), error: false)
                    .accessibilityIdentifier("dm.firstNote")
            } else if let note = DMText.requestNote(name: peerName, remaining: remaining) {
                noteRow(note, error: false)
                    .accessibilityIdentifier("dm.requestNote")
            }
            // 2026-11-16 判断（A8）: 受け取ったリクエストの「返信すると承認されます」は欄の上に出さない。
            // 同じことを上の帯（`requestBand`）が言っていて、2回出ていた
        }
    }

    private var sendEnabled: Bool {
        canSend && !connectivity.isOffline && !log.isSending
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 「＋」（2026-12-11・札 #875・`DMAttach`）

    /// 下から出るトレイ。開いた札を読み（初めて開いたときだけ）、押したらすぐ送って閉じる
    private var attachTray: some View {
        DMAttachTray(tab: $attachTab, photos: attachPhotos, spots: attachSpots, plans: attachPlans,
                     enabled: !connectivity.isOffline,
                     onRetry: { tab in Task { await loadAttach(tab, force: true) } },
                     onPost: {
                         setAttachOpen(false)
                         TabRouter.shared.openPost(.photo)
                     },
                     onPickPhoto: { photo in Task { await sendAttached(photo: photo) } },
                     onPickSpot: { spot in Task { await sendAttached(spot: spot) } },
                     onPickPlan: { plan in Task { await sendAttached(plan: plan) } })
            .task(id: attachTab) { await loadAttach(attachTab) }
    }

    /// 旅行プランの札の中身（一覧の口は旅行プランを作る流れと同じ `tripPlans`）。読めた分があれば失敗でも出す
    private var attachPlans: DMAttach.Load<TripPlan> {
        let mine = DMAttach.plans(tripPlans.plans, me: auth.userId)
        switch tripPlans.status {
        case .loaded: return .loaded(mine)
        case .loading: return mine.isEmpty ? .loading : .loaded(mine)
        case .failed: return mine.isEmpty ? .failed : .loaded(mine)
        }
    }

    private func setAttachOpen(_ open: Bool) {
        guard open != attachOpen else { return }
        if open { fieldFocused = false }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { attachOpen = open }
    }

    /// 札の中身を読む。**読めた分は読み直しの間も出したまま**（`force` は「もう一度」）
    private func loadAttach(_ tab: DMAttach.Tab, force: Bool = false) async {
        switch tab {
        case .photo:
            guard force || attachPhotos.items == nil else { return }
            if attachPhotos.items == nil { attachPhotos = .loading }
            let mine = await ProfileImageFromPhoto.myPhotos(environment: environment)
            if let mine {
                attachPhotos = .loaded(DMAttach.photos(mine))
            } else if attachPhotos.items == nil {
                attachPhotos = .failed
            }
        case .wish:
            guard force || attachSpots.items == nil else { return }
            if attachSpots.items == nil { attachSpots = .loading }
            let index = try? await environment.spots.fetchIndex()
            if let index {
                attachSpots = .loaded(DMAttach.spots(keys: wishlist.spotIds, index: index, siteBase: AppConfig.siteBaseURL))
            } else if attachSpots.items == nil {
                attachSpots = .failed
            }
        case .plan:
            guard force || tripPlans.status != .loaded else { return }
            await tripPlans.load(environment: environment)
        }
    }

    /// 送り始める前のそろえ（押せるか・トレイを閉じる・前の断りの文を消す）
    private func beginAttached(text: String, photo: DMPhotoQuote? = nil) -> String? {
        guard canAttach, !connectivity.isOffline else { return nil }
        let clientId = DMRules.newClientId()
        guard log.begin(text: text, clientId: clientId, attached: true, photo: photo) else { return nil }
        actionError = nil
        setAttachOpen(false)
        return clientId
    }

    /// 自分の写真を1枚送る（写真の引用・送った直後から札を出す）
    private func sendAttached(photo: Photo) async {
        guard let clientId = beginAttached(text: "", photo: DMAttach.photoQuote(photo, me: auth.userId)) else { return }
        await deliver(text: "", clientId: clientId, photoId: photo.id)
    }

    /// 行きたい場所の観光スポットを送る（頁のリンクだけの文・会話では札になる・`DMSpotShare`）
    private func sendAttached(spot: DMAttach.Spot) async {
        let text = DMSpotShare.message(pageURL: spot.pageURL)
        guard let clientId = beginAttached(text: text) else { return }
        await deliver(text: text, clientId: clientId)
    }

    /// 旅行プランを送る: 相手を仲間に入れ（今の共有の口）、会話にも1通で知らせる。
    /// 共有を断られたら知らせの1通は送らない（欄の上に訳）
    private func sendAttached(plan: TripPlan) async {
        guard let peerId else { return }
        let text = DMAttach.planMessage(plan)
        guard let clientId = beginAttached(text: text) else { return }
        do {
            _ = try await environment.tripShare.share(planId: plan.planId, with: peerId)
        } catch {
            _ = log.withdraw(clientId)
            actionError = (error as? LocalizedError)?.errorDescription
                ?? L("旅行プランを共有できませんでした", "Couldn't share the trip")
            return
        }
        await deliver(text: text, clientId: clientId)
    }

    /// 送っている・送れなかった1通。「＋」の写真と観光スポットは札で出す（答えが来たら同じ形の札に置き換わる）
    @ViewBuilder
    private func outgoingRow(_ item: DMOutgoing) -> some View {
        if let photo = item.photo {
            VStack(alignment: .trailing, spacing: 2) {
                DMPhotoCard(message: DMMessage(id: item.clientId, from: auth.userId ?? "", mine: true, text: "", t: "",
                                               photoId: photo.id, photoOnly: true, photo: photo),
                            blocked: [], opening: true, onOpen: { _ in }, menu: { EmptyView() })
                    .opacity(item.phase == .sending ? 0.6 : 1)
                DMOutgoingStatus(phase: item.phase, onRetry: { Task { await retry(item.clientId) } })
            }
        } else if item.attached, let slug = DMSpotShare.slug(in: item.text, siteBase: AppConfig.siteBaseURL) {
            VStack(alignment: .trailing, spacing: 2) {
                DMSpotCard(slug: slug, mine: true, fallback: item.text)
                    .opacity(item.phase == .sending ? 0.6 : 1)
                DMOutgoingStatus(phase: item.phase, onRetry: { Task { await retry(item.clientId) } })
            }
        } else {
            DMBubble(text: item.text, mine: true, time: nil,
                     maxWidth: DMLook.bubbleMaxWidth(container: threadWidth), outgoing: item.phase,
                     onRetry: { Task { await retry(item.clientId) } })
        }
    }

    /// 欄の上の1行（断りは赤の字＋印、案内は白 82%）。**色だけにしない**（印と文で伝える）
    private func noteRow(_ text: String, error: Bool) -> some View {
        DMNoteRow(text: text, error: error)
    }

    // MARK: - 見られない

    @ViewBuilder
    private var unavailableState: some View {
        ScrollView {
            if iBlockedPeer {
                EmptyState(icon: nil, title: L("ブロック中です", "You've blocked this person"),
                           message: L("\(peerName)さんをブロックしているため、会話は表示されません。解除すると、また見られるようになります。",
                                      "You blocked \(peerName), so this conversation is hidden. Unblock to see it again."),
                           actionTitle: L("ブロックを解除", "Unblock"),
                           actionIdentifier: "dm.unblock") {
                    Task { await unblock() }
                }
                .padding(.top, JPSpace.emptyTop)
            } else if isNew {
                // 1通目が断られた（フォローを外した・退会・ブロックの関係）。**どれかは言わない**（サーバーも同じ 404）
                EmptyState(icon: nil, title: L("メッセージを送れません", "You can't message this person"),
                           message: L("新しくメッセージを送れるのは、フォローしている人だけです。",
                                      "You can only start a conversation with people you follow."),
                           actionTitle: L("もどる", "Go back"),
                           actionIdentifier: "dm.unavailable.back") {
                    dismiss()
                }
                .padding(.top, JPSpace.emptyTop)
            } else {
                // ブロックされた側にも同じ文（ブロックされたと分かる文は出さない）
                EmptyState(icon: nil, title: L("この会話は表示できません", "This conversation isn't available"),
                           message: L("会話が削除されたか、見られない状態になっています。",
                                      "It was deleted or can't be viewed right now."),
                           actionTitle: L("受信箱にもどる", "Back to inbox"),
                           actionIdentifier: "dm.unavailable.back") {
                    dismiss()
                }
                .padding(.top, JPSpace.emptyTop)
            }
            if let actionError {
                Text(actionError).font(JPFont.caption).foregroundStyle(WebTheme.danger)
            }
        }
    }

    // MARK: - 読む

    private func load() async {
        if meta == nil { phase = .loading }
        do {
            let fetched = try await environment.dm.conversation(conversationId)
            guard !Task.isCancelled else { return }
            meta = fetched
            log.replace(with: fetched.items)
            phase = .loaded
            await markRead()
        } catch let refused as DMService.Refused where DMStart.opensEmpty(refused, starting: startingWith != nil) {
            // まだ会話が無い＝これから始まる（会話を始める入口から開いたときだけ）。**道そのものが無い 404** は含めない
            guard !Task.isCancelled else { return }
            isNew = true
            phase = .loaded
        } catch let refused as DMService.Refused where refused.status == 404 {
            phase = .unavailable
        } catch {
            guard !Task.isCancelled else { return }
            // 一度読めていれば中身を残す（読み直しの失敗で消さない）
            if meta == nil { phase = .failed }
        }
    }

    /// 開いている間の読み直し。変化なしは軽い空応答（`unchanged`）
    private func poll() async {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: DMRules.pollInterval)
            guard !Task.isCancelled, phase == .loaded, !connectivity.isOffline else { continue }
            await refreshSince()
        }
    }

    /// 前に読んだ時刻より後の分だけ読む。相手の新しい1通があれば既読にする
    private func refreshSince() async {
        guard let since = meta?.t else { return }
        let fetched: DMConversation
        do {
            fetched = try await environment.dm.conversation(conversationId, since: since)
        } catch let refused as DMService.Refused where refused.isConversationMissing && !isNew {
            // 相手が送った通が全部取り消され、自分の受信箱から会話が外れた（2026-11-12）。跡を残さない:
            // 開いている画面からも消す（「表示できません」に切り替えない。ブロックの関係でも同じ 404 で、言い分けない）
            log.replace(with: [])
            return
        } catch {
            return
        }
        if PreviewSession.dm { unsendProbe.polls += 1 }
        guard !fetched.unchanged else { return }
        let hadPeer = Set(log.messages.filter { !$0.mine }.map(\.id))
        meta = fetched
        // 前に読んだ後に送信の取り消しがあった: 差分ではなく全部が来るので置き換える（消えた1通を画面から外す）
        if fetched.full {
            log.replace(with: fetched.items)
        } else {
            log.merge(fetched.items)
        }
        if PreviewSession.dm {
            let back = fetched.items.filter { unsendProbe.unsent.contains($0.id) && log.messages.map(\.id).contains($0.id) }
            unsendProbe.readded += back.count
        }
        if fetched.items.contains(where: { !$0.mine && !hadPeer.contains($0.id) }) {
            await markRead()
        }
    }

    private func markRead() async {
        store.apply { $0.markingRead(conversationId) }
        // 読んだ会話の通知は通知センターに残さない（アイコンの数字は `RootView` が受信箱の控えから合わせる）
        await push.removeDelivered(conversationId: conversationId)
        try? await environment.dm.markRead(conversationId)
    }

    // MARK: - 送る

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sendEnabled, !text.isEmpty else { return }
        let clientId = DMRules.newClientId()
        guard log.begin(text: text, clientId: clientId) else { return }
        clearedToSend = true
        draft = ""
        fieldError = nil
        await deliver(text: text, clientId: clientId)
    }

    /// 送れなかった1通を、**同じ鍵のまま**もう一度送る
    private func retry(_ clientId: String) async {
        guard !connectivity.isOffline, !log.isSending, let item = log.retryItem(clientId) else { return }
        await deliver(text: item.text, clientId: clientId, photoId: item.photo?.id)
    }

    /// 1通を送る。`photoId` は「＋」から送る写真（`DMAttach`）
    private func deliver(text: String, clientId: String, photoId: String? = nil) async {
        probe.sends += 1
        // 「＋」から送った1通（写真・観光スポット・旅行プランの知らせ）。打った文ではないので、断られても欄に戻さない
        let attached = log.outgoing.first { $0.clientId == clientId }?.attached == true
        do {
            let result = try await environment.dm.send(conversationId, text: text, clientId: clientId, photoId: photoId)
            log.succeed(clientId, with: result.message)
            // 送れたときだけ打ちかけの文を忘れる（送っている間に打ち直した文は残す）
            if !attached { TypingDrafts.sent(text, on: .dm(conversationId)) }
            // 受け取ったリクエストに返信した＝承認（受信箱へ移す）
            if isIncomingRequest { store.apply { $0.accepting(conversationId) } }
            if isNew {
                // 1通目で会話ができた。会話をはじめから読み、受信箱にも出す（`since` はまだ無い）
                newSent += 1
                await adoptCreatedConversation()
            } else {
                // 残りの通数・置き場所はサーバーが正（送ったあとの姿を読み直す）
                await refreshSince()
            }
        } catch let refused as DMService.Refused {
            probe.refusals += 1
            if refused.status == 404 && refused.code != "photoNotFound" {
                _ = log.withdraw(clientId)
                phase = .unavailable
            } else if attached && DMText.returnsToField(code: refused.code) {
                // 押し直しても通らない断り（承認前・送れない写真など）: 札を外し、欄の上に訳を出す
                _ = log.withdraw(clientId)
                actionError = DMSpotShare.failureText(refused)
            } else if DMText.returnsToField(code: refused.code) {
                // 吹き出しにせず、入力に戻す（URL・上限・ブロック中など。押し直しても通らない）
                // 送っている間に打ち足していても、送れなかった文は消さない（後ろに足す・`DMUnsend.draft`・2026-11-26）
                if let back = log.withdraw(clientId) {
                    let restored = DMUnsend.draft(current: draft, returning: back)
                    restoredDraft = restored
                    draft = restored
                    // 会話から戻っていても、欄に戻した文を覚え直す（次に開いたときに欄に戻す）
                    TypingDrafts.remember(restored, on: .dm(conversationId))
                }
                fieldError = refused.errorDescription
                if refused.code == "requestLimit" { await refreshSince() }
            } else {
                log.fail(clientId, reason: refused.errorDescription ?? L("送れませんでした", "Couldn't send"))
            }
        } catch {
            log.fail(clientId, reason: (error as? LocalizedError)?.errorDescription ?? L("送れませんでした", "Couldn't send"))
        }
    }

    /// 1通目のあと、できた会話を読む。読めたら空の会話から抜ける（残りの通数はサーバーの値へ）。
    /// 読めなかった回は手元の数のまま（次に送れたときにもう一度読む）
    private func adoptCreatedConversation() async {
        if let fetched = try? await environment.dm.conversation(conversationId), !fetched.unchanged {
            meta = fetched
            log.merge(fetched.items)
            isNew = false
        }
        await store.refresh(service: environment.dm, owner: auth.userId)
    }

    // MARK: - 送信の取り消し（2026-11-12）

    /// 押したらすぐ消し、文字だけの通は文を入力欄へ（送れる会話だけ）。答えで3つに分ける（`DMUnsend.Outcome`）:
    /// 消えた → そのまま。断られた（ブロックの関係など）→ 1通と欄を戻して赤の一言。分からない（時間切れ）→ 1通は戻すが
    /// 戻した文は欄に残す（サーバーで消えていたら次の読み直しで消え、文は失わない）
    private func unsend(_ message: DMMessage) async {
        guard let removed = log.unsend(message.id) else { return }
        // 見張り（UI テストのときだけ）: 押した時点から数える。答えを待つ間に届いた読み直しで戻っても `readded` に出る
        if PreviewSession.dm { unsendProbe.unsent.append(removed.id) }
        actionError = nil
        let before = draft
        let returned = DMUnsend.returnedText(removed, canSend: canSend).map { DMUnsend.draft(current: draft, returning: $0) }
        if let returned {
            restoredDraft = returned
            draft = returned
            fieldFocused = true
        }
        var failure: Error?
        do {
            try await environment.dm.unsend(conversationId, messageId: removed.id)
        } catch {
            failure = error
        }
        if PreviewSession.dm { unsendProbe.outcome = "\(DMUnsend.outcome(of: failure))" }
        switch DMUnsend.outcome(of: failure) {
        case .gone:
            // 受信箱の抜粋（最後の一言）はサーバーが直した。控えも読み直す
            await store.refresh(service: environment.dm, owner: auth.userId)
        case .refused:
            log.restore(removed)
            if let returned {
                let back = DMUnsend.draftAfterFailure(current: draft, returned: returned, before: before)
                restoredDraft = back
                draft = back
            }
            actionError = L("送信を取り消せませんでした。", "Couldn't unsend.")
        case .unknown:
            log.restore(removed)
            actionError = L("送信を取り消せたか確かめられませんでした。もう一度お試しください。",
                            "Couldn't confirm the unsend. Please try again.")
        }
    }

    // MARK: - 操作

    private func accept() async {
        guard !working else { return }
        working = true
        defer { working = false }
        actionError = nil
        do {
            try await environment.dm.accept(conversationId)
            store.apply { $0.accepting(conversationId) }
            if let meta {
                self.meta = DMConversation(id: meta.id, peerId: meta.peerId, name: meta.name, username: meta.username,
                                           deleted: meta.deleted, state: .inbox, canSend: meta.canSend,
                                           requestRemaining: meta.requestRemaining, t: meta.t, items: meta.items)
            }
            // 2026-11-16 判断（A8）: 承認したらそのまま書ける（欄を押させない）
            arriveAccepted()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? L("承認できませんでした", "Couldn't accept")
        }
    }

    /// 承認した: 帯を下ろし、書く欄にキーボードを出して「承認しました」を知らせる（2026-11-16 判断・A8）
    private func arriveAccepted() {
        acceptedHere = true
        acceptedNotice = UUID()
        // 帯が消えて欄が描き直されてから当てる（同じ描画の中で当てると、無効だった欄に当たらないことがある）
        Task { @MainActor in
            await Task.yield()
            if canSend { fieldFocused = true }
        }
    }

    private func declineRequest() async {
        guard !working else { return }
        working = true
        defer { working = false }
        actionError = nil
        do {
            try await environment.dm.decline(conversationId)
            store.apply { $0.removing(conversationId) }
            dismiss()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? L("削除できませんでした", "Couldn't delete")
        }
    }

    private func removeConversation() async {
        guard !working else { return }
        working = true
        defer { working = false }
        actionError = nil
        do {
            try await store.remove(conversationId, service: environment.dm)
            dismiss()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? DMText.deleteFailed
        }
    }

    private func block() async {
        guard let peerId else { return }
        actionError = nil
        do {
            try await hidden.blockAndHide(peerId, environment: environment)
            store.apply { $0.removing(conversationId) }
            dismiss()
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }

    private func unblock() async {
        guard let peerId, !working else { return }
        working = true
        defer { working = false }
        actionError = nil
        let owner = hidden.owner
        do {
            try await environment.moderation.unblock(userId: peerId)
            hidden.unblock(peerId, for: owner)
            await environment.gallery.setHidden(hidden.snapshot)
            // 解除で会話が戻る（サーバーは消さずに隠していた）
            meta = nil
            await load()
            await store.refresh(service: environment.dm, owner: auth.userId)
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? L("解除できませんでした", "Couldn't unblock")
        }
    }

    /// 通報と一緒にブロックしたら、会話を閉じる
    private func afterReport() {
        guard iBlockedPeer else { return }
        store.apply { $0.removing(conversationId) }
        dismiss()
    }
}

/// 吹き出し1つ（2026-11-11 案C「黒塗りに真鍮の縁」・`DMBubbleColors`）。
///
/// - 自分は accent-soft の塗り＋真鍮 1pt の縁＋白の字・右下の角 6。相手は surface-8・白の字・左下の角 6
/// - 続けて送った吹き出し（`joinsPrevious`）は、上の付け根の側の角も 6 に詰めて1かたまりに見せる
/// - 最大幅は会話の幅の 78%（`maxWidth`）
/// - 本文の URL は押せるリンク（真鍮・下線・`DMLinks`）。開く先は Safari（SwiftUI のリンクの既定の動き）
/// - 送っている最中は薄く、送れなかったら破線の縁＋「送れませんでした ・ もう一度送る」（真鍮の下線・当たり 44）
struct DMBubble: View {
    let text: String
    let mine: Bool
    let time: String?
    var joinsPrevious = false
    var maxWidth: CGFloat = DMLook.bubbleMaxWidth(container: 0)
    var outgoing: DMOutgoing.Phase? = nil
    var onRetry: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
            Text(Self.linked(text))
                .font(JPFont.body)
                .lineSpacing(3)
                .foregroundStyle(DMBubbleColors.text(mine: mine))
                .tint(DMBubbleColors.link)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(DMBubbleColors.fill(mine: mine), in: shape)
                .overlay {
                    if failedReason != nil {
                        shape.stroke(WebTheme.danger, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    } else if mine {
                        shape.stroke(DMBubbleColors.border(mine: true), lineWidth: DMLook.bubbleBorder)
                    }
                }
                .opacity(outgoing == .sending ? 0.6 : 1)
                .frame(maxWidth: maxWidth, alignment: mine ? .trailing : .leading)
                .accessibilityLabel(spokenText)
            if let time {
                Text(time)
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, JPSpace.xxs)
                    .accessibilityHidden(true)
            }
            DMOutgoingStatus(phase: outgoing, onRetry: onRetry)
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }

    /// 本文にリンクを付けた形（見つけた URL だけ・http と https だけ）。字の並びはそのまま、リンクの所だけ印を付けてつなぐ
    static func linked(_ text: String) -> AttributedString {
        var out = AttributedString()
        var cursor = text.startIndex
        for link in DMLinks.find(in: text) {
            if cursor < link.range.lowerBound { out += AttributedString(String(text[cursor..<link.range.lowerBound])) }
            var piece = AttributedString(String(text[link.range]))
            piece.link = link.url
            #if os(iOS)
            // 真鍮の字と下線（色だけにしない）。どちらの吹き出しの地も黒地の仲間（#1C170E 7.77:1・#2C2C2E 6.07:1）
            piece[AttributeScopes.SwiftUIAttributes.UnderlineStyleAttribute.self] = .single
            piece[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = DMBubbleColors.link
            #endif
            out += piece
            cursor = link.range.upperBound
        }
        if cursor < text.endIndex { out += AttributedString(String(text[cursor...])) }
        return out
    }

    /// 送れなかった理由（送れなかった1通だけ）
    private var failedReason: String? {
        if case .failed(let reason)? = outgoing { return reason }
        return nil
    }

    private var shape: UnevenRoundedRectangle {
        let r = DMLook.bubbleRadius, tail = DMLook.bubbleTailRadius
        let top = joinsPrevious ? tail : r
        // 付け根の下は、続きがあってもなくても 6（かたまりの最後が付け根）
        let bottom = tail
        return mine
            ? UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: r, bottomTrailingRadius: bottom, topTrailingRadius: top)
            : UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: r, topTrailingRadius: r)
    }

    private var spokenText: String {
        let who = mine ? L("あなた", "You") : L("相手", "Them")
        switch outgoing {
        case .sending?: return "\(who): \(text)、" + L("送信中", "sending")
        case .failed?: return "\(who): \(text)、" + L("送れませんでした", "not sent")
        case nil: return "\(who): \(text)" + (time.map { "、\($0)" } ?? "")
        }
    }
}

/// 日付の区切り（「今日」「昨日」「11月3日」）。両側に白 8% の細い線（2026-11-11 案C）
/// 送っている1通の下の行（「送信中…」・送れなかった訳と「もう一度送る」）。吹き出しと、「＋」から送った写真・
/// 観光スポットの札で同じ形（2026-12-11 に `DMBubble` から切り出した）。届いた通（`phase` が nil）は何も出さない
struct DMOutgoingStatus: View {
    let phase: DMOutgoing.Phase?
    var onRetry: (() -> Void)? = nil

    var body: some View {
        switch phase {
        case .sending?:
            Text(L("送信中…", "Sending…"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityHidden(true)
        case .failed(let reason)?:
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(WebTheme.danger)
                    .accessibilityHidden(true)
                Text(reason)
                if let onRetry {
                    Button(action: onRetry) {
                        Text(Labels.Common.sendAgain)
                            .font(JPFont.caption.weight(.semibold))
                            .underline()
                            .foregroundStyle(WebTheme.accent)
                            .padding(.horizontal, 6)
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dm.retry")
                }
            }
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text)
        case nil:
            EmptyView()
        }
    }
}

struct DMDayDivider: View {
    let text: String

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            Text(text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize()
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xxs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 写真だけの通の時刻（吹き出しの無い通・写真の下に）
struct DMTimeLabel: View {
    let text: String
    let mine: Bool

    var body: some View {
        Text(text)
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
            .padding(.horizontal, JPSpace.xxs)
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
            .accessibilityHidden(true)
    }
}

/// 会話の下へ送るときに動きを付けるか（2026-11-18 判断・送信の取り消しのあとに画面が約 60 秒固まった件）。
///
/// 取り消しで1通外れた直後に、動きつきで下へ送ると、同じ処理で欄に文を戻して入力の印を置くのでキーボードが上がり、
/// 会話の一覧（`LazyVStack`）の配置が終わらなくなることがあった。主スレッドは 1 回の描画の中から戻らず、
/// 積みは `GraphHost.flushTransactions` → `LazyVStack` の配置の繰り返しだけ（Mac の UI テストで、取り消しを
/// くり返して数えた: 動きつきのまま 29 回中 5 回止まり、動きを外すと 22 回中 0 回）。
/// 通が増えたとき（送った・届いた）は今までどおり動きを付ける
enum DMBottomScroll {
    static func animates(from old: Int, to new: Int) -> Bool { new > old }
}
