import XCTest
@testable import JourneyPhoto

/// 旅行プランの日程の画面の軽量化（2026-12-14・札 #899）。見た目と答えは変えない。
///
/// 固定したいのは:
///  1. 鍵の表（`TripPlanText.SpotLookup`）で引いた名前・骨組み・場所・地図の場所が、索引をなめたときと同じ
///     （同じ鍵が2つあれば先の行・名前は同じ鍵のどれか1行にあれば引けている）
///  2. 控え（`TripPlanDetailMemo`）は材料が変わったときだけ作り直す。撮影地の行は後から頼んだ分だけを入れる
///  3. 撮影地の行（`DerivedSpot.allMergedBySlug`）を主スレッドの外で作る
final class TripPlanLightweightTests: XCTestCase {

    private func spot(_ id: String, name: String, lat: Double? = nil, slug: String? = nil) throws -> OfficialSpot {
        var fields = ["\"spotId\":\"\(id)\"", "\"slug\":\"\(slug ?? id)\"", "\"name\":\"\(name)\"", "\"stage\":\"published\""]
        if let lat { fields.append("\"coords\":{\"lat\":\(lat),\"lng\":135.0}") }
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    private func place(_ slug: String, label: String, lat: Double?) -> DerivedSpot.Place {
        DerivedSpot.Place(label: label, slug: slug, photos: [], broader: [], categories: [],
                          coords: lat.map { Photo.Coords(lat: $0, lng: 136.0) })
    }

    /// 索引の材料: 同じ鍵の行が2つ（先は名前なし・後は名前あり）、名前なしだけの鍵、ふつうの行
    private func fixture() throws -> (index: [OfficialSpot], places: [DerivedSpot.Place], items: [TripItem]) {
        let index = try [
            spot("sp_a", name: "A", lat: 35.0),
            spot("sp_dup", name: "", lat: 35.2),
            spot("sp_dup", name: "後の行", lat: 35.3),
            spot("sp_blank", name: ""),
            spot("sp_c", name: "C", lat: nil),
        ]
        let places = [place("kanazawa", label: "金沢", lat: 36.5), place("kanazawa", label: "金沢（後）", lat: 36.6),
                      place("noto", label: "能登", lat: nil)]
        let items: [TripItem] = [
            .spot(spotId: "sp_a", note: nil), .spot(spotId: "sp_dup", note: "メモ"), .spot(spotId: "sp_blank", note: nil),
            .spot(spotId: "sp_gone", note: nil), .spot(spotId: "sp_c", note: nil),
            .location(slug: "kanazawa", note: nil), .location(slug: "noto", note: nil), .location(slug: "%E7%A9%BA", note: nil),
        ]
        return (index, places, items)
    }

    // MARK: - 1. 鍵の表

    func testLookupMatchesScanningTheIndex() throws {
        let (index, places, items) = try fixture()
        let lookup = TripPlanText.SpotLookup(index)
        // 同じ鍵が2つなら先の行（`first` と同じ）
        XCTAssertEqual(lookup.spot("sp_dup"), index[1])
        XCTAssertEqual(lookup.spot("sp_dup")?.name, "")
        XCTAssertNil(lookup.spot("sp_gone"))
        XCTAssertNil(lookup.spot(for: .location(slug: "kanazawa", note: nil)), "撮影地を観光スポットとして引いた")
        // 名前は同じ鍵のどれか1行にあれば引けている（`contains` と同じ）
        XCTAssertTrue(lookup.hasName("sp_dup"))
        XCTAssertFalse(lookup.hasName("sp_blank"))
        XCTAssertFalse(lookup.hasName("sp_gone"))

        for item in items {
            var expected: OfficialSpot?
            if case .spot(let id, _) = item { expected = index.first { $0.spotId == id } }
            XCTAssertEqual(lookup.spot(for: item), expected, "\(item)")
            XCTAssertEqual(TripPlanText.label(for: item, lookup: lookup, places: places),
                           TripPlanText.label(for: item, index: index, places: places), "\(item)")
            for loading in [true, false] {
                XCTAssertEqual(TripPlanText.isPending(item, lookup: lookup, loading: loading),
                               TripPlanText.isPending(item, index: index, loading: loading), "\(item) \(loading)")
                XCTAssertEqual(TripPlanText.displayName(for: item, lookup: lookup, places: places, loading: loading),
                               TripPlanText.displayName(for: item, index: index, places: places, loading: loading),
                               "\(item) \(loading)")
                XCTAssertEqual(TripDraft.place(for: item, lookup: lookup, places: places, loading: loading),
                               TripDraft.place(for: item, index: index, places: places, loading: loading), "\(item) \(loading)")
            }
        }
        // 先の行に名前が無い鍵: 名前は「読み込めませんでした」、骨組みにはしない（今の答えのまま）
        XCTAssertEqual(TripPlanText.label(for: items[1], lookup: lookup, places: places), TripPlanText.unresolvedSpot)
        XCTAssertFalse(TripPlanText.isPending(items[1], lookup: lookup, loading: true))
    }

    /// 空の索引（読み込む前）も同じ答え
    func testEmptyLookupMatchesEmptyIndex() throws {
        let (_, places, items) = try fixture()
        let lookup = TripPlanText.SpotLookup([])
        for item in items {
            XCTAssertEqual(TripDraft.place(for: item, lookup: lookup, places: places, loading: true),
                           TripDraft.place(for: item, index: [], places: places, loading: true))
            XCTAssertEqual(TripPlanText.displayName(for: item, lookup: lookup, places: [], loading: false),
                           TripPlanText.displayName(for: item, index: [], places: [], loading: false))
        }
    }

    /// 日の地図の場所（番号・名前・座標・経路の起点）も同じ
    func testDayMapStopsMatchScanningTheIndex() throws {
        let (index, places, items) = try fixture()
        let day = TripDay(items: items)
        let lookup = TripPlanText.SpotLookup(index)
        for start in [1, 4] {
            let viaLookup = TripDayMap.stops(of: day, lookup: lookup, places: places, startNumber: start)
            XCTAssertEqual(viaLookup, TripDayMap.stops(of: day, index: index, places: places, startNumber: start))
            XCTAssertEqual(viaLookup.first?.number, start)
        }
        // 同じ鍵の2行は先の行の座標
        XCTAssertEqual(TripDayMap.stops(of: day, lookup: lookup, places: places)[1].coords, index[1].coords)
        XCTAssertEqual(TripDayMap.stops(of: TripDay(items: []), lookup: lookup, places: places), [])
    }

    // MARK: - 2. 控え

    func testMemoRebuildsLookupOnlyWhenTheIndexChanges() throws {
        let memo = TripPlanDetailMemo()
        let first = try [spot("sp_a", name: "A")]
        XCTAssertNil(memo.lookup([]).spot("sp_a"))
        XCTAssertEqual(memo.lookup(first).spot("sp_a")?.name, "A")
        // 詳細を重ねた索引（中身が変わった）は作り直す
        let next = try [spot("sp_a", name: "A2"), spot("sp_b", name: "B")]
        XCTAssertEqual(memo.lookup(next).spot("sp_a")?.name, "A2")
        XCTAssertEqual(memo.lookup(next).spot("sp_b")?.name, "B")
        // 同じ中身の別の配列でも同じ答え
        let copy = try [spot("sp_a", name: "A2"), spot("sp_b", name: "B")]
        XCTAssertEqual(memo.lookup(copy).spot("sp_b")?.name, "B")
        // 空に戻れば空
        XCTAssertNil(memo.lookup([]).spot("sp_a"))
    }

    func testMemoMakesNeedsOnlyWhenItsInputsChange() throws {
        let memo = TripPlanDetailMemo()
        let index = try [spot("sp_a", name: "A"), spot("sp_b", name: "B")]
        var made = 0
        func needs(_ index: [OfficialSpot], ids: Set<String>, wanted: Set<String>) -> [OfficialSpot] {
            memo.needs(.init(index: index, ids: ids, wanted: wanted)) {
                made += 1
                return index.filter { ids.contains($0.spotId) }
            }
        }
        XCTAssertEqual(needs(index, ids: ["sp_a"], wanted: []).map(\.spotId), ["sp_a"])
        XCTAssertEqual(needs(index, ids: ["sp_a"], wanted: []).map(\.spotId), ["sp_a"])
        XCTAssertEqual(made, 1, "材料が同じなのに索引をなめ直した")
        XCTAssertEqual(needs(index, ids: ["sp_a", "sp_b"], wanted: []).map(\.spotId), ["sp_a", "sp_b"])
        XCTAssertEqual(needs(index, ids: ["sp_a", "sp_b"], wanted: ["SPOT-x"]).count, 2)
        XCTAssertEqual(made, 3, "日程か行きたい場所が変わったのに作り直していない")
        let detailed = try [spot("sp_a", name: "A（詳細）"), spot("sp_b", name: "B")]
        XCTAssertEqual(needs(detailed, ids: ["sp_a", "sp_b"], wanted: ["SPOT-x"]).first?.name, "A（詳細）")
        XCTAssertEqual(made, 4, "索引が変わったのに作り直していない")
    }

    /// 撮影地の行は、いちばん新しく頼んだ回の分だけを入れる（前の回が後からできても上書きしない）
    func testPlacesTicketsKeepOnlyTheLatestRequest() {
        let memo = TripPlanDetailMemo()
        let older = memo.startPlaces()
        let newer = memo.startPlaces()
        XCTAssertNotEqual(older, newer)
        XCTAssertFalse(memo.isLatestPlaces(older))
        XCTAssertTrue(memo.isLatestPlaces(newer))
    }

    // MARK: - 3. 画面のコードの形

    func testDetailViewLooksUpByKeyAndBuildsPlacesOffMain() throws {
        let detail = try AppSources.code("Sources/JourneyPhoto/Features/Trips/TripPlanDetailView.swift")
        // 描くたびの引き方は鍵の表（索引を頭からなめない）
        XCTAssertTrue(detail.contains("private var lookup: TripPlanText.SpotLookup { memo.lookup(index) }"))
        XCTAssertFalse(detail.contains("index.first { $0.spotId == id }"), "観光スポットを索引から1件ずつなめて引いている")
        XCTAssertFalse(detail.contains("Dictionary(index.map { ($0.spotId, $0) }"), "描くたびに索引の表を作っている")
        XCTAssertTrue(detail.contains("TripDayMap.stops(of: days[di], lookup: lookup, places: places,"))
        XCTAssertTrue(detail.contains("let stops = layout.mapStops(di)"), "日の節で地図の場所を作り直している")
        XCTAssertTrue(detail.contains("return memo.needs(.init(index: index, ids: ids, wanted: wanted))"))
        // 撮影地の行は主スレッドの外。後から頼んだ分だけ・積んでいる間は入れない
        XCTAssertTrue(detail.contains("await OffMain.run { DerivedSpot.allMergedBySlug(in: dropped.visible(photos)) }"))
        XCTAssertFalse(detail.contains("places = DerivedSpot.allMergedBySlug("), "撮影地の行を主スレッドで作っている")
        XCTAssertTrue(detail.contains("guard memo.isLatestPlaces(ticket), !needsFront || onTop else { return }"))
        XCTAssertTrue(detail.contains("async let builtPlaces = Self.buildPlaces(placesSource, dropped: placesDropped)"))
    }

    func testCreateFlowsBuildPlacesOffMain() throws {
        let create = try AppSources.code("Sources/JourneyPhoto/Features/Trips/TripCreatePickStep.swift")
        XCTAssertTrue(create.contains("await OffMain.run { DerivedSpot.allMergedBySlug(in: snapshot.visible(fetchedPhotos)) }"))
        XCTAssertFalse(create.contains("places = DerivedSpot.allMergedBySlug("))
        // 0件のときの「もしかして」（2026-12-26）。選んだ所は下の「選んだ場所」に重ねて出さない
        XCTAssertTrue(create.contains(".findsCloseSpots(query, in: index, into: $didYouMean)\n            if !close.isEmpty { section(SpotSuggest.heading, close) }"))
        XCTAssertTrue(create.contains("listed: Set((rows + close).map(\\.id))"))
        // 🔴 探している途中は「もしかして」を出さないのに、選んだ所を「選んだ場所」からも外していた
        XCTAssertTrue(create.contains("let close = loaded && rows.isEmpty && results?.query == query ?"))
        let wish = try AppSources.code("Sources/JourneyPhoto/Features/Trips/WishlistTripCreate.swift")
        XCTAssertTrue(wish.contains("let places = await OffMain.run { DerivedSpot.allMergedBySlug(in: snapshot.visible(photos)) }"))
    }
}
