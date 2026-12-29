import XCTest
@testable import JourneyPhoto

/// グループの DM の知らせ（2026-11-20・札 #582）。`NotificationRouter`（@MainActor）を呼ぶので型ごと主スレッドで流す
@MainActor
final class GroupDMPushTests: XCTestCase {

    // MARK: - 知らせ（thread-id で束ねる・押すとその会話へ）

    func testPushThreadIdAndRouting() async throws {
        let gid = "6f1c2a10-0000-4000-8000-000000000001"
        let payload: [AnyHashable: Any] = ["aps": ["alert": ["title": "けん、みお", "body": "みお からメッセージが届きました"],
                                                   "thread-id": gid],
                                           "type": "group", "groupId": gid]
        XCTAssertEqual(NotificationRouter.dmConversationId(payload), "group_\(gid)", "押してもグループの会話へ行かない")
        XCTAssertEqual(GroupText.groupId(fromConversation: "group_\(gid)"), gid)
        XCTAssertTrue(GroupText.opens("group_\(gid)", me: "me-0000"), "人が替わった後の門でグループの知らせを落とす")
        XCTAssertFalse(GroupText.opens("a_b", me: "me-0000"), "自分の入っていない1対1の会話を開く")
        // 旅行プランの会話の知らせ（tripchat・tripshare）も開く（札 #693: 門で落として何も開かなかった）
        XCTAssertTrue(GroupText.opens("trip_plan-123", me: "me-0000"), "旅行プランの会話の知らせを門で落とす")
        XCTAssertFalse(GroupText.opens("trip_", me: "me-0000"))
        // 読んだら通知センターから外す（同じ会話の知らせを拾う）
        let delivered: [(id: String, userInfo: [AnyHashable: Any])] = [("n1", payload), ("n2", ["type": "dm", "convId": "a_b"])]
        XCTAssertEqual(AppBadge.deliveredIds(delivered, conversationId: "group_\(gid)"), ["n1"])
        // 形の違う id は受け取らない
        XCTAssertNil(NotificationRouter.dmConversationId(["type": "group", "groupId": "../x"]))
        XCTAssertNil(GroupText.groupId(fromConversation: "group_"))
        // 受信箱は知らせの印をグループの会話へ積む
        let inbox = try AppSources.text("Sources/JourneyPhoto/Features/Messages/DMInboxView.swift")
        XCTAssertTrue(inbox.contains("GroupText.groupId(fromConversation: id)"))
    }

    // MARK: - 同じ会話の知らせで開き直す（2026-12-25）

    func testRouteRoundTripsTheConversationId() async {
        for id in ["a_b", "group_g1", "trip_p1"] {
            XCTAssertEqual(DMRoute(opening: id).conversationId(me: "a"), id, "知らせの会話と行き先が合わない")
        }
        XCTAssertEqual(DMRoute(opening: "group_g1"), .group(GroupOpen(groupId: "g1")))
        XCTAssertEqual(DMRoute(opening: "trip_p1"), .trip("p1"))
        XCTAssertEqual(DMRoute(opening: "a_b"), .conversation("a_b"))
        XCTAssertNil(DMRoute.requests.conversationId(me: "a"))
        // 「新しいメッセージ」から始めた会話も、同じ会話と分かる
        XCTAssertEqual(DMRoute.start(DMPeerSeed(id: "b", name: "B")).conversationId(me: "a"), DMRules.conversationId("a", "b"))
    }

    /// 会話から人の頁や写真へ進んでいる間（画面に会話が出ていない）は開き直す。目の前に出ているときだけ、そのまま
    func testSameConversationReopensUnlessItIsOnScreen() async {
        XCTAssertTrue(DMOpenRules.isAlreadyShowing("a_b", routeConversation: "a_b", showing: "a_b"))
        XCTAssertFalse(DMOpenRules.isAlreadyShowing("a_b", routeConversation: "a_b", showing: nil), "人の頁へ進んでいる間に押しても何も起きない")
        XCTAssertFalse(DMOpenRules.isAlreadyShowing("a_b", routeConversation: "a_b", showing: "a_c"))
        XCTAssertFalse(DMOpenRules.isAlreadyShowing("a_b", routeConversation: nil, showing: "a_b"),
                       "受信箱の下のタブで開いているだけなのに、受信箱に会話を積まない")
        // 同じ行き先でも、開き直した回は別の1枚（同じ箱だと画面が変わらない）。続けて2回押した回は積み直さない
        let page = DMRoutePage(route: .conversation("a_b")), input = DMRoutePage.Input(me: "a", onLeft: Uncompared {})
        let first = PageBox(target: page, input: input)
        XCTAssertNotEqual(first, PageBox(target: page, input: input))
        XCTAssertTrue(PageBox<DMRoutePage>.opening(page, over: first, with: input) === first)
    }

}
