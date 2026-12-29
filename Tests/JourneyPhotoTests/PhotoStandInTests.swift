import XCTest
@testable import JourneyPhoto

/// 題の無い写真の、題の代わり（2026-12-28・`PhotoTitle.standIn`）
final class PhotoStandInTests: XCTestCase {

    private func photo(_ id: String, day: String? = "2026-12-27", location: String? = nil, taken: String? = nil,
                       title: String? = nil) throws -> Photo {
        var fields: [String: Any] = ["id": id, "src": "https://x/\(id).jpg"]
        fields["date"] = day
        fields["location"] = location
        fields["title"] = title
        if let taken { fields["exif"] = ["dateTimeOriginal": taken] }
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    /// 撮影地と、撮った日と時間帯が題の代わり。題のある写真と、撮影地の無い写真には出さない
    func testStandInForAMissingTitle() throws {
        let now = Date(timeIntervalSince1970: 1_798_455_600)  // 2026-12-28 20:00 JST
        let make = { (hour: String?) in
            PhotoTitle.standIn(try self.photo("1", location: "御釜", taken: hour.map { "2026-12-27T\($0):00:00" }), now: now)
        }
        XCTAssertEqual(try make("07"), .init(place: "御釜", when: L("12月27日の朝", "December 27, morning")))
        XCTAssertEqual(try make("13")?.when, L("12月27日の昼", "December 27, daytime"))
        XCTAssertEqual(try make(nil)?.when, L("12月27日", "December 27"))
        XCTAssertNil(try PhotoTitle.standIn(photo("1", day: nil, location: "御釜"), now: now)?.when)
        XCTAssertNil(PhotoTitle.standIn(try photo("1"), now: now))
        XCTAssertNil(PhotoTitle.standIn(try photo("1", location: "御釜", title: "朝の湖"), now: now))
        XCTAssertNotNil(PhotoTitle.standIn(try photo("1", location: "御釜", title: "無題"), now: now), "サーバーが入れた「無題」は題ではない")
    }
}
