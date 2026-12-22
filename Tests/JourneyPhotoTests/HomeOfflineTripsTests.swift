import XCTest
@testable import JourneyPhoto

/// 圏外のホームの「圏外で開ける旅」（最高の案「新しい案」3・2026-12-21）
final class HomeOfflineTripsTests: XCTestCase {

    /// 字は中黒で区切らず、平易な言葉で
    @MainActor
    func testTexts() {
        for text in [HomeOfflineTrips.heading, HomeOfflineTrips.note] {
            XCTAssertFalse(text.contains("・"))
            XCTAssertFalse(text.isEmpty)
        }
        XCTAssertEqual(HomeOfflineTrips.limit, 3)
    }
}
