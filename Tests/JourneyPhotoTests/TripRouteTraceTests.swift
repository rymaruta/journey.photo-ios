import SwiftUI
import XCTest
@testable import JourneyPhoto

/// 「たどった場所」の線を指でなぞる決まり（2026-12-22・`TripRouteTrace`）。
/// 線の上の位置と写真の対応、玉が線の上に居ること、窓を出す境目を、値で見張る
final class TripRouteTraceTests: XCTestCase {

    private typealias Track = TripRouteTrace.Track
    private let utc = TimeZone(identifier: "UTC")!

    private func shot(_ id: String, day: String = "2026-11-21", time: String? = nil, place: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"owner\"", "\"date\":\"\(day)\""]
        if let place { fields.append("\"location\":\"\(place)\"") }
        if let time { fields.append("\"exif\":{\"dateTimeOriginal\":\"\(day)T\(time):00\"}") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func trip(_ photos: [Photo]) throws -> TripBook.Trip {
        try XCTUnwrap(TripBook.trips(from: photos, timeZone: utc).first)
    }

    /// 写真ごとの場所の番号の並びを、場所ごとの枚数から作る
    private func stops(_ counts: [Int]) -> [Int] {
        counts.enumerated().flatMap { Array(repeating: $0.offset, count: $0.element) }
    }

    private func track(_ counts: [Int], shown: [Int]? = nil) throws -> Track {
        try XCTUnwrap(Track(stopOfPhoto: stops(counts), shownStops: shown ?? Array(counts.indices)))
    }

    // MARK: - 線の上の位置と写真

    /// 🔴 どの写真も「写真 → 位置 → 写真」で元に戻り、位置は旅の順に右へ進む（場所ごとに枚数が違う、50枚以上、抜いた場所がある）
    func testEveryPhotoHasItsOwnPlaceOnTheLine() throws {
        let cases: [(counts: [Int], shown: [Int]?)] = [
            ([1, 1, 1], nil), ([5, 1, 9, 2], nil), ([1, 2], nil), ([2, 1], nil), ([60, 1], nil), ([1, 70, 3, 25, 1, 12], nil),
            ([3, 1, 4, 1, 5, 9, 2, 6], [0, 1, 3, 4, 6, 7]), ([1, 1, 1, 1, 1], [0, 4]),
        ]
        for (counts, shown) in cases {
            let track = try track(counts, shown: shown)
            var previous = -1.0
            for index in 0..<track.photoCount {
                let place = track.position(ofPhoto: index)
                XCTAssertEqual(track.photo(at: place), index, "\(counts) の \(index) 枚目へ戻らない")
                XCTAssertGreaterThan(place, previous, "\(counts) の \(index) 枚目が前の写真より左に居る")
                previous = place
            }
            XCTAssertEqual(track.position(ofPhoto: 0), 0, "触る前の玉が最初の丸に居ない")
            XCTAssertEqual(track.position(ofPhoto: track.photoCount - 1), track.end, "最後の写真が最後の丸に居ない")
        }
    }

    /// 丸の上ではその場所の写真、隣の丸との真ん中で次の場所へ替わる
    func testPlaceChangesHalfwayBetweenDots() throws {
        let counts = [5, 1, 9, 2]
        let track = try track(counts), stop = stops(counts)
        for dot in 0..<counts.count {
            XCTAssertEqual(stop[track.photo(at: Double(dot))], dot, "丸 \(dot + 1) の上で別の場所の写真が出た")
            if dot > 0 {
                XCTAssertEqual(stop[track.photo(at: Double(dot) - 0.51)], dot - 1)
                XCTAssertEqual(stop[track.photo(at: Double(dot) - 0.49)], dot)
            }
        }
        // 1枚だけの場所は、その丸の上で止まる
        XCTAssertEqual(track.position(ofPhoto: 5), 1)
    }

    /// 図から抜いた場所の写真は、残した丸と丸の間に居る
    func testDroppedPlacesSitBetweenShownDots() throws {
        let track = try track([1, 1, 1, 1, 1], shown: [0, 4])
        XCTAssertEqual(track.dotCount, 2)
        XCTAssertEqual((0..<5).map { track.position(ofPhoto: $0) }, [0, 0.25, 0.5, 0.75, 1])
    }

    // MARK: - 指の横の位置

    /// 指の横の位置は丸の並びにそのまま比例する。端を越えた指は端の写真
    func testFingerPositionClampsAtBothEnds() throws {
        let track = try track([2, 3, 1, 2])
        let width = 350.0
        let xs = TripRouteLayout.layout(count: 4, width: CGFloat(width)).points.map { Double($0.x) }
        for (dot, x) in xs.enumerated() { XCTAssertEqual(track.position(x: x, width: width), Double(dot), accuracy: 0.0001) }
        XCTAssertEqual(track.position(x: (xs[1] + xs[2]) / 2, width: width), 1.5, accuracy: 0.0001)
        for x in [-400.0, 0, xs[0]] { XCTAssertEqual(track.photo(at: track.position(x: x, width: width)), 0) }
        for x in [xs[3], width, 2000] { XCTAssertEqual(track.photo(at: track.position(x: x, width: width)), 7) }
        XCTAssertEqual(track.photo(at: -3), 0)
        XCTAssertEqual(track.photo(at: 99), 7)
        XCTAssertEqual(track.position(ofPhoto: -1), 0)
        XCTAssertEqual(track.position(ofPhoto: 99), track.end)
    }

    /// 幅が狭く丸が1か所に重なる図では、指で動かさない（数にならない値を出さない）
    func testNarrowWidthStaysAtTheFirstPhoto() throws {
        let track = try track([2, 2])
        for width in [0.0, 40, Double(TripRouteLayout.inset * 2)] {
            XCTAssertEqual(track.position(x: 30, width: width), 0)
        }
        let points = TripRouteLayout.layout(count: 2, width: 40).points
        let ball = try XCTUnwrap(TripRouteLayout.walked(TripRouteLayout.curves(points), to: 0.5).last?.to)
        XCTAssertEqual(ball.x, TripRouteLayout.inset)
        XCTAssertTrue(ball.y.isFinite)
    }

    // MARK: - 玉は線の上

    /// 🔴 玉は指の真上の、曲線の上の本当の点に居る。丸の番号の所では丸の中心
    func testBallStaysOnTheCurve() throws {
        for count in 2...TripBookReading.routeStopLimit {
            let points = TripRouteLayout.layout(count: count, width: 350).points
            let curves = TripRouteLayout.curves(points)
            XCTAssertEqual(curves.count, count - 1)
            for step in 0...(count - 1) * 20 {
                let position = Double(step) / 20
                let walked = TripRouteLayout.walked(curves, to: position)
                let ball = try XCTUnwrap(walked.last?.to)
                let gap = points[1].x - points[0].x
                XCTAssertEqual(ball.x, points[0].x + gap * CGFloat(position), accuracy: 0.01, "玉が指の横の位置とずれた")
                // 元の曲線の式で同じ横の位置の高さを引き直して比べる（横は 1.5u − 1.5u² + u³、縦は 3u² − 2u³ の割合で進む）
                let index = min(count - 2, Int(position)), fraction = position - Double(index)
                var low = 0.0, high = 1.0
                for _ in 0..<60 {
                    let u = (low + high) / 2
                    if 1.5 * u - 1.5 * u * u + u * u * u < fraction { low = u } else { high = u }
                }
                let rise = 3 * low * low - 2 * low * low * low
                let y = Double(points[index].y) + Double(points[index + 1].y - points[index].y) * rise
                XCTAssertEqual(Double(ball.y), y, accuracy: 0.01, "玉が線から外れた n=\(count) 位置=\(position)")
                XCTAssertEqual(walked.first?.from, points[0], "通った線が最初の丸から始まらない")
            }
            for (dot, point) in points.enumerated() {
                XCTAssertEqual(TripRouteLayout.walked(curves, to: Double(dot)).last?.to, point)
            }
        }
        XCTAssertTrue(TripRouteLayout.walked([], to: 1).isEmpty)
        XCTAssertTrue(TripRouteLayout.curves([CGPoint(x: 1, y: 1)]).isEmpty)
    }

    /// 途中で割った曲線は、元の曲線の前の部分そのもの（通った所の太い線が、下の細い線とずれない）
    func testWalkedPartOverlapsTheLine() throws {
        let curve = TripRouteLayout.Curve(from: CGPoint(x: 44, y: 47), to: CGPoint(x: 144, y: 19))
        let half = curve.head(toFraction: 0.5)
        XCTAssertEqual(half.to.x, 94, accuracy: 0.01)
        XCTAssertEqual(half.to.y, 33, accuracy: 0.01)
        XCTAssertEqual(half.head(toFraction: 1), half)
        let quarter = curve.head(toFraction: 0.25), again = half.head(toFraction: 0.5)
        XCTAssertEqual(quarter.to.x, again.to.x, accuracy: 0.01)
        XCTAssertEqual(quarter.to.y, again.to.y, accuracy: 0.01)
    }

    // MARK: - 手ごたえ

    /// 丸に着いたときに1回。離れるとき、丸の間、動いていないときは数えない
    func testPassingADotIsCountedOnce() throws {
        let track = try track([1, 1, 1, 1])
        XCTAssertTrue(track.passesDot(from: 0.9, to: 1.1))
        XCTAssertTrue(track.passesDot(from: 1.1, to: 0.9))
        XCTAssertTrue(track.passesDot(from: 0.9, to: 1), "丸にちょうど着いた")
        XCTAssertTrue(track.passesDot(from: 0.2, to: 0), "左の端の丸に着いた")
        XCTAssertTrue(track.passesDot(from: 2.8, to: 3), "右の端の丸に着いた")
        XCTAssertFalse(track.passesDot(from: 1, to: 1.2), "丸から離れただけ")
        XCTAssertFalse(track.passesDot(from: 1, to: 0.8), "丸から離れただけ")
        XCTAssertFalse(track.passesDot(from: 1.2, to: 1.8))
        XCTAssertFalse(track.passesDot(from: 1, to: 1))
        XCTAssertEqual(track.dotNumber(at: 2), 3)
        XCTAssertNil(track.dotNumber(at: 1.5))
    }

    // MARK: - 窓を出す境目

    /// 🔴 写真が3枚以上で、場所が2つ以上の旅だけ。1か所、2枚まで、写真の無い場所は、今までの図のまま
    func testWindowNeedsThreePhotosAndTwoPlaces() {
        XCTAssertNotNil(Track(stopOfPhoto: [0, 0, 1], shownStops: [0, 1]))
        XCTAssertNil(Track(stopOfPhoto: [0, 1], shownStops: [0, 1]), "2枚の旅に窓を出した")
        XCTAssertNil(Track(stopOfPhoto: [0], shownStops: [0]))
        XCTAssertNil(Track(stopOfPhoto: [], shownStops: []))
        XCTAssertNil(Track(stopOfPhoto: [0, 0, 0, 0], shownStops: [0]), "1か所の旅に窓を出した")
        XCTAssertNil(Track(stopOfPhoto: [0, 0, 0, 0], shownStops: []))
        XCTAssertNil(Track(stopOfPhoto: [0, 0, 2, 2], shownStops: [0, 1, 2]), "写真の無い場所がある")
        XCTAssertNil(Track(stopOfPhoto: [0, 1, 0], shownStops: [0, 1]), "旅の順でない")
        XCTAssertNil(Track(stopOfPhoto: [0, 1, 2], shownStops: [0, 1]), "最後の場所が図に無い")
    }

    // MARK: - 一冊から作る

    /// 同じ場所に戻る旅、撮影地の無い写真、時刻の無い写真
    func testFramesFollowTheTrip() throws {
        let trip = try trip([
            try shot("a", time: "07:12"),
            try shot("b", time: "08:00", place: "金沢"),
            try shot("c", day: "2026-11-22", place: "白川郷"),
            try shot("d", day: "2026-11-22", time: "13:05"),
            try shot("e", day: "2026-11-23", time: "09:30", place: "金沢"),
        ])
        let summary = TripBookReading.summary(of: trip)
        XCTAssertEqual(summary.stops.map(\.place), ["金沢", "白川郷", "金沢"])
        let walk = TripBook.routeWalk(of: trip)
        XCTAssertEqual(walk.stopOfPhoto, [0, 0, 1, 1, 2], "撮影地の無い写真は、直前に居た場所（最初より前なら最初の場所）")
        let now = try XCTUnwrap(ServerDate.parse("2026-12-22T00:00:00Z"))
        let trace = try XCTUnwrap(TripRouteTrace.make(of: trip, walk: walk, shownStops: [0, 1, 2], now: now))
        XCTAssertEqual(trace.frames.map(\.photo.id), trip.photos.map(\.id))
        XCTAssertEqual(trace.frames.map(\.place), ["金沢", "金沢", "白川郷", "白川郷", "金沢"])
        let day = { (d: Int) in TakenDay.label(year: 2026, month: 11, day: d, now: now) }
        XCTAssertEqual(trace.frames[0].time, day(21) + PhotoMetaLine.separator + "07:12")
        XCTAssertEqual(trace.frames[2].time, day(22), "時刻の無い写真は日付だけ")
        XCTAssertEqual(trace.track.dotCount, 3)
        XCTAssertEqual(trace.spoken(4), ["金沢", day(23) + PhotoMetaLine.separator + "09:30",
                                         L("5枚中5枚目", "Photo 5 of 5")].joined(separator: L("、", ", ")))
        XCTAssertEqual(trace.spoken(9), "")
    }

    /// 撮影日の無い写真（投稿した日でまとめた一冊）は「1日目」
    func testUndatedPhotoSaysTheDay() throws {
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"u","src":"https://x/u.jpg","location":"金沢","createdAt":"2026-11-22T03:00:00Z"}"#.utf8))
        let start = try XCTUnwrap(TripBook.day(of: try shot("a"), in: utc))
        let trip = TripBook.Trip(id: "t", place: "金沢", start: start, end: start,
                                 photos: [try shot("a", place: "白川郷"), try shot("b"), photo], timeZone: utc)
        let trace = try XCTUnwrap(TripBookReading.summary(of: trip).trace)
        XCTAssertEqual(trace.frames[2].time, TripBookRouteCard.spokenDay(2))
    }

    /// 場所が6つを超える旅は丸を抜くが、抜いた場所の写真もその場所の名前で出る。丸の並びは前と同じ
    func testLongTripKeepsEveryPhoto() throws {
        let places = ["金沢", "白山", "福井", "敦賀", "小浜", "舞鶴", "天橋立", "城崎"]
        let photos = try places.enumerated().flatMap { index, place in
            try (0..<7).map { try shot("p\(index)-\($0)", place: place) }
        }
        let summary = TripBookReading.summary(of: try trip(photos))
        let trace = try XCTUnwrap(summary.trace)
        XCTAssertEqual(trace.frames.count, 56)
        XCTAssertEqual(trace.track.photoCount, 56)
        XCTAssertEqual(trace.track.dotCount, summary.stops.count)
        XCTAssertEqual(summary.stops.count, TripBookReading.routeStopLimit)
        XCTAssertEqual(Set(trace.frames.map(\.place)), Set(places), "抜いた場所の名前が消えた")
        // 丸の上では、行と同じ場所の写真
        for (dot, stop) in summary.stops.enumerated() {
            XCTAssertEqual(trace.frames[trace.track.photo(at: Double(dot))].place, stop.place)
        }
    }

    /// 写真か場所が足りない旅は、図があっても窓を出さない
    func testShortTripsKeepTheOldCard() throws {
        let two = TripBookReading.summary(of: try trip([try shot("a", place: "金沢"), try shot("b", place: "福井")]))
        XCTAssertEqual(two.stops.count, 2)
        XCTAssertNil(two.trace)
        let one = TripBookReading.summary(of: try trip([try shot("a", place: "金沢"), try shot("b", place: "金沢"), try shot("c", place: "金沢")]))
        XCTAssertTrue(one.stops.isEmpty)
        XCTAssertNil(one.trace)
    }

    // MARK: - 指の見分けと先読み

    /// 縦に動かし始めた指、斜めで縦が勝つ指、左の端からの指は受けない（日めくりと同じ見分け方）
    func testOnlySidewaysFingersTrace() {
        XCTAssertTrue(TripBookPageFlip.isSideways(dx: 12, dy: 3, startX: 100))
        XCTAssertTrue(TripBookPageFlip.isSideways(dx: -12, dy: 3, startX: 100))
        XCTAssertFalse(TripBookPageFlip.isSideways(dx: 3, dy: 12, startX: 100))
        XCTAssertFalse(TripBookPageFlip.isSideways(dx: 10, dy: 10, startX: 100))
        XCTAssertFalse(TripBookPageFlip.isSideways(dx: 0, dy: 0, startX: 100))
        XCTAssertFalse(TripBookPageFlip.isSideways(dx: 20, dy: 0, startX: TripBookPageFlip.backEdge))
    }

    /// 先に読む順は近い写真から（次を前より先に）。端を越えず、同じ写真を2度入れない
    func testLoadOrderStartsNearby() {
        XCTAssertEqual(TripRouteTrace.loadOrder(around: 2, count: 6, radius: 2), [2, 3, 1, 4, 0])
        XCTAssertEqual(TripRouteTrace.loadOrder(around: 0, count: 4, radius: 9), [0, 1, 2, 3])
        XCTAssertEqual(TripRouteTrace.loadOrder(around: 9, count: 3, radius: 9), [2, 1, 0])
        XCTAssertEqual(TripRouteTrace.loadOrder(around: 1, count: 3, radius: 0), [1])
        XCTAssertEqual(TripRouteTrace.loadOrder(around: 0, count: 0, radius: 3), [])
    }

    /// 見本（`-JPPreviewTripShelf trace`）は、なぞれる一冊になっている（UI テスト `testTripBookRouteTrace` が使う）
    func testPreviewBookCanBeTraced() throws {
        let photos = try (0..<8).map { try shot("p\($0)", day: "2023-01-01", place: "どこか") }
        let trip = try XCTUnwrap(PreviewTripShelf.trace(photos: photos).first)
        let summary = TripBookReading.summary(of: trip)
        XCTAssertEqual(summary.stops.map(\.place), ["兼六園", "ひがし茶屋街", "近江町市場", "内灘海岸"])
        XCTAssertEqual(summary.dayIDs, ["day-1", "day-2"])
        XCTAssertEqual(summary.trace?.frames.count, 8)
        XCTAssertTrue(try XCTUnwrap(summary.trace?.frames[3].time).hasSuffix("16:20"))
        XCTAssertEqual(PreviewTripShelf.trace(photos: []), [])
    }
}

/// なぞる段取り（`TripTraceModel`）: 指の動き、離したとき、写真が消えたとき、一言の覚え
@MainActor
final class TripTraceModelTests: XCTestCase {

    private let width = 350.0

    /// 場所ごとの枚数から、なぞる並びを作る（写真の id は通し番号）
    /// 窓の下の場所の名前は、字の大きさごとに行の数が決まっていて、長い名前でも段の高さが動かない
    func testPlaceLinesDependOnlyOnTheTextSize() {
        XCTAssertEqual(TripTracePicture.placeLines(.large), 1)
        XCTAssertEqual(TripTracePicture.placeLines(.xxxLarge), 1)
        XCTAssertEqual(TripTracePicture.placeLines(.accessibility3), 2)
    }

    private func trace(_ counts: [Int], dropping dropped: Set<String> = []) throws -> TripRouteTrace {
        var id = 0
        var photos: [Photo] = []
        for (stop, count) in counts.enumerated() {
            for _ in 0..<count {
                // 画像の置き場は空（段取りの試験で通信をしない）
                photos.append(try JSONDecoder.api.decode(Photo.self, from: Data(
                    #"{"id":"p\#(id)","src":"","date":"2026-11-21","location":"場所\#(stop)"}"#.utf8)))
                id += 1
            }
        }
        photos.removeAll { dropped.contains($0.id) }
        let start = try XCTUnwrap(TripBook.day(of: photos[0]))
        return try XCTUnwrap(TripBookReading.summary(of: TripBook.Trip(id: "t", place: "", start: start, end: start, photos: photos)).trace)
    }

    private func defaults() throws -> UserDefaults {
        let name = "TripTraceModelTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    private func model(_ trace: TripRouteTrace?, defaults: UserDefaults? = nil) throws -> TripTraceModel {
        let model = TripTraceModel(trace: trace, defaults: try defaults ?? self.defaults())
        addTeardownBlock { @MainActor in model.stopLoading() }
        return model
    }

    private func x(_ dot: Int, of count: Int) -> Double {
        Double(TripRouteLayout.layout(count: count, width: CGFloat(width)).points[dot].x)
    }

    /// 触る前は1か所目。なぞると替わり、離すとその写真で止まって、玉がその写真の場所へ寄る
    func testFollowAndRelease() throws {
        let trace = try trace([2, 3, 1])
        let model = try model(trace)
        XCTAssertEqual(model.frame?.photo.id, "p0")
        XCTAssertEqual(model.ball.position, 0)
        let middle = x(1, of: 3)
        model.follow(x: middle - 5, width: width)
        XCTAssertTrue(model.isDragging)
        XCTAssertEqual(model.ball.passes, 0, "指を置いた所へ来るだけで手ごたえを出した")
        model.follow(x: middle + 5, width: width)
        XCTAssertEqual(model.ball.passes, 1)
        XCTAssertEqual(model.frame?.place, "場所1")
        let index = model.index
        model.release(reduceMotion: true)
        XCTAssertFalse(model.isDragging)
        XCTAssertEqual(model.index, index, "離したら写真が替わった")
        XCTAssertEqual(model.ball.position, trace.track.position(ofPhoto: index))
        XCTAssertEqual(model.ball.passes, 1, "寄る動きで手ごたえを出した")
        model.follow(x: 9999, width: width)
        XCTAssertEqual(model.frame?.photo.id, "p5")
        model.release(reduceMotion: true)
    }

    /// 線を押した所と、読み上げの1枚ずつ。端で止まる
    func testJumpAndStep() throws {
        let model = try model(try trace([2, 1, 2]))
        model.jump(x: x(1, of: 3), width: width, reduceMotion: true)
        XCTAssertEqual(model.frame?.photo.id, "p2")
        model.step(1, reduceMotion: true)
        XCTAssertEqual(model.frame?.photo.id, "p3")
        for _ in 0..<5 { model.step(1, reduceMotion: true) }
        XCTAssertEqual(model.frame?.photo.id, "p4")
        for _ in 0..<9 { model.step(-1, reduceMotion: true) }
        XCTAssertEqual(model.frame?.photo.id, "p0")
        XCTAssertFalse(model.isDragging)
    }

    /// 🔴 写真を消して戻ったとき: 見ていた写真が残っていればその写真のまま、消えていれば同じあたり。玉も正しい場所
    func testDeletedPhotoKeepsThePlace() throws {
        let model = try model(try trace([2, 3, 2]))
        model.jump(x: x(1, of: 3), width: width, reduceMotion: true)
        model.step(1, reduceMotion: true)
        XCTAssertEqual(model.frame?.photo.id, "p4")
        let fewer = try trace([2, 3, 2], dropping: ["p0"])
        model.use(fewer)
        XCTAssertEqual(model.frame?.photo.id, "p4", "残っている写真から外れた")
        XCTAssertEqual(model.ball.position, fewer.track.position(ofPhoto: 3))
        let gone = try trace([2, 3, 2], dropping: ["p0", "p4"])
        model.use(gone)
        XCTAssertEqual(model.frame?.photo.id, "p5", "消えた写真のあたりに留まらない")
        XCTAssertEqual(model.ball.position, gone.track.position(ofPhoto: 3))
        // 最後の写真を見ていて、それが消えた
        model.follow(x: 9999, width: width)
        model.release(reduceMotion: true)
        let shorter = try trace([2, 3, 2], dropping: ["p0", "p4", "p6"])
        model.use(shorter)
        XCTAssertEqual(model.frame?.photo.id, "p5")
        XCTAssertEqual(model.ball.position, shorter.track.end)
        model.use(nil)
        XCTAssertNil(model.frame)
        model.follow(x: 100, width: width)
        XCTAssertFalse(model.isDragging, "並びの無い一冊で指を受けた")
    }

    /// 線の帯の上の指: 横に動かし始めたら線をなぞり、縦と左の端からは受けない。線の無い一冊では受けない。日めくりの見分けは変わらない
    func testBandTakesOnlySidewaysFingers() throws {
        let flip = DayFlipModel()
        flip.dayIDs = ["day-1", "day-2"]
        XCTAssertFalse(flip.beginsTrace(dx: 20, dy: 2, startX: 120), "線の無い一冊で受けた")
        let model = try model(try trace([2, 2]))
        flip.tracer = model
        XCTAssertTrue(flip.beginsTrace(dx: 20, dy: 2, startX: 120), "めくる日の無い右向きでも、線はなぞれる")
        XCTAssertTrue(flip.beginsTrace(dx: -20, dy: 2, startX: 120))
        XCTAssertFalse(flip.beginsTrace(dx: 4, dy: 20, startX: 120), "縦の送りを取った")
        XCTAssertFalse(flip.beginsTrace(dx: 20, dy: 2, startX: 10), "左の端からの「戻る」を取った")
        XCTAssertFalse(flip.begins(dx: 20, dy: 2, startX: 120), "表紙で右へ払う指を日めくりが取った")
        XCTAssertTrue(flip.begins(dx: -20, dy: 2, startX: 120))
    }

    /// 一言: 一度なぞるまで出し、次に開いたときからは場所ごと出さない。なぞった画面では場所を残す
    func testHintIsShownUntilTracedOnce() throws {
        let defaults = try defaults()
        let trace = try trace([2, 2])
        let first = try model(trace, defaults: defaults)
        XCTAssertTrue(first.showsHint)
        first.step(1, reduceMotion: true)
        XCTAssertFalse(first.isTraced, "読み上げの操作で一言を消した")
        first.follow(x: 100, width: width)
        first.release(reduceMotion: true)
        XCTAssertTrue(first.isTraced)
        XCTAssertTrue(first.showsHint, "なぞった画面で場所を詰めた（下の行が動く）")
        XCTAssertFalse(try model(trace, defaults: defaults).showsHint)
    }
}
