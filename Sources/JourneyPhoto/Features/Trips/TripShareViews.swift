import SwiftUI
import UIKit

/// 旅行プランを仲間と使う画面の部品（2026-11-12・資料「SNS をもっと SNS に」2b・札 #553）。
///
/// 旅行プランの詳細（`TripPlanDetailView`）の題・日付の下に置く:
///   - 共有していないプラン: 「仲間を誘う」（DM から作ったプランは「[名前] と共有する」）
///   - 共有したプラン: 「N人」と顔の段・「仲間を誘う」・「日程 | 会話」の切り替え
/// 新しいタブ・設定の行は足さない（「直感的で簡単に」）。誘うのは 2 回（仲間を誘う → LINE で送る）。
///
/// 色（2026-11-12 判断・板 DesignSystem「黒塗りの真鍮」）: 写真の無い画面なので、主ボタン（共有する・LINE で送る）は
/// 真鍮の塗りに墨。誘うの丸ボタンは線のボタン。選んでいる切り替えは面の段 `surface8`（`VisitedMapScreen` と同じ形）、
/// 会話の未読は真鍮の点（受信箱と同じ `BrassDot`）。吹き出しは DM と同じ（`DMBubble`）

/// DM の会話から作ったプランを共有する相手（2a の流れの最後）
struct TripSharePeer: Equatable {
    let id: String
    let name: String
}

/// 共有の段（題・日付の下）
struct TripShareStrip: View {
    let plan: TripPlan
    let members: [TripMember]
    /// DM から作ったプランの相手（まだ共有していなければ「[名前] と共有する」を出す）
    let peer: TripSharePeer?
    let working: Bool
    @Binding var tab: TripShareText.Tab
    let chatUnread: Bool
    let onShareWithPeer: () -> Void
    let onInvite: () -> Void
    /// 「仲間を誘う」をこの段に出すか。**日程の画面では出さない**（2026-11-16 判断・使い勝手の見直し A6:
    /// 「日付」の欄と同じ行の右へ移した・`TripPlanDetailView.inviteButton`）。会話の画面では今どおりここ
    var showsInvite = true

    /// 段に出すものがあるか（無ければ日程の画面は段ごと置かない。空の段で余白だけ空けない）
    nonisolated static func hasContent(plan: TripPlan, peer: TripSharePeer?, showsInvite: Bool) -> Bool {
        showsInvite || plan.share != nil || peer != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            if let peer, !(plan.share?.memberIds.contains(peer.id) ?? false) {
                peerCard(peer)
            }
            if showsInvite || plan.share != nil || (peer != nil && plan.share == nil) {
                row
            }
            if plan.share != nil {
                tabPicker
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripShare.strip")
    }

    /// 人数と顔（共有したプラン）・共有の説明（DM の相手）・誘う
    private var row: some View {
        HStack(spacing: JPSpace.s) {
            if let share = plan.share {
                Text(TripShareText.memberCount(share.memberIds.count))
                    .font(JPFont.footnote.monospacedDigit())
                    .foregroundStyle(WebTheme.text2)
                faces(share.memberIds)
            } else if let peer, plan.share == nil {
                Text(TripShareText.shareNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(peer.id.isEmpty)
            }
            Spacer(minLength: 0)
            if showsInvite {
                Button(action: onInvite) {
                    Label(TripShareText.invite, systemImage: "person.badge.plus")
                        .font(JPFont.footnote.weight(.semibold))
                        .jpOutlineButton(.regular, tone: .plain, fullWidth: false)
                }
                .buttonStyle(.plain)
                .disabled(working)
                .accessibilityIdentifier("tripShare.invite")
            }
        }
    }

    private func peerCard(_ peer: TripSharePeer) -> some View {
        Button(action: onShareWithPeer) {
            HStack(spacing: JPSpace.xs) {
                DMAvatar(userId: peer.id, name: peer.name, size: 28)
                Text(TripShareText.shareWith(peer.name))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.accentText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if working { ProgressView().tint(WebTheme.accentText) }
            }
            .padding(.horizontal, JPSpace.m)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(WebTheme.accentFill, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(working)
        .accessibilityHint(TripShareText.shareNote)
        .accessibilityIdentifier("tripShare.withPeer")
    }

    private func faces(_ ids: [String]) -> some View {
        HStack(spacing: -8) {
            ForEach(Array(ids.prefix(5)), id: \.self) { id in
                let member = members.first { $0.id == id }
                DMAvatar(userId: id, deleted: member?.deleted == true, name: member?.name, username: member?.username, size: 28)
                    .overlay(Circle().strokeBorder(WebTheme.background, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(members.map(\.name).joined(separator: "、"))
        .accessibilityIdentifier("tripShare.faces")
    }

    /// 「日程 | 会話 | お金のメモ | 写真」（板「表示の切替」）。会話に未読があれば真鍮の点。
    /// 写真（みんなの一冊）は 2026-12-14 に後ろへ足した（今ある3つの位置を動かさない）。
    /// 2026-12-16（頁28 案3）: 4つが1列に入らない幅と文字の大きさでは **2つずつ2段** に並べる
    /// （前は 0.8 まで縮めても「お金のメモ」が切れていた）。並び順は同じ
    private var tabPicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                ForEach(tabSpecs, id: \.id) { segment($0) }
            }
            VStack(spacing: 2) {
                HStack(spacing: 2) { ForEach(tabSpecs.prefix(2), id: \.id) { segment($0) } }
                HStack(spacing: 2) { ForEach(tabSpecs.suffix(2), id: \.id) { segment($0) } }
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: JPRadius.field))
    }

    private struct TabSpec {
        let value: TripShareText.Tab
        let title: String
        let id: String
        let dot: Bool
    }

    private var tabSpecs: [TabSpec] {
        [
            TabSpec(value: .days, title: L("日程", "Plan"), id: "tripShare.tab.days", dot: false),
            TabSpec(value: .chat, title: L("会話", "Chat"), id: "tripShare.tab.chat", dot: chatUnread),
            TabSpec(value: .money, title: L("お金のメモ", "Money"), id: "tripShare.tab.money", dot: false),
            TabSpec(value: .book, title: TripBookTogether.tabTitle, id: "tripShare.tab.book", dot: false),
        ]
    }

    /// 1列は4つが同じ幅に割れるので、合計が入っても1つがわずかに足りないことがある。そのぶんだけ 0.8 まで縮める
    /// （大きく足りないときは `ViewThatFits` が2段にする）
    private func segment(_ spec: TabSpec) -> some View {
        let value = spec.value, title = spec.title, dot = spec.dot
        return Button { tab = value } label: {
            HStack(spacing: 6) {
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                if dot { BrassDot().accessibilityHidden(true) }
            }
            .font(tab == value ? JPFont.bodyEmphasis : JPFont.body)
            .foregroundStyle(tab == value ? WebTheme.foreground : WebTheme.text2)
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
            .background(tab == value ? WebTheme.surface8 : Color.clear, in: RoundedRectangle(cornerRadius: JPRadius.s))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dot ? L("\(title)、未読あり", "\(title), unread") : title)
        .accessibilityAddTraits(tab == value ? [.isSelected] : [])
        .accessibilityIdentifier(spec.id)
    }
}

/// 「[題]に誘う」のシート（リンク・LINE で送る・リンクをコピー・ほかのアプリ）
struct TripInviteSheet: View {
    let title: String
    let link: TripInviteLink?
    let failed: String?
    /// リンクを作れなかったときの「もう一度」（無ければ出さない）
    var retry: (() async -> Void)? = nil
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var retrying = false

    /// 見出しと LINE の文に出す題（空の題は「無題のプラン」と同じ扱いにそろえる）
    private var shownTitle: String { TripPlan.displayTitle(title) }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            Text(TripShareText.inviteTitle(shownTitle))
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            Text(TripShareText.inviteNote)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let url = link?.url {
                Text(url.absoluteString)
                    .font(JPFont.footnote.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(JPSpace.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: JPRadius.s))
                    .accessibilityIdentifier("tripShare.inviteURL")
                // 主ボタンは 50（写真の無い画面の主ボタン・真鍮の塗り＋墨。前は自前の 48・札 #768）
                Button { sendByLine(url) } label: {
                    Text(L("LINE で送る", "Send with LINE"))
                        .jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tripShare.line")
                HStack(spacing: JPSpace.xs) {
                    TripOutlineButton(title: copied ? L("コピーしました", "Copied") : L("リンクをコピー", "Copy link"), fill: true) {
                        UIPasteboard.general.string = url.absoluteString
                        copied = true
                    }
                    // 「コピーしました」は2秒で元の文に戻す（押し直したときにも効いたと分かるように）
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        copied = false
                    }
                    ShareLink(item: url) {
                        Text(L("ほかのアプリ", "Other apps"))
                            .jpOutlineButton(.regular, tone: .plain, fullWidth: true)
                    }
                    .buttonStyle(.plain)
                }
            } else if let failed {
                Text(failed)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    RetryButton(isBusy: retrying) {
                        retrying = true
                        Task {
                            await retry()
                            retrying = false
                        }
                    }
                    .accessibilityIdentifier("tripShare.inviteRetry")
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 48)
            }
            TripOutlineButton(title: Labels.Common.close, fill: true) { dismiss() }
        }
        .padding(JPSpace.gutter)
        .webScreen()
        .jpSheetDetents([.medium])
        .accessibilityIdentifier("tripShare.inviteSheet")
    }

    /// LINE の「送る相手を選ぶ」を開く（入っていなければ共有のシートと同じく、ほかの道で送ってもらう）
    private func sendByLine(_ url: URL) {
        let text = "\(TripShareText.inviteTitle(shownTitle)) \(url.absoluteString)"
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let line = URL(string: "https://line.me/R/msg/text/?\(encoded)") else { return }
        openURL(line)
    }
}

/// 会話（「日程 | 会話」の会話）。**グループの会話と同じ並び**（吹き出し・顔・時刻・日の区切り・`GroupRows`・2026-12-29 板 TripChat）で、
/// 場所を足した通は札で出す
struct TripChatPane: View {
    let planId: String
    let plan: TripPlan
    let members: [TripMember]
    let resolveName: (TripItem) -> String
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var inbox: DMInboxStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @ToastSender private var toasts
    @State private var log = TripChatLog()
    @State private var phase: Phase = .loading
    /// 打ちかけの文。**見張るのは下の欄（`TripChatComposer`）だけ**——1字打つたびに会話の並びを作り直さない（グループの会話と同じ）
    @State private var draft = TextDraft()
    @State private var sending = false
    @State private var sendError: String?
    @State private var memberList: [TripMember] = []
    /// 通報する通（長押しの「通報」・2026-11-14 札 #597）
    @State private var reportTarget: ReportTarget?
    /// ブロックを確かめる相手（長押しの「ブロック」）
    @State private var blockTarget: BlockTarget?
    @State private var blockError: String?
    @Environment(\.scenePhase) private var scenePhase
    /// 開いている間の読み直しの輪
    @State private var polling = ChatPolling()
    /// 会話の幅（吹き出しの最大幅を決める）
    @State private var threadWidth: CGFloat = 0

    struct ReportTarget: Identifiable, Equatable {
        let message: ReportSheet.TripMessage
        let authorId: String
        var id: String { message.messageId }
    }

    struct BlockTarget: Identifiable, Equatable {
        let userId: String
        let name: String
        var id: String { userId }
    }

    enum Phase: Equatable { case loading, loaded, failed }

    private var everyone: [TripMember] { memberList.isEmpty ? members : memberList }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        switch phase {
                        case .loading:
                            JPLoadingState(kind: .bubbles)
                        case .failed:
                            ErrorBanner(title: Labels.Common.loadFailed,
                                        message: Labels.Common.checkConnection) {
                                Task { await reload() }
                            }
                        case .loaded:
                            if visible.isEmpty {
                                Text(L("まだメッセージはありません。行きたい所や時間を話しましょう。",
                                       "No messages yet. Talk about where and when to go."))
                                    .font(JPFont.footnote)
                                    .foregroundStyle(WebTheme.text3)
                                    .frame(maxWidth: .infinity, alignment: .center)
                                    .padding(.top, JPSpace.xl)
                            }
                            let messages = visible
                            let rows = GroupRows.build(messages.map(\.asDM), siteBase: AppConfig.siteBaseURL)
                            ForEach(Array(zip(messages, rows)), id: \.0.id) { message, look in
                                if look.startsDay, let date = ServerDate.parse(message.t) {
                                    DMDayDivider(text: DMText.dayLabel(date))
                                }
                                row(message, look: look).id(message.id)
                            }
                        }
                    }
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.vertical, JPSpace.s)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { threadWidth = $0 }
                .onChange(of: messages.last?.id) { _, last in
                    if let last { withAnimation { proxy.scrollTo(last, anchor: .bottom) } }
                }
            }
            TripChatComposer(draft: draft, problem: sendError ?? blockError,
                             ready: !sending && !connectivity.isOffline, onEdit: edited(old:new:)) {
                Task { await send() }
            }
        }
        .accessibilityIdentifier("tripShare.chat")
        // 通報は DM の会話の通報と同じシート（理由・補足・「この人をブロックする」・送られる範囲）
        .sheet(item: $reportTarget) { target in
            ReportSheet(photoId: "", ownerId: target.authorId, tripMessage: target.message)
        }
        // ブロックの確かめは DM の「…」のブロックと同じ言葉（`BlockConfirmationText`）。取り消せない操作なので確かめる
        .alert(blockTarget.map { BlockConfirmationText.title($0.name) } ?? "",
               isPresented: Binding(get: { blockTarget != nil }, set: { if !$0 { blockTarget = nil } }),
               presenting: blockTarget) { target in
            Button(L("ブロック", "Block"), role: .destructive) { Task { await block(target.userId) } }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: { _ in
            Text(BlockConfirmationText.message)
        }
        // 打ちかけの文を欄に戻す（タブを替えて戻ったとき）
        .onAppear { if draft.text.isEmpty { draft.text = TypingDrafts.recalled(.trip(planId)) } }
        // 開いている会話を知らせる（この会話の知らせは帯を出さず、届いたらすぐ読み直す・1対1の会話と同じ）
        .modifier(TripChatOpenMark(conversationId: TripShareText.conversationId(planId: planId)) {
            await reload(quiet: true)
        })
        // 開いている間は 15 秒ごとと、前面に戻ったときに読み直す（プッシュが届かない端末でも会話が進む）
        .task(id: planId) { await reload() }
        .task(id: DMOpenRules.pollTaskKey(conversationId: planId, foreground: scenePhase == .active)) {
            await polling.run(foreground: scenePhase == .active, every: GroupRules.pollInterval) { _ in
                if !connectivity.isOffline { await reload(quiet: true) }
            }
        }
    }

    private var messages: [TripChatMessage] { log.messages }

    /// ブロックした人の通は出さない（サーバーも外すが、ブロックした直後の手元でも外す）
    private var visible: [TripChatMessage] {
        messages.filter { !hidden.blockedUserIds.contains($0.from) }
    }

    private func isDeleted(_ uid: String) -> Bool {
        everyone.first(where: { $0.id == uid })?.deleted == true
    }

    private func name(_ uid: String) -> String {
        guard let m = everyone.first(where: { $0.id == uid }) else { return L("名前未設定さん", "Unnamed") }
        return m.deleted == true ? L("退会したユーザー", "Deleted user") : m.name
    }

    @ViewBuilder
    private func row(_ message: TripChatMessage, look: GroupRow) -> some View {
        if let event = message.event {
            // 「ひがし茶屋街」「日程に足しました」「1日目」の札（真ん中寄せ・足した人の名前つき）。
            // 「日程に足しました」と「1日目」は余白で分ける（中黒で区切らない・2026-11-12）
            VStack(spacing: 2) {
                Text(name(message.from))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                Text(resolveName(event.item))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                HStack(spacing: 6) {
                    Text(TripShareText.eventAdded)
                        .font(JPFont.caption)
                    Text(TripShareText.eventDay(event.day))
                        .font(JPFont.caption.monospacedDigit())
                }
                .foregroundStyle(WebTheme.accent)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.xs)
            .frame(maxWidth: .infinity)
            .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("tripShare.event")
        } else if let text = message.text {
            if message.mine {
                bubble(message, text: text, look: look)
            } else {
                theirs(message, text: text, look: look)
            }
        }
    }

    /// 仲間の通: 上に名前、左に顔（どちらも続けて送った2通目からは省き、同じ幅を空ける・グループの会話と同じ）
    private func theirs(_ message: TripChatMessage, text: String, look: GroupRow) -> some View {
        let member = everyone.first { $0.id == message.from }
        return VStack(alignment: .leading, spacing: 2) {
            if look.showsSender {
                Text(name(message.from))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                    .padding(.leading, GroupLook.senderIndent + JPSpace.xxs)
                    .padding(.top, JPSpace.xxs)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .bottom, spacing: GroupLook.senderGap) {
                if look.showsSender {
                    DMAvatar(userId: message.from, deleted: isDeleted(message.from), name: member?.name,
                             username: member?.username, size: GroupLook.senderAvatar)
                } else {
                    Color.clear.frame(width: GroupLook.senderAvatar, height: 1)
                }
                bubble(message, text: text, look: look)
            }
        }
    }

    private func bubble(_ message: TripChatMessage, text: String, look: GroupRow) -> some View {
        let width = message.mine ? threadWidth : threadWidth - GroupLook.senderIndent
        return DMBubble(text: text, mine: message.mine, time: look.time, joinsPrevious: look.joinsPrevious,
                        maxWidth: DMLook.bubbleMaxWidth(container: width), peerName: name(message.from))
            .modifier(TripMessageMenu(actions: TripShareText.messageActions(message, authorDeleted: isDeleted(message.from)),
                                      copy: {
                                          UIPasteboard.general.string = text
                                          // 押せたことを知らせる（1対1とグループの会話と同じ・2026-12-21）
                                          toasts.show(DMBubble.copiedNotice)
                                      },
                                      report: { report(message, text: text) },
                                      block: { blockTarget = BlockTarget(userId: message.from, name: name(message.from)) }))
    }

    private func report(_ message: TripChatMessage, text: String) {
        reportTarget = ReportTarget(message: .init(planId: planId, messageId: message.id,
                                                   authorName: name(message.from), text: text),
                                    authorId: message.from)
    }

    /// ブロックする。相手の通はその場で画面から外れる（`visible` が `blockedUserIds` を見る）。落ちたら入力欄の上に出す
    private func block(_ userId: String) async {
        blockError = nil
        do {
            try await hidden.blockAndHide(userId, environment: environment)
        } catch {
            blockError = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }

    /// 1通の上限（500 字）を越えて打てない（DM の入力欄と同じ・2026-11-12 確かめ役の指摘10）。
    /// 打ちかけは覚える（日程やお金のタブへ替えて戻っても消えない・1対1の会話と同じ `TypingDrafts`・2026-12-21）
    private func edited(old: String, new: String) {
        let kept = TripShareText.limitedDraft(old: old, new: new)
        if kept != new { draft.text = kept }
        TypingDrafts.remember(kept, on: .trip(planId))
    }

    private func reload(quiet: Bool = false) async {
        let known = Set(messages.map(\.id))
        do {
            let page = try await environment.tripShare.chat(planId: planId)
            log.replace(with: page.messages, keepingAddedSince: known)
            settleUnconfirmed(in: page.messages)
            memberList = page.members
            phase = .loaded
            inbox.markTripRead(planId)
        } catch {
            if Task.isCancelled { return }
            if !quiet || phase != .loaded { phase = .failed }
        }
    }

    /// 「送れませんでした」と出した文が、読み直した会話に入っていた。送れた文として欄と失敗の文を片づける
    private func settleUnconfirmed(in messages: [TripChatMessage]) {
        guard !sending else { return }
        for (key, unconfirmed) in TypingDrafts.session.value.unconfirmedTripChats
        where key.planId == planId && unconfirmed.arrived(in: messages) != nil {
            TypingDrafts.session.withLock { $0.unconfirmedTripChats[key] = nil }
            sendError = nil
            settle(key.text)
        }
    }

    /// 送れた文だけ忘れる（送れなかった文は欄と控えに残る）。送っている間に続きを打っていたら、その文は消さない
    private func settle(_ text: String) {
        TypingDrafts.sent(text, on: .trip(planId))
        if draft.text.trimmingCharacters(in: .whitespacesAndNewlines) == text { draft.text = "" }
    }

    private func send() async {
        let text = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !sending else { return }
        sending = true
        sendError = nil
        defer { sending = false }
        do {
            let sent = try await UnconfirmedTripChat.send(text, planId: planId, known: Set(messages.map(\.id)),
                                                          service: environment.tripShare)
            log.add(sent)
            settle(text)
        } catch {
            // 書いた文は欄に残す（送れなかった文を消さない）
            sendError = (error as? LocalizedError)?.errorDescription ?? L("送れませんでした。もう一度お試しください。", "Couldn't send. Please try again.")
        }
    }
}

/// 旅行プランの会話の下の欄（打ちかけの文を見張るのはここだけ・`DMComposer` と同じ決まり）
private struct TripChatComposer: View {
    @ObservedObject var draft: TextDraft
    /// 欄の上に出す失敗の文
    let problem: String?
    /// 送れる状態か（送っている最中でなく、圏外でない）
    let ready: Bool
    let onEdit: (String, String) -> Void
    let onSend: () -> Void

    private var canSend: Bool {
        ready && !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let problem {
                Text(problem)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.danger)
            }
            HStack(spacing: JPSpace.xs) {
                JPTextField(L("メッセージ", "Message"), text: $draft.text, axis: .vertical)
                    .font(JPFont.body)
                    .lineLimit(1...4)
                    .padding(.horizontal, 14)
                    .frame(minHeight: DMLook.fieldHeight)
                    .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: 22))
                    .accessibilityIdentifier("tripShare.field")
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(WebTheme.accentText)
                        .frame(width: DMLook.sendSize, height: DMLook.sendSize)
                        .background(WebTheme.accentFill, in: Circle())
                        .opacity(canSend ? 1 : 0.4)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel(L("送る", "Send"))
                .accessibilityIdentifier("tripShare.send")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.xs)
        // 下の札との間は 12pt（DM の会話と同じ・`DMLook.composerBottomGap`）
        .padding(.bottom, DMLook.composerBottomGap)
        .background(WebTheme.background)
        .onChange(of: draft.text) { old, new in onEdit(old, new) }
    }
}

/// 旅行プランの会話を開いている印（`NotificationRouter.conversationOpened`）。この会話の知らせが前面で届いたら読み直す
private struct TripChatOpenMark: ViewModifier {
    let conversationId: String
    let onArrival: () async -> Void
    @ObservedObject var router = NotificationRouter.shared

    func body(content: Content) -> some View {
        content
            .onAppear { router.conversationOpened(conversationId) }
            .onDisappear { router.conversationClosed(conversationId) }
            .onChange(of: router.dmArrival) { _, arrival in
                guard arrival.conversationId == conversationId else { return }
                Task { await onArrival() }
            }
    }
}

/// 会話の1通の長押し（2026-11-14・札 #597・審査ガイドライン 1.2）。文の通には「コピー」を先頭に（自分の通にも・DM の吹き出しの
/// 長押しと同じ）、**ほかの仲間の文の通にだけ**その後ろに「通報」「ブロック」を出す（`TripShareText.messageActions`）。
/// 言葉と印は DM の吹き出しのコピー・「…」の通報・ブロックと同じ。出すものが無い通（札）にはメニューを付けない
private struct TripMessageMenu: ViewModifier {
    let actions: [TripShareText.MessageAction]
    let copy: () -> Void
    let report: () -> Void
    let block: () -> Void

    func body(content: Content) -> some View {
        if actions.isEmpty {
            content
        } else {
            content
                .contextMenu {
                    if actions.contains(.copy) {
                        Button(action: copy) { Label(L("コピー", "Copy"), systemImage: "doc.on.doc") }
                    }
                    if actions.contains(.report) {
                        Button(action: report) { Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol) }
                    }
                    if actions.contains(.block) {
                        Button(role: .destructive, action: block) { Label(L("ブロック", "Block"), systemImage: "hand.raised") }
                    }
                }
                .accessibilityIdentifier("tripShare.bubble")
        }
    }
}

/// 受信箱のプランの会話の1行（DM の行と同じ高さ・未読は真鍮の点と太字）
struct TripInboxRow: View {
    let item: TripInboxItem
    var me: String?

    var body: some View {
        HStack(spacing: JPSpace.s) {
            Image(systemName: "map")
                .font(.system(size: 20))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: DMLook.rowAvatar, height: DMLook.rowAvatar)
                .background(WebTheme.surface3, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(TripPlan.displayTitle(item.title))
                        .font(JPFont.body.weight(unread ? .bold : .medium))
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                    // 題と人数は余白と色で分ける（中黒で区切らない・2026-11-12）
                    Text(TripShareText.memberCount(item.members.count))
                        .font(JPFont.caption.monospacedDigit())
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize()
                }
                Text(TripShareText.inboxExcerpt(item))
                    .jpSystemFont(14, weight: unread ? .medium : .regular)
                    .foregroundStyle(unread ? WebTheme.text : WebTheme.text3)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if unread { BrassDot() } else { Color.clear.frame(width: DMLook.dot, height: DMLook.dot) }
        }
        .frame(minHeight: DMLook.rowHeight)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel([unread ? L("未読", "Unread") : nil, TripPlan.displayTitle(item.title), TripShareText.inboxExcerpt(item)]
            .compactMap { $0 }.joined(separator: "、"))
    }

    private var unread: Bool { item.unread > 0 }
}

/// プランの一覧を読んでから詳細を出す。受信箱からプランの会話を開く（`startTab: .chat`）・
/// ホームの旅の札から今日の日程を開く（`opensToday`・2026-11-16 判断・使い勝手の見直し A2）
struct TripPlanOpenView: View {
    let planId: String
    var startTab: TripShareText.Tab = .days
    /// 開いたら今日の日まで送る（旅の日・`TripPlanDetailView.opensToday`）
    var opensToday = false
    /// 帰着済みのプランなら、旅の日の写真の見直しも開く（帰った次の日の知らせを押した・`TripReminder`）
    var opensReview = false
    @StateObject private var model = TripPlansModel()
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var offline: OfflineTripStore
    @EnvironmentObject private var connectivity: Connectivity
    /// 一度読めなかった（読み直している間も、出している保存した中身を引っ込めない）
    @State private var failedOnce = false
    /// この画面がいちばん上に出ているか（保存した場所を開いている間は、読み直して画面を入れ替えない）
    @State private var onTop = false

    var body: some View {
        Group {
            if model.plan(planId) != nil {
                TripPlanDetailView(planId: planId, model: model, startTab: startTab, opensToday: opensToday,
                                   opensReview: opensReview)
            } else if Self.showsSaved(status: model.status, offline: connectivity.isOffline, failedOnce: failedOnce),
                      let manifest = offline.manifest(planId) {
                // 2026-12-21 判断: 圏外や弱い電波で読めなければ、端末に保存した旅を出す（「読み込めませんでした」で止めない）
                OfflineTripView(manifest: manifest, retry: { Task { await load() } }, retrying: model.status == .loading)
            } else if model.status == .failed {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection) {
                    Task { await load() }
                }
            } else if model.status == .loaded {
                TripPlanMissing()
            } else {
                JPLoadingState(kind: .rows).padding(.horizontal, JPSpace.gutter)
            }
        }
        .webScreen()
        .onAppear { onTop = true }
        .onDisappear { onTop = false }
        .task { await load() }
        // 電波が戻ったら読み直す（上に何か開いているときは、戻ったときに上の `.task` が読み直す）
        .onChange(of: connectivity.isOffline) { _, offline in
            if !offline, onTop, model.plan(planId) == nil { Task { await load() } }
        }
    }

    /// プランが手元に無いときに、端末に保存した旅を出すか（保存していなければ今までどおりの帯）。
    /// 読めた一覧に無かった（消された）ときは出さない
    nonisolated static func showsSaved(status: TripPlansModel.Status, offline: Bool, failedOnce: Bool) -> Bool {
        switch status {
        case .loaded: return false
        case .failed: return true
        case .loading: return offline || failedOnce
        }
    }

    private func load() async {
        await model.load(environment: environment)
        if model.status == .failed { failedOnce = true }
    }
}
