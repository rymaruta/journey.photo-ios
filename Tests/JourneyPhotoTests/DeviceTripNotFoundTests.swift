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
            ("写真が4枚で、4枚とも位置がある", shots("h", 4, home), .noPlaces),
            ("位置があるのは4枚だけ", shots("n", 30, nil) + shots("k", 4, kyoto), .noPlaces),
            ("家の近くだけ", shots("h", 40, home), .fewAway),
            ("遠くは4枚だけ", shots("h", 40, home) + shots("k", 4, every: 1, kyoto), .fewAway),
            ("遠くは6枚あるが、10日おきに1枚ずつ", shots("h", 60, home) + shots("k", 6, every: 240, kyoto), .unknown),
            ("位置があるのは旅先の3日だけ（旅先が家に見える）", shots("k", 20, every: 3, kyoto) + shots("n", 30, nil), .unknown),
            ("家が13日しか無い", shots("h", 13, home), .unknown),
            ("家が14日ある", shots("h", 14, home), .fewAway),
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
        for why in whys { XCTAssertFalse(why.contains("ほとんど"), "割合は見ていない（4枚とも位置がある人にも出る）: \(why)") }
        XCTAssertEqual(DeviceTripNotFound.unknown.message, DeviceTripNotFound.unknown.how)
        XCTAssertTrue(DeviceTripNotFound.fewAway.message.hasPrefix(DeviceTripNotFound.fewAway.why ?? "-"))
    }

    // MARK: - 棚

    @MainActor
    private final class Access { var status: PHAuthorizationStatus = .authorized }

    @MainActor
    private func makeStore(_ source: FakeTripSource, _ access: Access, url: URL? = nil,
                           priority: TaskPriority = .background) throws -> DeviceTripShelfStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "DeviceTripNotFoundTests-\(UUID().uuidString)"))
        let now = base.addingTimeInterval(86_400)
        return DeviceTripShelfStore(defaults: defaults, url: url, source: source, status: { access.status },
                                    place: { _ in (nil, nil) }, pauseNanos: 0, lookupPauseNanos: 0, now: { now },
                                    observesLibrary: false, signedIn: true, runPriority: priority)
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

    // MARK: - まだ見ていない写真があるとき

    /// 旅のある、前に読んだ写真より古い写真
    private var olderTrip: [DeviceTripSummary] {
        items(shots("h", 40, home) + (0..<6).map { LibraryShot(id: "k\($0)", date: base.addingTimeInterval(-500 * 3600 + 3600 * Double($0)),
                                                               lat: kyoto.lat, lng: kyoto.lng) })
    }

    /// 🔴 一部だけの許可で選び足した直後に「すべての写真」へ替えた: 10分を待たずに、残りの写真を読む。
    /// 読むまでは、一部の写真から出した答えを言わない。アプリが起動し直しても同じ
    @MainActor
    func testWideningTheAccessReadsTheRestAtOnce() async throws {
        for relaunches in [false, true] {
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("DeviceTripNotFoundTests-\(UUID().uuidString)").appendingPathComponent("index.json")
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let access = Access()
            access.status = .limited
            let source = FakeTripSource(items(shots("n", 3, nil)))
            var store = try makeStore(source, access, url: url)
            store.startIfAllowed()
            await store.waitUntilIdle()
            source.items = items(shots("n", 4, nil))
            store.photosPicked()
            await store.waitUntilIdle()
            XCTAssertEqual(store.shots.count, 4, "前提: 選び足した写真を突き合わせた")
            XCTAssertEqual(store.notFound, .limited)

            access.status = .authorized
            source.items += olderTrip
            if relaunches { store = try makeStore(source, access, url: url) }
            store.refreshStatus()
            XCTAssertNil(store.notFound, "一部の写真から出した答えを、すべての写真の理由として言った")
            store.setActive(true)
            await store.waitUntilIdle()
            XCTAssertEqual(store.trips.count, 1, "許可を広げたのに、残りの写真を読んでいない（起動し直し: \(relaunches)）")
            XCTAssertNil(store.notFound)

            // 読み終えたら、前面に戻るたびには読まない
            let runs = store.runsStarted
            store.setActive(true)
            XCTAssertEqual(store.runsStarted, runs)
        }
    }

    /// 読んでいる間に許可が広がったら、終わったあとにもう1回読む
    @MainActor
    func testWideningDuringAReadReadsAgain() async throws {
        let access = Access()
        access.status = .limited
        let source = FakeTripSource(items(shots("n", 3, nil)))
        let gate = FetchGate()
        source.gate = gate
        let store = try makeStore(source, access, priority: .userInitiated)
        store.startIfAllowed()
        await gate.waitForWaiting(1)
        access.status = .authorized
        store.setActive(true)
        await gate.open()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .noPlaces, "一部だけの許可で読んだ答えのまま止まった")
    }

    /// 10分の制限で突き合わせを飛ばし、まだ読んでいない写真が残っている回は、理由を決めない。写真を消しただけなら言う
    @MainActor
    func testUnreadPhotosKeepTheReasonOpen() async throws {
        let source = FakeTripSource(items(shots("n", 3, nil)))
        let store = try makeStore(source, Access())
        store.startIfAllowed()
        await store.waitUntilIdle()
        source.items = items(shots("n", 4, nil))
        store.startIfAllowed()      // 数が違うので突き合わせる（ここから10分は突き合わせない）
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .noPlaces)

        source.items.removeLast()
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .noPlaces, "写真を1枚消しただけで、理由が消えた")

        source.items += olderTrip
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertTrue(store.trips.isEmpty, "前提: 突き合わせを飛ばした")
        XCTAssertNil(store.notFound, "まだ読んでいない写真があるのに、理由を言い切った")
    }

    /// 選び足した写真を見ている間は、前の「見つかりませんでした」を残さない
    @MainActor
    func testPickedPhotosClearTheOldAnswerWhileReading() async throws {
        let access = Access()
        access.status = .limited
        let source = FakeTripSource(items(shots("n", 3, nil)))
        let store = try makeStore(source, access, priority: .userInitiated)
        store.startIfAllowed()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .limited)
        let gate = FetchGate()
        source.gate = gate
        source.items = items(shots("n", 4, nil))
        store.photosPicked()
        await gate.waitForWaiting(1)
        XCTAssertTrue(store.isScanning, "前提: 読んでいる途中")
        XCTAssertNil(store.notFound, "足した写真を見る前に、無かったと言った")
        await gate.open()
        await store.waitUntilIdle()
        XCTAssertEqual(store.notFound, .limited, "読み終えたのに、答えが戻らない")
    }
}
