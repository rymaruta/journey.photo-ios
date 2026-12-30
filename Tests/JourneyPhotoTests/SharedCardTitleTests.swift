import XCTest
@testable import JourneyPhoto

/// 共有のカードとストーリーの札に渡す題と、シートを開いている間に1回だけ読むもの（2026-12-30）
@MainActor
final class SharedCardTitleTests: XCTestCase {

    private func photo(title: String?) throws -> Photo {
        let field = title.map { #","title":"\#($0)""# } ?? ""
        return try JSONDecoder.api.decode(Photo.self, from: Data(
            #"{"id":"p1","src":"https://x/p1.jpg","location":"御釜, 宮城県"\#(field)}"#.utf8))
    }

    /// 前のサーバーが入れていた「無題」は、カードにも、カードのストーリーの札にも描かない
    func testPlaceholderTitleIsNotDrawnOnCards() throws {
        for title in ["無題", "Untitled", " ", nil] {
            let photo = try photo(title: title)
            XCTAssertNil(photo.shareTitle, "\(title ?? "nil")")
            XCTAssertNil(PostedShareCardCredit.make(photo: photo, me: nil).title)
            XCTAssertNil(TravelStory.facts(of: photo, name: "ゆき").title)
        }
        let named = try photo(title: "雨の御釜")
        XCTAssertEqual(PostedShareCardCredit.make(photo: named, me: nil).title, "雨の御釜")
        XCTAssertEqual(TravelStory.facts(of: named, name: "ゆき").title, "雨の御釜")
    }

    /// 型や比率を替えて取り消された回は「もう読んだ」にしない（顔の写真と Vol. の番号が、閉じるまで出なくなっていた）
    func testCancelledReadIsNotFinished() async {
        let cancelled = Task { () -> Bool in
            let read = await LoadOnce.finished { () async -> Data? in
                while !Task.isCancelled { await Task.yield() }
                return nil
            }
            return read == nil
        }
        cancelled.cancel()
        let reads = await cancelled.value
        XCTAssertTrue(reads, "途中で取り消された回を、読み終えたことにした")
        // 最後まで読んで、読めなかった回は読み終え（何度も読み直さない）
        let failed = await LoadOnce.finished { () async -> Data? in nil }
        XCTAssertNotNil(failed)
        XCTAssertNil(failed?.value)
    }

    /// 大きい文字では縦に送れる形にし、見本に高さを残す
    func testLargeTextKeepsRoomForThePreview() throws {
        XCTAssertNil(SignatureShareCardSheet.previewHeight(.large))
        XCTAssertNil(SignatureShareCardSheet.previewHeight(.xxxLarge))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(SignatureShareCardSheet.previewHeight(.accessibility5)), 240)
    }

    /// 同じ写真のプッシュ通知をもう一度押したら、積み直す。一覧の行を続けて押した回は積み直さない
    func testPushAlwaysStacksANewPage() throws {
        let target = NotificationsViewModel.Route.photo(try photo(title: nil), fromPublicFeed: false)
        let first = NotificationsView.box(for: target, over: nil, fromPush: true)
        XCTAssertFalse(NotificationsView.box(for: target, over: first, fromPush: true) === first, "写真から先へ進んだ画面のまま動かない")
        XCTAssertTrue(NotificationsView.box(for: target, over: first, fromPush: false) === first)
    }
}
