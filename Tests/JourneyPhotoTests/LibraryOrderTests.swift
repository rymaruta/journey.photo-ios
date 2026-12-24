import XCTest
@testable import JourneyPhoto

/// 投稿とストーリーの写真の一覧の並び順（2026-12-24 owner の要望）
final class LibraryOrderTests: XCTestCase {

    private func defaults() throws -> UserDefaults {
        let name = "LibraryOrderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    /// はじめは写真アプリの「最近の項目」と同じ「保存した順」。選んだ並びは残り、知らない値なら戻す
    func testStartsWithSavedOrderAndRemembersTheChoice() throws {
        let store = try defaults()
        XCTAssertEqual(LibraryOrder.load(store), .saved)
        LibraryOrder.taken.save(store)
        XCTAssertEqual(LibraryOrder.load(store), .taken)
        store.set("size", forKey: LibraryOrder.defaultsKey)
        XCTAssertEqual(LibraryOrder.load(store), .saved)
    }

    /// どちらの順も、新しいものが先。「保存した順」は古い順に返ってくるので後ろから読む。
    /// 上限を超える分は**古い方を**落とす（頭から数えると、新しい写真が1枚も並ばない）
    func testNewestComesFirstAndTheLimitDropsTheOldest() {
        XCTAssertEqual(LibraryOrder.taken.positions(count: 5, limit: 3), [0, 1, 2])
        XCTAssertEqual(LibraryOrder.saved.positions(count: 5, limit: 3), [4, 3, 2])
        for order in LibraryOrder.allCases {
            XCTAssertEqual(order.positions(count: 0, limit: 3), [])
            XCTAssertEqual(Set(order.positions(count: 2, limit: 3)), [0, 1])
        }
    }

    /// iOS 26 以上は、保存した日時で並べ直す。同じ日時は元の並び、読めない日時が混ざる回は並べ替えない
    func testSortsByAddedDateOnlyWhenEveryDateIsKnown() {
        let day = { (n: Double) in Date(timeIntervalSince1970: n) }
        XCTAssertEqual(LibraryOrder.newestFirst([day(1), day(3), day(2), day(3)]), [1, 3, 2, 0])
        XCTAssertEqual(LibraryOrder.newestFirst([day(1), nil, day(3)]), [0, 1, 2])
        XCTAssertEqual(LibraryOrder.newestFirst([]), [])
    }

    func testTitlesAreDistinct() {
        XCTAssertEqual(Set(LibraryOrder.allCases.map(\.title)).count, LibraryOrder.allCases.count)
        XCTAssertTrue(LibraryOrder.allCases.allSatisfy { $0.spoken.contains($0.title) })
    }
}
