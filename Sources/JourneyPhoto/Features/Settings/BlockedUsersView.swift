import SwiftUI

/// ブロックした人の一覧と解除。
///
/// **解除できる場所が要る。** ブロックだけできて外せないと、
/// 誤って押した人が戻せない。
///
/// **v2（2026-10-14・板 BlockedUsers）**: 左寄せの明朝 30 の大見出しと説明（13・text-2）、人の行は 64 で
/// 下に白 8% の区切り線、アイコンは少し灰色に（見えなくなった人だと分かる・`BlockedUsersLayout.avatarGrayscale`）、
/// 「解除」は線のボタン（白 14%）
///
/// 2026-12-10 判断（設定の案 A）: 0人・読み込み中・読めなかったときを、ほかの画面と同じ共通の部品にした
/// （`EmptyState`・`JPLoadingState(.personRows(trailing: .pill))`・`ErrorBanner` の「もう一度試す」）。
/// 前は灰色の1行、真ん中の回る印、赤い文だけで、読めなかったときに「もう一度」が無かった（引っぱって読み直すしかなかった）
struct BlockedUsersView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @State private var users: [FollowUser] = []
    @State private var isLoading = true
    /// 一覧を読めなかった（「もう一度試す」を出す）
    @State private var loadError: String?
    /// 一度でも読み終えたか。**「ブロックしている人はいません」は読み終えてから**
    /// ——最初の読み込みが取り消されると、空の一覧のまま「いません」と出ていた
    @State private var hasLoaded = false
    /// いま解除を送っている相手（二度押しで2回投げない）
    @State private var working: Set<String> = []
    /// 何回目の読み込みか。**解除より前に始めた読み込みの返事は捨てる**
    /// ——引き下げ更新の返事が解除の後に届くと、解除した人が一覧と
    /// 端末の控え（`replaceBlocked`）の両方に戻っていた
    @State private var loadGeneration = 0

    var body: some View {
        List {
            Text(L("ブロックした人", "Blocked people"))
                .font(JPFont.display(SettingsLayout.titleSize, relativeTo: .largeTitle))
                .foregroundStyle(WebTheme.text)
                .padding(.horizontal, JPSpace.xxs)
                .accessibilityAddTraits(.isHeader)
                .jpPlainListRow(top: JPSpace.xs, bottom: 0)
            // 板の説明。**同じ文をアプリの他の入口（確認・通報）でも使っている**（`BlockConfirmationText`）
            // 板 v2: 13・text-2
            Text(BlockConfirmationText.effect)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .padding(.horizontal, JPSpace.xxs)
                .jpPlainListRow(top: 6, bottom: JPSpace.s)
            switch BlockedUsersPhase.of(isLoading: isLoading, hasLoaded: hasLoaded, isEmpty: users.isEmpty,
                                        failed: loadError != nil) {
            case .loading:
                JPLoadingState(kind: .personRows(trailing: .pill))
                    .jpPlainListRow(top: 0, bottom: 0)
            case .failed, .listFailed:
                ErrorBanner(message: loadError ?? Labels.Common.loadFailed, isBusy: isLoading) {
                    Task { await load() }
                }
                .jpPlainListRow()
            case .empty:
                EmptyState(icon: BlockedUsersLayout.emptyIcon, title: L("ブロックしている人はいません", "No one is blocked"),
                           message: L("ブロックすると、ここに並びます。", "People you block will appear here."))
                    .jpPlainListRow()
            case .list:
                EmptyView()
            }
            ForEach(users) { user in
                HStack(spacing: 12) {
                    // **プロフィールへは飛ばさない**（板はリンク）。プロフィール画面は
                    // ブロック中を見ておらず、「フォローする」が出て押すとサーバーに断られる
                    person(user)
                    Button {
                        Task { await unblock(user) }
                    } label: {
                        // 余白と枠は**中身の側**に置く。外に付けると押せるのは文字だけで、
                        // 枠の縁を押すと行の方が反応していた
                        Text(L("解除", "Unblock"))
                            .font(JPFont.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text)
                            .padding(.horizontal, JPSpace.m)
                            .frame(minWidth: 44, minHeight: JPHeight.inlineButton)
                            // 板 v2: 線のボタンの縁（白 14%）
                            .overlay(Capsule().strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
                            // 見た目は 36pt、押せる高さは 44pt（`FollowPill` と同じ）
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    // 行の中のボタンは borderless にしないと、行のどこを
                    // 押しても反応する
                    .buttonStyle(.borderless)
                    .disabled(working.contains(user.id))
                    // 読み上げでは誰の解除か分かるように（「解除」だけでは行の名前と離れて聞こえる）
                    .accessibilityLabel(L("\(user.displayName)のブロックを解除", "Unblock \(user.displayName)"))
                }
                // 板 v2: 人の行は 64、下に白 8% の区切り線
                .frame(minHeight: JPHeight.tallRow)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                }
                .jpPlainListRow(top: 0, bottom: 0)
            }
        }
        .listStyle(.plain)
        .webScreen()
        // 戻るボタンの文言のために題は持つが、バーの中央には出さない（板は左寄せの大見出しだけ・設定と同じ）
        .navigationTitle(L("ブロックした人", "Blocked people"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    /// アイコンと名前・@ユーザー名（板 45）。@ユーザー名は一覧の応答が各行に持つ
    /// （2026-09-26 から）。無い人・退会した人・101人目以降は名前だけ
    private func person(_ user: FollowUser) -> some View {
        HStack(spacing: 12) {
            FaceImage(user: user)
                .frame(width: 44, height: 44)
                .background(WebTheme.surface)
                .clipShape(Circle())
                // 板 v2: 少し灰色に（見えなくなった人だと分かる）。名前は白のまま
                .grayscale(BlockedUsersLayout.avatarGrayscale)
            PersonNameLines(user: user, lineLimit: 1)
            Spacer(minLength: 0)
        }
    }

    private func load() async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        loadError = nil
        defer { if generation == loadGeneration { isLoading = false } }
        let owner = auth.userId
        // 取りに行く前に札を取る（起動時の同期と、どちらが後に始まったかを見分ける）
        let fetch = hidden.beginBlockFetch()
        do {
            let list = try await environment.moderation.blocks()
            // 返ってくる間に人が替わっていたら、一覧にも書かない
            guard generation == loadGeneration, auth.userId == owner else { return }
            users = list.users
            hasLoaded = true
            // **サーバーの一覧で上書きする。** 端末のぶんを足し合わせると、
            // 別の端末で解除したのに「見えないまま」になる
            // 返ってくる間に人が替わっていたら書かない
            hidden.replaceBlocked(with: list.blockedIds, for: owner, fetch: fetch)
            await apply()
        } catch is CancellationError {
            // 取り消された（画面を離れた・引き下げの途中で描き直された）。失敗と言わない
        } catch {
            guard generation == loadGeneration else { return }
            loadError = (error as? LocalizedError)?.errorDescription ?? Labels.Common.loadFailed
        }
    }

    /// 「見せない」を公開一覧の側へ渡し直す。
    private func apply() async {
        await environment.gallery.setHidden(hidden.snapshot)
    }

    /// 解除する。2026-12-21 判断（細かい直し 14）: 解除はすぐ効いて戻せず、失敗の文は一覧の上（画面の外のことがある）に
    /// 出ていた。**解除したら「元に戻す」付きの知らせ**（約6秒・`ToastCenter.Undo`）、**失敗も知らせで「もう一度試す」付き**にした
    private func unblock(_ user: FollowUser) async {
        let userId = user.id
        guard !working.contains(userId) else { return }
        working.insert(userId)
        defer { working.remove(userId) }
        let owner = hidden.owner
        // 元に戻すときに同じ位置へ戻す
        let index = users.firstIndex { $0.id == userId }
        // 押した人。🔴 **次の人の読み込みを捨てない**（2026-10-17）。
        // ここで世代を進めると、人が替わったあとに始まった読み込みの答えが落ち、
        // 前の人の一覧から1人消した姿が次の人の画面に残る
        let sender = auth.userId
        do {
            try await environment.moderation.unblock(userId: userId)
            guard Self.keepsUnblock(sender: sender, viewer: auth.userId) else { return }
            loadGeneration += 1
            isLoading = false
            hidden.unblock(userId, for: owner)
            await apply()
            users.removeAll { $0.id == userId }
            toasts.show(BlockedUsersText.unblocked(user.displayName),
                        undo: ToastCenter.Undo(title: BlockedUsersText.undo) {
                            await reblock(user, at: index, sender: sender)
                        })
        } catch {
            guard Self.keepsUnblock(sender: sender, viewer: auth.userId) else { return }
            let reason = (error as? LocalizedError)?.errorDescription ?? BlockedUsersText.unblockFailed
            toasts.show(reason, kind: .failure, actionTitle: Labels.Common.retry,
                        action: { Task { await unblock(user) } })
        }
    }

    /// 「元に戻す」: ブロックし直して、一覧の同じ位置へ戻す（ブロックの通信はほかの画面と同じ `blockAndHide`）。
    /// 戻せたかを返す（戻せなければ知らせが「取り消せませんでした」を出す）
    private func reblock(_ user: FollowUser, at index: Int?, sender: String?) async -> Bool {
        guard Self.keepsUnblock(sender: sender, viewer: auth.userId) else { return false }
        do {
            try await hidden.blockAndHide(user.id, environment: environment)
        } catch {
            return false
        }
        guard Self.keepsUnblock(sender: sender, viewer: auth.userId) else { return true }
        // 戻す前に始めた読み込みの返事は捨てる（解除と同じ・戻した人が一覧から消えない）
        loadGeneration += 1
        isLoading = false
        users = BlockedUsersText.restoring(user, at: index, in: users)
        return true
    }

    /// 解除の答えを書くか。**押した人が、まだその人のときだけ**
    static func keepsUnblock(sender: String?, viewer: String?) -> Bool {
        sender != nil && sender == viewer
    }
}

/// ブロックした人の画面の言葉と、解除を元に戻すときの並べ方（2026-12-21・細かい直し 14）
enum BlockedUsersText {
    static func unblocked(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        // 名前の無い人に「さん」だけを付けない
        guard !trimmed.isEmpty else { return L("ブロックを解除しました", "Unblocked") }
        return L("\(trimmed)さんのブロックを解除しました", "Unblocked \(trimmed)")
    }
    static var undo: String { L("元に戻す", "Undo") }
    static var unblockFailed: String { L("解除できませんでした", "Couldn't unblock") }

    /// 元に戻した人を一覧へ戻す。**前と同じ位置**（並びが変わると、戻ったのか分かりにくい）。もう居れば何もしない
    static func restoring(_ user: FollowUser, at index: Int?, in users: [FollowUser]) -> [FollowUser] {
        guard !users.contains(where: { $0.id == user.id }) else { return users }
        var next = users
        next.insert(user, at: min(max(index ?? 0, 0), next.count))
        return next
    }
}

/// ブロックした人の画面の決まり（v2 の板 BlockedUsers）。テストで見張る
enum BlockedUsersLayout {
    /// アイコンの灰色の度合い（板: grayscale(.6)）
    static let avatarGrayscale: Double = 0.6
    /// 0人の印（人に×の線画・`EmptyState`）
    static let emptyIcon = "person.crop.circle.badge.xmark"
}

/// ブロックした人の一覧の出し方（2026-12-10 判断）。一覧があれば、読み直し中や読み直しの失敗でもそのまま出す。
/// 読み直しに失敗したときは、一覧の上に「もう一度試す」つきの帯を出す（`listFailed`・確かめ役の指摘。
/// 前は一覧のまま黙っていて、古い一覧だと分からなかった）
enum BlockedUsersPhase: Equatable {
    case loading, failed, empty, list, listFailed

    static func of(isLoading: Bool, hasLoaded: Bool, isEmpty: Bool, failed: Bool) -> BlockedUsersPhase {
        guard isEmpty else { return failed ? .listFailed : .list }
        if failed { return .failed }
        // **「いません」は読み終えてから**（最初の読み込みが取り消されると、空の一覧のまま「いません」と出ていた）
        if isLoading || !hasLoaded { return .loading }
        return .empty
    }
}
