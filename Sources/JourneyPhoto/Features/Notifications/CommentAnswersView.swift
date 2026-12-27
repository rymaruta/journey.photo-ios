import SwiftUI
import UIKit

/// お知らせの一覧を包み、「コメントに続けて返す」（2026-12-22・模型 Mr4New、Mr4New2）の入口と画面を持つ。
///
/// `NotificationsView` には、この包みと一覧の先頭の行（`CommentAnswersEntry`）の2行だけを差し込む。
/// 画面を行ではなくここから出すのは、返し終えて行が消えたときに、開いている画面まで閉じないため
struct CommentAnswersHost<Content: View>: View {

    @ObservedObject var notifications: NotificationsViewModel
    let content: Content

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var commentAnswers = CommentAnswersModel()

    init(notifications: NotificationsViewModel, @ViewBuilder content: () -> Content) {
        self.notifications = notifications
        self.content = content()
    }

    var body: some View {
        let trigger = CommentAnswersTrigger(notifications, me: auth.userId, blocked: hidden.blockedUserIds,
                                            gone: hidden.gonePhotoIds)
        content
            .environmentObject(commentAnswers)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: commentAnswers.entrance)
            .task(id: trigger) {
                await commentAnswers.refresh(rows: notifications.rows, me: trigger.me, blocked: trigger.blocked,
                                             gone: trigger.gone, social: environment.social,
                                             source: { notifications.commentSource($0) })
            }
            .fullScreenCover(item: $commentAnswers.session) { session in
                CommentAnswerScreen(session: session) { commentAnswers.session = nil }
            }
    }
}

/// 入口を決め直すきっかけ（コメントの知らせ、人、ブロック、消した写真、写真の一覧の届き方が変わったとき）。
/// **写真の一覧はお知らせより後に届く**（2026-12-27）。入れないと、写真が届いても決め直さず、入口が出ない
struct CommentAnswersTrigger: Equatable {
    let comments: [String]
    let me: String?
    let blocked: Set<String>
    let gone: Set<String>
    let feed: NotificationsViewModel.PoolState
    let mine: NotificationsViewModel.PoolState

    @MainActor
    init(_ notifications: NotificationsViewModel, me: String?, blocked: Set<String>, gone: Set<String>) {
        comments = notifications.rows.filter { $0.kind == .comment }.map(\.id)
        self.me = me
        self.blocked = blocked
        self.gone = gone
        feed = notifications.feedState
        mine = notifications.mineState
    }
}

/// 一覧のいちばん上の行。まだ返していないコメントが2件に満たなければ何も置かない
struct CommentAnswersEntry: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var commentAnswers: CommentAnswersModel

    /// 模型の行の高さ
    private static let height: CGFloat = 68

    var body: some View {
        if commentAnswers.entrance != .hidden {
            row
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: JPSpace.xs, leading: JPSpace.m, bottom: JPSpace.xs, trailing: JPSpace.m))
        }
    }

    @ViewBuilder
    private var row: some View {
        if case .ready(let count) = commentAnswers.entrance {
            Button { commentAnswers.open(social: environment.social) } label: { label(count) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("notifications.commentAnswers")
        } else {
            skeleton
        }
    }

    private func label(_ count: Int?) -> some View {
        HStack(spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(CommentAnswers.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                Text(CommentAnswers.detail(count: count))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, JPSpace.xs)
        .frame(minHeight: Self.height)
        .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.accent, lineWidth: JPStroke.hairline))
        .contentShape(Rectangle())
    }

    /// 読んでいる間の骨組み（出てくる行と同じ高さ。下の一覧を後から押し下げない）
    private var skeleton: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 170, height: 16)
            RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).frame(width: 210, height: 12)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .jpCardFace()
        .accessibilityHidden(true)
    }
}

/// コメントを1件ずつ、写真と一緒に大きく見せて返す画面。閉じるは左上（`SheetCloseButton`・#187）、
/// 右上は「ひとつ前のコメントに戻る」（「この人には返さない」で飛ばしたあとだけ）
struct CommentAnswerScreen: View {

    @ObservedObject var session: CommentAnswerSession
    let onClose: () -> Void

    @EnvironmentObject private var hidden: ModerationStore
    @ToastSender private var toasts
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var fieldFocused: Bool
    /// 「写真を開く」で積んだ写真（押した時点の値で開く）
    @State private var openedPhoto: CommentAnswers.Source?
    @State private var photoIsOpen = false

    var body: some View {
        NavigationStack {
            content
                .webScreen()
                .navigationTitle(CommentAnswers.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton(action: onClose) }
                    ToolbarItem(placement: .principal) { positionLabel }
                    ToolbarItem(placement: .topBarTrailing) { undoButton }
                }
                .navigationDestination(isPresented: $photoIsOpen) {
                    if let openedPhoto {
                        PhotoDetailView(photo: openedPhoto.photo, fromPublicFeed: openedPhoto.fromPublicFeed)
                    }
                }
        }
        .sheetToasts(tabMoves: false, bottom: JPSpace.l)
        .sensoryFeedback(.impact(weight: .light), trigger: session.sentCount)
        .onChange(of: photoIsOpen) { _, isOpen in
            guard !isOpen else { return }
            // 写真の画面で返した・消したコメントを、ここに残さない
            Task {
                await session.recheck()
                fieldFocused = session.composer != nil
            }
        }
        .onChange(of: hidden.blockedUserIds) { _, blocked in session.drop(blocked: blocked) }
        .onChange(of: session.queue.currentId) { _, _ in announce() }
    }

    @ViewBuilder
    private var content: some View {
        if let item = session.queue.current, let composer = session.composer {
            VStack(spacing: 0) {
                GeometryReader { proxy in
                    ScrollView {
                        CommentAnswerCard(item: item, available: proxy.size.height)
                            .padding(.horizontal, JPSpace.l)
                            .padding(.vertical, JPSpace.s)
                            .id(item.id)
                            .transition(.opacity)
                    }
                }
                // 次のコメントへ進んでも欄は同じ部品のまま（キーボードを閉じて開き直さない）
                CommentAnswerComposer(composer: composer, isSending: session.isSending, focus: $fieldFocused,
                                      skipTitle: session.isAnswered ? CommentAnswers.next : CommentAnswers.skip,
                                      onSend: { send() }, onSkip: { session.skip() }) {
                    openedPhoto = item.source
                    photoIsOpen = true
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: item.id)
        } else {
            let done = CommentAnswers.finished(sent: session.sentCount)
            EmptyState(icon: "checkmark", title: done.title, message: done.message,
                       actionTitle: Labels.Common.close, actionIdentifier: "commentAnswers.done", action: onClose)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var positionLabel: some View {
        if let position = session.queue.position {
            let count = session.queue.items.count
            Text(verbatim: "\(position) / \(count)")
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(WebTheme.text)
                .accessibilityLabel(L("\(count)件のうち\(position)件目", "\(position) of \(count)"))
                .accessibilityIdentifier("commentAnswers.position")
        }
    }

    @ViewBuilder
    private var undoButton: some View {
        if session.queue.canUndoSkip {
            Button { session.undoSkip() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            }
            .disabled(session.isSending)
            .accessibilityLabel(CommentAnswers.undoSkip)
            .accessibilityIdentifier("commentAnswers.undoSkip")
        }
    }

    private func send() {
        Task {
            // 送っている間に閉じていたら、失敗はお知らせの画面で言う（黙ると送れたと思われる）
            if await session.send() != nil, session.isClosed {
                toasts.show(CommentAnswers.sendFailedAfterClose, kind: .failure)
            }
        }
    }

    /// 見えない人にも、次のコメントに替わったことを伝える
    private func announce() {
        let text: String
        if let comment = session.queue.current?.comment {
            text = L("\(comment.name)さんのコメント。\(comment.text)", "Comment by \(comment.name). \(comment.text)")
        } else {
            text = CommentAnswers.finished(sent: session.sentCount).title
        }
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}

/// 写真とコメント（模型の札: 写真 250、名前と時刻 14、本文 18）
private struct CommentAnswerCard: View {

    let item: CommentAnswers.Item
    /// 札を置ける高さ（キーボードと欄の分を除いた残り）
    let available: CGFloat
    /// 写真の下に残すコメントの高さ。文字を大きくしたら広げる
    @ScaledMetric(relativeTo: .body) private var textReserve: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DownsampledRemoteImage(url: URL(string: item.photo.src), contentMode: .fill,
                                   aspectRatio: item.photo.aspectRatio.map { CGFloat($0) }, allowsManualRetry: true)
                .frame(maxWidth: .infinity)
                .frame(height: CGFloat(CommentAnswers.photoHeight(available: Double(available),
                                                                 textReserve: Double(textReserve))))
                .clipped()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PhotoSpoken.label(item.photo, showsAuthor: false))
                .accessibilityAddTraits(.isImage)
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                HStack(spacing: JPSpace.xs) {
                    FaceImage(url: UserProfile.profileAssetURL(userId: item.comment.uid, suffix: nil, cacheBust: nil),
                              name: item.comment.name)
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                        .accessibilityHidden(true)
                    Text(item.comment.name)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                    if let ago = RelativeTime.ago(item.comment.t) {
                        Text(ago)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                Text(item.comment.text)
                    .font(.body)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(JPSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("commentAnswers.comment")
        }
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .jpCardFace()
    }
}

/// 返信の欄と、その下の「この人には返さない」「写真を開く」。欄と送信は写真の詳細と同じ部品（`CommentInputRow`）。
/// 写真の上ではない黒地の画面なので、送信の丸は真鍮
private struct CommentAnswerComposer: View {

    @ObservedObject var composer: PhotoDetailViewModel
    let isSending: Bool
    var focus: FocusState<Bool>.Binding
    let skipTitle: String
    let onSend: () -> Void
    let onSkip: () -> Void
    let onOpenPhoto: () -> Void

    @EnvironmentObject private var connectivity: Connectivity

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            if let failure = composer.commentPostError ?? composer.errorMessage {
                JPStateBand(kind: connectivity.isOffline ? .offline : .partial,
                            title: connectivity.isOffline ? JPStateBand.offlineTitle : CommentAnswers.sendFailed,
                            message: connectivity.isOffline ? CommentAnswers.offlineNote : failure,
                            actionTitle: Labels.Common.sendAgain, isBusy: isSending,
                            actionIdentifier: "commentAnswers.retry", action: onSend)
            }
            CommentInputRow(draft: composer.comment, focus: focus, isBusy: isSending, onSend: onSend,
                            mentionCandidates: { composer.mentionCandidates(query: $0) },
                            onPickMention: { composer.pickMention($0) },
                            onMentionStart: { Task { await composer.loadMentionFollowing() } },
                            replying: true, placeholder: CommentAnswers.placeholder, sendFill: WebTheme.accentFill)
            // 文字を大きくして1行に入らなければ縦に積む
            ViewThatFits(in: .horizontal) {
                HStack(spacing: JPSpace.m) {
                    skipButton
                    Spacer(minLength: 0)
                    openButton
                }
                VStack(alignment: .leading, spacing: 0) {
                    skipButton
                    openButton
                }
            }
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.vertical, JPSpace.xs)
        .onAppear { focus.wrappedValue = true }
    }

    private var skipButton: some View {
        quietButton(skipTitle, identifier: "commentAnswers.skip", action: onSkip)
    }

    private var openButton: some View {
        quietButton(CommentAnswers.openPhoto, identifier: "commentAnswers.openPhoto", action: onOpenPhoto)
    }

    private func quietButton(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(1)
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSending)
        .accessibilityIdentifier(identifier)
    }
}
