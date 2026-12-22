import XCTest
@testable import JourneyPhoto

/// 長い会話の「古いメッセージは表示されなくなります」（2026-12-22・`DMRetention`）
final class DMRetentionTests: XCTestCase {

    private func uuid(_ n: Int) -> String { String(format: "00000000-0000-4000-8000-%012d", n) }

    private func message(_ n: Int, _ text: String) -> DMMessage {
        DMMessage(id: uuid(n), from: uuid(0), mine: n % 2 == 0, text: text, t: "2026-12-22T00:00:00.000Z")
    }

    private func thread(_ count: Int, _ text: String) -> [DMMessage] { (0..<count).map { message($0, text) } }

    /// 短い会話には出さない。通の数は 180 から
    func testNoticeByCount() {
        XCTAssertFalse(DMRetention.showsNotice([], room: .direct))
        XCTAssertFalse(DMRetention.showsNotice(thread(20, "おはよう"), room: .direct))
        for room in [DMRetention.Room.direct, .group] {
            XCTAssertFalse(DMRetention.showsNotice(thread(179, "あ"), room: room))
            XCTAssertTrue(DMRetention.showsNotice(thread(180, "あ"), room: room))
        }
    }

    /// 長い文の会話は、通が少なくても大きさで出す。日本語は1字3バイト
    func testNoticeBySize() {
        // 500字の日本語（1,500 バイト + 欄と番号 141）。22通で 36,125、23通で 37,767
        let long = String(repeating: "旅", count: 500)
        XCTAssertFalse(DMRetention.showsNotice(thread(22, long), room: .direct))
        XCTAssertTrue(DMRetention.showsNotice(thread(23, long), room: .direct))
        XCTAssertFalse(DMRetention.showsNotice(thread(23, String(repeating: "a", count: 500)), room: .direct),
                       "英字を3バイトで数えている")
    }

    /// サーバーが古い通を落とした直後の会話には、いちばん大きい通が落ちた後でも必ず出ている
    func testStaysOnceTheServerStartedDropping() {
        let long = String(repeating: "旅", count: 500)
        XCTAssertGreaterThan(DMRetention.budgetBytes - DMRetention.storedBytes(message(1, long), room: .direct) * 2,
                             DMRetention.noticeBytes)
    }

    /// 1通の大きさが、サーバーと同じ JSON の大きさと合う（改行・引用符・絵文字・写真・ハート・ストーリーの返信）
    func testStoredBytesMatchTheJSON() throws {
        func size(_ object: [String: Any]) throws -> Int {
            try JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]).count
        }
        let t = "2026-12-22T00:00:00.000Z"
        let text = "集合は\"9時\"\n駅前 \\ https://example.test/a 🏔️"
        XCTAssertEqual(DMRetention.storedBytes(message(1, text), room: .direct),
                       try size(["id": uuid(1), "from": uuid(0), "text": text, "t": t]))
        // 写真だけの通は、サーバーでは文が空（「写真を送りました」は答えのときの埋め草）
        let photo = DMMessage(id: uuid(2), from: uuid(0), mine: true, text: "写真を送りました", t: t, photoId: uuid(9),
                              photoOnly: true, heart: true)
        XCTAssertEqual(DMRetention.storedBytes(photo, room: .direct),
                       try size(["id": uuid(2), "from": uuid(0), "text": "", "t": t, "photoId": uuid(9), "heart": true]))
        let reply = DMMessage(id: uuid(3), from: uuid(0), mine: true, text: "いいね", t: t, via: "story", storyId: "story-1")
        XCTAssertEqual(DMRetention.storedBytes(reply, room: .direct),
                       try size(["id": uuid(3), "from": uuid(0), "text": "いいね", "t": t, "via": "story", "storyId": "story-1"]))
        XCTAssertEqual(DMRetention.storedBytes(message(4, "いつ？"), room: .group),
                       try size(["id": uuid(4), "from": uuid(0), "text": "いつ？", "t": t, "n": 1234]))
        let added = DMMessage(id: uuid(5), from: uuid(0), mine: true, text: "", t: t,
                              groupEvent: GroupEvent(type: "photos", targets: [uuid(6), uuid(7)], name: "旅", count: 2))
        XCTAssertEqual(DMRetention.storedBytes(added, room: .group),
                       try size(["id": uuid(5), "from": uuid(0), "t": t, "n": 1234,
                                 "event": ["type": "photos", "targets": [uuid(6), uuid(7)], "name": "旅", "count": 2,
                                           "photoIds": [uuid(8), uuid(9)]] as [String: Any]]))
    }

    /// 決めた文そのまま（中黒も句点も無い1行）
    func testWording() {
        XCTAssertEqual(DMRetention.notice, L("古いメッセージは表示されなくなります", "Older messages will stop being shown"))
        XCTAssertEqual(DMRetention.messagesMax, 200)
        XCTAssertEqual(DMRetention.budgetBytes, 40_960)
    }
}
