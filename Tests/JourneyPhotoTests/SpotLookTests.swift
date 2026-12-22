import XCTest
@testable import JourneyPhoto

/// 観光スポットの頁の「下見」（空から見た立体の地図・2026-12-22）の決まり
final class SpotLookTests: XCTestCase {

    private let coords = Photo.Coords(lat: 34.35, lng: 130.88)

    // MARK: - 回し方

    /// 1周にかける時間のとおりに回り、1周で止まる。360 で折り返さない（折り返すと逆に回って見える）
    func testHeadingTurnsOnceAndStops() {
        let turn = SpotLook.turnSeconds
        XCTAssertEqual(SpotLook.heading(after: 0, from: 0), 0, accuracy: 0.001)
        XCTAssertEqual(SpotLook.heading(after: turn / 4, from: 0), 90, accuracy: 0.001)
        XCTAssertEqual(SpotLook.heading(after: turn, from: 0), 360, accuracy: 0.001)
        XCTAssertEqual(SpotLook.heading(after: turn / 2, from: 300), 480, accuracy: 0.001)
        XCTAssertEqual(SpotLook.heading(after: turn * 3, from: 20), 380, accuracy: 0.001, "1周で止まらない")
        XCTAssertEqual(SpotLook.heading(after: -5, from: 20), 20, accuracy: 0.001)
    }

    /// 酔わない速さ（1秒に 10度まで）
    func testTurnIsSlow() {
        XCTAssertLessThanOrEqual(360 / SpotLook.turnSeconds, 10)
    }

    /// 場所が決まり、触っておらず、「動きを減らす」でも省電力でもないときだけ回す
    func testSpinsOnlyWhenAllowed() {
        XCTAssertTrue(SpotLook.spins(settled: true, touched: false, reduceMotion: false, lowPower: false))
        XCTAssertFalse(SpotLook.spins(settled: false, touched: false, reduceMotion: false, lowPower: false))
        XCTAssertFalse(SpotLook.spins(settled: true, touched: true, reduceMotion: false, lowPower: false), "触ったのに回る")
        XCTAssertFalse(SpotLook.spins(settled: true, touched: false, reduceMotion: true, lowPower: false), "動きを減らす人に回す")
        XCTAssertFalse(SpotLook.spins(settled: true, touched: false, reduceMotion: false, lowPower: true))
    }

    func testStillArgument() {
        XCTAssertTrue(SpotLook.isStill(arguments: ["app", "-JPNoSpotLookSpin", "YES"]))
        XCTAssertFalse(SpotLook.isStill(arguments: ["app"]))
    }

    // MARK: - 広さと離れ方

    /// 広い場所ほど離れて見る。近づきすぎ、離れすぎは止める
    func testDistanceGrowsWithRadiusWithinRange() {
        XCTAssertEqual(SpotLook.distance(radius: 0), SpotLook.distanceRange.lowerBound)
        XCTAssertEqual(SpotLook.distance(radius: 400), 1_600, accuracy: 0.001)
        XCTAssertEqual(SpotLook.distance(radius: 50_000), SpotLook.distanceRange.upperBound)
        XCTAssertEqual(SpotLook.distance(radius: .infinity), SpotLook.distanceRange.upperBound)
        XCTAssertEqual(SpotLook.distance(radius: .nan), SpotLook.distanceRange.upperBound)
        XCTAssertLessThan(SpotLook.distance(radius: SpotLook.radius(category: "寺社")),
                          SpotLook.distance(radius: SpotLook.radius(category: "海岸")))
        XCTAssertLessThan(SpotLook.distance(radius: SpotLook.radius(category: "海岸")),
                          SpotLook.distance(radius: SpotLook.radius(category: "山岳")))
    }

    /// 種類が無い・知らない・前後に空白があるときも決まる
    func testRadiusForUnknownCategory() {
        XCTAssertEqual(SpotLook.radius(category: nil), SpotLook.radius(category: "寺社"))
        XCTAssertEqual(SpotLook.radius(category: "まだ無い種類"), SpotLook.radius(category: nil))
        XCTAssertEqual(SpotLook.radius(category: " 山岳 "), SpotLook.radius(category: "山岳"))
    }

    /// 索引の座標のままなら、丸めたずれを覆う広さで見せ、地上の写真は探さない（関係ない道を見せない）
    func testRoughTargetIsWideAndSkipsGround() {
        let small = SpotLook.roughTarget(coords: coords, category: "橋")
        XCTAssertEqual(small.radius, SpotLook.roughRadius)
        XCTAssertFalse(SpotLook.asksGround(small))
        XCTAssertGreaterThan(SpotLook.roughTarget(coords: coords, category: "山岳").radius, SpotLook.roughRadius)
    }

    /// 探し直せた地点は種類の広さで寄り、Apple の地点の方が広ければそちらに合わせる
    func testFoundTargetUsesTheWiderRadius() {
        let base = SpotLook.radius(category: "橋")
        XCTAssertEqual(SpotLook.foundTarget(coords: coords, category: "橋", measured: nil).radius, base)
        XCTAssertEqual(SpotLook.foundTarget(coords: coords, category: "橋", measured: 70).radius, base)
        XCTAssertEqual(SpotLook.foundTarget(coords: coords, category: "橋", measured: 950).radius, 950)
        XCTAssertTrue(SpotLook.asksGround(SpotLook.foundTarget(coords: coords, category: nil, measured: nil)))
    }

    // MARK: - 圏外

    /// 圏外で開いたら案内、電波が戻れば地図。一度出した地図は、途中で切れても案内に替えない
    func testMapNeedsAConnectionOnlyToOpen() {
        XCTAssertFalse(SpotLook.showsMap(offline: true, opened: false))
        XCTAssertTrue(SpotLook.showsMap(offline: false, opened: false))
        XCTAssertTrue(SpotLook.showsMap(offline: true, opened: true))
    }

    // MARK: - 札の並び

    /// 375 の画面で、頁の札の行の下の段（2つ）に名前が入る。前提の幅は印 20・余白 16×2・すき間 12×2 と、15pt の字5つ
    func testMapRowFitsTwoOnSmallPhone() async {
        let need: CGFloat = 20 + JPSpace.m * 2 + JPSpace.s * 2 + 15 * 5
        let row: CGFloat = 375 - JPSpace.m * 2
        XCTAssertTrue(ActionTilesLayout.fitsInOneRow(ideals: [need, need], available: row, spacing: JPSpace.xs, minScale: 1))
        // 上の札の行に4つ並べると「旅行プランに入れる」（13pt の字9つ）が入らない
        let trip: CGFloat = 13 * 9
        XCTAssertFalse(ActionTilesLayout.fitsInOneRow(ideals: Array(repeating: trip, count: 4), available: row,
                                                      spacing: JPSpace.xs, minScale: 0.923))
    }
}
