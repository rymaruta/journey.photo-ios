import Foundation
// `ObservableObject` と `@Published` は Combine のもの。SwiftUI を読む
// ファイルは再輸出で使えるが、ここは読んでいないので明示する
import Combine

@MainActor
final class PhotoDetailViewModel: ObservableObject {

    /// いいね数。**分からない間は nil**（一覧に数が無く、読み込みも取れていない）。
    /// 0 は「まだ誰も押していない」と読まれるので、分からない回に出すと嘘になる
    @Published private(set) var likes: Int?
    /// **直前に押した回に**サーバーが答えた数。答えが無かった回は nil。
    /// ホームへ渡すのはこれだけ（`LikeCountStore`——開いたときに読んだ数は渡さない）
    @Published private(set) var lastLikeAnswer: Int?
    @Published private(set) var liked = false
    @Published private(set) var comments: [PhotoComment] = []
    /// コメントの総数。**サーバーから取れたときだけ入る**（取れなければ nil）。
    ///
    /// 以前は `Int = 0` で、読み込み前も圏外も「0」と描いていた。
    /// 0 は「まだ無い」と読まれるので、分からない回に出すと嘘になる。
    @Published private(set) var commentCount: Int?
    /// 直近の読み込みでコメントが引けなかった。
    /// **「まだ無い」と「取れなかった」を画面で分ける**ためのもの
    @Published private(set) var commentsUnavailable = false
    /// 「もう一度試す」でコメントを読み直している間（二度押しで2本投げない）
    ///
    /// **どの1枚を読み直しているかで持つ。** 画面で1つの印にしていると、前の1枚の
    /// 読み直し（圏外で長く待つ）の間、隣へ送った1枚の送信・削除・再試行まで押せなかった
    /// 1つの枠にすると、別の1枚の読み直しで上書きされて守りが外れる（集合で持つ）
    var isReloadingComments: Bool { reloadingComments.contains(photoId) }
    @Published private(set) var reloadingComments: Set<String> = []
    /// 打ち直したら、送れなかった知らせ（`commentPostError`）を消す——古い失敗を新しい文の上に残さない。
    /// **打ちかけの文は写真ごとに覚える**（写真から戻っても、隣へ送って戻っても欄に戻す・`TypingDrafts`・2026-11-30）
    ///
    /// **入力欄だけが見る別の箱（`comment`）に持つ**（2026-12-13 判断・見た目は同じ）。ここに `@Published` で
    /// 置くと、1文字打つたびに写真詳細の画面全体（写真・コメント一覧・操作の段）を描き直していた
    var draftComment: String {
        get { comment.text }
        set { comment.text = newValue }
    }
    let comment = CommentDraft()
    @Published var errorMessage: String?
    /// コメントのいいね、削除の失敗（コメントの id → 文）。**押したコメントの下に出す**（2026-12-27 判断、札 #1099。
    /// 前は写真の下の `errorMessage` に出て、押した所から離れて見えなかった）
    @Published var commentErrors: [String: String] = [:]
    /// **返信している相手のコメント**（2026-11-11・札 #541 の ②）。コメントの下の「返信」で入り、
    /// 欄の上に「〇〇さんに返信中」と ×。送れたら外す。隣へ送る（`show`）・相手のコメントが一覧から
    /// 消えた（`applyComments`・`deleteComment`）ときも外す——無い相手に「返信中」を出さない
    ///
    /// 2026-12-21: **書きかけの文と一緒に相手も覚える**（`TypingDrafts.rememberReply`）。写真から戻っても、隣へ送って
    /// 戻っても、返信のまま続きを書ける
    @Published var replyingTo: PhotoComment? {
        didSet {
            guard replyingTo?.id != oldValue?.id, !isSwitchingPhoto else { return }
            waitingReplyId = nil
            TypingDrafts.rememberReply(replyingTo?.id, on: draftPlace(photoId))
        }
    }
    /// 覚えていた返信の相手の id。**コメントを読み終えるまで待ってから付ける**（`applyComments`）——相手のコメントが
    /// もう無ければ付けない
    private var waitingReplyId: String?
    /// 隣の写真へ入れ替えている最中（前の写真の相手を、次の写真の書きかけとして書かない）
    private var isSwitchingPhoto = false
    /// コメントを送れなかった知らせ。**入力欄のすぐ上に出す**（`errorMessage` は操作の段に出るので、
    /// 欄から遠く、送れなかったことに気づかれなかった）。書いた文は残す（下で消さない）。
    /// 2026-10-21 判断: 送り直す・打ち直す（`draftComment`）・隣へ送る（`show`）・人が替わる（`setUser`）ときに消す
    /// （古い失敗を新しい文の上に残さない）
    @Published var commentPostError: String?
    /// コメントを送っている最中（二度押しで同じ文を2件送らない）
    ///
    /// **どの1枚に送っているかで持つ**（2026-12-25・`reloadingComments` と同じ）。画面で1つの印だと、送った直後に
    /// 隣へ送った1枚の `load` がコメントを捨て、骨組みのまま終わらなかった
    var isPosting: Bool { postingComments.contains(photoId) }
    @Published private var postingComments: Set<String> = []
    /// 消している途中のコメント（コメントの id → 写真の id）。二度押しで2回送ると、2回目が「見つかりません」を出す
    @Published private var deletingComments: [String: String] = [:]
    func isDeletingComment(_ id: String) -> Bool { deletingComments[id] != nil }
    /// いいねを送っている途中のコメント（2026-12-13・札 #895）。送っている間は押しても送らない
    @Published private(set) var likingCommentIds: Set<String> = []
    /// この画面で押したコメントのいいね（コメントの id → いちばん新しい手元の値）。読み直しの答えに重ねる
    /// （`CommentLikeMark.merge`）
    private var commentLikeMarks: [String: CommentLikeMark] = [:]
    /// いいねを押した・答えが届いた順番。読み始めに控えて、`commentLikeMarks` がそれより後のものかを見る
    private var commentLikeStep = 0
    /// この画面で書いた・消したコメント。**読み込んだ一覧に重ねて採る**
    /// ——投稿の前に読んだ一覧が後から届いて、書いたばかりのコメントが消えたり、
    /// 消したコメントが戻ったりしていた（`CommentMerge`）
    /// **写真ごとに持つ。** 束の隣へ送る（`show`）ので、1本にすると p1 で書いた
    /// コメントが p2 の一覧に「未反映の自分の投稿」として差し込まれていた
    private var postedComments: [String: [PhotoComment]] = [:]
    private var deletedCommentIds: Set<String> = []
    /// いいねを送っている最中の印。**二度押しで2回投げない**——素早く2回叩くと、
    /// 1回目の応答が返る前に2回目が `liked` の古い値を見て走り、
    /// **「いいね」と「取り消し」が同時に飛ぶ**。
    ///
    /// 🔴 **写真ごとの印（`LikeCountStore` の送信中）に一本化した。** 以前は画面に1つの
    /// `isLiking` で、束を左右に送った後の♥が、前の1枚の送信中は黙って無視されていた。
    /// 印は**画面をまたいで共有の `LikeCountStore` だけ**——`toggleLike(gate:)`・`load(gate:)` の
    /// 引数は省けない（自前の空の印を持つと、二つの印が食い違う）
    /// 写真ごとの、押したいいねが**受け付けられた**回数。**読み込みの間にその写真で
    /// 増えたら、その読み込みのハートと数は書かない**——開いた
    /// 直後に押すと、先に出ていた読み込みの（押す前の）答えが後から届き、押した
    /// ハートと数を戻していた。写真ごとに持つのは、束の隣へ送った後に前の1枚の
    /// 答えが届いても、今の1枚の読み込みを捨てないため。断られた回は数えない
    /// （サーバーは変わっていないので、読み込みの答えが正しい）
    private var acceptedLikes: [String: Int] = [:]
    /// 今の1枚の数を**サーバーから**得たか（読み込み・押した答え）。
    /// 得るまでは `show` が渡す数（ホームのカードと同じ出どころ・`LiveLikes.base`）で
    /// 入れ直す——init の時点では `LikeCountStore` を読めず、一覧の古い数で始まるため
    private var likesFromServer = false
    /// 今の1枚に**押した回の答え**が届いた時刻（ホームで押した `LikeCountStore` の
    /// 答え・この画面で押した答え）。そこから `LiveLikes.serverStaleness` の間に
    /// 読んだ数と印は、押す前の古い答えでありうるので書かない（`LiveLikes.readSupersedes`）
    private var likeAnsweredAt: Date?
    /// 今の1枚のハートを**サーバーで確かめた**時刻（読み込みの「自分が押しているか」・押した答え）。
    /// 🔴 これより古い端末の控え（`show` の `liked`）では上書きしない
    /// （`LiveLikes.storedLikedWins`）。大きく見る画面を閉じた後の `.task` が控えの白で
    /// 上書きし、読み直しも走らないので白い♥のまま固まっていた
    private var likedConfirmedAt: Date?
    /// **いまコメントの中身が入っている写真。** 読み終えたときだけ入り、読みに行く前・
    /// 別の1枚へ送ったときに nil に戻す。画面はこれと今の1枚を比べて、
    /// 読み直しを省いてよいかを決める（`PhotoDetailRules.rereadPlan`）
    @Published private(set) var commentsPhotoId: String?
    /// 投稿者の公開プロフィール。**@ユーザー名を出すため**（写真の行は
    /// 表示名しか持っていない）。取れなければ nil——名前だけ出す
    @Published private(set) var owner: UserProfile?

    /// いま画面の上に出ている1枚。**束を左右に送ると替わる**（`show`）
    private(set) var photoId: String
    private let social: SocialService
    /// 返す相手が決まっている回の、相手のコメント（`init` の `answering`）
    private let answering: PhotoComment?

    /// **画面ができてから入る。** `@StateObject` の初期化時には
    /// `EnvironmentObject`（＝ログイン状態）をまだ読めないので、
    /// `.task` で渡してもらう。init で `false` に固定すると
    /// 「ログインしているのに、いいねが押せない」になる。
    private var isSignedIn = false

    /// - Parameter initialLikes: 一覧から来た写真の数。**読み込みが終わるまで 0 と出さない**
    ///   （圏外で取れなかった回も、一覧の数を出し続ける）
    /// - Parameter answering: 返す相手のコメントが決まっている回（お知らせの「コメントに続けて返す」・`CommentAnswerSession`）。
    ///   はじめからそのコメントへの返信になり、書きかけもそのコメントの分だけを使う
    init(photoId: String, social: SocialService, initialLikes: Int? = nil, answering: PhotoComment? = nil) {
        self.photoId = photoId
        self.social = social
        self.answering = answering
        self.likes = initialLikes
        // 前に開いたときの打ちかけのコメント（init の中なので覚え直さない）
        comment.text = TypingDrafts.recalled(draftPlace(photoId))
        waitingReplyId = TypingDrafts.recalledReply(draftPlace(photoId))
        if let answering { replyingTo = answering }
        // 打ち直したら古い失敗を消し、写真ごとに覚える（init で戻した文は覚え直さないので、つなぐのは後）
        comment.onEdit = { [weak self] text in self?.commentEdited(text) }
    }

    /// 書きかけを覚える場所。返す相手が決まっている回（`answering`）は、そのコメントの分
    private func draftPlace(_ id: String) -> TypingDrafts.Place {
        answering.map { .commentReply(photoId: id, commentId: $0.id) } ?? .comment(id)
    }

    private func commentEdited(_ text: String) {
        if commentPostError != nil { commentPostError = nil }
        TypingDrafts.remember(text, on: draftPlace(photoId))
    }

    /// 今の人（`auth.userId`）。**ログインの有無ではなく人で見る**——A から B へ直接切り替えた
    /// 回に、A で確かめた♥を B の画面に残さない
    private var userId: String?

    func setUser(_ userId: String?) {
        // 人が替わったら、前の人で確かめたハートを信じない
        if userId != self.userId {
            likedConfirmedAt = nil
            // 前の人が書きかけた返信の相手も持ち越さない（開いた直後の「まだ分からない」からは持ち越す）
            if self.userId != nil { waitingReplyId = nil }
            // 前の人が押したコメントのいいねを、次の人の一覧に重ねない
            commentLikeMarks = [:]
            // 前の人の「送れなかった」を次の人の欄に出さない（2026-10-21）
            commentPostError = nil
            unconfirmed = nil
            commentErrors = [:]
            // 前の人のフォロー中を、次の人の候補に出さない
            comment.picks = []
            comment.following = []
            comment.followingLoaded = false
        }
        self.userId = userId
        isSignedIn = userId != nil
    }

    /// 束の別の1枚へ送った。**数・ハート・コメントをその1枚のものに入れ替える。**
    ///
    /// 🔴 送っても開いた1枚のままだったので、2枚目を見ながら押したいいねや
    /// コメントが1枚目に付いていた。書きかけのコメントは1枚ごとに覚えて入れ替える（2026-11-30・`TypingDrafts`）
    ///
    /// - Parameter liked: 端末の控え（`FavoritesStore`）が言う「押してある」。
    ///   **読めるまではこれを出す**——白で始めると、圏外で開いたいいね済みの写真が
    ///   白いハートになり、押すと「いいね」を送って（届かず）控えまで消していた
    ///   - answeredAt: 押した回の答えの時刻（`LikeCountStore.Entry.at`）。無ければ nil
    func show(photoId: String, initialLikes: Int?, liked: Bool, answeredAt: Date? = nil) {
        if photoId != self.photoId {
            isSwitchingPhoto = true
            replyingTo = nil
            isSwitchingPhoto = false
            self.photoId = photoId
            likes = initialLikes
            likesFromServer = false
            likeAnsweredAt = answeredAt
            likedConfirmedAt = nil
            lastLikeAnswer = nil
            comments = []
            commentsPhotoId = nil
            commentCount = nil
            commentsUnavailable = false
            // 前の1枚の書きかけは前の1枚に覚えてある。この1枚の書きかけを欄に戻す
            draftComment = TypingDrafts.recalled(draftPlace(photoId))
            waitingReplyId = TypingDrafts.recalledReply(draftPlace(photoId))
            comment.picks = []
            errorMessage = nil
            commentPostError = nil
            commentErrors = [:]
        } else if !likesFromServer, let initialLikes {
            // 🔴 **開いた1枚でも、サーバーの数を得るまでは渡された数に合わせる。**
            // ホームで♥を押して 5→6 になっても、init は一覧の 5 で始まるので、
            // 開いた直後は 5 と出ていた
            likes = initialLikes
        }
        if photoId == self.photoId, let answeredAt,
           likeAnsweredAt.map({ answeredAt > $0 }) ?? true {
            likeAnsweredAt = answeredAt
        }
        // サーバーで確かめたハートは、それより新しい押した答えのときだけ控えで書き換える
        if LiveLikes.storedLikedWins(confirmedAt: likedConfirmedAt, answeredAt: answeredAt) {
            self.liked = liked
        }
    }

    /// 投稿者を読む。**写真の主が分かっているときだけ**
    func loadOwner(_ userId: String?, profiles: ProfileService) async {
        guard let userId, !userId.isEmpty, owner == nil else { return }
        owner = try? await profiles.publicProfile(userId: userId)
    }

    /// いいね数とコメントは未認証でも読める。**ログイン中は認証つきの口で読む**
    /// ——公開範囲を絞った写真は未認証の口が 404 になる（`SocialService` の注記）
    ///
    /// - Parameter gate: 画面をまたいだ送信中の印（`LikeCountStore`）。
    ///   🔴 **読み始めか読み終わりにその写真を送っていたら、ハートと数は書かない。**
    ///   ホームで♥を押した直後（答えの前）に開くと、押す前の読みが先に着いて
    ///   `likesFromServer` が立ち、あとで届いた答え（`show`）が数に入らず古いまま固まっていた。
    ///   書かなかった回は、答えが届いたときに画面が `show` で入れ直す。
    ///   2026-10-03 判断: 送信が失敗した回もこの読みは捨てる（押す前の数・ハートのまま。
    ///   控えが元に戻るので見た目は合う）。読み直しの往復を増やすより単純さを採った
    func load(gate likeGate: LikeCountStore) async {
        let id = photoId
        let sendingAtStart = likeGate.isSending(id)
        // **投稿・削除の最中はコメント欄を触らない**（`reloadComments` と同じ門）。
        // 開いた直後の `load` と投稿が重なると、`commentsPhotoId = nil` や
        // `commentsUnavailable` で欄が一瞬壊れ、削除中は古い頁でちらつく
        // **見るのはこの1枚の分だけ**で、もう中身が出ているときだけ避ける。まだ出ていない1枚は読む
        // ——送っている間に隣へ送って戻った1枚が、骨組みのまま終わらなかった（書いた・消した分は `applyComments` が重ねる）
        let commentsBusy = commentsPhotoId == id && (isPosting || deletingComments.values.contains(id))
        // **読みに行くと決めたら、待つ前に「中身が入っている」を外す**（取り消し・失敗で
        // 抜けた回に、読めていない1枚を読み済みと扱わない）——忙しい間は外さない
        if !commentsBusy { commentsPhotoId = nil }
        let accepted = acceptedLikes[id, default: 0]
        let readAt = Date()
        let likeStep = commentLikeStep
        async let snapshot = social.likeSnapshot(photoId: id, signedIn: isSignedIn)
        async let page = try? social.comments(photoId: id, signedIn: isSignedIn)
        let likeState = await snapshot
        let loadedCount = likeState.count
        let mine = likeState.liked
        let loaded = await page
        // 🔴 **取り消された回は何も書かない**（同じ画面の `loadNearby` などと同じ形）。
        // `try?` が取り消しを nil に変えるので、書くと「コメントを読み込めませんでした」が出て、
        // 未ログインならハートまで白に倒れていた（画面を離れた・鍵が替わった回）
        guard !Task.isCancelled else { return }
        // **読んでいる間に別の1枚へ送ったら捨てる**（前の1枚の数を今の1枚に出さない）
        guard id == photoId else { return }
        // 🔴 **押した答えから間もない読みは、数も印も書かない。** ホームで押して 6 に
        // なった直後に開くと、読み取りは押す前の 5（外したなら押す前の「いいね済み」）を
        // 返すことがあり、出ていた 6 を 5 に戻していた（`LiveLikes.readSupersedes`）
        let likeUntouched = !sendingAtStart && !likeGate.isSending(id)
            && accepted == acceptedLikes[id, default: 0]
            && LiveLikes.readSupersedes(readAt: readAt, answeredAt: likeAnsweredAt)
        if likeUntouched {
            likes = loadedCount ?? likes
            if loadedCount != nil { likesFromServer = true }
        }
        if !commentsBusy {
            if let loaded { applyComments(loaded, for: id, readFrom: likeStep) }
            commentsUnavailable = loaded == nil
        }
        // **引けなかった回に「押していない」と言わない。** 電波が悪いだけで
        // ハートが白に戻ると、押した人は「取り消された」と読む
        // （押し直しても数は増えない＝サーバーは冪等なので、実害は
        //  見え方だけ——だがその見え方がいちばん不安にさせる）
        guard likeUntouched else { return }
        if let mine {
            liked = mine
            likedConfirmedAt = readAt
        } else if !isSignedIn {
            liked = false
        }
    }

    /// コメントだけを読み直す（読み込めなかった回の「もう一度試す」）。
    ///
    /// **`load()` を使い回さない。** あちらはいいねの数と自分のいいねも引き直すので、
    /// いいねを送っている最中に押すと、古い答えが後から着いてハートが戻りうる
    ///
    /// **投稿している間は読み直さない**（逆も）。あとから着いた古いページが、
    /// 先頭に入れた自分のコメントを上書きして消す
    func reloadComments() async {
        guard !isReloadingComments, !isPosting else { return }
        let id = photoId
        reloadingComments.insert(id)
        defer { reloadingComments.remove(id) }
        let likeStep = commentLikeStep
        let page = try? await social.comments(photoId: id, signedIn: isSignedIn)
        // 読んでいる間に別の1枚へ送ったら捨てる（前の1枚のコメントを今の1枚に出さない）
        guard id == photoId else { return }
        if let page { applyComments(page, for: id, readFrom: likeStep) }
        commentsUnavailable = page == nil
    }

    /// 読めたコメントのページを移す。**この画面で書いた・消したコメントを重ねる**
    /// （`load()` と `reloadComments()` で同じ——片方だけだと、読み直しで
    /// 書いたばかりのコメントが消えたり、消したコメントが戻ったりする）
    ///
    /// - Parameter readFrom: 読み始めたときの `commentLikeStep`。**それより後に押したいいねは手元の値を残す**
    ///   （2026-12-25。押す前の答えが後から届き、付けたハートが白に戻っていた）
    private func applyComments(_ loaded: SocialService.CommentPage, for id: String, readFrom likeStep: Int) {
        // **一覧に載った投稿は、以後サーバーを信じる**（持ち主が消した・
        // 別の端末で消したコメントを、手元の控えから復活させない）
        let seen = Set(loaded.items.map(\.id))
        postedComments[id]?.removeAll { seen.contains($0.id) }
        let merged = CommentMerge.merge(loaded: loaded.items, count: loaded.count,
                                        posted: postedComments[id] ?? [], deleted: deletedCommentIds)
        comments = CommentLikeMark.merge(merged.items, marks: commentLikeMarks, readFrom: likeStep,
                                         sending: likingCommentIds)
        commentCount = merged.count
        commentsPhotoId = id
        // 読み直したら無くなっていたコメントの知らせは残さない
        commentErrors = commentErrors.filter { error in comments.contains { $0.id == error.key } }
        if let target = replyingTo, !comments.contains(where: { $0.id == target.id }) { replyingTo = nil }
        restoreReplyTarget()
    }

    /// 書きかけの返信の相手を戻す（2026-12-21）。相手のコメントが消えた・退会した人なら付けず、覚えも消す。
    /// ログインしているか分かる前は待つ
    private func restoreReplyTarget() {
        guard let id = waitingReplyId, userId != nil else { return }
        waitingReplyId = nil
        let target = comments.first { $0.id == id }
        guard let target, CommentThreads.canReply(to: target, viewerId: userId, acceptsComments: true) else {
            TypingDrafts.rememberReply(nil, on: draftPlace(photoId))
            return
        }
        replyingTo = target
    }

    /// **数は自分で足さない。** サーバーが押したあとの数を返すので、
    /// それを使う（二重に押した回や既に押していた回でずれる）。
    ///
    /// - Returns: サーバーの答え（**押した1枚の id 付き**）。届かなかった回は nil。
    ///   答えた回だけ呼び出し側は端末の控えを合わせる——送っている間に束の隣へ
    ///   送っても、押した1枚の控えには書く（書かないとサーバーには入ったのに
    ///   ホームも「いいねした写真」も白いままになる）
    struct LikeAnswer: Equatable {
        let photoId: String
        let liked: Bool
        let likes: Int?
    }

    /// - Parameter gate: 画面をまたいだ送信中の印（`LikeCountStore.beginSending`）。
    ///   **ホームや大きく見る画面で同じ写真を送っている間は送らない。**
    ///   印は写真ごと——前の1枚を送っている間も、束の隣の1枚は押せる
    @discardableResult
    /// - Parameter shownId: 画面に**いま出ている**1枚の id。渡したら、この画面の
    ///   1枚（`photoId`）と違う回は**何も送らない**（2026-10-03）。束を払うと画面の
    ///   1枚はすぐ替わるが、`show(photoId:)` が走るのは `.task(id:)` が組み直された
    ///   後——その間（1フレームほど）に下のハートを押すと、**見えていない前の1枚に**
    ///   いいね（や取り消し）が飛んでいた
    func toggleLike(gate likeGate: LikeCountStore, shownId: String? = nil) async -> LikeAnswer? {
        // **どの guard より先に消す。** 未ログインで押した回に前の答えが残ると、
        // 呼び出し側がそれを「いま」の答えとしてホームへ渡し直す
        lastLikeAnswer = nil
        // 画面の1枚とこの画面の1枚が食い違う間は、送らず・知らせも出さない
        // （押した写真に何も起きないだけ。次の描き直しで揃う）
        if let shownId, shownId != photoId { return nil }
        guard isSignedIn else {
            errorMessage = L("いいねするにはログインしてください", "Sign in to like photos")
            return nil
        }
        let id = photoId
        // 同じ写真を送っている間は（この画面の二度押しでも、別の画面からでも）、
        // 押しても何もしない（知らせも消さない）
        guard likeGate.beginSending(id) else { return nil }
        defer { likeGate.endSending(id) }
        // 前の操作の失敗を残さない（送っている間の二度押しでは消さない）
        errorMessage = nil
        let wasLiked = liked
        do {
            let result = wasLiked
                ? try await social.unlike(photoId: id)
                : try await social.like(photoId: id)
            let answer = LikeAnswer(photoId: id, liked: result.liked, likes: result.likes)
            acceptedLikes[id, default: 0] += 1
            // 送っている間に別の1枚へ送ったら、答えは前の1枚のもの——今の1枚の
            // 画面には書かない（控えへは呼び出し側が押した1枚に書く）
            guard id == photoId else { return answer }
            liked = result.liked
            likedConfirmedAt = Date()
            if let likes = result.likes {
                self.likes = likes
                lastLikeAnswer = likes
                likesFromServer = true
            }
            likeAnsweredAt = Date()
            return answer
        } catch {
            // 前の1枚の失敗を、送った先の1枚の画面に出さない
            if id == photoId {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? L("うまくいきませんでした", "That didn't work")
            }
            return nil
        }
    }

    /// 削除を送っている写真（2026-10-21）。**二度押しで2回送らない**——2回目は「見つかりません」で
    /// 失敗の文を出し、消せた1枚の画面に「削除できませんでした」が残っていた。写真ごとに持つ（隣へ送っても守る）
    @Published private(set) var deletingPhotoIds: Set<String> = []

    enum DeleteOutcome {
        /// 同じ写真を消している最中なので送らなかった
        case refused
        case deleted
        case failed(Error)
    }

    /// 自分の写真を消す（送るのは `photos.delete`）。**同じ写真を送っている間は送らずに断る**
    /// `withStory`: ストーリーから作った写真の「一緒に消す（true）・写真だけ（false）」（2026-11-11）
    func deletePhoto(_ id: String, photos: PhotoService, withStory: Bool? = nil) async -> DeleteOutcome {
        guard !deletingPhotoIds.contains(id) else { return .refused }
        deletingPhotoIds.insert(id)
        defer { deletingPhotoIds.remove(id) }
        do {
            try await photos.delete(photoId: id, withStory: withStory)
            return .deleted
        } catch {
            return .failed(error)
        }
    }

    /// まとめて出した投稿の写真を順に消す（`PostBatch.run`・2026-12-21）。**どれか1枚でも消している最中なら
    /// 送らずに断る**（nil）。途中で失敗したら、残りを `left` に入れて返す
    func deletePhotos(_ ids: [String], photos: PhotoService) async -> PostBatch.Outcome? {
        guard deletingPhotoIds.isDisjoint(with: ids) else { return nil }
        deletingPhotoIds.formUnion(ids)
        defer { deletingPhotoIds.subtract(ids) }
        return await PostBatch.run(ids) { id in try await photos.delete(photoId: id) }
    }

    // MARK: - コメントで人を呼ぶ（札 #901）

    /// 欄で打ちかけの `@…` に合う候補
    func mentionCandidates(query: String) -> [CommentMentions.Candidate] {
        CommentMentions.candidates(query: query, comments: comments, owner: owner,
                                   following: comment.following, me: userId, picked: comment.picks)
    }

    /// 候補を選んだ: 本文の `@…` を `@名前 ` にし、呼ぶ人に足す
    func pickMention(_ candidate: CommentMentions.Candidate) {
        comment.text = CommentMentions.insert(candidate.name, into: comment.text)
        comment.picks = CommentMentions.kept(comment.picks + [CommentMentions.Pick(uid: candidate.uid, name: candidate.name)],
                                             in: comment.text)
    }

    /// フォロー中の人を候補のために読む。**初めて `@` を打ったときの1回だけ**（取れなかったら次の `@` で読み直す）
    func loadMentionFollowing() async {
        guard let me = userId, !comment.followingLoaded else { return }
        comment.followingLoaded = true
        do {
            let users = try await social.following(userId: me).users
            guard me == userId else { return }
            comment.following = users
        } catch {
            if me == userId { comment.followingLoaded = false }
        }
    }

    /// 送れたか分からないコメント（返事だけが届かなかったかもしれない回）
    private struct UnconfirmedComment {
        let photoId: String
        let text: String
        let replyTo: String?
        /// 送る前に、もう知っていたコメント（同じ文を前にも書いていた回と取り違えない）
        let known: Set<String>
        let sentAt: Date

        /// 端末とサーバーの時計のずれの見込み
        private static let clockSlack: TimeInterval = 5 * 60

        /// 読み直した一覧にある、この1件
        func arrived(in comments: [PhotoComment], by me: String?) -> PhotoComment? {
            comments.first { comment in
                comment.uid == me && comment.text == text && comment.replyTo?.id == replyTo && !known.contains(comment.id)
                    && (comment.t.flatMap(ServerDate.parse).map { $0 > sentAt.addingTimeInterval(-Self.clockSlack) } ?? true)
            }
        }
    }
    /// **同じ文を送り直す前に、もう届いていないかを確かめる**（2026-12-28。サーバーは送り直しを見分けないので、返事だけが
    /// 落ちた回に押し直すと、同じコメントが2件付き、持ち主へ知らせも2回届いていた）
    private var unconfirmed: UnconfirmedComment?

    func postComment() async { _ = await submitComment() }

    /// 欄の文を送る。**送れたら、サーバーが返したコメント**（送らなかった・送れなかった回は nil）
    func submitComment() async -> PhotoComment? {
        // 二度押しで同じ文を2件送らない（ボタンが押せなくなるのは描き直しの後）。
        // 先頭で断る——下で知らせを消す前に（二度目の押下で別の失敗の知らせを消さない）
        guard !isPosting else { return nil }
        let text = draftComment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        errorMessage = nil
        commentPostError = nil
        guard isSignedIn else {
            errorMessage = L("コメントするにはログインしてください", "Sign in to comment")
            return nil
        }
        // 読み直しの答えで、入れた自分のコメントが上書きされない（`reloadComments`）
        guard !isReloadingComments else { return nil }
        let id = photoId
        postingComments.insert(id)
        defer { postingComments.remove(id) }
        // **押した時点の相手**を掴む（送っている間に「返信」を押し替えても、送った文の相手は変えない）
        // コメントを読み終える前に送ったら、覚えていた相手へ（もう無ければサーバーがふつうのコメントにする・`comments.ts`）
        let target = replyingTo?.id ?? waitingReplyId
        // 呼んだ人も押した時点で掴む（本文から消した人は呼ばない）
        let picks = CommentMentions.restored(self.comment.picks, in: text, comments: comments, owner: owner,
                                             following: self.comment.following, me: userId)
        let resent = unconfirmed.flatMap { $0.photoId == id && $0.text == text && $0.replyTo == target ? $0 : nil }
        let sending = resent ?? UnconfirmedComment(photoId: id, text: text, replyTo: target,
                                                   known: Set((comments + (postedComments[id] ?? [])).map(\.id)), sentAt: now())
        do {
            let comment: PhotoComment
            // 確かめられなかった回（まだ電波が悪い）は送らない。2件付くよりも、もう一度押してもらう
            if resent != nil,
               let arrived = sending.arrived(in: try await social.comments(photoId: id, signedIn: true).items, by: userId) {
                comment = arrived
                if let target { SettledComments.add([target], for: arrived.uid) }
            } else {
                comment = try await social.postComment(photoId: id, text: text, replyTo: target,
                                                       mentions: picks.map(\.uid))
            }
            unconfirmed = nil
            // 送った先の1枚に控える（隣へ送った後に届いても、戻ったときに出す）
            postedComments[id, default: []].append(comment)
            // 送れた文は忘れる（隣へ送った後でも、戻ったときに送った文を欄に戻さない）
            TypingDrafts.sent(text, on: draftPlace(id))
            // 消したときの 404 の読み方を分けるため、投稿した時刻を控える（`deleteComment`）
            postedAt[comment.id] = now()
            guard id == photoId else { return comment }
            // **送っている間に読み直した一覧に、もう載っていることがある。**
            // そのときは足さない（同じコメントが2つ・数が1つ多く出ていた）
            if !comments.contains(where: { $0.id == comment.id }) {
                comments.insert(comment, at: 0)
                // **総数が分からない回は分からないまま。** 取れていない数に
                // +1 しても本当の数にならない（一覧には載るので、数だけ無い）
                commentCount = commentCount.map { $0 + 1 }
            }
            // **送った文のときだけ空にする。** 送っている間も欄は打てるので、
            // 続きを書いていたら丸ごと消えていた
            if draftComment.trimmingCharacters(in: .whitespacesAndNewlines) == text {
                draftComment = ""
                self.comment.picks = []
            }
            // 送った相手への返信中だけ外す（送っている間に別の人へ押し替えていたら残す）
            if replyingTo?.id == target { replyingTo = nil }
            if waitingReplyId == target { waitingReplyId = nil }
            return comment
        } catch {
            unconfirmed = NameFieldRetry.mayHaveSucceeded(error) ? sending : nil
            // **送った先の1枚でも失敗は出す。** 送れなかった文は欄と `TypingDrafts` に残る（送れたときだけ忘れる・
            // 隣へ送っていても、戻ったら `show` が欄に戻す）が、黙ると「入った」と思われる。
            // **隣へ送った後の失敗は、その1枚の欄に出さない**（いま見ている1枚の欄の上に出ると、
            // そこに書いた文が送れなかったと読まれる）——そのときだけ操作の段の知らせに出す
            let message = (error as? LocalizedError)?.errorDescription ?? L("コメントできませんでした", "Couldn't post the comment")
            if id == photoId {
                commentPostError = message
            } else {
                errorMessage = message
            }
            return nil
        }
    }

    /// この画面で投稿したコメントと、その時刻。**消したときの 404 の読み方を分ける**（`deleteComment`）
    private var postedAt: [String: Date] = [:]
    /// 投稿の直後とみなす長さ。サーバーの結果整合の読みが追いつくのは普通1秒以内なので、
    /// これを過ぎた 404 は「まだ見えない」ではなく「もう無い」（持ち主が先に消した など）
    static let justPostedWindow: TimeInterval = 10
    /// 時刻の出どころ（テストで差し替える）
    var now: () -> Date = Date.init

    /// 投稿の直後で、404 が「まだ見えない」だけかもしれないか
    private func isJustPosted(_ id: String) -> Bool {
        guard let at = postedAt[id] else { return false }
        return now().timeIntervalSince(at) < Self.justPostedWindow
    }

    /// コメントのいいねを付ける、外す（2026-12-13・札 #895）。
    ///
    /// **先に画面を変え、答えで合わせる。** 押してから何も起きない時間を作らない。
    /// 数はサーバーの答えを使う（二重に押した回、別の端末で押した回でずれないように）。
    /// 失敗したら押す前に戻し、そのコメントの下に知らせる（`commentErrors`）。知らせはサーバーが送らない
    func toggleCommentLike(_ comment: PhotoComment) async {
        guard isSignedIn else { return }
        guard !likingCommentIds.contains(comment.id) else { return }
        guard let index = comments.firstIndex(where: { $0.id == comment.id }) else { return }
        let before = comments[index]
        let liked = !before.likedByMe
        likingCommentIds.insert(comment.id)
        defer { likingCommentIds.remove(comment.id) }
        errorMessage = nil
        commentErrors = [:]
        let id = photoId
        setCommentLike(comment.id, liked: liked, count: before.likeCount + (liked ? 1 : -1))
        do {
            let answer = try await social.setCommentLike(photoId: id, commentId: comment.id, liked: liked)
            setCommentLike(comment.id, liked: answer.liked, count: answer.likeCount)
        } catch {
            setCommentLike(comment.id, liked: before.likedByMe, count: before.likeCount)
            guard id == photoId else { return }
            if SocialService.isNotFound(error) {
                commentErrors[comment.id] = L("このコメントはもうありません", "This comment is no longer available.")
            } else {
                commentErrors[comment.id] = (error as? LocalizedError)?.errorDescription
                    ?? L("いいねできませんでした", "Couldn't like the comment")
            }
        }
    }

    /// いいねの印と数を書く。**読み直しに重ねるため控えにも書く**。一覧に無ければ（隣へ送った）控えるだけ
    private func setCommentLike(_ commentId: String, liked: Bool, count: Int) {
        commentLikeStep += 1
        let mark = CommentLikeMark(step: commentLikeStep, liked: liked, count: max(0, count))
        commentLikeMarks[commentId] = mark
        guard let index = comments.firstIndex(where: { $0.id == commentId }) else { return }
        comments[index] = mark.applied(to: comments[index])
    }

    /// 消えたコメントを一覧から外す。その下の知らせと、その人への「返信中」も残さない
    private func dropComment(_ id: String) {
        comments.removeAll { $0.id == id }
        commentCount = commentCount.map { max(0, $0 - 1) }
        commentErrors[id] = nil
        if replyingTo?.id == id { replyingTo = nil }
    }

    /// ブロックした人への「返信中」を外す（2026-12-25。ブロックしたあとも「〇〇さんに返信中」が残っていた）
    func stopReplying(toBlocked blocked: Set<String>) {
        if let target = replyingTo, blocked.contains(target.uid) { replyingTo = nil }
    }

    /// コメントを消す。
    ///
    /// **404（もう無い）は消せたのと同じ**——別の端末や写真の持ち主が先に消した回。
    /// 失敗と読むと、もう無いコメントが残り、押すたびにエラーになる。
    /// ただし**この画面で投稿したばかり（`justPostedWindow` 以内）のコメントは除く**: サーバーの最初の読みは
    /// 結果整合なので、投稿の直後は「まだ見えない」だけで 404 が返る（サーバーには残る）。
    /// そこで外すと、他の人には見えたまま自分の画面からだけ消える
    func deleteComment(_ comment: PhotoComment) async {
        // 読み直している間は消さない（あとから着いた古いページで、消したコメントが戻る）。
        // 画面も削除を押せなくしている
        guard !isReloadingComments else { return }
        guard !isDeletingComment(comment.id) else { return }
        // **送った先の1枚を控える。** 束を送っている間に消し終わると、
        // 次の1枚のコメントから同じ ID を探して消していた
        let id = photoId
        deletingComments[comment.id] = id
        defer { deletingComments[comment.id] = nil }
        errorMessage = nil
        commentErrors = [:]
        do {
            try await social.deleteComment(photoId: id, commentId: comment.id)
            // 消えたことは束を送った後でも覚えておく（戻ってきたときに出さない）
            deletedCommentIds.insert(comment.id)
            if id == photoId { dropComment(comment.id) }
        } catch where SocialService.isNotFound(error) && !isJustPosted(comment.id) {
            // もう無い: 消せたのと同じ（束を送った後でも、戻ったときに出さない）
            deletedCommentIds.insert(comment.id)
            if id == photoId { dropComment(comment.id) }
        } catch where SocialService.isNotFound(error) {
            guard id == photoId else { return }
            // 投稿の直後でサーバーにまだ見えていない（「見つかりません」と言わない）
            commentErrors[comment.id] = L("まだ反映されていないため削除できませんでした。少し待ってからもう一度お試しください",
                                          "Couldn't delete it yet. Please wait a moment and try again.")
        } catch {
            guard id == photoId else { return }
            commentErrors[comment.id] = (error as? LocalizedError)?.errorDescription ?? L("削除できませんでした", "Couldn't delete")
        }
    }
}

/// この画面で押したコメントのいいね1件（手元の値と、書いた順番）
struct CommentLikeMark: Equatable {
    let step: Int
    let liked: Bool
    let count: Int

    func applied(to comment: PhotoComment) -> PhotoComment {
        var next = comment
        next.likedByMe = liked
        next.likeCount = count
        return next
    }

    /// 読めた一覧に重ねる。**読み始め（`readFrom`）より後に書いた分と、送っている最中の分だけ**手元の値を残し、
    /// それより前の分はサーバーの答えを採る（別の端末で押した・ほかの人が押した数を古い控えで隠さない）
    static func merge(_ loaded: [PhotoComment], marks: [String: CommentLikeMark], readFrom step: Int,
                      sending: Set<String>) -> [PhotoComment] {
        guard !marks.isEmpty else { return loaded }
        return loaded.map { comment in
            guard let mark = marks[comment.id], mark.step > step || sending.contains(comment.id) else { return comment }
            return mark.applied(to: comment)
        }
    }
}

/// 打ちかけのコメント（写真詳細の入力欄だけが見る・`PhotoDetailViewModel.draftComment`）
@MainActor
final class CommentDraft: ObservableObject {
    @Published var text = "" {
        didSet { if text != oldValue { onEdit?(text) } }
    }
    var onEdit: ((String) -> Void)?
    /// 候補から選んで呼んだ人（札 #901）。送るときは本文に `@名前` が残っている人だけ（`CommentMentions.kept`）
    @Published var picks: [CommentMentions.Pick] = []
    /// 候補に出すフォロー中の人。**初めて `@` を打ったときに読む**（写真を開くたびには読まない）
    @Published var following: [FollowUser] = []
    var followingLoaded = false
}
