import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// コメントで @ を打って人を呼ぶ（2026-12-14・札 #901）。読み取りの形、欄の動き、候補、本文の分け方、送る中身
@MainActor
final class CommentMentionTests: XCTestCase {

    private var session: URLSession!

    private func prepare() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
    }

    private func api() -> APIClient {
        APIClient(baseURL: URL(string: "https://api.example.test")!,
                  tokenProvider: StubTokenProvider(token: "t"), session: session)
    }

    private func decode(_ json: String) throws -> PhotoComment {
        try JSONDecoder.api.decode(PhotoComment.self, from: Data(json.utf8))
    }

    private func comment(_ id: String, uid: String, name: String, deleted: Bool? = nil) -> PhotoComment {
        PhotoComment(id: id, uid: uid, name: name, text: "hi", t: nil, deleted: deleted)
    }

    // MARK: - 読み取り

    /// 古いサーバーは空。壊れた1人だけ落とし、コメントは残す
    func testDecodesMentionsLeniently() throws {
        XCTAssertEqual(try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi"}"#).mentions, [])
        let mixed = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"@そら hi","mentions":[{"uid":"u2","name":"そら"},{"uid":3},{"uid":"u4","name":"x","deleted":true}]}"#)
        XCTAssertEqual(mixed.mentions.map(\.uid), ["u2", "u4"])
        XCTAssertEqual(mixed.mentions.last?.deleted, true)
        let broken = try decode(#"{"id":"c1","uid":"u1","name":"a","text":"hi","mentions":"x"}"#)
        XCTAssertEqual(broken.text, "hi")
        XCTAssertEqual(broken.mentions, [])
    }

    // MARK: - 欄

    func testActiveQuery() {
        XCTAssertEqual(CommentMentions.activeQuery(in: "@"), "")
        XCTAssertEqual(CommentMentions.activeQuery(in: "きれい @そ"), "そ")
        XCTAssertEqual(CommentMentions.activeQuery(in: "きれい\n@so"), "so")
        XCTAssertNil(CommentMentions.activeQuery(in: "mail a@b"), "語の途中の @ で候補を出している")
        XCTAssertNil(CommentMentions.activeQuery(in: "@そら きれい"), "打ち終えた後も候補を出している")
        XCTAssertNil(CommentMentions.activeQuery(in: "きれい"))
    }

    func testInsertReplacesTheTypedQuery() {
        XCTAssertEqual(CommentMentions.insert("そら", into: "きれい @そ"), "きれい @そら ")
        XCTAssertEqual(CommentMentions.insert("そら", into: "@"), "@そら ")
        XCTAssertEqual(CommentMentions.insert("そら", into: "きれい"), "きれい @そら ")
    }

    /// 本文から消した人は呼ばない。同じ人は1回、最大5人
    func testKeptDropsRemovedNamesAndCaps() {
        let picks = [CommentMentions.Pick(uid: "u1", name: "そら"), CommentMentions.Pick(uid: "u2", name: "あお"),
                     CommentMentions.Pick(uid: "u1", name: "そら")]
        XCTAssertEqual(CommentMentions.kept(picks, in: "@そら きれい").map(\.uid), ["u1"])
        let many = (1...7).map { CommentMentions.Pick(uid: "u\($0)", name: "n\($0)") }
        let text = many.map { "@\($0.name)" }.joined(separator: " ")
        XCTAssertEqual(CommentMentions.kept(many, in: text).count, CommentMentions.max)
    }

    // MARK: - 候補

    func testCandidatesOrderAndFilters() throws {
        let owner = try JSONDecoder.api.decode(UserProfile.self, from: Data(#"{"userId":"owner","displayName":"みか","username":"mika"}"#.utf8))
        let comments = [comment("c1", uid: "u1", name: "そら"),
                        comment("c2", uid: "me", name: "わたし"),
                        comment("c3", uid: "gone", name: "退会", deleted: true),
                        comment("c4", uid: "noname", name: CommentMentions.serverDefaultName),
                        comment("c5", uid: "u1", name: "そら")]
        let following = [FollowUser(id: "f1", name: "あお", deleted: nil, username: "ao_trip"),
                         FollowUser(id: "u1", name: "そら", deleted: nil),
                         FollowUser(id: "f2", name: nil, deleted: nil),
                         FollowUser(id: "f3", name: "けん", deleted: true)]
        let all = CommentMentions.candidates(query: "", comments: comments, owner: owner, following: following,
                                             me: "me", picked: [])
        XCTAssertEqual(all.map(\.uid), ["u1", "owner", "f1"])
        XCTAssertEqual(all.map(\.reason), [.commenter, .owner, .following])
        XCTAssertEqual(all[0].reasonLabel, L("この写真にコメントした人", "Commented on this photo"))
        // ユーザー名でも当たる
        XCTAssertEqual(CommentMentions.candidates(query: "AO_", comments: comments, owner: owner, following: following,
                                                  me: "me", picked: []).map(\.uid), ["f1"])
        // 選んだ人は出さない。5人選んだら何も出さない
        XCTAssertEqual(CommentMentions.candidates(query: "", comments: comments, owner: owner, following: following,
                                                  me: "me", picked: [.init(uid: "u1", name: "そら")]).map(\.uid), ["owner", "f1"])
        let full = (1...5).map { CommentMentions.Pick(uid: "p\($0)", name: "p\($0)") }
        XCTAssertTrue(CommentMentions.candidates(query: "", comments: comments, owner: owner, following: following,
                                                 me: "me", picked: full).isEmpty)
    }

    /// コメントの名前は書いた時点の写し。名前を変えた人は、フォロー中や持ち主の今の名前で出す
    /// （サーバーは今の名前が本文にある人だけを呼ぶ）
    func testCandidatesUseCurrentNames() {
        let comments = [comment("c1", uid: "u1", name: "けん")]
        let following = [FollowUser(id: "u1", name: "けんじ", deleted: nil)]
        let all = CommentMentions.candidates(query: "", comments: comments, owner: nil, following: following,
                                             me: nil, picked: [])
        XCTAssertEqual(all.map(\.name), ["けんじ"])
        XCTAssertEqual(all.map(\.reason), [.commenter])
    }

    /// 送るとき、本文に `@名前 ` が残っている候補の人も呼ぶ（下書きから本文だけが戻ったとき）。
    /// 名前の途中では当てない（「@そらまめ」で「そら」を呼ばない）
    func testRestoredPicksFromText() {
        let comments = [comment("c1", uid: "u1", name: "そら"), comment("c2", uid: "u3", name: "そらまめ")]
        let following = [FollowUser(id: "u2", name: "あお", deleted: nil)]
        func restored(_ text: String, _ picks: [CommentMentions.Pick] = []) -> [String] {
            CommentMentions.restored(picks, in: text, comments: comments, owner: nil, following: following, me: nil).map(\.uid)
        }
        XCTAssertEqual(restored("@そら きれい"), ["u1"])
        XCTAssertEqual(restored("@そらまめ きれい"), ["u3"])
        XCTAssertEqual(restored("きれい @あお"), ["u2"])
        XCTAssertEqual(restored("@あおい きれい"), [], "名前の途中で当てている")
        XCTAssertEqual(restored("きれい"), [])
        // 選んだ人は先に残す（同じ人を2回入れない）
        XCTAssertEqual(restored("@そら と @あお", [.init(uid: "u2", name: "あお")]), ["u2", "u1"])
    }

    func testCandidatesAreCapped() {
        let following = (1...9).map { FollowUser(id: "f\($0)", name: "n\($0)", deleted: nil) }
        XCTAssertEqual(CommentMentions.candidates(query: "", comments: [], owner: nil, following: following,
                                                  me: nil, picked: []).count, CommentMentions.candidateLimit)
    }

    // MARK: - 本文

    func testSegmentsMatchLongerNamesFirstAndSkipDeleted() {
        let mentions = [PhotoComment.Mention(uid: "a", name: "そら", deleted: nil),
                        PhotoComment.Mention(uid: "b", name: "そらまめ", deleted: nil),
                        PhotoComment.Mention(uid: "c", name: "けん", deleted: true)]
        let parts = CommentMentions.segments("@そらまめ と @そら、@けん も", mentions: mentions)
        XCTAssertEqual(parts, [.init(text: "@そらまめ", uid: "b"), .init(text: " と ", uid: nil),
                               .init(text: "@そら", uid: "a"), .init(text: "、@けん も", uid: nil)])
        XCTAssertEqual(CommentMentions.segments("@そら", mentions: []), [.init(text: "@そら", uid: nil)])
        XCTAssertEqual(CommentMentions.segments("末尾@", mentions: mentions), [.init(text: "末尾@", uid: nil)])
    }

    func testLinkRoundTrip() throws {
        let url = try XCTUnwrap(CommentMentions.link("6f1c2a9e-1111-4222-8333-944455556666"))
        XCTAssertEqual(CommentMentions.uid(from: url), "6f1c2a9e-1111-4222-8333-944455556666")
        XCTAssertNil(CommentMentions.uid(from: URL(string: "https://example.test/user/abc")!))
        XCTAssertNil(CommentMentions.link("../x"))
    }

    // MARK: - 送る

    private func postedBody() throws -> [String: Any] {
        let data = try XCTUnwrap(StubProtocol.lastBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    /// 選んだ人のうち本文に残る人だけを id で送る。送れたら選んだ人も空にする
    func testPostSendsOnlyKeptMentions() async throws {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c9","uid":"tester","name":"me","text":"@そら きれい","mentions":[{"uid":"u1","name":"そら"}]}}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "@そ"
        model.pickMention(.init(uid: "u1", name: "そら", username: nil, reason: .commenter))
        XCTAssertEqual(model.draftComment, "@そら ")
        model.draftComment += "@あ"
        model.pickMention(.init(uid: "u2", name: "あお", username: nil, reason: .following))
        // 「あお」を消してから送る
        model.draftComment = "@そら きれい"
        await model.postComment()
        let body = try postedBody()
        XCTAssertEqual(body["mentions"] as? [String], ["u1"])
        XCTAssertEqual(model.comments.first?.mentions.map(\.uid), ["u1"])
        XCTAssertTrue(model.comment.picks.isEmpty)
        XCTAssertEqual(model.draftComment, "")
    }

    /// 本文が下書きから戻り、選んだ人が空でも、本文の `@名前 ` から呼ぶ人を作り直して送る
    func testPostRebuildsMentionsFromRestoredText() async throws {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c9","uid":"tester","name":"me","text":"@あお きれい"}}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.comment.following = [FollowUser(id: "u2", name: "あお", deleted: nil)]
        model.draftComment = "@あお きれい"
        XCTAssertTrue(model.comment.picks.isEmpty)
        await model.postComment()
        XCTAssertEqual(try postedBody()["mentions"] as? [String], ["u2"])
    }

    /// 誰も呼ばないときは欄ごと送らない（古いサーバーにも同じ形）
    func testPostWithoutMentionsOmitsTheField() async throws {
        prepare()
        StubProtocol.respond(path: "/photos/p1/comments", status: 200,
                             body: #"{"comment":{"id":"c9","uid":"tester","name":"me","text":"きれい"}}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        model.draftComment = "きれい"
        await model.postComment()
        XCTAssertNil(try postedBody()["mentions"])
    }

    /// フォロー中の人は初めて `@` を打ったときの1回だけ読む
    func testFollowingIsLoadedOnce() async throws {
        prepare()
        StubProtocol.respond(path: "/users/tester/following", status: 200,
                             body: #"{"users":[{"id":"f1","name":"あお"}],"total":1}"#)
        let model = PhotoDetailViewModel(photoId: "p1", social: SocialService(api: api()))
        model.setSignedIn(true)
        await model.loadMentionFollowing()
        await model.loadMentionFollowing()
        XCTAssertEqual(StubProtocol.requests.filter { $0.contains("/following") }.count, 1)
        XCTAssertEqual(model.mentionCandidates(query: "あ").map(\.uid), ["f1"])
    }

    // MARK: - 知らせ（`commentmention`）

    /// 呼ばれた知らせ: 種類と文、「コメント」の札、押すとそのコメントの位置へ
    func testMentionNotification() async throws {
        let n = try JSONDecoder.api.decode(AppNotification.self, from: Data(
            #"{"type":"commentmention","photoId":"p2","photoSrc":"https://x/p2.jpg","byId":"u8","byName":"みか","commentId":"c9"}"#.utf8))
        XCTAssertEqual(n.kind, .commentmention, "種類を足し忘れると nil になり、行が出ない")
        XCTAssertEqual(NotificationText.line(for: .init(lead: n, others: 0, unread: false))?.plain,
                       L("みか がコメントであなたをメンションしました", "みか mentioned you in a comment"))
        XCTAssertTrue(NotificationFilter.comment.matches(.commentmention))
        XCTAssertFalse(NotificationFilter.like.matches(.commentmention))

        let model = NotificationsViewModel()
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(#"{"id":"p2","src":"https://x/p2.jpg"}"#.utf8))
        model.setFeedForTesting([photo])
        guard case .comment(let opened, _, let commentId) = model.destination(for: n) else {
            return XCTFail("呼ばれた知らせがコメントの位置へ行かない")
        }
        XCTAssertEqual(opened.id, "p2")
        XCTAssertEqual(commentId, "c9")
    }
}
