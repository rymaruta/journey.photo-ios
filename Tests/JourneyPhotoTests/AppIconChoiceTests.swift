import XCTest
@testable import JourneyPhoto

/// ホーム画面のアイコンを選ぶ（2026-12-14・札 #902）。名前と絵と設定の3か所がずれていないか
final class AppIconChoiceTests: XCTestCase {

    func testNamesRoundTrip() {
        XCTAssertNil(AppIconChoice.standard.iconName, "標準は主のアイコンに戻す（nil）")
        for choice in AppIconChoice.allCases {
            XCTAssertEqual(AppIconChoice(iconName: choice.iconName), choice)
            XCTAssertFalse(choice.label.isEmpty)
        }
        XCTAssertEqual(AppIconChoice(iconName: "Unknown"), .standard, "知らない名前を標準として出していない")
        XCTAssertEqual(AppIconChoice.allCases.map(\.label), [L("標準", "Standard"), L("桜", "Sakura"),
                                                             L("紅葉", "Autumn leaves"), L("雪", "Snow"), L("真鍮", "Brass")])
    }

    /// 選べる名前は、絵（xcassets）と project.yml の両方にある
    func testEveryIconHasArtAndIsListedInTheProject() throws {
        let project = try AppSources.text("project.yml")
        let line = try XCTUnwrap(project.components(separatedBy: "\n").first { $0.contains("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES") })
        for name in AppIconChoice.allCases.compactMap(\.iconName) {
            XCTAssertTrue(line.contains(name), "\(name) が project.yml に無い")
            let art = AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Assets.xcassets/\(name).appiconset/icon-1024.png")
            XCTAssertTrue(FileManager.default.fileExists(atPath: art.path), "\(name) の絵が無い")
        }
    }
}
