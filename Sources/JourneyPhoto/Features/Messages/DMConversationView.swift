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
/// - 圏外: 上に帯。送信は押せない。送れなかった1通は破線の縁＋「もう一度送る」。会話から戻っても、アプリを終了して開き直しても残る（`DMOutbox`）
/// - 開いている間は `?since=` で読み直す（`DMRules.pollInterval`・前面にいる間だけ）
/// - **まだ会話が無い相手**（プロフィールの「メッセージ」・受信箱の「新しいメッセージ」から・2026-11-10 判断）は、
///   `GET` の 404 `notFound` を「これから始まる」と読み、空の会話の画面から1通目を送れる（サーバーは送れば会話を作る）。
///   欄の上には送る前に決まり（3通まで・リンク不可）を出す（`DMText.firstMessageNote`）
///
/// **2026-11-11 作り直し（札 #541・owner 承認の案C「黒塗りに真鍮の縁」）**:
/// - 自分の吹き出しは accent-soft の塗り＋真鍮 1pt の縁＋白の字（`DMBubbleColors`）。続けて送った吹き出しは付け根の側の角を
///   6 に詰めて1かたまりに（`DMText.joinsPrevious`）。最大幅は会話の幅の 78%（固定の 304 をやめた）
/// - 本文の URL は押せるリンク（真鍮の下線・`DMLinks`・このサイトの頁は `ConversationLinks`、ほかは Safari）。承認前は今までどおりサーバーが URL を断る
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
    /// 写真の頁の「メッセージ」から持ってきた写真（2026-12-11・札 #875 の 2）。欄の上に札を出し、1通目に付けて送る
    /// （承認前の会話では、相手自身の写真だけ付けられる・`DMPhotoDraftRules.canAttach`・札 #883）
    var quoting: DMPhotoDraft? = nil

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var store: DMInboxStore
    @EnvironmentObject private var wishlist: WishlistStore
    /// 読んだ会話の通知を通知センターから消す（2026-11-10 札 #505・`PushCenter.removeDelivered`）
    @EnvironmentObject private var push: PushCenter
    @ToastSender private var toasts
    /// 前面で届いたこの会話の通知（帯を出さずに読み直す・`NotificationRouter.noteDMArrival`）
    @ObservedObject private var router = NotificationRouter.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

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
    /// 欄の文。**開いたときは、この会話の打ちかけの文から始める**（戻っても消さない・`TypingDrafts`・2026-11-30）。
    /// 箱をこの画面は見張らない。見張るのは欄の部品（`DMComposer`）だけで、1字打つたびに吹き出しの一覧ごと
    /// 描き直さない（2026-12-13・軽量化・札 #899）。文が変わったときの始末は `edited(old:new:)`
    @State private var draft = TextDraft()
    /// 欄の上の断りの文（URL・上限など）。次に打ち始めたら消す
    @State private var fieldError: String?
    /// 断られて欄に戻した本文。**戻したこと自体は「打ち始めた」に数えない**（2026-11-10 run 937 の数:
    /// 送った 1・断られた 1・断りの文が消えた 1——欄に戻した変化で、出したばかりの断りの文を消していた）
    @State private var restoredDraft: String?
    /// 送るために欄を空にした（打ちかけの文は送り始めに `keep` が箱へ移す。その変化では触らない・`TypingDrafts.fieldChanged`）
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
    /// 「視差効果を減らす」（UI テストは `-JPPreviewReduceMotion` でも立てる・Debug のみ）
    private var reduceMotion: Bool { systemReduceMotion || PreviewSession.reduceMotion }
    /// 会話の幅（吹き出しの最大幅＝この 78%）
    @State private var threadWidth: CGFloat = 0
    /// いちばん下の近くにいるか（`DMBottomFollow`）と、離れて読んでいる間に届いた通があるか（`DMNewMessagesButton`）
    @State private var follow = DMBottomFollow()
    @State private var hasNew = false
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
    /// 持ってきた写真の札と、それを付けて送る1通の結び（`DMPhotoDraftSlot`）
    @State private var photoDraft = DMPhotoDraftSlot()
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
    /// 積むプラン。作る流れで保存した直後と、会話の旅行プランの札を押したとき（`openTripPlan`）に開く
    @State private var createdTripId: String?
    /// 旅行プランの札を押して、プランを探している最中（二度押しで重ねない）
    @State private var openingPlan = false
    /// 1対1に人を足す（2026-11-20・札 #582・案の推奨 C）: 選ぶ画面 → 相手と選んだ人でグループを作る → その会話を積む
    @State private var showAddPeople = false
    @State private var pickedGroup: GroupReady?
    @State private var openedGroup: GroupOpen?
    /// 欄の左の「＋」のトレイ（2026-12-11・札 #875・`DMAttachModel`）。旅行プランは上の `tripPlans`（同じ一覧の口）を使う
    @StateObject private var attach = DMAttachModel()
    /// 「＋」の空の画面の一手（観光スポットを探す、旅行プランを作る・`DMAttachExits`）
    @State private var findingSpots = false
    @State private var makingPlan = false

    /// 送っている・送れなかった通の箱と、その置き場（`DMOutbox`）
    private var outbox: DMOutbox { DMOutbox.shared }
    private var place: TypingDrafts.Place { .dm(conversationId) }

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
        guard canSharePlan, let peerId else { return nil }
        return TripSharePeer(id: peerId, name: peerName)
    }

    /// 旅行プランを共有できる会話か（`DMAttach.canSharePlan`・今の入口と「＋」のトレイで同じ門）
    private var canSharePlan: Bool {
        DMAttach.canSharePlan(incomingRequest: isIncomingRequest, hasPeer: peerId != nil, isNew: isNew,
                              deletedPeer: isDeletedPeer, state: meta?.state, remaining: remaining)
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
        DMStart.remainingBeforeApproval(isNew: isNew, newSent: newSent, server: meta?.requestRemaining)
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
                // 読めなかった間も入力欄を押せない形で残す（読み込み中と同じ。やり直すたびに欄が出たり消えたりしない・
                // グループの会話と同じ・2026-12-12 判断）
                .frame(maxHeight: .infinity)
                composer.disabled(true)
            case .unavailable:
                unavailableState
            case .loaded:
                if isIncomingRequest { requestBand.viewTypeBoundary() }
                thread.viewTypeBoundary()
                // 場所が1つでも出た会話にだけ（リクエストの帯と重ねない・送れない会話にも出す——読めた写真から作れる）
                if tripOffered, !tripFound.isEmpty {
                    DMTripBand(count: tripFound.count) { showTrip = true }
                }
                if attach.isOpen && canAttach {
                    attachTray.viewTypeBoundary().transition(reduceMotion ? .opacity : .move(edge: .bottom))
                }
                footer.viewTypeBoundary()
            }
        }
        // 届いたリンクのうち、このサイトの写真・人・観光スポットは会話の上に積む
        .modifier(ConversationLinks(peerId: peerId, notice: $actionError))
        .modifier(DMAttachExits(findingSpots: $findingSpots, makingPlan: $makingPlan, plans: tripPlans,
                                owner: auth.userId, onMade: { createdTripId = $0 },
                                onClosedUnsaved: { Task { await loadAttach(.plan) } }))
        .viewTypeBoundary()   // 型の境目（修飾子を足した分、型の入れ子を深くしない・`viewTypeBoundary`）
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
            ToolbarItem(placement: .principal) { header.viewTypeBoundary() }
            ToolbarItem(placement: .topBarTrailing) {
                // まだ会話が無い間は出さない（通報・削除する会話が無い）
                if phase == .loaded && !isNew { moreMenu.viewTypeBoundary() }
            }
        }
        .navigationDestination(isPresented: $showProfile) {
            if let peerId { UserProfileView(userId: peerId, fromConversation: true) }
        }
        .navigationDestination(isPresented: photoIsOpen) {
            if let openedPhoto {
                // 会話から開いた写真で、同じ相手の「メッセージ」を押したら来た会話へ戻す（`fromConversationPeer`）
                PhotoDetailView(photo: openedPhoto, fromPublicFeed: openedPhotoIsPublic, fromConversationPeer: peerId)
            }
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
        .viewTypeBoundary()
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
        // 前に送れなかった通を戻し、離れている間に片づいた通を受け取る（先に受け口を作ってから戻す・間に片づいた分を落とさない）
        .task(id: conversationId) {
            let settlements = outbox.settlements(on: place)
            log.adopt(outbox.items(on: place))
            for await settled in settlements { await take(settled) }
        }
        // 開いている間だけ読み直す（前面・電波あり）
        .task(id: DMOpenRules.pollTaskKey(conversationId: conversationId, foreground: scenePhase == .active)) { await poll() }
        // 引用札の期限が来たら描き直す（`since` の読み直しでは古い通の札は届き直さない・2026-11-10 再確認の指摘）
        .task(id: DMStoryCardState.nextExpiry(log.messages, after: cardClock)) {
            guard let at = DMStoryCardState.nextExpiry(log.messages, after: cardClock) else { return }
            try? await Task.sleep(for: .seconds(max(0, at.timeIntervalSinceNow) + 1))
            if !Task.isCancelled { cardClock = Date() }
        }
        // 開いている会話を知らせる（この会話の通知は前面で帯を出さない）
        .onAppear { router.conversationOpened(conversationId) }
        // 打ちかけの文を欄に戻す（会話から戻って開き直したとき。積んだ画面から戻っただけなら欄はそのまま）
        .onAppear { if draft.text.isEmpty { draft.text = TypingDrafts.recalled(.dm(conversationId)) } }
        .onDisappear { router.conversationClosed(conversationId) }
        // この会話の通知が前面で届いた: 10秒を待たずに読み直す
        .onChange(of: router.dmArrival) { _, arrival in
            guard arrival.conversationId == conversationId, phase == .loaded else { return }
            Task { await readArrival() }
        }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, phase == .failed { Task { await load() } }
        }
        // 欄を押して打ち始めたら「＋」のトレイは閉じる（キーボードと重ねない）
        .onChange(of: fieldFocused) { _, focused in if focused { setAttachOpen(false) } }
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
        .accessibilityLabel(isDeletedPeer ? peerName : L("\(peerName)のプロフィール", "\(peerName)'s profile"))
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
            .viewTypeBoundary()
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
                    if DMRetention.showsNotice(messages, room: .direct) { DMRetentionLine() }
                    ForEach(Array(messages.enumerated()), id: \.element.id) { index, message in
                        let previous = index > 0 ? messages[index - 1] : nil
                        let next = index + 1 < messages.count ? messages[index + 1] : nil
                        if DMText.startsDay(current: message, previous: previous),
                           let date = ServerDate.parse(message.t) {
                            DMDayDivider(text: DMText.dayLabel(date))
                        }
                        if message.isStoryReply { unsendMenu(storyCard(for: message), for: message) }
                        if message.hasPhoto { photoCard(for: message) }
                        // 送った旅行プランの札（2026-12-25 札 #877）。札なし（古いサーバー・中身が分からない）は文字の1通のまま
                        if message.showsTripPlanCard { tripPlanCard(for: message) }
                        // 撮影スポットの頁のリンクは札にする（1.1.83・資料⑤・`DMSpotShare`）。吹き出しには残りの文だけ
                        let spotSlug = message.hasPhoto || message.showsTripPlanCard ? nil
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
                                     maxWidth: DMLook.bubbleMaxWidth(container: threadWidth), heart: message.heart,
                                     peerName: message.mine ? nil : peerName)
                                // 相手の吹き出しを2回押すとハート、もう一度で外れる（案7・`DMHeart`）
                                .onTapGesture(count: 2) {
                                    if DMHeart.canHeart(message) { Task { await toggleHeart(message) } }
                                }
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
                        DMOutgoingRow(item: item, me: auth.userId, threadWidth: threadWidth) {
                            Task { await retry(item.clientId) }
                        }
                        .modifier(DMUnsentMenu(item: item) { removeUnsent(item.clientId) })
                        .id(item.clientId)
                    }
                    Color.clear.frame(height: 1).id(Self.bottomId)
                }
                // 並び（`LazyVStack`）ごと型の境目で切る（札 #1068・`viewTypeBoundary`）。行は切らない（行の数を先に数えられるままにする）
                .viewTypeBoundary()
                .padding(.horizontal, JPSpace.gutter)
                .padding(.top, JPSpace.xxs)
                .padding(.bottom, JPSpace.s)
                .onGeometryChange(for: DMScrollPoint.self) { proxy in DMScrollPoint(proxy) } action: { point in
                    follow.moved(to: point)
                    if hasNew, follow.isNear { hasNew = false }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            // 吹き出しの最大幅（会話の幅の 78%）のために幅を読む
            .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { width in
                threadWidth = width
            }
            // 昔のやりとりから写真や人の頁を開いて戻ったときは、読んでいた所のまま
            .onAppear { if follow.isNear { proxy.scrollTo(Self.bottomId, anchor: .bottom) } }
            // 「＋」のトレイが開き終えたら、縮んだ会話の最後の通まで送る（模型: 会話が上へ押し上がる・`DMAttachModel.settledOpens`）
            .onChange(of: attach.settledOpens) { _, _ in
                // 「視差効果を減らす」では動かさずに送る
                withAnimation(DMAttachMotion.scrollAnimation(reduceMotion: reduceMotion)) {
                    proxy.scrollTo(Self.bottomId, anchor: .bottom)
                }
            }
            .onChange(of: log.messages.count + log.outgoing.count) { old, new in
                guard DMBottomScroll.follows(isNear: follow.isNear, sending: log.isSending) else {
                    if new > old, log.messages.last?.mine == false { hasNew = true }
                    return
                }
                // 通が減ったとき（送信の取り消し）は動きを付けずに送る（`DMBottomScroll`・2026-11-18 判断）
                if DMBottomScroll.animates(from: old, to: new) {
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
                } else {
                    proxy.scrollTo(Self.bottomId, anchor: .bottom)
                }
            }
            .overlay(alignment: .bottom) {
                if hasNew {
                    DMNewMessagesButton { proxy.scrollTo(Self.bottomId, anchor: .bottom) }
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
        // ハート（案7）。2回押すのを知らない人のために、長押しにも置く
        if DMHeart.canHeart(message) {
            Button { Task { await toggleHeart(message) } } label: {
                Label(DMHeart.menuTitle(on: message.heart), systemImage: message.heart ? "heart.slash" : "heart")
            }
            .accessibilityIdentifier("dm.heart")
        }
        Button {
            UIPasteboard.general.string = text
            // 押せたことを知らせる（リンクのコピーと同じ形・2026-12-21 細かい直し 8。前は何も返らなかった）
            toasts.show(DMBubble.copiedNotice)
        } label: {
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

    /// ストーリーへの返信の引用札（`DMStoryReplyCard`）
    private func storyCard(for message: DMMessage) -> some View {
        DMStoryReplyCard(message: message, now: cardClock, peerName: peerName, opening: openingStory) { storyId in
            Task { await openStory(storyId) }
        }
    }

    // MARK: - 送った写真（2026-11-11・札 #541）

    /// 送った写真の札（`DMPhotoCard`・グループの会話と同じ部品）。自分の通にだけ「送信を取り消す」の長押し
    private func photoCard(for message: DMMessage) -> some View {
        DMPhotoCard(message: message, blocked: hidden.blockedUserIds, opening: openingPhoto, menuEnabled: message.mine,
                    onOpen: { quote in Task { await openPhoto(quote) } },
                    menu: { unsendButton(message) })
    }

    // MARK: - 送った旅行プラン（2026-12-25・札 #877）

    /// 送った旅行プランの札（`DMTripPlanCard`）。自分の通にだけ「送信を取り消す」の長押し
    private func tripPlanCard(for message: DMMessage) -> some View {
        unsendMenu(DMTripPlanCard(state: DMTripPlanCardState.of(message), mine: message.mine, opening: openingPlan) { quote in
            Task { await openTripPlan(quote) }
        }, for: message)
    }

    /// 旅行プランの札を押した: プランの画面を積む（旅行プランを作った直後に開く入口 `createdTripId` と同じ）。
    /// 一覧に無ければ1回読み直す。読めたのに無ければ見られなくなったと言い、読めなかったら「もう一度」と言う
    private func openTripPlan(_ quote: DMTripPlanQuote) async {
        guard !openingPlan else { return }
        openingPlan = true
        defer { openingPlan = false }
        if tripPlans.plan(quote.id) == nil { await tripPlans.load(environment: environment) }
        if tripPlans.plan(quote.id) != nil {
            actionError = nil
            createdTripId = quote.id
        } else {
            actionError = DMTripPlanText.openFailure(listFailed: DMTripPlanText.listFailed(tripPlans))
        }
    }

    /// 写真の札を押した: 写真を探して詳細を積む（`DMPhotoOpen`）。どこにも無ければ開けないと言う
    private func openPhoto(_ quote: DMPhotoQuote) async {
        guard !openingPhoto else { return }
        openingPhoto = true
        defer { openingPhoto = false }
        let outcome = await DMPhotoOpen.find(quote, environment: environment, me: auth.userId)
        if case let .found(photo, isPublic) = outcome {
            openedPhotoIsPublic = isPublic
            openedPhoto = photo
        } else {
            actionError = outcome.message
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
                // 欄が無いので、写真やリンクを開けなかった一言はここに出す（グループの外された会話と同じ）
                if let actionError { noteRow(actionError, error: true) }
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

    /// 欄の文が変わった（`DMComposer` が呼ぶ）。上限で切り、打ちかけの文を覚え、打ち始めたら断りの文を消す
    private func edited(old: String, new: String) {
        let kept = PostLimits.limited(old: old, new: new, limit: DMRules.textMax)
        if kept != new { draft.text = kept }
        // 打ちかけの文を覚える。送るために空にした回は触らない（`keep` が箱へ移してある）
        TypingDrafts.fieldChanged(kept, on: .dm(conversationId), clearedToSend: clearedToSend)
        clearedToSend = false
        let edit = DMOpenRules.fieldEdit(old: old, new: new, restoredDraft: restoredDraft, hasRefusal: fieldError != nil)
        if !edit.keepsRestoredMark { restoredDraft = nil }
        if edit.clearsRefusal {
            fieldError = nil
            probe.errorCleared += 1
        }
    }

    /// 送信欄（画面案: 欄 44・送る丸 44。承認前の残り・断りの文は欄の上）。形はグループの会話と同じ部品（`DMComposer`）
    private var composer: some View {
        DMComposer(draft: draft, focus: $fieldFocused, canType: canSend, sendEnabled: sendEnabled(_:),
                   onEdit: edited(old:new:), hasError: fieldError != nil,
                   fieldLabel: remaining == 0 ? L("承認されるまで送れません", "You can't send until they accept")
                                              : L("\(peerName)さんへのメッセージ", "Message to \(peerName)"),
                   attach: DMComposerAttach(open: attach.isOpen && canAttach, enabled: canAttach,
                                            toggle: { setAttachOpen(!attach.isOpen) }),
                   onSend: { Task { await send() } }) {
            if let quoting { photoDraftRow(quoting) }
            if let actionError {
                noteRow(actionError, error: true)
            }
            if let fieldError {
                noteRow(fieldError, error: true)
                    .accessibilityIdentifier("dm.fieldError")
            } else if photoNoteShown && isNew && newSent == 0 {
                // 1通目の決まりは写真の一言（`photoDraftRow`）に入れてある（一言を2つ重ねない・2026-12-11）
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

    /// 写真の頁から持ってきた写真の1通が、控えにあって送っている最中か（鍵と写真は控えが持つ・`log.begin(photo:)`）
    private var photoDraftInFlight: Bool {
        guard let quoting else { return false }
        return log.outgoing.contains { $0.photo?.id == quoting.photoId }
    }

    /// 持ってきた写真の札を付けられるか（ふだんは「＋」と同じ門。相手自身の写真なら承認前でも・札 #883）
    private var photoDraftCanAttach: Bool {
        DMPhotoDraftRules.canAttach(canSend: canSend, isNew: isNew, remaining: remaining,
                                    ownedByPeer: quoting?.isOwned(by: peerId) == true)
    }

    /// 欄の上に写真の札を出すか
    private var photoCardShown: Bool {
        quoting != nil && photoDraft.showsCard(canAttach: photoDraftCanAttach, inFlight: photoDraftInFlight)
    }

    /// 承認前で写真を付けられない一言を出すか（送れない会話では出さない）
    private var photoNoteShown: Bool {
        quoting != nil && photoDraft.showsBlockedNote(loaded: phase == .loaded, canSend: canSend,
                                                      canAttach: photoDraftCanAttach, inFlight: photoDraftInFlight)
    }

    /// 次に送る1通に付ける写真の札。札が出ていて、「＋」と同じく送り始められるとき（`DMAttach.canBegin`）
    private var photoToSend: DMPhotoQuote? {
        guard let quoting, photoCardShown,
              DMAttach.canBegin(canAttach: photoDraftCanAttach, offline: connectivity.isOffline,
                                sending: log.isSending)
        else { return nil }
        return quoting.quote()
    }

    /// 欄の上の写真の札、または承認前で付けられない一言（題を欄に入れる）。どちらも開いた直後に1回だけ欄へ焦点を移す。
    /// まだ会話が無いときは、1通目の決まりもこの一言に入れる（一言を2つ重ねない）
    @ViewBuilder
    private func photoDraftRow(_ quoting: DMPhotoDraft) -> some View {
        if photoCardShown {
            DMPhotoDraftCard(draft: quoting) { photoDraft.remove() }
                .onAppear { if photoDraft.focusOnce() { fieldFocused = true } }
        } else if photoNoteShown {
            // 題が欄に残っているかで一言が変わるので、ここだけ打ちかけの文を見張る
            TextDraftReader(draft: draft) { text in
                let added = photoDraft.saysTitleAdded(current: text, lead: quoting.lead)
                noteRow(isNew && newSent == 0
                            ? DMPhotoDraftRules.firstMessageNote(name: peerName, titleAdded: added)
                            : DMPhotoDraftRules.blockedNote(titleAdded: added),
                        error: false)
            }
                .accessibilityIdentifier("dm.photoDraft.blocked")
                .onAppear {
                    if let text = photoDraft.prefill(current: draft.text, lead: quoting.lead) { draft.text = text }
                    if photoDraft.focusOnce() { fieldFocused = true }
                }
        }
    }

    /// 今の文で送れるか。写真の札があるときは、文が空でも送れる（2026-12-11 確かめ役）
    private func sendEnabled(_ text: String) -> Bool {
        DMSendRules.sendEnabled(canSend: canSend, offline: connectivity.isOffline, sending: log.isSending,
                                draft: text, hasPhoto: photoToSend != nil)
    }

    // MARK: - 「＋」（2026-12-11・札 #875・`DMAttach`）

    /// 下から出るトレイ（`DMAttachTray`）。開いた札を読み（初めて開いたときだけ）、押したらすぐ送って閉じる
    private var attachTray: some View {
        DMAttachTray(tab: $attach.tab, photos: attach.photos, spots: attach.spots,
                     plans: DMAttachModel.plans(status: tripPlans.status, plans: tripPlans.plans, me: auth.userId),
                     photoEmpty: attach.photoEmpty,
                     planNote: DMAttach.planShareNote(peerName: peerName),
                     planLock: DMAttach.planShareLock(canShare: canSharePlan),
                     enabled: canBeginAttached,
                     onRetry: { tab in Task { await loadAttach(tab, force: true) } },
                     onPost: {
                         setAttachOpen(false)
                         TabRouter.shared.openPost(.photo)
                     },
                     onFindSpots: { findingSpots = true },
                     onMakePlan: { makingPlan = true },
                     onPickPhoto: { photo in Task { await sendAttached(photo: photo) } },
                     onPickSpot: { spot in Task { await sendAttached(spot: spot) } },
                     onPickPlan: { plan in Task { await sendAttached(plan: plan) } })
            .task(id: attach.tab) { await loadAttach(attach.tab) }
            // 開いたまま「行きたい」を外した・足した: 読めた索引から作り直す（読み直さない）
            .onChange(of: wishlist.spotIds) { _, keys in attach.rebuildSpots(keys: keys, siteBase: AppConfig.siteBaseURL) }
    }

    /// 開くときは欄のキーボードを下げる（トレイとキーボードを重ねない）
    private func setAttachOpen(_ open: Bool) {
        if open { fieldFocused = false }
        attach.setOpen(open, reduceMotion: reduceMotion)
    }

    /// 札の中身を読む（口はこの画面の環境から渡す）
    private func loadAttach(_ tab: DMAttach.Tab, force: Bool = false) async {
        switch tab {
        case .photo:
            await attach.loadPhotos(force: force, me: auth.userId) {
                await ProfileImageFromPhoto.myPhotos(environment: environment)
            }
        case .wish:
            await attach.loadSpots(force: force, keys: wishlist.spotIds, siteBase: AppConfig.siteBaseURL) {
                try? await environment.spots.fetchIndex()
            }
        case .plan:
            await DMAttachModel.loadPlans(tripPlans, environment: environment)
        }
    }

    /// トレイから次の1通を送り始められるか（`DMAttach.canBegin`・トレイの `enabled` と送り始める門で同じ）
    private var canBeginAttached: Bool {
        DMAttach.canBegin(canAttach: canAttach, offline: connectivity.isOffline, sending: log.isSending)
    }

    /// 送り始める前のそろえ（押せるか・トレイを閉じる・前の断りの文を消す）
    /// `savesNow` が偽なら、まだ端末に書かない（`DMOutbox.put`）
    private func beginAttached(text: String, photo: DMPhotoQuote? = nil, plan: DMTripPlanQuote? = nil,
                               savesNow: Bool = true) -> String? {
        // 送っている最中・共有を待つ間は次を送らない（同じ時に2通を走らせない・欄の送信と同じ決まり）
        guard canBeginAttached else { return nil }
        let clientId = DMRules.newClientId()
        guard log.begin(text: text, clientId: clientId, attached: true, photo: photo, plan: plan) else { return nil }
        keep(clientId, savesNow: savesNow)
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

    /// 旅行プランを送る: 相手を仲間に入れ（今の共有の口）、会話にも**押すとプランを開ける札**の1通で知らせる
    /// （`tripPlanId` つき・札は端末で題と期間を組む。`text` は古いアプリ向けに今までと同じ文・2026-12-25 札 #877）。
    /// **門は今の入口と同じ `canSharePlan`**（承認前のリクエストでは共有しない）。共有を待つ間は、先に入れた知らせの
    /// 1通が「送っている最中」なので、トレイから次は送れない（`DMAttach.canBegin`）
    /// 共有を断られたら知らせの1通は送らない（欄の上に訳）。共有が通って1通が断られたら、共有できたことも言う
    private func sendAttached(plan: TripPlan) async {
        guard canSharePlan, let peer = tripSharePeer else { return }
        let text = DMAttach.planMessage(plan)
        guard let clientId = beginAttached(text: text, plan: DMAttach.planQuote(plan), savesNow: false) else { return }
        do {
            _ = try await environment.tripShare.share(planId: plan.planId, with: peer.id)
        } catch {
            _ = log.withdraw(clientId)
            let reason = (error as? LocalizedError)?.errorDescription
                ?? L("旅行プランを共有できませんでした", "Couldn't share the trip")
            outbox.withdrawn(clientId, on: place, reason: reason)
            actionError = reason
            // 会話から離れていた回は、今いる画面で知らせる（共有していないので、知らせの1通は残さない）
            if !isShowing { toasts.show(reason, kind: .failure) }
            return
        }
        outbox.save(clientId)
        await deliver(text: text, clientId: clientId, tripPlanId: plan.planId, planShared: true)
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
                           actionTitle: L("戻る", "Go back"),
                           actionIdentifier: "dm.unavailable.back") {
                    dismiss()
                }
                .padding(.top, JPSpace.emptyTop)
            } else {
                // ブロックされた側にも同じ文（ブロックされたと分かる文は出さない）
                EmptyState(icon: nil, title: L("この会話は表示できません", "This conversation isn't available"),
                           message: L("会話が削除されたか、見られない状態になっています。",
                                      "It was deleted or can't be viewed right now."),
                           actionTitle: L("受信箱に戻る", "Back to inbox"),
                           actionIdentifier: "dm.unavailable.back") {
                    dismiss()
                }
                .padding(.top, JPSpace.emptyTop)
            }
            if let actionError {
                // 欄の上の断りと同じ1行（印と文・左右の余白。端に張り付いていた・2026-12-12）
                DMNoteRow(text: actionError, error: true)
                    .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    // MARK: - 読む

    /// 会話を読んだ 404 を「これから始まる」と読んでよいか（`DMStart.startsNew`）
    private var startsNew: Bool {
        DMStart.startsNew(hasSeed: startingWith != nil, hasRead: meta != nil, blocked: iBlockedPeer)
    }

    private func load() async {
        if meta == nil {
            phase = .loading
            // 会話を描き直すので、下から見せる
            follow = DMBottomFollow()
        }
        // 読み始めたときの通（待っている間に送れた1通を、置き換えで消さない・グループの会話と同じ・2026-12-25）
        let startedWith = Set(log.messages.map(\.id))
        do {
            let fetched = try await environment.dm.conversation(conversationId)
            guard !Task.isCancelled else { return }
            meta = fetched
            log.replace(with: fetched.items, keepingAddedSince: startedWith)
            forgetArrived()
            phase = .loaded
            await markRead()
        } catch let refused as DMService.Refused where DMStart.loadOutcome(refused, starting: startsNew) == .opensEmpty {
            // まだ会話が無い＝これから始まる（会話を始める入口から開いたときだけ）。**道そのものが無い 404** は含めない
            guard !Task.isCancelled else { return }
            isNew = true
            phase = .loaded
        } catch let refused as DMService.Refused where DMStart.loadOutcome(refused, starting: startsNew) == .unavailable {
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
            guard !Task.isCancelled, DMOpenRules.refreshesNow(loaded: phase == .loaded, offline: connectivity.isOffline) else { continue }
            await refreshSince()
        }
    }

    /// この会話の通知が前面で届いた。まだ会話が無い画面を開いている間に相手から先に届いた回は、できた会話をはじめから読む
    /// （2026-12-25。前は `since` が無いので何も読まず、帯も出ず画面にも出なかった）
    private func readArrival() async {
        if DMStart.adoptsOnArrival(isNew: isNew, hasRead: meta != nil) {
            await adoptCreatedConversation()
        } else {
            await refreshSince()
        }
    }

    /// 前に読んだ時刻より後の分だけ読む。相手の新しい1通があれば既読にする
    private func refreshSince() async {
        guard let since = meta?.t else { return }
        // 読み始めたときの通（`load` と同じ）
        let startedWith = Set(log.messages.map(\.id))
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
            log.replace(with: fetched.items, keepingAddedSince: startedWith)
        } else {
            log.merge(fetched.items)
        }
        forgetArrived()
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
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 写真の頁から持ってきた写真は、同じ1通に付けて送る（鍵と写真は控えが持つ・押し直しも同じ写真）
        let photo = photoToSend
        guard sendEnabled(draft.text), !text.isEmpty || photo != nil else { return }
        let clientId = DMRules.newClientId()
        guard log.begin(text: text, clientId: clientId, photo: photo) else { return }
        keep(clientId)
        // 前の断りの文（「この写真は送れなくなりました」など）を残さない
        actionError = nil
        clearedToSend = true
        draft.text = ""
        fieldError = nil
        await deliver(text: text, clientId: clientId, photoId: photo?.id)
    }

    /// 送れなかった1通を、**同じ鍵のまま**もう一度送る
    private func retry(_ clientId: String) async {
        guard !connectivity.isOffline, !log.isSending, let item = log.retryItem(clientId) else { return }
        keep(clientId)
        // 旅行プランの1通は、共有は済んでいる（押し直しで断られても「共有はしました」と言う）
        await deliver(text: item.text, clientId: clientId, photoId: item.photo?.id, tripPlanId: item.plan?.id,
                      planShared: item.plan != nil)
    }

    /// この会話を見ているか（人の頁などを上に積んでいる間・会話から戻ったあとは偽）
    private var isShowing: Bool { router.openConversationId == conversationId }

    /// 送り始めた1通を箱に覚える。打った文はここからは箱が持つので、欄の控えからは外す（開き直したときに、
    /// 送っている吹き出しと欄の両方に同じ文を出さない）
    private func keep(_ clientId: String, savesNow: Bool = true) {
        guard let item = log.outgoing.first(where: { $0.clientId == clientId }) else { return }
        outbox.put(item, on: place, savesNow: savesNow)
        if DMSendRules.forgetsTypingDraft(item) { TypingDrafts.sent(item.text, on: place) }
    }

    /// 読んだ会話に入っていた通は、箱からも外す（答えは落ちたが届いていた）
    private func forgetArrived() {
        outbox.remove(Set(log.messages.map(\.id)), on: place)
    }

    /// 送れなかった1通を消す（長押しの「削除」）
    private func removeUnsent(_ clientId: String) {
        _ = log.withdraw(clientId)
        outbox.remove([clientId], on: place)
    }

    /// 前に開いていた画面から送った1通が片づいた。**この画面が送った分は `deliver` が済ませているので、控えにもう無い**
    private func take(_ settled: DMOutbox.Settled) async {
        switch settled.outcome {
        case .failed:
            log.adopt(outbox.items(on: place))
        case .delivered(let message):
            guard log.outgoing.contains(where: { $0.clientId == settled.clientId }) else { return }
            log.succeed(settled.clientId, with: message)
            await afterDelivered()
        case .withdrawn(let toField, let reason):
            guard let back = log.withdraw(settled.clientId) else { return }
            if toField {
                if !back.isEmpty { returnToField(back) }
                fieldError = reason
            } else {
                actionError = reason
            }
        }
    }

    /// 1通を送る。`photoId` は「＋」から送る写真、`tripPlanId` は旅行プランの札（`DMAttach`）
    private func deliver(text: String, clientId: String, photoId: String? = nil, tripPlanId: String? = nil,
                         planShared: Bool = false) async {
        probe.sends += 1
        // 「＋」から送った1通（写真・観光スポット・旅行プランの知らせ）。打った文ではないので、断られても欄に戻さない
        let item = log.outgoing.first { $0.clientId == clientId }
        let attached = item?.attached == true
        // 写真の頁から持ってきた写真を付けた1通（打った文も入っている。断られたら文は欄に戻す）
        let draftPhoto = quoting.map { q in log.outgoing.contains { $0.clientId == clientId && $0.photo?.id == q.photoId } } ?? false
        do {
            let result = try await environment.dm.send(conversationId, text: text, clientId: clientId, photoId: photoId,
                                                       tripPlanId: tripPlanId)
            let arrived = result.message.keepingSentPlan(item?.plan)
            log.succeed(clientId, with: arrived)
            outbox.delivered(clientId, on: place, message: arrived)
            if draftPhoto { photoDraft.succeeded() }
            await afterDelivered()
        } catch let refused as DMService.Refused {
            probe.refusals += 1
            let refusal = DMSendRules.refusal(status: refused.status, code: refused.code, draftPhoto: draftPhoto, attached: attached)
            switch DMSendRules.shown(refusal, isShowing: isShowing) {
            case .unavailable:
                _ = log.withdraw(clientId)
                outbox.withdrawn(clientId, on: place)
                // 打った文は控えに残す（また話せるようになったら欄に戻る）
                if DMSendRules.forgetsTypingDraft(item) { TypingDrafts.remember(text, on: place) }
                phase = .unavailable
            case .photoDraft:
                // 持ってきた写真の1通: 写真が見られなくなった・承認前なら札を下ろす。打った文は欄に戻す。
                // 承認前の断りは欄の上の一言（`photoDraftRow`）が言うので、ここでは出さない（`actionText`）
                photoDraft.refused(code: refused.code)
                if let back = log.withdraw(clientId), !back.isEmpty { returnToField(back) }
                actionError = DMPhotoDraftRules.actionText(code: refused.code, fallback: refused.errorDescription)
                outbox.withdrawn(clientId, on: place, toField: true, reason: actionError)
            case .attached:
                // 押し直しても通らない断り（承認前・送れない写真など）: 札を外し、欄の上に訳を出す
                _ = log.withdraw(clientId)
                actionError = DMAttach.refusalText(refused, planShared: planShared)
                outbox.withdrawn(clientId, on: place, reason: actionError)
            case .toField:
                // 吹き出しにせず、入力に戻す（URL・上限・ブロック中など。押し直しても通らない）
                if let back = log.withdraw(clientId) { returnToField(back) }
                outbox.withdrawn(clientId, on: place, toField: true, reason: refused.errorDescription)
                fieldError = refused.errorDescription
                if refused.code == "requestLimit" { await refreshSince() }
            case .retry:
                failed(clientId, refused, planShared: planShared)
            }
        } catch {
            failed(clientId, error, planShared: planShared)
        }
    }

    /// 送れなかった: 吹き出しに訳と「もう一度送る」を出す
    private func failed(_ clientId: String, _ error: Error, planShared: Bool) {
        let reason = (error as? LocalizedError)?.errorDescription ?? DMText.sendFailed
        log.fail(clientId, reason: reason)
        outbox.failed(clientId, on: place, reason: reason)
        if planShared { actionError = DMAttach.refusalText(error, planShared: true) }
    }

    /// 1通が送れたあと
    private func afterDelivered() async {
        // 受け取ったリクエストに返信した＝承認（受信箱へ移す）
        // 手元の会話も承認済みに（`accept()` と同じ・旅行プランの札などが止まったままにならない）
        if isIncomingRequest {
            store.apply { $0.accepting(conversationId) }
            meta = meta?.acceptedLocally
        }
        if isNew {
            // 1通目で会話ができた。会話をはじめから読み、受信箱にも出す（`since` はまだ無い）
            newSent += 1
            await adoptCreatedConversation()
        } else {
            // 残りの通数・置き場所はサーバーが正（送ったあとの姿を読み直す）
            await refreshSince()
        }
    }

    /// 断られた文を欄に戻す。送っている間に打ち足していても、送れなかった文は消さない（後ろに足す・`DMUnsend.draft`・2026-11-26）。
    /// 会話から戻っていても、欄に戻した文を覚え直す（次に開いたときに欄に戻す）
    private func returnToField(_ back: String) {
        let restored = DMUnsend.draft(current: draft.text, returning: back)
        restoredDraft = restored
        draft.text = restored
        TypingDrafts.remember(restored, on: .dm(conversationId))
    }

    /// 1通目のあと（または相手から先に届いたとき）、できた会話を読む。読めたら空の会話から抜ける（残りの通数はサーバーの値へ）。
    /// 読めなかった回は手元の数のまま（次に送れたとき・届いたときにもう一度読む）
    private func adoptCreatedConversation() async {
        if let fetched = try? await environment.dm.conversation(conversationId), !fetched.unchanged {
            meta = fetched
            log.merge(fetched.items)
            isNew = false
            // 相手の通が入っていた: いま見せたので既読にする（`refreshSince` と同じ）
            if fetched.items.contains(where: { !$0.mine }) { await markRead() }
        }
        await store.refresh(service: environment.dm, owner: auth.userId)
    }

    // MARK: - 送信の取り消し（2026-11-12）

    /// 押したらすぐ消し、文字だけの通は文を入力欄へ（送れる会話だけ）。答えで3つに分ける（`DMUnsend.Outcome`）:
    /// 消えた → そのまま。断られた（ブロックの関係など）→ 1通と欄を戻して赤の一言。分からない（時間切れ）→ 1通は戻すが
    /// 戻した文は欄に残す（サーバーで消えていたら次の読み直しで消え、文は失わない）
    /// 相手の1通のハートを付ける・外す（案7）。**答えを待たずに入れ替え**、断られたら戻して1行で知らせる
    private func toggleHeart(_ message: DMMessage) async {
        let on = !(log.messages.first(where: { $0.id == message.id })?.heart ?? message.heart)
        guard let before = log.setHeart(message.id, on) else { return }
        actionError = nil
        do {
            try await environment.dm.react(conversationId, messageId: message.id, heart: on)
        } catch {
            log.setHeart(message.id, before)
            actionError = DMHeart.failed
        }
    }

    private func unsend(_ message: DMMessage) async {
        guard let removed = log.unsend(message.id) else { return }
        // 見張り（UI テストのときだけ）: 押した時点から数える。答えを待つ間に届いた読み直しで戻っても `readded` に出る
        if PreviewSession.dm { unsendProbe.unsent.append(removed.id) }
        actionError = nil
        let before = draft.text
        let returned = DMUnsend.returnedText(removed, canSend: canSend).map { DMUnsend.draft(current: draft.text, returning: $0) }
        if let returned {
            restoredDraft = returned
            draft.text = returned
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
                let back = DMUnsend.draftAfterFailure(current: draft.text, returned: returned, before: before)
                restoredDraft = back
                draft.text = back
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
            meta = meta?.acceptedLocally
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
            outbox.removeAll(on: place)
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

extension DMConversationView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = DMConversationView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("header", D.type { (v: V) in v.header }),
            ("headerName", D.type { (v: V) in v.headerName }),
            ("moreMenu", D.type { (v: V) in v.moreMenu }),
            ("requestBand", D.type { (v: V) in v.requestBand }),
            ("thread", D.type { (v: V) in v.thread }),
            ("bubbleMenu", D.type { (v: V, a: DMMessage, b: String) in v.bubbleMenu(a, text: b) }),
            ("unsendButton", D.type { (v: V, a: DMMessage) in v.unsendButton(a) }),
            ("newIntro", D.type { (v: V) in v.newIntro }),
            ("storyCard", D.type { (v: V, a: DMMessage) in v.storyCard(for: a) }),
            ("photoCard", D.type { (v: V, a: DMMessage) in v.photoCard(for: a) }),
            ("tripPlanCard", D.type { (v: V, a: DMMessage) in v.tripPlanCard(for: a) }),
            ("footer", D.type { (v: V) in v.footer }),
            ("composer", D.type { (v: V) in v.composer }),
            ("photoDraftRow", D.type { (v: V, a: DMPhotoDraft) in v.photoDraftRow(a) }),
            ("attachTray", D.type { (v: V) in v.attachTray }),
            ("noteRow", D.type { (v: V, a: String, b: Bool) in v.noteRow(a, error: b) }),
            ("unavailableState", D.type { (v: V) in v.unavailableState }),
        ]
    }
}
