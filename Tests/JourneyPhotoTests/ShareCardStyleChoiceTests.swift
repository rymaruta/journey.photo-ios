import XCTest
@testable import JourneyPhoto

/// 共有カードの型の並びと、覚えた型の読み方、「日付」の入切（`ShareCardStyleChoice`・`ShareCardDateChoice`）
final class ShareCardStyleChoiceTests: XCTestCase {
    typealias R = SignatureShareCardRenderer

    // MARK: - 型の並び

    /// 2026-12-29 owner 承認: 13 から 5 に減らした。既定の帯が先頭。名前は1語で「・」を使わない
    func testFiveStylesInOrder() {
        XCTAssertEqual(ShareCardStyleChoice.order, [.band, .printed, .photoColor, .film, .magazine])
        XCTAssertEqual(ShareCardStyleChoice.order, R.Style.allCases)
        // 覚える値（`rawValue`）は変えない
        XCTAssertEqual(ShareCardStyleChoice.order.map(\.rawValue), ["band", "printed", "photoColor", "film", "magazine"])
        XCTAssertEqual(ShareCardStyleChoice.order.map(ShareCardStyleChoice.title),
                       [L("帯", "Band"), L("プリント", "Print"), L("写真の色", "Photo color"), L("フィルム", "Film"),
                        L("雑誌", "Magazine")])
        for style in ShareCardStyleChoice.order {
            XCTAssertFalse(ShareCardStyleChoice.title(style).contains("・"), style.rawValue)
        }
    }

    /// 無くした型や知らない値を覚えている人は帯になる。残した型はそのまま
    func testRemovedStylesFallBackToTheBand() {
        for raw in ["fade", "cover", "label", "cinema", "mat", "koyomi", "ticket", "tanzaku", "", "nope"] {
            XCTAssertEqual(ShareCardStyleChoice.style(rawValue: raw), .band, raw)
        }
        for style in ShareCardStyleChoice.order {
            XCTAssertEqual(ShareCardStyleChoice.style(rawValue: style.rawValue), style)
        }
    }

    // MARK: - 共有画面の「日付」の入切

    /// 既定は出す・切った値を覚える
    func testDateChoiceDefaultsToShownAndIsRemembered() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ShareCardStyleChoiceTests.date"))
        defaults.removePersistentDomain(forName: "ShareCardStyleChoiceTests.date")
        XCTAssertTrue(ShareCardDateChoice.load(defaults: defaults))
        ShareCardDateChoice.save(false, defaults: defaults)
        XCTAssertFalse(ShareCardDateChoice.load(defaults: defaults))
        ShareCardDateChoice.save(true, defaults: defaults)
        XCTAssertTrue(ShareCardDateChoice.load(defaults: defaults))
        defaults.removePersistentDomain(forName: "ShareCardStyleChoiceTests.date")
    }

    /// 入切を出すのは、日付を描く型（写真の色・雑誌）で撮った日のある写真のときだけ
    func testDateToggleOnlyForDatedStyles() {
        let dated = MagazineCardTests.credit()
        var undated = dated
        undated.takenDay = nil
        XCTAssertEqual(R.Style.allCases.filter(ShareCardDateChoice.drawsDate), [.photoColor, .magazine])
        for style in [R.Style.photoColor, .magazine] {
            XCTAssertTrue(ShareCardDateChoice.showsToggle(style: style, credit: dated), style.rawValue)
            XCTAssertFalse(ShareCardDateChoice.showsToggle(style: style, credit: undated), style.rawValue)
        }
        for style in R.Style.allCases where !ShareCardDateChoice.drawsDate(style) {
            XCTAssertFalse(ShareCardDateChoice.showsToggle(style: style, credit: dated), style.rawValue)
        }
        XCTAssertFalse(ShareCardDateChoice.label.contains("撮りどき"))
    }
}
