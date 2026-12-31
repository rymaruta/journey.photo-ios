import XCTest
@testable import JourneyPhoto

/// 羅針盤の硬貨とカプセルの機械（札 #716）・かけらをやめる（札 #763）。2026-11-23 owner 採用の案の頁の時間、曲線、言葉と、
/// 画面のつなぎを見張る
final class TrunkCoinMachineTests: XCTestCase {

    private var root: URL {
        AppSources.repoRoot
    }

    // MARK: 回すときの手ざわり

    /// 🔴 引っかかり: 歯の間は 40% までしか進まず、越えると次の目盛りへ跳ぶ。はじめと終わりの歯が重い
    func testDetentDragsThenSnapsToTheNextTick() {
        for (raw, shown) in [(0.0, 0.0), (23.9, 12), (24.1, 30), (30, 30), (50.9, 42), (51.1, 60), (355.1, 342), (355.3, 360), (400, 360)] {
            XCTAssertEqual(TrunkCrank.detent(raw: raw), shown, accuracy: 0.1, "\(raw)°")
        }
        for raw in stride(from: 0.0, through: 360, by: 0.5) {
            let within = TrunkCrank.detent(raw: raw).truncatingRemainder(dividingBy: 30)
            XCTAssertTrue(within <= 12.0001 || within > 29.9999, "\(raw)° で歯の間に止まる: \(within)")
        }
    }

    /// 🔴 指で回すと、跳んだ回だけカチッ（目盛り 12 個）
    func testCrankClicksOnlyWhenItSnaps() {
        func at(_ degrees: Double) -> (dx: Double, dy: Double) { (10 * cos(degrees * .pi / 180), 10 * sin(degrees * .pi / 180)) }
        var c = TrunkCrank()
        c.begin(dx: 10, dy: 0)
        XCTAssertEqual(c.drag(dx: at(20).dx, dy: at(20).dy), 0, "跳ぶ前にカチッと鳴った")
        XCTAssertLessThan(c.angle, 12)
        XCTAssertEqual(c.drag(dx: at(25).dx, dy: at(25).dy), 1)
        XCTAssertEqual(c.angle, 30)
        XCTAssertEqual(c.litTicks, 1)
    }

    // MARK: 時間と曲線

    func testBezierMatchesCSS() {
        XCTAssertEqual(TrunkBezier.linear.value(0.3), 0.3, accuracy: 0.001)
        XCTAssertEqual(TrunkBezier.easeInOut.value(0.5), 0.5, accuracy: 0.001)
        XCTAssertGreaterThan(TrunkBezier.easeOut.value(0.3), 0.3)
        // 行き過ぎる曲線は途中で 1 を越える（ボタンで回す1歩・溜めの戻り）
        let over = (1...99).map { TrunkMotion.toothSnapCurve.value(Double($0) / 100) }.max() ?? 0
        XCTAssertGreaterThan(over, 1, "行き過ぎない")
        XCTAssertEqual(TrunkMotion.toothSnapCurve.value(1), 1)
    }

    /// 🔴 針は -38° から揺れて北（0°）で止まる（1.15 秒・案の頁のキーフレーム）
    func testNeedleWobblesAndStopsNorth() {
        XCTAssertEqual(TrunkMotion.needleAngle(elapsed: 0), -38, accuracy: 0.0001)
        XCTAssertEqual(TrunkMotion.needleAngle(elapsed: 0.2 * 1.15), 22, accuracy: 0.0001)
        XCTAssertEqual(TrunkMotion.needleAngle(elapsed: 0.4 * 1.15), -12, accuracy: 0.0001)
        XCTAssertEqual(TrunkMotion.needleAngle(elapsed: 1.15), 0, accuracy: 0.0001)
        XCTAssertEqual(TrunkMotion.needleAngle(elapsed: 9), 0, accuracy: 0.0001, "止まったあとも揺れる")
        // 縁の光は 24 本目まで順に点いて消える
        XCTAssertEqual(TrunkMotion.rimLightOpacity(arc: 0, elapsed: 0.95 * 0.18), 0.9, accuracy: 0.001)
        XCTAssertEqual(TrunkMotion.rimLightOpacity(arc: 23, elapsed: 0.5), 0, "まだの弧が点いた")
        XCTAssertEqual(TrunkMotion.rimLightOpacity(arc: 23, elapsed: TrunkMotion.pickUpSeconds), 0, accuracy: 0.001)
    }

    /// 🔴 押してから底に着くまで 1.9 秒を越えない。歯は 12、重さははじめが軽く、終わりがいちばん重い
    func testTurnIsNotLongerThanBefore() {
        let turn = TrunkMotion.toothSeconds.reduce(0, +)
        XCTAssertEqual(TrunkMotion.toothSeconds.count, 12)
        XCTAssertLessThan(TrunkMotion.coinSeconds + turn + TrunkMotion.windUpOutSeconds + TrunkMotion.windUpBackSeconds
                          + TrunkMotion.chuteSeconds + TrunkMotion.landsAt, 1.9)
        XCTAssertEqual(TrunkMotion.toothWeight(0), 0.35, accuracy: 0.001)
        XCTAssertEqual(TrunkMotion.toothWeight(11), 0.8, accuracy: 0.001)
    }

    /// 🔴 硬貨は正面を向いて飛び始め、着くときは口の幅（8）に入る細さ。そのまま口の中を底まで落ちて消える
    func testCoinTurnsSidewaysBeforeTheSlot() {
        let start = TrunkMotion.coinFly(elapsed: 0), end = TrunkMotion.coinFly(elapsed: TrunkMotion.coinFlySeconds)
        XCTAssertEqual(start.along, 0); XCTAssertEqual(start.width, 1)
        XCTAssertEqual(end.along, 1); XCTAssertEqual(end.side, 0, accuracy: 0.001)
        XCTAssertLessThan(end.width * 26, 8, "口より太いまま着く")
        XCTAssertNil(TrunkMotion.coinSink(elapsed: 0.2), "飛んでいる間に口の中にもある")
        XCTAssertEqual(try XCTUnwrap(TrunkMotion.coinSink(elapsed: TrunkMotion.coinFlySeconds)), 0, accuracy: 0.001)
        XCTAssertGreaterThan(try XCTUnwrap(TrunkMotion.coinSink(elapsed: 0.41)), 25)
        XCTAssertNil(TrunkMotion.coinSink(elapsed: TrunkMotion.coinSeconds))
    }

    /// 🔴 カプセルは口の上から出て 0.26 秒で底に着き、底より下へ行かず、止まった所で終わる
    func testCapsuleDropsLandsAndRests() {
        XCTAssertLessThan(TrunkMotion.drop(elapsed: 0).y, -60, "口の外から出ていない")
        XCTAssertLessThan(TrunkMotion.drop(elapsed: 0.2).y, -20)
        XCTAssertGreaterThan(TrunkMotion.drop(elapsed: TrunkMotion.landsAt).y, -3, "底に着く時刻がずれた")
        XCTAssertLessThan(TrunkMotion.drop(elapsed: TrunkMotion.landsAt + 0.1).y, -9, "弾まない")
        var last = TrunkMotion.drop(elapsed: 0)
        for t in stride(from: 0.01, through: 1.2, by: 0.01) {
            let now = TrunkMotion.drop(elapsed: t)
            XCTAssertLessThanOrEqual(now.y, 0.0001, "\(t) 秒で底を抜けた")
            XCTAssertLessThan(abs(now.x - last.x), 1.5, "\(t) 秒で横へ飛んだ")
            last = now
        }
        XCTAssertEqual(last.x, 0); XCTAssertEqual(last.y, 0); XCTAssertEqual(last.turn, TrunkMotion.restTurn)
        // ふた: 着くまで閉じていて、当たると揺れ、カプセルが止まるころには閉じている
        XCTAssertEqual(TrunkMotion.flap(sinceLanding: -0.1), 0)
        XCTAssertGreaterThan(TrunkMotion.flap(sinceLanding: 0.08), 5)
        XCTAssertEqual(TrunkMotion.flap(sinceLanding: TrunkMotion.dropSeconds - TrunkMotion.landsAt), 0, accuracy: 0.2)
        XCTAssertEqual(TrunkMotion.flapScale(degrees: 0), 1)
        XCTAssertEqual(TrunkMotion.flapScale(degrees: 90), 0.1)
    }

    /// 🔴 開ける: 割れる瞬間まで閉じたままで、部品は割れてから出る。始めは取り出し口、終わりは出そろった姿
    func testOpenPoseGoesFromTheMouthToTheHand() {
        let start = TrunkMotion.open(elapsed: 0)
        XCTAssertEqual([start.travel, start.grow, start.gap, start.open, start.rise, start.seam, start.glow], [0, 0, 0, 0, 0, 0, 0])
        let held = TrunkMotion.open(elapsed: TrunkMotion.popAt - 0.001)
        XCTAssertEqual(held.travel, 1); XCTAssertEqual(held.grow, 1)
        XCTAssertEqual(held.gap, 0, accuracy: 0.001); XCTAssertEqual(held.rise, 0); XCTAssertEqual(held.seam, 0, "割れる前に光が漏れた")
        XCTAssertLessThan(held.squash, -0.02, "割れる前に押されていない")
        XCTAssertEqual(TrunkMotion.open(elapsed: 0.62).seam, 1)
        let end = TrunkMotion.open(elapsed: TrunkMotion.openSeconds)
        XCTAssertEqual([end.gap, end.open, end.rise, end.seam, end.glow, end.squash, end.dip], [0, 1, 1, 0, 1, 0, 0])
        XCTAssertEqual(end.partScale, 1); XCTAssertEqual(end.partY, 0)
        XCTAssertEqual(end.top.x, 92, accuracy: 0.001); XCTAssertEqual(end.top.y, 290, accuracy: 0.001)
        XCTAssertEqual(end.bottom.x, 300, accuracy: 0.001); XCTAssertEqual(end.bottom.y, 258, accuracy: 0.001)
        XCTAssertEqual(TrunkMotion.attach(elapsed: 0).along, 0)
        XCTAssertEqual(TrunkMotion.attach(elapsed: 1).along, 1)
        XCTAssertEqual(TrunkMotion.attach(elapsed: 1).lift, 0, accuracy: 0.001)
        XCTAssertLessThan(TrunkMotion.attach(elapsed: TrunkMotion.attachSeconds / 2).lift, -30, "上へふくらまない")
    }

    // MARK: 中のカプセルの山

    private func assertInside(_ pile: TrunkCapsulePile, _ when: String, line: UInt = #line) {
        for (i, b) in pile.balls.enumerated() where !b.out {
            let reach = (b.back ? TrunkCapsulePile.reach.back : TrunkCapsulePile.reach.front) - TrunkCapsulePile.radius
            XCTAssertLessThanOrEqual(hypot(b.x - 130, b.y - 130), reach + 1, "\(when): \(i) が球の外", line: line)
            XCTAssertLessThanOrEqual(b.y, TrunkCapsulePile.floor - TrunkCapsulePile.radius + 0.01, "\(when): \(i) が底を抜けた", line: line)
        }
    }

    /// 🔴 開いたときは止まっていて（時計を回さない）、玉は球の中にあり、重なっていない
    func testPileStartsAtRest() {
        let pile = TrunkCapsulePile()
        XCTAssertFalse(pile.moving, "待っている間に時計が回る")
        XCTAssertEqual(pile.balls.filter(\.back).count, 14)
        XCTAssertEqual(pile.balls.filter { !$0.back }.count, 17)
        assertInside(pile, "はじめ")
        for a in pile.balls.indices {
            for b in pile.balls.indices where b > a && pile.balls[a].back == pile.balls[b].back {
                XCTAssertGreaterThan(hypot(pile.balls[a].x - pile.balls[b].x, pile.balls[a].y - pile.balls[b].y), 43, "\(a) と \(b) が重なる")
            }
        }
        var idle = pile
        idle.advance(1)
        XCTAssertEqual(idle.balls, pile.balls, "止まっているのに動いた")
    }

    /// 🔴 1周ぶん回しても玉は球の外へ出ず、1つ抜けると上が埋まり、3 秒までに必ず止まる。戻すと数が合う
    func testPileStirsLosesOneAndSettles() {
        var pile = TrunkCapsulePile()
        for tooth in 0..<12 {
            pile.stir(0.62 + 0.5 * TrunkMotion.toothWeight(tooth))
            for _ in 0..<4 { pile.advance(1.0 / 60); assertInside(pile, "歯 \(tooth)") }
        }
        let before = pile.balls
        pile.pullOut()
        XCTAssertEqual(pile.balls.filter(\.out).count, 1)
        XCTAssertFalse(pile.balls.contains { $0.out && $0.back }, "奥の玉が抜けた")
        var seconds = 0.0
        while pile.moving, seconds < 5 { pile.advance(1.0 / 60); seconds += 1.0 / 60; assertInside(pile, "抜けたあと") }
        XCTAssertLessThan(seconds, 3, "止まらない")
        XCTAssertGreaterThan(pile.balls.first(where: \.out)?.y ?? 0, 300, "抜けた玉が見えたまま")
        XCTAssertNotEqual(pile.balls.map { Int($0.y) }, before.map { Int($0.y) }, "上が崩れて埋まらない")
        pile.refill()
        pile.settle()
        XCTAssertFalse(pile.moving)
        XCTAssertFalse(pile.balls.contains(where: \.out), "抜けた玉が戻らない")
        assertInside(pile, "戻したあと")
    }

    /// 硬貨をもらう瞬間: 上から回りながら落ち、札の 14pt（40 の 0.35 倍）に収まる
    func testCoinFallEndsInTheChip() {
        XCTAssertEqual(TrunkMotion.coinFallY.value(0), -170)
        XCTAssertEqual(TrunkMotion.coinFallY.value(1), 0)
        XCTAssertEqual(TrunkMotion.coinFallOpacity.value(0), 0)
        XCTAssertEqual(TrunkMotion.coinFallSize * TrunkMotion.coinFallScale.value(1), 14, accuracy: 0.0001, "札の硬貨と大きさが合わない")
        XCTAssertEqual(TrunkMotion.coinFlip.value(0.2), 0.1, accuracy: 0.0001, "回っていない")
        XCTAssertEqual(TrunkMotion.coinFlip.value(1), 1)
        XCTAssertEqual(TrunkMotion.chipBump.value(0.45), 1.07, accuracy: 0.0001)
    }

    /// 開けた画面の衝撃の輪、きらめき、揺れは、決まった値で終わり、決まった範囲で動く
    func testOpenEffectsStayInRange() {
        XCTAssertEqual(TrunkMotion.shock(elapsed: 0).scale, 0.3, accuracy: 0.0001)
        XCTAssertEqual(TrunkMotion.shock(elapsed: 0.7).opacity, 0)
        XCTAssertEqual(TrunkMotion.shock(elapsed: -0.1).opacity, 0, "割れる前に輪が出た")
        XCTAssertEqual(TrunkMotion.twinkle(elapsed: 1, delay: 2).opacity, 0, "遅れの前に瞬いた")
        XCTAssertEqual(TrunkMotion.twinkle(elapsed: 1.3, delay: 0).opacity, 1, accuracy: 0.001)
        for t in stride(from: 0.0, through: 7.2, by: 0.1) {
            let y = TrunkMotion.bob(elapsed: t)
            XCTAssertLessThanOrEqual(y, 0.0001)
            XCTAssertGreaterThanOrEqual(y, -TrunkMotion.bobHeight - 0.0001)
        }
    }

    // MARK: かけらをやめる（札 #763）

    /// 🔴 投稿のお礼はラベルと硬貨だけ。応答に `fragment` があっても読まず、知らせも硬貨だけ
    @MainActor
    func testPostRewardIsCoinsOnly() async {
        let arrivals = TrunkArrivals()
        arrivals.deliver(TrunkDealt.read(Data(#"{"coin": 1, "fragment": 1}"#.utf8)), photoTitle: "")
        XCTAssertEqual(arrivals.consumeNotice(), .coins(1), "かけらの知らせが残っている")
        XCTAssertEqual(TrunkText.coinNotice(1), "硬貨を1枚もらいました。カプセルの機械で使えます")
        XCTAssertEqual(TrunkText.coinChip(1), "硬貨 +1")
    }

    // MARK: 言葉（案の頁の「言葉」の表）

    /// 🔴 実況の文を消し、結果と次にできることだけ
    func testMachineWording() {
        XCTAssertEqual(TrunkGachaText.spinTitle(coins: 3), "硬貨を入れて回す")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 3, phase: .idle), "ハンドルを指で回しても出ます")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 0, phase: .idle), "公開の投稿1件で、硬貨が1枚もらえます（1日3枚まで）")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 3, phase: .idle, offline: true), "電波が戻ると回せます。硬貨は減りません")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 3, phase: .turning), "途中で離すと戻ります。硬貨は減りません")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 3, phase: .waiting), "", "待つ間に実況の文が出る")
        XCTAssertEqual(TrunkGachaText.spinHint(coins: 3, phase: .out), "", "出たときに実況の文が出る")
        XCTAssertEqual(TrunkGachaText.turningTitle(.turning, auto: false), "ハンドルを右へ回す")
        XCTAssertEqual(TrunkGachaText.turningTitle(.turning, auto: true), "回しています", "自分で回っているのに、指への案内が出る")
        XCTAssertEqual(TrunkGachaText.turningTitle(.waiting, auto: true), "カプセルが出てきます")
        let kiku = TrunkPartCatalog.part("lock.2")!
        XCTAssertEqual(TrunkGachaText.openTitle(kiku), "真鍮の錠前「菊」が出ました")
        XCTAssertEqual(TrunkGachaText.freshNote, "どの型のトランクにも付けられます")
        XCTAssertEqual(TrunkGachaText.duplicateNote(refunded: true), "持っている部品でした。硬貨を1枚戻しました")
        XCTAssertEqual(TrunkGachaText.duplicateNote(refunded: false), "持っている部品でした", "古いサーバーで戻したと言った")
        XCTAssertEqual(TrunkGachaText.agingNote, "トランクと一緒に\n古びていきます")
        XCTAssertEqual(TrunkGachaText.keepTitle, "部品箱に入れる")
        XCTAssertEqual(TrunkGachaText.againTitle, "もう1回まわす")
        XCTAssertEqual(TrunkGachaText.equippedNotice(kiku), "「菊」をトランクに付けました")
        XCTAssertEqual(TrunkGachaText.arrivedWhileAway(TrunkGachaResult(part: kiku, duplicate: true, refunded: true, coins: 1)),
                       "「菊」は持っている部品でした。硬貨を1枚戻しました")
        XCTAssertEqual(TrunkGachaText.arrivedWhileAway(TrunkGachaResult(part: kiku, duplicate: true, coins: 0)),
                       "「菊」は持っている部品でした", "古いサーバーで戻したと言った")
        XCTAssertEqual(TrunkGachaText.failed, "回せませんでした。通信できる所で、もう一度お試しください。硬貨は減っていません。")
        XCTAssertEqual(TrunkGachaText.afterUnsure(coinsBefore: 3, coinsAfter: 3), TrunkGachaText.failed)
        XCTAssertEqual(TrunkText.coinNotice(1), "硬貨を1枚もらいました。カプセルの機械で使えます")
        XCTAssertEqual(TrunkText.coinAlsoNotice(1), "硬貨は1枚もらいました。")
        XCTAssertEqual(TrunkText.coinChip(1), "硬貨 +1", "札は変えない")
        for text in [TrunkGachaText.spinHint(coins: 3, phase: .idle), TrunkGachaText.turningTitle(.turning, auto: false)] {
            XCTAssertFalse(text.contains("まわ"), "「回す」をひらがなで書いた: \(text)")
        }
    }

    /// 🔴 開けた画面の下のボタン: 新しい部品は「トランクに付ける」、持っている部品は硬貨があれば「もう1回まわす」、
    /// 無ければ何も出さない。閉じるは左上の「閉じる」1つだけ（下に「閉じる」を重ねない・2026-11-30 札 #766 の1）
    func testOpenScreenActions() throws {
        XCTAssertEqual(TrunkGachaText.openActions(duplicate: false, coins: 0), .equip)
        XCTAssertEqual(TrunkGachaText.openActions(duplicate: false, coins: 3), .equip)
        XCTAssertEqual(TrunkGachaText.openActions(duplicate: true, coins: 2), .again)
        XCTAssertEqual(TrunkGachaText.openActions(duplicate: true, coins: 0), .closeOnly)
        let root = AppSources.root
        let view = try String(contentsOf: root.appendingPathComponent("Features/Trunk/TrunkGachaView.swift"), encoding: .utf8)
        guard let start = view.range(of: "struct TrunkGachaOpenView: View {"),
              let end = view.range(of: "/// 開けた画面の光の放射", range: start.upperBound..<view.endIndex) else {
            return XCTFail("開けた画面が見つからない")
        }
        let open = String(view[start.upperBound..<end.lowerBound])
        XCTAssertEqual(open.components(separatedBy: "SheetCloseButton(").count - 1, 1, "左上の「閉じる」が1つでない")
        XCTAssertFalse(open.contains("Labels.Common.close"), "下にも「閉じる」の字のボタンがある")
        XCTAssertFalse(open.contains("closeTitle"), "下にも「閉じる」の字のボタンがある")
    }

    // MARK: 確かめ役の指摘（2026-11-23）

    /// 🔴 開けた画面の時計: 一度きりの動き（割れる、輪）が終わったら 30 コマ毎秒に落とし、画面に出ていない間は止める
    func testOpenClockSettlesAndStops() {
        let settle = TrunkOpenClock.settleAt
        XCTAssertGreaterThanOrEqual(settle, TrunkOpenClock.partAt + TrunkMotion.shockSeconds, "輪が広がり切る前に落とす")
        XCTAssertGreaterThanOrEqual(settle, TrunkMotion.openDelay + TrunkMotion.splitSeconds)
        XCTAssertLessThan(settle, 3, "一度きりの動きが長すぎる（毎コマの時計が止まらない）")
        // 落としたあとは一度きりの動きが動かない
        XCTAssertEqual(TrunkMotion.shock(elapsed: settle - TrunkOpenClock.partAt).opacity, 0)
        XCTAssertNil(TrunkOpenClock.frameInterval(settled: false))
        XCTAssertEqual(TrunkOpenClock.frameInterval(settled: true), 1.0 / 30)
        XCTAssertTrue(TrunkOpenClock.paused(started: false, visible: true), "動きを減らす設定で時計が回る")
        XCTAssertTrue(TrunkOpenClock.paused(started: true, visible: false), "画面に出ていないのに時計が回る")
        XCTAssertFalse(TrunkOpenClock.paused(started: true, visible: true))
    }

    /// 🔴 回し始めたら入れた1枚を引き、返事が来るまでそのまま。途中で離せば戻る
    func testInsertedCoinStaysGoneWhileTurning() {
        for (phase, shown) in [(TrunkGachaPhase.idle, 6), (.turning, 5), (.waiting, 5)] {
            XCTAssertEqual(TrunkGachaFlow.shownCoins(stored: 6, phase: phase), shown)
        }
        XCTAssertEqual(TrunkGachaFlow.shownCoins(stored: 0, phase: .turning), 0)
    }

    /// 🔴 機械の大きさ: 見本の比（390×844 で 0.889、667 の高さで 0.73）。幅 320 と 375、大きな字でも、行とボタンに重ならない
    func testMachineFitsTheRoomLeft() {
        XCTAssertEqual(TrunkGachaFlow.scale(width: 390, height: 670, row: 22, bottom: 102), 0.889, accuracy: 0.002)
        XCTAssertEqual(TrunkGachaFlow.scale(width: 375, height: 554, row: 22, bottom: 102), 0.733, accuracy: 0.002)
        XCTAssertEqual(TrunkGachaFlow.scale(width: 320, height: 900, row: 22, bottom: 102), 280.0 / 300, accuracy: 0.001, "幅からはみ出す")
        for (width, height) in [(320.0, 455.0), (375, 554), (390, 670)] {
            for (row, bottom) in [(22.0, 102.0), (22, 142), (44, 150)] {
                let k = TrunkGachaFlow.scale(width: width, height: height, row: row, bottom: bottom)
                XCTAssertLessThanOrEqual(6 + 540 * k + row + bottom, height, "\(width)×\(height) で重なる")
            }
        }
    }

    /// 🔴 回せるのは、硬貨があって、つながっていて、送っていなくて、まだそろっていないときだけ
    func testOfflineAndZeroCoinControls() {
        XCTAssertTrue(TrunkGachaFlow.canTurn(coins: 3, offline: false))
        XCTAssertFalse(TrunkGachaFlow.canTurn(coins: 3, offline: true), "圏外で回せる")
        XCTAssertFalse(TrunkGachaFlow.canTurn(coins: 0, offline: false))
        XCTAssertFalse(TrunkGachaFlow.canTurn(coins: 3, offline: false, busy: true), "送っている間に回せる")
        XCTAssertFalse(TrunkGachaFlow.canTurn(coins: 5, offline: false, complete: true), "全部そろったのに回せる")
        // 開けた画面を閉じたあと: 「もう1回まわす」なら続けて回す（圏外・0枚・押していないなら回さない）
        XCTAssertTrue(TrunkGachaFlow.afterOpenClosed(again: true, coins: 2, offline: false))
        XCTAssertFalse(TrunkGachaFlow.afterOpenClosed(again: false, coins: 2, offline: false), "閉じただけで回った")
        XCTAssertFalse(TrunkGachaFlow.afterOpenClosed(again: true, coins: 2, offline: true), "圏外なのに続けて回った")
        XCTAssertFalse(TrunkGachaFlow.afterOpenClosed(again: true, coins: 0, offline: false))
        XCTAssertFalse(TrunkGachaFlow.afterOpenClosed(again: true, coins: 2, offline: false, complete: true))
        // 押しただけ（動きが少ない）は、ボタンと同じ道（硬貨が入れ口へ飛ぶ）
        var tapped = TrunkCrank()
        tapped.begin(dx: 10, dy: 0)
        XCTAssertEqual(TrunkGachaFlow.release(tapped), .autoTurn)
    }
}
