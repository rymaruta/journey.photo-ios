import XCTest
@testable import JourneyPhoto
import AVFoundation

/// 試聴の再生器（`MusicPreviewPlayer`）の状態。音は模型なので鳴らない——
/// 見るのは「再生中の表示」と「自分が鳴らした回か」の決まりだけ
@MainActor  // 画面とメインアクタの物を試す（2026-11-25 Swift 6）
final class MusicPreviewPlayerTests: XCTestCase {

    /// 通信しない URL（シミュレータで本物の AVPlayer が読みに行かないように）
    private let url = URL(fileURLWithPath: "/nonexistent/a.m4a")
    private let tokens = [UUID(), UUID()]

    // `tearDown` は XCTestCase のとおりアクタに属さない。XCTest はメインスレッドで呼ぶ（2026-11-25 Swift 6）
    override func tearDown() {
        let tokens = tokens
        MainActor.assumeIsolated {
            let player = MusicPreviewPlayer.shared
            player.stop(releaseSession: false)
            player.endTalk()
            for token in tokens { player.endStoryViewing(token) }
        }
        super.tearDown()
    }

    /// 鳴らすたびに回の番号が進む（同じ曲でも。前の画面の後始末が新しい方を止めない）
    func testSessionAdvancesOnEveryPlay() async {
        let player = MusicPreviewPlayer.shared
        let first = player.play(url)
        let second = player.play(url)
        XCTAssertGreaterThan(second, first)
    }

    /// どこで鳴らしたかを覚え、止めたら忘れる。`play` はふつうの画面の扱い
    /// （曲選びの試し聴きだけを全体のバーから外すため）
    func testOriginFollowsWhoPlayed() async {
        let player = MusicPreviewPlayer.shared
        player.toggle(url, origin: .songPicker)
        XCTAssertEqual(player.origin, .songPicker)
        player.toggle(url)
        XCTAssertNil(player.origin, "止めたら忘れる")
        player.play(url)
        XCTAssertEqual(player.origin, .app)
        player.toggle(url, origin: .songPicker)
        XCTAssertNil(player.origin, "鳴っている曲を押せば止まる")
        player.play(url)
        player.toggle(URL(fileURLWithPath: "/nonexistent/b.m4a"), origin: .songPicker)
        XCTAssertEqual(player.origin, .songPicker, "別の曲を鳴らしたら持ち主が替わる")
    }

    /// **途中で途切れたら止まる。** 鳴り終わりの知らせしか見ていなかったので、
    /// 回線が切れて落ちるとボタンが ⏸ のまま固まり、場も返さなかった
    func testFailureMidwayStopsPlayback() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        let item = player.currentItem
        XCTAssertNotNil(item)
        NotificationCenter.default.post(name: .AVPlayerItemFailedToPlayToEndTime, object: item)
        let stopped = expectation(description: "stopped")
        func poll() {
            if player.playingURL == nil { stopped.fulfill() } else {
                DispatchQueue.main.async { poll() }
            }
        }
        poll()
        await fulfillment(of: [stopped], timeout: 2)
        XCTAssertFalse(player.isPlaying(url))
        XCTAssertTrue(player.hasPendingRelease, "奪った場を返す予約を入れる")
    }

    /// **電話などで音が中断されたら「一時停止」に揃える**（無音なのに「再生中」の表示が残り、
    /// ▶ を2回押さないと鳴らなかった）
    func testInterruptionMarksPaused() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        XCTAssertTrue(player.isPlaying(url))
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                                        userInfo: ["AVAudioSessionInterruptionTypeKey": UInt(1)])
        let paused = expectation(description: "paused")
        func poll() {
            if player.isPaused { paused.fulfill() } else { DispatchQueue.main.async { poll() } }
        }
        poll()
        await fulfillment(of: [paused], timeout: 2)
        XCTAssertFalse(player.isPlaying(url))
        player.toggle(url)
        XCTAssertTrue(player.isPlaying(url), "▶ 1回で鳴らない")
    }

    /// 一時停止中は「再生中」と言わない（ほかの画面の ▶ が ⏸ のままになる）
    func testPausedIsNotPlaying() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        XCTAssertTrue(player.isPlaying(url))
        player.pause()
        XCTAssertFalse(player.isPlaying(url))
        player.resume()
        XCTAssertTrue(player.isPlaying(url))
    }

    /// 一時停止中の同じ曲の ▶ を押したら鳴らす（止めると押しても何も起きない）
    func testToggleWhilePausedPlays() async {
        let player = MusicPreviewPlayer.shared
        let before = player.play(url)
        player.pause()
        player.toggle(url)
        XCTAssertTrue(player.isPlaying(url))
        XCTAssertGreaterThan(player.session, before, "利用者の曲として鳴らし直す")
        player.toggle(url)
        XCTAssertFalse(player.isPlaying(url), "鳴っているときは止める")
    }

    /// 閲覧画面が開いている間は場を返さない（動画の音を切らない）。返すのは
    /// **最後の1つ**が閉じたとき——作り直しで新旧が前後しても崩れない
    func testSessionIsReleasedOnlyAfterLastViewerCloses() async {
        let player = MusicPreviewPlayer.shared
        let (old, new) = (tokens[0], tokens[1])
        player.beginStoryViewing(old)
        player.play(url)
        player.stop()
        XCTAssertFalse(player.hasPendingRelease, "開いている間は返す予約を入れない")

        // 作り直し: 新しい画面が先に開き、古い画面があとで閉じる
        player.beginStoryViewing(new)
        player.endStoryViewing(old)
        XCTAssertFalse(player.hasPendingRelease, "まだ1つ開いている")

        player.endStoryViewing(new)
        XCTAssertTrue(player.hasPendingRelease, "最後が閉じたら返す")
    }

    /// onAppear が2回来ても数がずれない（ずれると永久に場を返さない）
    func testRepeatedAppearDoesNotLeakViewer() async {
        let player = MusicPreviewPlayer.shared
        let token = tokens[0]
        player.beginStoryViewing(token)
        player.beginStoryViewing(token)
        player.endStoryViewing(token)
        XCTAssertEqual(player.activeStoryViewers, 0)
        XCTAssertTrue(player.hasPendingRelease)
    }

    /// 開いたら、直前に止めた曲の返す予約を取り消す
    func testOpeningViewerCancelsPendingRelease() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        player.stop()
        XCTAssertTrue(player.hasPendingRelease)
        player.beginStoryViewing(tokens[0])
        XCTAssertFalse(player.hasPendingRelease)
        player.endStoryViewing(tokens[0])
        XCTAssertTrue(player.hasPendingRelease, "持ったままの場は閉じたときに返す")
    }

    // MARK: - 「見どころを聞く」の声と重なるとき（2026-12-22）

    /// 曲は止めずに小さくし、読み終えたら戻す。読んでいる間に鳴らし直した曲も小さい
    func testTalkLowersTheSongAndPutsItBack() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        XCTAssertEqual(player.songVolume, 1)
        player.beginTalk {}
        XCTAssertTrue(player.isSounding, "曲を止めた")
        XCTAssertEqual(player.songVolume, MusicPreviewPlayer.talkVolume)
        player.play(url)
        XCTAssertEqual(player.songVolume, MusicPreviewPlayer.talkVolume)
        player.endTalk()
        XCTAssertEqual(player.songVolume, 1)
    }

    /// 曲が先に終わっても、読んでいる間は場を返さない（返すと声まで切れる）。読み終えたら返す
    func testSongEndingDuringTalkKeepsTheSession() async {
        let player = MusicPreviewPlayer.shared
        player.play(url)
        player.beginTalk {}
        player.stop()
        XCTAssertFalse(player.hasPendingRelease)
        player.endTalk()
        XCTAssertTrue(player.hasPendingRelease)
        XCTAssertEqual(player.activeStoryViewers, 0)
    }

    /// 電話などの中断と、イヤホンが外れたときは、読むのを止めてもらう。ほかの理由の出口の変化では止めない
    func testInterruptionCutsTheTalk() async {
        let player = MusicPreviewPlayer.shared
        let cut = expectation(description: "cut")
        cut.expectedFulfillmentCount = 2
        player.beginTalk { cut.fulfill() }
        let center = NotificationCenter.default
        center.post(name: AVAudioSession.routeChangeNotification, object: nil,
                    userInfo: ["AVAudioSessionRouteChangeReasonKey": UInt(3)])
        center.post(name: AVAudioSession.routeChangeNotification, object: nil,
                    userInfo: ["AVAudioSessionRouteChangeReasonKey": UInt(2)])
        center.post(name: AVAudioSession.interruptionNotification, object: nil,
                    userInfo: ["AVAudioSessionInterruptionTypeKey": UInt(1)])
        await fulfillment(of: [cut], timeout: 2)
        player.endTalk()
    }
}
