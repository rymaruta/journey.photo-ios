import SwiftUI

/// グループの招待（2026-11-20・札 #582・案の画面 6「知らない人からの招待」）。リクエストの一覧の招待の行から積む。
///
/// 入れた人をフォローしていない人には、グループは「招待」でリクエストの棚に入る（知らせは出さない）。
/// **参加するまで、会話は1通も見えない**（見えるのはグループの名前・入れた人・人数だけ・写真も見えない）。
/// - 「参加する」は写真の無い画面の主ボタン＝真鍮の塗りに墨（DM の「承認」と同じ）。押すとそのまま会話を開く
/// - 「断る」は線のボタン。断ると、同じグループからは招待し直せない（相手には知らせない）
/// - 「…」からブロック（入れた人。ブロックの間柄の人からの招待は届かなくなる）
struct GroupInviteView: View {

    let invite: GroupInvite

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var connectivity: Connectivity
    @EnvironmentObject private var store: DMInboxStore
    @Environment(\.dismiss) private var dismiss

    /// 送っている返事（押した側のボタンにだけ輪を出す。2026-12-12 判断: 「断る」でも「参加する」の中が回っていた）
    @State private var working: Answer?
    private enum Answer { case join, decline }
    @State private var errorMessage: String?
    @State private var showBlock = false
    /// 参加できた: この画面のまま会話に替える（積みを入れ替えない・戻ると一覧）
    @State private var joined = false
    /// 下の返事を除いた高さ（顔と名前を真ん中に置く）
    @State private var viewport: CGFloat = 0

    var body: some View {
        if joined {
            GroupConversationView(groupId: invite.id, seed: invite.info, onLeft: { dismiss() })
        } else {
            inviteBody
        }
    }

    /// 顔と名前は画面の真ん中、返事の2つは下に留める（板 GroupInvite・2026-12-29）
    private var inviteBody: some View {
        ScrollView {
            who
                .padding(.horizontal, JPSpace.gutter)
                .padding(.vertical, JPSpace.m)
                .frame(maxWidth: .infinity, minHeight: viewport)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewport = $0 }
        .safeAreaInset(edge: .bottom, spacing: 0) { answers }
        .webScreen()
        .navigationTitle(L("招待", "Invite"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) { showBlock = true } label: {
                        Label(L("\(invite.invitedBy.name)さんをブロック", "Block \(invite.invitedBy.name)"), systemImage: "hand.raised")
                    }
                } label: {
                    Image(systemName: "ellipsis").webToolbarIcon().appHeaderHitArea()
                }
                .accessibilityLabel(L("その他の操作", "More"))
                .accessibilityIdentifier("group.invite.more")
            }
        }
        .alert(BlockConfirmationText.title(invite.invitedBy.name), isPresented: $showBlock) {
            Button(L("ブロック", "Block"), role: .destructive) { Task { await block() } }
            Button(Labels.Common.cancel, role: .cancel) {}
        } message: {
            Text(BlockConfirmationText.message)
        }
        .accessibilityIdentifier("group.invite")
    }

    /// 重ねた顔 72・明朝 22 の名前・招待した人・人数
    private var who: some View {
        VStack(spacing: JPSpace.xs) {
            GroupFaces(faces: invite.info.faces, size: GroupLook.largeFaces)
                .padding(.bottom, JPSpace.xs)
            Text(GroupText.title(invite.info))
                .font(JPFont.display(JPTypeScale.title2, relativeTo: .title2))
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            Text(GroupText.invitedLine(by: invite.invitedBy.name))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
            Text(GroupText.groupSize(invite.info.memberCount))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 下に留まる返事（失敗の一言 → 断り書き → 断る｜参加する）
    private var answers: some View {
        VStack(spacing: JPSpace.s) {
            if let errorMessage {
                DMNoteRow(text: errorMessage, error: true)
                    .accessibilityIdentifier("group.invite.error")
            }
            Text(L("参加するまで、会話は見えません", "You can't see the chat until you join"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
            HStack(spacing: JPSpace.xs) {
                Button { Task { await decline() } } label: {
                    JPBusyLabel(title: L("断る", "Decline"), isBusy: working == .decline, tint: WebTheme.text)
                        .jpPillButton(.outline, height: JPPillStyle.accent.height)
                }
                .buttonStyle(.plain)
                .accessibilityValue(JPBusyLabel.spokenValue(isBusy: working == .decline))
                .accessibilityIdentifier("group.invite.decline")
                Button { Task { await join() } } label: {
                    JPBusyLabel(title: L("参加する", "Join"), isBusy: working == .join)
                        .jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityValue(JPBusyLabel.spokenValue(isBusy: working == .join))
                .accessibilityIdentifier("group.invite.join")
            }
            .disabled(working != nil || connectivity.isOffline)
            .opacity(connectivity.isOffline ? 0.4 : 1)
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, JPSpace.s)
        .frame(maxWidth: .infinity)
        .background(WebTheme.background, ignoresSafeAreaEdges: .bottom)
    }

    private func join() async {
        guard working == nil else { return }
        working = .join
        defer { working = nil }
        errorMessage = nil
        do {
            try await environment.groups.join(invite.id)
            await store.refreshGroups(service: environment.groups, owner: auth.userId)
            joined = true
        } catch {
            errorMessage = GroupText.message(for: error, fallback: L("参加できませんでした", "Couldn't join"))
        }
    }

    private func decline() async {
        guard working == nil else { return }
        working = .decline
        defer { working = nil }
        errorMessage = nil
        do {
            try await environment.groups.decline(invite.id)
            store.applyGroups { $0.removing(invite.id) }
            dismiss()
        } catch {
            errorMessage = GroupText.message(for: error, fallback: L("断れませんでした", "Couldn't decline"))
        }
    }

    private func block() async {
        errorMessage = nil
        do {
            try await hidden.blockAndHide(invite.invitedBy.id, environment: environment)
            store.applyGroups { $0.removing(invite.id) }
            dismiss()
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }
}
