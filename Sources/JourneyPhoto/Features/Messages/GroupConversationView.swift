import SwiftUI
import UIKit

/// グループの会話（2026-11-20・札 #582・案「グループチャットを簡単に」の推奨 C の画面 2・画面 8）。
///
/// **1対1の会話の部品をそのまま使う**（吹き出し `DMBubble`・日付の区切り・写真の札 `DMPhotoCard`・入力欄 `DMComposer`・
/// 送る1通の控え `DMThreadLog`・圏外の帯）。グループで足したのは:
/// - 見出しに重ねた顔と名前と人数（押すと詳しい画面・右の丸い i も同じ）
/// - 相手の通の上に名前と顔（同じ人が続けて送ったら2通目から省く・`GroupRows`）
/// - 作った・足した・抜けた・名前を変えた、は会話の真ん中に短い1行（`GroupEventLine`）
/// - 空（作った直後）は重ねた顔と「けん、みおと話そう」と、はじめの一言の候補（押すと入力欄に入るだけ・AI ではない）
/// - 外されたグループは、外されるまでの話を読めるが送れない（欄の代わりに理由と「会話を削除」）
///
/// 上に「会話 | 写真」（2026-12-11・札 #875 の 6）。写真の側はグループの共同アルバム（`GroupAlbumTab`）。
///
/// 既読の人数・入力中の印は出さない（1対1と同じ）。読み直しは開いている間 15 秒ごと（`GroupRules.pollInterval`）と、
/// この会話の知らせが前面で届いたとき
struct GroupConversationView: View {

    let groupId: String
    /// 読む前の見出し（一覧の行・作った直後の答え）。無ければ読めてから出す
    var seed: GroupInfo? = nil
    /// 開いた直後に1回出す知らせ（「1人は入れられませんでした」など）
    var notice: String? = nil
    /// 抜けた・受信箱から消したあと（呼ぶ側が積みを戻す）。無ければ自分で閉じる
    var onLeft: (() -> Void)? = nil

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var store: DMInboxStore
    @EnvironmentObject private var push: PushCenter
    @ToastSender private var toasts
    @ObservedObject private var router = NotificationRouter.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    enum Phase: Equatable { case loading, loaded, failed, unavailable }

    @State private var phase: Phase = .loading
    @State private var info: GroupInfo?
    @State private var membership: GroupMembership?
    @State private var removed = false
    @State private var canSendHere = false
    /// 名前を引く表（メンバーと、見えている通を書いた人）
    @State private var names: [String: String] = [:]
    @State private var log = DMThreadLog()
    /// 欄の文（開いたときは、このグループの打ちかけの文から・`TypingDrafts`）。箱をこの画面は見張らず、欄の部品（`DMComposer`）だけが見張る（1字ごとに会話ごと描き直さない・
    /// 2026-12-13・軽量化・札 #899）。文が変わったときの始末は `edited(old:new:)`
    @State private var draft = TextDraft()
    @State private var fieldError: String?
    @State private var restoredDraft: String?
    /// 送るために欄を空にした（1対1の会話と同じ・`TypingDrafts.fieldChanged`）
    @State private var clearedToSend = false
    @State private var actionError: String?
    @State private var working = false
    @FocusState private var fieldFocused: Bool
    @State private var threadWidth: CGFloat = 0
    /// いちばん下の近くにいるか（`DMBottomFollow`）と、離れて読んでいる間に届いた通があるか（`DMNewMessagesButton`）
    @State private var follow = DMBottomFollow()
    @State private var hasNew = false
    @State private var showDetail = false
    @State private var profileTarget: String?
    @State private var reportTarget: ReportTarget?
    @State private var blockTarget: BlockTarget?
    @State private var openedPhoto: Photo?
    @State private var openedPhotoIsPublic = true
    @State private var openingPhoto = false
    @State private var shownNotice: GroupConversationNotice?
    /// 上の「会話 | 写真」。写真の側の中身は札を替えても残す（`GroupAlbumModel`）
    @State private var tab: GroupScreenTab = .chat
    @StateObject private var album = GroupAlbumModel()
    /// UI テストのときだけ（`-JPPreviewGroups`）: 送った・読み直した回数といまの通の数を見えない要素に出す
    @State private var probe = (sends: 0, loads: 0, details: 0)

    struct ReportTarget: Identifiable, Equatable {
        let report: ReportSheet.GroupReport
        let authorId: String?
        var id: String { report.messageId ?? "group" }
    }

    struct BlockTarget: Identifiable, Equatable {
        let userId: String
        let name: String
        var id: String { userId }
    }

    private var conversationKey: String { GroupText.conversationId(groupId: groupId) }
    /// 送っている・送れなかった通の箱と、その置き場（1対1の会話と同じ・`DMOutbox`）
    private var outbox: DMOutbox { DMOutbox.shared }
    private var place: TypingDrafts.Place { .group(groupId) }
    private var shownInfo: GroupInfo? { info ?? seed ?? store.groups.groups.first { $0.id == groupId }?.info }
    private var title: String { shownInfo.map(GroupText.title) ?? L("グループ", "Group") }
    private var canSend: Bool { phase == .loaded && canSendHere && !removed }
    /// 今の文で送れるか
    private func sendEnabled(_ text: String) -> Bool {
        canSend && !connectivity.isOffline && !log.isSending && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    /// 見せる通（ブロックした人の通は外す。真ん中の1行は残す）
    private var visible: [DMMessage] {
        let blocked = hidden.blockedUserIds
        return log.messages.filter { $0.groupEvent != nil || !blocked.contains($0.from) }
    }
    private var photoIsOpen: Binding<Bool> {
        Binding(get: { openedPhoto != nil }, set: { if !$0 { openedPhoto = nil } })
    }

    // **画面は段に分け、段の頭と重い部品を型の境目（`viewTypeBoundary`）で切る**（2026-12-25・札 #1074。写真の詳細が
    // 型の入れ子の深さで落ちた #1068 と同じ直し）。修飾子や部品を足すときは近い段に入れ、`ScreenTypeStackTests` の上限（24）を守る
    var body: some View { screenLoads }

    /// 中身の段: 「会話 | 写真」の札と、選んだ側の中身
    private var screenTabs: some View {
        VStack(spacing: 0) {
            // 外されたグループ・見られないグループには写真の側を出さない（読み込み中も札は出しておき、形を変えない）
            if showsTabs {
                ProfileTabBar(tabs: GroupScreenTab.allCases, selection: $tab,
                              detail: { GroupAlbumRules.tabDetail($0, shownCount: album.shownCount) },
                              movesContent: false)
            }
            if showsTabs && tab == .photos {
                GroupAlbumTab(groupId: groupId, title: title, model: album)
            } else {
                conversation.viewTypeBoundary()
            }
        }
        // 届いたリンクのうち、このサイトの写真・人・観光スポットは会話の上に積む（1対1と同じ）
        .modifier(ConversationLinks(notice: $actionError))
        // 写真の側へ替えると会話は作り直されるので、戻ったら下から見せる。
        // 写真を見ている間は開いている会話に数えない（届いた通の帯と印を出す）。会話に戻ったら読み直す
        .onChange(of: tab) { _, tab in
            follow = DMBottomFollow()
            hasNew = false
            if tab.readsChat {
                router.conversationOpened(conversationKey)
                Task { await load(quiet: true) }
            } else {
                router.conversationClosed(conversationKey)
            }
        }
        // 写真を足したあと: 一言を出し、会話の「写真を足しました」の1行を読み直す（写真の側にいる間は、会話に戻ったときに読む）
        .onChange(of: album.notice) { _, notice in
            guard let notice else { return }
            shownNotice = notice
            album.clearNotice(notice)
            if phase == .loaded { Task { await load(quiet: true, withDetail: false) } }
        }
    }

    /// 見出しの段: 上の一言と、上のバー
    private var screenBar: some View {
        screenTabs
        .viewTypeBoundary()
        .overlay(alignment: .top) {
            if let shownNotice {
                DMActionToast(text: shownNotice.text)
                    .padding(.top, JPSpace.xs)
                    .transition(.opacity)
                    .accessibilityIdentifier("group.notice")
                    .task(id: shownNotice.id) {
                        try? await Task.sleep(for: DMActionToast.duration)
                        if !Task.isCancelled, self.shownNotice == shownNotice { self.shownNotice = nil }
                    }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if PreviewSession.groups {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .accessibilityIdentifier("group.probe")
                    .accessibilityValue("sends=\(probe.sends) loads=\(probe.loads) details=\(probe.details) count=\(log.messages.count)"
                                        + " members=\(shownInfo?.memberCount ?? 0) removed=\(removed)")
            }
        }
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { header.viewTypeBoundary() }
            ToolbarItem(placement: .topBarTrailing) {
                if phase == .loaded && !removed { infoButton.viewTypeBoundary() }
            }
        }
    }

    /// 行き先とシートの段
    private var screenDestinations: some View {
        screenBar
        .viewTypeBoundary()
        .navigationDestination(isPresented: $showDetail) {
            GroupDetailView(groupId: groupId, seed: membership, info: shownInfo, names: names,
                            onChange: { changed in
                                membership = changed
                                info = changed.group
                                Task { await load(quiet: true) }
                            },
                            onLeft: left)
        }
        .navigationDestination(item: $profileTarget) { userId in
            UserProfileView(userId: userId)
        }
        .navigationDestination(isPresented: photoIsOpen) {
            if let openedPhoto { PhotoDetailView(photo: openedPhoto, fromPublicFeed: openedPhotoIsPublic) }
        }
        .sheet(item: $reportTarget) { target in
            ReportSheet(photoId: "", ownerId: target.authorId, group: target.report)
        }
        .alert(blockTarget.map { BlockConfirmationText.title($0.name) } ?? "",
               isPresented: Binding(get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } }),
               presenting: blockTarget) { target in
            Button(L("ブロック", "Block"), role: .destructive) { Task { await block(target.userId) } }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: { _ in
            Text(BlockConfirmationText.message)
        }
    }

    /// 読み込みと、出入りの段
    private var screenLoads: some View {
        screenDestinations
        .viewTypeBoundary()
        .task(id: groupId) {
            if let notice { shownNotice = GroupConversationNotice(text: notice) }
            await load()
        }
        .task(id: "\(groupId)#\(scenePhase == .active)") { await poll() }
        // 前に送れなかった通を戻し、離れている間に片づいた通を受け取る（1対1の会話と同じ）
        .task(id: groupId) {
            let settlements = outbox.settlements(on: place)
            log.adopt(outbox.items(on: place))
            for await settled in settlements { take(settled) }
        }
        .onAppear { if tab.readsChat { router.conversationOpened(conversationKey) } }
        // 打ちかけの文を欄に戻す（1対1の会話と同じ・`TypingDrafts`・2026-11-30）
        .onAppear { if draft.text.isEmpty { draft.text = TypingDrafts.recalled(.group(groupId)) } }
        // 写真の側では、もう閉じた扱いになっている。ここでも閉じると、知らせから同じグループを開き直した新しい画面の分まで閉じる
        .onDisappear { if tab.readsChat { router.conversationClosed(conversationKey) } }
        // この会話の知らせが前面で届いた: 待たずに読み直す
        .onChange(of: router.dmArrival) { _, arrival in
            guard arrival.conversationId == conversationKey, phase == .loaded else { return }
            Task { await load(quiet: true, withDetail: false) }
        }
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, phase == .failed { Task { await load() } }
        }
    }

    /// 欄の文が変わった（`DMComposer` が呼ぶ）。上限で切り、打ちかけの文を覚え、打ち始めたら断りの文を消す
    private func edited(old: String, new: String) {
        let kept = PostLimits.limited(old: old, new: new, limit: DMRules.textMax)
        if kept != new { draft.text = kept }
        // 打ちかけの文を覚える。送るために空にした回は触らない（`keep` が箱へ移してある）
        TypingDrafts.fieldChanged(kept, on: .group(groupId), clearedToSend: clearedToSend)
        clearedToSend = false
        if new == restoredDraft { return }
        restoredDraft = nil
        if fieldError != nil, !new.isEmpty, new != old { fieldError = nil }
    }

    private var showsTabs: Bool { phase != .unavailable && !removed }

    /// 会話の側（2026-12-11 に「会話 | 写真」の札の下へ移した。中身は前のまま）
    private var conversation: some View {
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
                    // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・1対1の会話と同じ・`DMOfflineStrip.showsFailure`）
                    if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                        ErrorBanner(title: L("会話を読み込めませんでした", "Couldn't load the conversation"),
                                    message: DMText.loadFailedMessage) {
                            Task { await load() }
                        }
                        .padding(.top, JPSpace.emptyTop)
                    }
                }
                .frame(maxHeight: .infinity)
                composer.disabled(true)
            case .unavailable:
                unavailableState
            case .loaded:
                thread.viewTypeBoundary()
                footer.viewTypeBoundary()
            }
        }
    }

    // MARK: - 見出し

    /// 重ねた顔 34・名前 17・人数 12（押すと詳しい画面）。1対1の見出し（顔 32・名前 17・@ユーザー名 12）と同じ並び
    private var header: some View {
        Button { if phase == .loaded && !removed { showDetail = true } } label: {
            HStack(spacing: JPSpace.xs) {
                GroupFaces(faces: shownInfo?.faces ?? [], size: GroupLook.headerFaces)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(JPFont.headline)
                        .foregroundStyle(removed ? WebTheme.text3 : WebTheme.text)
                        .lineLimit(1)
                    if let count = shownInfo?.memberCount, count > 0 {
                        Text(GroupText.memberCount(count))
                            .font(JPFont.caption.monospacedDigit())
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([title, shownInfo.map { GroupText.memberCount($0.memberCount) }].compactMap { $0 }.joined(separator: "、"))
        .accessibilityHint(L("グループの詳しい画面を開きます", "Opens the group details"))
        .accessibilityIdentifier("group.header")
    }

    private var infoButton: some View {
        Button { showDetail = true } label: {
            Image(systemName: "info.circle").webToolbarIcon().appHeaderHitArea()
        }
        .accessibilityLabel(L("グループの詳しい画面", "Group details"))
        .accessibilityIdentifier("group.info")
    }

    // MARK: - 会話

    private var thread: some View {
        ScrollViewReader { proxy in
            threadScroll
            .viewTypeBoundary()
            // 昔のやりとりから写真や人の頁を開いて戻ったときは、読んでいた所のまま
            .onAppear { if follow.isNear { proxy.scrollTo(Self.bottomId, anchor: .bottom) } }
            .onChange(of: log.messages.count + log.outgoing.count) { old, new in
                guard DMBottomScroll.follows(isNear: follow.isNear, sending: log.isSending) else {
                    if new > old, let last = visible.last, !last.mine, last.id == log.messages.last?.id { hasNew = true }
                    return
                }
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
        .accessibilityIdentifier("group.conversation")
    }

    /// 通の並び（送る・追う・新しい通の知らせは `thread`）
    private var threadScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                // 数えるのは届いた通の全部（隠している通も、サーバーの上限には入っている）
                if DMRetention.showsNotice(log.messages, room: .group) { DMRetentionLine() }
                let rows = GroupRows.build(visible)
                ForEach(rows) { row in
                    if row.startsDay, let date = ServerDate.parse(row.message.t) {
                        DMDayDivider(text: DMText.dayLabel(date))
                    }
                    rowView(row).id(row.id)
                }
                if !GroupRows.hasConversation(visible) && log.outgoing.isEmpty && canSend {
                    emptyIntro.viewTypeBoundary()
                }
                ForEach(log.outgoing) { item in
                    DMBubble(text: item.text, mine: true, time: nil,
                             maxWidth: DMLook.bubbleMaxWidth(container: threadWidth), outgoing: item.phase,
                             onRetry: { Task { await retry(item.clientId) } })
                        .modifier(DMUnsentMenu(item: item) { removeUnsent(item.clientId) })
                        .id(item.clientId)
                }
                Color.clear.frame(height: 1).id(Self.bottomId)
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xxs)
            .padding(.bottom, JPSpace.s)
            .onGeometryChange(for: DMScrollPoint.self) { proxy in DMScrollPoint(proxy) } action: { point in
                follow.moved(to: point)
                if hasNew, follow.isNear { hasNew = false }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { width in
            threadWidth = width
        }
    }

    private static let bottomId = "group.bottom"

    /// 1通ぶんの部品。写真の札と吹き出しは並びの別々の子なので、まとめて包まず1つずつ型の境目で切る
    @ViewBuilder
    private func rowView(_ row: GroupRow) -> some View {
        let message = row.message
        if let event = message.groupEvent {
            GroupEventLine(text: GroupText.event(event, actor: message.from, names: names, me: auth.userId))
        } else if message.mine {
            if message.hasPhoto { photoCard(message).viewTypeBoundary() }
            if let text = message.bubbleText {
                DMBubble(text: text, mine: true, time: row.time, joinsPrevious: row.joinsPrevious,
                         maxWidth: DMLook.bubbleMaxWidth(container: threadWidth))
                    .contextMenu {
                        Button { copy(text) } label: { Label(L("コピー", "Copy"), systemImage: "doc.on.doc") }
                    }
                    .viewTypeBoundary()
            } else if let time = row.time {
                DMTimeLabel(text: time, mine: true)
            }
        } else {
            theirs(row).viewTypeBoundary()
        }
    }

    /// 相手の通: 上に名前（続きの2通目からは省く）、左に顔（1かたまりの最初の1通だけ・続きは同じ幅を空ける）
    private func theirs(_ row: GroupRow) -> some View {
        let message = row.message
        let name = GroupText.name(message.from, in: names, me: auth.userId)
        return VStack(alignment: .leading, spacing: 2) {
            if row.showsSender {
                Text(name)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .padding(.leading, GroupLook.senderIndent + JPSpace.xxs)
                    .padding(.top, JPSpace.xxs)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .bottom, spacing: GroupLook.senderGap) {
                if row.showsSender {
                    // 見た目は 28、当たりは 44（外へ 8 ずつ広げ、並びの幅は 28 のまま）
                    Button { profileTarget = message.from } label: {
                        DMAvatar(userId: message.from, name: names[message.from], size: GroupLook.senderAvatar)
                            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-GroupLook.senderHitSlack)
                    .accessibilityLabel(L("\(name)のプロフィール", "\(name)'s profile"))
                } else {
                    Color.clear.frame(width: GroupLook.senderAvatar, height: 1)
                }
                theirContent(row, name: name).viewTypeBoundary()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 相手の通の中身（写真の札と吹き出し）
    private func theirContent(_ row: GroupRow, name: String) -> some View {
        let message = row.message
        return VStack(alignment: .leading, spacing: 6) {
            if message.hasPhoto {
                // 相手の写真の札にも長押しの通報・ブロック（写真だけの通でも届く・2026-11-20 確かめ役の指摘）
                DMPhotoCard(message: message, blocked: hidden.blockedUserIds, opening: openingPhoto, menuEnabled: true,
                            onOpen: { quote in Task { await openPhoto(quote) } },
                            menu: { theirMenu(message, name: name, text: nil) })
            }
            if let text = message.bubbleText {
                DMBubble(text: text, mine: false, time: row.time, joinsPrevious: row.joinsPrevious,
                         maxWidth: DMLook.bubbleMaxWidth(container: threadWidth - GroupLook.senderIndent))
                    .contextMenu { theirMenu(message, name: name, text: text) }
                    .accessibilityLabel("\(name): \(text)")
            } else if let time = row.time {
                DMTimeLabel(text: time, mine: false)
            }
        }
    }

    /// 吹き出しの文をコピーして、押せたことを知らせる（1対1の会話と同じ・2026-12-21 細かい直し 8。前は何も返らなかった）
    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        toasts.show(DMBubble.copiedNotice)
    }

    /// 相手の文の長押し: コピー・通報・ブロック（言葉と印は DM・旅行プランの会話と同じ）
    @ViewBuilder
    private func theirMenu(_ message: DMMessage, name: String, text: String?) -> some View {
        if let text {
            Button { copy(text) } label: { Label(L("コピー", "Copy"), systemImage: "doc.on.doc") }
        }
        Button {
            reportTarget = ReportTarget(report: .init(groupId: groupId, messageId: message.id, authorName: name, text: text),
                                        authorId: message.from)
        } label: { Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol) }
        Button(role: .destructive) { blockTarget = BlockTarget(userId: message.from, name: name) } label: {
            Label(L("ブロック", "Block"), systemImage: "hand.raised")
        }
    }

    private func photoCard(_ message: DMMessage) -> some View {
        DMPhotoCard(message: message, blocked: hidden.blockedUserIds, opening: openingPhoto) { quote in
            Task { await openPhoto(quote) }
        }
    }

    /// 空の会話（作った直後）: 重ねた顔・「けん、みおと話そう」・はじめの一言の候補（押すと入力欄に入るだけ・送らない）
    private var emptyIntro: some View {
        VStack(spacing: JPSpace.xs) {
            GroupFaces(faces: shownInfo?.faces ?? [], size: GroupLook.largeFaces)
                .padding(.bottom, JPSpace.xxs)
            if let shownInfo {
                Text(GroupText.emptyTitle(shownInfo))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.center)
            }
            HStack(spacing: JPSpace.xs) {
                ForEach(GroupRules.starters, id: \.self) { phrase in
                    PillChip(title: phrase, selected: false) {
                        draft.text = GroupRules.starterDraft(current: draft.text, adding: phrase)
                        fieldFocused = true
                    }
                    .accessibilityIdentifier("group.starter")
                }
            }
            .padding(.top, JPSpace.xxs)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, JPSpace.xl)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("group.empty")
    }

    // MARK: - 下

    @ViewBuilder
    private var footer: some View {
        if removed {
            VStack(spacing: JPSpace.xs) {
                Text(L("グループから外されたため、メッセージを送れません。", "You were removed from this group, so you can't send messages."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionError {
                    DMNoteRow(text: actionError, error: true)
                }
                forgetButton.viewTypeBoundary()
            }
            .jpBottomBar()
        } else {
            composer
        }
    }

    /// 外されたグループを受信箱から消す
    private var forgetButton: some View {
        Button { Task { await forget() } } label: {
            Text(L("会話を削除", "Delete chat")).jpOutlineButton(.regular, tone: .danger, fullWidth: true)
        }
        .buttonStyle(.plain)
        .disabled(working || connectivity.isOffline)
        .accessibilityIdentifier("group.removed.forget")
    }

    private var composer: some View {
        DMComposer(draft: draft, focus: $fieldFocused, canType: canSend, sendEnabled: sendEnabled(_:),
                   onEdit: edited(old:new:), hasError: fieldError != nil,
                   fieldLabel: L("\(title) へのメッセージ", "Message to \(title)"),
                   onSend: { Task { await send() } }) {
            if let actionError {
                DMNoteRow(text: actionError, error: true)
            }
            if let fieldError {
                DMNoteRow(text: fieldError, error: true)
                    .accessibilityIdentifier("group.fieldError")
            }
        }
    }

    // MARK: - 見られない

    private var unavailableState: some View {
        ScrollView {
            EmptyState(icon: nil, title: L("このグループは表示できません", "This group isn't available"),
                       message: L("グループから抜けたか、グループが無くなりました。",
                                  "You left the group, or it no longer exists."),
                       actionTitle: L("受信箱に戻る", "Back to inbox"),
                       actionIdentifier: "group.unavailable.back") {
                dismiss()
            }
            .padding(.top, JPSpace.emptyTop)
        }
    }

    // MARK: - 読む

    /// 読む。`withDetail` が偽（15 秒ごとの読み直し）なら会話だけを読み、メンバーが変わる1行が来たときだけ詳しい中身も読む。
    /// **写真の側を見ている間は読まない**（読むと既読になる・`GroupScreenTab.readsChat`）。会話に戻ったときに読む
    private func load(quiet: Bool = false, withDetail: Bool = true) async {
        guard tab.readsChat else { return }
        if !quiet && phase != .loaded { phase = .loading }
        // 読み始めたときの通（待っている間に送れた1通・別の読み直しで届いた通は置き換えで消さない）
        let startedWith = Set(log.messages.map(\.id))
        do {
            let page = try await environment.groups.messages(groupId)
            let fresh = page.messages.map(\.asDM)
            let detail = withDetail || GroupRows.changesMembers(old: log.messages, new: fresh)
                ? try? await environment.groups.detail(groupId) : nil
            if PreviewSession.groups, detail != nil { probe.details += 1 }
            guard !Task.isCancelled else { return }
            if PreviewSession.groups { probe.loads += 1 }
            var known = names
            for face in page.members { known[face.id] = face.name }
            if let detail {
                info = detail.group
                membership = detail.membership
                for m in detail.membership?.members ?? [] { known[m.id] = m.name }
                for f in detail.group.faces { known[f.id] = known[f.id] ?? f.name }
            }
            names = known
            removed = page.state == .removed
            canSendHere = page.canSend
            log.replace(with: fresh, keepingAddedSince: startedWith)
            // 答えは落ちたが届いていた通は、箱からも外す
            outbox.remove(Set(log.messages.map(\.id)), on: place)
            phase = .loaded
            // サーバーは読んだ位置を進めた。点と通知センターも合わせる
            store.applyGroups { $0.markingRead(groupId) }
            await push.removeDelivered(conversationId: conversationKey)
        } catch let refused as DMService.Refused where refused.status == 404 {
            guard !Task.isCancelled else { return }
            phase = .unavailable
            // 別の端末で抜けた・グループが無くなった: 送れなかった通も残さない
            if refused.code == "notFound" { outbox.removeAll(on: place) }
        } catch {
            guard !Task.isCancelled else { return }
            // 一度読めていれば中身を残す（読み直しの失敗で消さない）
            if phase != .loaded { phase = .failed }
        }
    }

    private func poll() async {
        guard scenePhase == .active else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: GroupRules.pollInterval)
            guard !Task.isCancelled, phase == .loaded, !connectivity.isOffline, !log.isSending else { continue }
            await load(quiet: true, withDetail: false)
        }
    }

    // MARK: - 送る

    private func send() async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard sendEnabled(draft.text), !text.isEmpty else { return }
        let clientId = DMRules.newClientId()
        guard log.begin(text: text, clientId: clientId) else { return }
        keep(clientId)
        clearedToSend = true
        draft.text = ""
        fieldError = nil
        await deliver(text: text, clientId: clientId)
    }

    private func retry(_ clientId: String) async {
        guard !connectivity.isOffline, !log.isSending, let text = log.retry(clientId) else { return }
        keep(clientId)
        await deliver(text: text, clientId: clientId)
    }

    /// 送り始めた1通を箱に覚え、打った文を欄の控えから外す（1対1の会話と同じ）
    private func keep(_ clientId: String) {
        guard let item = log.outgoing.first(where: { $0.clientId == clientId }) else { return }
        outbox.put(item, on: place)
        TypingDrafts.sent(item.text, on: place)
    }

    /// 送れなかった1通を消す（長押しの「削除」）
    private func removeUnsent(_ clientId: String) {
        _ = log.withdraw(clientId)
        outbox.remove([clientId], on: place)
    }

    /// 前に開いていた画面から送った1通が片づいた（この画面が送った分は `deliver` が済ませている）
    private func take(_ settled: DMOutbox.Settled) {
        switch settled.outcome {
        case .failed:
            log.adopt(outbox.items(on: place))
        case .delivered(let message):
            log.succeed(settled.clientId, with: message)
        case .withdrawn(let toField, let reason):
            guard let back = log.withdraw(settled.clientId) else { return }
            if toField { returnToField(back) }
            fieldError = reason
        }
    }

    private func deliver(text: String, clientId: String) async {
        if PreviewSession.groups { probe.sends += 1 }
        do {
            let sent = try await environment.groups.send(groupId, text: text, clientId: clientId)
            log.succeed(clientId, with: sent.asDM)
            outbox.delivered(clientId, on: place, message: sent.asDM)
        } catch let refused as DMService.Refused {
            if refused.status == 404 && refused.code == "notFound" {
                _ = log.withdraw(clientId)
                outbox.withdrawn(clientId, on: place)
                // 打った文は控えに残す
                TypingDrafts.remember(text, on: place)
                phase = .unavailable
            } else if GroupText.returnsToField(code: refused.code), router.openConversationId == conversationKey {
                // 会話を見ていない間の断りは、訳を付けて吹き出しに残す（下・`DMSendRules.shown` と同じ考え）
                if let back = log.withdraw(clientId) { returnToField(back) }
                outbox.withdrawn(clientId, on: place, toField: true, reason: refused.groupMessage)
                fieldError = refused.groupMessage
            } else {
                failed(clientId, reason: refused.groupMessage)
            }
        } catch {
            failed(clientId, reason: (error as? LocalizedError)?.errorDescription ?? DMText.sendFailed)
        }
    }

    /// 送れなかった: 吹き出しに訳と「もう一度送る」を出す
    private func failed(_ clientId: String, reason: String) {
        log.fail(clientId, reason: reason)
        outbox.failed(clientId, on: place, reason: reason)
    }

    /// 断られた文を欄に戻す。送っている間に打ち足していても、送れなかった文は消さない（後ろに足す・`DMUnsend.draft`・2026-11-26）
    private func returnToField(_ back: String) {
        let restored = DMUnsend.draft(current: draft.text, returning: back)
        restoredDraft = restored
        draft.text = restored
        // 会話から戻っていても、欄に戻した文を覚え直す（次に開いたときに欄に戻す）
        TypingDrafts.remember(restored, on: .group(groupId))
    }

    // MARK: - 操作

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

    private func block(_ userId: String) async {
        actionError = nil
        do {
            try await hidden.blockAndHide(userId, environment: environment)
        } catch {
            actionError = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }

    /// 外されたグループを受信箱から消す（`DELETE …/members/{自分}`）
    private func forget() async {
        guard let me = auth.userId, !working else { return }
        working = true
        defer { working = false }
        actionError = nil
        do {
            try await environment.groups.removeMember(groupId, userId: me)
            left()
        } catch {
            actionError = GroupText.message(for: error, fallback: L("消せませんでした", "Couldn't remove"))
        }
    }

    /// 抜けた・消した: 一覧から外して閉じる
    private func left() {
        store.applyGroups { $0.removing(groupId) }
        outbox.removeAll(on: place)
        showDetail = false
        if let onLeft { onLeft() } else { dismiss() }
    }
}

extension GroupConversationView {
    /// 段と重い部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る・札 #1074）。値は作らず、型だけから取る
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = GroupConversationView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("screenTabs", D.type { (v: V) in v.screenTabs }),
            ("screenBar", D.type { (v: V) in v.screenBar }),
            ("screenDestinations", D.type { (v: V) in v.screenDestinations }),
            ("screenLoads", D.type { (v: V) in v.screenLoads }),
            ("conversation", D.type { (v: V) in v.conversation }),
            ("header", D.type { (v: V) in v.header }),
            ("infoButton", D.type { (v: V) in v.infoButton }),
            ("thread", D.type { (v: V) in v.thread }),
            ("threadScroll", D.type { (v: V) in v.threadScroll }),
            ("emptyIntro", D.type { (v: V) in v.emptyIntro }),
            ("footer", D.type { (v: V) in v.footer }),
            ("forgetButton", D.type { (v: V) in v.forgetButton }),
            ("composer", D.type { (v: V) in v.composer }),
            ("unavailableState", D.type { (v: V) in v.unavailableState }),
            ("rowView", D.type { (v: V, r: GroupRow) in v.rowView(r) }),
            ("theirs", D.type { (v: V, r: GroupRow) in v.theirs(r) }),
            ("theirContent", D.type { (v: V, r: GroupRow) in v.theirContent(r, name: "") }),
            ("photoCard", D.type { (v: V, m: DMMessage) in v.photoCard(m) }),
        ]
    }
}
