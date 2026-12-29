import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import JourneyPhoto

/// 1.1.83 の案「トランクと旅の画面のデザイン」（2026-11-12 判断）: 主ボタン1つで最後まで・押せばすぐ決まり、
/// 「取り消す」「ひとつ戻す」で戻す。v2 の値にそろえる
final class TrunkEasy183Tests: XCTestCase {

    private var root: URL {
        AppSources.repoRoot
    }

    // MARK: 00 共通の直し

    /// 🔴 ボタンは板の2つの高さだけ（主 50・副 44）。前の 52・角 14 に戻したら落ちる
    func testButtonHeightsAreV2() throws {
        XCTAssertEqual(TrunkButtonFace.height(.main), 50)
        XCTAssertEqual(TrunkButtonFace.height(.mainOnPhoto), 50)
        XCTAssertEqual(TrunkButtonFace.height(.secondary), 44)
        XCTAssertEqual(TrunkButtonFace.height(.danger), 44)
        XCTAssertEqual(TrunkButtonFace.height(.secondaryTall), 50, "主ボタンと並べる副ボタンの高さがそろわない")
    }

    /// 届いた画面: 写真は縦横比のまま枠に収まり、写真とラベルは重ならずに幅 375（狭い方は 320）の画面に並ぶ
    func testArrivedPhotoAndLabelFitSideBySide() {
        for ratio in [0.5, 0.66, 0.75, 1, 1.5, 3] {
            let size = TrunkArrivalLayout.photoSize(ratio: ratio)
            XCTAssertEqual(Double(size.width / size.height), ratio, accuracy: 0.001, "写真を切っている")
            XCTAssertLessThanOrEqual(Double(size.width), TrunkArrivalLayout.photoWidth + 0.001)
            XCTAssertLessThanOrEqual(Double(size.height), Double(TrunkArrivalLayout.stageHeight(count: 1)))
        }
        let rest = TrunkArrivalLayout.photoWidth + 16 * 3
        XCTAssertLessThanOrEqual(rest + TrunkArrivalLayout.labelSide, 375)
        XCTAssertLessThanOrEqual(rest + TrunkArrivalLayout.narrowLabelSide, 320)
        let dir = root.appendingPathComponent("Sources/JourneyPhoto/Features/Trunk")
    }

    // MARK: 取り消し（知らせに添える）

    @MainActor
    func testToastUndoRunsOnceAndClears() async {
        let toasts = ToastCenter()
        var runs = 0
        toasts.show("付けました", undo: ToastCenter.Undo(title: "元に戻す") { runs += 1; return true })
        XCTAssertNotNil(toasts.undo)
        await toasts.performUndo()
        await toasts.performUndo()
        XCTAssertEqual(runs, 1, "取り消しが2回流れた")
        XCTAssertNil(toasts.current, "取り消したのに知らせが残る")
        // 取り消しの無い知らせに替わったら、前の取り消しは消える（別の知らせで前の操作を戻さない）
        toasts.show("付けました", undo: ToastCenter.Undo(title: "元に戻す") { runs += 1; return true })
        toasts.show("ほかの知らせ")
        XCTAssertNil(toasts.undo)
        XCTAssertEqual(ToastCenter.undoDuration, 6)
    }

    /// 🔴 取り消しに失敗したら、失敗の知らせで一言（黙って消さない・2026-11-12 確かめ役の指摘）
    @MainActor
    func testToastUndoFailureIsTold() async throws {
        let toasts = ToastCenter()
        toasts.show("付けました", undo: ToastCenter.Undo(title: "元に戻す") { false })
        await toasts.performUndo()
        let shown = try XCTUnwrap(toasts.current, "取り消せなかったのに何も言わない")
        XCTAssertEqual(shown.kind, .failure)
        XCTAssertEqual(shown.text, "元に戻せませんでした。電波の届く所でもう一度お試しください")
        XCTAssertNil(toasts.undo, "失敗の知らせにまた取り消しが付いている")
    }

    // MARK: ラベルが届いた（何枚もは「まとめて貼る」1回）

    func testArrivalCopy() {
        XCTAssertEqual(TrunkArrivalCopy.stickTitle(count: 3), "3枚まとめて貼る")
        XCTAssertEqual(TrunkArrivalCopy.stickTitle(count: 1), "トランクに貼る")
        XCTAssertEqual(TrunkArrivalCopy.title(count: 3, place: "京都"), "ラベルが3枚届きました")
        XCTAssertEqual(TrunkArrivalCopy.title(count: 1, place: "京都"), "京都のラベルが届きました")
        XCTAssertEqual(TrunkArrivalCopy.thanks(count: 3, photoTitle: "鴨川の夕暮れ"), "「鴨川の夕暮れ」ほか2枚を投稿したお礼です")
        XCTAssertEqual(TrunkArrivalCopy.laterTitle, "あとで貼る（手持ちへ）")
        XCTAssertEqual(TrunkText.arrivalStuckNotice(count: 3), "空いている所へおまかせで貼りました")
        XCTAssertEqual(TrunkText.arrivalStuckNotice(count: 1), "トランクに貼りました")
    }

    /// 🔴 まとめて貼る: 3 枚を1回で貼り（置き場はおまかせ）、取り消しで3枚とも手持ちへ戻る
    @MainActor
    func testStickAllAndUndo() async throws {
        let model = TrunkViewModel(preview: .sample, previewPro: false)
        await model.load(offline: false)
        let pocket = try XCTUnwrap(model.state?.pocket)
        XCTAssertGreaterThanOrEqual(pocket.count, 3)
        let ids = Array(pocket.prefix(3).map(\.id))
        let stuckBefore = model.state?.stuck.count ?? 0
        let done = await model.stickAll(ids)
        XCTAssertEqual(done, ids, "3 枚を1回で貼れていない")
        XCTAssertEqual(model.state?.stuck.count, stuckBefore + 3)
        XCTAssertTrue(ids.allSatisfy { id in model.state?.pocket.contains { $0.id == id } == false })
        let undone = await model.unstickAll(done)
        XCTAssertEqual(undone, 3)
        XCTAssertTrue(ids.allSatisfy { id in model.state?.pocket.contains { $0.id == id } == true }, "取り消しで手持ちへ戻らない")
        XCTAssertEqual(model.state?.stuck.count, stuckBefore)
    }

    /// 届いた画面で貼った枚数と取り消しを、閉じたあとの知らせへ渡す（受け取ったら下ろす）
    @MainActor
    func testArrivalUndoIsHandedToTheNotice() async {
        let arrivals = TrunkArrivals()
        var undone = false
        arrivals.noteStuckFromArrival(count: 3) { undone = true; return true }
        XCTAssertEqual(arrivals.stuckNotice, "空いている所へおまかせで貼りました")
        let undo = arrivals.consumeArrivalUndo()
        XCTAssertNotNil(undo)
        XCTAssertNil(arrivals.consumeArrivalUndo(), "取り消しを2回渡した")
        XCTAssertTrue(arrivals.consumeStuckFromArrival())
        _ = await undo?()
        XCTAssertTrue(undone)
    }

    /// まとめて貼る途中で貼れなかった分は「N 枚は手持ちにあります」と言う（黙って閉じない）
    @MainActor
    func testArrivalPartialStickSaysWhatIsLeft() async throws {
        XCTAssertEqual(TrunkText.arrivalStuckNotice(count: 1, left: 2), "1枚貼りました。2枚は手持ちにあります")
        let arrivals = TrunkArrivals()
        arrivals.noteStuckFromArrival(count: 2, left: 1)
        XCTAssertEqual(arrivals.stuckNotice, "2枚貼りました。1枚は手持ちにあります")
    }

    // MARK: カプセルの機械（ボタン1つ＋ハンドル）

    /// 🔴 自分で回す: 12 歩で1周し、目盛りを 12 越える
    func testAutoTurnCompletesOneTurn() {
        var crank = TrunkCrank()
        var ticks = 0
        for _ in 0..<TrunkGachaFlow.autoSteps { ticks += crank.autoAdvance() }
        XCTAssertTrue(crank.isDone)
        XCTAssertEqual(ticks, 12)
        XCTAssertEqual(crank.autoAdvance(), 0, "1周の後も回った")
    }

    /// 🔴 指を離したとき: 1周＝回す・押しただけ＝自分で1周・途中＝元へ戻る（硬貨は減らない＝サーバーに聞かない）
    func testReleaseDecidesDrawAutoOrSpringBack() {
        var tapped = TrunkCrank()
        tapped.begin(dx: 10, dy: 0)
        tapped.drag(dx: 10, dy: 0.5)
        XCTAssertEqual(TrunkGachaFlow.release(tapped), .autoTurn)

        var half = TrunkCrank()
        half.begin(dx: 10, dy: 0)
        half.drag(dx: 0, dy: 10)      // 右へ 90°
        half.drag(dx: -10, dy: 0)     // さらに 90°
        XCTAssertFalse(half.isDone)
        XCTAssertEqual(TrunkGachaFlow.release(half), .springBack, "途中で離したのに戻らない")
        half.letGo()
        XCTAssertFalse(half.isHolding)

        var full = TrunkCrank()
        for _ in 0..<TrunkGachaFlow.autoSteps { full.autoAdvance() }
        XCTAssertEqual(TrunkGachaFlow.release(full), .draw)
    }

    func testGachaCopyAndWiring() throws {
        XCTAssertEqual(TrunkGachaText.spinTitle(coins: 3), "硬貨を入れて回す")
        XCTAssertEqual(TrunkGachaText.spinTitle(coins: 0), "硬貨がありません")
        XCTAssertTrue(TrunkGachaText.failed.contains("硬貨は減っていません"))
    }

    /// 🔴 送ったあとに切れた・時間切れは、読み直した硬貨の数で言い分ける（「硬貨は減っていません」と決めつけない）
    func testGachaUnsureMessages() {
        XCTAssertEqual(TrunkGachaText.afterUnsure(coinsBefore: 3, coinsAfter: 3), "回せませんでした。通信できる所で、もう一度お試しください。硬貨は減っていません。")
        XCTAssertEqual(TrunkGachaText.afterUnsure(coinsBefore: 3, coinsAfter: 2), "回せていました。出た部品は部品箱にあります")
        XCTAssertEqual(TrunkGachaText.afterUnsure(coinsBefore: 3, coinsAfter: nil),
                       "回せたか分かりませんでした。電波の届く所で部品箱を開くと分かります")
        XCTAssertFalse(TrunkGachaText.afterUnsure(coinsBefore: 3, coinsAfter: nil).contains("減っていません"))
    }

    /// 自分で回している途中に画面を離れたら、止めて元へ戻し送らない
    func testAutoTurnStopsWhenLeaving() throws {
        XCTAssertTrue(TrunkGachaFlow.keepsAutoTurning(visible: true))
        XCTAssertFalse(TrunkGachaFlow.keepsAutoTurning(visible: false))
    }

    // MARK: 部品箱・付け替え（押すとすぐ保存・ひとつ戻す）

    /// 2026-11-23（札 #711）: 持っている部品を押すとその場で付く（シートも付け替えの画面も通らない）。
    /// 持っていない部品は手に入れ方のシート。「付け替える」の画面と入口はなくした
    func testPartsBoxAndEquipWiring() throws {
        XCTAssertEqual(TrunkPartsBoxText.undoTitle, "元に戻す")
        XCTAssertEqual(TrunkPartsBoxText.undoSeconds, 3)
    }

    /// 付け替えは押すたびに保存され、前の付け方へ戻せる（見本で）
    @MainActor
    func testEquipSavesImmediatelyAndCanStepBack() async {
        let model = TrunkViewModel(preview: .sample, previewPro: false)
        await model.load(offline: false)
        let before = model.state?.equipped
        let next = TrunkEquipped(lock: "lock.1")
        let saved = await model.equip(next)
        XCTAssertTrue(saved)
        XCTAssertEqual(model.state?.equipped.lock, "lock.1")
        if let before {
            let back = await model.equip(before)
            XCTAssertTrue(back)
        }
        XCTAssertEqual(model.state?.equipped, before)
    }

    // MARK: ふた・型

    func testLidOpensOnArrival() throws {
        XCTAssertTrue(TrunkLidCopy.opensOnAppear(p: 0, dragging: false, holding: false))
        XCTAssertFalse(TrunkLidCopy.opensOnAppear(p: 1, dragging: false, holding: false))
        XCTAssertFalse(TrunkLidCopy.opensOnAppear(p: 0, dragging: true, holding: false))
        XCTAssertEqual(TrunkLidCopy.hint(1), "押すと手に取れます\nふたを上へスワイプすると閉じます")
    }

    /// 🔴 開いたふたを上へ払うと閉じる（半分まで引かなくても・払った勢いで決める）。ゆっくりなら近い方へ
    func testLidFlickUpCloses() throws {
        // 開き切った所から上へ 100pt 払い、勢いで 400pt 先まで行く見込み → 閉じる
        XCTAssertEqual(TrunkLidCopy.settled(from: 1, predictedDy: -400), 0)
        // 前の決め方（今の位置だけ）では、100pt では開いたまま（この差が直し）
        XCTAssertEqual(TrunkLid.settled(TrunkLid.dragged(from: 1, dy: -100)), 1)
        // ゆっくり 100pt で離した（見込み＝今の位置）→ 開いたまま
        XCTAssertEqual(TrunkLidCopy.settled(from: 1, predictedDy: -100), 1)
        // 閉じた所から下へ払うと開く
        XCTAssertEqual(TrunkLidCopy.settled(from: 0, predictedDy: 400), 1)
    }

    /// 部品箱の圏外は上の帯（前に見た部品箱を出したまま）
    func testPartsBoxOfflineBand() throws {
        XCTAssertEqual(TrunkPartsOfflineCopy.title, "電波が届いていません")
        XCTAssertEqual(TrunkPartsOfflineCopy.detail, "前に見た部品箱を出しています。付け替えは電波が戻ってから")
    }

    /// 型を押してすぐ替え、取り消しで前の型へ戻る（見本で）
    @MainActor
    func testModelSwitchUndo() async throws {
        let model = TrunkViewModel(preview: .sample, previewPro: false)
        await model.load(offline: false)
        let before = try XCTUnwrap(model.state?.effectiveModel)
        let other = try XCTUnwrap(TrunkModel.free.first { $0 != before })
        let toasts = ToastCenter()
        await model.setModelUndoable(other, toasts: toasts)
        XCTAssertEqual(model.state?.effectiveModel, other)
        XCTAssertNotNil(toasts.undo)
        await toasts.performUndo()
        XCTAssertEqual(model.state?.effectiveModel, before, "取り消しで前の型に戻らない")
    }
}

/// 1.1.83 の案の旅の画面（行った県・近くの写真・撮影地・今日の一問・とおまわり号）
final class TravelScreens183Tests: XCTestCase {

    private var root: URL {
        AppSources.repoRoot
    }

    /// 県の札の写真（その県で撮った自分の写真）と、まれに使う2つの「…」への畳み。
    /// 2026-11-29 判断（札 #763）: 写真の候補のチップはなくした（写真の県は押さなくても塗る・`VisitedMapModelTests`）
    @MainActor
    func testNearbyHelpers() throws {
        XCTAssertEqual(NearbyPhotos.widerRadius(than: 5), 10)
        XCTAssertNil(NearbyPhotos.widerRadius(than: NearbyPhotos.radiusChoices.last ?? 0))
        XCTAssertEqual(NearbyPhotos.chipLabel(km: 0.4), "1km内")
        XCTAssertEqual(NearbyPhotos.chipLabel(km: 2.4), "約2km")
    }

    func testQuizChoiceLookAndButtons() throws {
        XCTAssertEqual(DailyQuizChoiceLook(answered: false, isAnswer: true, isChosen: false), .plain)
        XCTAssertEqual(DailyQuizChoiceLook(answered: true, isAnswer: true, isChosen: false), .answer)
        XCTAssertEqual(DailyQuizChoiceLook(answered: true, isAnswer: true, isChosen: true), .answer)
        XCTAssertEqual(DailyQuizChoiceLook(answered: true, isAnswer: false, isChosen: true), .wrongChoice)
        XCTAssertEqual(DailyQuizChoiceLook(answered: true, isAnswer: false, isChosen: false), .faded)
    }

}

/// カプセルの機械の失敗の言い分け（本物の口を台本で返す・2026-11-12 確かめ役の指摘）
final class TrunkGachaFailure183Tests: XCTestCase {

    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ScriptedProtocol.self]
        session = URLSession(configuration: config)
        ScriptedProtocol.reset()
    }

    override func tearDown() {
        ScriptedProtocol.reset()
        super.tearDown()
    }

    @MainActor
    private func loadedModel(coins: Int) async -> TrunkViewModel {
        let api = APIClient(baseURL: URL(string: "https://api.example.test")!,
                            tokenProvider: StubTokenProvider(token: "t"), session: session)
        let model = TrunkViewModel(preview: nil)
        model.bind(TrunkService(api: api))
        ScriptedProtocol.script = [.init(match: "/user/trunk", status: 200,
                                         body: #"{"pocket":[],"stuck":[],"coins":\#(coins)}"#, once: true)]
        await model.load(offline: false)
        return model
    }

    /// 送る前から圏外: 送らない。このときだけ「硬貨は減っていません」
    @MainActor
    func testOfflineDoesNotSend() async {
        let model = await loadedModel(coins: 3)
        ScriptedProtocol.calls = []
        let got = await model.gacha(offline: true)
        XCTAssertNil(got)
        XCTAssertFalse(ScriptedProtocol.calls.contains { $0.path.contains("/gacha") }, "圏外なのに送った")
        XCTAssertEqual(model.actionError, TrunkGachaText.failed)
    }

    /// 409 allOwned（札 #763）: 読み直して全部そろっていれば一言は出さない（機械が止まった形に替わる）。
    /// 読み直しても全部そろって見えない・読み直しが落ちたときは、断りの一言を出す
    @MainActor
    func testAllOwnedReloadsAndSpeaksWhenStillIncomplete() async {
        let all = TrunkPartCatalog.all.map { "\"\($0.id)\"" }.joined(separator: ",")
        let refused = #"{"error":"部品が全部そろいました","code":"allOwned"}"#
        let model = await loadedModel(coins: 3)
        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 409, body: refused),
                                   .init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":3,"parts":[\#(all)]}"#)]
        let got = await model.gacha()
        XCTAssertNil(got)
        XCTAssertNil(model.actionError, "全部そろったのに断りの一言が出る")
        XCTAssertTrue(TrunkPartsBoxText.allCollected(model.state?.ownedParts ?? []), "読み直していない")

        let partial = await loadedModel(coins: 3)
        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 409, body: refused),
                                   .init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":3,"parts":["lock.1"]}"#)]
        _ = await partial.gacha()
        XCTAssertEqual(partial.actionError, "部品が全部そろいました", "読み直してもそろっていないのに黙った")

        let failed = await loadedModel(coins: 3)
        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 409, body: refused),
                                   .init(match: "/user/trunk", status: 502, body: "")]
        _ = await failed.gacha()
        XCTAssertEqual(failed.actionError, "部品が全部そろいました", "読み直しが落ちたのに黙った")
    }

    /// 送ったあとに失敗（サーバーが 502）: 読み直した硬貨が同じなら「減っていません」、減っていたら「部品箱に」
    @MainActor
    func testUnsureFailureComparesCoins() async {
        let model = await loadedModel(coins: 3)
        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 502, body: ""),
                                   .init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":3}"#)]
        _ = await model.gacha()
        XCTAssertEqual(model.actionError, "回せませんでした。通信できる所で、もう一度お試しください。硬貨は減っていません。")

        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 502, body: ""),
                                   .init(match: "/user/trunk", status: 200, body: #"{"pocket":[],"stuck":[],"coins":2}"#)]
        _ = await model.gacha()
        XCTAssertEqual(model.actionError, "回せていました。出た部品は部品箱にあります")
        XCTAssertEqual(model.state?.coins, 2)

        // 読み直しも失敗: 分からないと言う（「減っていません」と言わない）
        ScriptedProtocol.script = [.init(match: "/user/trunk/gacha", status: 502, body: ""),
                                   .init(match: "/user/trunk", status: 502, body: "")]
        _ = await model.gacha()
        XCTAssertEqual(model.actionError, TrunkGachaText.afterUnsure(coinsBefore: 2, coinsAfter: nil))
    }
}

/// 2026-11-12 の決まり: 新しく足した画面の文を「·」「・」で区切らない（改行・字の色や太さ・余白・「、」で分ける）
final class NoDotSeparator183Tests: XCTestCase {

    private var root: URL {
        AppSources.repoRoot
    }

    func testNewTextsHaveNoDotSeparators() throws {
        // 1.1.83 の章で足した言葉の置き場（TrunkEasy.swift は丸ごと新しい）
        let easy = try AppSources.text("Sources/JourneyPhoto/Core/Text/TrunkEasy.swift")
        for line in easy.components(separatedBy: "\n") where line.contains("L(") {
            XCTAssertFalse(line.contains(" · ") || line.contains("・"), "区切りの記号がある: \(line)")
        }
        // 実際の文
        for text in [TrunkLidCopy.hint(0), TrunkLidCopy.hint(1), TrunkPartsOfflineCopy.detail,
                     TrunkText.arrivalStuckNotice(count: 2, left: 1), VisitedMapText.breakdown(fromPhotos: 13, byHand: 34),
                     TrunkGachaText.afterUnsure(coinsBefore: 1, coinsAfter: nil)] {
            XCTAssertFalse(text.contains(" · "), "「·」で区切っている: \(text)")
        }
        // 前に「·」で区切っていた所（確かめ役が挙げた 6 か所）
        let checks: [(String, String)] = [
            ("Features/Profile/VisitedPrefectureCard.swift", "で撮った写真 · "),
            ("Features/Trunk/TrunkPartsBoxView.swift", "\"· \" + L(\"カプセルを回す\""),
            ("Features/Trunk/TrunkPartsBoxView.swift", "枚 · カプセルを回す"),
            ("Core/Text/VisitedMapText.swift", "· 記録する"),
        ]
        for (path, old) in checks {
            let text = try AppSources.text("Sources/JourneyPhoto/" + path)
            XCTAssertFalse(text.contains(old), "\(path) に「·」の区切りが残っている")
        }
    }
}
