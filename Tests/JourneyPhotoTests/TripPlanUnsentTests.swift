import XCTest
@testable import JourneyPhoto

/// 圏外で直した旅行プランが、画面を離れても、アプリを閉じても残り、つながったら送られること（2026-12-22・`TripPlanUnsentCenter`）。
/// 「アプリを閉じて開き直した」は、同じ置き場で口を作り直して表す
@MainActor
final class TripPlanUnsentTests: XCTestCase {

    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suite = "TripPlanUnsentTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func launch(as user: String? = "me") -> TripPlanUnsentCenter {
        let center = TripPlanUnsentCenter(store: TripPlanUnsentStore(defaults: defaults))
        if let user { center.userChanged(to: user) }
        return center
    }

    private func item(_ id: String, _ note: String? = nil) -> TripItem { .spot(spotId: id, note: note) }

    private func plan(_ days: [[TripItem]], title: String = "金沢の旅", start: String? = nil, at version: Int = 1,
                      shared: Bool = false, id: String = "p") -> TripPlan {
        TripPlan(planId: id, title: title, startDate: start, days: days.map { TripDay(items: $0) }, updatedAt: "v\(version)",
                 share: shared ? TripShare(ownerId: "me", memberIds: ["me", "you"], rev: version) : nil)
    }

    private func draft(_ days: [[TripItem]], title: String = "金沢の旅", start: String? = nil) -> TripPlanUnsent.Draft {
        TripPlanUnsent.Draft(days: days.map { TripDay(items: $0) }, start: start, end: nil, title: title)
    }

    /// 見本のサーバー（送った中身を覚え、一覧を返す）
    private final class Server {
        var plans: [TripPlan]
        var patches: [TripPlanService.Patch] = []
        /// 次の書き込みで起きること（先頭から1つずつ）。`landed` は書けたのに返事が届かない
        enum Failure { case conflict(TripPlan), refused, lost, landed(TripPlan) }
        var failures: [Failure] = []
        var offline = false

        init(_ plans: [TripPlan]) { self.plans = plans }

        @MainActor var remote: TripPlanUnsentCenter.Remote {
            .init(list: { [self] in
                if offline { throw APIError.unreachable }
                return plans
            }, update: { [self] _, patch in
                patches.append(patch)
                guard !failures.isEmpty else { return }
                switch failures.removeFirst() {
                case .conflict(let now): plans = [now]; throw TripPlanService.Conflict()
                case .refused: throw TripPlanService.Refused(message: "使えない言葉があります")
                case .lost: throw APIError.unreachable
                case .landed(let now): plans = [now]; throw APIError.unreachable
                }
            })
        }
    }

    // MARK: - 残る・送る

    /// 🔴 圏外で直してアプリを閉じても、開き直すとそのまま残り、つながったら変えた分だけ送って消える
    func testEditsSurviveRelaunchAndAreSentLater() async throws {
        let base = plan([[item("a")], []])
        let mine = draft([[item("a"), item("b")], []])
        XCTAssertTrue(launch().keep(base: base, mine: mine))

        let center = launch()
        XCTAssertEqual(try XCTUnwrap(center.unsent("p"), "閉じたら、直した日程が消えた").mine, mine)
        XCTAssertEqual(center.unsent("p")?.base.plan, base)
        XCTAssertEqual(center.waitingIds, ["p"])

        let server = Server([base])
        server.offline = true
        var notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [])
        XCTAssertEqual(launch().unsent("p")?.mine, mine, "まだつながらないのに消した")

        server.offline = false
        notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [.sent])
        XCTAssertEqual(server.patches, [TripPlanService.Patch(days: mine.days)], "変えていない題や日付は送らない")
        XCTAssertNil(launch().unsent("p"))
        XCTAssertEqual(center.waitingIds, [])
    }

    /// 日程の画面を開いている間は、画面が送る（二重に送らない）
    func testAnOpenScreenSendsItsOwn() async {
        let center = launch()
        let server = Server([plan([[]])])
        center.keep(base: plan([[]]), mine: draft([[item("a")]]))
        center.beginEditing("p")
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.count, 0)
        center.endEditing("p")
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.count, 1)
    }

    /// 送っている間に直した分は、送れたあとも残る
    func testEditsMadeWhileSendingAreKept() {
        let center = launch()
        let first = draft([[item("a")]]), second = draft([[item("a"), item("b")]])
        center.keep(base: plan([[]]), mine: second)
        center.sent("p", first, from: plan([[]]), now: plan([[item("a")]], at: 2))
        XCTAssertEqual(center.unsent("p")?.mine, second)
        XCTAssertEqual(center.unsent("p")?.base.updatedAt, "v2", "古い姿のままだと、自分の送信を別の端末の変更と取り違える")
        center.sent("p", second, from: plan([[item("a")]], at: 2), now: plan([[item("a"), item("b")]], at: 3))
        XCTAssertNil(center.unsent("p"))
    }

    // MARK: - 先に戻ったあと、開き直して続きを直す

    /// 前の画面が A を後ろで送っている間に、開き直した画面が B に直す。A が通ったあと、B は選ばせずに送れる
    /// （開き直した画面は、古い姿と比べ続けている）
    func testReopenedEditsAreNotAConflictWithMyOwnSend() async {
        let old = plan([[]]), first = draft([[item("a")]]), second = draft([[item("a"), item("b")]])
        let landed = plan([[item("a")]], at: 2)
        // B に直したのが、A が通る前でも後でも同じ
        for editsBeforeLanding in [true, false] {
            let center = launch()
            center.forget("p")
            center.keep(base: old, mine: first)
            center.willSend("p", first)
            if editsBeforeLanding { center.keep(base: old, mine: second) }
            center.sent("p", first, from: old, now: landed)
            center.keep(base: old, mine: second)
            let tried = center.tried(from: old)
            XCTAssertEqual(TripPlanMerge.step(base: old, mine: second, tried: tried, server: landed), .send(second),
                           "自分の前の送りを「別の端末で変わった」と止めた（先に直した: \(editsBeforeLanding)）")
            // 本当に別の端末が変えていたら、今までどおり選んでもらう
            XCTAssertEqual(TripPlanMerge.step(base: old, mine: second, tried: tried, server: plan([[item("z")]], at: 3)), .ask)
        }
    }

    /// 前の画面が、仲間の変更に重ねて A を送った。開き直した画面は重ねる前の姿から B に直しているので、
    /// それを「自分の前の送り」とみなして B をそのまま送ると、仲間の足した場所が消える
    func testReopenedEditsKeepWhatOthersAddedWhenMyFirstSendWasMerged() async {
        let old = plan([[item("a")]], shared: true)
        let theirs = plan([[item("a"), item("theirs")]], at: 2, shared: true)
        let first = draft([[item("a"), item("mine")]]), second = draft([[item("a"), item("mine"), item("more")]])
        let merged = TripPlanMerge.rebased(base: old, mine: first, server: theirs, keepsMine: false)
        let landed = plan(merged.days.map(\.items), at: 3, shared: true)
        for editsBeforeLanding in [true, false] {
            let center = launch()
            center.forget("p")
            center.keep(base: theirs, mine: merged)
            center.willSend("p", merged)
            if editsBeforeLanding { center.keep(base: old, mine: second) }
            center.sent("p", merged, from: theirs, now: landed)
            center.keep(base: old, mine: second)
            guard case .send(let next) = TripPlanMerge.step(base: old, mine: second, tried: center.tried(from: old), server: landed)
            else { return XCTFail("送れない") }
            for id in ["a", "theirs", "mine", "more"] {
                XCTAssertTrue(next.days[0].items.contains(item(id)), "\(id) が消えた（先に直した: \(editsBeforeLanding)）")
            }
            // 画面を閉じたあと、画面の外の口が送っても同じ
            let server = Server([landed])
            _ = await center.sendWaiting(server.remote)
            XCTAssertEqual(server.patches.last?.days, next.days, "先に直した: \(editsBeforeLanding)")
        }
    }

    /// 送っている間に一度元に戻してから直し直しても、自分の前の送りを別の端末の変更と取り違えない
    func testEditsMadeAfterUndoingDuringASendAreNotAConflict() {
        let center = launch()
        let old = plan([[]]), first = draft([[item("a")]]), second = draft([[item("b")]])
        center.keep(base: old, mine: first)
        center.willSend("p", first)
        center.forget("p")
        center.sent("p", first, from: old, now: plan([[item("a")]], at: 2))
        center.keep(base: old, mine: second)
        XCTAssertEqual(TripPlanMerge.step(base: old, mine: second, tried: center.tried(from: old), server: plan([[item("a")]], at: 2)),
                       .send(second))
    }

    /// 離れた画面は、残してある直しが自分の中身のままのときだけ送る（続きを直された、もう送られたなら任せる）
    func testALeftScreenStepsAsideForNewerEdits() {
        let center = launch()
        let first = draft([[item("a")]]), second = draft([[item("a"), item("b")]])
        center.keep(base: plan([[]]), mine: first)
        XCTAssertTrue(center.isKept("p", as: first))
        center.keep(base: plan([[]]), mine: second)
        XCTAssertFalse(center.isKept("p", as: first), "新しい直しを、古い中身で上書きする")
        center.sent("p", second, from: plan([[]]), now: plan([[item("a"), item("b")]], at: 2))
        XCTAssertFalse(center.isKept("p", as: first), "もう送れた続きを、古い中身に戻す")
    }

    /// 下にある日程の画面の直しを、上に開いた「旅行プランに入れる」が送った: 直しは無い物として扱い、残し直さない
    func testEditsSentFromAnotherPageAreNotSentAgain() async throws {
        let center = launch()
        let base = plan([[item("a")]]), mine = draft([[item("a"), item("b")]])
        center.keep(base: base, mine: mine)
        XCTAssertFalse(center.isDelivered(base: base, mine: mine))
        _ = try await plansToAdd(center, Server([base])).get()
        XCTAssertTrue(center.isDelivered(base: base, mine: mine), "自分で足したのに「別の端末で変わった」になる")
        center.keep(base: base, mine: mine)
        XCTAssertNil(center.unsent("p"), "送り終えた直しを残し直した")
        // 続けて直した分と、新しい姿から同じ形に直した分は、まだ送れていない
        XCTAssertFalse(center.isDelivered(base: base, mine: draft([[item("b")]])))
        XCTAssertFalse(center.isDelivered(base: plan([[item("c")]], at: 5), mine: mine))
        center.keep(base: base, mine: draft([[item("b")]]))
        XCTAssertNotNil(center.unsent("p"))
        XCTAssertFalse(center.isDelivered(base: base, mine: mine), "ほかに残っている直しがあるのに、無い物とした")
        // 人が替わったら忘れる
        center.forget("p")
        center.userChanged(to: "you")
        XCTAssertFalse(center.isDelivered(base: base, mine: mine))
    }

    /// 仲間の変更に重ねて送った回も、画面が持っている（重ねる前の）直しで見分ける
    func testDeliveredIsKnownByTheEditsBeforeMerging() async {
        let center = launch()
        let base = plan([[item("a")]], shared: true), mine = draft([[item("a"), item("mine")]])
        center.keep(base: base, mine: mine)
        let server = Server([plan([[item("a"), item("theirs")]], at: 2, shared: true)])
        server.failures = [.conflict(plan([[item("a"), item("theirs"), item("more")]], at: 3, shared: true))]
        let notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [.sent])
        XCTAssertTrue(center.isDelivered(base: base, mine: mine))
    }

    // MARK: - 別の人・別の端末が先に直していた

    /// 仲間が先に直していたら、その上に自分が変えた分だけを重ねて送る（版を添える）
    func testSharedPlanIsMerged() async {
        let center = launch()
        center.keep(base: plan([[item("a")]], shared: true), mine: draft([[item("a"), item("mine")]]))
        let server = Server([plan([[item("a"), item("theirs")]], title: "秋の金沢", at: 4, shared: true)])
        let notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [.sent])
        let sent = server.patches.first
        XCTAssertEqual(sent?.rev, 4)
        XCTAssertNil(sent?.title, "仲間が直した題を戻した")
        XCTAssertEqual(sent?.days?.first?.items, [item("a"), item("theirs"), item("mine")])
    }

    /// 送る間に仲間が先に書いた（409）: 読み直して重ね直す。続くなら上限で止め、直しは残す
    func testConflictWhileSendingIsRetriedAndKept() async {
        let center = launch()
        center.keep(base: plan([[item("a")]], shared: true), mine: draft([[item("a"), item("mine")]]))
        let server = Server([plan([[item("a")]], shared: true)])
        server.failures = [.conflict(plan([[item("a"), item("theirs")]], at: 2, shared: true))]
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.last?.days?.first?.items, [item("a"), item("theirs"), item("mine")])
        XCTAssertEqual(server.patches.last?.rev, 2)
        XCTAssertNil(center.unsent("p"))

        // 送れた直しと同じ版から同じ直しは二度と来ないので、版を進める
        center.keep(base: plan([[item("a")]], at: 5, shared: true), mine: draft([[item("a"), item("mine")]]))
        server.plans = [plan([[item("a")]], at: 5, shared: true)]
        server.patches = []
        server.failures = (6...35).map { .conflict(plan([[item("a")]], at: $0, shared: true)) }
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.count, TripAutosave.maxRebases + 1, "上限なしに送り直している")
        XCTAssertNotNil(center.unsent("p"))
    }

    /// 🔴 両方で同じ所を変えていたら、黙って上書きも、黙って捨てることもしない。知らせて残し、選ぶまで送らない
    func testClashesAreAskedNotOverwritten() async {
        let cases: [(String, TripPlan, TripPlanUnsent.Draft, TripPlan)] = [
            ("題", plan([[]], shared: true), draft([[]], title: "私の題"), plan([[]], title: "仲間の題", at: 2, shared: true)),
            ("出発日", plan([[]], start: "2027-01-01", shared: true), draft([[]], start: "2027-01-02"),
             plan([[]], start: "2027-01-03", at: 2, shared: true)),
            ("メモ", plan([[item("a")]], shared: true), draft([[item("a", "朝")]]), plan([[item("a", "夕方")]], at: 2, shared: true)),
            ("外した場所のメモ", plan([[item("a")]], shared: true), draft([[]]), plan([[item("a", "夕方")]], at: 2, shared: true)),
            ("メモを書いた場所を外された", plan([[item("a")]], shared: true), draft([[item("a", "朝")]]), plan([[]], at: 2, shared: true)),
            ("置いた日", plan([[item("a")], [], []], shared: true), draft([[], [item("a")], []]),
             plan([[], [], [item("a")]], at: 2, shared: true)),
            ("本人だけのプラン", plan([[]]), draft([[item("a")]]), plan([[item("b")]], at: 2)),
        ]
        for (name, base, mine, now) in cases {
            let center = launch()
            center.forget("p")
            center.keep(base: base, mine: mine)
            let server = Server([now])
            let notices = await center.sendWaiting(server.remote)
            XCTAssertEqual(notices, [.ask(TripPlan.displayTitle(mine.title))], name)
            XCTAssertEqual(server.patches.count, 0, "\(name): 上書きした")
            XCTAssertEqual(launch().unsent("p")?.mine, mine, "\(name): 直した分が消えた")
            // 前面に戻るたびに同じ知らせを出さない
            let again = await center.sendWaiting(server.remote)
            XCTAssertEqual(again, [], name)
        }
    }

    /// 「変えた分を残す」: 向こうの変更の上に自分の分を重ねる。両方で変えた所は自分の中身。書いたメモは失わない
    func testKeepingMine() {
        let base = plan([[item("a"), item("b")]])
        let now = plan([[item("b", "向こう"), item("new")]], at: 2)
        let mine = draft([[item("a", "朝いちばん"), item("b")]], title: "私の題")
        guard case .send(let sent) = TripPlanMerge.step(base: base, mine: mine, server: now, keepsMine: true) else {
            return XCTFail("送らない")
        }
        XCTAssertEqual(sent.title, "私の題")
        XCTAssertEqual(sent.days.first?.items, [item("a", "朝いちばん"), item("b", "向こう"), item("new")])
    }

    /// 届いたのに返事だけ失った回を、別の端末の変更と取り違えない（続けて直した分も送れる）
    func testALostReplyIsNotAConflict() async {
        let center = launch()
        let mine = draft([[item("a")]])
        center.keep(base: plan([[]]), mine: mine)
        let server = Server([plan([[]])])
        server.failures = [.landed(plan([[item("a")]], at: 2))]
        var notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [])
        // 続けて直す
        let more = draft([[item("a"), item("b")]])
        center.keep(base: plan([[]]), mine: more)
        notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [.sent])
        XCTAssertEqual(server.patches.last?.days, more.days)
        // 続けて直していなければ、もう届いているので送らない
        XCTAssertEqual(TripPlanMerge.step(base: plan([[]]), mine: mine, server: plan([[item("a")]], at: 2)), .settled)
    }

    /// 仲間の変更に重ねて送り、返事だけ届かなかった。そのあと送り直しても、仲間が足した場所を消さない
    func testALostReplyAfterAMergeKeepsTheirs() async {
        let center = launch()
        center.keep(base: plan([[item("a")]], shared: true), mine: draft([[item("a"), item("mine")]]))
        let merged = [item("a"), item("theirs"), item("mine")]
        let server = Server([plan([[item("a"), item("theirs")]], at: 2, shared: true)])
        server.failures = [.landed(plan([merged], at: 3, shared: true))]
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(center.unsent("p")?.mine.days.first?.items, merged)
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.count, 1, "もう届いているのに送り直した")
        XCTAssertNil(center.unsent("p"))
    }

    /// 断られたら残して知らせる（同じ中身を送り続けない）。サーバーの不調や期限切れは、黙って次に送る
    func testRefusedIsKeptAndTold() async {
        let center = launch()
        center.keep(base: plan([[]]), mine: draft([[item("a")]]))
        let server = Server([plan([[]])])
        server.failures = [.lost, .refused]
        var notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [])
        notices = await center.sendWaiting(server.remote)
        XCTAssertEqual(notices, [.ask("金沢の旅")])
        _ = await center.sendWaiting(server.remote)
        XCTAssertEqual(server.patches.count, 2)
        XCTAssertNotNil(center.unsent("p"))
        for (error, again) in [(APIError.unreachable, true), (.server(status: 503, message: ""), true),
                               (.server(status: 401, message: ""), true), (.server(status: 400, message: "x"), false)] {
            XCTAssertEqual(TripPlanUnsentCenter.sendsAgain(after: error), again, "\(error)")
        }
    }

    /// プランが消されていたら、残せなかったと知らせる
    func testAGonePlanIsTold() async {
        let center = launch()
        center.keep(base: plan([[]]), mine: draft([[item("a")]]))
        let notices = await center.sendWaiting(Server([]).remote)
        XCTAssertEqual(notices, [.gone("金沢の旅")])
        XCTAssertNil(center.unsent("p"))
    }

    // MARK: - 人が替わる

    /// 本人が押したログアウトと退会、別の人のログインで消える。期限切れと、圏外の起動で誰か分からない回は残る
    func testUserChanges() {
        let mine = draft([[item("a")]])
        let center = launch()
        center.keep(base: plan([[]]), mine: mine)
        center.userChanged(to: nil, mayReturn: true)
        XCTAssertEqual(launch().unsent("p")?.mine, mine, "期限切れで消した")

        let other = launch(as: "you")
        XCTAssertNil(other.unsent("p"), "前の人の日程を次の人に見せた")
        XCTAssertEqual(other.waitingIds, [])
        XCTAssertNil(launch().unsent("p"), "別の人が入ったら端末からも消す")

        let again = launch()
        again.keep(base: plan([[]]), mine: mine)
        again.userChanged(to: nil)
        XCTAssertNil(launch().unsent("p"), "ログアウトで消えない")
        XCTAssertFalse(launch(as: nil).keep(base: plan([[]]), mine: mine), "誰か分からない間は残さない")

        launch().keep(base: plan([[]]), mine: mine)
        AccountLocalData.remove(userId: "me", username: nil, defaults: defaults)
        XCTAssertNil(launch().unsent("p"), "退会で消えない")
    }


    // MARK: - 残した直しのあるプランに、別の画面から足す

    private func plansToAdd(_ center: TripPlanUnsentCenter, _ server: Server) async -> Result<[TripPlan], TripAddSheet.Blocked> {
        await TripAddSheet.plansToAdd(to: "p", center: center, list: { try await server.remote.list() }, update: { id, patch in
            try await server.remote.update(id, patch)
            let old = server.plans[0]
            server.plans = [TripPlan(planId: id, title: old.title, days: patch.days ?? old.days, updatedAt: "v\(server.patches.count + 1)")]
            return server.plans
        })
    }

    /// 残した直しを先に送り、送ったあとの日程に足す（自分の書き込みどうしをぶつけない）
    func testKeptEditsAreSentBeforeAdding() async throws {
        let center = launch()
        let server = Server([plan([[item("a")]])])
        center.keep(base: plan([[item("a")]]), mine: draft([[item("a"), item("b")]]))
        let plans = try await plansToAdd(center, server).get()
        XCTAssertEqual(TripAddSheet.daysAdding([item("c")], to: "p", day: 0, shown: server.plans[0].days, in: plans), [TripDay(items: [item("a"), item("b"), item("c")])],
                       "残した直しを追い越して足した")
        XCTAssertNil(center.unsent("p"))
        XCTAssertEqual(server.patches.count, 1)
    }

    /// 残した直しが送れない・選んでもらう所があるなら、足さずにわけを出す
    func testAddingWaitsWhenKeptEditsCannotBeSent() async {
        let center = launch()
        let mine = draft([[item("a"), item("b")]])
        center.keep(base: plan([[item("a")]]), mine: mine)
        let server = Server([plan([[item("a")]])])
        server.offline = true
        var result = await plansToAdd(center, server)
        XCTAssertEqual(result, .failure(.init(text: Labels.Common.checkConnection)))
        XCTAssertEqual(center.unsent("p")?.mine, mine)
        // 別の端末が先に直していた
        server.offline = false
        server.plans = [plan([[item("z")]], at: 5)]
        for _ in 0..<2 {
            result = await plansToAdd(center, server)
            XCTAssertEqual(result, .failure(.init(text: TripAutosave.askToast("金沢の旅"))))
        }
        XCTAssertEqual(server.patches.count, 0)
        XCTAssertEqual(center.unsent("p")?.mine, mine, "選んでもらう前に消した")
    }

    /// 先に戻ったあと、日程の画面が後ろで送っている間は、終わるのを待ってから足す。終わらなければ足さない
    func testAddingWaitsForTheScreenThatIsStillSending() async {
        let center = launch()
        let mine = draft([[item("a"), item("b")]])
        center.keep(base: plan([[item("a")]]), mine: mine)
        center.beginEditing("p")
        let server = Server([plan([[item("a")]])])
        let blocked = await center.sendBeforeAdding(to: "p", remote: server.remote, patience: 0)
        XCTAssertEqual(blocked, Labels.Common.checkConnection, "送っている最中の直しを追い越して足せる")
        // 待っている間に、画面が送り終えた
        let waiting = Task { await center.sendBeforeAdding(to: "p", remote: server.remote) }
        await Task.yield()
        center.sent("p", mine, from: plan([[item("a")]]), now: plan([[item("a"), item("b")]], at: 2))
        let done = await waiting.value
        XCTAssertNil(done)
        XCTAssertEqual(server.patches.count, 0, "画面が送った分を、もう一度送った")
        // 止まっている直しは、待たずに確かめてもらう
        center.keep(base: plan([[item("a"), item("b")]], at: 2), mine: draft([[item("b")]]))
        center.stop("p")
        let asked = await center.sendBeforeAdding(to: "p", remote: server.remote)
        XCTAssertEqual(asked, TripAutosave.askToast("金沢の旅"))
    }

    /// 画面に出る文（中黒で区切らない・「捨てる」を使わない）
    func testWording() {
        let texts = [TripAutosave.keptToast, TripAutosave.waitingLine, TripAutosave.waitingOfflineNote, TripAutosave.sentLaterToast,
                     TripAutosave.askToast("旅"), TripAutosave.goneToast("旅")]
            + [TripAutosave.Problem.offline, .unreachable, .conflict].compactMap { TripAutosave.banner($0, dirty: true, canKeep: true) }
        XCTAssertEqual(texts.count, 9)
        for text in texts {
            XCTAssertFalse(text.contains("・") || text.contains("捨て"), text)
        }
    }
}
