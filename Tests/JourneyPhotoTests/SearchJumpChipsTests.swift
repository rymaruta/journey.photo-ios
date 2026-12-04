import XCTest
@testable import JourneyPhoto

/// 探すの最初の画面の、段へ飛ぶチップ（2026-12-04 owner 採用の案「探すのチップ」）と「時間帯で探す」の段。
/// 値と動きで確かめる（画面は Linux では描けない）。どれも直しを戻すと落ちる
@MainActor
final class SearchJumpChipsTests: XCTestCase {

    private func photo(_ id: String, taken: String?) throws -> Photo {
        let exif = taken.map { ",\"exif\":{\"dateTimeOriginal\":\"\($0)\"}" } ?? ""
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            "{\"id\":\"\(id)\",\"src\":\"/uploads/\(id).jpg\"\(exif)}".utf8))
    }

    // MARK: - 段があるものだけチップを出す

    func testChipsOnlyForShownSections() {
        // 段がそろっていれば5つ、段の順で
        XCTAssertEqual(SearchDiscovery.jumps(in: SearchDiscovery.order), [.places, .seasons, .dayParts, .colors, .gear])
        // 色、機材、季節、時間帯の段が無い人（写真がまだ無いなど）は「場所」だけ
        XCTAssertEqual(SearchDiscovery.jumps(in: [.places, .recentSpots, .quiz]), [.places])
        XCTAssertEqual(SearchDiscovery.jumps(in: [.places, .sights, .spots, .gear]), [.places, .seasons, .gear])
        XCTAssertEqual(SearchDiscovery.jumps(in: []), [])
    }

    /// 画面と同じ道（モデルの段 → チップ）で、中身の無い段のチップが出ない
    func testModelWithoutContentShowsOnlyPlacesChip() {
        let model = SearchViewModel()
        let bare = model.discovery()
        XCTAssertEqual(bare, [.places], "中身の無い段を出している")
        XCTAssertEqual(SearchDiscovery.jumps(in: bare), [.places], "段が無いのにチップを出している")

        let full = model.discovery(hasQuiz: true, hasRecentSpots: true, hasSights: true, hasDayParts: true)
        XCTAssertEqual(full, [.places, .recentSpots, .sights, .dayParts, .quiz])
        XCTAssertEqual(SearchDiscovery.jumps(in: full), [.places, .seasons, .dayParts])

        // 時間帯の段が無ければ、時間帯のチップも出さない
        let noTime = model.discovery(hasSights: true, hasDayParts: false)
        XCTAssertFalse(noTime.contains(.dayParts))
        XCTAssertFalse(SearchDiscovery.jumps(in: noTime).contains(.dayParts))
    }

    // MARK: - チップと段の対応

    func testChipSectionMapping() {
        XCTAssertEqual(SearchDiscovery.Jump.allCases.map(\.section), [.places, .sights, .dayParts, .colors, .gear])
        // 行き来しても同じチップに戻る（飛ぶ先の段が、そのチップを持つ）
        for jump in SearchDiscovery.Jump.allCases {
            XCTAssertEqual(jump.section.jump, jump, "\(jump) の飛ぶ先の段が別のチップを持つ")
        }
        // チップを持たない段
        for section in [SearchDiscovery.Section.recentSpots, .quiz, .spots, .featured, .seasonal] {
            XCTAssertNil(section.jump, "\(section) にチップがある")
        }
        XCTAssertEqual(SearchDiscovery.Jump.allCases.map(\.label), ["場所", "季節", "時間帯", "色", "機材"])
        // 画面の言葉の決まり（中黒で区切らない）
        XCTAssertFalse(SearchDiscovery.Jump.allCases.contains { $0.label.contains("・") || $0.label.contains("·") })
    }

    /// 時間帯で探すの段は、季節で探すの次
    func testDayPartsSectionFollowsSights() throws {
        let order = SearchDiscovery.order
        let sights = try XCTUnwrap(order.firstIndex(of: .sights))
        XCTAssertEqual(order[sights + 1], .dayParts)
    }

    // MARK: - 今見ている段の印

    func testCurrentChipFollowsScroll() {
        let tops: [SearchDiscovery.Section: CGFloat] = [.places: -400, .recentSpots: -200, .sights: 10, .dayParts: 300, .gear: 900]
        // 頭にいる間はどれも塗らない
        XCTAssertNil(SearchDiscovery.current(tops: tops, scrolled: false, atBottom: false))
        // 頭が線より上に来た最後の段（季節）
        XCTAssertEqual(SearchDiscovery.current(tops: tops, scrolled: true, atBottom: false), .seasons)
        // 段の頭がちょうど線の上
        var moved = tops
        moved[.sights] = -150
        moved[.dayParts] = SearchDiscovery.jumpLine
        XCTAssertEqual(SearchDiscovery.current(tops: moved, scrolled: true, atBottom: false), .dayParts)
        // チップの無い段（最近見た）にいる間は塗らない
        let recent: [SearchDiscovery.Section: CGFloat] = [.places: -400, .recentSpots: -20, .sights: 200]
        XCTAssertNil(SearchDiscovery.current(tops: recent, scrolled: true, atBottom: false))
        // いちばん下まで送ったら最後の段（短い段は頭が線まで上がらない）
        XCTAssertEqual(SearchDiscovery.current(tops: tops, scrolled: true, atBottom: true), .gear)
    }

    func testBottomIsMeasuredAgainstVisibleArea() {
        XCTAssertTrue(SearchJumpTracker.isAtBottom(contentBottom: 600, visibleBottom: 600))
        XCTAssertTrue(SearchJumpTracker.isAtBottom(contentBottom: 600.5, visibleBottom: 600))
        XCTAssertFalse(SearchJumpTracker.isAtBottom(contentBottom: 700, visibleBottom: 600))
        // 飛ぶ間は、動きより長く印を止める
        XCTAssertGreaterThan(SearchJumpTracker.lockDuration, SearchJumpTracker.jumpDuration)
    }

    // MARK: - 時間帯の0件の札を出さない

    func testDayPartTilesHideZeroHits() throws {
        XCTAssertEqual(SearchDayPartsSection.shown(available: [.night, .morning]), [.morning, .night])
        XCTAssertEqual(SearchDayPartsSection.shown(available: Set(ShootingTime.DayPart.allCases)),
                       [.morning, .day, .evening, .night])
        XCTAssertEqual(SearchDayPartsSection.shown(available: []), [])

        // 写真から数えた時間帯と同じ物差し（検索の後の絞り込みと同じ `ShootingTime.dayParts`）
        let photos = [try photo("a", taken: "2026:10:01 17:30:00"), try photo("b", taken: nil)]
        let available = ShootingTime.dayParts(photos: photos, spots: [])
        XCTAssertEqual(SearchDayPartsSection.shown(available: available), [.evening], "写真の無い時間帯の札を出している")
    }

    func testDayPartTitlesAndColumns() {
        XCTAssertEqual(ShootingTime.DayPart.allCases.map(SearchDayPartsSection.title), ["朝", "日中", "夕方", "夜"])
        XCTAssertEqual(Set(ShootingTime.DayPart.allCases.map(SearchDayPartsSection.symbol)).count, 4, "印が重なっている")
        XCTAssertEqual(SearchDayPartsSection.columns(for: .large), 4)
        XCTAssertEqual(SearchDayPartsSection.columns(for: .accessibility1), 2, "大きな文字で4列のまま")
    }

    // MARK: - チップの寸法

    func testChipMeasures() {
        XCTAssertEqual(PillChip.height, 34, "見た目の高さは 34")
        XCTAssertEqual(PillChip.height + PillChip.tapSlack * 2, 44, "押せる所が 44 に届かない")
    }
}
