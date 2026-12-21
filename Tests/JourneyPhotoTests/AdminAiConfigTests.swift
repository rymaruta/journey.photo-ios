import XCTest
@testable import JourneyPhoto

/// 管理画面の「AI の回数と金額」（管理者だけ・`api-user/src/adminAiConfig.ts` と同じ形）。
///
/// 🔴 範囲の外は保存できない（1人の月は100円まで、全体の月は500円まで、回数は1以上で「上限なし」は無い、1日 ≦ 月）。
/// 正はサーバーで、アプリはサーバーが返した範囲で先に確かめる
@MainActor
final class AdminAiConfigTests: XCTestCase {

    private let json = """
    {"config":{"limits":{"ask":{"free":{"day":20,"month":300},"pro":{"day":50,"month":1000}},
                         "trip":{"free":{"day":5,"month":30},"pro":{"day":20,"month":300}}},
               "userCapYen":90,"globalCapYen":400,"serverAi":true},
     "bounds":{"userCapMaxYen":100,"globalCapMaxYen":500,"dayMax":500,"monthMax":10000,"appliesWithinSeconds":60},
     "defaults":null}
    """

    private func state() throws -> AdminAiConfigState {
        try JSONDecoder().decode(AdminAiConfigState.self, from: Data(json.utf8))
    }

    func testDecodesServerShape() throws {
        let s = try state()
        XCTAssertEqual(s.config.limits.ask.free, AdminAiLimit(day: 20, month: 300))
        XCTAssertEqual(s.config.limits.trip.pro, AdminAiLimit(day: 20, month: 300))
        XCTAssertEqual(s.config.userCapYen, 90)
        XCTAssertEqual(s.config.globalCapYen, 400)
        XCTAssertTrue(s.config.serverAi)
        XCTAssertEqual(s.bounds.userCapMaxYen, 100)
        XCTAssertEqual(s.bounds.globalCapMaxYen, 500)
    }

    func testMissingBoundsFallBackToCeilings() throws {
        let s = try JSONDecoder().decode(AdminAiConfigState.self, from: Data("""
        {"config":{"limits":{"ask":{"free":{"day":1,"month":1},"pro":{"day":1,"month":1}},
                             "trip":{"free":{"day":1,"month":1},"pro":{"day":1,"month":1}}},
                   "userCapYen":1,"globalCapYen":1,"serverAi":false}}
        """.utf8))
        XCTAssertEqual(s.bounds, .fallback)
        XCTAssertEqual(AdminAiConfigBounds.fallback.userCapMaxYen, 100)
        XCTAssertEqual(AdminAiConfigBounds.fallback.globalCapMaxYen, 500)
    }

    func testSendsTheSameShapeTheServerReads() throws {
        let config = try state().config
        let data = try JSONEncoder().encode(config)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["limits", "userCapYen", "globalCapYen", "serverAi"])
        let limits = try XCTUnwrap(object["limits"] as? [String: [String: [String: Int]]])
        XCTAssertEqual(limits["ask"]?["pro"], ["day": 50, "month": 1000])
    }

    func testUnchangedDraftCannotBeSaved() throws {
        let s = try state()
        let draft = AdminAiConfigDraft(s.config)
        let check = draft.validate(s.bounds)
        XCTAssertEqual(check, .success(s.config))
        XCTAssertFalse(AdminAiConfigDraft.canSave(check, saved: s.config))
    }

    func testChangedDraftCanBeSaved() throws {
        let s = try state()
        var draft = AdminAiConfigDraft(s.config)
        draft.askFreeDay = "10"
        draft.globalCapYen = "３００"   // 全角の数字も読む
        draft.serverAi = false
        guard case .success(let config) = draft.validate(s.bounds) else { return XCTFail("通るはず") }
        XCTAssertEqual(config.limits.ask.free.day, 10)
        XCTAssertEqual(config.globalCapYen, 300)
        XCTAssertFalse(config.serverAi)
        XCTAssertTrue(AdminAiConfigDraft.canSave(.success(config), saved: s.config))
    }

    func testOutOfRangeCannotBeSaved() throws {
        let s = try state()
        let cases: [(String, (inout AdminAiConfigDraft) -> Void)] = [
            ("1人が100円を越える", { $0.userCapYen = "101" }),
            ("全体が500円を越える", { $0.globalCapYen = "501" }),
            ("金額が0円", { $0.userCapYen = "0" }),
            ("金額が空", { $0.globalCapYen = "" }),
            ("回数が0", { $0.askProDay = "0" }),
            ("回数が天井を越える（上限なしの代わり）", { $0.tripProMonth = "1000000" }),
            ("1日が月より多い", { $0.tripFreeDay = "40" }),
            ("数でない字", { $0.askFreeMonth = "たくさん" }),
            ("負の数", { $0.askFreeMonth = "-1" }),
            ("小数", { $0.userCapYen = "12.5" }),
        ]
        for (name, mutate) in cases {
            var draft = AdminAiConfigDraft(s.config)
            mutate(&draft)
            let check = draft.validate(s.bounds)
            guard case .failure(let message) = check else { XCTFail("\(name) が通った"); continue }
            XCTAssertFalse(message.isEmpty, name)
            XCTAssertFalse(AdminAiConfigDraft.canSave(check, saved: s.config), name)
        }
    }

    func testWordsOnScreen() {
        XCTAssertEqual(AdminAiConfigText.title, "AI の回数と金額")
        XCTAssertEqual(AdminAiConfigText.serverAi, "サーバーの AI を使う")
        XCTAssertEqual(AdminAiConfigService.path, "/user/admin/ai-config")
    }
}
