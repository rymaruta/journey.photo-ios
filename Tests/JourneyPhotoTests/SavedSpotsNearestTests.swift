import XCTest
@testable import JourneyPhoto

/// 行きたい場所を現在地から近い順に並べる（`SavedSpotsNearest`・2026-12-26）
final class SavedSpotsNearestTests: XCTestCase {

    private let kyotoStation = Photo.Coords(lat: 34.99, lng: 135.76)

    private func place(_ slug: String, _ lat: Double?, _ lng: Double?) -> DerivedSpot.Place {
        let coords: Photo.Coords? = lat.flatMap { lat in lng.map { Photo.Coords(lat: lat, lng: $0) } }
        return DerivedSpot.Place(label: slug, slug: slug, photos: [], broader: [], categories: [], coords: coords)
    }

    private func split(_ places: [DerivedSpot.Place]) -> SavedSpotsMap.Split {
        SavedSpotsMap.split(places: places, officialRows: [])
    }

    private var mixed: SavedSpotsMap.Split {
        split([place("goryokaku", 41.80, 140.76), place("nowhere-b", nil, nil), place("kenrokuen", 36.56, 136.66),
               place("fushimi", 34.97, 135.77), place("nowhere-a", nil, nil)])
    }

    /// 近い所が先、座標の無い所は後ろに今までの順で。距離は座標のある所にだけ付く
    func testNearestFirstThenUnplacedInOriginalOrder() {
        let rows = SavedSpotsNearest.rows(mixed, from: kyotoStation)
        XCTAssertEqual(rows.items.map(\.key), ["fushimi", "kenrokuen", "goryokaku", "nowhere-b", "nowhere-a"])
        XCTAssertTrue(rows.isNearestFirst)
        XCTAssertEqual(rows.items.map(rows.distance), ["約2.4km", "約193km", "約873km", nil, nil])
    }

    /// 位置の無い回と、壊れた位置は、今までの順のまま。距離も「近い順」も言わない
    func testWithoutLocationKeepsOrder() {
        for here in [nil, Photo.Coords(lat: .nan, lng: 135), Photo.Coords(lat: 95, lng: 135)] {
            let rows = SavedSpotsNearest.rows(mixed, from: here)
            XCTAssertEqual(rows.items.map(\.key), ["goryokaku", "kenrokuen", "fushimi", "nowhere-b", "nowhere-a"])
            XCTAssertFalse(rows.isNearestFirst)
            XCTAssertTrue(rows.km.isEmpty)
        }
    }

    /// 同じ距離なら今までの順（開くたびに入れ替わらない）
    func testTiesKeepOrder() {
        let same = (0..<40).map { place("p\($0)", 35.0, 135.5) }
        XCTAssertEqual(SavedSpotsNearest.rows(split(same), from: kyotoStation).items.map(\.key), same.map(\.slug))
    }

    /// 0件と1件。1件には距離は付くが「近い順」とは言わない
    func testNoneAndOne() {
        XCTAssertTrue(SavedSpotsNearest.rows(split([]), from: kyotoStation).items.isEmpty)
        let one = SavedSpotsNearest.rows(split([place("fushimi", 34.97, 135.77)]), from: kyotoStation)
        XCTAssertEqual(one.items.map(one.distance), ["約2.4km"])
        XCTAssertFalse(one.isNearestFirst)
    }

    /// 行きたい場所の地図の札は、一覧の行と同じ距離を言う。位置か座標が無ければ言わない
    func testCardDistanceMatchesRow() throws {
        let rows = SavedSpotsNearest.rows(mixed, from: kyotoStation)
        for item in rows.items {
            XCTAssertEqual(SavedSpotsNearest.distance(to: item, from: kyotoStation), rows.distance(of: item))
            XCTAssertNil(SavedSpotsNearest.distance(to: item, from: nil))
        }
        let near = SavedSpotsMap.item(place("here", 34.99, 135.76))
        XCTAssertEqual(SavedSpotsNearest.distance(to: near, from: kyotoStation), "1km以内")
    }

    /// 10分を過ぎた位置は「現在地」と言わない（朝に開いたまま別の町へ行った回）
    func testOldLocationIsNotHere() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(SavedSpotsNearest.isFresh(takenAt: now, now: now))
        XCTAssertTrue(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(-599), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(-600), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: now.addingTimeInterval(60), now: now))
        XCTAssertFalse(SavedSpotsNearest.isFresh(takenAt: nil, now: now))
    }

    private func fix(_ at: Date, lat: Double = 34.99) -> SavedSpotsNearest.Fix {
        SavedSpotsNearest.Fix(coords: Photo.Coords(lat: lat, lng: 135.76), takenAt: at)
    }

    func testHereIsKnownOnlyWhileFresh() {
        typealias N = SavedSpotsNearest
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = fix(now.addingTimeInterval(-3600))
        XCTAssertEqual(N.here(fix(now), finding: true, now: now), .known(fix(now)))
        XCTAssertEqual(N.here(old, finding: true, now: now), .finding)
        XCTAssertEqual(N.here(old, finding: false, now: now), .unknown)
        XCTAssertEqual(N.here(nil, finding: false, now: now), .unknown)
    }

    /// 取り直すのは、古くなった回と、前の1回が取れずに終わった回（圏外、断っていた人があとから設定で許した）。
    /// 最初の1回の途中と取れた直後は取り直さない（地図を現在地へ寄せる回を横取りしない）
    func testNeedsRefresh() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func needs(_ takenAt: Date?, _ state: CurrentLocation.State) -> Bool {
            SavedSpotsNearest.needsRefresh(takenAt: takenAt, state: state, now: now)
        }
        let located = CurrentLocation.State.located(latitude: 35, longitude: 135)
        XCTAssertTrue(needs(nil, .failed), "失敗した人が二度と取りに行かない")
        XCTAssertTrue(needs(nil, .denied), "あとから許した人が取りに行かない")
        for state in [CurrentLocation.State.idle, .asking, .locating, located] {
            XCTAssertFalse(needs(nil, state), "\(state)")
        }
        XCTAssertTrue(needs(now.addingTimeInterval(-601), located))
        XCTAssertTrue(needs(now.addingTimeInterval(-601), .failed), "取り直しに失敗した回も、次でまた試す")
        XCTAssertFalse(needs(now.addingTimeInterval(-60), located))
    }

    /// 地図の札の起点は新しい方。古いと分かって取り直したあとは、それより前の位置を使わない
    func testLatestFixIgnoresExpired() {
        typealias N = SavedSpotsNearest
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let given = fix(t0), own = fix(t0.addingTimeInterval(60), lat: 35)
        XCTAssertEqual(N.latest([given, nil], since: nil), given)
        XCTAssertEqual(N.latest([given, own], since: nil), own)
        XCTAssertEqual(N.latest([own, given], since: nil), own)
        let returned = t0.addingTimeInterval(3600)
        XCTAssertNil(N.latest([given, own], since: returned), "取れるまでの間に古い距離を出している")
        let renewed = fix(returned.addingTimeInterval(2), lat: 34.7)
        XCTAssertEqual(N.latest([given, renewed], since: returned), renewed)
        XCTAssertNil(N.latest([nil, nil], since: nil))
    }

    /// 決め直す間は、順を動かさずに距離と「近い順」だけ下げる
    func testWithoutDistanceKeepsOrder() {
        let rows = SavedSpotsNearest.rows(mixed, from: kyotoStation)
        let waiting = SavedSpotsNearest.withoutDistance(rows)
        XCTAssertEqual(waiting.items, rows.items)
        XCTAssertFalse(waiting.isNearestFirst)
        XCTAssertTrue(waiting.items.allSatisfy { waiting.distance(of: $0) == nil })
    }

    /// 背面へ行って戻った回だけ「戻った」と数える。通知の一覧を見ただけの出入りでは行を動かさない
    func testAwayMarkIgnoresShortInterruptions() {
        var mark = SavedSpotsNearest.AwayMark()
        XCTAssertFalse(mark.changed(isActive: false, isBackground: false))
        XCTAssertFalse(mark.changed(isActive: true, isBackground: false), "通知の一覧を見ただけで戻ったことにしている")
        XCTAssertFalse(mark.changed(isActive: false, isBackground: true))
        XCTAssertFalse(mark.changed(isActive: false, isBackground: false))
        XCTAssertTrue(mark.changed(isActive: true, isBackground: false))
        XCTAssertFalse(mark.changed(isActive: true, isBackground: false), "1回の戻りを2度数えている")
    }

    /// 開いた直後に位置を取っている最中なら少しだけ待つ。間に合わなければ位置なしで進み、分からない回は待たない。
    /// 取り直しを頼むのは1回だけ
    @MainActor
    func testOriginIsSettledOnce() async {
        var reads = 0, asks = 0
        let found = fix(Date(timeIntervalSince1970: 1_800_000_000))
        func settle(_ read: @escaping @MainActor () -> SavedSpotsNearest.Here) async -> SavedSpotsNearest.Fix? {
            reads = 0
            asks = 0
            return await SavedSpotsNearest.settle(.init(ask: { asks += 1 }, read: { reads += 1; return read() }),
                                                  tries: 5, pause: 1000)
        }
        let late = await settle { reads < 3 ? .finding : .known(found) }
        XCTAssertEqual(late, found)
        XCTAssertEqual(reads, 3)
        XCTAssertEqual(asks, 1)

        let never = await settle { .finding }
        XCTAssertNil(never)
        XCTAssertEqual(reads, 6)
        XCTAssertEqual(asks, 1, "待つ間に何度も頼んでいる")

        let unknown = await settle { .unknown }
        XCTAssertNil(unknown)
        XCTAssertEqual(reads, 1, "位置を許していない人を待たせている")
    }
}
