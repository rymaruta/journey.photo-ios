import XCTest
@testable import JourneyPhoto

/// 観光スポットの見出しで閉じた一覧（全国・海外・札 #524・`SpotPrefectureIndex`・`OfficialSpotIndexView.shown`）
final class SpotPrefectureIndexTests: XCTestCase {

    private func spot(_ slug: String, prefecture: String?, lat: Double, lng: Double,
                      stage: String = "published", country: String? = nil, image: Bool = false,
                      name: String? = nil) throws -> OfficialSpot {
        var fields: [String] = []
        if let prefecture { fields.append("\"prefecture\":\"\(prefecture)\"") }
        if let country { fields.append("\"country\":\"\(country)\"") }
        let region = fields.isEmpty ? "" : ",\"region\":{\(fields.joined(separator: ","))}"
        let picture = image
            ? ",\"image\":{\"url\":\"https://journey-photo.com/images/spots/\(slug).jpg\",\"author\":\"A\",\"license\":\"CC BY 4.0\"}"
            : ""
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(name ?? slug)\",\"stage\":\"\(stage)\"\(region)\(picture),\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}}".utf8))
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/JourneyPhoto/" + path), encoding: .utf8)
    }

    private func spots() throws -> [OfficialSpot] {
        [
            try spot("zojoji", prefecture: "東京都", lat: 35.657, lng: 139.748, image: true),
            try spot("meiji", prefecture: "東京都", lat: 35.676, lng: 139.699),
            try spot("minatomirai", prefecture: "神奈川県", lat: 35.457, lng: 139.632),
            try spot("kinkakuji", prefecture: "京都府", lat: 35.039, lng: 135.729, image: true),
            try spot("ginkakuji", prefecture: "京都府", lat: 35.027, lng: 135.798),
            try spot("kiyomizu", prefecture: "京都府", lat: 34.995, lng: 135.785),
            try spot("sapporo", prefecture: "北海道", lat: 43.06, lng: 141.35),
            // 下書きは数えない（地図の一覧と同じ）
            try spot("draft", prefecture: "沖縄県", lat: 26.2, lng: 127.7, stage: "draft"),
            // 🔴 フランスの「県」。県の札にしない
            try spot("versailles", prefecture: "イヴリーヌ県", lat: 48.80, lng: 2.12, country: "フランス"),
        ]
    }

    // MARK: - 一覧

    /// 全国の一覧は県を北から、国はその後。写真だけの段は出さない
    func testNationalSectionsOrder() throws {
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"p\",\"src\":\"/uploads/p.jpg\",\"location\":\"沖縄県那覇市\"}".utf8))
        let sections = RegionList.sections(photos: [photo], spots: try spots(),
                                           from: Photo.Coords(lat: 35.0, lng: 135.7))
        let national = SpotPrefectureIndex.nationalSections(sections)
        XCTAssertEqual(national.map(\.title), ["北海道", "東京都", "神奈川県", "京都府", "フランス"],
                       "起点（京都）があっても県の順は北から")
        XCTAssertFalse(national.contains { $0.key == .prefecture("沖縄県") }, "写真だけの段は出さない")
    }

    /// 一覧の探す欄は名前と別名で絞る（地図・探すと同じ当て方）
    func testFilterByNameAndAlias() throws {
        let byName = RegionList.sections(photos: [], spots: try spots(), query: "銀閣",
                                         aliases: ["ginkakuji": ["銀閣寺"]], from: nil)
        XCTAssertEqual(OfficialSpotIndexView.shown(byName, scope: .all).flatMap(\.spots).map(\.spot.slug), ["ginkakuji"])
        let none = RegionList.sections(photos: [], spots: try spots(), query: "存在しない", from: nil)
        XCTAssertTrue(OfficialSpotIndexView.shown(none, scope: .all).isEmpty)
        let scoped = RegionList.sections(photos: [], spots: try spots(), query: "meiji", from: nil)
        XCTAssertTrue(OfficialSpotIndexView.shown(scoped, scope: .abroad).isEmpty, "海外の一覧に日本の行が出た")
    }

    /// 跳ぶチップは段のある地方だけ（北から）と、海外の地域（ヨーロッパから）。行き先はその地方で最初の段
    func testJumpsPointAtFirstSectionOfRegion() throws {
        let national = SpotPrefectureIndex.nationalSections(
            RegionList.sections(photos: [], spots: try spots(), from: nil))
        let jumps = SpotPrefectureIndex.jumps(national)
        XCTAssertEqual(jumps.map(\.id), ["北海道", "関東", "近畿", "world:ヨーロッパ"])
        XCTAssertEqual(jumps.map(\.target), ["pref:北海道", "pref:東京都", "pref:京都府", "country:フランス"])
        XCTAssertEqual(jumps.last?.title, L("ヨーロッパ", "Europe"))
        XCTAssertEqual(jumps.map(\.targetTitle), ["北海道", "東京都", "京都府", "フランス"])
    }

    /// 海外の国は地域順（ヨーロッパ → 北米 → … → アジア）、地域の中は人気順。表に無い国は最後で、「海外」のチップが付く
    func testCountriesFollowWorldRegionOrderAndAsiaComesLast() throws {
        func country(_ name: String, _ slug: String) throws -> OfficialSpot {
            try spot(slug, prefecture: nil, lat: 10, lng: 10, country: name)
        }
        let list = [try country("台湾", "tw"), try country("アメリカ", "us"), try country("イタリア", "it"),
                    try country("フランス", "fr"), try country("ブータン", "bt")]
        let national = SpotPrefectureIndex.nationalSections(RegionList.sections(photos: [], spots: list, from: nil))
        XCTAssertEqual(national.map(\.title), ["フランス", "イタリア", "アメリカ", "台湾", "ブータン"])
        XCTAssertEqual(SpotPrefectureIndex.jumps(national).map(\.id),
                       ["world:ヨーロッパ", "world:北米", "world:アジア", "abroad"])
    }

    /// 海外の国と地域の一覧（「47都道府県」の最後の「海外」）は国の段だけ。跳ぶチップは地域だけ（札 #797）
    func testAbroadScopeShowsOnlyCountries() throws {
        let list = try spots() + [try spot("it", prefecture: nil, lat: 41, lng: 12, country: "イタリア")]
        let shown = OfficialSpotIndexView.shown(RegionList.sections(photos: [], spots: list, from: nil), scope: .abroad)
        XCTAssertEqual(shown.map(\.title), ["フランス", "イタリア"])
        XCTAssertEqual(SpotPrefectureIndex.jumps(shown).map(\.id), ["world:ヨーロッパ"], "海外の一覧に日本の地方のチップ")
        XCTAssertEqual(OfficialSpotIndexView.shown(RegionList.sections(photos: [], spots: list, from: nil), scope: .all).count, 6)
    }

    // MARK: - 読み込み（引き下げ・もう一度試す・最初の読み込みが同じ口）

    private struct Offline: Error {}

    /// 🔴 失敗のあと、引き下げ（`reloadAll` → `loadSpotIndex`）で取れたら `.ready` に戻る。
    /// 以前は引き下げが索引を別に読み、段が「読み込めませんでした」のまま残った（確かめ役の指摘 2026-11-11）
    func testFailureThenReloadBecomesReady() async throws {
        var load = SpotPrefectureIndex.Load.loading
        var spots: [OfficialSpot] = []
        func apply(_ r: (spots: [OfficialSpot]?, load: SpotPrefectureIndex.Load)?) {
            guard let r else { return }
            if let s = r.spots { spots = s }
            load = r.load
        }
        apply(await SpotPrefectureIndex.loaded { throw Offline() })
        XCTAssertEqual(load, .failed)
        XCTAssertTrue(spots.isEmpty)
        let fetched = try self.spots()
        apply(await SpotPrefectureIndex.loaded { fetched })
        XCTAssertEqual(load, .ready)
        XCTAssertEqual(spots.count, fetched.count)
        // 取り消された回は段階を変えない（「読み込めませんでした」と言わない）
        let cancelled = await SpotPrefectureIndex.loaded { throw CancellationError() }
        XCTAssertNil(cancelled)
    }

    /// 探すの3か所（最初の `.task`・「もう一度試す」・引き下げ）が同じ口 `loadSpotIndex` を通る。
    /// 索引を読むのはその口だけ（別に読むと段階が付いてこない）
    func testSearchLoadsIndexThroughOnePlace() throws {
        let text = try source("Features/Search/SearchView.swift")
        XCTAssertEqual(text.components(separatedBy: "fetchIndex(").count - 1, 1, "索引を読む所が1か所でない")
        XCTAssertEqual(text.components(separatedBy: "await loadSpotIndex(force:").count - 1, 3)
        let reload = try XCTUnwrap(text.range(of: "private func reloadAll() async {")).upperBound
        let reloadBody = text[reload...].prefix(1600)
        XCTAssertTrue(reloadBody.contains("await loadSpotIndex(force: false)"), "引き下げが同じ口を通っていない")
    }

    /// 一覧の段は写真を県に振り分けずに作る（行は場所の札の行で、写真の枚数を出さない・札 #797）
    func testListSectionsDoNotSortPhotosIntoPrefectures() throws {
        let sections = SpotPrefectureIndex.listSections(spots: try spots(), query: "", aliases: [:], from: nil)
        XCTAssertEqual(sections.map(\.title), ["北海道", "東京都", "神奈川県", "京都府", "フランス"])
        XCTAssertTrue(sections.allSatisfy { $0.photos.isEmpty })
    }

    /// 一覧の画面は段を body のたびに作らず、入力が変わったときだけ作る（確かめ役の指摘 2026-11-11）
    func testIndexViewBuildsSectionsOnlyOnInputChange() throws {
        let text = try source("Features/Spots/OfficialSpotIndexView.swift")
        let body = try XCTUnwrap(text.range(of: "var body: some View {")).upperBound
        let bodyText = text[body...]
        let end = try XCTUnwrap(bodyText.range(of: ".webScreen()")).lowerBound
        XCTAssertFalse(bodyText[..<end].contains("RegionList.sections("), "body で毎回束ねている")
        XCTAssertFalse(bodyText[..<end].contains("listSections("), "body で毎回束ねている")
        XCTAssertTrue(text.contains(".onChange(of: inputs) { _, _ in rebuild() }"))
        XCTAssertFalse(text.contains("photos: photos, spots:"), "写真を県に振り分けている")
    }
}
