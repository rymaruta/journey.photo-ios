import XCTest
@testable import JourneyPhoto

/// 「旅のいま」で、近くで撮った写真から「着いた」を付ける（2026-12-30・`TripNowPhotos`）。
/// 1つに決まるときだけ付ける、受け取った写真は数えない、本人が戻した場所には二度と付けない
final class TripNowPhotosTests: XCTestCase {

    private let garden = TripNow.Stop(key: "spot:a", name: "兼六園", coords: Photo.Coords(lat: 36.5621, lng: 136.6627))
    private let teahouse = TripNow.Stop(key: "spot:b", name: "ひがし茶屋街", coords: Photo.Coords(lat: 36.5725, lng: 136.6669))
    private let port = TripNow.Stop(key: "spot:c", name: "金沢港", coords: Photo.Coords(lat: 36.6100, lng: 136.6000))
    private var day: [TripNow.Stop] { [garden, teahouse, port] }
    private var keys: [String] { TripNow.arrivedKeys(day) }
    private let nine = Date(timeIntervalSince1970: 1_800_000_000)

    /// `stop` から北へ `meters` 離れた所
    private func north(_ meters: Double, of stop: TripNow.Stop) throws -> Photo.Coords {
        let at = try XCTUnwrap(stop.coords)
        return Photo.Coords(lat: at.lat + meters / 111_195, lng: at.lng)
    }

    private func shot(_ id: String, _ coords: Photo.Coords, minutes: Double) -> TripNowPhotos.Shot {
        TripNowPhotos.Shot(id: id, coords: coords, at: nine.addingTimeInterval(minutes * 60))
    }

    // MARK: - どの写真を数えるか

    /// 受け取った写真は、撮ったあとでライブラリに入る。入った日時が分からない端末でも数えない
    func testReceivedPhotosAreNotCounted() {
        XCTAssertTrue(TripNowPhotos.isSavedOnCapture(taken: nine, added: nine.addingTimeInterval(3)))
        XCTAssertFalse(TripNowPhotos.isSavedOnCapture(taken: nine, added: nine.addingTimeInterval(600)))
        XCTAssertFalse(TripNowPhotos.isSavedOnCapture(taken: nine, added: nil))
        XCTAssertTrue(TripNowPhotos.isThisCamera(make: "Apple", software: "27.2.1", system: "27.2.1"))
        XCTAssertFalse(TripNowPhotos.isThisCamera(make: "Apple", software: "27.1", system: "27.2.1"), "ほかの iPhone の写真を数えた")
        XCTAssertFalse(TripNowPhotos.isThisCamera(make: "SONY", software: "27.2.1", system: "27.2.1"))
        XCTAssertFalse(TripNowPhotos.isThisCamera(make: nil, software: nil, system: "27.2.1"))
    }

    /// 外れの大きい位置と、無効の印（負の数）の付いた位置では、場所を決めない
    func testVagueOrInvalidPositionsAreNotCounted() {
        XCTAssertTrue(TripNowPhotos.isPrecise(8))
        XCTAssertFalse(TripNowPhotos.isPrecise(150))
        XCTAssertFalse(TripNowPhotos.isPrecise(-1), "無効な位置で付けた")
    }

    // MARK: - どの場所か

    func testAPhotoCountsOnlyNearOneStop() throws {
        XCTAssertEqual(TripNowPhotos.stop(of: try north(150, of: teahouse), in: day), 1)
        XCTAssertNil(TripNowPhotos.stop(of: try north(300, of: teahouse), in: day), "遠い写真で付けた")
        XCTAssertNil(TripNowPhotos.stop(of: try north(10, of: garden), in: []))
        XCTAssertNil(TripNowPhotos.stop(of: try north(10, of: garden), in: [.init(key: "location:x", name: "どこか", coords: nil)]))
    }

    /// 近い場所が並ぶ、同じ場所が2回ある: どちらか決めない
    func testAPhotoBetweenTwoStopsIsLeftAlone() throws {
        let next = TripNow.Stop(key: "spot:d", name: "石川橋", coords: try north(300, of: garden))
        XCTAssertNil(TripNowPhotos.stop(of: try north(0, of: garden), in: [garden, next]))
        XCTAssertNil(TripNowPhotos.stop(of: try north(0, of: garden), in: [garden, teahouse, garden]))
    }

    /// 場所ごとに、最初に撮った写真から並べる
    func testShotsAreGroupedOldestFirst() throws {
        let shots = [shot("late", try north(20, of: garden), minutes: 30), shot("port", try north(0, of: port), minutes: 90),
                     shot("early", try north(50, of: garden), minutes: 5), shot("road", try north(2000, of: port), minutes: 60)]
        let found = TripNowPhotos.shotsByStop(shots, day)
        XCTAssertEqual(found.mapValues { $0.map(\.id) }, [keys[0]: ["early", "late"], keys[2]: ["port"]])
    }

    // MARK: - 付ける

    /// 撮った時刻で着いたことにして、いま居る所は最後に撮った場所。間の場所は飛ばしたことにしない
    func testMarksStopsWithTheTimeOfThePhoto() throws {
        let noon = nine.addingTimeInterval(3 * 3600)
        let step = try XCTUnwrap(TripNowPhotos.arriving([keys[0]: nine, keys[2]: noon], day, .init(), here: nil, refused: []))
        XCTAssertEqual(step.progress, .init(arrived: [keys[0], keys[2]], times: [keys[0]: nine, keys[2]: noon]))
        XCTAssertEqual(step.here, .init(key: keys[2], at: noon))
        XCTAssertEqual(TripNow.nextIndex(day, step.progress), 1)
        // 「元に戻す」は付ける前へ
        XCTAssertEqual(step.undo.before, .init())
        XCTAssertNil(step.undo.here)
        XCTAssertEqual(step.undo.text, L("写真から、金沢港など2か所に着いたことにしました", "Marked 2 stops as reached from your photos, including 金沢港"))
        let one = try XCTUnwrap(TripNowPhotos.arriving([keys[0]: nine], day, .init(), here: nil, refused: []))
        XCTAssertEqual(one.undo.text, L("写真から、兼六園に着いたことにしました", "Marked 兼六園 as reached from your photos"))
    }

    /// 自分で「着いた」を押した所、飛ばした所、戻した所は変えない
    func testNeverOverridesTheTraveler() throws {
        let hand = TripNow.arriving(at: 0, day, .init(), now: nine.addingTimeInterval(7200))
        let found = Dictionary(uniqueKeysWithValues: keys.map { ($0, nine) })
        let skipped = TripNow.skipping(1, day, hand)
        XCTAssertNil(TripNowPhotos.arriving(found, day, skipped, here: nil, refused: ["spot:c"]))
        XCTAssertEqual(TripNowPhotos.openKeys(day, skipped, refused: ["spot:c"]), [])
        // もっと後に自分で押した所が、いま居る所のまま
        let here = TripNow.Here(key: keys[0], at: nine.addingTimeInterval(7200))
        let step = try XCTUnwrap(TripNowPhotos.arriving(found, day, skipped, here: here, refused: []))
        XCTAssertEqual(step.here, here)
        XCTAssertEqual(step.progress.times[keys[0]], here.at, "押した時刻を書き換えた")
        XCTAssertEqual(step.progress.skipped, [keys[1]])
    }

    // MARK: - 戻した場所

    /// 🔴 本人が戻した場所は、アプリを開き直しても、日程の別の日へ移しても、写真からは付かない。ログアウトで忘れる
    @MainActor
    func testATakenBackStopIsNeverMarkedAgain() throws {
        let suite = "TripNowPhotosTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        let found = [keys[0]: nine, keys[1]: nine]
        let step = try XCTUnwrap(TripNowPhotos.arriving(found, day, .init(), here: nil, refused: store.refused(planId: "p1")))
        store.set(step.progress, planId: "p1", ymd: "2026-12-30")
        XCTAssertEqual(store.refused(planId: "p1"), [], "着いただけで、戻したことにした")
        // 「元に戻す」
        store.set(step.undo.before, planId: "p1", ymd: "2026-12-30")

        let reopened = TripNowProgress(defaults: defaults)
        XCTAssertEqual(reopened.refused(planId: "p1"), ["spot:a", "spot:b"])
        XCTAssertEqual(reopened.refused(planId: "p"), [], "別のプランは別")
        XCTAssertNil(TripNowPhotos.arriving(found, day, .init(), here: nil, refused: reopened.refused(planId: "p1")))
        XCTAssertNotNil(TripNowPhotos.arriving([keys[2]: nine], day, .init(), here: nil, refused: reopened.refused(planId: "p1")))

        let session = reopened.session
        reopened.forgetAll()
        XCTAssertNotEqual(reopened.session, session, "読んでいる途中のログアウトが分からない")
        XCTAssertEqual(reopened.refused(planId: "p1"), [])
        XCTAssertNil(defaults.object(forKey: TripNowProgress.refusedKey))
    }

    /// 帯が消えたあとに行を押して戻した場所も、同じ
    @MainActor
    func testTappingTheRowCountsAsTakingBack() throws {
        let suite = "TripNowPhotosTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = TripNowProgress(defaults: defaults)
        let marked = TripNow.arriving(at: 0, day, .init(), now: nine)
        store.set(marked, planId: "p1", ymd: "2026-12-30")
        store.set(TripNow.makingNext(0, day, marked), planId: "p1", ymd: "2026-12-30")
        XCTAssertEqual(store.refused(planId: "p1"), ["spot:a"])
    }

    /// 開いたときより多く重なっている間だけ、上に画面が出ていると見る（シートの中で開いた回と、前のシートが閉じる途中に開いた回も）
    func testCoverComparesWithTheFewestScreens() {
        for own in [0, 1] {
            var cover = TripNowPhotos.Cover()
            XCTAssertFalse(cover.isOver(own))
            XCTAssertTrue(cover.isOver(own + 1), "投稿のシートの下で付けてしまう")
            XCTAssertFalse(cover.isOver(own), "シートを閉じても付かない")
        }
        var closing = TripNowPhotos.Cover()
        XCTAssertFalse(closing.isOver(1))
        XCTAssertFalse(closing.isOver(0))
        XCTAssertTrue(closing.isOver(1))
    }

    /// カメラや経路の画面を閉じた直後は、消え切るまで待ってから読む。投稿のシートが出たままなら読まない
    @MainActor
    func testWaitsForAClosingScreen() async {
        var cover = TripNowPhotos.Cover(), depths = [1, 1, 0]
        XCTAssertFalse(cover.isOver(0))
        let closed = await TripNowPhotos.Cover.isClear(isOver: { cover.isOver(depths[0]) }, pause: { depths.removeFirst() })
        XCTAssertTrue(closed, "閉じる途中に見て、そのまま読まない")
        let covered = await TripNowPhotos.Cover.isClear(tries: 3, isOver: { cover.isOver(1) }, pause: {})
        XCTAssertFalse(covered)
        let left = await TripNowPhotos.Cover.isClear(isOver: { cover.isOver(1) }, pause: { throw CancellationError() })
        XCTAssertFalse(left)
    }

    /// 前の日の日程を開いたまま、許可の無い端末では、何も付けない
    @MainActor
    func testReadsNothingWithoutPermissionOrOnAnotherDay() async {
        let today = TripPlanText.ymd(pickedIn: .current, nine)
        let allowed = await TripNowPhotoReader.arrivals(day, wanted: Set(keys), ymd: today, now: nine)
        XCTAssertEqual(allowed, [:])
        let other = await TripNowPhotoReader.arrivals(day, wanted: Set(keys), ymd: "2020-01-01", now: nine)
        XCTAssertEqual(other, [:])
    }
}
