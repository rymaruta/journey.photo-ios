import SwiftUI
import XCTest
@testable import JourneyPhoto

/// 写真の格子から詳細を開く（`ZoomedPhotoPage`）。押したら必ず開き、続けて2回押しても積み直さない
@MainActor
final class ZoomedPhotoPageTests: XCTestCase {

    /// 画面の持つ値の代わり
    private final class Screen {
        var opened: PageBox<ZoomedPhotoPage>?
        /// 入れた値の並び（外したら nil）
        var writes: [PageBox<ZoomedPhotoPage>?] = []
        var item: Binding<PageBox<ZoomedPhotoPage>?> {
            Binding(get: { self.opened }, set: { self.opened = $0; self.writes.append($0) })
        }
    }

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func page(_ id: String, after seconds: TimeInterval = 0) throws -> ZoomedPhotoPage {
        let json = "{\"id\":\"\(id)\",\"src\":\"https://example.com/\(id).jpg\"}"
        let photo = try JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
        return ZoomedPhotoPage(photo: photo, context: [photo], space: nil, openedAt: start.addingTimeInterval(seconds))
    }

    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    func testOpensTheTappedPhoto() async throws {
        let screen = Screen()
        try page("a").open(in: screen.item)
        XCTAssertEqual(screen.opened?.target.photo.id, "a")
    }

    func testSecondTapWhileOpeningKeepsTheSameScreen() async throws {
        let screen = Screen()
        try page("a").open(in: screen.item)
        let first = screen.opened
        try page("a", after: 0.2).open(in: screen.item)
        try page("b", after: 0.3).open(in: screen.item)
        await settle()
        XCTAssertTrue(screen.opened === first, "開いている途中の詳細を積み直した")
    }

    /// 前の詳細の値が残っていても、同じ写真でも別の写真でも、押したら開く（一度外してから積む）
    func testLeftoverValueDoesNotBlockTheNextTap() async throws {
        for next in ["a", "b"] {
            let screen = Screen()
            try page("a").open(in: screen.item)
            let first = screen.opened
            try page(next, after: 5).open(in: screen.item)
            await settle()
            XCTAssertFalse(screen.opened === first, "\(next) を押しても開かない")
            XCTAssertEqual(screen.writes.map { $0?.target.photo.id }, ["a", nil, next])
        }
    }

    /// 端末の時計が戻っても、押せないままにしない
    func testClockGoingBackDoesNotBlockTaps() async throws {
        let screen = Screen()
        try page("a").open(in: screen.item)
        try page("b", after: -3600).open(in: screen.item)
        await settle()
        XCTAssertEqual(screen.opened?.target.photo.id, "b")
    }
}
