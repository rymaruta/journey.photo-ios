import SwiftUI

/// 自分の写真の「いいねしてくれた人」（2026-12-19 板「最高の案」の案5・40j）。写真の詳細のいいねの数を押すと開く。
///
/// - 見出し: 明朝の「いいねしてくれた人」と人数、その下に「この一覧は、あなただけに見えます」
/// - 行: 顔 44、名前と @ユーザー名、自分をフォローしている人には「あなたをフォロー中」、右にフォローの札
///   （その場でフォローを返せる。外すときは確認を挟む・人のページと同じ）
/// - 前のいいね（名前の出ない分）は最後に「このほか N人」と数だけ（`PhotoLikers.earlier`）
/// - 50人ずつ。続きは「もっと見る」
///
/// 読むのは開いたときだけ（`GET /user/photos/{id}/likers`・持ち主だけが読める）。
struct PhotoLikersSheet: View {
    let photoId: String

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var hidden: ModerationStore

    @State private var users: [FollowUser] = []
    @State private var total: Int?
    @State private var listed = 0
    @State private var isLoading = true
    @State private var loadingMore = false
    /// 「もっと見る」で続きを読めなかった訳（2026-12-25。前は黙っていて、押しても何も起きないように見えた）
    @State private var moreError: String?
    @State private var errorMessage: String?
    /// 自分がフォローしている人。**取れたときだけ札を出す**（`FollowListView` と同じ）
    @State private var myFollowing: Set<String>?
    /// 自分をフォローしている人（新しい順の最大50人だけ分かる）。「あなたをフォロー中」は分かった人にだけ付ける
    @State private var myFollowers: Set<String> = []
    @State private var working: Set<String> = []
    @State private var showUnfollow = false
    @State private var unfollowTargetId: String?
    @State private var actionError: String?
    /// 失敗した操作（フォローする＝true・外す＝false）。知らせの題に使う
    @State private var failedFollow = true
    /// 開いた時点のブロックの写し（行から開いた人のページでブロックしても、行を消してページを閉じない）
    @State private var dropped = ModerationSnapshot()

    private var shown: [FollowUser] { PhotoLikers.shown(dropped.follows(users), hidden: []) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    Text(PhotoLikers.privacyNote)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .padding(.bottom, JPSpace.xs)
                    content
                }
                .padding(.horizontal, ProfileV2.gutter)
                .padding(.bottom, JPSpace.section)
            }
            .refreshable { await load() }
            .background(WebTheme.card)
            .jpSheetHeader(closeIdentifier: "photoLikers.close", background: WebTheme.card) {
                heading
            } trailing: {
                EmptyView()
            }
            .unfollowConfirmation(isPresented: $showUnfollow) {
                if let id = unfollowTargetId { Task { await setFollowing(id, to: false) } }
            }
            // フォロー一覧（`FollowListView`）と同じ知らせ方
            .alert(Labels.Common.followFailed(wanted: failedFollow),
                   isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                Button(Labels.Common.close, role: .cancel) {}
            } message: {
                Text(actionError ?? "")
            }
        }
        .sheetToasts(tabMoves: false)
        .presentationBackground(WebTheme.card)
        .jpSheetDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task {
            dropped = hidden.snapshot
            await load()
        }
    }

    /// 「いいねしてくれた人 128人」（読めていない間は数を出さない）
    private var heading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(PhotoLikers.title)
                .font(JPFont.cardTitle)
            if let total {
                Text(PhotoLikers.count(total))
                    .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .foregroundStyle(WebTheme.text)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var content: some View {
        if let errorMessage, users.isEmpty {
            ErrorBanner(message: errorMessage, isBusy: isLoading) { Task { await load() } }
                .padding(.vertical, JPSpace.xs)
        } else if isLoading && users.isEmpty {
            JPLoadingState(kind: .personRows(trailing: .pill))
        }
        ForEach(shown) { user in
            row(user)
                .frame(minHeight: JPHeight.tallRow)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                }
        }
        switch PhotoLikers.tail(loaded: users.count, listed: listed, error: moreError) {
        case .none:
            EmptyView()
        case .failed(let message):
            ErrorBanner(message: message, isBusy: loadingMore) { Task { await loadMore() } }
                .padding(.vertical, JPSpace.xs)
        case .more:
            Button {
                Task { await loadMore() }
            } label: {
                Text(PhotoLikers.more)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(loadingMore)
            .accessibilityIdentifier("photoLikers.more")
        }
        if let total, !isLoading, PhotoLikers.earlier(total: total, listed: listed) > 0 {
            Text(PhotoLikers.earlierLine(PhotoLikers.earlier(total: total, listed: listed)))
                .font(JPFont.caption.monospacedDigit())
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, JPSpace.s)
                .accessibilityIdentifier("photoLikers.earlier")
        }
    }

    private func row(_ user: FollowUser) -> some View {
        HStack(spacing: 12) {
            NavigationLink { UserProfileView(userId: user.id) } label: {
                HStack(spacing: 12) {
                    FaceImage(user: user)
                        .frame(width: 44, height: 44)
                        .background(WebTheme.card)
                        .clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        PersonNameLines(user: user, lineLimit: 1)
                        if myFollowers.contains(user.id) {
                            Text(PhotoLikers.followsYou)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.text3)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("photoLikers.person")
            followButton(user)
        }
    }

    /// その場でフォローを返す（人のページ・フォロー一覧と同じ札 `FollowPill`。外すときは確認）
    @ViewBuilder
    private func followButton(_ user: FollowUser) -> some View {
        if let myFollowing, let me = auth.userId, user.id != me {
            let isFollowing = myFollowing.contains(user.id)
            Button {
                if isFollowing {
                    unfollowTargetId = user.id
                    showUnfollow = true
                } else {
                    Task { await setFollowing(user.id, to: true) }
                }
            } label: {
                FollowPill(title: isFollowing ? L("フォロー中", "Following") : L("フォローする", "Follow"),
                           isFollowing: isFollowing, confirmsUnfollow: true)
            }
            .buttonStyle(.borderless)
            .disabled(working.contains(user.id))
            .opacity(working.contains(user.id) ? 0.6 : 1)
            .accessibilityIdentifier("photoLikers.follow")
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        moreError = nil
        defer { isLoading = false }
        let me = auth.userId
        async let page = environment.social.photoLikers(photoId: photoId)
        async let following = try? environment.social.myFollowingIds()
        // 「あなたをフォロー中」の印のため（自分のフォロワーの新しい順の最大50人。分かった人にだけ付ける）
        async let followers = Self.followers(of: me, social: environment.social)
        do {
            let first = try await page
            users = first.users
            total = first.total
            listed = first.listed ?? first.users.count
        } catch is CancellationError {
            // 閉じた・引き下げの途中で取り消された。失敗と言わない
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
        }
        // `if let x = await …` は手元の構文の検査が読めないので、先に受けてから見る（`FollowListView` と同じ）
        let ids = await following
        let mine = await followers
        if let ids { myFollowing = Set(ids) }
        if let mine { myFollowers = Set(mine.users.map(\.id)) }
    }

    private static func followers(of me: String?, social: SocialService) async -> SocialService.FollowList? {
        guard let me else { return nil }
        return try? await social.followers(userId: me)
    }

    private func loadMore() async {
        guard !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let next = try await environment.social.photoLikers(photoId: photoId, offset: users.count)
            let known = Set(users.map(\.id))
            users += next.users.filter { !known.contains($0.id) }
            listed = next.listed ?? listed
            total = next.total
            moreError = nil
        } catch is CancellationError {
            // 閉じた。失敗と言わない
        } catch {
            moreError = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
        }
    }

    private func setFollowing(_ id: String, to follow: Bool) async {
        guard !working.contains(id) else { return }
        working.insert(id)
        defer { working.remove(id) }
        let viewer = auth.userId
        do {
            let result = follow
                ? try await environment.social.follow(userId: id)
                : try await environment.social.unfollow(userId: id)
            guard auth.userId == viewer else { return }
            if result.following { myFollowing?.insert(id) } else { myFollowing?.remove(id) }
        } catch {
            guard auth.userId == viewer else { return }
            failedFollow = follow
            actionError = (error as? LocalizedError)?.errorDescription ?? L("もう一度お試しください", "Please try again")
        }
    }
}

extension PhotoLikers {
    /// 一覧の終わりに出すもの
    enum Tail: Equatable {
        case none
        /// 「もっと見る」
        case more
        /// 続きを読めなかった（訳と「もう一度」）
        case failed(String)
    }

    /// 続きが残っていなければ何も出さない。残っていて、直前に読めなかったら「もう一度」を出す
    static func tail(loaded: Int, listed: Int, error: String?) -> Tail {
        guard hasMore(loaded: loaded, listed: listed) else { return .none }
        return error.map(Tail.failed) ?? .more
    }
}
