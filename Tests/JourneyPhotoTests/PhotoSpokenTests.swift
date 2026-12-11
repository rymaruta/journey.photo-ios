import XCTest
@testable import JourneyPhoto

/// 写真のマスの読み上げ（案8・板 P120LargeText・札 #800）。
final class PhotoSpokenTests: XCTestCase {

    private func photo(_ json: String) throws -> Photo {
        try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
    }

    private var december2026: Date {
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 11
        return Calendar(identifier: .gregorian).date(from: c)!
    }

    /// 板の読み方: 何の写真か → 撮った人 → 撮った日
    func testReadsPlaceAuthorAndDay() throws {
        let p = try photo(#"{"id":"a","src":"https://x/a.jpg","location":"伏見稲荷大社","displayName":"mika_trip","date":"2026-12-07"}"#)
        let text = PhotoSpoken.label(p, now: december2026, calendar: Calendar(identifier: .gregorian))
        XCTAssertEqual(text, "伏見稲荷大社 の写真。mika_trip さん。12月7日。")
    }

    /// 自分の写真だけの所は、撮った人を読まない
    func testOwnGridSkipsAuthor() throws {
        let p = try photo(#"{"id":"a","src":"https://x/a.jpg","title":{"ja":"朝の鳥居"},"displayName":"mika_trip","date":"2025-05-01"}"#)
        let text = PhotoSpoken.label(p, showsAuthor: false, now: december2026, calendar: Calendar(identifier: .gregorian))
        XCTAssertEqual(text, "朝の鳥居。2025年5月1日。")
    }

    /// 名前も日付も無ければ、題だけ。「ユーザー さん」や空の区切りを読まない
    func testMissingPartsAreSkipped() throws {
        let p = try photo(#"{"id":"a","src":"https://x/a.jpg","displayName":"  ","date":"2026-13-40"}"#)
        XCTAssertEqual(PhotoSpoken.label(p), "写真。")
    }

    /// 人のページの格子が、この読み方を使うこと（札 #800 の空の名前）
    func testUserProfileGridUsesSpokenLabel() throws {
        let url = AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Features/Profile/UserProfileView.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("PhotoSpoken.label(photo)"))
    }
}
