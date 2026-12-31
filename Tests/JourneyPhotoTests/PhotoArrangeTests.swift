import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 写真の並べ替え（`PhotoArrange`・2026-12-30 owner）。答えの表 `Tests/Fixtures/photo-arrange.json` は Web の
/// `lib/utils/__tests__/photoArrange.cases.json` と同じもの（アプリと Web で同じ順に並ぶ）
@MainActor
final class PhotoArrangeTests: XCTestCase {

    private struct Table: Decodable {
        struct Case: Decodable {
            let why: String
            let pinned: [String]
            let photos: [Row]
            let expect: [String]
        }
        struct Row: Decodable {
            let id: String
            let createdAt: String?
            let profileAt: String?
        }
        let cases: [Case]
    }

    override func tearDown() {
        AppConfig.testOverrides = nil
        StubProtocol.reset()
        super.tearDown()
    }

    /// `at` と `profile` は 2026-01-01 0時からのミリ秒
    private func photo(_ id: String, at: Int? = nil, profile: Int? = nil, order: Int? = nil, group: String? = nil) throws -> Photo {
        try decode(["id": id, "createdAt": at.map(stamp), "profileAt": profile.map(stamp), "postOrder": order, "groupId": group])
    }

    private func decode(_ values: [String: Any?]) throws -> Photo {
        var row = values.compactMapValues { $0 }
        (row["src"], row["userId"]) = ("/uploads/x.jpg", "me")
        return try JSONDecoder.api.decode(Photo.self, from: JSONSerialization.data(withJSONObject: row))
    }

    private func stamp(_ ms: Int) -> String {
        String(format: "2026-01-01T00:%02d:%02d.%03dZ", ms / 60_000, ms / 1000 % 60, ms % 1000)
    }

    private func abcd() throws -> [Photo] {
        try [photo("a", at: 5000), photo("b", at: 4000), photo("c", at: 3000), photo("d", at: 2000)]
    }

    /// 変わった写真の「id=時刻」
    private func times(_ arrange: PhotoArrange) -> [String] {
        arrange.changes.map { "\($0.id)=\($0.profileAt?.suffix(7).dropLast() ?? "nil")" }
    }

    func testArrangedMatchesTheSharedTable() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/photo-arrange.json")
        let table = try JSONDecoder().decode(Table.self, from: Data(contentsOf: url))
        XCTAssertGreaterThanOrEqual(table.cases.count, 8)
        for item in table.cases {
            let photos = try item.photos.map { try decode(["id": $0.id, "createdAt": $0.createdAt, "profileAt": $0.profileAt]) }
            XCTAssertEqual(PhotoPinning.pinnedFirst(photos, pinned: item.pinned).map(\.id), item.expect, item.why)
        }
    }

    func testMoveWritesOnlyWhatIsNeeded() throws {
        var first = PhotoArrange(profile: try abcd(), pinned: [])
        first.move("d", to: 0)
        XCTAssertEqual(times(first), ["d=05.001"])

        var between = PhotoArrange(profile: try abcd(), pinned: [])
        between.move("c", to: 1)
        XCTAssertEqual(times(between), ["c=04.500"])

        var last = PhotoArrange(profile: try abcd(), pinned: [])
        last.move("a", to: 3)
        XCTAssertEqual(times(last), ["a=01.999"])

        var tight = PhotoArrange(profile: try [photo("a", at: 5000), photo("b", at: 4999), photo("c", at: 3000)], pinned: [])
        tight.move("c", to: 1)
        XCTAssertEqual(times(tight), ["c=04.999", "b=04.998"])

        var same = PhotoArrange(profile: try [photo("a", at: 5000), photo("b", at: 5000), photo("c", at: 5000)], pinned: [])
        same.move("c", to: 1)
        XCTAssertEqual(times(same), ["c=04.999", "b=04.998"])
    }

    /// どこへ動かしても、保存した値で並べ直した順（アプリと Web で見える順）が、画面で見た順と同じ。
    /// 時刻の無い写真、同じ時刻の写真が混ざっていても
    func testShownOrderSurvivesSaving() throws {
        let photos = try [photo("a", at: 5000), photo("b", at: 5000), photo("c", at: 4999), photo("d", at: 841),
                          photo("x"), photo("y"), photo("z")]
        for from in photos.indices {
            for to in photos.indices {
                var arrange = PhotoArrange(profile: photos, pinned: [])
                arrange.move(photos[from].id, to: to)
                arrange.move("b", to: 5)
                let saved = PhotoArrange.copyOrder(from: arrange.changes, onto: photos)
                XCTAssertEqual(PhotoArrange.arranged(saved).map(\.id), arrange.photos.map(\.id), "\(from) → \(to)")
            }
        }
    }

    /// 千枚あっても、先頭へ動かして書くのは1枚
    func testMovingAmongAThousandWritesOne() throws {
        let photos = try (0..<1000).map { try photo("p\($0)", at: 3_000_000 - $0 * 1000) }
        var arrange = PhotoArrange(profile: photos, pinned: [])
        arrange.move("p999", to: 0)
        XCTAssertEqual(arrange.changes.map(\.id), ["p999"])
        XCTAssertEqual(arrange.photos.first?.id, "p999")
    }

    /// 画面に出ていない写真（読めなかった写真、別の端末で上げた写真）の場所は変わらない
    func testUnreadPhotosKeepTheirPlace() throws {
        let all = try abcd()
        var arrange = PhotoArrange(profile: all.filter { $0.id != "c" }, pinned: [])
        arrange.move("d", to: 1)
        XCTAssertEqual(PhotoArrange.arranged(PhotoArrange.copyOrder(from: arrange.changes, onto: all)).map(\.id),
                       ["a", "d", "b", "c"])
        XCTAssertEqual(try PhotoArrange.arranged([photo("new", at: 6000)] + arrange.photos).first?.id, "new",
                       "並べたあとの新しい投稿が、いちばん前に出ない")
    }

    func testMovingBackAndResetting() throws {
        var arrange = PhotoArrange(profile: try abcd(), pinned: [])
        XCTAssertFalse(arrange.canReset)
        arrange.move("d", to: 0)
        XCTAssertTrue(arrange.canReset)
        arrange.move("d", to: 3)
        XCTAssertTrue(arrange.changes.isEmpty, "元の順に動かし直したのに、変更があると言う")

        // 並べてある人: 元の順に戻すと、ピン留めした写真の値も消す
        let arranged = try [photo("d", at: 2000, profile: 5001), photo("a", at: 5000), photo("p", at: 1000, profile: 9000)]
        arrange = PhotoArrange(profile: arranged, pinned: ["p"])
        XCTAssertEqual(arrange.photos.map(\.id), ["d", "a"], "ピン留めした写真は動かせない")
        arrange.reset()
        XCTAssertEqual(arrange.photos.map(\.id), ["a", "d"])
        XCTAssertEqual(times(arrange), ["d=nil", "p=nil"])
        XCTAssertFalse(arrange.canReset)
    }

    /// 送って失敗した写真は、元の順に動かし直しても送る（サーバーには書けているかもしれない）
    func testFailedPhotosAreSentAgain() throws {
        var arrange = PhotoArrange(profile: try abcd(), pinned: [])
        arrange.move("d", to: 0)
        arrange.noteFailed(arrange.changes)
        XCTAssertEqual(times(arrange), ["d=05.001"])
        arrange.move("d", to: 3)
        XCTAssertEqual(times(arrange), ["d=nil"])
    }

    func testPostOrderDecidesTheCover() throws {
        let plain = try [photo("b", at: 2000, group: "g"), photo("a", at: 1000, group: "g"), photo("c", at: 3000, group: "g")]
        XCTAssertEqual(PhotoGroups.group(plain).first?.photos.map(\.id), ["a", "b", "c"], "番号が無ければ今までの順")

        var arrange = PhotoArrange(post: PhotoGroups.inPostOrder(plain))
        arrange.move("c", to: 0)
        XCTAssertEqual(arrange.changes.map(\.postOrder), [0, 1, 2])
        let saved = PhotoArrange.copyOrder(from: arrange.changes, onto: plain)
        XCTAssertEqual(PhotoGroups.group(saved).first?.cover.id, "c")
        XCTAssertEqual(PhotoGroups.group(saved).first?.photos.map(\.id), ["c", "a", "b"])
        arrange.move("c", to: 2)
        XCTAssertTrue(arrange.changes.isEmpty, "元の順に戻ったら送らない")
        // 番号の無い写真は後ろ
        XCTAssertEqual(try PhotoGroups.inPostOrder([photo("n", at: 1), photo("m", at: 2, order: 0)]).map(\.id), ["m", "n"])
    }

    /// 詳細で順を変えたあとに別の画面で並べ直しても、詳細の控えが前の順を重ねない（並べ替えは `updatedAt` を進めない）
    func testEditLedgerDoesNotBringBackTheOldOrder() throws {
        var ledger = PhotoEditOverlay()
        ledger.record(try photo("a", at: 1000, order: 0, group: "g"))
        let now = try photo("a", at: 1000, profile: 9000, order: 2, group: "g")
        XCTAssertEqual(ledger.apply(to: [now]), [now])
    }

    // MARK: - 送る、画面に写す

    private func api() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        StubProtocol.reset()
        AppConfig.testOverrides = [
            "JPEnvironmentName": "staging", "JPSiteBaseURL": "https://site.example.test",
            "JPUserApiBaseURL": "https://api.example.test", "JPCognitoUserPoolId": "pool",
            "JPCognitoClientId": "client", "JPCognitoRegion": "ap-northeast-1",
        ]
        return APIClient(baseURL: URL(string: "https://api.example.test")!, tokenProvider: StubTokenProvider(token: "t"),
                         session: URLSession(configuration: config))
    }

    func testSendsInHundredsAndKeepsNull() async throws {
        let service = PhotoService(api: api())
        StubProtocol.respond(status: 200, body: #"{"saved":1}"#)
        let photos = try (0..<250).map { (n: Int) in try photo("p\(n)", at: n) }
        try await service.saveOrder(.profile, of: photos)
        XCTAssertEqual(StubProtocol.requests, Array(repeating: "PUT /user/photos/order", count: 3))
        let bodies = try StubProtocol.bodies.map { try XCTUnwrap(JSONSerialization.jsonObject(with: $0) as? [String: Any]) }
        let items = bodies.compactMap { $0["items"] as? [[String: Any]] }
        XCTAssertEqual(items.map(\.count), [100, 100, 50])
        XCTAssertEqual(bodies.first?["field"] as? String, "profileAt")
        XCTAssertTrue(items.joined().allSatisfy { $0["value"] is NSNull }, "消す値の null が落ちている")

        StubProtocol.clearRequests()
        try await service.saveOrder(.post, of: [photo("a", profile: 1, order: 3)])
        let body = String(decoding: try XCTUnwrap(StubProtocol.lastBody), as: UTF8.self)
        XCTAssertTrue(body.contains(#""value":3"#) && body.contains("postOrder"), body)
    }

    /// サーバーにまだ口が無い回は、そう分かる文にする。ほかの失敗はその文
    func testMissingRouteSaysItCannotBeChangedNow() async throws {
        let service = PhotoService(api: api())
        StubProtocol.respond(status: 404, body: #"{"message":"Not Found"}"#)
        do {
            try await service.saveOrder(.profile, of: [photo("a", profile: 1)])
            XCTFail("404 で投げない")
        } catch {
            XCTAssertTrue(PhotoArrange.failure(error).contains(L("いまは並び順を変えられません", "You can't change the order right now")))
        }
        XCTAssertEqual(PhotoArrange.failure(APIError.unreachable), APIError.unreachable.errorDescription)
    }

    private func serve(_ photos: String) {
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"me","pinnedPhotoIds":["b"]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: photos)
    }

    /// 保存できた順をマイページに写す。ピン留めは先頭のまま。全部を元に戻した回も新しい順に戻る
    func testMyPageTakesTheSavedOrder() async throws {
        let model = MyPageViewModel(api: api())
        serve("""
        [{"id":"a","src":"/a","createdAt":"\(stamp(5000))","userId":"me"},{"id":"b","src":"/b","createdAt":"\(stamp(4000))","userId":"me"},
         {"id":"c","src":"/c","createdAt":"\(stamp(3000))","userId":"me"},{"id":"d","src":"/d","createdAt":"\(stamp(2000))","userId":"me"}]
        """)
        await model.load(for: "me")
        XCTAssertEqual(model.photos.map(\.id), ["b", "a", "c", "d"])
        var arrange = PhotoArrange(profile: model.photos, pinned: model.pinnedIds)
        arrange.move("d", to: 0)
        model.applyOrder(arrange.changes)
        XCTAssertEqual(model.photos.map(\.id), ["b", "d", "a", "c"])

        arrange = PhotoArrange(profile: model.photos, pinned: model.pinnedIds)
        arrange.reset()
        model.applyOrder(arrange.changes)
        XCTAssertEqual(model.photos.map(\.id), ["b", "a", "c", "d"], "元の順に戻したのに、並べた順のまま")
    }

    // MARK: - 旅と日常（2026-12-31）

    /// 旅 a b c と、日常 x y z が交互に並ぶ人
    private func mixedModel(pinned: String = "") async -> MyPageViewModel {
        let model = MyPageViewModel(api: api())
        serveMixed(pinned: pinned)
        await model.load(for: "me")
        return model
    }

    private func serveMixed(pinned: String = "", delay: TimeInterval = 0) {
        let rows = ["a", "x", "b", "y", "c", "z"].enumerated().map { index, id in
            let kind = "xyz".contains(id) ? #","kind":"daily""# : ""
            return #"{"id":"\#(id)","src":"/\#(id)","createdAt":"\#(stamp(9000 - index * 1000))","userId":"me"\#(kind)}"#
        }
        StubProtocol.reset()
        StubProtocol.respond(path: "/user/profile", status: 200, body: #"{"userId":"me","pinnedPhotoIds":[\#(pinned)]}"#)
        StubProtocol.respond(path: "/user/photos", status: 200, body: "[\(rows.joined(separator: ","))]", delay: delay)
    }

    /// 日常を並べ替えても旅は動かず、旅を並べ替えても日常は動かない。ピン留めはそれぞれの先頭のまま
    func testTripsAndDailyAreArrangedApart() async throws {
        let model = await mixedModel(pinned: #""c","z""#)
        XCTAssertEqual(model.photos.map(\.id), ["c", "a", "b"])
        XCTAssertEqual(model.daily.map(\.id), ["z", "x", "y"])

        var arrange = PhotoArrange(profile: model.daily, pinned: model.pinnedIds)
        XCTAssertEqual(arrange.photos.map(\.id), ["x", "y"])
        arrange.move("y", to: 0)
        model.applyOrder(arrange.changes)
        XCTAssertEqual(model.daily.map(\.id), ["z", "y", "x"], "日常の並べ替えが効かない")
        XCTAssertEqual(model.photos.map(\.id), ["c", "a", "b"], "日常を並べ替えたら旅が動いた")

        arrange = PhotoArrange(profile: model.photos, pinned: model.pinnedIds)
        arrange.move("b", to: 0)
        model.applyOrder(arrange.changes)
        XCTAssertEqual(model.photos.map(\.id), ["c", "b", "a"])
        XCTAssertEqual(model.daily.map(\.id), ["z", "y", "x"], "旅を並べ替えたら日常が動いた")
    }

    /// 読み直しの途中で日常に移し、日常を並べ替えた。古い答えが着いても、移した札にも並べた順にも残り、消えず、二重にならない。
    /// 元に戻しても1枚のまま
    func testArrangingRightAfterMovingKeepsBoth() async throws {
        let model = await mixedModel()
        serveMixed(delay: 0.5)
        let loading = Task { await model.load() }
        for _ in 0..<400 where !StubProtocol.requests.contains("GET /user/photos") { try await Task.sleep(nanoseconds: 2_000_000) }

        let toasts = ToastCenter()
        let trip = try XCTUnwrap(model.photos.first { $0.id == "b" })
        await DailyMove.shared.run([trip], toDaily: true, ledger: PhotoEditLedger(), toasts: toasts) { _, _ in }
        model.applyMoves()
        XCTAssertEqual(model.photos.map(\.id), ["a", "c"])
        XCTAssertEqual(model.daily.map(\.id), ["x", "b", "y", "z"], "移した写真が、投稿した順の場所に入らない")
        var arrange = PhotoArrange(profile: model.daily, pinned: [])
        arrange.move("b", to: 0)
        arrange.move("z", to: 1)
        model.applyOrder(arrange.changes)
        await loading.value
        XCTAssertEqual(model.photos.map(\.id), ["a", "c"], "読み直しが、移した写真を旅へ戻した")
        XCTAssertEqual(model.daily.map(\.id), ["b", "z", "x", "y"], "読み直しが、並べる前の順に戻した")

        // 次の答えもまだ古い: 移した写真は、手元の姿と並べた順のまま
        serveMixed()
        await model.load()
        XCTAssertEqual(model.photos.map(\.id), ["a", "c"])
        XCTAssertEqual(model.daily.map(\.id), ["b", "x", "y", "z"], "移した写真だけ、並べた順を失った")

        let undone = await toasts.undo?.run()
        XCTAssertEqual(undone, true)
        model.applyMoves()
        XCTAssertEqual(model.photos.map(\.id), ["a", "b", "c"], "元に戻したら、消えるか、二重になった")
        XCTAssertEqual(model.photos[1].profileAt, stamp(8001), "元に戻したら、並べた時刻を失った")
        XCTAssertEqual(model.daily.map(\.id), ["x", "y", "z"])
    }

    /// 長押しのメニュー: 入れ替え、ピン留め、並べ替え、の順。同じ操作は詳細の「…」と同じ言葉
    func testLongPressMenu() throws {
        let trips = try [photo("a", at: 3000, group: "g"), photo("b", at: 2000, group: "g"), photo("c", at: 1000)]
        let daily = try ["x", "y"].map { try decode(["id": $0, "kind": "daily"]) }
        func menu(_ photo: Photo, _ shelf: [Photo], pinned: [String] = [], multiple: Bool = false, moves: Bool = true) -> [MyPagePhotoMenu.Item] {
            MyPagePhotoMenu.items(photo, in: shelf, pinned: pinned, multiple: multiple, movesKind: moves)
        }
        let full = menu(trips[0], trips, multiple: true)
        XCTAssertEqual(full.map(\.title), ["日常に移す", "プロフィールの先頭にピン留め", "並び順を変える", "写真の順番を変える"])
        XCTAssertEqual(Set(full.map(\.identifier)).count, 4)
        XCTAssertEqual(menu(daily[0], daily, pinned: ["x"]).map(\.title), ["旅に移す", "ピン留めを解除"], "動かせる写真が1枚なのに並べ替えが出る")
        XCTAssertEqual(menu(trips[2], trips, moves: false), [.pin(true), .arrange], "日常の口が無いのに入れ替えが出る")
        // 日常だけの人は「投稿」に日常が並ぶ。そこでも並べ替えられる
        XCTAssertTrue(menu(daily[0], ProfileShelves(trips: [], daily: daily).posts).contains(.arrange))
    }
}
