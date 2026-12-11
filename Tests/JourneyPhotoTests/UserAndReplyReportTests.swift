import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 人（プロフィール）とストーリーへの返信の通報（2026-12-07・札 #782・審査ガイドライン 1.2）。
///
/// 前はどちらもメールのアプリを開いていた。写真の通報と同じアプリの中のシート（`ReportSheet`）で送る。
/// 見張ること:
///  - 人の通報は `POST /users/{id}/report`、返信の通報は `POST /stories/{id}/replies/{replyId}/report` に
///    写真の通報と同じ `{reason, note}` で送る
///  - 返信の「…」の通報は、送り先（ストーリーと返信の id）が分かる、本文のある、ほかの人の返信にだけ出す
///  - 新しい口がまだ本番に無い間（道の無い 404）は、相手が消えたように言わず、「もう一度試す」を出す
///  - メールへ飛ぶ道（`mailto:`）が残っていない
final class UserAndReplyReportTests: XCTestCase {

    private static let userId = "99999999-8888-4777-8666-555555555555"
    private static let storyId = "story-11111111"
    private static let replyId = "aaaaaaaa-0000-4000-8000-000000000001"

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: config)
        StubProtocol.reset()
    }

    override func tearDown() {
        StubProtocol.reset()
        super.tearDown()
    }

    private func service() -> ModerationService {
        ModerationService(api: APIClient(baseURL: URL(string: "https://api.example.test")!,
                                         tokenProvider: StubTokenProvider(token: "t"), session: session,
                                         retryPause: { _ in }))
    }

    private func lastJSON() throws -> [String: Any] {
        let body = try XCTUnwrap(StubProtocol.lastBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    // MARK: - 送り先の形

    func testUserReportPostsToUsersRoute() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().report(userId: Self.userId, reason: .harassment, note: " 何度も ")
        XCTAssertEqual(StubProtocol.requests.last, "POST /users/\(Self.userId)/report")
        let json = try lastJSON()
        XCTAssertEqual(json["reason"] as? String, "harassment")
        XCTAssertEqual(json["note"] as? String, "何度も")
    }

    func testReplyReportPostsToReplyRoute() async throws {
        StubProtocol.respond(status: 200, body: #"{"success":true}"#)
        try await service().report(storyId: Self.storyId, replyId: Self.replyId, reason: .spam, note: "  ")
        XCTAssertEqual(StubProtocol.requests.last, "POST /stories/\(Self.storyId)/replies/\(Self.replyId)/report")
        let json = try lastJSON()
        XCTAssertEqual(json["reason"] as? String, "spam")
        XCTAssertNil(json["note"] as? String, "空の補足を送っている")
    }

    /// パスに入れられない id は要求を出さない
    func testRejectsUnsafeIds() async {
        do {
            try await service().report(userId: "../user/account", reason: .spam, note: nil)
            XCTFail("危ない id で要求を出した")
        } catch {}
        do {
            try await service().report(storyId: Self.storyId, replyId: "a/b", reason: .spam, note: nil)
            XCTFail("危ない id で要求を出した")
        } catch {}
        XCTAssertTrue(StubProtocol.requests.isEmpty)
    }

    // MARK: - 失敗したとき

    /// 新しい口がまだ本番に無い（API Gateway の `{"message":"Not Found"}`）。落ちずに文を返し、相手が消えたとは言わない
    func testMissingRouteSaysTryAgainLater() async throws {
        StubProtocol.respond(status: 404, body: #"{"message":"Not Found"}"#)
        do {
            try await service().report(userId: Self.userId, reason: .spam, note: nil)
            XCTFail("404 を成功として扱った")
        } catch {
            let text = ReportSheet.failureText(error)
            XCTAssertTrue(text.contains("もう一度"), text)
            XCTAssertFalse(text.contains("見つかりませんでした"), "道が無いだけなのに、相手が消えたように言っている")
        }
    }

    /// サーバーが理由を書いた 404（居ない人・退会した人）は、その文のまま
    func testServerTextIsShownForRealNotFound() {
        let error = APIError.server(status: 404, message: "ユーザーが見つかりません")
        XCTAssertEqual(ReportSheet.failureText(error), error.errorDescription)
        XCTAssertFalse(error.isMissingRoute)
    }

    /// 送れなかった後は「もう一度試す」。受け付けた後（ブロックだけ落ちた）は「閉じる」
    func testButtonTitleOffersRetryAfterFailure() {
        XCTAssertEqual(ReportSheet.buttonTitle(done: false, failed: false), Labels.Common.report)
        XCTAssertEqual(ReportSheet.buttonTitle(done: false, failed: true), Labels.Common.retry)
        XCTAssertEqual(ReportSheet.buttonTitle(done: true, failed: true), Labels.Common.close)
    }

    // MARK: - 返信の「…」

    private func reply(id: String? = "r1", uid: String? = "u2", text: String? = "ひどい", deleted: Bool? = nil) -> StoryReply {
        StoryReply(rawId: id, uid: uid, name: "相手", text: text, emoji: nil, t: nil, deleted: deleted)
    }

    func testReplyReportNeedsServerIdsAndText() {
        XCTAssertTrue(StoryReplyActions(reply(), me: "me", storyId: "s1").report)
        XCTAssertFalse(StoryReplyActions(reply(), me: "me", storyId: nil).report, "送り先のストーリーが分からないのに出している")
        XCTAssertFalse(StoryReplyActions(reply(id: nil), me: "me", storyId: "s1").report, "返信の id が無いのに出している")
        XCTAssertFalse(StoryReplyActions(reply(text: nil), me: "me", storyId: "s1").report, "本文の無い返信に出している")
        XCTAssertFalse(StoryReplyActions(reply(uid: "me"), me: "me", storyId: "s1").report, "自分の返信に出している")
    }

    func testReplyReportTargetCarriesWhichReply() throws {
        let target = try XCTUnwrap(StoryReplyActions.reportTarget(reply(), storyId: "s1"))
        XCTAssertEqual(target, ReportSheet.StoryReplyReport(storyId: "s1", replyId: "r1", authorName: "相手", text: "ひどい"))
        let gone = try XCTUnwrap(StoryReplyActions.reportTarget(reply(deleted: true), storyId: "s1"))
        XCTAssertEqual(gone.authorName, Labels.Common.deletedUser, "退会した人の名前を出している")
    }

    // MARK: - 画面の結び

    private func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// 人のページの「…」の通報は、写真の通報と同じシートを開く（メールへ飛ばない）
    func testProfileMenuOpensReportSheet() throws {
        let source = try code("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        XCTAssertTrue(source.contains("Button { showReport = true }"))
        XCTAssertTrue(source.contains("ReportSheet(photoId: \"\", ownerId: userId,"))
        XCTAssertFalse(source.contains("openURL"), "メールのアプリを開く道が残っている")
    }

    /// 返信の「…」の通報は、写真の通報と同じシートを開く（メールへ飛ばない）
    func testReplyMenuOpensReportSheet() throws {
        let source = try code("Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift")
        XCTAssertTrue(source.contains("Button { reportTarget = item }"))
        XCTAssertTrue(source.contains("ReportSheet(photoId: \"\", ownerId: reply.profileUserId, storyReply: report"))
        XCTAssertFalse(source.contains("openURL"), "メールのアプリを開く道が残っている")
    }

    /// シートは人と返信を、それぞれの口へ送る
    func testReportSheetSendsUserAndReplyReports() throws {
        let sheet = try code("Sources/JourneyPhoto/Features/Social/ReportSheet.swift")
        XCTAssertTrue(sheet.contains("environment.moderation.report(userId: user.userId, reason: reason, note: note)"))
        XCTAssertTrue(sheet.contains("environment.moderation.report(storyId: storyReply.storyId, replyId: storyReply.replyId,"))
        XCTAssertTrue(sheet.contains("errorMessage = Self.failureText(error)"))
    }

    /// 通報でメールを開く道は、もうどこにも無い
    // MARK: - 何が運営に届くかの一行（2026-12-10・札 #850）

    /// 人と返信の通報にも、DM とグループと同じ形の一行（何が届くか・相手に知らされないこと）を出す
    @MainActor
    func testUserAndReplyReportsTellWhatIsSent() {
        let user = ReportSheet(photoId: "", ownerId: Self.userId, user: .init(userId: Self.userId, name: "旅人"))
        let reply = ReportSheet(photoId: "", ownerId: Self.userId,
                                storyReply: .init(storyId: Self.storyId, replyId: Self.replyId, authorName: "旅人", text: "いやな返信"))
        XCTAssertEqual(user.scope, .profile)
        XCTAssertEqual(reply.scope, .reply)
        XCTAssertEqual(ReportSheet.scopeText(.profile, language: "ja"), "この人のプロフィールの内容が運営に届きます。相手には知らされません。")
        XCTAssertEqual(ReportSheet.scopeText(.reply, language: "ja"), "この返信の内容が運営に届きます。相手には知らされません。")
        XCTAssertEqual(ReportSheet.scopeText(.profile, language: "en"), "This person's profile is sent to our team. They won't be told.")
        XCTAssertEqual(ReportSheet.scopeText(.reply, language: "en"), "This reply is sent to our team. They won't be told.")
    }

    /// 形と言葉を会話の通報とそろえる（「…が運営に届きます。相手には知らされません。」・英語は "… sent to our team. They won't be told."）。
    /// 写真の通報には出さない（届くのは写真そのもので、言うことが無い）
    @MainActor
    func testScopeLinesShareOneShape() {
        for scope: ReportSheet.Scope in [.message, .chat, .profile, .reply] {
            let ja = ReportSheet.scopeText(scope, language: "ja")
            let en = ReportSheet.scopeText(scope, language: "en")
            XCTAssertTrue(ja.hasSuffix("が運営に届きます。相手には知らされません。"), ja)
            XCTAssertTrue(en.hasSuffix(" sent to our team. They won't be told."), en)
            XCTAssertFalse(ja.contains("・"), ja)
        }
        XCTAssertEqual(ReportSheet.scopeText(.chat, language: "ja"), "この会話の直近のやりとりが運営に届きます。相手には知らされません。")
        XCTAssertNil(ReportSheet(photoId: "p1", ownerId: Self.userId).scope)
        XCTAssertEqual(ReportSheet(photoId: "", ownerId: Self.userId, conversation: .init(id: "c", name: "旅人")).scope, .chat)
    }

    func testNoMailtoReportRemains() throws {
        for path in ["Sources/JourneyPhoto/Services/ModerationService.swift",
                     "Sources/JourneyPhoto/Features/Profile/UserProfileView.swift",
                     "Sources/JourneyPhoto/Features/Stories/StoryRepliesSheet.swift"] {
            XCTAssertFalse(try code(path).contains("mailto"), path)
        }
    }
}
