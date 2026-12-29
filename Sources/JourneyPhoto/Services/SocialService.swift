import Foundation

/// いいね・コメント・フォロー。api-user の対応する口をそのまま包む。
struct SocialService {

    private let api: APIClient
    /// フォローした・外したあとに呼ぶ（「フォロワーのみ」の写真の控えを古くする・`AppEnvironment`）。
    /// 押せる所ごとに呼ばず、ここで1回にする（2026-12-28。人のページのほかの5か所で呼び忘れていた）
    private let followChanged: @Sendable () async -> Void

    init(api: APIClient, followChanged: @escaping @Sendable () async -> Void = {}) {
        self.api = api
        self.followChanged = followChanged
    }

    /// パスに入れる ID。**英数字・`-`・`_` 以外は要求を出さずに失敗にする**（`PathID`）
    private func encoded(_ value: String) throws -> String {
        try PathID.segment(value)
    }

    // MARK: - いいね

    struct LikeCount: Decodable { let likes: Int }
    /// `GET /user/likes/{id}` の答え。**`count` は見せてよい相手のときだけ来る**（S-1）。
    /// 来ないのは「数を出さない」で、0 ではない（古いサーバーもここが無い）
    struct MyLike: Decodable { let liked: Bool; let count: Int? }
    /// 押した直後の状態。**件数も一緒に返る**ので、こちらで足し算しない
    /// （二重に押した回や、既に押していた回で数がずれる）。
    struct LikeResult: Decodable { let liked: Bool; let likes: Int? }

    /// いいね数（未認証で読める）。**公開範囲を絞った写真は 404**（閲覧者が分からない）
    func likeCount(photoId: String) async throws -> Int {
        try await api.anonymous(.get, "/photos/\(encoded(photoId))/like", as: LikeCount.self).likes
    }

    /// 写真を開いたときに読む、いいねの印と数。**取れなかったものは nil**（0 や「押していない」にしない）
    struct LikeSnapshot: Equatable {
        let liked: Bool?
        let count: Int?
    }

    /// 開いた写真のいいね。
    ///
    /// - ログイン中は**数を自分の印の口（`GET /user/likes/{id}`）の `count` から取る。**
    ///   絞った写真（`audience` あり）では未認証の数の口が 404 になり、本人・フォロワーにも
    ///   数が更新されなかった（photo-gallery #269）。`count` は見せてよい相手にだけ付く
    /// - `count` が無ければ**公開・限定に関係なく**未認証の口の数を使う。古いサーバーは
    ///   `count` を付けないが、限定写真の数も未認証の口で返す——アプリがサーバーより先に
    ///   出ても数が消えない。新しいサーバーの限定写真は 404 → nil（数を出さない）で害は無い
    /// - **2本は同時に投げる**（順番に2往復しない）。`count` が来たら未認証の答えは待たずに
    ///   捨てる（抜けると `async let` が取り消す）。未認証の失敗は無視
    /// - 未ログインは今までどおり未認証の口だけ
    func likeSnapshot(photoId: String, signedIn: Bool) async -> LikeSnapshot {
        guard signedIn else {
            return LikeSnapshot(liked: nil, count: try? await likeCount(photoId: photoId))
        }
        async let publicCount = try? likeCount(photoId: photoId)
        let mine = try? await myLikeAnswer(photoId: photoId)
        if let count = mine?.count {
            return LikeSnapshot(liked: mine?.liked, count: count)
        }
        return LikeSnapshot(liked: mine?.liked, count: await publicCount)
    }

    struct MyLikes: Decodable { let photoIds: [String] }

    /// **自分がいいねした写真の ID**（新しい順・要ログイン）。
    ///
    /// これが無かった頃、「お気に入り」は**この端末に覚えたぶんしか**
    /// 出せなかった——別の端末で押したいいねは0件に見えるのに、同じ写真の
    /// 詳細は「いいね済み」と出る（Web が実際に踏んだ食い違い）。
    ///
    /// **返るのは ID だけ。** 中身は手元の一覧から引く（サーバーで写真を
    /// 引くと、1000件のいいねで 1000回の取得になる）。
    func myLikedPhotoIds() async throws -> [String] {
        try await api.authorized(.get, "/user/likes", as: MyLikes.self).photoIds
    }

    // MARK: - 親しい友達（写真とストーリーを見せる相手）

    struct CloseFriends: Decodable { let userIds: [String] }
    struct CloseFriendResult: Decodable { let userId: String; let closeFriend: Bool }

    /// 自分が選んだ「親しい友達」。**他人の一覧は引けない**
    /// （誰が入っているかは本人だけのもの）。
    func closeFriendIds() async throws -> [String] {
        try await api.authorized(.get, "/user/close-friends", as: CloseFriends.self).userIds
    }

    /// 入れる / 外す。**返ってきた状態を使う**（自分で反転しない）。
    ///
    /// **道は文字列のまま書き下す。** 口の突き合わせ
    /// （`Tools/check-api-parity.py`）はソースの見た目で数えるので、
    /// メソッドを三項演算子で選んだり、道を変数に入れたりすると
    /// **どちらも「使っていない」**に見えて、サーバーに在るのに誰も
    /// 叩いていない口として報告される。
    ///
    /// ⚠️ **コメントに呼び出しの形を書かない。** 検査はコメントも本文も
    /// 区別しないので、例として書くと**在りもしない口を叩いている**ことに
    /// なる（これを書いた最初の版で実際にそうなった）
    func setCloseFriend(userId: String, wanted: Bool) async throws -> Bool {
        let id = try encoded(userId)
        if wanted {
            return try await api.authorized(.put, "/user/close-friends/\(id)",
                                            as: CloseFriendResult.self).closeFriend
        }
        return try await api.authorized(.delete, "/user/close-friends/\(id)",
                                        as: CloseFriendResult.self).closeFriend
    }

    /// 自分が押しているか（要ログイン）。
    func myLike(photoId: String) async throws -> Bool {
        try await myLikeAnswer(photoId: photoId).liked
    }

    private func myLikeAnswer(photoId: String) async throws -> MyLike {
        try await api.authorized(.get, "/user/likes/\(encoded(photoId))", as: MyLike.self)
    }

    /// いいねする。
    ///
    /// **404 は「付かなかった」とは限らない**（`likes.ts`）。見えなくなった写真でも、
    /// 前から付いていた回は `{error, liked: true}` の 404 が返る。付かなかったと読んで
    /// 画面を戻すと、サーバーには付いたまま**画面から外せなくなる**。`APIError` は本文を
    /// 持ち歩かないので、404 のときは自分の印（`GET /user/likes/{id}`・公開状態を見ない）を
    /// 聞き直して、付いていれば「付いている・数は無し」として返す
    func like(photoId: String) async throws -> LikeResult {
        // ⚠️ catch の中で await しない（Xcode 26.3 のコンパイラが落ちる）
        let outcome: Result<LikeResult, Error>
        do {
            outcome = .success(try await api.authorized(.post, "/photos/\(encoded(photoId))/like", as: LikeResult.self))
        } catch {
            outcome = .failure(error)
        }
        switch outcome {
        case .success(let result):
            return result
        case .failure(let error):
            guard Self.isNotFound(error), (try? await myLike(photoId: photoId)) == true else { throw error }
            return LikeResult(liked: true, likes: nil)
        }
    }

    /// いいねを外す。
    ///
    /// **404 は「外れた」。** `likes.ts` の DELETE が 404 を返すのは、写真が見えなく
    /// なっていて数を出せない回だけで、どの経路も印は消えている（消せなかった回は 500）。
    /// 失敗と読むと画面は「付いたまま」に戻り、押し直しても同じ 404 で**永久に外せない**
    func unlike(photoId: String) async throws -> LikeResult {
        do {
            return try await api.authorized(.delete, "/photos/\(encoded(photoId))/like", as: LikeResult.self)
        } catch where Self.isNotFound(error) {
            return LikeResult(liked: false, likes: nil)
        }
    }

    /// サーバーが 404 を返したか
    static func isNotFound(_ error: Error) -> Bool {
        if case .server(404, _)? = error as? APIError { return true }
        return false
    }

    // MARK: - コメント

    struct CommentPage: Decodable {
        let items: [PhotoComment]
        let count: Int
    }
    private struct PostedComment: Decodable { let comment: PhotoComment }

    /// コメント一覧（新しい順）。
    ///
    /// **ログイン中は認証つきの口（`GET /user/comments/{id}`）で読む。** 公開範囲を絞った
    /// 写真は未認証の口では閲覧者が分からず 404 になり、本人・フォロワーにも
    /// 「読み込めませんでした」と出ていた（photo-gallery #269）。答えの形は同じ。
    ///
    /// **戻るのは「道が無い」404 のときだけ**（`APIError.isMissingRoute`・アプリが API より
    /// 先に出た回）。サーバーが断った 404 で未認証の口に戻っても同じ 404 で、往復が増えるだけ。
    /// 未ログインは今までどおり未認証の口
    func comments(photoId: String, signedIn: Bool) async throws -> CommentPage {
        let id = try encoded(photoId)
        guard signedIn else { return try await publicComments(id) }
        // ⚠️ catch の中で await しない（Xcode 26.3 のコンパイラが落ちる）
        let outcome: Result<CommentPage, Error>
        do {
            outcome = .success(try await api.authorized(.get, "/user/comments/\(id)", as: CommentPage.self))
        } catch {
            outcome = .failure(error)
        }
        switch outcome {
        case .success(let page):
            return page
        case .failure(let error):
            guard (error as? APIError)?.isMissingRoute == true else { throw error }
            return try await publicComments(id)
        }
    }

    /// 未認証の口。`id` は `encoded` を通したもの
    private func publicComments(_ id: String) async throws -> CommentPage {
        try await api.anonymous(.get, "/photos/\(id)/comments", as: CommentPage.self)
    }

    /// - Parameter replyTo: 返信するコメントの id（札 #541 の ②）。無ければふつうのコメント。
    ///   相手への知らせはサーバーが決める（自分自身・ブロックのある相手・退会した人には送らない・`comments.ts`）
    /// - Parameter mentions: 呼んだ人の id（札 #901・最大5人）。呼べない人はサーバーが黙って落とす
    func postComment(photoId: String, text: String, replyTo: String? = nil, mentions: [String] = []) async throws -> PhotoComment {
        struct Body: Encodable {
            let text: String
            /// 返信のときだけ送る（無い＝ふつうのコメント・古いサーバーは読まない）
            let replyTo: String?
            /// 呼んだ人がいるときだけ送る（空なら欄ごと送らない）
            let mentions: [String]?
        }
        let ids = Array(mentions.filter(PathID.isSafe).prefix(CommentMentions.max))
        let posted = try await api.authorized(
            .post, "/photos/\(encoded(photoId))/comments",
            body: Body(text: text, replyTo: replyTo.flatMap { PathID.isSafe($0) ? $0 : nil },
                       mentions: ids.isEmpty ? nil : ids),
            as: PostedComment.self
        ).comment
        // 返事が来る理由ができた: 通知の説明の合図（初めての1回だけ出る・`PushPrimerStore`・2026-11-15 札 #618）
        PushPrimerStore.reachedOut()
        // 返したコメントは、お知らせの「コメントに続けて返す」でもう数えない（どの画面から返しても・2026-12-22）
        if let target = posted.replyTo { SettledComments.add([target.id], for: posted.uid) }
        return posted
    }

    /// コメントを消す。
    ///
    /// **404 はここでは成功にしない。** `comments.ts` の削除は最初の読みが結果整合なので、
    /// 投稿した直後に消すと「まだ見えない」だけで 404 が返る（サーバーには残る）。
    /// どちらの 404 かは呼ぶ側（`PhotoDetailViewModel.deleteComment`）が決める
    func deleteComment(photoId: String, commentId: String) async throws {
        try await api.authorizedVoid(
            .delete, "/photos/\(encoded(photoId))/comments/\(encoded(commentId))"
        )
    }

    struct CommentLikeResult: Decodable, Equatable {
        let liked: Bool
        let likeCount: Int
    }

    /// コメントにいいねを付ける（`liked: true`）か外す。何度押しても同じ結果（2026-12-13・札 #895）。
    /// 知らせは送らない（サーバーが決める）
    func setCommentLike(photoId: String, commentId: String, liked: Bool) async throws -> CommentLikeResult {
        try await api.authorized(
            liked ? .post : .delete,
            "/user/comments/\(encoded(photoId))/\(encoded(commentId))/like",
            as: CommentLikeResult.self
        )
    }

    // MARK: - フォロー

    struct FollowStats: Decodable {
        let followers: Int
        let following: Int
    }
    struct FollowResult: Decodable {
        let following: Bool
        let followers: Int
    }
    struct FollowList: Decodable {
        let users: [FollowUser]
        /// 数え札（`followstats#`）の値。**一覧の長さとは一致しない**
        /// ——50人で切ったぶん・一覧が追いついていないぶん・ブロックで
        /// 落としたぶんがあるため（`api-user/src/follow.ts` の注記）。
        let total: Int
        /// 一覧に入っている人数（サーバーがブロックの関係を落としたあと）。古いサーバー・フォロー一覧の画面は読まない。
        /// いいねした人（`photoLikers`）では、`total − listed` が名前の出ない前のいいね（`PhotoLikers.earlier`）
        var listed: Int?
    }

    /// 誰でも読める（フォロワー数・フォロー数）。
    func followStats(userId: String) async throws -> FollowStats {
        try await api.anonymous(.get, "/users/\(encoded(userId))/follow", as: FollowStats.self)
    }

    func follow(userId: String) async throws -> FollowResult {
        let result = try await api.authorized(.post, "/users/\(encoded(userId))/follow", as: FollowResult.self)
        await followChanged()
        // フォローの返し・相手の反応が来る理由ができた（通知の説明の合図・2026-11-15 札 #618）
        if result.following { PushPrimerStore.reachedOut() }
        return result
    }

    func unfollow(userId: String) async throws -> FollowResult {
        let result = try await api.authorized(.delete, "/users/\(encoded(userId))/follow", as: FollowResult.self)
        await followChanged()
        return result
    }

    /// 自分がフォローしている人の ID だけ。ボタンの初期状態に使う。
    func myFollowingIds() async throws -> [String] {
        struct Response: Decodable { let userIds: [String] }
        return try await api.authorized(.get, "/user/following", as: Response.self).userIds
    }

    func following(userId: String) async throws -> FollowList {
        try await api.authorized(.get, "/users/\(encoded(userId))/following", as: FollowList.self)
    }

    func followers(userId: String) async throws -> FollowList {
        try await api.authorized(.get, "/users/\(encoded(userId))/followers", as: FollowList.self)
    }

    /// 自分の写真にいいねした人（新しい順・50人ずつ・持ち主だけ・2026-12-19 案5・`api-user/src/likers.ts`）。
    /// 他人の写真・無い写真は 404
    func photoLikers(photoId: String, offset: Int = 0) async throws -> FollowList {
        try await api.authorized(.get, "/user/photos/\(encoded(photoId))/likers",
                                 query: offset > 0 ? ["offset": "\(offset)"] : [:], as: FollowList.self)
    }
}

/// 1件のコメント。`api-user/src/comments.ts` の `Comment`。
///
/// **`deleted` が立っていたら、その人のプロフィールへの導線を出さない。**
/// 退会した人の名前はサーバー側で伏せ字に差し替わるが、`uid` はそのまま
/// 返る（`/users/<sub>` は公開ルートなので sub は秘密ではない）。
struct PhotoComment: Decodable, Identifiable, Equatable {
    let id: String
    let uid: String
    let name: String
    let text: String
    /// 投稿時刻（ISO8601）
    let t: String?
    let deleted: Bool?
    /// **返信の相手**（2026-11-11・札 #541 の ②）。返信のときだけ在る。`name` は返信した時点の相手の名前の写しで、
    /// 相手が退会していればサーバーが伏せて `deleted` を立てる（`comments.ts`）。形が崩れていても1件ごと落とさない
    var replyTo: ReplyTo? = nil
    /// コメントへのいいね（2026-12-13・札 #895・`commentLikes.ts`）。古いサーバーは送らない（0 と false）。
    /// 誰が押したかは受け取らない。数と、自分が押したかと、写真を投稿した人が押したかだけ
    var likeCount = 0
    var likedByMe = false
    var likedByOwner = false
    /// **コメントで呼んだ人**（2026-12-14・札 #901）。`name` は呼んだ時点の名前の写しで、退会した人は
    /// サーバーが伏せて `deleted` を立てる。古いサーバーは送らない（空）。壊れた1人は落とす
    var mentions: [Mention] = []

    struct Mention: Decodable, Equatable {
        let uid: String
        let name: String
        let deleted: Bool?
    }

    struct ReplyTo: Decodable, Equatable {
        let id: String
        let uid: String
        let name: String
        let deleted: Bool?
    }

    var isFromDeletedUser: Bool { deleted == true }

    private enum CodingKeys: String, CodingKey { case id, uid, name, text, t, deleted, replyTo, likeCount, likedByMe, likedByOwner, mentions }

    init(id: String, uid: String, name: String, text: String, t: String?, deleted: Bool?, replyTo: ReplyTo? = nil,
         mentions: [Mention] = []) {
        self.mentions = mentions
        self.id = id
        self.uid = uid
        self.name = name
        self.text = text
        self.t = t
        self.deleted = deleted
        self.replyTo = replyTo
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        uid = try c.decode(String.self, forKey: .uid)
        name = try c.decode(String.self, forKey: .name)
        text = try c.decode(String.self, forKey: .text)
        t = try c.decodeIfPresent(String.self, forKey: .t)
        deleted = try c.decodeIfPresent(Bool.self, forKey: .deleted)
        // 返信の相手は飾り。壊れていても一覧ごと落とさない（ふつうのコメントとして出す）
        replyTo = (try? c.decodeIfPresent(ReplyTo.self, forKey: .replyTo)) ?? nil
        // いいねも飾り。壊れていても一覧ごと落とさない
        likeCount = max(0, ((try? c.decodeIfPresent(Int.self, forKey: .likeCount)) ?? nil) ?? 0)
        likedByMe = ((try? c.decodeIfPresent(Bool.self, forKey: .likedByMe)) ?? nil) ?? false
        likedByOwner = ((try? c.decodeIfPresent(Bool.self, forKey: .likedByOwner)) ?? nil) ?? false
        // 呼んだ人も飾り。1人ずつ読み、壊れた人だけ落とす
        mentions = ((try? c.decodeIfPresent([Lenient<Mention>].self, forKey: .mentions)) ?? nil)?
            .compactMap(\.value) ?? []
    }
}

/// フォロー一覧・ブロック一覧の1人。名前を出していない人は `name` が無い。
///
/// `username` は 2026-09-26 からサーバーが各行に付ける（`lookupListIdentity`）。
/// 決めていない人と退会した人には付かない。画面に出すときは `handle` を通す
struct FollowUser: Decodable, Identifiable, Equatable {
    let id: String
    let name: String?
    let deleted: Bool?
    let username: String?

    init(id: String, name: String?, deleted: Bool?, username: String? = nil) {
        self.id = id
        self.name = name
        self.deleted = deleted
        self.username = username
    }

    /// 行の2行目「@ユーザー名」。出さない行は nil（`ListIdentity.handle`）
    var handle: String? { ListIdentity.handle(username: username, deleted: deleted) }

    var displayName: String {
        if deleted == true { return Labels.Common.deletedUser }
        if let name, !name.isEmpty { return name }
        return Labels.Common.unnamedUser
    }
}
