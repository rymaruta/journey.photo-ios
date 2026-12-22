import XCTest
@testable import JourneyPhoto
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// サイトのリンクからアプリを開く（札 #545 の第2段・デザインの頁25 案1・2026-12-16）。
/// アプリが受ける形は、サイトの AASA に載せた4つ（写真・人・QR・観光スポット）と同じであること
final class SiteLinkTests: XCTestCase {

    private let base = URL(string: "https://journey-photo.com")!
    private let uid = "a1b2c3d4-0000-4111-8222-333344445555"

    private func parse(_ text: String) -> SiteLink? {
        SiteLink.parse(URL(string: text)!, base: base)
    }

    // MARK: - 読む形

    func testReadsPhoto() {
        XCTAssertEqual(parse("https://journey-photo.com/photo/p_123"), .photo("p_123"))
        XCTAssertEqual(parse("https://www.journey-photo.com/photo/p_123"), .photo("p_123"))
        // サイトの「アプリで開く」が付けるクエリは見ない
        XCTAssertEqual(parse("https://www.journey-photo.com/photo/p_123?app=save"), .photo("p_123"))
    }

    func testReadsPerson() {
        XCTAssertEqual(parse("https://journey-photo.com/users/\(uid)"), .person(uid))
        XCTAssertEqual(parse("https://journey-photo.com/users?id=\(uid)"), .person(uid))
        XCTAssertEqual(parse("https://www.journey-photo.com/users?id=\(uid)&app=save"), .person(uid))
    }

    func testReadsQRPass() {
        XCTAssertEqual(parse("https://journey-photo.com/qr?t=abc_DEF-1"), .pass("abc_DEF-1"))
    }

    func testReadsSpot() {
        XCTAssertEqual(parse("https://journey-photo.com/spots/kiyomizudera"), .spot("kiyomizudera"))
        XCTAssertEqual(parse("https://www.journey-photo.com/spots/kiyomizudera?app=save"), .spot("kiyomizudera"))
    }

    // MARK: - 読まない形（AASA で外している頁・ほかのサイト）

    func testIgnoresListsAndOtherPages() {
        for text in [
            "https://journey-photo.com/spots/sakura",
            "https://journey-photo.com/spots/momiji",
            "https://journey-photo.com/spots/snow",
            "https://journey-photo.com/spots/kyoto/higashiyama",
            "https://journey-photo.com/spots",
            "https://journey-photo.com/photo/p_123/extra",
            "https://journey-photo.com/photo",
            "https://journey-photo.com/users/search",
            "https://journey-photo.com/users/trip",
            "https://journey-photo.com/",
            "https://journey-photo.com/?photo=p_123",
            "https://journey-photo.com/trips/abc",
        ] {
            XCTAssertNil(parse(text), text)
        }
    }

    /// アプリの中（会話）で押したリンクは、共有で配るトップの形（`/?photo=`・`/?p=`）も写真として読む
    func testInAppReadsSharedTopForms() throws {
        func inApp(_ text: String) -> SiteLink? { SiteLink.parseInApp(URL(string: text)!, base: base) }
        XCTAssertEqual(inApp("https://journey-photo.com/?photo=p_123"), .photo("p_123"))
        XCTAssertEqual(inApp("https://journey-photo.com?photo=p_123"), .photo("p_123"))
        XCTAssertEqual(inApp("https://journey-photo.com/?p=A0E0E987"), .shortPhoto("a0e0e987"))
        // アプリが配る短縮リンクをそのまま読める（Linux には Info.plist が無いので、サイトの場所を渡す）
        AppConfig.testOverrides = ["JPSiteBaseURL": "https://journey-photo.com"]
        defer { AppConfig.testOverrides = nil }
        let short = try XCTUnwrap(PhotoLink.shortURL(photoId: "a0e0e987-0000-4111-8222-333344445555"))
        XCTAssertEqual(SiteLink.parseInApp(short), .shortPhoto("a0e0e987"))
        // 外から届くリンクと同じ形も読む
        XCTAssertEqual(inApp("https://journey-photo.com/spots/kiyomizudera"), .spot("kiyomizudera"))
        for text in ["https://journey-photo.com/", "https://journey-photo.com/?p=xyz", "https://journey-photo.com/?photo=a%2Fb",
                     "https://journey-photo.com/terms?photo=p_123", "https://example.com/?photo=p_123"] {
            XCTAssertNil(inApp(text), text)
        }
    }

    func testShortIdNeedsExactlyOneMatch() throws {
        let one = try photo("a0e0e987-0000-4111-8222-333344445555")
        let other = try photo("b0e0e987-0000-4111-8222-333344445555")
        let same = try photo("A0E0E987-1111-4111-8222-333344445555")
        XCTAssertEqual(SiteLinkPhotoLookup.photoId(short: "a0e0e987", in: [one, other]), one.id)
        // 一覧と自分の写真の両方に在る同じ写真は1枚と数える
        XCTAssertEqual(SiteLinkPhotoLookup.photoId(short: "a0e0e987", in: [one, one]), one.id)
        XCTAssertNil(SiteLinkPhotoLookup.photoId(short: "a0e0e987", in: [one, same]), "2枚あるのに片方を開く")
        XCTAssertNil(SiteLinkPhotoLookup.photoId(short: "ffffffff", in: [one]))
    }

    func testIgnoresOtherSitesAndSchemes() {
        XCTAssertNil(parse("https://example.com/photo/p_123"))
        XCTAssertNil(parse("https://journey-photo.com.example.com/photo/p_123"))
        XCTAssertNil(parse("ftp://journey-photo.com/photo/p_123"))
        // Google のログインの戻り（`onOpenURL` にも届く）は読まない
        XCTAssertNil(parse("com.googleusercontent.apps.123:/oauth2redirect?code=x"))
    }

    func testIgnoresUnsafeIdentifiers() {
        XCTAssertNil(parse("https://journey-photo.com/photo/a%2Fb"))
        XCTAssertNil(parse("https://journey-photo.com/photo/%E5%86%99%E7%9C%9F"))
        XCTAssertNil(parse("https://journey-photo.com/spots/a%20b"))
    }

    // MARK: - 写真を引き当てる

    private func photo(_ id: String) throws -> Photo {
        try SpotAutoLinkTests.photo(["id": id])
    }

    func testFindsPublishedPhoto() throws {
        let shown = try photo("p1")
        XCTAssertEqual(SiteLinkPhotoLookup.find("p1", published: [shown], mine: [], offline: false),
                       .found(shown, fromPublicFeed: true))
    }

    func testFindsOwnPrivatePhoto() throws {
        let own = try photo("p2")
        XCTAssertEqual(SiteLinkPhotoLookup.find("p2", published: [], mine: [own], offline: false),
                       .found(own, fromPublicFeed: false))
        // 一覧を読めなくても、自分の写真なら開ける
        XCTAssertEqual(SiteLinkPhotoLookup.find("p2", published: nil, mine: [own], offline: true),
                       .found(own, fromPublicFeed: false))
    }

    /// 一覧に無い写真は「消えた」。**読めなかった・圏外では「消えた」と言わない**
    func testMissingPhoto() throws {
        let other = try photo("p3")
        XCTAssertEqual(SiteLinkPhotoLookup.find("p9", published: [other], mine: [], offline: false), .gone)
        XCTAssertEqual(SiteLinkPhotoLookup.find("p9", published: [other], mine: [], offline: true), .failed)
        XCTAssertEqual(SiteLinkPhotoLookup.find("p9", published: nil, mine: [], offline: false), .failed)
    }

    // MARK: - 届いたリンクを積む

    @MainActor
    func testOpenSiteLinkQueuesOnHome() {
        let router = TabRouter.shared
        _ = router.takePendingHomeScreen()
        XCTAssertTrue(AppShortcutRoutes.openSiteLink(URL(string: "https://journey-photo.com/photo/p_123")!, base: base))
        XCTAssertEqual(router.takePendingHomeScreen(), .siteLink(.photo("p_123")))
        // ほかの URL は積まない
        XCTAssertFalse(AppShortcutRoutes.openSiteLink(URL(string: "https://example.com/photo/p_123")!, base: base))
        XCTAssertNil(router.takePendingHomeScreen())
    }
}
