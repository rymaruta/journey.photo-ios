import XCTest
@testable import JourneyPhoto
import AVFoundation
import UIKit

/// 音の場の切り替え（`AudioScene`）と、それを待って鳴らす曲と声（2026-12-28・1.6.33）。
/// **本物の場は触らない**——触る口（`AudioSceneDriving`）を、記録だけする口に差し替える
@MainActor
final class AudioSceneTests: XCTestCase {

    private let songA = URL(fileURLWithPath: "/nonexistent/a.m4a")
    private let songB = URL(fileURLWithPath: "/nonexistent/b.m4a")

    /// `done` になるまで待つ（最大3秒。必ず終わる）
    private func wait(_ what: String, line: UInt = #line, until done: () -> Bool) async {
        let deadline = Date().addingTimeInterval(3)
        while !done() {
            if Date() > deadline { return XCTFail("待っても変わらない: \(what)", line: line) }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// 頼んだ分が列で全部終わり、返事が main に届くまで待つ
    private func settle(_ scene: AudioScene) async {
        let answered = expectation(description: "settled")
        scene.prepare(.asIs) { _ in answered.fulfill() }
        await fulfillment(of: [answered], timeout: 7)
    }

    // MARK: - 効果音（2026-12-28 owner「ミュートにしたら鳴らさないで欲しい」）

    /// 鳴らす前に、消音に従う形にする。main では触らない
    func testEffectUsesTheQuietShapeFirst() async {
        let device = FakeAudioScene()
        let scene = AudioScene(driver: device)
        scene.playEffect { try? device.activate() }
        await settle(scene)
        XCTAssertEqual(device.calls, ["shape effect", "activate"])
        XCTAssertEqual(device.callsOnMain, 0)
    }

    /// 曲が場を使っている間は鳴らさない（その形は消音に従わない）。返したあとは、消音に従う形に戻して鳴らす
    func testEffectIsSilentWhileASongHoldsTheScene() async {
        let device = FakeAudioScene(), played = Counter()
        let scene = AudioScene(driver: device)
        scene.prepare(.song) { _ in }
        scene.playEffect { played.add() }
        await settle(scene)
        XCTAssertEqual(played.count, 0, "マナーモードでも効果音が鳴る")
        XCTAssertFalse(device.calls.contains("shape effect"), "曲の形を替えて、曲を黙らせた")
        _ = await scene.giveBack(.release)
        scene.playEffect { played.add() }
        await settle(scene)
        XCTAssertEqual(played.count, 1)
        XCTAssertEqual(device.calls.last, "shape effect")
    }

    /// 場が詰まっていて遅れた効果音は、あとから鳴らさない
    func testLateEffectIsDropped() async {
        let device = FakeAudioScene(), played = Counter()
        let scene = AudioScene(driver: device)
        scene.playEffect(within: .zero) { played.add() }
        await settle(scene)
        XCTAssertEqual(played.count, 0)
    }

    /// 効果音のあとに動画を鳴らすときは、ほかのアプリの音と混ざらない形に戻してから鳴らす。次からはその場で鳴る
    func testVideoAfterAnEffectRestoresTheShapeFirst() async {
        let device = FakeAudioScene(), played = Counter()
        let scene = AudioScene(driver: device)
        scene.playEffect {}
        XCTAssertNotNil(scene.afterRelease { played.add() })
        await wait("動画が鳴る") { played.count == 1 }
        XCTAssertEqual(device.calls, ["shape effect", "shape video"])
        XCTAssertNil(scene.afterRelease { played.add() })
        XCTAssertEqual(played.count, 2)
    }

    /// 鳴り残しを止めるときは、場の形に触らない（曲が使っていても止められる）。小さくしてから止める
    func testQuietingEffectsLeavesTheShapeAlone() async {
        let device = FakeAudioScene(), faded = Counter(), stopped = Counter()
        let scene = AudioScene(driver: device)
        scene.prepare(.song) { _ in }
        await settle(scene)
        let before = device.calls
        scene.quietEffects(fade: { faded.add() }, stop: { if faded.count == 1 { stopped.add() } })
        await wait("止まる") { stopped.count == 1 }
        XCTAssertEqual(device.calls, before)
    }

    /// 消音に従う形にできなければ鳴らさない
    func testEffectIsSilentWhenTheShapeIsRefused() async {
        let device = FakeAudioScene(), played = Counter()
        device.refuses = true
        let scene = AudioScene(driver: device)
        scene.playEffect { played.add() }
        await settle(scene)
        XCTAssertEqual(played.count, 0)
    }

    private final class Counter: @unchecked Sendable {  // 中身は鍵で守る
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func add() { lock.withLock { value += 1 } }
    }

    // MARK: - 曲

    /// 印は押した瞬間に変わり、音は準備ができてから1回だけ出る。場の切り替えは main で動かない
    func testMarkChangesAtOnceAndSoundWaitsForTheScene() async {
        let device = FakeAudioScene(blocked: true)
        let player = MusicPreviewPlayer(scene: AudioScene(driver: device))
        player.play(songA)
        XCTAssertTrue(player.isPlaying(songA), "準備を待つ間、押した印が出ない")
        await wait("準備が始まる") { device.calls.count == 2 }
        XCTAssertEqual(player.soundStarts, 0, "準備ができる前に鳴らした")
        player.noteLoad(itemFailed: false, waiting: false, from: nil)
        XCTAssertEqual(player.previewLoad, .loading, "まだ音が出ていないのに「鳴っている」と出した")
        device.open()
        await wait("鳴る") { player.soundStarts == 1 }
        XCTAssertEqual(device.calls, ["shape song", "activate"])
        XCTAssertEqual(device.callsOnMain, 0, "main で場を切り替えた")
        player.stop(releaseSession: false)
    }

    /// 準備を待つ間に止めたら、あとで準備ができても鳴らさず、取った場を返す
    func testStoppingWhilePreparingNeverSounds() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        await wait("準備が始まる") { device.calls.contains("activate") }
        player.stop()
        XCTAssertNil(player.playingURL)
        device.open()
        await wait("返す") { !player.hasPendingRelease }
        XCTAssertEqual(player.soundStarts, 0)
        XCTAssertEqual(device.calls, ["shape song", "activate", "deactivate"])
    }

    /// 続けて押したら、鳴るのは最後の曲だけ。まだ始まっていない途中の曲の準備は飛ばす
    func testOnlyTheLastSongSounds() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        await wait("準備が始まる") { device.calls.contains("activate") }
        player.play(songB)
        player.play(songA)
        player.play(songB)
        XCTAssertTrue(player.isPlaying(songB))
        device.open()
        await settle(scene)
        XCTAssertEqual(player.soundStarts, 1, "古い準備の返事でも鳴らした")
        XCTAssertEqual(device.calls, ["shape song", "activate", "shape song", "activate"], "途中の曲の準備まで列に溜めた")
        player.stop(releaseSession: false)
    }

    /// 🔴 前の曲の「返す」が遅れても、次の曲を止めない。もう始まっていたら、済んでから取り直して鳴らす
    func testLateReleaseDoesNotCutTheNextSong() async {
        let device = FakeAudioScene()
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        await wait("鳴る") { player.soundStarts == 1 }
        device.close()
        player.stop()
        await wait("返し始める") { device.calls.last == "deactivate" }
        player.play(songB)
        XCTAssertTrue(player.isPlaying(songB))
        XCTAssertEqual(player.soundStarts, 1, "返し終わる前に鳴らした")
        device.open()
        await wait("次の曲が鳴る") { player.soundStarts == 2 }
        XCTAssertEqual(device.calls.suffix(3), ["deactivate", "shape song", "activate"], "取ったあとに返した")
        player.stop(releaseSession: false)
    }

    /// 列に並んでまだ始まっていない「返す」は、次の曲や閲覧画面が来たら取りやめる
    func testQueuedReleaseIsDroppedByTheNextUse() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        scene.prepare(.song) { _ in }
        await wait("準備が始まる") { device.calls.contains("activate") }
        let release = Task { await scene.giveBack(.release) }
        // 並ぶまで待ってから、使い続けると伝える
        try? await Task.sleep(for: .milliseconds(30))
        scene.keep()
        device.open()
        let released = await release.value
        XCTAssertFalse(released)
        XCTAssertFalse(device.calls.contains("deactivate"), "使い始めた場を返した")
    }

    /// 準備を待つ間の一時停止: 準備ができても鳴らさず、再開で鳴る
    func testPausedWhilePreparing() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        player.pause()
        player.resume()
        XCTAssertEqual(player.soundStarts, 0, "再開で、準備を待たずに鳴らした")
        player.pause()
        device.open()
        await settle(scene)
        XCTAssertEqual(player.soundStarts, 0, "一時停止中に鳴らした")
        player.resume()
        XCTAssertEqual(player.soundStarts, 1)
        player.stop(releaseSession: false)
    }

    /// 準備を待つ間に電話が来た、アプリが裏に回った: 場を取りに行かず、鳴らさない。戻って再開したら頼み直す
    func testCutWhilePreparingAsksAgainOnResume() async {
        let cuts: [(Notification.Name, [AnyHashable: Any]?)] = [
            (AVAudioSession.interruptionNotification, ["AVAudioSessionInterruptionTypeKey": UInt(1)]),
            (UIApplication.didEnterBackgroundNotification, nil),
        ]
        for (name, info) in cuts {
            let device = FakeAudioScene(blocked: true)
            let scene = AudioScene(driver: device)
            let player = MusicPreviewPlayer(scene: scene)
            // 列を先にふさいで、曲の準備がまだ始まっていない形にする
            scene.prepare(.talk) { _ in }
            await wait("列をふさぐ") { device.calls.contains("activate") }
            let before = device.calls
            player.play(songA)
            // `shared` にも届くが、鳴らしていないので何もしない
            NotificationCenter.default.post(name: name, object: nil, userInfo: info)
            await wait("一時停止に揃う") { player.isPaused }
            device.open()
            await settle(scene)
            XCTAssertEqual(device.calls, before, "\(name.rawValue): 途切れたあとで場を取った")
            XCTAssertEqual(player.soundStarts, 0)
            player.resume()
            await wait("頼み直して鳴る") { player.soundStarts == 1 }
            XCTAssertEqual(device.calls, before + ["shape song", "activate"])
            player.stop(releaseSession: false)
        }
    }

    /// もう鳴っている曲は、裏に回ったことではこちらから止めない（前からの動き）
    func testBackgroundLeavesASoundingSongAlone() async {
        let player = MusicPreviewPlayer(scene: AudioScene(driver: FakeAudioScene()))
        player.play(songA)
        await wait("鳴る") { player.soundStarts == 1 }
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(player.isPaused)
        player.stop(releaseSession: false)
    }

    /// 消音は準備を待つ間も効き、準備ができても解けない
    func testMuteSurvivesThePreparation() async {
        let device = FakeAudioScene(blocked: true)
        let player = MusicPreviewPlayer(scene: AudioScene(driver: device))
        player.play(songA)
        player.setMuted(true)
        device.open()
        await wait("流れ始める") { player.soundStarts == 1 }
        XCTAssertEqual(player.isMuted, true)
        player.stop(releaseSession: false)
    }

    /// 場が取れない: 再生中の印を残さない。もう一度押せば鳴る
    func testFailureClearsTheMark() async {
        let device = FakeAudioScene()
        device.refuses = true
        let player = MusicPreviewPlayer(scene: AudioScene(driver: device))
        player.play(songA)
        await wait("印が消える") { player.playingURL == nil }
        XCTAssertEqual(player.soundStarts, 0)
        device.refuses = false
        player.play(songA)
        await wait("鳴る") { player.soundStarts == 1 }
        player.stop(releaseSession: false)
    }

    /// 返事が来ない: 決まった時間で印を消す。あとから返ってきても鳴らさず、場は返す
    func testNoAnswerClearsTheMark() async {
        let device = FakeAudioScene(blocked: true)
        let player = MusicPreviewPlayer(scene: AudioScene(driver: device, limit: .milliseconds(60)))
        player.play(songA)
        await wait("印が消える") { player.playingURL == nil }
        device.open()
        await wait("返す") { !player.hasPendingRelease }
        XCTAssertEqual(player.soundStarts, 0)
        XCTAssertEqual(device.calls.last, "deactivate")
    }

    /// ストーリーの中で曲の無い1本へ移ったとき（場を返さない）: 頼んだ準備は済ませ、曲は鳴らさない
    func testStopWithoutReleaseStillTakesTheScene() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        player.stop(releaseSession: false)
        device.open()
        await settle(scene)
        XCTAssertEqual(device.calls, ["shape song", "activate"])
        XCTAssertEqual(player.soundStarts, 0)
    }

    // MARK: - もう始まっている「返す」（ストーリーの動画、曲の再開）

    /// 「返す」の途中で止めた形を作る
    private func releasing(_ device: FakeAudioScene, _ scene: AudioScene) async -> Task<Bool, Never> {
        device.close()
        let release = Task { await scene.giveBack(.release) }
        await wait("返し始める") { device.calls.last == "deactivate" }
        return release
    }

    /// 動画は「返す」が無ければその場で1回鳴らす。途中なら、使い続けると伝えても待ち、済んでから1回だけ鳴らす
    func testVideoWaitsForARunningRelease() async {
        let device = FakeAudioScene()
        let scene = AudioScene(driver: device)
        var plays = 0
        XCTAssertNil(scene.afterRelease { plays += 1 })
        XCTAssertEqual(plays, 1, "「返す」が無いのに待たせた")
        let release = await releasing(device, scene)
        scene.keep()
        let waiting = scene.afterRelease { plays += 1 }
        // 待つ間に止めた動画（札を閉じた）は、あとから鳴り出さない
        var paused = 0
        scene.afterRelease { paused += 1 }?.close()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(plays, 1, "「返す」の途中で鳴らした（済んだときに止められる）")
        XCTAssertNotNil(waiting)
        device.open()
        _ = await release.value
        XCTAssertEqual(plays, 2)
        XCTAssertEqual(paused, 0, "止めた動画が鳴り出した")
        XCTAssertFalse(scene.isReleasing)
    }

    /// 「返す」が並んだだけなら、取りやめた時点ですぐ鳴らす（前に詰まっている切り替えを待たせない）。
    /// 場を使い続けると言わない所（動画の切り出し）は、並んだ「返す」を取りやめずに待つ
    func testVideoDoesNotWaitForADroppedRelease() async {
        let device = FakeAudioScene(blocked: true)
        let scene = AudioScene(driver: device)
        scene.prepare(.song) { _ in }
        await wait("列がふさがる") { device.calls.last == "activate" }
        let release = Task { await scene.giveBack(.release) }
        await wait("並ぶ") { scene.isReleasing }
        var plays = 0
        _ = scene.afterRelease { plays += 1 }
        XCTAssertEqual(plays, 0)
        XCTAssertTrue(scene.isReleasing, "必要な「返す」まで取りやめた")
        scene.keep()
        XCTAssertEqual(plays, 1)
        device.open()
        _ = await release.value
        XCTAssertEqual(plays, 1)
    }

    /// 待っても済まなければ先に鳴らし、あとで済んだときにもう一度鳴らす（止められたままにならない）
    func testVideoPlaysAgainWhenTheReleaseEndsAfterTheLimit() async {
        let device = FakeAudioScene()
        let scene = AudioScene(driver: device, limit: .milliseconds(60))
        let release = await releasing(device, scene)
        var plays = 0
        let waiting = scene.afterRelease { plays += 1 }
        await wait("先に鳴らす") { plays == 1 }
        XCTAssertEqual(waiting?.isOpen, true)
        device.open()
        _ = await release.value
        XCTAssertEqual(plays, 2, "遅れて済んだ「返す」に止められたままになる")
    }

    /// 一時停止した曲の再開も、「返す」の途中なら済むのを待ち、場を取り直して1回だけ鳴らす
    func testResumeWaitsForARunningRelease() async {
        let device = FakeAudioScene()
        let scene = AudioScene(driver: device)
        let player = MusicPreviewPlayer(scene: scene)
        player.play(songA)
        await wait("鳴る") { player.soundStarts == 1 }
        player.pause()
        let release = await releasing(device, scene)
        player.resume()
        player.resume()
        XCTAssertFalse(player.isPaused, "印は押した瞬間に変わる")
        XCTAssertEqual(player.soundStarts, 1, "「返す」の途中で鳴らした")
        device.open()
        _ = await release.value
        await wait("鳴る") { player.soundStarts == 2 }
        await settle(scene)
        XCTAssertEqual(player.soundStarts, 2)
        XCTAssertEqual(device.calls.suffix(3), ["deactivate", "shape song", "activate"])
        player.pause()
        player.resume()
        XCTAssertEqual(player.soundStarts, 3, "「返す」が無いのに待たせた")
        player.stop(releaseSession: false)
    }

    // MARK: - 「見どころを聞く」の声

    private func talk(_ device: FakeAudioScene, limit: Duration = .seconds(8))
        -> (voice: SpotTalkVoice, music: MusicPreviewPlayer, scene: AudioScene, heard: Heard) {
        let scene = AudioScene(driver: device, limit: limit)
        let music = MusicPreviewPlayer(scene: scene)
        let voice = SpotTalkVoice(scene: scene, music: music)
        let heard = Heard()
        voice.onEvent = { heard.events.append($0) }
        return (voice, music, scene, heard)
    }

    @MainActor
    private final class Heard { var events: [SpotTalkEvent] = [] }

    /// 前の形を控えてから、ほかの音を小さくする形で取る。読み終えたら返して、控えた形に戻す。
    /// 読む行は空にする（Mac で本物の声を出さない）
    func testTalkKeepsAndRestoresTheShape() async {
        let device = FakeAudioScene()
        device.others = true
        let (voice, _, _, heard) = talk(device)
        XCTAssertFalse(voice.speak([]), "アプリの曲は鳴っていない")
        XCTAssertTrue(voice.waitsForScene)
        await wait("返事") { !voice.waitsForScene }
        XCTAssertEqual(heard.events, [.overMusic], "ほかのアプリの曲に重ねることが伝わらない")
        XCTAssertEqual(device.calls, ["keep", "shape talk", "activate"])
        voice.stop()
        // 再生器の「返す」も同じころに走るので、順の最後とは限らない
        await wait("戻す") { device.calls.contains("restore") }
        XCTAssertTrue(device.calls.contains("deactivate"))
        XCTAssertEqual(device.callsOnMain, 0)
    }

    /// 準備を待つ間に止めたら、声を出さない。場が取れない、返事が来ないときは終わりを知らせる（帯が残らない）
    func testTalkStopsAndFails() async {
        let slow = FakeAudioScene(blocked: true)
        let stopped = talk(slow)
        _ = stopped.voice.speak(["いけ"])
        await wait("準備が始まる") { slow.calls.contains("activate") }
        stopped.voice.stop()
        XCTAssertFalse(stopped.voice.waitsForScene)
        slow.open()
        await settle(stopped.scene)
        XCTAssertEqual(stopped.voice.spokenLines, 0, "止めたのに読み始めた")

        let refusing = FakeAudioScene()
        refusing.refuses = true
        let failed = talk(refusing)
        _ = failed.voice.speak(["いけ"])
        await wait("終わりの知らせ") { failed.heard.events == [.ended] }
        XCTAssertEqual(failed.voice.spokenLines, 0)
        failed.voice.stop()

        let silent = FakeAudioScene(blocked: true)
        let late = talk(silent, limit: .milliseconds(60))
        _ = late.voice.speak(["いけ"])
        await wait("終わりの知らせ") { late.heard.events == [.ended] }
        late.voice.stop()
        silent.open()
        await settle(late.scene)
        XCTAssertEqual(late.voice.spokenLines, 0)
    }

    /// アプリの曲に重ねるときは場を触らない。曲の準備がまだなら、済むのを待つ
    func testTalkOverASongWaitsButDoesNotTouchTheScene() async {
        let device = FakeAudioScene(blocked: true)
        let (voice, music, _, _) = talk(device)
        music.play(songA)
        XCTAssertTrue(voice.speak([]))
        await wait("曲の準備が始まる") { device.calls.contains("activate") }
        XCTAssertTrue(voice.waitsForScene, "曲の場ができる前に読み始めた")
        device.open()
        await wait("返事") { !voice.waitsForScene }
        XCTAssertEqual(device.calls, ["shape song", "activate"])
        voice.stop()
        music.stop(releaseSession: false)
    }

    /// 読んでいる間に曲が鳴り始めたら、読み終えても場を返さず、曲の形にする
    func testSongStartedDuringTalkKeepsTheScene() async {
        let device = FakeAudioScene()
        let (voice, music, _, _) = talk(device)
        _ = voice.speak([])
        await wait("返事") { !voice.waitsForScene }
        // 曲の準備を待たせたまま読み終える（返し方を決めるのは止めてから 0.2 秒後）
        device.close()
        music.play(songA)
        voice.stop()
        try? await Task.sleep(for: .milliseconds(400))
        device.open()
        await wait("曲に渡す") { device.calls.suffix(2) == ["forget", "shape song"] }
        XCTAssertFalse(device.calls.contains("deactivate"), "鳴っている曲の場を返した")
        music.stop(releaseSession: false)
    }

    // MARK: - 本物の口の形（場は触らない）

    /// 曲も声も消音スイッチに従わない。ほかのアプリの音を小さくするのは声だけ
    func testShapesOfTheDevice() {
        let song = DeviceAudioScene.look(of: .song)
        XCTAssertEqual(song.category, .playback)
        XCTAssertEqual(song.mode, .default)
        XCTAssertEqual(song.options, [])
        let talk = DeviceAudioScene.look(of: .talk)
        XCTAssertEqual(talk.category, .playback)
        XCTAssertEqual(talk.mode, .spokenAudio)
        XCTAssertEqual(talk.options, [.duckOthers])
    }

    /// 単体テストだけ本物の場を外す。ふつうの起動と UI テストで起動したアプリは本物を使う
    func testOnlyUnitTestsUseTheQuietScene() {
        XCTAssertFalse(UnitTestRun.isRunning(environment: ["HOME": "/x"]))
        XCTAssertTrue(UnitTestRun.isRunning(environment: ["XCTestBundlePath": "/t.xctest"]))
        XCTAssertTrue(UnitTestRun.isRunning(environment: ["XCTestConfigurationFilePath": "/t"]))
    }
}

/// 呼ばれた順を控えるだけの口。`blocked` の間は「取る」「返す」が返ってこない（**5秒で自分から返る**ので、試験は必ず終わる）
private final class FakeAudioScene: AudioSceneDriving, @unchecked Sendable {  // 中身は鍵（`state`）で守る
    private struct State {
        var calls: [String] = []
        var callsOnMain = 0
        var blocked = false
        var refuses = false
        var others = false
    }
    private struct Refused: Error {}

    private let lock = NSCondition()
    private var state = State()

    init(blocked: Bool = false) { state.blocked = blocked }

    private func with<Value>(_ body: (inout State) -> Value) -> Value {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }

    var calls: [String] { with { $0.calls } }
    var callsOnMain: Int { with { $0.callsOnMain } }
    var refuses: Bool {
        get { with { $0.refuses } }
        set { with { $0.refuses = newValue } }
    }
    var others: Bool {
        get { with { $0.others } }
        set { with { $0.others = newValue } }
    }
    func close() { with { $0.blocked = true } }
    func open() {
        with { $0.blocked = false }
        lock.broadcast()
    }

    private func note(_ call: String) {
        let main = Thread.isMainThread
        with {
            $0.calls.append(call)
            if main { $0.callsOnMain += 1 }
        }
    }

    private func slow(_ call: String) throws {
        note(call)
        let deadline = Date().addingTimeInterval(5)
        lock.lock()
        while state.blocked, lock.wait(until: deadline) {}
        let refused = state.refuses
        lock.unlock()
        if refused { throw Refused() }
    }

    var isOtherAudioPlaying: Bool { others }
    func setShape(_ shape: AudioSceneShape) -> Bool {
        note("shape \(shape)")
        return !refuses
    }
    func activate() throws { try slow("activate") }
    func deactivate() throws { try slow("deactivate") }
    func keepShape() { note("keep") }
    func restoreShape() { note("restore") }
    func forgetShape() { note("forget") }
}
