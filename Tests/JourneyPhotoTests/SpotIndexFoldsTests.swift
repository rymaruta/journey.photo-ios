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
        return SpotPrefectureIndex.listSections(spots: spots, query: "", aliases: [:], from: nil)
    }

    // MARK: - 既定

    /// 段が2つ以上なら閉じておく（全国も海外も）。1つだけなら開く。絞っている間は開く（結果を見出しの下に隠さない）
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

    // MARK: - 位置

    /// 覚える位置は、窓の上端に半分以上かかっているもののうちいちばん上。窓の上の外に持っている行（`LazyVStack`）は選ばない
    /// （run 1997: 窓の外の行を数えて約1画面上に戻った）
    func testTopmostIgnoresRowsAboveTheWindow() {
        let frames: [String: ClosedRange<Double>] = [
            "pref:徳島県": -700 ... -644,       // 窓の上の外（描いたまま持っている）
            "sp_iceland0": -40 ... 8,           // 上端に少しだけ残る（半分以上は隠れている）
            "country:アイスランド": -10 ... 46,  // 半分以上見えている
            "sp_iceland1": 46 ... 94,
        ]
        XCTAssertEqual(SpotIndexFolds.topmost(frames), "country:アイスランド")
        XCTAssertEqual(SpotIndexFolds.topmost(["a": 0 ... 56, "b": 56 ... 112]), "a")
        XCTAssertNil(SpotIndexFolds.topmost([:]))
        XCTAssertNil(SpotIndexFolds.topmost(["gone": -300 ... -244]), "窓の上の外しか無ければ覚えない")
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
        // いちばん上の段の見出しなら跳ばない（頭のままと同じ所・跳ぶと上の余白の分ずれる）
        XCTAssertEqual(sections.first?.id, "pref:京都府")
        XCTAssertNil(SpotIndexFolds.restoreTarget("pref:京都府", in: sections) { _ in false })
        // いちばん上の段の中の行は跳ぶ
        XCTAssertEqual(SpotIndexFolds.restoreTarget("sp_kinkakuji", in: sections) { _ in true }, "sp_kinkakuji")
    }

    // MARK: - 読み上げ

    /// 読み上げは「名前、件数」と、開いているか閉じているか（矢印の向きだけで伝えない）
    func testSpokenTitleAndState() throws {
        // 国の段の並びは地域の順（#785）で変わるので、番号ではなく名前で引く
        let iceland = try XCTUnwrap(try national().first { $0.title == "アイスランド" })
        XCTAssertEqual(SpotIndexFolds.spokenTitle(iceland.title, count: RegionList.countLabel(iceland)),
                       "アイスランド、30か所")
        XCTAssertEqual(SpotIndexFolds.spokenTitle("石川県", tag: "いまいる県", count: "6件"), "石川県、いまいる県、6件")
        XCTAssertEqual(SpotIndexFolds.spokenState(open: true), "開いている")
        XCTAssertEqual(SpotIndexFolds.spokenState(open: false), "閉じている")
    }

    // MARK: - 覚える

    /// 開き直すと同じものが戻る。前の版が覚えた鍵のまま読む
    func testStoreKeepsFolds() throws {
        let suite = "SpotIndexFoldsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SpotIndexFoldStore(defaults: defaults)

        XCTAssertEqual(store.load(), SpotIndexFolds(), "覚えが無ければ既定")
        var folds = SpotIndexFolds()
        folds.toggle("country:イタリア", default: false)
        folds.anchor = "country:イタリア"
        store.save(folds)

        let again = SpotIndexFoldStore(defaults: defaults).load()
        XCTAssertEqual(again, folds)
        XCTAssertTrue(again.isOpen("country:イタリア", default: false))
        XCTAssertNotNil(defaults.data(forKey: "journey-photo-spot-index-folds:all"), "前の版と鍵が違う（覚えた形が消える）")
    }

    /// 無くなった海外だけの一覧の覚えは、読み込みのときに端末から消す。全国の一覧の覚えは残す
    func testLoadRemovesTheOldAbroadKey() throws {
        let suite = "SpotIndexFoldsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SpotIndexFoldStore(defaults: defaults)
        var folds = SpotIndexFolds()
        folds.toggle("country:イタリア", default: false)
        store.save(folds)
        defaults.set(Data("{}".utf8), forKey: "journey-photo-spot-index-folds:abroad")

        XCTAssertEqual(store.load(), folds)
        XCTAssertNil(defaults.object(forKey: "journey-photo-spot-index-folds:abroad"))
    }
}
