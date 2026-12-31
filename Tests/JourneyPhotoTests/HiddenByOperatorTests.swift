import XCTest
@testable import JourneyPhoto

/// 運営が非公開にした写真（2026-12-30・サーバーの `hiddenByAdmin`）。投稿した人は公開に戻せず、管理者は
/// 本人が隠した物を取り違えない
@MainActor
final class HiddenByOperatorTests: XCTestCase {

    private func photo(_ id: String, _ extra: String = "") throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\",\"userId\":\"owner\",\"createdAt\":\"2026-12-18T00:00:00.000Z\"\(extra)}".utf8))
    }

    private static let mark = #","published":false,"hiddenByAdmin":true"#

    // MARK: - 読み取り

    /// 印の無い答え（今までのサーバー）と、形の違う値は、印なし。行も落とさない
    func testMarkIsOptionalAndNeverDropsTheRow() throws {
        XCTAssertTrue(try photo("a", Self.mark).isHiddenByAdmin)
        XCTAssertFalse(try photo("a", #","published":false"#).isHiddenByAdmin)
        XCTAssertFalse(try photo("a", #","published":false,"hiddenByAdmin":"yes""#).isHiddenByAdmin)
        XCTAssertFalse(try photo("a", #","published":true,"hiddenByAdmin":true"#).isHiddenByAdmin)
    }

    /// 断りは `code` で見分け、どの言語でも同じ意味の文を出す
    func testRefusalIsReadFromTheCode() {
        let body = Data(#"{"error":"何かの文","code":"HIDDEN_BY_ADMIN"}"#.utf8)
        let error = APIError.server(status: 403, message: APIClient.failureMessage(from: body))
        XCTAssertTrue(error.isHiddenByAdmin)
        XCTAssertEqual(error.description(language: "ja"), "運営が非公開にしました。お問い合わせください")
        XCTAssertFalse(APIError.containsJapanese(error.description(language: "en")))
        XCTAssertTrue(error.description(language: "en").contains("contact us"))
        XCTAssertFalse(APIError.server(status: 403, message: "上限です").isHiddenByAdmin)
    }

    // MARK: - 投稿した人の編集

    /// 公開と公開範囲は何を選んでいても送らず、直した題は送る（断られたあとの保存も同じ形）
    func testVisibilityIsNeverSentButTheTitleIs() throws {
        let hidden = try photo("a", #","title":"前の題""# + Self.mark)
        var fields = EditPhotoChanges.Fields(opening: hidden, posting: true)
        XCTAssertFalse(fields.published, "公開を選んだ形で開いている")
        XCTAssertFalse(EditPhotoChanges.hasChanges(photo: hidden, openedAudience: .everyone, fields: fields))
        fields.title = "新しい題"
        fields.published = true
        fields.audience = .followers
        let patch = EditPhotoChanges.patch(photo: hidden, openedAudience: .everyone, fields: fields)
        XCTAssertEqual(patch.title, .plain("新しい題"))
        XCTAssertNil(patch.published)
        XCTAssertNil(patch.audience)
    }

    /// 同じ投稿に印のある写真が混じるとき、開いた写真の公開を一緒に入れない（その写真だけ断られて途中で止まる）
    func testPublishingThePostSkipsAPhotoTheOperatorHid() throws {
        let opened = try photo("a", #","published":false"#)
        let others = [try photo("b", Self.mark), try photo("c", #","published":false"#)]
        var fields = EditPhotoChanges.Fields(opening: opened)
        fields.published = true
        fields.title = "題"
        let jobs = EditPhotoChanges.jobs(photo: opened, openedAudience: .everyone, fields: fields, others: others)
        XCTAssertEqual(jobs.map(\.patch.published), [true, nil, nil])
        XCTAssertEqual(jobs.map { $0.patch.title != nil }, [true, true, true])
    }

    /// 断られた写真は、公開だけを外して続きを送る
    func testDroppingVisibilityKeepsTheRest() throws {
        var patch = PhotoPatch()
        patch.published = true
        patch.audience = "followers"
        XCTAssertTrue(EditPhotoChanges.Job(photo: try photo("a"), patch: patch).withoutVisibility().patch.isEmpty)
        patch.title = .plain("題")
        let rest = EditPhotoChanges.Job(photo: try photo("a"), patch: patch).withoutVisibility().patch
        XCTAssertEqual(rest.title, .plain("題"))
        XCTAssertNil(rest.published)
        XCTAssertNil(rest.audience)
    }

    /// 写真の画面でも「公開すると」と言わない
    func testDetailNoticeSaysTheReason() throws {
        let text = PhotoDetailRules.privateCommentNotice
        XCTAssertEqual(PhotoDetailRules.notice(text, for: try photo("a", Self.mark)), APIError.hiddenByAdminText())
        XCTAssertEqual(PhotoDetailRules.notice(text, for: try photo("a", #","published":false"#)), text)
    }

    // MARK: - 管理画面

    /// hidden = 運営の印、draft = 印の無い非公開、open = 公開、own = 自分の非公開
    private func loaded() async throws -> (AdminPhotosModel, FakeAdminService) {
        let photos = [try photo("hidden", Self.mark), try photo("draft", #","published":false"#), try photo("open")]
        let own = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"own","src":"/uploads/own.jpg","userId":"me","published":false}"#.utf8))
        let fake = FakeAdminService(listResult: .success(AdminPhotoBook(photos: photos + [own])))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "hidden.tests.\(UUID().uuidString)"))
        let model = AdminPhotosModel(service: fake, store: AdminDeviceStore(defaults: defaults, userId: "me"), me: "me")
        await model.load()
        return (model, fake)
    }

    func testWordsTellWhoMadeItPrivate() async throws {
        let (model, _) = try await loaded()
        let hidden = try XCTUnwrap(model.row("hidden"))
        let draft = try XCTUnwrap(model.row("draft"))
        XCTAssertEqual(AdminPhotoText.marks(hidden, model.context), ["運営が非公開"])
        XCTAssertEqual(AdminPhotoText.stateLine(hidden), "運営が非公開にしました")
        XCTAssertEqual(AdminPhotoText.stateLine(draft), "本人が非公開にしたか、下書きです")
        XCTAssertTrue(AdminPhotoText.republishMessage(draft).contains("投稿した人が自分で非公開にした写真かもしれません"))
        XCTAssertFalse(AdminPhotoText.republishMessage(hidden).contains("かもしれません"))
        let later = Date(timeIntervalSinceNow: 400 * 86_400)
        XCTAssertFalse(hidden.isStaleDraft(now: later), "運営が隠した写真を古い下書きに数えている")
        XCTAssertTrue(draft.isStaleDraft(now: later))
    }

    /// 本人が隠した物かもしれない写真では「元に戻す」を出さない。運営の印のある写真と自分の写真では出す
    func testUndoAfterRepublishOnlyWhenItWasHiddenByTheOperator() async throws {
        let (model, _) = try await loaded()
        await model.confirmRepublish("draft")
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.text, "公開に戻しました")
        XCTAssertNil(notice.undo, "本人が隠した写真に運営の印が付いてしまう")

        await model.confirmRepublish("hidden")
        XCTAssertEqual(model.row("hidden")?.hiddenByAdmin, false)
        let undo = try XCTUnwrap(model.takeNotice()?.undo)
        let undone = await model.undo(undo)
        XCTAssertTrue(undone)
        XCTAssertEqual(model.row("hidden")?.hiddenByAdmin, true)

        await model.confirmRepublish("own")
        XCTAssertEqual(model.takeNotice()?.undo, .setPublished(["own"], false))
    }

    /// 非公開にすると印が付く。自分の写真には付かない（サーバーと同じ）
    func testHidingMarksOthersPhotosOnly() async throws {
        let (model, _) = try await loaded()
        await model.setPublished("open", false)
        XCTAssertEqual(model.row("open")?.hiddenByAdmin, true)
        await model.setPublished("own", true)
        await model.setPublished("own", false)
        XCTAssertEqual(model.row("own")?.hiddenByAdmin, false)
    }

    /// もう非公開の写真には、公開に戻さず印だけを付ける。失敗のあとの「もう一度」でも「元に戻す」を出さない
    func testMarkingAnAlreadyPrivatePhotoNeverPublishesIt() async throws {
        let (model, fake) = try await loaded()
        fake.writeError = APIError.unreachable
        await model.setPublished("draft", false)
        XCTAssertEqual(model.row("draft")?.hiddenByAdmin, false, "送れなかったのに印が付いている")
        let retry = try XCTUnwrap(model.takeNotice()?.retry)
        fake.writeError = nil
        await model.retry(retry)
        XCTAssertEqual(fake.calls, ["published draft false", "published draft false"])
        XCTAssertEqual(model.row("draft")?.hiddenByAdmin, true)
        let notice = try XCTUnwrap(model.takeNotice())
        XCTAssertEqual(notice.text, AdminPhotoText.hiddenByOperator)
        XCTAssertNil(notice.undo, "「元に戻す」で公開になる")
    }
}
