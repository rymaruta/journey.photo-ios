import XCTest
import Photos
@testable import JourneyPhoto

/// 写真を許可したのに旅が1つも無かったとき（2026-12-29）: 黙って許可の前の文に戻らず、理由と次の一手を言う
final class DeviceTripNotFoundTests: XCTestCase {

    /// 2026-09-12 00:00 JST
    private let base = Date(timeIntervalSince1970: 1_789_138_800)
    private let home = (lat: 35.68, lng: 139.76)
    private let kyoto = (lat: 35.01, lng: 135.77)

    private func shots(_ prefix: String, _ count: Int, every hours: Double = 24, _ place: (lat: Double, lng: Double)?) -> [LibraryShot] {
        (0..<count).map { LibraryShot(id: "\(prefix)\($0)", date: base.addingTimeInterval(-Double($0) * hours * 3600),
                                      lat: place?.lat, lng: place?.lng) }
    }

    // MARK: - 理由

    /// どの例も、旅は本当に0件。理由は写真から言えるものだけ
    func testReasonMatchesThePhotos() {
        let cases: [(name: String, shots: [LibraryShot], reason: DeviceTripNotFound)] = [
            ("写真が無い", [], .noPhotos),
            ("位置がどれにも無い", shots("n", 30, nil), .noPlaces),
            ("位置があるのは4枚だけ", shots("n", 30, nil) + shots("k", 4, kyoto), .noPlaces),
            ("家の近くだけ", shots("h", 40, home), .fewAway),
            ("遠くは4枚だけ", shots("h", 40, home) + shots("k", 4, every: 1, kyoto), .fewAway),
            ("遠くは6枚あるが、10日おきに1枚ずつ", shots("h", 60, home) + shots("k", 6, every: 240, kyoto), .unknown),
        ]
        for item in cases {
            XCTAssertTrue(DeviceTrips.found(in: item.shots).isEmpty, "\(item.name): 旅がある例になっている")
            XCTAssertEqual(DeviceTripNotFound.reason(in: item.shots), item.reason, item.name)
        }
    }

    /// 次の一手は1つ。一部だけ許可した人は写真を足す、ほかは投稿する
    func testNextStepAndWords() {
        XCTAssertEqual(DeviceTripNotFound.limited.next, .addPhotos)
        XCTAssertEqual(DeviceTripNotFound.limited.actionTitle, L("写真を追加で選ぶ", "Select more photos"))
        for reason in [DeviceTripNotFound.noPhotos, .noPlaces, .fewAway, .unknown] {
            XCTAssertEqual(reason.next, .post)
            XCTAssertEqual(reason.actionTitle, MyPageEmpty.postTitle)
        }
        XCTAssertNil(DeviceTripNotFound.unknown.why, "分からない理由を言い切った")
        let whys = [DeviceTripNotFound.limited, .noPhotos, .noPlaces, .fewAway].compactMap(\.why)
        XCTAssertEqual(Set(whys).count, 4)
        XCTAssertEqual(DeviceTripNotFound.unknown.message, DeviceTripNotFound.unknown.how)
        XCTAssertTrue(DeviceTripNotFound.fewAway.message.hasPrefix(DeviceTripNotFound.fewAway.why ?? "-"))
    }

    // MARK: - 棚

    @MainActor
    private final class Access { var status: PHAuthorizationStatus = .authorized }

    @MainActor
    private func makeStore(_ source: FakeTripSource, _ access: Access) throws -> DeviceTripShelfStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DeviceTripNotFoundTests-\(UUID().uuidString)"))
        let now = base.addingTimeInterval(86_400)
        return DeviceTripShelfStore(defaults: defaults, url: nil, source: source, status: { access.status },
                                    place: { _ in (nil, nil) }, pauseNanos: 0, lookupPauseNanos: 0, now: { now },
                                    observesLibrary: false, signedIn: true)
    }

    private func items(_ shots: [LibraryShot]) -> [DeviceTripSummary] { shots.map { DeviceTripSummary(shot: $0, isSkipped: false) } }

    /// 🔴 読み終えるまでは言わず、0件で読み終えたら理由を出す。旅が見つかったら引っ込める
    @MainActor
    func testStoreTellsWhyOnlyAfterReadingEverything() async throws {
        let source = FakeTripSource(items(shots("h", 40, home)))
        let store = try makeStore(source, Access())
        XCTAssertNil(store.notFound, "読む前に「見つかりませんでした」と言った")
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .fewAway, "写真を許可して旅が0件なのに、何も言わない")
        XCTAssertFalse(MyPageEmptyPosts.offersTrips(store), "旅が無いのに「旅の記録を見る」を出した")

        source.items += items((0..<6).map { LibraryShot(id: "k\($0)", date: base.addingTimeInterval(3600 * Double($0 + 1)),
                                                        lat: kyoto.lat, lng: kyoto.lng) })
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.trips.count, 1)
        XCTAssertNil(store.notFound, "旅が見つかったのに「見つかりませんでした」が残った")
        XCTAssertTrue(MyPageEmptyPosts.offersTrips(store), "投稿が0枚の人に、見つかった旅へ行く口が無い")
    }

    /// 写真が1枚も無い端末でも言う（要約が空のままなので、棚への知らせは来ない）
    @MainActor
    func testStoreTellsWhenThereAreNoPhotos() async throws {
        let store = try makeStore(FakeTripSource([]), Access())
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .noPhotos)
    }

    /// 一部だけ許可なら、写真を足す口を先に言う。許可を外したら言わず、旅の記録へも誘わない
    @MainActor
    func testStatusDecidesWhatToSay() async throws {
        let access = Access()
        access.status = .limited
        let store = try makeStore(FakeTripSource(items(shots("n", 3, nil))), access)
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .limited)
        access.status = .denied
        store.refreshStatus()
        XCTAssertNil(store.notFound)
        XCTAssertNil(store.emptyReason, "許可を外したのに、前の答えが残った")
        XCTAssertFalse(MyPageEmptyPosts.offersTrips(store))
    }
}
