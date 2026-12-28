import SwiftUI

// 写真の「一緒に行った人」（2026-12-21・最高の案 21h・板「journey.photo 最高の案」の CompanionPick）の画面の部品。
// 選ぶシート（投稿の画面と写真の詳細で同じもの）、写真の詳細の1行、通知の画面の上の確認待ち

/// おたがいにフォローしている人から選ぶシート。5人まで。押すと印が付き、「決める」で返す
struct CompanionPickSheet: View {
    let initial: [FollowUser]
    let onDone: ([FollowUser]) -> Void

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.jpTapTarget) private var tapTarget
    @State private var selected: [FollowUser] = []
    @State private var candidates: [FollowUser]?
    @State private var failed = false
    @State private var limitHint = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(PhotoCompanions.pickNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, JPSpace.l)
                    .padding(.bottom, JPSpace.xs)
                content
                if limitHint {
                    Text(PhotoCompanions.limitText)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .padding(.horizontal, JPSpace.l)
                        .padding(.vertical, JPSpace.xs)
                }
                Button {
                    onDone(selected)
                    dismiss()
                } label: {
                    Text(PhotoCompanions.decide)
                        .jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("companions.decide")
                .padding(.horizontal, JPSpace.l)
                .padding(.vertical, JPSpace.s)
            }
            .navigationTitle(PhotoCompanions.title)
            .navigationBarTitleDisplayMode(.inline)
            .background(WebTheme.sheet)
        }
        .jpSheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(WebTheme.sheet)
        .task {
            selected = initial
            await load()
        }
    }

    @ViewBuilder
    private var content: some View {
        if let candidates {
            if candidates.isEmpty {
                Text(PhotoCompanions.none)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(candidates) { user in row(user) }
                    }
                }
            }
        } else if failed {
            VStack(spacing: JPSpace.s) {
                Text(PhotoCompanions.failed)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text2)
                Button { Task { await load() } } label: {
                    Text(L("もう一度", "Try again")).jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            JPLoadingState(kind: .people)
                .frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func row(_ user: FollowUser) -> some View {
        let on = selected.contains { $0.id == user.id }
        return Button {
            let next = PhotoCompanions.toggled(selected, user)
            limitHint = next == selected && !on
            selected = next
        } label: {
            HStack(spacing: JPSpace.s) {
                DMAvatar(userId: user.id, name: user.name, username: user.username, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.displayName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                    if let handle = user.handle {
                        Text(handle)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: JPSpace.xs)
                // 選んだ印（黒い地の上なので真鍮）
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? WebTheme.accent : WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.l)
            .frame(minHeight: max(tapTarget, 60))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(on ? L("選択中", "Selected") : "")
        .accessibilityIdentifier("companions.candidate")
    }

    private func load() async {
        failed = false
        guard let me = auth.userId else { failed = true; return }
        do {
            let list = try await environment.social.followers(userId: me)
            let ids = Set(try await environment.social.myFollowingIds())
            candidates = PhotoCompanions.candidates(followers: list.users, following: ids, me: me,
                                                    blocked: hidden.blockedUserIds)
        } catch {
            failed = true
        }
    }
}

/// 写真の詳細の「一緒に行った人」の1行。名前があるときだけ出す（無ければ何も出さない・持ち主には「付ける」）。
/// 持ち主には確認待ちの印と「付け直す」、付けられた本人には「認める」「断る」（認めたあとは「名前を外す」）
struct PhotoCompanionsLine: View {
    let photo: Photo

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @State private var listing: CompanionService.Listing?
    @State private var picking = false
    @State private var busy = false

    private var isMine: Bool { PhotoOwnership.isMine(photo: photo, me: auth.userId) }

    var body: some View {
        // 🔴 **`Group` にしない**（2026-12-22）。読む前は中身が空で、空の `Group` に付けた `.task` は走らないことがある
        // ——走らないと読み込みが始まらず、一緒に行った人の行がずっと出ない（`PassHomeSlot` の注記と同じ）
        VStack(alignment: .leading, spacing: 0) {
            if let listing, !listing.companions.isEmpty || (listing.canEdit && isMine) {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Image(systemName: "person.2")
                            .font(.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .accessibilityHidden(true)
                        Text(PhotoCompanions.title)
                            .font(.footnote)
                            .foregroundStyle(WebTheme.text3)
                        Spacer(minLength: JPSpace.xs)
                        if listing.canEdit && isMine {
                            Button { picking = true } label: {
                                Text(listing.companions.isEmpty ? PhotoCompanions.addHint : PhotoCompanions.edit)
                                    .font(.footnote)
                                    .foregroundStyle(WebTheme.accent)
                                    .frame(minHeight: WebTheme.minTapTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("photo.companions.edit")
                        }
                    }
                    names(listing)
                    if listing.mine == "pending" { answerButtons }
                }
                .padding(.top, JPSpace.xs)
                .overlay(alignment: .top) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
                .accessibilityIdentifier("photo.companions")
                .sheet(isPresented: $picking) {
                    CompanionPickSheet(initial: listing.companions.map {
                        FollowUser(id: $0.uid, name: $0.name, deleted: nil, username: $0.username)
                    }) { picked in
                        Task { await save(picked) }
                    }
                }
            }
        }
        .task(id: "\(photo.id)#\(auth.userId ?? "")") { await load() }
    }

    private func names(_ listing: CompanionService.Listing) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            ForEach(listing.companions) { c in
                HStack(spacing: JPSpace.xs) {
                    Text(c.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(1)
                    if c.isPending {
                        Text(PhotoCompanions.pending)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
            }
            // 持ち主には、確認待ちの間は2人にだけ見えることを1行で
            if listing.canEdit, let first = listing.companions.first(where: \.isPending) {
                Text(PhotoCompanions.pendingNote(first.name))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if listing.mine == "accepted" {
                Button { Task { await answer(false) } } label: {
                    Text(PhotoCompanions.leave)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityIdentifier("photo.companions.leave")
            }
        }
    }

    private var answerButtons: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(PhotoCompanions.askNote(owner: photo.displayName ?? ""))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: JPSpace.xs) {
                Button { Task { await answer(true) } } label: {
                    Text(PhotoCompanions.accept).jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("photo.companions.accept")
                Button { Task { await answer(false) } } label: {
                    Text(PhotoCompanions.decline).jpOutlineButton(.inline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("photo.companions.decline")
            }
            .disabled(busy)
        }
    }

    private func load() async {
        guard auth.userId != nil, !photo.id.isEmpty else { listing = nil; return }
        listing = try? await environment.companions.list(photoId: photo.id)
    }

    private func save(_ picked: [FollowUser]) async {
        busy = true
        defer { busy = false }
        do {
            let next = try await environment.companions.set(photoId: photo.id, uids: picked.map(\.id))
            listing = next
            if let note = PhotoCompanions.notAddedNote(next.notAdded ?? 0) { toasts.show(note, kind: .failure) }
        } catch {
            toasts.show(PhotoCompanions.failed, kind: .failure)
        }
    }

    private func answer(_ accept: Bool) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await environment.companions.answer(photoId: photo.id, accept: accept)
            await load()
        } catch {
            toasts.show(PhotoCompanions.failed, kind: .failure)
        }
    }
}

/// 通知の画面の上の「一緒に行った人の確認」。確認待ちがあるときと、読めなかったときだけ通知の画面が置き
/// （読むのも通知の画面・`CompanionRequestsModel`）、その場で認める、断るができる
struct CompanionRequestsSection: View {
    @ObservedObject var model: CompanionRequestsModel
    /// 出す行（`CompanionRequestsModel.visible`）
    let requests: [CompanionService.Request]
    /// 「読み込めませんでした」の1行を出すか（前に読めた行の下に出す）
    let showsFailure: Bool
    let onRetry: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    @State private var busy: String?

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            if !requests.isEmpty {
                Text(PhotoCompanions.requestsTitle)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                ForEach(requests) { request in row(request) }
            }
            if showsFailure { failure }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, JPSpace.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifications.companionRequests")
    }

    private var failure: some View {
        HStack(spacing: JPSpace.s) {
            Text(PhotoCompanions.requestsFailed)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onRetry) {
                Text(Labels.Common.retry).jpOutlineButton(.inline)
            }
            .buttonStyle(.plain)
            .disabled(model.isLoading)
            .opacity(model.isLoading ? 0.5 : 1)
            .accessibilityIdentifier("notifications.companionRequests.retry")
        }
    }

    private func row(_ request: CompanionService.Request) -> some View {
        HStack(spacing: JPSpace.s) {
            DownsampledRemoteImage(url: request.thumbURL, contentMode: .fill)
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(PhotoCompanions.askNote(owner: request.owner.name))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: JPSpace.xs) {
                    Button { Task { await answer(request, accept: true) } } label: {
                        Text(PhotoCompanions.accept).jpOutlineButton(.inline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notifications.companion.accept")
                    Button { Task { await answer(request, accept: false) } } label: {
                        Text(PhotoCompanions.decline).jpOutlineButton(.inline)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notifications.companion.decline")
                }
                .disabled(busy != nil)
            }
            Spacer(minLength: 0)
        }
    }

    private func answer(_ request: CompanionService.Request, accept: Bool) async {
        busy = request.photoId
        defer { busy = nil }
        do {
            _ = try await environment.companions.answer(photoId: request.photoId, accept: accept)
            model.noteAnswered(request.photoId)
        } catch {
            if model.noteAnswerFailed(request.photoId, error: error) {
                toasts.show(PhotoCompanions.requestGone, kind: .info)
            } else {
                toasts.show(PhotoCompanions.failed, kind: .failure)
            }
        }
    }
}
