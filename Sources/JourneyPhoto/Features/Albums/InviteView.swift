import SwiftUI

/// 招待リンクの中身を見て、参加する。Web の `/j?t=…`（`app/j/page.tsx`）と対。
///
/// **参加したあとの行き先まで作る。** 以前は「参加する」を押しても
/// 一覧（自分が作ったアルバムしか出ない）に戻るだけで、**アルバムを見ることも
/// そこへ投稿することもできなかった**。参加したら端末に覚え
/// （`JoinedAlbumsStore`）、この画面と投稿画面の行き先に出す。
/// シートに渡す合図。`String` は `Identifiable` ではないので包む。
struct InviteToken: Identifiable, Equatable {
    let id: String
    var token: String { id }
}

struct InviteView: View {

    let token: String

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var joined: JoinedAlbumsStore
    @EnvironmentObject private var auth: AuthStore
    @Environment(\.dismiss) private var dismiss

    /// ブロック・通報した写真を落とすための控え（`frontModeration`）
    @State private var dropped = ModerationSnapshot()

    @State private var preview: AlbumService.InvitePreview?
    @State private var isLoading = true
    @State private var isJoining = false
    @State private var message: String?
    /// 読み込みの失敗が**押し直せば直りうる**ものか（圏外・5xx）。
    /// 失効した招待（4xx）に「もう一度」を出しても何も変わらない
    @State private var canRetry = false
    /// 未ログインの「新規登録」「ログイン」から開くログイン画面（札 #630）
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    /// 参加しているアルバムの「写真を足す」から開く投稿の画面
    @State private var showUpload = false

    /// 既に参加しているか（端末が覚えている分）。
    private var alreadyJoined: Bool {
        guard let id = preview?.album.id else { return false }
        return joined.entries.contains { $0.id == id }
    }

    var body: some View {
        Group {
            if isLoading {
                // v2: 読み込みは骨格（0.3 秒より早ければ出さない）
                JPLoadingState(kind: .grid)
                    .frame(maxHeight: .infinity, alignment: .top)
            } else if let preview {
                content(preview)
            } else {
                // **取り消された招待もここに来る**（30日で失効・作り直しでも失効）。
                // 参加済みなら、見られないだけで**投稿はできる**——
                // サーバーは会員かどうかで通す（`upload.ts` の `isAlbumMember`）
                // v2 Components 06: 失敗は共通の並び（何が起きたか → どうなっているか → もう一度）。
                // 「もう一度」は押し直せば直りうるときだけ（失効した招待には出さない）
                VStack(spacing: JPSpace.xs) {
                    // 2026-11-12（第2章）: 押し直せば直りうる回は「読み込めませんでした」、そうでなければ「使えません」
                    ErrorBanner(title: canRetry ? L("招待を読み込めませんでした", "Couldn't load the invite")
                                                : L("この招待リンクは使えません", "This invite link isn't valid"),
                                message: message ?? (canRetry ? ErrorBanner.defaultMessage
                                                     : L("期限が切れたか、取り消された招待です",
                                                         "The invite has expired or was withdrawn.")),
                                retry: canRetry ? { Task { await load() } } : nil)
                    if joined.entries.contains(where: { $0.token == token }) {
                        // **言い切らない。** 招待の取り消しと、アルバムそのものの削除は同じ 410 で
                        // 返り、見分けられない。消されていたら投稿は「見つかりません」で断られる
                        Text(L("アルバムが残っていれば、投稿画面で行き先に選べます。",
                               "If the album still exists, you can choose it when you post."))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, JPSpace.xl)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(alreadyJoined ? Labels.Navigation.albums : L("アルバムの招待", "Album invite"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SheetCloseButton(action: { dismiss() })
            }
        }
        .frontModeration($dropped)
        // **読めていれば読み直さない。** 写真の詳細から戻るたびに走り、
        // 一覧がくるくるに置き換わって見ていた位置を失っていた
        .task { if preview == nil { await load() } }
    }

    /// 参加を断られた理由の行（そこまで送る先）
    private static let errorRow = "invite.error"

    /// 招待の中身（板 v2 Invite）: アルバムの中身（`AlbumPhotosContent`）と、下に固定の主ボタン（写真のある画面なので白）
    private func content(_ preview: AlbumService.InvitePreview) -> some View {
        // 通報した写真・ブロックした人の写真は落とす（招待の中身はサーバーが絞らない）。
        // 持ち主はサーバー（`GET /invites/{token}`）が写真ごとに `userId` で返す
        // （2026-10-07・既知 H-1。それより前のサーバーは返さず、ブロックの分は落とせなかった）
        let photos = dropped.visible(preview.photos)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 参加しているアルバムを開いたときは「招待されています」と言わない（2026-12-27・札 #1099）
                AlbumPhotosContent(standing: alreadyJoined ? .joined : .invited, title: preview.album.title,
                                   members: preview.album.members, photos: photos, photoCount: photos.count)

                if let message {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(WebTheme.danger)
                        .padding(.horizontal, JPSpace.l)
                        .padding(.top, JPSpace.m)
                        .id(Self.errorRow)
                }
            }
            .padding(.bottom, JPSpace.screenEnd)
        }
        // 「このアルバムに参加する」は下に固定、断られた理由は写真の格子の下。写真が多いと画面の外に出るので送る（2026-12-22 判断）
        .jpScrolls(to: Self.errorRow, whenShown: message)
        .safeAreaInset(edge: .bottom) { joinBar(preview, isEmpty: photos.isEmpty) }
        .sheet(isPresented: $showUpload) { uploadScreen(preview.album) }
        // 未ログインの「新規登録」「ログイン」から今のログイン画面（ログインできたら閉じて、参加のボタンが出る）
        .signInPrompt(ask: $signInAsk, open: $signInOpen)
        .webScreen()
    }

    /// 未ログインの参加の帯の一行（ログイン画面の上にも出す）
    nonisolated static var signInReason: String { L("参加するにはログインしてください", "Sign in to join") }
    /// 「新規登録」から開くときの一言（登録の欄の上に出す・札 #630）
    nonisolated static var signUpReason: String { L("登録すると、このアルバムに参加できます", "Sign up to join this album") }

    /// 下に固定の参加の帯（`jpBottomBar`）。主ボタンは写真のある画面なので白
    /// （`JPPillStyle.main(onPhoto: true)`）。未ログインは一行と登録の口、
    /// 参加済みは「写真を足す」（2026-12-27。前は投稿画面へ行くよう文で案内するだけだった）
    @ViewBuilder
    private func joinBar(_ preview: AlbumService.InvitePreview, isEmpty: Bool) -> some View {
        VStack(spacing: 10) {
            if auth.userId == nil {
                Text(Self.signInReason)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                // 2026-11-15（札 #630）: 一行だけで先へ進む口が無かった。招待された人の多くはまだ登録していないので、
                // 新規登録を主（写真のある画面なので白）、ログインを線のボタンで並べる
                SignInAskButtons(reason: Self.signInReason, signUpReason: Self.signUpReason, onPhoto: true, identifier: "invite") { signInOpen = $0 }
            } else if alreadyJoined {
                AlbumAddButton(empty: isEmpty, identifier: "invite.add") { showUpload = true }
            } else {
                Button {
                    Task { await join(preview) }
                } label: {
                    Group {
                        if isJoining {
                            HStack { ProgressView().tint(WebTheme.accentText); Text(L("参加しています…", "Joining…")) }
                        } else {
                            Text(L("このアルバムに参加する", "Join this album"))
                        }
                    }
                    .jpPillButton(.main(onPhoto: true))
                }
                .buttonStyle(.plain)
                .disabled(isJoining)
                Text(L("参加しているアルバムは、投稿画面で行き先に選べます", "Albums you've joined can be chosen when you post"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .multilineTextAlignment(.center)
            }
        }
        .jpBottomBar()
    }

    /// 投稿の画面（行き先はこのアルバム）。全部を送り終えたら、骨組みに戻さずに読み直す。読めなければ前のまま
    private func uploadScreen(_ album: Album) -> some View {
        NavigationStack {
            UploadView(initialAlbum: album,
                       onSaved: { TabRouter.shared.notePosted($0) },
                       onSubmitFinished: { _ in Task { await refreshQuietly() } })
        }
    }

    private func refreshQuietly() async {
        let refreshed = try? await environment.albums.invite(token: token)
        if let refreshed { preview = refreshed }
    }

    private func load() async {
        isLoading = true
        canRetry = false
        // 前の回の失敗の文を残さない（再試行で開けたのに赤い文が並ぶ）
        message = nil
        defer { isLoading = false }
        // `join` と同じく、読む前の人を取る
        let owner = joined.owner
        do {
            let opened = try await environment.albums.invite(token: token)
            preview = opened
            joined.renew(id: opened.album.id, title: opened.album.title, token: token, for: owner)
        } catch {
            preview = nil
            // 押し直して直りうるのは圏外・読めない応答（キャプティブポータルの HTML など）・
            // サーバーの一時的な失敗だけ。失効した招待（404・410）には出さない
            switch error as? APIError {
            case .unreachable?, .decoding?: canRetry = true
            case .server(let status, _)?: canRetry = status >= 500 || status == 429
            default: canRetry = false
            }
            message = (error as? LocalizedError)?.errorDescription
                ?? L("この招待リンクは使えません", "This invite link isn't valid")
        }
    }

    private func join(_ preview: AlbumService.InvitePreview) async {
        // 素早く2回押すと、`.disabled` が効く前に2本目の Task が走る
        guard !isJoining else { return }
        isJoining = true
        message = nil
        defer { isJoining = false }
        // 送る前の人を取る。**答えを待つ間にアカウントを替えても、参加した人の控えに書く**
        // （替わった後の人の一覧に、前の人が参加したアルバムを入れない）
        let owner = joined.owner
        do {
            let result = try await environment.albums.join(token: token)
            // **サーバーが返した ID を使う**（プレビューと食い違ったら、そちらが正）
            joined.remember(id: result.albumId, title: preview.album.title, token: token, for: owner)
            // 人数を取り直す（参加しても「N 人」のままだった）。取れなければ前のまま
            await refreshQuietly()
        } catch {
            message = (error as? LocalizedError)?.errorDescription
                ?? L("参加できませんでした", "Couldn't join")
        }
    }
}
