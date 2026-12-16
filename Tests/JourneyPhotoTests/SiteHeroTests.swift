import XCTest
@testable import JourneyPhoto

/// Web のトップの大きな写真の設定（管理者だけ・`api-user/src/siteHero.ts` と同じ形）
@MainActor
final class SiteHeroTests: XCTestCase {

    private func decode(_ json: String) throws -> SiteHeroState {
        try JSONDecoder().decode(SiteHeroState.self, from: Data(json.utf8))
    }

    private func encode(_ setting: SiteHeroSetting) throws -> [String: String] {
        let data = try JSONEncoder().encode(setting)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    private let fixedJSON = """
    {"setting":{"mode":"fixed","photoId":"p9"},"updatedAt":null,
     "current":{"id":"p9","thumb":"https://cdn/p9.webp","title":"棚田","location":"","width":2400,"height":1600},
     "choices":[{"id":"a","thumb":"https://cdn/a.webp","title":"","location":"京都","width":2400,"height":1600}]}
    """

    func testFixedSettingDecodesAndPinnedPhotoComesFirst() throws {
        let state = try decode(fixedJSON)
        XCTAssertEqual(state.setting, .fixed(photoId: "p9"))
        // 固定している写真が自分の写真の中に無くても、先頭に出す
        XCTAssertEqual(state.shownChoices.map(\.id), ["p9", "a"])
        XCTAssertEqual(state.choices[0].name, "京都")
    }

    func testRandomSettingDecodesAndOwnerIdIsNotSent() throws {
        let state = try decode(#"{"setting":{"mode":"random","scope":"mine","ownerId":"u1"},"current":null,"choices":[]}"#)
        XCTAssertEqual(state.setting, .random(.mine))
        // 「自分の写真」の自分はサーバーが決める。送るのは mode と scope だけ
        XCTAssertEqual(try encode(.random(.mine)), ["mode": "random", "scope": "mine"])
        XCTAssertEqual(try encode(.fixed(photoId: "a")), ["mode": "fixed", "photoId": "a"])
    }

    func testUnknownModeOrScopeFailsToDecode() {
        XCTAssertThrowsError(try decode(#"{"setting":{"mode":"sometimes"},"choices":[]}"#))
        XCTAssertThrowsError(try decode(#"{"setting":{"mode":"random","scope":"everything"},"choices":[]}"#))
    }

    func testScopesMatchServer() {
        XCTAssertEqual(SiteHeroScope.allCases.map(\.rawValue), ["mine", "picks", "season", "all"])
    }

    func testSwitchingModesKeepsWhatWasSavedAndSaveOnlyWhenChanged() throws {
        let state = try decode(fixedJSON)
        let toRandom = SiteHeroDraft.switchToRandom(state.setting, state: state)
        XCTAssertEqual(toRandom, .random(.mine))
        // 戻すと、保存してあった固定の写真に戻る（並びの先頭ではない）
        XCTAssertEqual(SiteHeroDraft.switchToFixed(toRandom, state: state), .fixed(photoId: "p9"))
        XCTAssertFalse(SiteHeroDraft.canSave(.fixed(photoId: "p9"), saved: state.setting))
        XCTAssertTrue(SiteHeroDraft.canSave(.fixed(photoId: "a"), saved: state.setting))
        XCTAssertTrue(SiteHeroDraft.canSave(.random(.season), saved: state.setting))
    }

    func testSwitchingToFixedWithNoPhotosCannotSave() throws {
        let state = try decode(#"{"setting":{"mode":"random","scope":"all"},"current":null,"choices":[]}"#)
        let fixed = SiteHeroDraft.switchToFixed(.random(.all), state: state)
        XCTAssertEqual(fixed, .fixed(photoId: ""))
        XCTAssertFalse(SiteHeroDraft.canSave(fixed, saved: state.setting))
    }

    func testNowLine() throws {
        XCTAssertEqual(try decode(fixedJSON).nowText, L("いま: 固定「棚田」", "Now: fixed, 棚田"))
    }
}
