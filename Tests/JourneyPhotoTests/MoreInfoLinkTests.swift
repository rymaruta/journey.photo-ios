import XCTest
@testable import JourneyPhoto

/// 長い説明の移し先（2026-12-10 owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」「いいよ、両方進めて」）。
///
/// - 「くわしく ›」（`MoreInfoLink`）が、ポリシーの正しい節（`#section-<番号>`）と使い方の正しい頁を開く
/// - 縮めた画面にも、画面に残すべき開示の要点が残っている（審査 1.2、2.5.4、5.1.1(iv)、運営に届く物、出典など）
final class MoreInfoLinkTests: XCTestCase {

    override func setUp() {
        super.setUp()
        AppConfig.testOverrides = ["JPSiteBaseURL": "https://example.test"]
    }

    override func tearDown() {
        AppConfig.testOverrides = nil
        super.tearDown()
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/" + path), encoding: .utf8)
        // 注記（`//`）の中は数えない
        return text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    // MARK: - 行き先の URL

    func testPrivacySectionURL() {
        let url = MoreInfo.privacy(section: 5).url
        XCTAssertEqual(url.host, "example.test")
        XCTAssertEqual(url.path, "/privacy")
        XCTAssertEqual(url.fragment, "section-5")
        XCTAssertEqual(url.absoluteString, "https://example.test/privacy#section-5")
        XCTAssertEqual(LegalConsent.privacyURL(section: 9).absoluteString, "https://example.test/privacy#section-9")
        // 節の名前の決まり（Web の `Section` の見出し: 3 写真の位置情報、5 機能ごとの情報の扱い）
        XCTAssertEqual(MoreInfo.privacyLocation.url.fragment, "section-3")
        XCTAssertEqual(MoreInfo.privacyFeatures.url.fragment, "section-5")
    }

    func testHelpPageURL() {
        XCTAssertEqual(MoreInfo.help(page: "post").url.absoluteString, "https://example.test/help/post")
        XCTAssertEqual(MoreInfo.help(page: "messages").url.path, "/help/messages")
        XCTAssertEqual(MoreInfo.help(page: nil).url.absoluteString, "https://example.test/help")
        XCTAssertNil(MoreInfo.help(page: "pass").url.fragment)
    }

    /// 画面ごとの行き先。使い方の頁は、Web の台帳にある slug だけ（`AskHelpPages` は Web の台帳の写し）
    func testEachScreenPointsAtTheRightPlace() {
        // すれちがい（オンにする前）と端末の写真から旅 → ポリシー5節
        XCTAssertEqual(PassPrivacyText.introMoreInfo.url.fragment, "section-5")
        XCTAssertEqual(DeviceTripText.introMoreInfo.url.fragment, "section-5")
        // 下書き → 使い方「写真の投稿のしかた」
        XCTAssertEqual(DraftsText.moreInfo.url.path, "/help/post")
        // 旅行プランの頁はまだ無いので目次
        XCTAssertEqual(TripDraft.explanationMoreInfo.url.path, "/help")
        let slugs = Set(AskHelpPages.all.map(\.slug))
        for page in ["post", "messages", "pass"] {
            XCTAssertTrue(slugs.contains(page), "使い方に無い頁へ飛ぶ: \(page)")
        }
    }

    /// 縮めた画面が「くわしく ›」を置いている（消すと落ちる）
    func testScreensWireTheLink() throws {
        let wiring: [(String, String)] = [
            ("Features/Pass/PassSettingsView.swift", "MoreInfoLink(PassPrivacyText.introMoreInfo)"),
            ("Features/Upload/UploadView.swift", "MoreInfoLink(.privacyLocation)"),
            ("Features/Stories/StoryPlaceSheet.swift", "MoreInfoLink(.privacyLocation)"),
            ("Features/Trips/DeviceTripShelf.swift", "MoreInfoLink(DeviceTripText.introMoreInfo)"),
            ("Features/Trips/LibraryTripFlowView.swift", "MoreInfoLink(DeviceTripText.introMoreInfo)"),
            ("Features/Drafts/DraftsView.swift", "MoreInfoLink(DraftsText.moreInfo)"),
            ("Features/Messages/DMRequestsView.swift", "MoreInfoLink(.help(page: \"messages\"))"),
            ("Features/Trips/TripCreateView.swift", "MoreInfoLink(TripDraft.explanationMoreInfo)"),
            ("Features/Pass/PassCardPickView.swift", "MoreInfoLink(.help(page: \"pass\"))"),
        ]
        for (path, call) in wiring {
            XCTAssertTrue(try source(path).contains(call), "\(path) に「くわしく」が無い")
        }
    }

    /// 開き方は今の開き方に合わせる: ポリシーは Safari（`openURL`・規約の行の `Link` と同じ）、使い方はアプリの中の Safari
    func testOpensLikeTheExistingLinks() throws {
        let link = try source("Features/Common/MoreInfoLink.swift")
        XCTAssertTrue(link.contains("case .privacy: openURL(destination.url)"))
        XCTAssertTrue(link.contains("case .help: showHelp = true"))
        XCTAssertTrue(link.contains("InAppSafariView(url: destination.url)"))
        XCTAssertTrue(link.contains(".frame(minHeight: WebTheme.minTapTarget"), "押せる高さが 44pt に足りない")
    }

    /// 字は中黒で区切らない（CLAUDE.md）
    func testLabels() {
        XCTAssertEqual(MoreInfo.privacyFeatures.label, L("くわしくはプライバシーポリシー", "More in the Privacy Policy"))
        XCTAssertEqual(MoreInfo.help(page: "post").label, L("くわしく", "Learn more"))
        for text in [MoreInfo.privacyFeatures.label, MoreInfo.help(page: nil).label] {
            XCTAssertFalse(text.contains("・") || text.contains("·"), text)
        }
    }

    // MARK: - 画面に残す開示（縮めても消さない）

    /// 審査 1.2: いやがらせを許さない決まりと、押すと何に同意するか
    func testLegalGateKeepsReviewDisclosures() {
        XCTAssertTrue(LegalGateText.zeroTolerance.contains(L("一切許しません", "zero tolerance")))
        XCTAssertTrue(LegalGateText.agreeNote.contains(L("利用規約とプライバシーポリシーに同意", "Terms of Use (EULA) and the Privacy Policy")))
        XCTAssertTrue(LegalGateText.howToReport.contains(L("通報とブロック", "report or block")))
    }

    /// 審査 5.1.1(iv) と 2.5.4: Bluetooth を使うこと、アプリを閉じていても交換すること。暗号化していない、ブロックした人にも届く
    func testPassIntroKeepsBluetoothDisclosures() {
        let points = PassPrivacyText.introPoints.map(\.text)
        let all = points.joined()
        XCTAssertTrue(all.contains(L("Bluetooth を使います", "uses Bluetooth")))
        XCTAssertTrue(points.contains(L(PassPrivacyText.backgroundUse.ja, PassPrivacyText.backgroundUse.en)))
        XCTAssertTrue(PassPrivacyText.backgroundUse.ja.contains("アプリを閉じていても"))
        XCTAssertTrue(all.contains(L("暗号化していません", "Nothing is encrypted")))
        XCTAssertTrue(all.contains(L("ブロックした人にも", "people you blocked")))
        XCTAssertTrue(PassPrivacyText.introNote.contains(L("Bluetooth の使用を尋ねます", "ask to use Bluetooth")))
        XCTAssertTrue(PassPrivacyText.introNote.contains(L("オフにできます", "turn it off")))
        XCTAssertEqual(points.count, 4)
    }

    /// 撮影地の位置を送るかどうかの一言（投稿とストーリー）
    func testLocationLinesStay() {
        XCTAssertTrue(UploadDetails.uploadLocationToggleNote(attaches: true).contains(L("約1km", "1 km")))
        XCTAssertTrue(UploadDetails.uploadLocationToggleNote(attaches: false).contains(L("写真の位置は送らず", "isn't sent")))
        XCTAssertTrue(UploadDetails.metadataNote.contains(L("撮影情報は端末で取り除いて", "removed on your device")))
        XCTAssertTrue(StoryLocationText.placeEditorNote(attaches: true).contains(L("位置も送ることがあります", "may also send")))
        XCTAssertTrue(StoryLocationText.placeEditorNote(attaches: false).contains(L("写真の位置は送りません", "isn't sent")))
    }

    /// 写真の許可の前: 端末の中だけで読み、送らない。Apple の地図に大まかな位置を渡す
    func testDeviceTripsKeepThePromise() {
        XCTAssertTrue(DeviceTripText.introPrivacy.contains(L("送りません", "never uploaded")))
        XCTAssertTrue(DeviceTripText.introPlaceNames.contains(L("Apple の地図", "Apple Maps")))
        XCTAssertTrue(DeviceTripText.introLimited.contains(L("一部の写真", "some photos")))
    }

    /// 運営に届く物（メッセージの通報、AI の答えの報告）、AI の答えの注意、観光スポットの写真の出典
    func testOperatorAndCreditLinesStay() throws {
        let report = try source("Features/Social/ReportSheet.swift")
        XCTAssertTrue(report.contains("会話の直近のやりとりが運営に届きます。相手には知らされません。"))
        XCTAssertTrue(AIAnswerReport.dialogMessage.contains(L("運営に送ります", "sent to our team")))
        XCTAssertTrue(AskText.disclaimer.contains(L("間違えることがあります", "can be wrong")))
        XCTAssertTrue(HomeSpotShelf.note.contains(L("出典", "Credits")))
    }

    /// 旅行プランと旅の記録: 入っていないもの、実際の道のりではないことは言う。下書きは端末にだけ残ること
    func testHonestyLinesStay() {
        XCTAssertTrue(TripDraft.explanation.contains(L("移動時間は入っていません", "Travel time isn't included")))
        XCTAssertTrue(ProfileTravelRecord.distanceNote(isMine: true).contains(L("実際の道のりではありません", "Not the route")))
        let facts = DraftsText.facts(count: 3, megabytes: 42).map(\.text)
        XCTAssertEqual(facts.count, 3)
        XCTAssertTrue(facts[0].contains(L("この iPhone にだけ", "this iPhone only")))
        XCTAssertTrue(facts[2].contains(L("いま3件、42 MB", "Now 3, 42 MB")))
    }

    /// 移した細かい点が画面に残っていない（縮めたことを守る）
    func testMovedDetailsAreGone() {
        let pass = PassPrivacyText.introPoints.map(\.text).joined()
        for moved in ["居住地の都道府県", "15時ごろ", "分に1回まで"] {
            XCTAssertFalse(pass.contains(moved), "すれちがいの説明に移した点が残っている: \(moved)")
        }
        XCTAssertFalse(LegalGateText.howToReport.contains("EXIF"))
        XCTAssertFalse(TripDraft.explanation.contains("時間帯の案内"))
        XCTAssertFalse(ProfileTravelRecord.countriesNote(isMine: true).contains("推測"))
        XCTAssertFalse(CoverOfferText.footnote(.firstPost).contains("また聞きます"))
    }
}
