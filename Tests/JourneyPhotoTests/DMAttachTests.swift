import XCTest
@testable import JourneyPhoto

/// 会話の「＋」（2026-12-11・札 #875 の 1・`DMAttach`）。送れる物を選り分ける決まりと、送っている1通の控えを動きで確かめる
final class DMAttachTests: XCTestCase {

    private let site = URL(string: "https://journey-photo.com")!

    private func photo(_ id: String, title: String = "", location: String? = nil, published: Bool? = nil,
                       audience: String? = nil, owner: String? = "me") throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://example.test/\(id).jpg\"",
                      "\"thumbSrc\":\"https://example.test/\(id)-thumb.jpg\""]
        if let owner { fields.append("\"userId\":\"\(owner)\"") }
        if !title.isEmpty { fields.append("\"title\":\"\(title)\"") }
        if let location { fields.append("\"location\":\"\(location)\"") }
        if let published { fields.append("\"published\":\(published)") }
        if let audience { fields.append("\"audience\":\"\(audience)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    // MARK: ＋ を押せるか

    /// 承認前（自分が始めた・まだ会話が無い）と送れない会話では押せない。受け取ったリクエストと承認済みは押せる
    func testPlusIsLockedBeforeAcceptance() {
        XCTAssertTrue(DMAttach.canAttach(canSend: true, isNew: false, remaining: nil), "承認済みの会話で押せない")
        XCTAssertFalse(DMAttach.canAttach(canSend: true, isNew: false, remaining: 2), "承認前（残り2通）で押せる")
        XCTAssertFalse(DMAttach.canAttach(canSend: true, isNew: true, remaining: nil), "まだ会話が無いのに押せる")
        XCTAssertFalse(DMAttach.canAttach(canSend: false, isNew: false, remaining: nil), "送れない会話で押せる")
    }

    // MARK: 自分の写真

    /// 並べるのは全体に公開した写真だけ（下書きと、公開を絞った写真は相手が開けない）。並びはそのまま
    func testOnlyPublicPhotosAreOffered() throws {
        let photos = [try photo("p1"), try photo("draft", published: false), try photo("p2"),
                      try photo("friends", audience: "followers")]
        XCTAssertEqual(DMAttach.photos(photos, me: "me").map(\.id), ["p1", "p2"])
    }

    /// 読み込み口が人の写真を混ぜて返しても、並べるのは自分の写真だけ（持ち主の分からない写真・ログインしていないときも出さない）
    func testOthersPhotosAreNeverOffered() throws {
        let photos = [try photo("mine"), try photo("theirs", owner: "x"), try photo("unknown", owner: nil)]
        XCTAssertEqual(DMAttach.photos(photos, me: "me").map(\.id), ["mine"], "人の写真を送れてしまう")
        XCTAssertEqual(DMAttach.photos(photos, me: nil), [])
    }

    /// 送れる写真が無いときの訳: 自分の写真が無ければ投稿を勧め、あるのに全体に公開したものが無ければそう言う
    func testPhotoEmptyReason() throws {
        XCTAssertEqual(DMAttach.photoEmpty([], me: "me"), .noPosts)
        XCTAssertEqual(DMAttach.photoEmpty([try photo("theirs", owner: "x")], me: "me"), .noPosts, "人の写真で「公開した写真が無い」と言う")
        XCTAssertEqual(DMAttach.photoEmpty([try photo("draft", published: false)], me: "me"), .noPublic,
                       "写真があるのに「まだ投稿がありません」と言う")
    }

    // MARK: 送れるか・断られたとき

    /// 旅行プランは今の入口と同じ門（共有できる相手）のときだけ。それ以外は訳を出して押せなくする
    func testPlanShareIsLockedWithoutSharePeer() {
        XCTAssertNil(DMAttach.planShareLock(canShare: true))
        XCTAssertEqual(DMAttach.planShareLock(canShare: false), L("承認すると共有できます", "You can share once you accept."))
        XCTAssertTrue(DMAttach.planShareNote(peerName: "さき").contains("さき"))
    }

    /// 圏外・送っている最中（旅行プランの共有を待つ間も、知らせの1通が送っている最中になる）・「＋」を押せない会話では、
    /// トレイから次の1通を送り始められない
    func testTrayIsDisabledWhileSending() {
        XCTAssertTrue(DMAttach.canBegin(canAttach: true, offline: false, sending: false))
        XCTAssertFalse(DMAttach.canBegin(canAttach: true, offline: false, sending: true), "送っている最中に次を送れる")
        XCTAssertFalse(DMAttach.canBegin(canAttach: true, offline: true, sending: false), "圏外で送れる")
        XCTAssertFalse(DMAttach.canBegin(canAttach: false, offline: false, sending: false), "承認前に送れる")
        // 共有を待つ間: 共有の前に知らせの1通を控えに入れるので「送っている最中」になる
        var log = DMThreadLog()
        XCTAssertTrue(log.begin(text: "旅行プラン「秋の京都」を共有しました", clientId: "k-plan", attached: true))
        XCTAssertFalse(DMAttach.canBegin(canAttach: true, offline: false, sending: log.isSending), "共有を待つ間に次を送れる")
    }

    /// 旅行プランを共有できるのは、今の入口と同じ門（承認済みの会話）だけ
    func testCanSharePlanMatchesTheExistingGate() {
        func share(incoming: Bool = false, peer: Bool = true, isNew: Bool = false, deleted: Bool = false,
                   state: DMEntryState? = .inbox, remaining: Int? = nil) -> Bool {
            DMAttach.canSharePlan(incomingRequest: incoming, hasPeer: peer, isNew: isNew, deletedPeer: deleted,
                                  state: state, remaining: remaining)
        }
        XCTAssertTrue(share(), "承認済みの会話で共有できない")
        XCTAssertFalse(share(incoming: true, state: .request), "受け取った承認前のリクエストで共有できる")
        XCTAssertFalse(share(state: .request), "承認前の会話で共有できる")
        XCTAssertFalse(share(state: .pending), "自分が始めた承認前の会話で共有できる")
        XCTAssertFalse(share(remaining: 2), "承認前の残りがあるのに共有できる")
        XCTAssertFalse(share(isNew: true), "まだ会話が無いのに共有できる")
        XCTAssertFalse(share(deleted: true), "退会した相手と共有できる")
        XCTAssertFalse(share(peer: false))
        XCTAssertFalse(share(state: nil), "読む前に共有できる")
    }

    /// 返信して承認になったら、手元の会話も承認済みにする（置き場所だけを替え、ほかはそのまま）
    func testAcceptedLocallyOpensTheInbox() {
        let request = DMConversation(id: "c", peerId: "p", name: "さき", state: .request, canSend: true, t: "t1",
                                     items: [DMMessage(id: "m1", from: "p", mine: false, text: "こんにちは", t: "t1")])
        let accepted = request.acceptedLocally
        XCTAssertEqual(accepted.state, .inbox)
        XCTAssertEqual(accepted.items, request.items)
        XCTAssertEqual(accepted.peerId, "p")
        XCTAssertEqual(accepted.t, "t1")
        XCTAssertTrue(DMAttach.canSharePlan(incomingRequest: false, hasPeer: true, isNew: false, deletedPeer: false,
                                            state: accepted.state, remaining: accepted.requestRemaining),
                      "承認になったあとも旅行プランの札が止まったまま")
    }

    /// 「視差効果を減らす」では、最後の通までの送りも動かさない
    func testScrollIsStillWhenMotionIsReduced() {
        XCTAssertNil(DMAttachMotion.scrollAnimation(reduceMotion: true), "動きを減らす設定で動かして送る")
        XCTAssertNotNil(DMAttachMotion.scrollAnimation(reduceMotion: false))
    }

    /// 共有は通ったのに知らせの1通が断られたら、共有できたことも言う。ほかは今までの言葉
    func testRefusalTextAfterPlanShared() {
        let refused = DMService.Refused(status: 400, message: "x", code: "requestUrl")
        XCTAssertEqual(DMAttach.refusalText(refused, planShared: true),
                       DMSpotShare.refusedBeforeAccept + "\u{2002}" + DMAttach.planSharedSuffix)
        // 断りの種類ごとの文が先（共有済みでも、一律の文にしない）
        for code in ["requestTripPlan", "tripPlanNotFound"] {
            let plan = DMService.Refused(status: code == "tripPlanNotFound" ? 404 : 400, message: "x", code: code)
            let text = DMAttach.refusalText(plan, planShared: true)
            XCTAssertTrue(text.hasPrefix(DMText.refusal(status: plan.status, code: code, fallback: "x")), "\(code) の文が出ていない")
            XCTAssertTrue(text.hasSuffix(DMAttach.planSharedSuffix), "共有済みと添えていない")
            XCTAssertEqual(DMAttach.refusalText(plan, planShared: false), DMText.refusal(status: plan.status, code: code, fallback: "x"))
        }
        XCTAssertEqual(DMAttach.refusalText(refused, planShared: false), DMSpotShare.refusedBeforeAccept)
    }

    /// 送った直後の札は、その写真の縮小版と題と撮影地。サーバーが入れていた「無題」は題にしない
    func testPhotoQuoteShowsThePickedPhoto() throws {
        let quote = DMAttach.photoQuote(try photo("p1", title: "千本鳥居の朝", location: "京都府京都市"), me: "me")
        XCTAssertEqual(quote.id, "p1")
        XCTAssertTrue(quote.isLive)
        XCTAssertEqual(quote.src, "https://example.test/p1-thumb.jpg")
        XCTAssertEqual(quote.title, "千本鳥居の朝")
        XCTAssertEqual(quote.location, "京都府京都市")
        XCTAssertEqual(quote.ownerId, "me")
        let untitled = DMAttach.photoQuote(try photo("p2", title: "無題"), me: "me")
        XCTAssertNil(untitled.title, "「無題」を題として出している")
        XCTAssertNil(untitled.location)
    }

    // MARK: 行きたい場所

    /// 送れるのは公開の観光スポットだけ。撮影地の鍵・下書き・索引に無い鍵は出さない。送る文は頁のリンク
    func testOnlyPublishedSpotsAreOffered() throws {
        let index = try AskSamples.ledger()
        let keys: Set<String> = [SavedSpotKey.official("kenrokuen"), SavedSpotKey.official("draft"),
                                 SavedSpotKey.official("not-in-index"), "kyoto"]
        let spots = DMAttach.spots(keys: keys, index: index, siteBase: site)
        XCTAssertEqual(spots.map(\.slug), ["kenrokuen"])
        XCTAssertEqual(spots.first?.name, "兼六園")
        XCTAssertEqual(spots.first?.pageURL.absoluteString, "https://journey-photo.com/spots/kenrokuen")
        // 送った文は会話で観光スポットの札になる（`DMSpotShare.slug`）
        let text = DMSpotShare.message(pageURL: try XCTUnwrap(spots.first?.pageURL))
        XCTAssertEqual(DMSpotShare.slug(in: text, siteBase: site), "kenrokuen")
    }

    // MARK: 旅行プラン

    /// 送れるのは自分が作ったプランだけ（人のプランの共有はサーバーが断る）
    func testOnlyOwnPlansAreOffered() {
        let mine = TripPlan(planId: "a", title: "秋の京都")
        let sharedByMe = TripPlan(planId: "b", title: "金沢", share: TripShare(ownerId: "me", memberIds: ["me", "x"], rev: 1))
        let joined = TripPlan(planId: "c", title: "人のプラン", share: TripShare(ownerId: "x", memberIds: ["x", "me"], rev: 1))
        XCTAssertEqual(DMAttach.plans([mine, sharedByMe, joined], me: "me").map(\.planId), ["a", "b"])
        XCTAssertEqual(DMAttach.plans([mine], me: nil), [], "ログインしていないのに出している")
    }

    /// プランを送った知らせの1通は題を言う（無題は「無題のプラン」）
    func testPlanMessageNamesThePlan() {
        XCTAssertTrue(DMAttach.planMessage(TripPlan(planId: "a", title: "秋の京都")).contains("秋の京都"))
        XCTAssertTrue(DMAttach.planMessage(TripPlan(planId: "a", title: "")).contains(DMAttach.planTitle(TripPlan(planId: "a", title: ""))))
        XCTAssertFalse(DMAttach.planTitle(TripPlan(planId: "a", title: "")).isEmpty)
    }

    // MARK: 送っている1通の控え

    /// 「＋」の写真は、送った直後から札で出し、送れなかったら同じ鍵・同じ写真で送り直せる。答えが来たら控えから外れる
    func testAttachedPhotoKeepsItsQuoteUntilSent() throws {
        var log = DMThreadLog()
        let quote = DMAttach.photoQuote(try photo("p1", title: "千本鳥居の朝"), me: "me")
        XCTAssertTrue(log.begin(text: "", clientId: "k-1", attached: true, photo: quote))
        XCTAssertEqual(log.outgoing.first?.photo, quote, "送った直後に写真の札が無い")
        XCTAssertTrue(log.outgoing.first?.attached == true)
        XCTAssertTrue(log.isSending)

        log.fail("k-1", reason: "送れませんでした")
        let again = log.retryItem("k-1")
        XCTAssertEqual(again?.photo?.id, "p1", "送り直しで写真を落としている")
        XCTAssertEqual(again?.clientId, "k-1", "送り直しで鍵が変わった")
        XCTAssertNil(log.retryItem("k-1"), "送っている最中にもう一度送れる")

        log.succeed("k-1", with: DMMessage(id: "k-1", from: "me", mine: true, text: "", t: "2026-12-11T00:00:00Z",
                                           photoId: "p1", photoOnly: true, photo: quote))
        XCTAssertTrue(log.outgoing.isEmpty)
        XCTAssertEqual(log.messages.map(\.photoId), ["p1"])
    }

    /// 打った文は「＋」の1通ではない（断られたら欄に戻す今までの動きのまま）
    func testTypedTextIsNotAttached() {
        var log = DMThreadLog()
        XCTAssertTrue(log.begin(text: "こんにちは", clientId: "k-2"))
        XCTAssertFalse(log.outgoing.first?.attached ?? true)
        XCTAssertNil(log.outgoing.first?.photo)
        log.fail("k-2", reason: "x")
        XCTAssertEqual(log.retry("k-2"), "こんにちは")
    }

    // MARK: トレイの読み込み（`DMAttachModel`）

    /// 初めて読めなければ「読み込めませんでした」。読めた分は、読み直しに失敗しても消さない（空や失敗と言い切らない）
    @MainActor
    func testTrayKeepsLoadedPhotosWhenReloadFails() async throws {
        let model = DMAttachModel()
        XCTAssertEqual(model.photos, .loading)
        await model.loadPhotos(me: "me") { nil }
        XCTAssertEqual(model.photos, .failed, "読めなかったのに失敗を出さない")
        let fetched = [try photo("p1"), try photo("draft", published: false), try photo("theirs", owner: "x")]
        await model.loadPhotos(me: "me") { fetched }
        XCTAssertEqual(model.photos.items?.map(\.id), ["p1"], "もう一度で読み直していない")
        await model.loadPhotos(me: "me") { XCTFail("読めているのに読み直している"); return nil }
        await model.loadPhotos(force: true, me: "me") { nil }
        XCTAssertEqual(model.photos.items?.map(\.id), ["p1"], "読み直しの失敗で、読めていた写真を消している")
    }

    /// 送れる写真が0件のあと投稿して戻った（会話の画面が残っている回）: もう一度開いたら出る。読めなければ今の0件のまま
    @MainActor
    func testEmptyPhotosAreReadAgainAfterPosting() async throws {
        let model = DMAttachModel()
        await model.loadPhotos(me: "me") { [] }
        XCTAssertEqual(model.photos, .loaded([]))
        await model.loadPhotos(me: "me") { nil }
        XCTAssertEqual(model.photos, .loaded([]), "読み直しの失敗で失敗の画面に替わる")
        let posted = [try photo("p1")]
        await model.loadPhotos(me: "me") { posted }
        XCTAssertEqual(model.photos.items?.map(\.id), ["p1"], "投稿して戻っても「まだ投稿がありません」のまま")
    }

    /// 行きたい場所も同じ（索引が読めなければ失敗、読めたら公開の観光スポットだけ）
    @MainActor
    func testTrayLoadsSpotsFromIndex() async throws {
        let model = DMAttachModel()
        let keys: Set<String> = [SavedSpotKey.official("kenrokuen")]
        await model.loadSpots(keys: keys, siteBase: site) { nil }
        XCTAssertEqual(model.spots, .failed)
        let index = try AskSamples.ledger()
        await model.loadSpots(force: true, keys: keys, siteBase: site) { index }
        XCTAssertEqual(model.spots.items?.map(\.slug), ["kenrokuen"])
        // 開いたまま「行きたい」に足した・外した: 読み直さずに作り直す
        model.rebuildSpots(keys: keys.union([SavedSpotKey.official("eikando")]), siteBase: site)
        XCTAssertEqual(Set(model.spots.items?.map(\.slug) ?? []), ["kenrokuen", "eikando"], "足した行きたい場所が出ない")
        model.rebuildSpots(keys: [], siteBase: site)
        XCTAssertEqual(model.spots.items?.map(\.slug), [], "外した行きたい場所が残る")
    }

    /// 空の画面から観光スポットを探しに行き、「行きたい」を押して戻った: 読み直さずに、足した所が並ぶ
    @MainActor
    func testReturningWithNewWishShowsItWithoutReloading() async throws {
        let model = DMAttachModel()
        let index = try AskSamples.ledger()
        await model.loadSpots(keys: [], siteBase: site) { index }
        XCTAssertEqual(model.spots, .loaded([]))
        await model.loadSpots(keys: [SavedSpotKey.official("kenrokuen")], siteBase: site) {
            XCTFail("読めているのに読み直している")
            return nil
        }
        XCTAssertEqual(model.spots.items?.map(\.slug), ["kenrokuen"], "戻っても「行きたい場所はまだありません」のまま")
    }

    /// 0件のときの「旅行プランを作る」は、作れば送れる会話だけ（承認前は作っても共有できない）
    func testMakePlanIsOfferedOnlyWhereItCanBeShared() {
        XCTAssertTrue(DMAttach.offersMakePlan(lock: DMAttach.planShareLock(canShare: true)))
        XCTAssertFalse(DMAttach.offersMakePlan(lock: DMAttach.planShareLock(canShare: false)))
    }

    /// 索引をまだ読めていないときは作り直さない（読み込み中・失敗を「0件」にしない）
    @MainActor
    func testRebuildBeforeLoadKeepsState() {
        let model = DMAttachModel()
        model.rebuildSpots(keys: [SavedSpotKey.official("kenrokuen")], siteBase: site)
        XCTAssertEqual(model.spots, .loading)
    }

    /// 旅行プランを作る板が閉じた: 保存したらそのプランを開き、保存せずに閉じたら読み直す（返事だけを失うことがある）
    @MainActor
    func testClosingPlanCreationReloadsUnlessSaved() {
        var opened: [String] = []
        var reloads = 0
        let exits = DMAttachExits(findingSpots: .constant(false), makingPlan: .constant(false), plans: TripPlansModel(),
                                  owner: "me", onMade: { opened.append($0) }, onClosedUnsaved: { reloads += 1 })
        exits.closed(made: "p1")
        XCTAssertEqual(opened, ["p1"])
        XCTAssertEqual(reloads, 0, "保存できたのに読み直す")
        exits.closed(made: nil)
        XCTAssertEqual(opened, ["p1"])
        XCTAssertEqual(reloads, 1, "保存せずに閉じても読み直さない")
    }

    /// 旅行プランの札: 読めた分があれば、読み直しの途中や失敗でも出す。まだ何も無いなら読み込み中か失敗
    func testPlanTabState() {
        let mine = [TripPlan(planId: "a", title: "秋の京都")]
        XCTAssertEqual(DMAttachModel.plans(status: .loading, plans: [], me: "me"), .loading)
        XCTAssertEqual(DMAttachModel.plans(status: .failed, plans: [], me: "me"), .failed)
        XCTAssertEqual(DMAttachModel.plans(status: .loaded, plans: [], me: "me"), .loaded([]), "読めた0件を空と言わない")
        XCTAssertEqual(DMAttachModel.plans(status: .failed, plans: mine, me: "me"), .loaded(mine))
        XCTAssertEqual(DMAttachModel.plans(status: .loading, plans: mine, me: "me"), .loaded(mine))
    }

    // MARK: トレイを開いたときの会話の送り

    /// 開き終えたときだけ、会話を最後の通まで送る合図を進める（閉じたとき・開いたままもう一度開いたときは進めない）。
    /// Mac run 2358・2372: 開くと同時に送ると、縮む前の高さで送るので最後の通がトレイに隠れた
    @MainActor
    func testSettledOpenSignalsScrollOnlyWhenOpened() {
        let model = DMAttachModel()
        model.setOpen(true, reduceMotion: false)
        XCTAssertTrue(model.isOpen)
        XCTAssertEqual(model.settledOpens, 1, "開き終えても最後の通まで送らない")
        model.setOpen(true, reduceMotion: false)
        XCTAssertEqual(model.settledOpens, 1, "開いたままなのにもう一度送る")
        model.setOpen(false, reduceMotion: true)
        XCTAssertFalse(model.isOpen)
        XCTAssertEqual(model.settledOpens, 1, "閉じたのに送る")
    }

    /// 「視差効果を減らす」で開いたら、すぐではなく次の描画のあとに合図を進める（同じ時に送ると縮む前の高さで送る）。
    /// 待つ間に閉じたら進めない
    @MainActor
    func testReducedMotionSignalsAfterNextFrame() async throws {
        let model = DMAttachModel()
        model.setOpen(true, reduceMotion: true)
        XCTAssertTrue(model.isOpen)
        XCTAssertEqual(model.settledOpens, 0, "描画を待たずに送っている")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.settledOpens, 1, "動きを減らす設定で開いたときに送らない")
        model.setOpen(false, reduceMotion: true)
        model.setOpen(true, reduceMotion: true)
        model.setOpen(false, reduceMotion: true)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(model.settledOpens, 1, "待つ間に閉じたのに送る")
    }
}
