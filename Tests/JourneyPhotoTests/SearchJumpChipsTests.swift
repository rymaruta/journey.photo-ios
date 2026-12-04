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

    /// 印の次の姿（値で）: 飛んでいる途中は動かさない。止める時間が切れたら、変わったかを返す
    func testTrackerFollowReturnsNextMarkAndChange() {
        let tracker = SearchJumpTracker()
        let now = Date(timeIntervalSince1970: 1_000)
        tracker.tops = [.places: 8, .sights: 400]
        tracker.contentBottom = 2000
        tracker.visibleBottom = 700

        // 頭で「場所」を押した: 止めている間は nil（押した札のまま）
        let settle = tracker.lock(now: now, reduceMotion: false)
        XCTAssertEqual(settle, SearchJumpTracker.lockDuration)
        XCTAssertNil(tracker.follow(from: .places, scrolled: false, now: now.addingTimeInterval(0.1)))
        // 時間が切れたら、頭にいるので印は外れる（「場所」が真鍮のまま残らない）
        XCTAssertEqual(tracker.follow(from: .places, scrolled: false, now: now.addingTimeInterval(settle)),
                       SearchJumpTracker.Follow(jump: nil, changed: true))
        // 変わらないときは changed が false（画面の状態を書かない）
        XCTAssertEqual(tracker.follow(from: nil, scrolled: false, now: now.addingTimeInterval(settle)),
                       SearchJumpTracker.Follow(jump: nil, changed: false))
        // 流した: 季節の段が線の上
        tracker.tops = [.places: -500, .sights: 10]
        XCTAssertEqual(tracker.follow(from: nil, scrolled: true, now: now.addingTimeInterval(5)),
                       SearchJumpTracker.Follow(jump: .seasons, changed: true))
        // 動きを減らす設定では短く止める（動かないので、並べ直しを待つだけ）
        XCTAssertLessThan(tracker.lock(now: now, reduceMotion: true), SearchJumpTracker.lockDuration)
    }

    // MARK: - 骨組みと「1つなら出さない」

    func testJumpRowSkeletonWhileLoadingAndHiddenWhenSingle() {
        let all = SearchDiscovery.Jump.allCases
        // 読み込みの途中は、チップの数が決まっていなくても骨組み（数を途中で変えない）
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: true, loading: true, jumps: [.places]), .skeleton)
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: true, loading: true, jumps: all), .skeleton)
        XCTAssertEqual(SearchDiscovery.skeletonCount, 5)
        // 読み終えて飛ぶ先が1つなら列ごと出さない
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: true, loading: false, jumps: [.places]), .hidden)
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: true, loading: false, jumps: []), .hidden)
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: true, loading: false, jumps: [.places, .gear]), .chips([.places, .gear]))
        // 最初の画面でない（探した後、欄を押した後）は出さない
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: false, loading: true, jumps: all), .hidden)
        XCTAssertEqual(SearchDiscovery.jumpRow(discovering: false, loading: false, jumps: all), .hidden)
    }

    // MARK: - 真鍮のチップ

    /// 真鍮の「今いる所」の札にはチェックの印を付けない（選び取る白の札だけ）
    func testBrassChipHasNoCheckmark() {
        XCTAssertFalse(PillChip.showsCheckmark(selected: true, removable: false, fill: .brass), "真鍮の札にチェックを付けている")
        XCTAssertTrue(PillChip.showsCheckmark(selected: true, removable: false, fill: .white))
        XCTAssertFalse(PillChip.showsCheckmark(selected: true, removable: true, fill: .white), "外せる札は × で見せる")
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

    func testDayPartTitles() {
        XCTAssertEqual(ShootingTime.DayPart.allCases.map(SearchDayPartsSection.title), ["朝", "日中", "夕方", "夜"])
        XCTAssertEqual(Set(ShootingTime.DayPart.allCases.map(SearchDayPartsSection.symbol)).count, 4, "印が重なっている")
    }

    /// 札は、いちばん広い札が等分の幅に収まるときだけ1列。収まらなければ2列（「Daytime」を単語の途中で折らない）
    func testDayPartCardsFoldToTwoColumnsWhenNarrow() {
        let gap = SearchView.gearCardSpacing
        // 幅 390 の iPhone（左右 16）で、日本語の札（いちばん広い札が約 79）は4つ1列
        XCTAssertEqual(SearchCardRows.columns(count: 4, maxIdeal: 79, available: 358, spacing: gap), 4)
        // 幅 375 の iPhone、英語（「Morning」の札が約 86）。4つ並べると 368 で入らないので2列
        XCTAssertEqual(SearchCardRows.columns(count: 4, maxIdeal: 86, available: 343, spacing: gap), 2)
        // 等分した幅に、いちばん広い札がちょうど収まる境目は1列のまま
        let exact = 86 * 4 + gap * 3
        XCTAssertEqual(SearchCardRows.columns(count: 4, maxIdeal: 86, available: exact, spacing: gap), 4)
        XCTAssertEqual(SearchCardRows.columns(count: 4, maxIdeal: 86, available: exact - 1, spacing: gap), 2)
        // 1枚なら1列
        XCTAssertEqual(SearchCardRows.columns(count: 1, maxIdeal: 300, available: 100, spacing: gap), 1)
        // 1列で決めた幅は、いちばん広い札より狭くならない
        let width = SearchCardRows.columnWidth(available: 358, columns: 4, spacing: gap)
        XCTAssertGreaterThanOrEqual(width, 79)
        XCTAssertEqual(SearchCardRows.columnWidth(available: 343, columns: 2, spacing: gap), (343 - gap) / 2)
    }

    // MARK: - チップの寸法

    func testChipMeasures() {
        XCTAssertEqual(PillChip.height, 34, "見た目の高さは 34")
        XCTAssertEqual(PillChip.height + PillChip.tapSlack * 2, 44, "押せる所が 44 に届かない")
    }
}
