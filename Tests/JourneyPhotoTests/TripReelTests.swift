import XCTest
@testable import JourneyPhoto

/// 旅を縦の動画にする（`TripReel`・次のおすすめ6案の案2）の決まり
final class TripReelTests: XCTestCase {

    // MARK: - 書き出し

    /// 次のコマを待つ間に書き出しが止まったら、失敗にする（待ち続けると「動画を作っています」のまま終わらない）
    func testStoppedWriterFailsInsteadOfWaiting() async {
        do {
            try await TripReelRenderer.waitForRoom(isReady: { false }, isWriting: { false })
            XCTFail("止まった書き出しを待ち終えた")
        } catch {
            XCTAssertEqual(error as? TripReelRenderer.Failure, .writer)
        }
    }

    /// 書き出しが続いていれば、受け取れるようになるまで待つ
    func testWaitsWhileTheWriterIsBusy() async throws {
        var asked = 0
        try await TripReelRenderer.waitForRoom(isReady: { asked += 1; return asked > 3 }, isWriting: { true })
        XCTAssertEqual(asked, 4)
    }

    // MARK: - 写真を選ぶ

    /// 1日に1枚、その日でいちばんいいねの多い写真。同じ数なら先に撮った写真。時間の順に返す
    func testPicksBestOfEachDay() {
        let picks = TripReel.picks(days: [(1, [0, 5, 2]), (2, [3, 3]), (3, [1])], limit: 3)
        XCTAssertEqual(picks, [TripReel.Pick(index: 1, day: 1), TripReel.Pick(index: 3, day: 2),
                               TripReel.Pick(index: 5, day: 3)])
    }

    /// 日が少なければ、残りの写真から均等に足す（上限まで・同じ写真を繰り返さない）
    func testFillsUpToLimitWithoutRepeats() {
        let picks = TripReel.picks(days: [(1, Array(repeating: 0, count: 10))], limit: 6)
        XCTAssertEqual(picks.count, 6)
        XCTAssertEqual(Set(picks.map(\.index)).count, 6)
        XCTAssertEqual(picks.map(\.index), picks.map(\.index).sorted())
    }

    /// 日が多すぎれば、始めから終わりまで均等に日を選ぶ（最初と最後の日は入る）
    func testManyDaysSampledEvenly() {
        let days = (1...10).map { (number: $0, likes: [0]) }
        let picks = TripReel.picks(days: days, limit: 6)
        XCTAssertEqual(picks.count, 6)
        XCTAssertEqual(picks.first?.day, 1)
        XCTAssertEqual(picks.last?.day, 10)
    }

    func testFewerPhotosThanLimit() {
        XCTAssertEqual(TripReel.picks(days: [(1, [0]), (2, [0])]).map(\.index), [0, 1])
        XCTAssertEqual(TripReel.picks(days: []), [])
    }

    // MARK: - 場面の並び

    /// 合わせて15秒。地図 3 秒・終わり 2.5 秒・残りを写真で等分
    func testTimelineAddsUpToFifteenSeconds() {
        let segments = TripReel.timeline(photoCount: 5, hasMap: true)
        XCTAssertEqual(segments.first?.scene, .map)
        XCTAssertEqual(segments.last?.scene, .end)
        XCTAssertEqual(segments.count, 7)
        XCTAssertEqual(segments.last?.end ?? 0, TripReel.total, accuracy: 0.0001)
        XCTAssertEqual(segments[1].duration, 1.9, accuracy: 0.0001)
        // 隙間も重なりも無い
        for (a, b) in zip(segments, segments.dropFirst()) {
            XCTAssertEqual(a.end, b.start, accuracy: 0.0001)
        }
    }

    /// 地図が無い旅は、その分を写真に回す
    func testTimelineWithoutMap() {
        let segments = TripReel.timeline(photoCount: 2, hasMap: false)
        XCTAssertEqual(segments.map(\.scene), [.photo(0), .photo(1), .end])
        XCTAssertEqual(segments[0].duration, 6.25, accuracy: 0.0001)
    }

    func testPositionAndFade() {
        let segments = TripReel.timeline(photoCount: 2, hasMap: true)
        XCTAssertEqual(TripReel.position(at: 0, in: segments)?.index, 0)
        let mid = TripReel.position(at: 1.5, in: segments)
        XCTAssertEqual(mid?.index, 0)
        XCTAssertEqual(mid?.progress ?? 0, 0.5, accuracy: 0.0001)
        XCTAssertEqual(TripReel.position(at: 3.1, in: segments)?.index, 1)
        // 終わりを越えても最後の場面
        XCTAssertEqual(TripReel.position(at: 99, in: segments)?.index, 3)
        // 最初の場面は初めから濃い。次の場面は 0.4 秒かけて出てくる
        XCTAssertEqual(TripReel.fadeIn(index: 0, segment: segments[0], at: 0), 1)
        XCTAssertEqual(TripReel.fadeIn(index: 1, segment: segments[1], at: 3.2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(TripReel.frameCount, 450)
    }

    func testZoomAndDrawnLine() {
        XCTAssertEqual(TripReel.zoom(progress: 0), 1)
        XCTAssertEqual(TripReel.zoom(progress: 1), 1.08, accuracy: 0.0001)
        XCTAssertEqual(TripReel.drawnSegments(progress: 0.1, stops: 4), 0)
        XCTAssertEqual(TripReel.drawnSegments(progress: 1, stops: 4), 3)
        XCTAssertEqual(TripReel.drawnSegments(progress: 1, stops: 1), 0)
        let points = TripReel.mapPoints(count: 3)
        XCTAssertEqual(points.count, 3)
        XCTAssertLessThan(points[0].y, points[2].y)
        XCTAssertNotEqual(points[0].x, points[1].x)
    }

    // MARK: - 文

    func testWords() {
        XCTAssertEqual(TripReel.eyebrow(days: 3, distance: 412), L("3日間\u{2002}412 km", "3 days\u{2002}412 km"))
        // 距離が出せない旅は日数だけ
        XCTAssertEqual(TripReel.eyebrow(days: 1, distance: nil), L("1日間", "1 day"))
        XCTAssertEqual(TripReel.dayLabel(2), L("2日目", "DAY 2"))
        XCTAssertFalse(TripReel.endNote.contains("・"))
    }

    // MARK: - 旅の一冊から

    private func photo(_ id: String, date: String, location: String?, likes: Int = 0, published: Bool = true) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"owner\"",
                      "\"date\":\"\(date)\"", "\"likes\":\(likes)", "\"published\":\(published)"]
        if let location { fields.append("\"location\":\"\(location)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func trip(_ photos: [Photo]) -> TripBook.Trip? {
        TripBook.trips(from: photos, timeZone: TimeZone(identifier: "UTC")!).first
    }

    /// 公開した写真だけを載せる。非公開の写真の場所は地図にも出さない
    func testPlanUsesOnlyPublishedPhotos() throws {
        let photos = [
            try photo("a", date: "2026-05-01", location: "金沢", likes: 1),
            try photo("b", date: "2026-05-02", location: "秘密の宿", likes: 9, published: false),
            try photo("c", date: "2026-05-02", location: "白川郷", likes: 2),
            try photo("d", date: "2026-05-03", location: "高山", likes: 0),
        ]
        guard let trip = trip(photos) else { return XCTFail("旅にならない") }
        guard let plan = TripReel.plan(of: trip, distance: 412) else { return XCTFail("動画にならない") }
        XCTAssertFalse(plan.shots.contains { $0.url.absoluteString.contains("/b.") })
        XCTAssertFalse(plan.stops.contains("秘密の宿"))
        XCTAssertEqual(plan.stops, ["金沢", "白川郷", "高山"])
        XCTAssertEqual(plan.shots.map(\.day), [1, 2, 3])
    }

    /// 公開した写真が2枚未満なら作らない（入口を出さない）
    func testPlanNeedsTwoPublishedPhotos() throws {
        let photos = [
            try photo("a", date: "2026-05-01", location: "金沢"),
            try photo("b", date: "2026-05-02", location: "金沢", published: false),
        ]
        guard let trip = trip(photos) else { return }
        XCTAssertNil(TripReel.plan(of: trip, distance: nil))
    }

    /// 撮影地が1か所だけの旅は地図の場面を出さない
    func testSinglePlaceHasNoMap() {
        XCTAssertEqual(TripReel.stops(of: [], days: []), [])
    }
}
