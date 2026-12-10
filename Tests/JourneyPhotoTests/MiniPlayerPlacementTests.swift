import XCTest
@testable import JourneyPhoto

/// 全体の再生器を指で動かす決まり（`MiniPlayerPlacement`・2026-10-28 owner「再生中の音楽自由に動かせるといいね」）。
/// 端への寄せ・範囲に収める計算・払って消す判定
@MainActor  // 画面とメインアクタの物を試す（2026-11-25 Swift 6）
final class MiniPlayerPlacementTests: XCTestCase {

    /// iPhone 15 の安全領域の内側に近い枠
    private let container = CGSize(width: 390, height: 763)
    private var bar: CGSize { CGSize(width: MiniPlayerPlacement.barWidth(container: container), height: 60) }

    private func center(_ spot: MiniPlayerPlacement.Spot) -> CGPoint {
        MiniPlayerPlacement.center(of: spot, container: container, barSize: bar)
    }

    private func settle(_ translation: CGSize, predicted: CGSize? = nil,
                        from spot: MiniPlayerPlacement.Spot = .initial) -> MiniPlayerPlacement.Outcome {
        MiniPlayerPlacement.settle(from: spot, translation: translation, predicted: predicted ?? translation,
                                   container: container, barSize: bar)
    }

    /// 全幅にしない（全幅だと左右へ寄せられない）。狭い枠では端の間を残して縮める
    func testBarIsNarrowerThanScreen() async {
        XCTAssertEqual(MiniPlayerPlacement.barWidth(container: container), 280)
        XCTAssertLessThan(MiniPlayerPlacement.barWidth(container: container), container.width - 24)
        XCTAssertEqual(MiniPlayerPlacement.barWidth(container: CGSize(width: 300, height: 600)), 276)
        XCTAssertEqual(MiniPlayerPlacement.barWidth(container: CGSize(width: 10, height: 600)), 0)
    }

    /// 初めは右下・タブバーのすぐ上（前の全幅のバーと同じ高さ）
    func testInitialSpotIsBottomTrailing() async {
        let point = center(.initial)
        XCTAssertEqual(point.x, 390 - 12 - 140)
        XCTAssertEqual(point.y + 30, container.height - MiniPlayerPlacement.bottomReserved, "下端がタブバーの上")
    }

    /// 離したら、左右の近い端へ寄せる。縦は離した所
    func testSnapsToNearestEdgeKeepingHeight() async {
        // 左へ少し（中央を越えない）→ 右のまま
        guard case .place(let stay) = settle(CGSize(width: -40, height: -200)) else { return XCTFail("消えた") }
        XCTAssertEqual(stay.side, .trailing)
        XCTAssertEqual(center(stay).y, center(.initial).y - 200, accuracy: 0.001, "縦は離した所")
        // 中央を越えて左へ → 左の端
        guard case .place(let left) = settle(CGSize(width: -120, height: -200)) else { return XCTFail("消えた") }
        XCTAssertEqual(left.side, .leading)
        XCTAssertEqual(center(left).x, 12 + 140, "左の端から 12pt")
        XCTAssertEqual(center(left).y, center(.initial).y - 200, accuracy: 0.001)
    }

    /// 速く払ったら、離した所が中央の手前でも払った向きの端へ
    func testFlingDecidesSide() async {
        guard case .place(let spot) = settle(CGSize(width: -30, height: -100),
                                             predicted: CGSize(width: -400, height: -120)) else {
            return XCTFail("消えた")
        }
        XCTAssertEqual(spot.side, .leading)
        XCTAssertEqual(center(spot).y, center(.initial).y - 100, accuracy: 0.001, "縦は勢いではなく離した所")
    }

    /// 上の見出し・下のタブバーに重ならない範囲に収める
    func testClampsInsideHeaderAndTabBar() async {
        guard case .place(let top) = settle(CGSize(width: 0, height: -2000)) else { return XCTFail("消えた") }
        XCTAssertEqual(top.height, 1)
        XCTAssertEqual(center(top).y - 30, MiniPlayerPlacement.topReserved, accuracy: 0.001, "上端が見出しの下")
        // 下へゆっくり引いた（払っていない）だけでは消さず、タブバーの上に収める
        guard case .place(let bottom) = settle(CGSize(width: 0, height: 900),
                                               from: .init(side: .trailing, height: 0.5)) else {
            return XCTFail("ゆっくり引いただけで消えた")
        }
        XCTAssertEqual(bottom.height, 0)
        XCTAssertEqual(center(bottom).y + 30, container.height - MiniPlayerPlacement.bottomReserved, accuracy: 0.001)
        // 範囲の外の割合も中に収める
        XCTAssertEqual(center(.init(side: .leading, height: 5)).y, center(top).y)
        XCTAssertEqual(center(.init(side: .leading, height: -5)).y, center(.initial).y)
    }

    /// 狭すぎる枠ではいちばん下に揃える（範囲が逆さにならない）
    func testTinyContainerDoesNotInvertRange() async {
        let tiny = CGSize(width: 320, height: 120)
        let range = MiniPlayerPlacement.verticalRange(container: tiny, barHeight: 60)
        XCTAssertLessThanOrEqual(range.lowerBound, range.upperBound)
        XCTAssertEqual(MiniPlayerPlacement.height(forCenterY: 0, container: tiny, barHeight: 60), 0)
    }

    /// 下へ素早く払って外へ出したら消す。ゆっくり・横向き・少しだけでは消さない
    func testFlingDownDismisses() async {
        // 離した所が範囲の下端より再生器半分（30）以上外・勢い 200
        XCTAssertEqual(settle(CGSize(width: 0, height: 70), predicted: CGSize(width: 0, height: 270)), .dismiss)
        // 勢いが下限（160）に届かない
        XCTAssertNotEqual(settle(CGSize(width: 0, height: 70), predicted: CGSize(width: 0, height: 200)), .dismiss)
        // 勢いが足りない（行き着く先が離した所と同じ）
        XCTAssertNotEqual(settle(CGSize(width: 0, height: 200), predicted: CGSize(width: 0, height: 210)), .dismiss)
        // 横へ払った（下へも動いたが横が主）
        XCTAssertNotEqual(settle(CGSize(width: -60, height: 30), predicted: CGSize(width: -500, height: 200)), .dismiss)
        // 上の方から払ったが、行き着く先が範囲の下より外に出ない
        let high = MiniPlayerPlacement.Spot(side: .trailing, height: 1)
        XCTAssertNotEqual(settle(CGSize(width: 0, height: 20), predicted: CGSize(width: 0, height: 200), from: high), .dismiss)
        // 上へ払っても消さない
        XCTAssertNotEqual(settle(CGSize(width: 0, height: -40), predicted: CGSize(width: 0, height: -400)), .dismiss)
    }

    /// 🔴 **範囲の中で離したら、勢いがあっても止めない**（確かめ役の指摘: 下へ引き下ろしただけで止まった）
    func testReleaseInsideRangeNeverDismisses() async {
        // 範囲の下端（再生器の下端がタブバーの上）から少しだけ下で離し、強く払った
        XCTAssertNotEqual(settle(CGSize(width: 0, height: 20), predicted: CGSize(width: 0, height: 900)), .dismiss)
        // 上の方から下端の手前まで勢いよく引き下ろした
        let middle = MiniPlayerPlacement.Spot(side: .trailing, height: 0.6)
        let pull = center(.initial).y - center(middle).y
        guard case .place(let spot) = settle(CGSize(width: 0, height: pull),
                                             predicted: CGSize(width: 0, height: pull + 800), from: middle) else {
            return XCTFail("引き下ろしただけで止まった")
        }
        XCTAssertEqual(spot.height, 0, accuracy: 0.0001, "いちばん下に収まる")
    }

    /// 読み上げの「左の端へ」「右の端へ」は高さを変えない
    func testAccessibilitySideMoves() async {
        let spot = MiniPlayerPlacement.Spot(side: .trailing, height: 0.5)
        XCTAssertEqual(MiniPlayerPlacement.moved(spot, to: .leading), .init(side: .leading, height: 0.5))
        XCTAssertEqual(MiniPlayerPlacement.moved(spot, to: .trailing), spot)
    }

    /// いちばん上でも、上の見出しとその下の1段（探すの入力欄など）にかぶらない
    func testTopLeavesHeaderAndFirstRow() async {
        // 探すの入力欄の下端は安全領域の上から 154pt（run 736 の実測）
        XCTAssertGreaterThanOrEqual(MiniPlayerPlacement.topReserved, 154, "探すの入力欄にかぶる")
    }

    /// 読み上げの「上へ移す／下へ移す」は範囲の中で動く
    func testAccessibilityMoves() async {
        var spot = MiniPlayerPlacement.Spot.initial
        spot = MiniPlayerPlacement.moved(spot, up: false)
        XCTAssertEqual(spot.height, 0, "いちばん下より下へは行かない")
        for _ in 0..<3 { spot = MiniPlayerPlacement.moved(spot, up: true) }
        XCTAssertEqual(spot.height, 1, accuracy: 0.0001, "3回でいちばん上")
        spot = MiniPlayerPlacement.moved(spot, up: true)
        XCTAssertEqual(spot.height, 1, accuracy: 0.0001)
        XCTAssertEqual(spot.side, .trailing, "左右は変えない")
    }

    /// 置き場所は再生の間覚える（同じ1つの入れ物）
    func testPlacementIsShared() async {
        let store = MiniPlayerPlacementStore.shared
        let before = store.spot
        defer { store.spot = before }
        store.spot = .init(side: .leading, height: 0.4)
        XCTAssertEqual(MiniPlayerPlacementStore.shared.spot, .init(side: .leading, height: 0.4))
    }

    // MARK: - 動きの手ざわり（2026-12-10 owner 1.4.7「移動させたとき滑らかになってなかった」「動きが不自然」）

    /// 🔴 払って消すときは、元の場所へ戻さず、払った向きのまま画面の外まで送る（前は元の場所へ飛んでから消えた）
    func testDismissSendsBarOffScreenAlongTheFling() async {
        // いちばん下の置き場所から、少し右下へ引いて範囲の外で離し、右下へ強く払った
        let translation = CGSize(width: 20, height: 70)
        let predicted = CGSize(width: 80, height: 470)
        XCTAssertEqual(settle(translation, predicted: predicted), .dismiss, "前提: この払い方は消す")
        let target = MiniPlayerPlacement.dismissTranslation(from: .initial, translation: translation, predicted: predicted,
                                                            container: container, barSize: bar)
        XCTAssertNotEqual(target, .zero, "元の場所へ戻してから消している")
        // 再生器の上端が枠の下端より外（ホームの線の帯も越える）
        let top = center(.initial).y + target.height - bar.height / 2
        XCTAssertEqual(top, container.height + MiniPlayerPlacement.offscreenSlack, accuracy: 0.001, "画面の外まで出し切っていない")
        XCTAssertGreaterThan(MiniPlayerPlacement.offscreenSlack, 34, "下のホームの線の帯の中で止まる")
        // 払った向きのまま（離した所から進む向きが、勢いの向きと同じ）
        let moved = CGSize(width: target.width - translation.width, height: target.height - translation.height)
        let fling = CGSize(width: predicted.width - translation.width, height: predicted.height - translation.height)
        XCTAssertEqual(moved.width * fling.height - moved.height * fling.width, 0, accuracy: 0.001, "払った向きから曲がる")
        XCTAssertGreaterThan(moved.height, 0, "下へ進んでいない")
        XCTAssertGreaterThan(moved.width, 0, "右へ払ったのに右へ進まない")
        // 下へ進まない勢い（消す決まりでは来ない）でも、真下へ外まで送る
        let straight = MiniPlayerPlacement.dismissTranslation(from: .initial, translation: translation, predicted: translation,
                                                              container: container, barSize: bar)
        XCTAssertEqual(straight.width, translation.width, accuracy: 0.001)
        XCTAssertEqual(center(.initial).y + straight.height - bar.height / 2,
                       container.height + MiniPlayerPlacement.offscreenSlack, accuracy: 0.001)
    }

    /// 🔴 離した速さを、寄せるばねの初速に引き継ぐ（前は初速 0 で、一度止まってから動き出して見えた）
    func testReleaseVelocityCarriesIntoSpring() async {
        // 左へ 200pt 寄せる所を、左へ 600pt/秒で払った → 距離の 3 倍／秒
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: CGSize(width: -600, height: 0),
                                                          travel: CGSize(width: -200, height: 0)), 3, accuracy: 0.0001)
        // 向きの合う分だけ（縦の速さは横へ寄せる動きに入れない）
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: CGSize(width: -600, height: 900),
                                                          travel: CGSize(width: -200, height: 0)), 3, accuracy: 0.0001)
        // 逆向きに払っていたら 0（戻ってくる揺れを出さない）
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: CGSize(width: 600, height: 0),
                                                          travel: CGSize(width: -200, height: 0)), 0)
        // 止めてから離したら 0
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: .zero, travel: CGSize(width: -200, height: 0)), 0)
        // ほとんど動かない所へ寄せるときは 0（割合が跳ね上がる）
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: CGSize(width: 900, height: 0),
                                                          travel: CGSize(width: 0.5, height: 0)), 0)
        // 短い距離を速く払っても上限で止める（行き過ぎない）
        XCTAssertEqual(MiniPlayerPlacement.springVelocity(fingerVelocity: CGSize(width: 3000, height: 0),
                                                          travel: CGSize(width: 20, height: 0)),
                       MiniPlayerPlacement.maxSpringVelocity)
    }

    /// 🔴 払って外へ送り終えたら、払った時の曲がまだ鳴っているときだけ止める。送っている間に曲が終わって
    /// 次の曲が始まっていたら、次の曲は止めない。曲が替わったら送っていた途中の量を捨てる（確かめ役の指摘・2026-12-10）
    func testDismissStopsOnlyTheFlungSong() async throws {
        let song = Photo.Song(title: "海", artist: "歌手", artwork: nil, previewUrl: "https://example.com/a.m4a", trackUrl: nil)
        let next = Photo.Song(title: "山", artist: "歌手", artwork: nil, previewUrl: "https://example.com/b.m4a", trackUrl: nil)
        XCTAssertTrue(MiniPlayerBar.stopsAfterDismiss(flung: song, playingNow: song), "払った曲が止まらない")
        XCTAssertFalse(MiniPlayerBar.stopsAfterDismiss(flung: song, playingNow: next), "送っている間に始まった次の曲を止めた")
        XCTAssertFalse(MiniPlayerBar.stopsAfterDismiss(flung: song, playingNow: nil), "もう止まっている")
        XCTAssertFalse(MiniPlayerBar.stopsAfterDismiss(flung: nil, playingNow: next))
        let host = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerDragHost.swift")
        XCTAssertTrue(host.contains("if MiniPlayerBar.stopsAfterDismiss(flung: flung, playingNow: player.playingSong) {"),
                      "送り終えたときに、払った曲かを見ずに止めている")
        XCTAssertTrue(host.contains("if dismissing, next.song != face.song { cancelDismiss() }"),
                      "曲が替わっても、送っていた途中の量が残る（次の曲のバーが画面の外に残る）")
    }

    /// 掴んだ・離したときの縮みと影は短い動きで（パッと切り替えない）。寄せるばねは前（弾み 0.2・0.35 秒）と同じ手ざわりで
    /// 初速を持つ。「動きを減らす」ならどちらも動き無し
    func testLiftAndSettleAnimations() async throws {
        XCTAssertNil(MiniPlayerBar.liftAnimation(reduceMotion: true))
        XCTAssertNotNil(MiniPlayerBar.liftAnimation(reduceMotion: false), "縮みと影がパッと切り替わる")
        XCTAssertTrue((0.1...0.25).contains(MiniPlayerBar.liftDuration), "持ち上げの動きが長すぎる・短すぎる")
        XCTAssertTrue((0.3...0.5).contains(MiniPlayerBar.settleDuration), "寄せるばねが前の手ざわりと違う")
        XCTAssertEqual(MiniPlayerBar.settleDamping, 0.8, accuracy: 0.001, "弾みが前（0.2）と違う")
        // つなぎ（UIKit の部分は Linux で動かせないので、使っていることだけを見る）
        let bar = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerBar.swift")
        XCTAssertTrue(bar.contains(".animation(MiniPlayerBar.liftAnimation(reduceMotion: reduceMotion), value: lifted)"),
                      "影に動きが付いていない")
        XCTAssertTrue(bar.contains(".transition(.opacity)"), "引いている間の影がパッと出る")
        let host = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerDragHost.swift")
        XCTAssertTrue(host.contains("UIView.animate(withDuration: MiniPlayerBar.liftDuration"), "縮みに動きが付いていない")
        XCTAssertTrue(host.contains("usingSpringWithDamping: CGFloat(MiniPlayerBar.settleDamping),\n                       initialSpringVelocity: CGFloat(velocity)"),
                      "離した速さを引き継いでいない")
        XCTAssertTrue(host.contains("self.carrier.transform = CGAffineTransform(translationX: target.width, y: target.height)"),
                      "払ったら外へ送らずに消している")
        XCTAssertTrue(host.contains("guard !face.reduceMotion else {\n            carrier.transform = .identity"),
                      "動きを減らすでも寄せるばねが動く")
    }

    // MARK: - 引いている間（2026-12-10 owner 1.4.8「まだ滑らかに移動ができてない」・2回目）

    private func pull(_ translations: [CGSize], carried: CGSize = .zero) -> (MiniPlayerDrag, [MiniPlayerDrag.Step]) {
        var drag = MiniPlayerDrag()
        drag.begin(carried: carried)
        let steps = translations.map { drag.change(translation: $0) }
        return (drag, steps)
    }

    /// 🔴 引いている間に SwiftUI へ知らせるのは、持ち上げた1回だけ。あとの指の知らせは描く層の位置だけ（`Step.move`）。
    /// 1.4.8 までは指の知らせのたびに `@State` を書き、再生器の `body` を毎フレーム組み直していた
    func testDragNotifiesSwiftUIOnlyOnceWhileFollowingTheFinger() async {
        // 120 回（120Hz で1秒）の指の知らせ。始まりの距離に届くまでは何もしない
        let path = (1...120).map { CGSize(width: -Double($0) * 2, height: -Double($0)) }
        let (drag, steps) = pull(path)
        XCTAssertEqual(drag.fingerUpdates, 120)
        XCTAssertEqual(steps.filter { if case .lift = $0 { return true } else { return false } }.count, 1,
                       "持ち上げを2回以上知らせている（引いている間に SwiftUI を組み直す）")
        XCTAssertEqual(steps.filter { $0 == .wait }.count, 5, "始まりの距離 12pt に届く前に動いた（または届いても動かない）")
        XCTAssertEqual(steps.filter { if case .move = $0 { return true } else { return false } }.count, 114)
        // 指に付いて動く（遅れも先回りも無い）
        XCTAssertEqual(steps.last, .move(CGSize(width: -240, height: -120)))
        XCTAssertEqual(drag.offset, CGSize(width: -240, height: -120))
        XCTAssertTrue(drag.engaged)
    }

    /// 始まりの距離は 10〜12pt（スクロールの指で誤って動きにくく・停止ボタンのタップは引きにならない）。長押しは要らない
    func testDragStartsAfterStartDistanceWithoutLongPress() async {
        XCTAssertTrue((10...12).contains(MiniPlayerPlacement.dragStartDistance), "始まりの距離が 10〜12pt でない")
        let (_, tap) = pull([CGSize(width: 3, height: 4), CGSize(width: 6, height: 8)])
        XCTAssertEqual(tap, [.wait, .wait], "停止ボタンのタップほどの動きで引きになる")
        let (_, pulling) = pull([CGSize(width: 0, height: -12)])
        XCTAssertEqual(pulling, [.lift(CGSize(width: 0, height: -12))], "12pt 引いても動き始めない")
    }

    /// 寄っている最中に掴み直したら、見えている所から続ける（元の所へ飛ばない）
    func testDragContinuesFromInFlightPosition() async {
        let (drag, steps) = pull([CGSize(width: 5, height: 0), CGSize(width: 20, height: 0)],
                                 carried: CGSize(width: -80, height: 10))
        XCTAssertEqual(steps, [.wait, .lift(CGSize(width: -60, height: 10))])
        XCTAssertEqual(drag.offset, CGSize(width: -60, height: 10))
    }

    /// 離したら、見えている所から寄せる。`from` は寄せる先から見たずれで、初速は向きの合う指の速さ
    func testReleaseSettlesFromShownPosition() async {
        let (drag, _) = pull([CGSize(width: -50, height: -200)])
        let velocity = CGSize(width: -300, height: 0)
        let release = drag.release(spot: .initial, velocity: velocity, container: container, barSize: bar)
        let expected = settle(CGSize(width: -50, height: -200),
                              predicted: CGSize(width: -50 - 300 * PhotoDetailPull.projectionSeconds, height: -200))
        guard case .place(let spot) = expected, case .place(let placed, let from, let speed) = release else {
            return XCTFail("寄せない: \(release)")
        }
        XCTAssertEqual(placed, spot, "行き先の決まりが `MiniPlayerPlacement.settle` と違う")
        XCTAssertEqual(placed.side, .leading)
        let start = center(.initial), landing = center(placed)
        XCTAssertEqual(from.width, start.x - 50 - landing.x, accuracy: 0.001, "離した所から寄せていない（飛ぶ）")
        XCTAssertEqual(from.height, start.y - 200 - landing.y, accuracy: 0.001, "離した所から寄せていない（飛ぶ）")
        XCTAssertEqual(speed, MiniPlayerPlacement.springVelocity(fingerVelocity: velocity,
                                                                 travel: CGSize(width: -from.width, height: -from.height)),
                       accuracy: 0.0001, "離した速さを引き継いでいない")
        XCTAssertGreaterThan(speed, 0)
    }

    /// 始まらなかった（叩いただけ）・取り消された（電話が来た等）ときは、今の置き場所へ戻す（消さない・端を替えない）
    func testReleaseWithoutDragOrCancelledStaysPut() async {
        let (tap, _) = pull([CGSize(width: 4, height: 0)])
        XCTAssertEqual(tap.release(spot: .initial, velocity: CGSize(width: 0, height: 4000), container: container, barSize: bar),
                       .place(.initial, from: .zero, velocity: 0))
        let (pulled, _) = pull([CGSize(width: -200, height: 120)])
        XCTAssertEqual(pulled.release(spot: .initial, velocity: CGSize(width: 0, height: 4000), container: container,
                                      barSize: bar, cancelled: true),
                       .place(.initial, from: CGSize(width: -200, height: 120), velocity: 0), "取り消しで消した・端を替えた")
    }

    /// 下へ範囲の外まで引いて速く払ったら、払った向きのまま外へ送る（`MiniPlayerPlacement.dismissTranslation`）
    func testReleaseFlingDownDismisses() async {
        let (pulled, _) = pull([CGSize(width: 10, height: 70)])
        let velocity = CGSize(width: 100, height: 2000)
        let release = pulled.release(spot: .initial, velocity: velocity, container: container, barSize: bar)
        let seconds = PhotoDetailPull.projectionSeconds
        let predicted = CGSize(width: 10 + 100 * seconds, height: 70 + 2000 * seconds)
        let target = MiniPlayerPlacement.dismissTranslation(from: .initial, translation: CGSize(width: 10, height: 70),
                                                            predicted: predicted, container: container, barSize: bar)
        guard case .dismiss(let to, let speed) = release else { return XCTFail("払っても消えない: \(release)") }
        XCTAssertEqual(to, target)
        XCTAssertGreaterThan(speed, 0, "払った勢いを引き継いでいない")
        // 範囲の中で離したら、勢いがあっても消さない（引き下ろしただけで止まらない）
        let (inside, _) = pull([CGSize(width: 0, height: 20)])
        guard case .place = inside.release(spot: .initial, velocity: velocity, container: container, barSize: bar) else {
            return XCTFail("範囲の中で離したのに消えた")
        }
    }

    /// 🔴 置き場所を書いて SwiftUI が器を新しい所へ動かしたとき、見えている所を変えない（1こまも元の所や新しい所へ飛ばない）
    func testHandoffKeepsTheBarWhereItIsShown() async {
        let oldBase = CGPoint(x: 238, y: 677), newBase = CGPoint(x: 152, y: 400)
        let shown = CGSize(width: -90, height: -260)
        let from = MiniPlayerDrag.handoff(shown: shown, oldBase: oldBase, newBase: newBase)
        XCTAssertEqual(newBase.x + from.width, oldBase.x + shown.width, accuracy: 0.001)
        XCTAssertEqual(newBase.y + from.height, oldBase.y + shown.height, accuracy: 0.001)
        // 読み上げの「上へ移す」（指で動かしていない）: 元の所から寄せる
        XCTAssertEqual(MiniPlayerDrag.handoff(shown: .zero, oldBase: oldBase, newBase: newBase),
                       CGSize(width: 86, height: 277))
    }

    /// 器が中身を入れ替えるのは、入力（曲・どこから・持ち上げ中か・動きを減らす・文字の大きさ）が変わったときだけ
    func testFloatingFaceChangesOnlyWithItsInputs() async {
        let song = Photo.Song(title: "海", artist: "歌手", artwork: nil, previewUrl: "https://example.com/a.m4a", trackUrl: nil)
        let face = MiniPlayerFloatingFace(song: song, origin: .app, lifted: false, reduceMotion: false, typeSize: .large)
        XCTAssertEqual(face, MiniPlayerFloatingFace(song: song, origin: .app, lifted: false, reduceMotion: false,
                                                    typeSize: .large), "同じ入力で中身を入れ替える")
        var lifted = face
        lifted.lifted = true
        XCTAssertNotEqual(face, lifted)
    }

    /// 🔴 引いている間の道（指の知らせ → 描く層の位置）は SwiftUI の値を書かない。
    /// 戻すと（`DragGesture` で `@State` を毎フレーム書く形）この試験が落ちる
    func testDragPathDoesNotTouchSwiftUIState() async throws {
        let bar = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerBar.swift")
        XCTAssertFalse(bar.contains("DragGesture("), "SwiftUI の引きで毎フレーム組み直している")
        XCTAssertFalse(bar.contains("@GestureState"), "SwiftUI の引きで毎フレーム組み直している")
        XCTAssertFalse(bar.contains("dragOffset"), "引いている量を SwiftUI の値に置いている")
        XCTAssertFalse(bar.contains("withAnimation("), "SwiftUI の置き場所の動きと器の寄せが二重になる")
        let host = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerDragHost.swift")
        let follow = try XCTUnwrap(host.range(of: "private func follow(")?.lowerBound)
        let finish = try XCTUnwrap(host.range(of: "private func finish(")?.lowerBound)
        let path = String(host[follow..<finish])
        XCTAssertTrue(path.contains("carrier.transform = CGAffineTransform(translationX: offset.width, y: offset.height)"),
                      "指に付いて動く所で描く層を動かしていない")
        for written in ["MiniPlayerPlacementStore", "host.rootView", "setNeedsLayout", "MusicPreviewPlayer"] {
            XCTAssertFalse(path.contains(written), "指の知らせのたびに \(written) を触る（SwiftUI を組み直す）")
        }
        XCTAssertTrue(host.contains("MiniPlayerPan(target: self, action: #selector(panned(_:)))"))
        XCTAssertTrue(host.contains("final class MiniPlayerPan: UIPanGestureRecognizer"))
    }

    /// 🔴 指の受け口（パン）は 12pt 動くまで始めない。手前で始めると、停止ボタン・Apple Music のリンクを少しずれて押したとき
    /// 押しが取り消される（確かめ役の指摘・UIKit のパンはおよそ 10pt で始まる）
    func testPanWaitsForStartDistanceSoButtonsStillWork() async {
        let start = CGPoint(x: 200, y: 700)
        XCTAssertFalse(MiniPlayerDrag.startsPan(from: start, to: CGPoint(x: 206, y: 708)), "10pt ずれた押しで引きになる")
        XCTAssertFalse(MiniPlayerDrag.startsPan(from: start, to: CGPoint(x: 211.9, y: 700)))
        XCTAssertTrue(MiniPlayerDrag.startsPan(from: start, to: CGPoint(x: 200, y: 688)), "12pt 引いても始まらない")
        XCTAssertTrue(MiniPlayerDrag.startsPan(from: start, to: CGPoint(x: 140, y: 600)))
    }

    /// 見えているずれは、動きが付いている間だけ画面の途中の値を読む（動いていない層の途中の値は古いことがある）
    func testVisibleOffsetReadsPresentationOnlyWhileAnimating() async {
        let model = CGSize(width: -40, height: 0), presented = CGSize(width: -90, height: 12)
        XCTAssertEqual(MiniPlayerDrag.visibleOffset(model: model, presented: presented, animating: true), presented)
        XCTAssertEqual(MiniPlayerDrag.visibleOffset(model: model, presented: presented, animating: false), model,
                       "動いていないのに古い途中の値を読む（掴んだ所が飛ぶ）")
        XCTAssertEqual(MiniPlayerDrag.visibleOffset(model: model, presented: nil, animating: true), model)
    }

    /// 寄っている最中は、見えているバーの所で掴める（層の値は行き先なので、そこでは掴めなかった）
    func testMovingBarCanBeGrabbedWhereItIsShown() async {
        let shown = CGRect(x: 20, y: 500, width: 280, height: 60)
        XCTAssertTrue(MiniPlayerDrag.touchesMovingBar(CGPoint(x: 60, y: 530), presentedFrame: shown, animating: true),
                      "寄っている最中に見えているバーを掴めない")
        XCTAssertFalse(MiniPlayerDrag.touchesMovingBar(CGPoint(x: 60, y: 600), presentedFrame: shown, animating: true))
        XCTAssertFalse(MiniPlayerDrag.touchesMovingBar(CGPoint(x: 60, y: 530), presentedFrame: shown, animating: false),
                       "止まっているのに途中の枠で当たりを広げる")
    }

    /// UI テストの事実取りは、頼まれたときだけ数える（Release・ふだんの試験では数えない）
    func testDragProbeCountsOnlyWhenAsked() async {
        XCTAssertFalse(MiniPlayerDragProbe.isOn, "頼んでいないのに数えている")
        MiniPlayerDragProbe.reset()
        MiniPlayerDragProbe.note(.bar)
        MiniPlayerDragProbe.note(.face)
        MiniPlayerDragProbe.note(.content)
        XCTAssertEqual(MiniPlayerDragProbe.summary(fingerUpdates: 7), "finger=7 bar=0 face=0 content=0")
        XCTAssertEqual(MiniPlayerDragProbe.identifier, "mini.player.probe")
    }

    // MARK: - 見た目の決まり

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        // 注記（`//`）の中は数えない
        return text.components(separatedBy: "\n")
            .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line }
            .joined(separator: "\n")
    }

    /// 地は後ろの写真が見える薄い黒（2026-10-28 owner「透明をやめちゃったの？好きだったのに」→
    /// 2026-10-29 owner「背景透過させて、後ろの画像とかが見えるようにしたい」#402: ぼかし入りのガラスは実機で黒い板に見えた）。
    /// ぼかし無し・黒 20〜35%・白 10〜15% の縁・曲名と歌手名と停止ボタンに黒 60% 前後の縁の影と後光・
    /// 置いている間は外の影なし（スクロール中に軽く）・曲選びの中は不透明の面のまま。
    /// 停止は 44pt・読み上げに移動の代わりの操作・**長押しせずに引けば動く**（owner 実機で動かせなかった）
    func testBarIsGlassAndAccessible() async throws {
        let bar = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerBar.swift")
        XCTAssertTrue(bar.contains("shape.fill(Color.black.opacity(MiniPlayerBar.glassTint))"), "全体のバーの地が薄い黒でない")
        XCTAssertTrue(bar.contains("shape.strokeBorder(Color.white.opacity(MiniPlayerBar.glassBorder), lineWidth: 1)"),
                      "全体のバーに髪の毛線の縁が無い")
        XCTAssertFalse(bar.contains("jpGlass("), "ぼかし入りのガラスに戻っている（実機で黒い板に見えた）")
        XCTAssertFalse(bar.contains("Material"), "ぼかしを使っている（後ろの写真の形が見えない）")
        XCTAssertTrue((0.2...0.35).contains(MiniPlayerBar.glassTint), "黒の重ねが 20〜35% でない（濃いと写真が見えない・薄いと白い写真で字が沈む）")
        XCTAssertTrue((0.10...0.15).contains(MiniPlayerBar.glassBorder), "縁が白 10〜15% でない")
        XCTAssertTrue((0.55...0.7).contains(MiniPlayerBar.textShadowOpacity), "字の縁の影が黒 60% 前後でない（明るい写真で読めない）")
        XCTAssertTrue((2...3).contains(MiniPlayerBar.textShadowRadius), "字の縁の影の半径が 2〜3 でない")
        // 白い写真・模様の上の白い字の上でも読めるよう、字の後ろだけを沈める後光（run 759 の見本の絵で1枚では足りなかった）
        XCTAssertTrue((0.5...0.8).contains(MiniPlayerBar.textGlowOpacity), "字の後光が無い・薄い")
        XCTAssertTrue((4...8).contains(MiniPlayerBar.textGlowRadius), "字の後光の広がりが 4〜8 でない")
        XCTAssertTrue(bar.contains("radius: MiniPlayerBar.textGlowRadius"), "後光の影を付けていない")
        XCTAssertFalse(bar.contains("WebTheme.raised"), "白 10% の地に戻っている")
        XCTAssertTrue(bar.contains("shape.fill(MiniPlayerBar.pickerBarFill)"), "曲選びの中のバーが不透明の面でない")
        XCTAssertEqual(bar.components(separatedBy: ".modifier(SeeThroughTextShadow(active: !inSongPicker))").count - 1,
                       2, "透ける地の上の曲名・歌手名と停止ボタンに影が無い（曲選びの中にも付いている）")
        XCTAssertTrue(bar.contains(".foregroundStyle(inSongPicker ? WebTheme.faint : WebTheme.foreground)"),
                      "写真の上の歌手名が白でない（灰の地に沈む）")
        // 外の影は角丸の形にだけ・引いている間だけ（中身ごとの影はスクロール中に描き直して重い）
        XCTAssertFalse(bar.contains(".shadow(color: .black.opacity(dragging"), "再生器の中身ごとに影を付けている")
        XCTAssertFalse(bar.contains("radius: dragging ? 22 : 14"), "置いている間も中身ごとの影がある（重い）")
        XCTAssertTrue(bar.contains("if lifted {\n                        shape.fill(Color.black.opacity(0.5))\n                            .shadow("),
                      "影が角丸の形にだけ・引いている間だけになっていない")
        XCTAssertTrue(bar.contains(".frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)"), "停止が 44pt でない")
        for text in ["L(\"再生中の曲\", \"Now playing\")", "L(\"ドラッグで移動\", \"Drag to move\")", "上へ移す", "下へ移す",
                     "左の端へ", "右の端へ", "joined(separator: L("] {
            XCTAssertTrue(bar.contains(text), "読み上げの「\(text)」が無い")
        }
        XCTAssertTrue(bar.contains(".accessibilityHint("), "操作の説明がラベルに混ざっている")
        XCTAssertFalse(bar.contains("再生中の曲。ドラッグで移動"), "操作の説明がラベルに混ざっている")
        // 長押しせずに引けば動く。始まりの距離は 10〜12pt（スクロールの指で誤って動きにくく）
        XCTAssertFalse(bar.contains("LongPressGesture"), "長押ししないと動かない（owner 実機で動かせなかった）")
        XCTAssertFalse(bar.contains(".sequenced(before:"), "長押ししないと動かない（owner 実機で動かせなかった）")
        let host = try source("Sources/JourneyPhoto/Features/Common/MiniPlayerDragHost.swift")
        XCTAssertFalse(host.contains("LongPressGesture") || host.contains("UILongPressGestureRecognizer"),
                       "長押ししないと動かない（owner 実機で動かせなかった）")
        XCTAssertTrue(host.contains("UIImpactFeedbackGenerator(style: .light)") && host.contains("if lifted { feedback.impactOccurred() }"),
                      "掴んだ合図が無い")
        XCTAssertTrue(host.contains("lifted && !face.reduceMotion ? MiniPlayerBar.liftedScale : 1"), "動きを減らすで縮める")
        XCTAssertTrue(bar.contains(".accessibilityIdentifier(\"mini.player\")"), "UI テストの道しるべが無い")
        let root = try source("Sources/JourneyPhoto/App/RootView.swift")
        XCTAssertFalse(root.contains("MiniPlayerBar().padding"), "置き場所を外から固定している")
    }
}
