import XCTest
@testable import JourneyPhoto

/// 「投稿として残す」（2026-12-21 owner 承認・最高の案 43b）。投稿の画面の開き方（`EditPhotoChanges` の `posting`）
@MainActor
final class StoryKeepPostTests: XCTestCase {

    private static let me = "u-me"
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3600

    private func story(_ id: String, user: String = me, expiresIn: TimeInterval, extra: String = "") throws -> Story {
        let expires = ISO8601DateFormatter().string(from: Self.now.addingTimeInterval(expiresIn))
        return try JSONDecoder.api.decode(Story.self, from: Data("""
        {"id":"\(id)","src":"https://example.com/\(id).jpg","userId":"\(user)","expiresAt":"\(expires)"\(extra)}
        """.utf8))
    }

    private func photo(_ json: String) -> Photo {
        try! JSONDecoder.api.decode(Photo.self, from: Data(json.utf8))
    }

    // MARK: - 投稿の画面

    /// ストーリーから作った非公開の写真を、**「公開する」を入れて**開く。そのまま押せば公開を送る
    func testPostingOpensWithPublishOn() {
        let draft = photo(#"{"id":"p1","src":"https://x/p1.jpg","title":"天の川の夜","location":"乗鞍高原","published":false}"#)
        let posting = EditPhotoChanges.Fields(opening: draft, posting: true)
        XCTAssertTrue(posting.published, "投稿の形なのに公開が切れている")
        XCTAssertEqual(posting.title, "天の川の夜", "ひとこと（題）を引き継いでいない")
        XCTAssertEqual(posting.location, "乗鞍高原", "撮影地を引き継いでいない")
        let opened = EditPhotoChanges.openedAudience(draft)
        let patch = EditPhotoChanges.patch(photo: draft, openedAudience: opened, fields: posting)
        XCTAssertEqual(patch.published, true, "「投稿する」で公開を送らない")
        XCTAssertNil(patch.title, "触っていない題を送っている")
        XCTAssertNil(patch.location, "触っていない撮影地を送っている")
        // ふだんの編集は今までどおり（非公開の写真は非公開のまま開く）
        XCTAssertFalse(EditPhotoChanges.Fields(opening: draft).published)
    }

    /// 公開を入れたまま閉じるときは投稿の言葉で聞く。公開を切れば今までどおり
    func testPostingCloseWording() {
        let posting = EditPhotoChanges.closeWording(posting: true, published: true)
        XCTAssertEqual(posting.title, "投稿しますか？")
        XCTAssertEqual(posting.save, "投稿する")
        XCTAssertEqual(posting.discard, "投稿せずに閉じる")
        XCTAssertTrue(posting.message.contains("非公開"), "閉じても写真が残ることを言っていない")
        XCTAssertEqual(EditPhotoChanges.closeWording(posting: true, published: false),
                       EditPhotoChanges.closeWording(posting: false, published: true))
        XCTAssertEqual(EditPhotoChanges.closeWording(posting: false, published: true).title, "変更を保存しますか？")
    }
}
