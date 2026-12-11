import XCTest
@testable import JourneyPhoto

/// ホームの「いま近くにいます」の札（案7・`NearbyWish`）
final class NearbyWishTests: XCTestCase {

    // 清水寺あたり（約 200 m 東に清水の舞台）
    private let here = (lat: 34.9949, lng: 135.7830)

    private func spots() throws -> [OfficialSpot] {
        [
            try AskSamples.spot("kiyomizu", name: "清水寺", prefecture: "京都府", city: "京都市", lat: 34.9949, lng: 135.7850),
            try AskSamples.spot("yasaka", name: "八坂の塔", prefecture: "京都府", city: "京都市", lat: 34.9985, lng: 135.7808),
            try AskSamples.spot("draft", name: "下書き", prefecture: "京都府", city: "京都市", lat: 34.9950, lng: 135.7831,
                                stage: "review"),
        ]
    }

    private func keys(_ slugs: String...) -> Set<String> { Set(slugs.map(SavedSpotKey.official)) }

    func testPicksNearestWishedWithinRadius() throws {
        let hit = NearbyWish.pick(lat: here.lat, lng: here.lng, wishedKeys: keys("kiyomizu", "yasaka"),
                                  spots: try spots(), skip: [])
        XCTAssertEqual(hit?.spot.slug, "kiyomizu")
        XCTAssertEqual(hit?.meters ?? 0, 182, accuracy: 15)
    }

    func testNothingWhenNotWishedOrTooFar() throws {
        // 行きたい場所に入れていなければ出さない
        XCTAssertNil(NearbyWish.pick(lat: here.lat, lng: here.lng, wishedKeys: [], spots: try spots(), skip: []))
        // 500 m より遠い（八坂の塔は約 450 m なので、少し北から）
        XCTAssertNil(NearbyWish.pick(lat: 35.0100, lng: 135.7830, wishedKeys: keys("kiyomizu", "yasaka"),
                                     spots: try spots(), skip: []))
    }

    func testSkipsDraftAndShownToday() throws {
        // 運営が出していない下書きは、近くても出さない
        XCTAssertNil(NearbyWish.pick(lat: here.lat, lng: here.lng, wishedKeys: keys("draft"), spots: try spots(), skip: []))
        // 今日もう出した場所は飛ばし、次に近い場所へ
        let hit = NearbyWish.pick(lat: here.lat, lng: here.lng, wishedKeys: keys("kiyomizu", "yasaka"),
                                  spots: try spots(), skip: ["kiyomizu"])
        XCTAssertEqual(hit?.spot.slug, "yasaka")
    }

    func testDistanceTextRoundsToHundredMeters() {
        XCTAssertEqual(NearbyWish.distanceText(40), L("すぐ近く", "Right nearby"))
        XCTAssertEqual(NearbyWish.distanceText(182), L("ここから約 200 m", "About 200 m away"))
        XCTAssertEqual(NearbyWish.distanceText(449), L("ここから約 400 m", "About 400 m away"))
    }

    func testPhotoLineNeedsPhotos() {
        XCTAssertNil(NearbyWish.photoLine(count: 0, peakHour: 7))
        XCTAssertEqual(NearbyWish.photoLine(count: 12, peakHour: nil), L("みんなの写真 12枚", "12 photos by everyone"))
        XCTAssertNotNil(NearbyWish.photoLine(count: 12, peakHour: 16)?.range(of: SpotShotHours.hourLabel(16)))
    }

    func testDayMemoResetsOnNewDayAndPerUser() {
        let defaults = UserDefaults(suiteName: "NearbyWishTests")!
        defaults.removePersistentDomain(forName: "NearbyWishTests")
        defer { defaults.removePersistentDomain(forName: "NearbyWishTests") }

        var memo = NearbyWish.loadMemo(userId: "u1", today: "2026-12-11", defaults: defaults)
        memo.shown.insert("kiyomizu")
        memo.closed.insert("yasaka")
        NearbyWish.saveMemo(memo, userId: "u1", defaults: defaults)

        XCTAssertEqual(NearbyWish.loadMemo(userId: "u1", today: "2026-12-11", defaults: defaults).skip,
                       ["kiyomizu", "yasaka"])
        // 次の日は空から
        XCTAssertTrue(NearbyWish.loadMemo(userId: "u1", today: "2026-12-12", defaults: defaults).skip.isEmpty)
        // 人ごと
        XCTAssertTrue(NearbyWish.loadMemo(userId: "u2", today: "2026-12-11", defaults: defaults).skip.isEmpty)
    }
}
