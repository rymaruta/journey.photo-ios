import XCTest
@testable import JourneyPhoto

/// すれちがいの置き場・電波・位置をつなぐ係（`PassCoordinator`）。電波と位置は差し替え、置き場は本物を使う
@MainActor
final class PassCoordinatorTests: XCTestCase {

    /// 差し替えの電波。載せた中身と、止めたかを覚える
    private final class FakeRadio: PassRadioLink {
        struct Sent: Equatable {
            var v3: Data?
            var v2: Data?
            var v1: Data?
            var foreground: Bool
        }
        var onReceive: (@MainActor @Sendable (PassExchange.Payload) -> Void)?
        var canConnect: (@MainActor @Sendable () -> Bool)?
        private(set) var sent: Sent?
        private(set) var stops = 0
        private(set) var asked = 0
        var isOn: Bool { sent != nil }

        func apply(payload next: Data?, v2: Data?, legacy: Data?, foreground: Bool) {
            sent = Sent(v3: next, v2: v2, v1: legacy, foreground: foreground)
        }
        func stop() { sent = nil; stops += 1 }
        func requestAuthorization() { asked += 1 }
    }

    /// 差し替えの位置。`hold` の間は地名の答えを返さない
    private final class FakePlaces: PassPlaceSource {
        var fix: Photo.Coords?
        private(set) var refreshes = 0
        var hold = false
        private(set) var asked = 0
        func recentFix(now: Date) -> Photo.Coords? { fix }
        func refresh() { refreshes += 1 }
        func placeName(for coords: Photo.Coords) async -> String? {
            asked += 1
            while hold { await Task.yield() }
            return "京都市"
        }
    }

    private static let tokyo = Photo.Coords(lat: 35.69, lng: 139.69)
    private static let kyoto = Photo.Coords(lat: 35.02, lng: 135.76)

    private var root: URL!
    private var defaults: UserDefaults!
    private var store: PassStore!
    private var radio: FakeRadio!
    private var places: FakePlaces!
    private var now = Date()
    private var pass: PassCoordinator!

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }

    private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))!
    }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("pass-\(UUID().uuidString)")
        defaults = UserDefaults(suiteName: "pass-\(UUID().uuidString)")!
        store = PassStore(root: root, defaults: defaults, calendar: calendar) { _, _, _, _ in }
        store.use(userId: "me")
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "mine"
        }
        radio = FakeRadio()
        places = FakePlaces()
        now = at(16, 10)
        pass = PassCoordinator(store: store, radio: radio, places: places, clock: { [unowned self] in self.now })
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func payload(_ id: String) -> PassExchange.Payload {
        PassExchange.Payload(photoId: id, showsFrom: true, note: "")
    }

    private func wait(until done: () -> Bool) async {
        for _ in 0..<500 where !done() { try? await Task.sleep(nanoseconds: 1_000_000) }
    }

    // MARK: - 日をまたぐ

    /// 🔴 **「旅のあいだ」は、日が替わったら止まる。** 裏ではこの係が呼ばれないので、相手を見つけたときに決め直す
    func testTravelingStopsWhenThePeerIsFoundOnTheNextDay() async {
        store.noteAway(true, now: now)
        pass.refresh()
        XCTAssertTrue(radio.isOn)
        XCTAssertEqual(radio.canConnect?(), true)
        now = at(17, 0, 5)
        XCTAssertEqual(radio.canConnect?(), false, "前の日の「旅のあいだ」のまま繋いだ")
        XCTAssertFalse(radio.isOn, "日をまたいでも乗車券を出し続けた")
    }

    /// 繋いでいる間に日をまたいだ回も、綴じずに止める
    func testReceivingAfterMidnightStops() async {
        store.noteAway(true, now: now)
        pass.refresh()
        now = at(17, 0, 1)
        radio.onReceive?(payload("p1"))
        XCTAssertFalse(radio.isOn)
        XCTAssertTrue(store.encounters.isEmpty)
    }

    /// 日付が変わった知らせ: 前面なら今日の位置を取り直し、旅先なら続けられる。背面では取りに行かない
    func testDayChangeAsksForTodaysPlaceInForeground() async {
        store.noteAway(true, now: now)
        pass.setForeground(true)
        let before = places.refreshes
        now = at(17, 0, 0)
        pass.dayChanged()
        XCTAssertFalse(radio.isOn, "前の日の印で交換を続けた")
        XCTAssertEqual(places.refreshes, before + 1, "0時をまたいだ人の位置を取り直さない（止まったままになる）")
        store.noteHome("東京都")
        pass.noteFix(Self.kyoto)
        XCTAssertTrue(radio.isOn, "旅先で0時をまたいだ人が止まったまま")
        pass.setForeground(false)
        let background = places.refreshes
        pass.dayChanged()
        XCTAssertEqual(places.refreshes, background)
    }

    // MARK: - オンにした・居住地が分かった

    /// 🔴 旅先でオンにした人は、その場で始まる（前は、アプリを閉じて開き直すまで始まらなかった）
    func testTurningOnAwayFromHomeStartsRightAway() async {
        store.noteHome("東京都")
        places.fix = Self.kyoto
        pass.turnedOn()
        XCTAssertTrue(radio.isOn, "旅先でオンにしたのに始まらない")
        XCTAssertEqual(places.refreshes, 0, "いまの位置があるのに取り直した")
        XCTAssertEqual(radio.asked, 1)
    }

    /// 位置が無ければ取り直しを頼み、答えが来たら始まる
    func testTurningOnWithoutAFixAsksForOne() async {
        store.noteHome("東京都")
        pass.turnedOn()
        XCTAssertFalse(radio.isOn)
        XCTAssertEqual(places.refreshes, 1, "家からの距離を調べない")
        pass.noteFix(Self.kyoto)
        XCTAssertTrue(radio.isOn)
    }

    /// 🔴 位置が先に取れていて、居住地を後から入れた回も始まる。同じ居住地では何もしない
    func testHomeComingAfterTheFixStarts() async {
        places.fix = Self.kyoto
        pass.turnedOn()
        XCTAssertFalse(radio.isOn, "家が分からないのに始まった")
        pass.noteHome("東京都")
        XCTAssertTrue(radio.isOn, "居住地を入れても始まらない")
        let (stops, refreshes) = (radio.stops, places.refreshes)
        pass.noteHome("東京都")
        pass.noteHome("東京都新宿区")
        XCTAssertEqual(radio.stops, stops)
        XCTAssertEqual(places.refreshes, refreshes, "都道府県が同じなのに位置を取り直した")
    }

    /// 🔴 前の居住地で決めた「家から離れている」を使い続けない（引っ越した先の家の近くで交換しない）
    func testMovingHomeForgetsTheOldDistance() async {
        store.noteHome("東京都")
        places.fix = Self.kyoto
        pass.turnedOn()
        XCTAssertTrue(radio.isOn)
        places.fix = nil
        pass.noteHome("京都府")
        XCTAssertFalse(radio.isOn, "新しい家の近くで、前の家からの距離のまま交換した")
        XCTAssertEqual(places.refreshes, 1)
        pass.noteFix(Self.tokyo)
        XCTAssertTrue(radio.isOn)
    }

    /// オフの人は、居住地を読んでも位置を取りに行かない
    func testOffPersonNeverAsksForAPlace() async {
        store.update { $0.enabled = false }
        pass.noteHome("東京都")
        pass.setForeground(true)
        pass.dayChanged()
        XCTAssertEqual(places.refreshes, 0)
        XCTAssertFalse(radio.isOn)
    }

    // MARK: - 1日の上限

    /// 🔴 上限の日は繋がない。**広告と探すのは続ける**（止めると、裏で日が替わっても受け取れない）。
    /// 1枚外せばまた受け取り、日が替わってもまた受け取る
    func testFullDayDoesNotConnectButKeepsAdvertising() async throws {
        store.update { $0.mode = .always }
        pass.refresh()
        for i in 0..<PassExchange.dailyLimit { XCTAssertNotNil(store.record(payload("p\(i)"), at: now)) }
        let stops = radio.stops
        XCTAssertEqual(radio.canConnect?(), false, "受け取れない相手に繋いだ")
        XCTAssertTrue(radio.isOn, "上限の日に広告まで止めた")
        XCTAssertEqual(radio.stops, stops)

        store.remove(try XCTUnwrap(store.encounters.first?.id))
        XCTAssertEqual(radio.canConnect?(), true, "1枚外しても受け取らない")
        XCTAssertNotNil(store.record(payload("again"), at: now))
        XCTAssertEqual(radio.canConnect?(), false)
        now = at(17, 0, 1)
        XCTAssertEqual(radio.canConnect?(), true, "日が替わっても受け取らない")
        XCTAssertTrue(radio.isOn)
    }

    // MARK: - 自分の写真を消した

    /// 🔴 乗車券の写真を消したら電波を止め、公開に戻したらまた出す
    func testOwnPhotoGoneStopsTheRadio() async {
        store.update { $0.mode = .always }
        pass.refresh()
        pass.ownPhotosGone(["mine"], for: "me")
        XCTAssertFalse(radio.isOn, "消した写真の乗車券を出し続けた")
        XCTAssertEqual(radio.canConnect?(), false)
        pass.ownPhotosPublished(["mine"], for: "me")
        XCTAssertTrue(radio.isOn)
    }

    // MARK: - 受け取る

    /// 🔴 地名を待っている間に人が替わったら、次の人の帳に綴じない
    func testPersonChangeWhileWaitingForThePlaceName() async {
        store.update { $0.mode = .always }
        places.fix = Self.kyoto
        places.hold = true
        radio.onReceive?(payload("p1"))
        await wait { places.asked == 1 }
        store.use(userId: "other")
        store.update {
            $0.enabled = true
            $0.cardPhotoId = "theirs"
        }
        places.hold = false
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(store.encounters.isEmpty, "前の人が受け取った分を次の人の帳に綴じた")
        store.use(userId: "me")
        // 替わらなければ、地名と一緒に綴じる
        radio.onReceive?(payload("p2"))
        await wait { !store.encounters.isEmpty }
        XCTAssertEqual(store.encounters.map(\.photoId), ["p2"])
        XCTAssertEqual(store.encounters.first?.placeName, "京都市")
    }

    /// 🔴 前の版のアプリとも交換できるよう、版 1・2・3 を一緒に渡す
    func testSendsAllThreeVersions() async throws {
        store.update {
            $0.mode = .always
            $0.note = "霧の朝"
            $0.destinationLabel = "金沢"
            $0.faceStyle = 4
        }
        pass.setForeground(true)
        let sent = try XCTUnwrap(radio.sent)
        XCTAssertTrue(sent.foreground)
        let v3 = try XCTUnwrap(sent.v3), v2 = try XCTUnwrap(sent.v2), v1 = try XCTUnwrap(sent.v1)
        XCTAssertEqual([v3.first, v2.first, v1.first], [3, 2, 1])
        XCTAssertEqual(PassExchange.decode(v3), store.payload)
        XCTAssertEqual(PassExchange.decode(v3)?.face, 4)
        XCTAssertEqual(PassExchange.decode(v2)?.destination, "金沢")
        XCTAssertEqual(PassExchange.decode(v1)?.note, "霧の朝")
        XCTAssertEqual(PassExchange.decode(v1)?.photoId, "mine")
        store.update { $0.enabled = false }
        pass.refresh()
        XCTAssertFalse(radio.isOn, "オフにしても出し続けた")
    }
}
