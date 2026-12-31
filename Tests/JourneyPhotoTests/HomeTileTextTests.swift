import XCTest
@testable import JourneyPhoto

/// ホームの1枚の読み上げの文字（撮影地と撮った人は写真に重ねず、読み上げで届ける・2026-12-28）
final class HomeTileTextTests: XCTestCase {

    func testPlaceTakesFirstSegment() {
        XCTAssertEqual(HomeTileText.place("パリ, フランス"), "パリ")
        XCTAssertEqual(HomeTileText.place("金沢、石川県"), "金沢")
        XCTAssertEqual(HomeTileText.place("富士吉田市（山梨県）"), "富士吉田市")
        XCTAssertEqual(HomeTileText.place(" 鍋ヶ滝 "), "鍋ヶ滝")
    }

    /// 撮影地が無い写真は空を返す（読み上げに空の区切りを入れない）
    func testPlaceEmpty() {
        XCTAssertEqual(HomeTileText.place(nil), "")
        XCTAssertEqual(HomeTileText.place("  "), "")
    }

    /// 先頭が空の区切りは飛ばす（空の撮影地にしない）
    func testPlaceSkipsEmptyLeadingSegment() {
        XCTAssertEqual(HomeTileText.place(", フランス"), "フランス")
    }

    /// 題のある写真でも、撮影地、名前、複数枚を読む（画面に字が無いので、ここが手がかり）
    func testReadoutIncludesOverlayText() {
        XCTAssertEqual(HomeTileText.readout(base: "朝の運河", place: "パリ", byline: "旅人 · 2日前", multiple: "複数枚の投稿"),
                       "朝の運河, パリ, 旅人 · 2日前, 複数枚の投稿")
        XCTAssertEqual(HomeTileText.readout(base: "朝の運河", place: "", byline: "旅人", multiple: nil),
                       "朝の運河, 旅人")
    }

    /// 題が無い写真は base が撮影地を含むので、撮影地を二度読まない
    func testReadoutDoesNotRepeatPlace() {
        XCTAssertEqual(HomeTileText.readout(base: "パリ, フランス の写真", place: "パリ", byline: "旅人", multiple: nil),
                       "パリ, フランス の写真, 旅人")
    }

    func testBylineAddsAgoOnlyWhenGiven() {
        XCTAssertEqual(HomeTileText.byline(author: "旅人", ago: "2日前"), "旅人\u{2002}2日前")
        XCTAssertEqual(HomeTileText.byline(author: "旅人", ago: nil), "旅人")
        XCTAssertEqual(HomeTileText.byline(author: "旅人", ago: ""), "旅人")
    }
}

/// 長押しのメニューの「リンクを送る」（最高の案 18i）。サイトの URL を読むので、設定を試験の値に替える
final class HomeTileShareLinkTests: XCTestCase {

    override func setUp() {
        super.setUp()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging",
            "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test",
            "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client",
            "JPCognitoRegion": "ap-northeast-1",
        ]
    }

    override func tearDown() {
        AppConfig.testOverrides = nil
        super.tearDown()
    }

    private static func photo(_ fields: [String: Any]) throws -> Photo {
        var row: [String: Any] = ["id": "abc123", "src": "https://example.com/a.jpg"]
        row.merge(fields) { _, new in new }
        return try JSONDecoder().decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    /// 長押しで送るのは写真のページの URL だけ。画像の URL は送らない
    func testShareURLIsPhotoPageNotImage() throws {
        let url = try XCTUnwrap(HomeTileText.shareURL(Self.photo([:])))
        XCTAssertEqual(url.absoluteString, "https://site.example.test/photo/abc123")
        XCTAssertFalse(url.absoluteString.contains("example.com"))
        XCTAssertEqual(HomeTileText.menuShareLink, L("リンクを共有", "Share link"))
    }

    /// Web で開けない写真（下書き、公開の範囲を絞った写真）には出さない
    func testShareURLHiddenForUnshareablePhotos() throws {
        XCTAssertNil(HomeTileText.shareURL(try Self.photo(["published": false])))
        XCTAssertNil(HomeTileText.shareURL(try Self.photo(["audience": "followers"])))
    }
}
