import XCTest
@testable import JourneyPhoto

/// 観光スポットの一覧の見出しの開け閉めと見ていた位置（`SpotIndexFolds`・`SpotIndexFoldStore`）。
/// 2026-11-30 owner「海外とかアイスランドの他に違うのみたいのに閉じれないからスクロールするしかない」
final class SpotIndexFoldsTests: XCTestCase {

    private func spot(_ slug: String, prefecture: String? = nil, country: String? = nil,
                      lat: Double, lng: Double) throws -> OfficialSpot {
        var fields: [String] = []
        if let prefecture { fields.append("\"prefecture\":\"\(prefecture)\"") }
        if let country { fields.append("\"country\":\"\(country)\"") }
        let region = fields.isEmpty ? "" : ",\"region\":{\(fields.joined(separator: ","))}"
        return try JSONDecoder.api.decode(OfficialSpot.self, from: Data(
            "{\"spotId\":\"sp_\(slug)\",\"slug\":\"\(slug)\",\"name\":\"\(slug)\",\"stage\":\"published\"\(region),\"coords\":{\"lat\":\(lat),\"lng\":\(lng)}}".utf8))
    }

    /// 全国の一覧の段（京都府 → アイスランド → イタリア）。アイスランドは行が多い
    private func national() throws -> [RegionList.Section] {
        var spots = [try spot("kinkakuji", prefecture: "京都府", lat: 35.039, lng: 135.729)]
        for i in 0..<30 {
            spots.append(try spot("iceland\(i)", country: "アイスランド", lat: 64.1 + Double(i) * 0.01, lng: -21.9))
        }
        spots.append(try spot("colosseo", country: "イタリア", lat: 41.89, lng: 12.49))
        return OfficialSpotIndexView.shown(
            SpotPrefectureIndex.listSections(spots: spots, query: "", aliases: [:], counts: [:], from: nil),
            scope: .all)
    }

    // MARK: - 既定

    /// 段が2つ以上なら閉じておく。1つだけなら開く。絞っている間は開く（結果を見出しの下に隠さない）
    func testDefaultOpen() {
        XCTAssertFalse(SpotIndexFolds.defaultOpen(sectionCount: 3, filtering: false))
        XCTAssertTrue(SpotIndexFolds.defaultOpen(sectionCount: 1, filtering: false))
        XCTAssertTrue(SpotIndexFolds.defaultOpen(sectionCount: 0, filtering: false))
        XCTAssertTrue(SpotIndexFolds.defaultOpen(sectionCount: 40, filtering: true))
    }

    /// 押した段は押したとおり。押していない段は既定のまま。2度押すと元に戻る
    func testToggleFlipsOnlyThatSection() {
        var folds = SpotIndexFolds()
        folds.toggle("country:アイスランド", default: false)
        XCTAssertTrue(folds.isOpen("country:アイスランド", default: false))
        XCTAssertFalse(folds.isOpen("country:イタリア", default: false))
        // いくつでも開ける（開いているのは1つだけ、にしない）
        folds.toggle("country:イタリア", default: false)
        XCTAssertTrue(folds.isOpen("country:アイスランド", default: false))
        XCTAssertTrue(folds.isOpen("country:イタリア", default: false))
        folds.toggle("country:アイスランド", default: false)
        XCTAssertFalse(folds.isOpen("country:アイスランド", default: false))
        // 既定が開く段（段が1つ）を押すと閉じる
        var single = SpotIndexFolds()
        single.toggle("pref:東京都", default: true)
        XCTAssertFalse(single.isOpen("pref:東京都", default: true))
    }

    // MARK: - 描く順と位置

    /// 閉じた段は見出しだけ。アイスランドを閉じていれば、見出しの次はすぐイタリアの見出し（owner の困りごと）
    func testOrderSkipsRowsOfClosedSections() throws {
        let sections = try national()
        XCTAssertEqual(sections.map(\.id), ["pref:京都府", "country:アイスランド", "country:イタリア"])
        let closed = SpotIndexFolds.order(sections) { _ in false }
        XCTAssertEqual(closed, ["pref:京都府", "country:アイスランド", "country:イタリア"])
        let iceland = SpotIndexFolds.order(sections) { $0.id == "country:アイスランド" }
        XCTAssertEqual(iceland.count, 3 + 30)
        XCTAssertEqual(iceland.firstIndex(of: "country:イタリア"), 32)
    }

    /// 覚える位置は、見えているもののうち描く順でいちばん上
    func testTopmostFollowsDrawOrder() throws {
        let sections = try national()
        let order = SpotIndexFolds.order(sections) { _ in true }
        XCTAssertEqual(SpotIndexFolds.topmost(["country:イタリア", "sp_iceland5", "sp_iceland4"], order: order), "sp_iceland4")
        XCTAssertNil(SpotIndexFolds.topmost([], order: order))
        // 閉じた段の行は描かないので、見えていても数えない
        let closed = SpotIndexFolds.order(sections) { _ in false }
        XCTAssertEqual(SpotIndexFolds.topmost(["sp_iceland4", "country:イタリア"], order: closed), "country:イタリア")
    }

    /// 開き直したときの戻り先: 開いた段の行ならその行、閉じた段の行ならその段の見出し、今の一覧に無ければ頭から
    func testRestoreTarget() throws {
        let sections = try national()
        XCTAssertEqual(SpotIndexFolds.restoreTarget("sp_iceland7", in: sections) { _ in true }, "sp_iceland7")
        XCTAssertEqual(SpotIndexFolds.restoreTarget("sp_iceland7", in: sections) { _ in false }, "country:アイスランド")
        XCTAssertEqual(SpotIndexFolds.restoreTarget("country:イタリア", in: sections) { _ in false }, "country:イタリア")
        XCTAssertNil(SpotIndexFolds.restoreTarget("sp_gone", in: sections) { _ in true })
        XCTAssertNil(SpotIndexFolds.restoreTarget(nil, in: sections) { _ in true })
        XCTAssertNil(SpotIndexFolds.restoreTarget("country:イタリア", in: []) { _ in true })
    }

    // MARK: - 読み上げ

    /// 読み上げは「名前、件数」と、開いているか閉じているか（矢印の向きだけで伝えない）
    func testSpokenTitleAndState() throws {
        let sections = try national()
        XCTAssertEqual(SpotIndexFolds.spokenTitle(sections[1]), "アイスランド、30件")
        XCTAssertEqual(SpotIndexFolds.spokenState(open: true), "開いている")
        XCTAssertEqual(SpotIndexFolds.spokenState(open: false), "閉じている")
    }

    // MARK: - 覚える

    /// 範囲ごとに別に覚える。県の一覧は見出しが無いので覚えない。開き直すと同じものが戻る
    func testStoreKeepsFoldsPerScope() throws {
        let suite = "SpotIndexFoldsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SpotIndexFoldStore(defaults: defaults)

        XCTAssertEqual(store.load(.all), SpotIndexFolds(), "覚えが無ければ既定")
        var folds = SpotIndexFolds()
        folds.toggle("country:イタリア", default: false)
        folds.anchor = "country:イタリア"
        store.save(folds, for: .all)

        let again = SpotIndexFoldStore(defaults: defaults).load(.all)
        XCTAssertEqual(again, folds)
        XCTAssertTrue(again.isOpen("country:イタリア", default: false))
        XCTAssertEqual(store.load(.region("関東")), SpotIndexFolds(), "地方の一覧は全国と別")

        store.save(folds, for: .prefecture("東京都"))
        XCTAssertNil(SpotIndexFoldStore.key(for: .prefecture("東京都")))
        XCTAssertEqual(store.load(.prefecture("東京都")), SpotIndexFolds())
    }
}
