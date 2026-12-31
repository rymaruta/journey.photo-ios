import Foundation

// Linux では URLSession・URLProtocol が別モジュールに居る（`APIClient` と同じ理由）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
// 見本の登録の確認で Cognito と同じ失敗を返す（`AuthError`、`AWSCognitoAuthError.codeMismatch`）。Debug の見本だけが使う
#if DEBUG
import Amplify
import AWSCognitoAuthPlugin
#endif

/// **端末の中だけで答える見本の通信**（UI テストだけ・Debug のみ・2026-10-22）。`-JPPreviewLocalBackend YES`。
///
/// 鍵を持たない見本の入り方（`PreviewSession`）では、いいね・保存・コメント・投稿が鍵の無いところで止まり、
/// 「押せる・結果が画面に出る」を UI テストで確かめられなかった。
///
/// 2026-10-22 判断: **staging の試験用の利用者は使わない。** CI は資格情報を持たず（`AuthStore.restore` の注記）、
/// 持たせるのは Actions の秘密に触る変更になる。ここで**鍵の要る口だけ**を端末の中で答える:
///
/// - 画面・ViewModel・Service・`APIClient`（JSON の組み立てと読み取り）は**本物の道をそのまま通る**。
///   入れ替えるのは通信の向こう側だけ（`URLProtocol`）なので、送る口を止める・答えの読み方を壊すと試験が落ちる
/// - **サーバーには何も書かない。** 答えるのは見本の鍵（`token`）を付けた要求と、見本の置き場（`host`）だけ。
///   それ以外（公開の一覧・いいね数・画像）は本物を読む
/// - 知らない口は 503 で断る（401 にしない——401 は「取り直し → ログアウト」に倒れる）
/// - ログアウト → ログインは見本の認証（`authGateway`）。Amplify には触らない
///
/// 🔴 **Release には中身を入れない**（2026-10-22 確かめ役の指摘）。見本のメール・パスワード・答え手は `#if DEBUG` の内側だけで、
/// Release の `PreviewBackend` は下の「何も差し替えない」口（どれも nil）だけを持つ
enum PreviewBackend {
#if DEBUG

    /// 見本の鍵（JWT ではない）。これを付けた要求だけに答える
    static let token = "preview-local-backend"
    /// 投稿の本体を置く見本の置き場（`.invalid` は外へ出ない名前）
    static let host = "preview-local.invalid"
    /// 見本の認証で通るメールアドレスとパスワード（資格情報ではない・端末の中だけ）
    static let email = "preview@journey-photo.test"
    static let password = "Preview-1234"
    /// 見本の登録の確認（`-JPPreviewVerificationCode YES`）で通る確認コードと、控えの登録の ID（資格情報ではない・端末の中だけ）
    static let verificationCode = "482913"
    static let signUpUsername = "preview-signup"

    static var isOn: Bool { PreviewSession.localBackend }

    /// API に付ける鍵の出どころ。見本の通信が入っていなければ nil（本物の Cognito）
    static var tokenProvider: TokenProviding? { isOn ? PreviewToken() : nil }

    /// API が使う URLSession。見本の通信が入っていなければ nil（今までどおり）
    static var session: URLSession? { isOn ? sharedSession : nil }

    /// 投稿の本体（S3 への PUT）を運ぶ口。見本の通信が入っていなければ nil（背景の転送）。
    /// 2026-10-22 判断: `URLProtocol` は upload タスクの本文を受け取れない作りがあり、本体が届いたかを確かめられない。
    /// 本体は答え手へ**直に渡す**（空なら 400 で断る——空の写真で投稿が通ったように見せない）
    static var transfer: PhotoTransfer? { isOn ? PreviewTransfer() : nil }

    struct PreviewTransfer: PhotoTransfer {
        func upload(_ request: URLRequest, body: Data, key: String) async throws -> URLResponse {
            guard let url = request.url else { throw APIError.unreachable }
            let reply = await PreviewBackend.reply(method: request.httpMethod ?? "PUT", route: PreviewBackend.route(url, basePath: ""),
                                                   body: body, userId: PreviewSession.userId, publicLikes: { _ in nil })
            guard let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                                 headerFields: nil) else { throw APIError.unreachable }
            return response
        }
    }

    /// 1本だけ作る。作るときに `URLSession.shared` にも答え手を足す（投稿した写真の画像を一覧が読む）
    private static let sharedSession: URLSession = {
        _ = URLProtocol.registerClass(PreviewBackendProtocol.self)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = APIClient.requestTimeout
        config.protocolClasses = [PreviewBackendProtocol.self] + (config.protocolClasses ?? [])
        // 見本の答え手を先頭に入れ済み。`StoreDemo.guarded` は二重に入れないので通さない（URLSession を作る所の見張りの例外）
        return URLSession(configuration: config)
    }()

    /// 見本の認証（`AuthStore` の口）。見本の通信が入っていなければ nil（本物の Amplify）
    static var authGateway: AuthStoreGateway? {
        guard isOn else { return nil }
        return AuthStoreGateway(
            isSignedIn: { PreviewSession.userId != nil },
            currentUserId: {
                guard let id = PreviewSession.userId else { throw WrongCredentials() }
                return id
            },
            currentUsername: {
                guard let id = PreviewSession.userId else { throw WrongCredentials() }
                return id
            },
            isSessionExpired: { false },
            signOut: { .signedOut },
            deleteUser: { throw WrongCredentials() },
            signIn: { email, password in
                guard email.trimmingCharacters(in: .whitespacesAndNewlines) == PreviewBackend.email,
                      password == PreviewBackend.password else { throw WrongCredentials() }
                return true
            },
            // 登録は本物へ送らない。見本の ID を返し、見本のコードで確かめられる
            signUp: { _, _ in PreviewBackend.signUpUsername },
            // 登録の確認（2026-11-23）: 見本のコードだけ通し、ほかは Cognito と同じ「コードが違う」で断る
            confirmSignUp: { username, code in
                guard username == PreviewBackend.signUpUsername, code == PreviewBackend.verificationCode else {
                    throw AuthError.service("", "", AWSCognitoAuthError.codeMismatch)
                }
            },
            resendSignUpCode: { _ in }
        )
    }

    struct WrongCredentials: LocalizedError {
        var errorDescription: String? { AuthMessage.text(for: .notAuthorized) }
    }

    struct PreviewToken: TokenProviding {
        func idToken() async throws -> String? { PreviewBackend.token }
    }

    /// この要求に答えるか（見本の鍵を付けた要求と、見本の置き場）
    static func handles(_ request: URLRequest) -> Bool {
        // App Store の画面写真の見本（`StoreDemo`・札 #604）の間は、URLSession の**全部の要求**を引き受ける（外へは出さない）
        if StoreDemo.isOn, let scheme = request.url?.scheme, scheme == "https" || scheme == "http" { return true }
        if request.url?.host == host { return true }
        // プロフィールの QR の合図を人に引く口（`GET /qr/{合図}`・ログイン不要なので鍵が付かない・2026-11-12）。
        // 見本の合図は端末の中にしか無いので、本物の口へは出さずにここで答える
        if let url = request.url, isPassLookup(url) { return true }
        // 顔写真の無い人の見本（`-JPPreviewFaceSamples`）のユーザー検索も、本物の口へ出さない
        if PreviewSession.faceSamples, let url = request.url, isFaceSampleSearch(url) { return true }
        return request.value(forHTTPHeaderField: "Authorization") == "Bearer \(token)"
    }

    /// `GET <user API>/qr/{合図}` か（見本の通信の端末の中の答え手が受ける）
    static func isPassLookup(_ url: URL, base: URL = AppConfig.userAPIBaseURL) -> Bool {
        guard url.host == base.host else { return false }
        let parts = route(url, basePath: base.path)
        return parts.count == 2 && parts[0] == "qr"
    }

    // MARK: - 端末の中の状態

    /// 押したいいね・保存・書いたコメント・置いた本体。**アプリを終えると消える**（試験ごとにまっさら）
    final class Store: @unchecked Sendable {
        private let lock = NSLock()
        private var liked: [String] = []
        private var saved: [String] = []
        /// 押す前の公開のいいね数（本物を1回だけ読む）
        private var base: [String: Int] = [:]
        private var comments: [String: [[String: Any]]] = [:]
        private var blobs: [String: Data] = [:]
        private var seq = 0

        func with<T>(_ body: (Store) -> T) -> T {
            lock.lock(); defer { lock.unlock() }
            return body(self)
        }

        fileprivate func next() -> Int { seq += 1; return seq }
        fileprivate func isLiked(_ id: String) -> Bool { liked.contains(id) }
        fileprivate func setLiked(_ id: String, _ on: Bool) {
            liked.removeAll { $0 == id }
            if on { liked.insert(id, at: 0) }
        }
        fileprivate var likedIds: [String] { liked }
        fileprivate func baseLikes(_ id: String) -> Int? { base[id] }
        fileprivate func setBase(_ id: String, _ n: Int) { if base[id] == nil { base[id] = n } }
        fileprivate func isSaved(_ id: String) -> Bool { saved.contains(id) }
        fileprivate func setSaved(_ id: String, _ on: Bool) {
            saved.removeAll { $0 == id }
            if on { saved.insert(id, at: 0) }
        }
        fileprivate var savedIds: [String] { saved }
        /// 送信を取り消した通（`POST /dm/{id}/messages {unsend}`・2026-11-16）。会話を読むときに外す（`dmReply` の `unsent`）
        private var unsentDM: Set<String> = []
        fileprivate func unsendDM(_ id: String) { unsentDM.insert(id) }
        fileprivate var unsentDMIds: Set<String> { unsentDM }
        fileprivate func comments(_ id: String) -> [[String: Any]] { comments[id] ?? [] }
        fileprivate func addComment(_ id: String, _ c: [String: Any]) { comments[id, default: []].insert(c, at: 0) }
        fileprivate func removeComment(_ id: String, _ cid: String) {
            comments[id]?.removeAll { ($0["id"] as? String) == cid }
        }
        /// この端末で書いたコメントを、写真の持ち主へのコメントの知らせの形（`comments.ts` の `postComment`・案 B4）で。
        /// 新しい順（書いた順の逆）。写真の絵は持たない（小窓は出ない）
        fileprivate func commentNotices() -> [[String: Any]] {
            comments.flatMap { photoId, rows in
                rows.map { c -> [String: Any] in
                    ["type": "comment", "photoId": photoId, "photoSrc": "", "byName": c["name"] ?? "",
                     "byId": "preview-commenter", "commentId": c["id"] ?? "", "text": c["text"] ?? "", "t": c["t"] ?? ""]
                }
            }
            .sorted { ($0["commentId"] as? String ?? "").localizedStandardCompare($1["commentId"] as? String ?? "") == .orderedDescending }
        }
        /// プロフィールの QR の合図（`GET /user/qr`・`POST /user/qr/rotate`・2026-11-12 札 #545）。更新のたびに数を進める
        private var qrGeneration = 1
        fileprivate func qrToken() -> String { PreviewBackend.qrToken(qrGeneration) }
        fileprivate func renewQR() -> String { qrGeneration += 1; return PreviewBackend.qrToken(qrGeneration) }
        /// この端末で出したストーリー（`POST /stories`・札 #596 の再現の試験）。古い順
        private var posted: [[String: Any]] = []
        fileprivate var postedStories: [[String: Any]] { posted }
        fileprivate func addStory(_ row: [String: Any]) { posted.append(row) }
        fileprivate func removeStory(_ id: String) { posted.removeAll { ($0["id"] as? String) == id } }
        /// 旅の一冊の「その日のことば」（`/user/day-words`・デザインの頁24 案4）。日付 → 文
        private var dayWords: [String: String] = [:]
        fileprivate var allDayWords: [String: String] { dayWords }
        fileprivate func setDayWords(_ day: String, _ text: String) { dayWords[day] = text.isEmpty ? nil : text }
        /// 投稿した写真の行と、旅と日常の入れ替え（`dailyReply`・`-JPPreviewMyDaily`）
        private(set) var savedPhotos: [[String: Any]] = []
        private(set) var photoKinds: [String: Bool] = [:]
        fileprivate func addPhoto(_ row: [String: Any]) { savedPhotos.insert(row, at: 0) }
        func setKind(_ id: String, daily: Bool) { photoKinds[id] = daily }
        fileprivate func blob(_ key: String) -> Data? { blobs[key] }
        fileprivate func setBlob(_ key: String, _ data: Data) { blobs[key] = data }
    }

    static let store = Store()

    // MARK: - 答え

    struct Reply {
        let status: Int
        let body: Data
        var contentType = "application/json"

        static func json(_ object: Any, status: Int = 200) -> Reply {
            Reply(status: status, body: (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8))
        }
        static let unsupported = Reply.json(["error": "見本の通信では使えない口です（UI テスト）"], status: 503)
    }

    /// 要求の道を、API の土台（`basePath`）からの部品に分ける。見本の置き場は先頭に `host` を付けた形
    static func route(_ url: URL, basePath: String) -> [String] {
        let parts = url.path.split(separator: "/").map(String.init)
        if url.host == host { return [host] + parts }
        let base = basePath.split(separator: "/").map(String.init)
        guard parts.starts(with: base) else { return parts }
        return Array(parts.dropFirst(base.count))
    }

    /// 顔写真の無い人の見本（`-JPPreviewFaceSamples`）。本番にいない人なので、顔の画像は「無い」（404）＝頭文字。
    /// 表示名の頭の ＠ を飛ばす人と、表示名の無い人（@ユーザー名から）を混ぜる
    static let faceSamplePeople: [(userId: String, displayName: String?, username: String)] = [
        ("preview-face-1", "みなと", "minato_trip"),
        ("preview-face-2", "＠Kai", "kai_camera"),
        ("preview-face-3", nil, "sora"),
    ]

    /// `GET /users/search`（ログイン不要の口なので鍵が付かない）を、顔の見本のときだけ端末の中で答えるか
    static func isFaceSampleSearch(_ url: URL, base: URL = AppConfig.userAPIBaseURL) -> Bool {
        guard url.host == base.host else { return false }
        return route(url, basePath: base.path) == ["users", "search"]
    }

    /// 1本の要求に答える。`publicLikes` は押す前の公開のいいね数（本物を読む・読めなければ nil）
    static func reply(method: String, route parts: [String], body: Data?, userId: String?, now: Date = Date(),
                      store: Store = PreviewBackend.store,
                      stories: Bool = false,
                      dm: Bool = false,
                      groups: Bool = false,
                      signinMethods: String? = nil,
                      followNone: Bool = false,
                      commentNotice: Bool = false,
                      faceSamples: Bool = false,
                      admin: Bool = false,
                      myDaily: Int? = nil,
                      // 2026-11-25（Swift 6）: 呼んだ側（試験はメインアクタ）から別の糸へ渡すので @Sendable
                      publicFeed: @Sendable () async -> [[String: Any]] = { [] },
                      publicLikes: @Sendable (String) async -> Int?) async -> Reply {
        let json = body.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] ?? [:]
        let uid = userId ?? "preview"
        let stamp = ServerDate.string(now)

        // 見本の置き場（投稿の本体の PUT と、その画像の GET）
        if parts.first == host {
            let key = parts.dropFirst(2).joined(separator: "/")
            switch (method, parts.dropFirst().first) {
            case ("PUT", "put"?):
                // 本体が届いていない（空）なら断る——投稿の試験が「写真の中身が答え手に届いたか」を見る
                guard let body, !body.isEmpty else { return .json(["error": "本体が空です"], status: 400) }
                store.with { $0.setBlob(key, body) }
                return Reply(status: 200, body: Data())
            case ("GET", "img"?):
                guard let data = store.with({ $0.blob(key) }), !data.isEmpty else { return Reply(status: 404, body: Data()) }
                return Reply(status: 200, body: data, contentType: "image/jpeg")
            default:
                return Reply(status: 404, body: Data())
            }
        }

        // メッセージ（`-JPPreviewDM` のときだけ・2026-11-10 札 #505）
        if dm, parts.first == "dm" {
            // 送信の取り消しを覚える（会話を読み直したときに戻ってこないように・2026-11-16）
            if method == "POST", parts.count == 3, parts[2] == "messages", let id = json["unsend"] as? String {
                store.with { $0.unsendDM(id) }
            }
        }
        if dm, parts.first == "dm",
           let answer = dmReply(method: method, parts: parts, json: json, me: uid, now: now,
                                samplePhoto: method == "GET" && parts.count == 2 ? dmSamplePhoto(await publicFeed()) : nil,
                                unsent: store.with { $0.unsentDMIds }, tripCards: PreviewSession.dmTripCards) {
            return answer
        }
        // グループの DM（`-JPPreviewGroups` のときだけ・2026-11-20 札 #582）。名前は見本の相手とフォロー中の人から引く
        if groups, parts.first == "groups" {
            var names: [String: String] = [:]
            for row in dmFollowing(feed: await publicFeed(), me: uid) {
                if let id = row["id"] as? String, let name = row["name"] as? String { names[id] = name }
            }
            // グループの写真の見本は公開の一覧の写真（写真の口のときだけ読む）
            var albumSample = parts.count == 3 && parts[2] == "album"
                ? Array(await publicFeed().filter { $0["id"] is String && $0["src"] is String }.prefix(12)) : []
            // 端末の見本の旅（`-JPPreviewDevelop`）があるときは、仲間が同じ日に撮った写真にする（`GroupPhotoShare`・2026-12-22）
            if PreviewSession.develop { albumSample = groupPhotosOfSampleTrip(albumSample, now: now) }
            if let answer = groupReply(method: method, parts: parts, json: json, me: uid, now: now, names: names,
                                       albumSample: albumSample) {
                return answer
            }
        }

        // 管理画面の読む口（`-JPPreviewAdmin` のときだけ・2026-12-30）
        if admin, method == "GET", parts.contains("admin") || parts == ["user", "photos"] {
            let feed = parts.last == "photos" ? await publicFeed() : []
            if let answer = adminReply(parts: parts, feed: feed, me: uid, now: now) { return answer }
        }

        // 自分のアルバム（`-JPPreviewGroups` のときだけ・2026-12-27 札 #1099）。中の写真は公開の一覧の写真
        if groups, parts.first == "albums" {
            let photos = parts.count == 2 ? Array(await publicFeed().filter { $0["id"] is String && $0["src"] is String }.prefix(14)) : []
            if let answer = ownAlbumReply(method: method, parts: parts, photos: photos) { return answer }
        }

        // 自分の写真は無いことにする（上の「仲間と同じ日の写真」の見本のときだけ。載せた写真を外すのに読む）
        if groups, PreviewSession.develop, method == "GET", parts == ["user", "photos"] { return .json([Any]()) }

        // 「サインインの方法」（`-JPPreviewSigninMethods` のときだけ・札 #601）
        if let shape = signinMethods, parts.count >= 2, parts[0] == "user", parts[1] == "signin-methods",
           let answer = signinMethodsReply(method: method, parts: parts, shape: shape) {
            return answer
        }

        // 日常（`-JPPreviewMyDaily` のときだけ・2026-12-31）
        if let myDaily, parts.contains("daily") || method == "PUT" || (parts.count == 3 && parts[1] == "photos") {
            let feed = await publicFeed() + (StoreDemo.isOn ? StoreDemo.myFeed(now: now) : [])
            if let answer = dailyReply(method: method, parts: parts, json: json, me: uid, count: myDaily, now: now, feed: feed,
                                       store: store) { return answer }
        }

        switch (method, parts) {
        // Apple でサインイン（札 #601）。見本では使えない（ボタンを出さない）
        case ("GET", let p) where p == ["auth", "apple", "status"]:
            return .json(["available": false])
        // Google でログイン（札 #715）。見本では使えない（ボタンを出さない）
        case ("GET", let p) where p == ["auth", "google", "status"]:
            return .json(["available": false])
        // いいね（押す前の公開の数に、押していれば 1 を足す）
        case (_, let p) where (method == "POST" || method == "DELETE") && p.count == 3 && p[0] == "photos" && p[2] == "like":
            let id = p[1]
            let base = await knownBase(id, store: store, publicLikes: publicLikes)
            let on = method == "POST"
            store.with { $0.setLiked(id, on) }
            var answer: [String: Any] = ["liked": on]
            if let base { answer["likes"] = base + (on ? 1 : 0) }
            return .json(answer)
        case ("GET", let p) where p == ["user", "likes"]:
            return .json(["photoIds": store.with { $0.likedIds }])
        case ("GET", let p) where p.count == 3 && p[0] == "user" && p[1] == "likes":
            let id = p[2]
            let base = await knownBase(id, store: store, publicLikes: publicLikes)
            let on = store.with { $0.isLiked(id) }
            var answer: [String: Any] = ["liked": on]
            if let base { answer["count"] = base + (on ? 1 : 0) }
            return .json(answer)

        // 保存
        case ("POST", let p) where p.count == 3 && p[0] == "photos" && p[2] == "save":
            store.with { $0.setSaved(p[1], true) }
            return .json(["saved": true])
        case ("DELETE", let p) where p.count == 3 && p[0] == "photos" && p[2] == "save":
            store.with { $0.setSaved(p[1], false) }
            return .json(["saved": false])
        case ("GET", let p) where p == ["user", "saves"]:
            return .json(["photoIds": store.with { $0.savedIds }])
        case ("GET", let p) where p.count == 3 && p[0] == "user" && p[1] == "saves":
            return .json(["saved": store.with { $0.isSaved(p[2]) }])

        // 行きたい場所に入れる、外す（答えの一覧はアプリが使わないので空。一覧を読む口は答えず、端末の控えのまま）
        case ("POST", let p) where p == ["user", "spots"]:
            return .json(["slugs": [Any]()])
        case ("DELETE", let p) where p.count == 3 && p[0] == "user" && p[1] == "spots":
            return .json(["slugs": [Any]()])

        // コメント（この端末で書いたものだけ・新しい順）
        case ("GET", let p) where p.count == 3 && p[0] == "user" && p[1] == "comments":
            let items = store.with { $0.comments(p[2]) }
            return .json(["items": items, "count": items.count])
        case ("POST", let p) where p.count == 3 && p[0] == "photos" && p[2] == "comments":
            guard let text = json["text"] as? String, !text.isEmpty else {
                return .json(["error": "コメントを入力してください"], status: 400)
            }
            let comment: [String: Any] = store.with { s in
                var c: [String: Any] = ["id": "preview-c\(s.next())", "uid": uid, "name": "見本の利用者", "text": text, "t": stamp]
                // 返信（札 #541 の ②）。相手がこの端末のコメントに在れば、サーバーと同じ形で相手を書く（`comments.ts`）
                if let replyTo = json["replyTo"] as? String,
                   let target = s.comments(p[1]).first(where: { ($0["id"] as? String) == replyTo }) {
                    c["replyTo"] = ["id": replyTo, "uid": target["uid"] ?? "", "name": target["name"] ?? ""]
                }
                s.addComment(p[1], c)
                return c
            }
            return .json(["comment": comment])
        case ("DELETE", let p) where p.count == 4 && p[0] == "photos" && p[2] == "comments":
            store.with { $0.removeComment(p[1], p[3]) }
            return .json([:])

        // お知らせ（`-JPPreviewCommentNotice` のときだけ・2026-11-18 案 B4）。この端末で書いたコメントを、
        // 写真の持ち主へのコメントの知らせ（`commentId`・本文の抜粋 `text`）として返す。既読化は受けたことにするだけ
        case ("GET", let p) where commentNotice && p == ["user", "notifications"]:
            let items = store.with { $0.commentNotices() }
            return .json(["items": items, "unread": items.count])
        case ("PUT", let p) where commentNotice && p == ["user", "notifications"]:
            return .json([:])

        // 「一緒に行った人の確認」はいつも0件（お知らせの画面が必ず読む。答えないと、読めなかった1行が出る）
        case ("GET", let p) where p == ["user", "companions", "requests"]:
            return .json(["requests": [Any]()])

        // 投稿（置き場をもらう → 本体を置く → 1行作る）
        case ("POST", let p) where p == ["upload", "presigned-url"]:
            let name = (json["fileName"] as? String) ?? "photo.jpg"
            let type = (json["fileType"] as? String) ?? "image/jpeg"
            let n = store.with { $0.next() }
            let key = "uploads/\(uid)/preview-\(n)-\(name)"
            return .json([
                "presignedUrl": "https://\(host)/put/\(key)",
                "key": key,
                "publicUrl": "https://\(host)/img/\(key)",
                "photoId": "preview-\(n)",
                "contentType": type,
            ])
        case ("POST", let p) where p == ["upload", "save"]:
            guard let src = json["publicUrl"] as? String else { return .json(["error": "publicUrl がありません"], status: 400) }
            let n = store.with { $0.next() }
            var photo: [String: Any] = [
                "id": "preview-photo-\(n)", "src": src, "userId": uid, "uploadedBy": uid,
                "published": (json["published"] as? Bool) ?? true, "createdAt": stamp, "updatedAt": stamp,
            ]
            for field in ["title", "description", "location", "category", "audience", "date", "groupId", "spotId", "kind"] {
                if let value = json[field] { photo[field] = value }
            }
            if let thumb = json["thumbUrl"] as? String { photo["thumbSrc"] = thumb }
            store.with { [photo] in $0.addPhoto(photo) }
            return .json(["success": true, "photo": photo])
        case ("DELETE", let p) where p == ["upload", "discard"]:
            return .json([:])

        // ストーリー（`-JPPreviewStories` のときだけ・2026-10-22）。一覧は公開の新着の作者から作る（`previewStories`）。
        // 見た・反応・返信は受けたことにするだけ（何も書かない）
        case ("GET", let p) where stories && p == ["stories"]:
            // この端末で出した分があれば、**自分の束はその分だけ**にする（見本の自分の1本は外す・札 #596）。
            // 輪を開いた瞬間に描くのが出したばかりの1本になる（owner の報告「開いた瞬間に落ちる」をそのまま通す）
            var rows = previewStories(feed: await publicFeed(), me: uid, now: now,
                                      sharedStory: PreviewSession.sharedStory)
            let posted = store.with { $0.postedStories }
            if !posted.isEmpty {
                rows.removeAll { ($0["userId"] as? String) == uid }
                rows.insert(contentsOf: posted, at: 0)
            }
            return .json(rows)
        // ストーリーを出す（札 #596・2026-11-13）。**本物の口と同じ形**（`{ story }`）で行を作って覚える。
        // 画像は見本の置き場に PUT 済みのもの（`publicUrl`）。投稿 → ストーリーに載せる → 見る、を UI テストで通すため
        case ("POST", let p) where stories && p == ["stories"]:
            guard let src = json["publicUrl"] as? String, !src.isEmpty else {
                return .json(["error": "publicUrl がありません"], status: 400)
            }
            let row: [String: Any] = store.with { s in
                var row: [String: Any] = [
                    "id": "preview-story-posted-\(s.next())", "src": src, "userId": uid,
                    "createdAt": ServerDate.string(now), "expiresAt": ServerDate.string(now.addingTimeInterval(24 * 3600)),
                ]
                for field in ["caption", "mediaType", "location", "coords", "song", "durationSec", "archive",
                              "allowReplies", "texts", "songOnPhoto", "locationOnPhoto", "sharedPhotoId", "photoText", "audience"] {
                    if let value = json[field] { row[field] = value }
                }
                s.addStory(row)
                return row
            }
            return .json(["story": row])
        // 親しい友達（ストーリーの「誰に見せる？」の人数・札 #1108）。見本は3人
        case ("GET", let p) where stories && p == ["user", "close-friends"]:
            return .json(["userIds": faceSamplePeople.map(\.userId)])
        case ("DELETE", let p) where stories && p.count == 2 && p[0] == "stories":
            store.with { $0.removeStory(p[1]) }
            return .json([:])
        case ("POST", let p) where stories && p.count == 3 && p[0] == "stories" && (p[2] == "view" || p[2] == "replies"):
            return .json([:])
        case ("GET", let p) where stories && p.count == 3 && p[0] == "stories" && p[2] == "viewers":
            // 顔写真の無い人の見本（`-JPPreviewFaceSamples`）のときだけ、見た人を3人
            let viewers: [[String: Any]] = faceSamples
                ? faceSamplePeople.map { ["userId": $0.userId, "displayName": $0.displayName ?? "", "at": stamp] }
                : []
            return .json(["viewers": viewers])
        // ユーザー検索（顔写真の無い人の見本のときだけ・何を探しても同じ3人）
        case ("GET", let p) where faceSamples && p == ["users", "search"]:
            return .json(["users": faceSamplePeople.map { person -> [String: Any] in
                var row: [String: Any] = ["userId": person.userId, "username": person.username]
                if let name = person.displayName { row["displayName"] = name }
                return row
            }])
        case ("GET", let p) where stories && p.count == 3 && p[0] == "stories" && p[2] == "replies":
            return .json(["items": [Any]()])

        // 誰もフォローしていない（`-JPPreviewFollowNone` のときだけ・1.1.83 資料④「おすすめの人」を撮る）。
        // フォローする・外すは受けたことにするだけ（何も覚えない）
        case ("GET", let p) where followNone && p == ["user", "following"]:
            return .json(["userIds": [String]()])
        // お知らせも0件
        case ("GET", let p) where followNone && p == ["user", "notifications"]:
            return .json(["items": [Any](), "unread": 0])
        // 自分のフォロワー、フォロー中の一覧も0人（登録したばかりの人の空の画面を撮る・2026-12-26）
        case ("GET", let p) where followNone && p.count == 3 && p[0] == "users" && p[1] == uid
            && (p[2] == "followers" || p[2] == "following"):
            return .json(["users": [[String: Any]](), "total": 0])
        case (let m, let p) where followNone && (m == "POST" || m == "DELETE")
            && p.count == 3 && p[0] == "users" && p[2] == "follow":
            return .json(["following": m == "POST", "followers": 1])

        // ブロックは受けたことにする（2026-12-23・ブロックしている人のページを撮る。覚えるのは端末の控え）
        case ("POST", let p) where p.count == 3 && p[0] == "users" && p[2] == "block":
            return .json(["blocked": true])

        // フォロー中（`-JPPreviewDM` のときだけ・2026-11-10「新しいメッセージ」とプロフィールの「メッセージ」を撮る）。
        // 公開の新着の作者と、見本の会話の相手の一部をフォローしていることにする（`dmFollowing`）
        case ("GET", let p) where dm && p == ["user", "following"]:
            return .json(["userIds": dmFollowing(feed: await publicFeed(), me: uid).map { $0["id"] as? String ?? "" }])
        // フォロワー（2026-11-20 相互フォローの決まり）: 見本の会話の相手3人だけが自分をフォローしている（相互）。
        // 公開の新着の作者は片方だけのフォロー（グループの選ぶ画面で薄く出る）
        case ("GET", let p) where dm && p.count == 3 && p[0] == "users" && p[1] == uid && p[2] == "followers":
            let users = dmPeers.prefix(3).map { p -> [String: Any] in
                var row: [String: Any] = ["id": p.id, "name": p.name]
                if let u = p.username { row["username"] = u }
                return row
            }
            return .json(["users": users, "total": users.count])
        case ("GET", let p) where dm && p.count == 3 && p[0] == "users" && p[1] == uid && p[2] == "following":
            let users = dmFollowing(feed: await publicFeed(), me: uid)
            return .json(["users": users, "total": users.count])

        // 旅の一冊の「その日のことば」（本人だけ・`dayWords.ts`）。空の文はその日の分を消す
        case ("GET", let p) where p == ["user", "day-words"]:
            return .json(["words": store.with { $0.allDayWords }])
        case ("PUT", let p) where p.count == 3 && p[0] == "user" && p[1] == "day-words":
            guard DayWords.isDayKey(p[2]) else { return .json(["error": "日付の指定が不正です"], status: 400) }
            guard let raw = json["text"] as? String else { return .json(["error": "文の指定が不正です"], status: 400) }
            let text = DayWords.clean(raw)
            guard DayWords.fits(text) else {
                return .json(["error": "\(DayWords.maxChars)字までで書いてください", "code": "too_long"], status: 400)
            }
            return .json(["words": store.with { s in s.setDayWords(p[2], text); return s.allDayWords }])

        // プロフィールの QR（2026-11-12 札 #545）。合図は見本の決まった形（本物は 24 バイトの乱数）。更新すると替わる
        case ("GET", let p) where p == ["user", "qr"]:
            return .json(["token": store.with { $0.qrToken() }, "issuedAt": stamp])
        case ("POST", let p) where p == ["user", "qr", "rotate"]:
            return .json(["token": store.with { $0.renewQR() }, "issuedAt": stamp])
        // 合図を人に引く（ログイン不要）。今の合図なら見本の利用者、更新で替わった前の合図・知らない合図は使えない
        case ("GET", let p) where p.count == 2 && p[0] == "qr":
            guard p[1] == store.with({ $0.qrToken() }) else { return .json(["error": "この QR コードは使えません"], status: 404) }
            return .json(["userId": uid])

        // 管理画面の「AI の回数と金額」（2026-12-21・`api-user/src/adminAiConfig.ts`）。既定の値を返し、保存は送られた形をそのまま返す
        case ("GET", let p) where p == ["user", "admin", "ai-config"]:
            return .json(["config": previewAiConfig, "bounds": previewAiBounds, "defaults": previewAiConfig])
        case ("PUT", let p) where p == ["user", "admin", "ai-config"]:
            return .json(["config": json, "bounds": previewAiBounds, "defaults": previewAiConfig])

        default:
            return .unsupported
        }
    }

    /// 「AI の回数と金額」の見本（サーバーの既定 `tripAiConfig.ts` と同じ値）
    private static var previewAiConfig: [String: Any] { [
        "limits": [
            "ask": ["free": ["day": 20, "month": 300], "pro": ["day": 50, "month": 1000]],
            "trip": ["free": ["day": 5, "month": 30], "pro": ["day": 20, "month": 300]],
        ],
        "userCapYen": 90, "globalCapYen": 400, "serverAi": true,
    ] }
    private static var previewAiBounds: [String: Any] {
        ["userCapMaxYen": 100, "globalCapMaxYen": 500, "dayMax": 500, "monthMax": 10_000, "appliesWithinSeconds": 60]
    }

    /// 答え手の1本（`PreviewBackendProtocol.startLoading` が呼ぶ・試験が直に呼ぶ）。
    /// App Store の見本（`StoreDemo`・札 #604・`demo`）の間は、見本の画像・公開の一覧・索引を `StoreDemo.answer` で答え、
    /// 知らない置き場は断る（403）。nil の口（鍵の要る口・ストーリー・DM）は `reply` へ回し、公開の新着といいね数も見本から
    /// （本物を読まない）。`hosts` は見本の間だけ要る（見本でなければ nil）
    static func respond(to request: URLRequest, body: Data?, demo: Bool, userAPIPath: String,
                        hosts: StoreDemo.Hosts?) async -> Reply {
        guard let url = request.url else { return .unsupported }
        let method = request.httpMethod ?? "GET"
        if demo, let hosts, let answer = StoreDemo.answer(method: method, url: url, hosts: hosts) { return answer }
        return await reply(
            method: method,
            route: route(url, basePath: userAPIPath),
            body: body, userId: PreviewSession.userId,
            stories: PreviewSession.stories,
            dm: PreviewSession.dm,
            groups: PreviewSession.groups,
            signinMethods: PreviewSession.signinMethods,
            followNone: PreviewSession.followNone,
            commentNotice: PreviewSession.commentNotice,
            faceSamples: PreviewSession.faceSamples,
            admin: PreviewSession.admin,
            myDaily: PreviewSession.myDailyCount,
            publicFeed: { demo ? StoreDemo.feed() : await readPublicFeed() },
            publicLikes: { id in
                if demo { return StoreDemo.photos.first { StoreDemo.photoId($0.asset) == id }?.likes ?? 0 }
                return await readPublicLikes(id)
            })
    }

    /// 「サインインの方法」の見本の答え（サーバーの `signinMethods.ts` と同じ形）。
    /// `linked`: メールで作った人が Apple とつないでいる（Apple は解除できる）。`last`: Apple で作った人（Apple は最後の1つ）。
    /// 解除は覚えない（解除した後の一覧を返すだけ）
    static func signinMethodsReply(method: String, parts: [String], shape: String) -> Reply? {
        let last = shape == "last"
        func rows(appleLinked: Bool) -> [[String: Any]] {
            var apple: [String: Any] = ["id": "apple", "linked": appleLinked, "removable": appleLinked && !last]
            if appleLinked && last {
                apple["blockedReason"] = "ほかに入る方法が無いので解除できません。ログイン画面の「パスワードを忘れた」から、パスワードを設定できます"
            }
            return [
                ["id": "email", "linked": !last, "removable": false, "email": "preview@example.com"],
                apple,
                ["id": "google", "linked": false, "removable": false],
            ]
        }
        switch (method, parts.count) {
        case ("GET", 2):
            return .json(["methods": rows(appleLinked: true)])
        case ("DELETE", 3) where parts[2] == "apple":
            if last {
                return .json(["error": "ほかに入る方法が無いので解除できません。ログイン画面の「パスワードを忘れた」から、パスワードを設定できます",
                              "code": "last_signin_method"], status: 409)
            }
            return .json(["methods": rows(appleLinked: false)])
        case ("DELETE", 3):
            return .json(["error": "連携していません", "code": "not_linked"], status: 404)
        default:
            return nil
        }
    }

    /// 見本の QR の合図（32 字の base64url の形・世代ごとに替わる）
    static func qrToken(_ generation: Int) -> String {
        let head = "previewQR\(generation)"
        return head + String(repeating: "x", count: max(0, 32 - head.count))
    }

    // MARK: - メッセージの見本（2026-11-10 札 #505）

    /// 見本の相手（uid は UUID の形・名前は見本の名前）
    /// App Store の見本（`StoreDemo`・札 #604）では、1人目を会話の中身（鳥居、京都）に合う作った名前に替える（`StoreDemo.dmPeer`）
    static var dmPeers: [(id: String, name: String, username: String?)] {
        guard StoreDemo.isOn else { return basePeers }
        var peers = basePeers
        peers[0] = (peers[0].id, StoreDemo.dmPeer.name, StoreDemo.dmPeer.username)
        return peers
    }

    private static let basePeers: [(id: String, name: String, username: String?)] = [
        ("0b6f1c1e-1111-4aaa-8aaa-000000000001", "夕焼けの人", "yuyake"),
        ("0b6f1c1e-1111-4aaa-8aaa-000000000002", "港の写真家", "minato"),
        ("0b6f1c1e-1111-4aaa-8aaa-000000000003", "山の朝", "yamaasa"),
        ("0b6f1c1e-1111-4aaa-8aaa-000000000004", "旅の記録", "tabi_log"),
        ("0b6f1c1e-1111-4aaa-8aaa-000000000005", "", nil),            // 退会した人
        ("0b6f1c1e-1111-4aaa-8aaa-000000000006", "桜の便り", "sakura"),  // リクエスト
        ("0b6f1c1e-1111-4aaa-8aaa-000000000007", "海辺の散歩", "umibe"),  // リクエスト
        ("0b6f1c1e-1111-4aaa-8aaa-000000000008", "雪の駅", "yukieki"),    // 自分が始めて3通使い切った
    ]

    /// 見本のフォロー中（`GET /users/{me}/following` の `users` の形）。**公開の新着の作者**（まだ会話が無い人・
    /// 顔の写真が出る）を先に、見本の会話の相手（夕焼けの人・港の写真家・山の朝＝既にある会話）を後ろに
    static func dmFollowing(feed: [[String: Any]], me: String) -> [[String: Any]] {
        var seen = Set<String>()
        var out: [[String: Any]] = []
        for photo in feed {
            guard let user = (photo["userId"] as? String) ?? (photo["uploadedBy"] as? String),
                  user != me, seen.insert(user).inserted, seen.count <= 6 else { continue }
            var row: [String: Any] = ["id": user]
            if let name = photo["displayName"] as? String, !name.isEmpty { row["name"] = name }
            out.append(row)
        }
        for p in dmPeers.prefix(3) where seen.insert(p.id).inserted {
            var row: [String: Any] = ["id": p.id, "name": p.name]
            if let u = p.username { row["username"] = u }
            out.append(row)
        }
        return out
    }

    /// 会話の見本に載せる写真（公開の新着の1枚目・2026-11-11 札 #541）。無ければ nil（写真の通を出さない）
    static func dmSamplePhoto(_ feed: [[String: Any]]) -> [String: Any]? {
        guard let first = feed.first(where: { ($0["id"] as? String) != nil && ($0["src"] as? String) != nil }),
              let id = first["id"] as? String else { return nil }
        let src = (first["thumbSrc"] as? String) ?? (first["src"] as? String) ?? ""
        var quote: [String: Any] = ["id": id, "state": "live", "src": src]
        if let title = first["title"] as? String, !title.isEmpty { quote["title"] = title }
        if let location = first["location"] as? String, !location.isEmpty { quote["location"] = location }
        if let owner = (first["userId"] as? String) ?? (first["uploadedBy"] as? String) { quote["ownerId"] = owner }
        return quote
    }

    /// `/dm` の答え。知らない口は nil（ふだんの 503 へ）
    ///
    /// `unsent` は取り消した通（2026-11-16・DM の取り消しの UI テスト 86m5b が4回中2回落ちた件）。見本の会話は毎回全部を返す
    /// （`since` を見ない）ので、前は取り消した通も返し、画面の読み直し（`DMConversationView.refreshSince` の `log.merge`）が
    /// 消した吹き出しを戻していた（記録: run 1430 の `dm.probe` で `unsent=preview-dm-0-2 readded=1 count=10`）。
    /// 外したときは本物と同じく `full: true`（差分ではなく全部・画面は置き換える）を付ける
    static func dmReply(method: String, parts: [String], json: [String: Any], me: String, now: Date,
                        samplePhoto: [String: Any]? = nil, unsent: Set<String> = [], demo: Bool = StoreDemo.isOn,
                        tripCards: Bool = false) -> Reply? {
        // App Store の見本（`StoreDemo`・札 #604）: 「夕焼けの人」との会話の文を見本の写真と場所に合わせる（番号は `msg` の番号）
        func say(_ n: Int, _ text: String) -> String { demo ? (StoreDemo.dmTexts[n] ?? text) : text }
        // App Store の見本の画面は時計が 9:41 なので、会話の時刻もそこから数える（撮った時刻から数えると 9:41 より後になる）
        let base = demo ? StoreDemo.statusBarTime(on: now) : now
        func ago(_ minutes: Double) -> String { ServerDate.string(base.addingTimeInterval(-minutes * 60), fractionalSeconds: true) }
        func conv(_ i: Int) -> String { DMRules.conversationId(me, dmPeers[i].id) }
        func thread(_ i: Int, _ minutes: Double, _ excerpt: String, unread: Int, state: String,
                    lastMine: Bool = false) -> [String: Any] {
            let p = dmPeers[i]
            // App Store の見本（`StoreDemo`）では、見本の写真と場所に合わせた抜き書き
            let shown = demo && i == 0 ? StoreDemo.dmFirstExcerpt : excerpt
            var row: [String: Any] = ["id": conv(i), "peerId": p.id, "name": p.name.isEmpty ? "退会したユーザー" : p.name,
                                      "t": ago(minutes), "excerpt": shown, "unread": unread, "state": state]
            if let u = p.username { row["username"] = u }
            if p.name.isEmpty { row["deleted"] = true }
            row["lastMine"] = lastMine
            return row
        }
        switch (method, parts.count) {
        case ("GET", 1):
            let items = [
                thread(0, 12, "夕焼けの色がすごい。どこですか？", unread: 1, state: "inbox"),
                thread(1, 40, "この曲いいね", unread: 2, state: "inbox"),
                thread(5, 50, "こんにちは。写真をよく見ています。", unread: 2, state: "request"),
                thread(2, 60 * 24, "ありがとう！また撮ったら見せますね", unread: 0, state: "inbox", lastMine: true),
                thread(6, 60 * 30, "行ってみたいです", unread: 1, state: "request"),
                thread(7, 60 * 50, "どこで撮りましたか", unread: 0, state: "pending"),
                thread(3, 60 * 24 * 3, "来月ここに行く予定です", unread: 0, state: "inbox"),
                thread(4, 60 * 24 * 28, "ありがとうございました", unread: 0, state: "inbox"),
            ]
            return Reply.json(["items": items, "unread": 2, "requestCount": 2])
        case ("GET", 2):
            let id = parts[1]
            guard let i = dmPeers.indices.first(where: { conv($0) == id }) else {
                return Reply.json(["error": "会話が見つかりません", "code": "notFound"], status: 404)
            }
            let p = dmPeers[i]
            func msg(_ n: Int, mine: Bool, _ text: String, _ minutes: Double, story: Bool = false) -> [String: Any] {
                var m: [String: Any] = ["id": "preview-dm-\(i)-\(n)", "from": mine ? me : p.id, "mine": mine,
                                        "text": text, "t": ago(minutes)]
                if story {
                    // 引用札（2026-11-10 の欄）: リクエストは見られる動画、ほかは終わったストーリー
                    m["via"] = "story"
                    m["storyId"] = "preview-story-dm-\(i)"
                    m["story"] = i == 5 || i == 6
                        ? ["id": "preview-story-dm-\(i)", "state": "live", "mediaType": "video",
                           "expiresAt": ServerDate.string(now.addingTimeInterval(3600), fractionalSeconds: true)] as [String: Any]
                        : ["id": "preview-story-dm-\(i)", "state": "ended"]
                }
                return m
            }
            var answer: [String: Any] = ["id": id, "peerId": p.id, "name": p.name.isEmpty ? "退会したユーザー" : p.name,
                                         "t": ago(1), "canSend": true]
            if let u = p.username { answer["username"] = u }
            switch i {
            case 4:
                answer["deleted"] = true
                answer["canSend"] = false
                answer["state"] = "inbox"
                answer["items"] = [msg(1, mine: false, "ありがとうございました", 60 * 24 * 28)]
            case 5, 6:
                answer["state"] = "request"
                answer["items"] = [msg(1, mine: false, "夕焼けの色がすごい。どこですか？", 60 * 26, story: true),
                                   msg(2, mine: false, "こんにちは。写真をよく見ています。", 50)]
            case 7:
                answer["state"] = "pending"
                answer["canSend"] = false
                answer["requestRemaining"] = 0
                answer["items"] = [msg(1, mine: true, "はじめまして。写真をよく見ています", 60 * 52, story: true),
                                   msg(2, mine: true, "夕焼けの色がすごい", 60 * 51),
                                   msg(3, mine: true, "どこですか？", 60 * 50)]
            default:
                answer["state"] = "inbox"
                var items = [msg(1, mine: false, say(1, "夕焼けの色がすごい。どこですか？"), 60 * 26, story: true),
                             msg(2, mine: true, say(2, "ありがとうございます。伊豆の海沿いです。"), 60 * 25.8),
                             msg(3, mine: true, say(3, "地図はここに載っています journey-photo.com/spots"), 60 * 25.75),
                             msg(4, mine: false, say(4, "行ってみたい"), 60 * 25.7),
                             msg(5, mine: demo, say(5, "日没の30分前に着くのがおすすめです"), 60 * 25.6)]
                // 写真の通（2026-11-11 札 #541）: 写真だけの1通（`photoOnly`）と、見られなくなった写真の1通
                if let samplePhoto, let pid = samplePhoto["id"] as? String {
                    var photo = msg(6, mine: true, "写真を送りました", 30)
                    photo["photoId"] = pid
                    photo["photoOnly"] = true
                    photo["photo"] = samplePhoto
                    items.append(photo)
                }
                // App Store の見本（`StoreDemo`）では「写真を表示できません」の1通を出さない（宣伝の絵に向かない）
                if !demo, samplePhoto?["id"] is String {
                    var gone = msg(7, mine: false, "この写真もよかった", 20)
                    gone["photoId"] = "preview-gone-photo"
                    gone["photo"] = ["id": "preview-gone-photo", "state": "gone"] as [String: Any]
                    items.append(gone)
                }
                items.append(msg(8, mine: false, "この曲いいね", 12))
                // 撮影スポットを送った通（1.1.83・資料「SNS をもっと SNS に」⑤）: 頁のリンクだけの1通 → 札（`DMSpotCard`）
                // App Store の見本（`StoreDemo`）では、同梱の写真と合う見本の観光スポットへ（作例は見本の写真だけ）
                items.append(msg(9, mine: false, demo ? StoreDemo.dmSpotLink : "https://journey-photo.com/spots/kenrokuen", 11))
                // 旅行プランの札の通（2026-12-25 札 #877・`-JPPreviewDMTripCards`）: 見られる札と、見られなくなった札
                if tripCards {
                    var live = msg(11, mine: false, "旅行プラン「冬の金沢、雪吊りと茶屋街」を共有しました", 11.6)
                    live["tripPlanId"] = "preview-plan-live"
                    live["tripPlan"] = ["id": "preview-plan-live", "state": "live", "title": "冬の金沢、雪吊りと茶屋街",
                                        "start": "2026-12-24", "end": "2026-12-26", "places": 5] as [String: Any]
                    items.append(live)
                    var gone = msg(12, mine: true, "旅行プラン「春の京都」を共有しました", 11.3)
                    gone["tripPlanId"] = "preview-plan-gone"
                    gone["tripPlan"] = ["id": "preview-plan-gone", "state": "gone"] as [String: Any]
                    items.append(gone)
                }
                items.append(msg(10, mine: false, say(10, "雪吊り、見に行かない？"), 10.5))
                answer["items"] = items
            }
            if let items = answer["items"] as? [[String: Any]] {
                let kept = items.filter { !unsent.contains(($0["id"] as? String) ?? "") }
                if kept.count != items.count {
                    answer["items"] = kept
                    answer["full"] = true
                }
            }
            return Reply.json(answer)
        case ("POST", 3) where parts[2] == "messages" && json["unsend"] != nil:
            // 送信の取り消し（2026-11-12）。見本では受け付けるだけ（`dm.ts` の `unsendMessage` の応答の形）
            return Reply.json(["ok": true])
        case ("POST", 3) where parts[2] == "messages":
            let text = (json["text"] as? String) ?? ""
            if text.contains("http") || text.contains("www.") {
                return Reply.json(["error": "承認されるまではリンクを送れません", "code": "requestUrl"], status: 400)
            }
            var message: [String: Any] = ["id": (json["id"] as? String) ?? "preview-dm-sent", "from": me, "mine": true,
                                          "text": text, "t": ServerDate.string(now, fractionalSeconds: true)]
            // 会話の「＋」から送った写真（2026-12-11・札 #875）。本物と同じく写真の通として返す（札の絵は無い＝「写真を送りました」）
            if let photoId = json["photoId"] as? String, !photoId.isEmpty {
                message["photoId"] = photoId
                message["photoOnly"] = text.isEmpty
                message["photo"] = ["id": photoId, "state": "live"] as [String: Any]
            }
            // 会話の「＋」から送った旅行プラン（2026-12-25・札 #877）。題は文の「」の中から取る（見本はプランを持たない）
            if let planId = json["tripPlanId"] as? String, !planId.isEmpty {
                let quoted = text.split(separator: "「", maxSplits: 1).last?.split(separator: "」").first.map(String.init)
                message["tripPlanId"] = planId
                message["tripPlan"] = ["id": planId, "state": "live", "title": quoted ?? "旅行プラン"] as [String: Any]
            }
            // まだ会話の無い相手（新しいメッセージ・プロフィールから）への1通目は、承認待ち（`pending`）
            let known = dmPeers.indices.contains { conv($0) == parts[1] }
            return Reply.json(["success": true, "conversationId": parts[1], "state": known ? "inbox" : "pending",
                               "message": message])
        case ("PUT", 3), ("POST", 3), ("DELETE", 2), ("DELETE", 3):
            return Reply.json(["ok": true, "success": true])
        default:
            return nil
        }
    }

    /// 見本のストーリーの一覧（`GET /stories` の形）。**公開の新着の作者ごとに1本**（先頭の人は2本・輪の切れ目を
    /// 見せる）と、自分にも1本。写真は公開の写真の `src` をそのまま使う（新しく画像を置かない）。
    /// 作者の顔の輪・人のページの輪を UI テストで撮るため——どの写真を開いても、その作者に輪が出る
    /// - Parameter sharedStory: 1人目の2本目に**紹介した写真**（その人の写真）を付ける（札 #541・`-JPPreviewSharedStory`）
    static func previewStories(feed: [[String: Any]], me: String, now: Date, sharedStory: Bool = false) -> [[String: Any]] {
        let created = ServerDate.string(now.addingTimeInterval(-3600))
        let expires = ServerDate.string(now.addingTimeInterval(23 * 3600))
        var seen = Set<String>()
        var out: [[String: Any]] = []
        func story(_ id: String, src: String, user: String, name: Any?) -> [String: Any] {
            var row: [String: Any] = ["id": id, "src": src, "userId": user, "createdAt": created, "expiresAt": expires]
            if let name = name as? String, !name.isEmpty { row["displayName"] = name }
            return row
        }
        for photo in feed {
            guard let src = photo["src"] as? String,
                  let user = (photo["userId"] as? String) ?? (photo["uploadedBy"] as? String),
                  user != me, seen.insert(user).inserted, seen.count <= 8 else { continue }
            // 人のストーリーには曲と「札を焼き込んだ」印を付ける（名前の下の ♪ の行・長い曲名は流れる・2026-10-28）
            var row = story("preview-story-\(seen.count)", src: src, user: user, name: photo["displayName"])
            row["song"] = previewStorySong(demo: StoreDemo.isOn)
            row["songOnPhoto"] = true
            out.append(row)
            if seen.count == 1 {
                var second = story("preview-story-\(seen.count)b", src: src, user: user, name: photo["displayName"])
                if sharedStory, let photoId = photo["id"] as? String {
                    second["sharedPhotoId"] = photoId
                    // 長い方の秒数にする。既定だと、遅い Mac では「写真を見る」を見つけてから押すまでに次へ送られる（run 52056160280）
                    second["durationSec"] = 15
                }
                out.append(second)
            }
        }
        if let src = feed.first?["src"] as? String {
            out.insert(story("preview-story-me", src: src, user: me, name: nil), at: 0)
        }
        return out
    }

    /// 見本のストーリーの曲（長い曲名・見る画面の名前の下の行が横に流れるのを撮る）。試聴は鳴らなくてよい
    /// App Store の見本（`StoreDemo`）では場所を言わない曲名（`StoreDemo.songTitle`）
    static func previewStorySong(demo: Bool) -> [String: Any] {
        [
            "title": demo ? (StoreDemo.songTitle ?? "") : "夜明けの港で聴くバラード（Long Version）", "artist": "Journey Photo Band",
            "previewUrl": "https://audio-ssl.itunes.apple.com/preview.m4a",
        ]
    }

    /// 公開の新着（鍵なしで読む・見本の答え手を通さない）。読めなければ空（ストーリーが並ばないだけ）
    static func readPublicFeed() async -> [[String: Any]] {
        var parts = URLComponents(url: AppConfig.userAPIBaseURL.appendingPathComponent("feed"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "limit", value: "30")]
        guard let url = parts?.url,
              let (data, response) = try? await plainSession.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        return object["items"] as? [[String: Any]] ?? []
    }

    /// 押す前の公開のいいね数。1回だけ本物を読んで覚える（読めなければ nil・数を出さない）
    private static func knownBase(_ id: String, store: Store, publicLikes: (String) async -> Int?) async -> Int? {
        if let known = store.with({ $0.baseLikes(id) }) { return known }
        guard let read = await publicLikes(id) else { return nil }
        store.with { $0.setBase(id, read) }
        return store.with { $0.baseLikes(id) }
    }

    /// 本物の公開のいいね数（鍵なしで読む・見本の答え手を通さない別の URLSession）
    static func readPublicLikes(_ photoId: String) async -> Int? {
        struct Count: Decodable { let likes: Int }
        let url = AppConfig.userAPIBaseURL.appendingPathComponent("photos").appendingPathComponent(photoId)
            .appendingPathComponent("like")
        guard let (data, response) = try? await plainSession.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONDecoder().decode(Count.self, from: data))?.likes
    }

    /// 見本の答え手が本物の公開の口（`/feed`・いいね数）を読むときの待ちの上限（秒）。
    ///
    /// 2026-11-26 判断（run 1859）: 前は既定（60秒）のままで、見本のストーリーの一覧（`GET /stories`）が
    /// 公開の新着を読み終えるまで答えなかった。staging の口が遅い回は、アプリの待ち（`APIClient.requestTimeout`
    /// 20秒）が切れるまでホームのストーリーの行が読み込み中のままで（`StoriesRow.lead`）、
    /// UI テストが自分の輪を 20 秒待って落ちた。見本の答えは本物の公開の口が遅くても早く返す（読めなければ空の一覧）
    static let publicReadTimeout: TimeInterval = 6

    private static let plainSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = publicReadTimeout
        config.timeoutIntervalForResource = publicReadTimeout
        return URLSession(configuration: StoreDemo.guarded(config))
    }()

    /// 送られた本文（`httpBody`、無ければ流れから読む）
    static func body(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
#else
    // Release: 何も差し替えない（見本の答え手・見本の認証・見本のメールとパスワードの中身は入れない）
    static var tokenProvider: TokenProviding? { nil }
    static var session: URLSession? { nil }
    static var transfer: PhotoTransfer? { nil }
    static var authGateway: AuthStoreGateway? { nil }
#endif
}

#if DEBUG
/// 見本の通信の答え手（`PreviewBackend`）。見本の鍵・見本の置き場の要求だけを引き受ける
final class PreviewBackendProtocol: URLProtocol {

    private var work: Task<Void, Never>?
    /// 止められた（`stopLoading`）。読み書きは `startLoading` を受けたスレッドだけ
    private var stopped = false

    override class func canInit(with request: URLRequest) -> Bool { PreviewBackend.handles(request) }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    /// 🔴 **`client` は `startLoading` を受けたスレッドからだけ呼ぶ**（2026-10-22 確かめ役の指摘・`URLProtocol` の決まり）。
    /// 答えを作るのは `Task`（公開のいいね数を読みに行く）なので、できた答えはそのスレッドの run loop へ戻して返す
    override func startLoading() {
        let request = self.request
        let body = PreviewBackend.body(of: request)
        let home = HomeLoop.current()
        let demo = StoreDemo.isOn
        let owner = WeakOwner(self)
        work = Task {
            guard let url = request.url else { return }
            let reply = await PreviewBackend.respond(to: request, body: body, demo: demo,
                                                     userAPIPath: AppConfig.userAPIBaseURL.path,
                                                     hosts: demo ? StoreDemo.Hosts.current : nil)
            home.perform { owner.value?.deliver(reply, url: url) }
        }
    }

    /// 答えを作る仕事へ自分を弱く渡す箱（2026-11-25 判断・Swift 6）。URLProtocol は Sendable と書かれていないが、
    /// 箱が持つのは作ったときに入れた弱い参照だけで、中を読むのは `startLoading` を受けた糸（`HomeLoop` で戻した所）だけ。
    /// `stopped`・`client` もその糸でしか触らない（上の注記）ので @unchecked Sendable
    private final class WeakOwner: @unchecked Sendable {
        weak var value: PreviewBackendProtocol?
        init(_ value: PreviewBackendProtocol) { self.value = value }
    }

    private func deliver(_ reply: PreviewBackend.Reply, url: URL) {
        guard !stopped, let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                                       headerFields: ["Content-Type": reply.contentType]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        stopped = true
        work?.cancel()
    }

    /// `startLoading` を受けたスレッドの run loop。そこへ仕事を戻す
    private struct HomeLoop: @unchecked Sendable {
        #if canImport(Darwin)
        let loop: CFRunLoop
        static func current() -> HomeLoop { HomeLoop(loop: CFRunLoopGetCurrent()) }
        func perform(_ block: @escaping () -> Void) {
            CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue, block)
            CFRunLoopWakeUp(loop)
        }
        #else
        // Linux の試験はこの答え手を URLSession に通さない（`reply` を直に呼ぶ）。形だけ持つ
        static func current() -> HomeLoop { HomeLoop() }
        func perform(_ block: @escaping () -> Void) { block() }
        #endif
    }
}
#endif

extension APIClient {
    /// アプリの API の口（Cognito の鍵）。`AppEnvironment` を受け取れない所（画面の init・通知）が使う。
    /// UI テストの見本の通信（`PreviewBackend`・Debug のみ）のときだけ、鍵と URLSession を端末の中の答え手へ向ける
    /// （2026-10-22 判断: 写真の詳細・投稿・マイページ・通知が各自 `CognitoTokenProvider` で作っていたので、1か所に寄せた）
    ///
    /// `baseURL` は既定がユーザー API。管理 API の口（`AppEnvironment.adminPhotos`・2026-12-18）は根だけ替えて同じ組み立てを使う。
    /// `tokenProvider` を渡すのは `AppEnvironment` だけ（試験が差し替えた鍵をそのまま使う）
    static func app(baseURL: URL = AppConfig.userAPIBaseURL, tokenProvider: TokenProviding? = nil) -> APIClient {
        APIClient(baseURL: baseURL,
                  tokenProvider: tokenProvider ?? PreviewBackend.tokenProvider ?? CognitoTokenProvider(),
                  session: PreviewBackend.session,
                  limiter: RequestLimiter.shared, writeLimiter: RequestLimiter.sharedWrites, retryPause: previewRetryPause)
    }

    /// 見本の通信(`PreviewBackend.session` が有るとき)は 503 を「未対応」の答えに使うので、再試行で待たない
    /// (待つと画面写真・UI テストが1秒ずつ延びる)。本番は nil で既定の待ち
    static var previewRetryPause: (@Sendable (TimeInterval) async -> Void)? {
        guard PreviewBackend.session != nil else { return nil }
        return { @Sendable _ in }
    }
}

extension UploadService {
    /// アプリの投稿の口（本体は背景の転送）。UI テストの見本の通信のときだけ、本体を端末の中の答え手へ直に渡す
    static func app(api: APIClient) -> UploadService {
        PreviewBackend.transfer.map { UploadService(api: api, transfer: $0) } ?? UploadService(api: api)
    }
}
