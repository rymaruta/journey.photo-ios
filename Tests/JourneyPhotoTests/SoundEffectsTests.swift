import XCTest
@testable import JourneyPhoto

/// 効果音（2026-11-25・カプセルが開く、硬貨を入れる）。鳴らす条件・音のファイル・つなぎを見張る
final class SoundEffectsTests: XCTestCase {

    private func soundFile(_ effect: SoundEffect) -> URL {
        AppSources.repoRoot.appendingPathComponent("Sources/JourneyPhoto/Resources/Sounds/\(effect.rawValue).\(SoundEffect.fileExtension)")
    }

    // MARK: 鳴らす条件

    func testAllowedInTheApp() {
        XCTAssertTrue(SoundEffect.allowed(environment: ["HOME": "/x"], arguments: ["/app/JourneyPhoto"]))
    }

    func testMutedInUITests() {
        XCTAssertFalse(SoundEffect.allowed(environment: [:], arguments: ["/app", "-JPNoSounds", "YES"]))
        // 見本の利用者で撮る UI テスト（`ScreenshotTests`）
        XCTAssertFalse(SoundEffect.allowed(environment: [:], arguments: ["/app", "-JPPreviewUserId", "u1"]))
    }

    func testMutedInPreviews() {
        XCTAssertFalse(SoundEffect.allowed(environment: ["XCODE_RUNNING_FOR_PREVIEWS": "1"], arguments: ["/app"]))
    }

    func testMutedInUnitTests() {
        XCTAssertFalse(SoundEffect.allowed(environment: ["XCTestConfigurationFilePath": "/t.xctestconfiguration"],
                                            arguments: ["/app"]))
        XCTAssertFalse(SoundEffect.allowed(environment: ["XCTestBundlePath": "/t.xctest"], arguments: ["/app"]))
    }

    /// UI テストはどれも `XCUIApplication.jp()` で起動する。そこで鳴らさない引数を渡しているか
    func testUITestLauncherPassesMute() throws {
        let launcher = try AppSources.code("UITests/JourneyPhotoUITests/XCUIApplication+JP.swift")
        XCTAssertTrue(launcher.contains("\"\(SoundEffect.muteArgument)\", \"YES\""), "UI テストの起動で効果音を止めていない")
    }

    /// 🔴 端末の効果音の道に戻さない。大きさが着信音に従い、横のボタンで音量を 0 にしても鳴る（2026-12-28 owner）
    func testFollowsMuteAndVolume() throws {
        let source = try AppSources.code("Sources/JourneyPhoto/Core/Sound/SoundEffects.swift")
        XCTAssertFalse(source.contains("AudioServices"), "音量を 0 にしても鳴る道に戻っている")
        XCTAssertEqual(DeviceAudioScene.look(of: .effect).category, .ambient, "マナーモードに従わない")
    }

    // MARK: 音のファイル

    /// ファイルがあり、CAF のリニア PCM（効果音の道で読める形）で、0.2〜0.8 秒、50KB 未満
    func testSoundFilesAreShortCAF() throws {
        for effect in SoundEffect.allCases {
            let data = try Data(contentsOf: soundFile(effect))
            XCTAssertLessThan(data.count, 50_000, "\(effect.rawValue) が大きすぎる")
            let bytes = [UInt8](data)
            XCTAssertEqual(String(decoding: bytes[0..<4], as: UTF8.self), "caff", effect.rawValue)
            func u32(_ at: Int) -> UInt32 { bytes[at..<at + 4].reduce(0) { $0 << 8 | UInt32($1) } }
            func u64(_ at: Int) -> UInt64 { bytes[at..<at + 8].reduce(0) { $0 << 8 | UInt64($1) } }
            // 頭の 8 バイトのあと、desc の塊（名前 4・長さ 8・中身 32 = 20〜51 バイト目）、data の塊（52 バイト目から）
            XCTAssertEqual(String(decoding: bytes[8..<12], as: UTF8.self), "desc")
            let rate = Double(bitPattern: u64(20))
            XCTAssertEqual(String(decoding: bytes[28..<32], as: UTF8.self), "lpcm")
            let bytesPerFrame = u32(36)
            XCTAssertEqual(u32(44), 1, "\(effect.rawValue) がモノラルでない")
            XCTAssertEqual(u32(48), 16)
            XCTAssertEqual(String(decoding: bytes[52..<56], as: UTF8.self), "data")
            let dataSize = Int(u64(56)) - 4  // 頭の 4 バイトは編集の回数
            XCTAssertEqual(68 + dataSize, data.count, "\(effect.rawValue) の data の長さが合わない")
            let seconds = Double(dataSize) / Double(bytesPerFrame) / rate
            XCTAssertGreaterThanOrEqual(seconds, 0.2, effect.rawValue)
            XCTAssertLessThanOrEqual(seconds, 0.8, effect.rawValue)
        }
    }

    /// 作り直せる: 合成の台本があり、全部の音を作る
    func testSoundsHaveTheirGenerator() throws {
        let script = try AppSources.text("Tools/make-sounds.py")
        for effect in SoundEffect.allCases {
            XCTAssertTrue(script.contains("\"\(effect.rawValue)\""), "\(effect.rawValue) を作る台本が無い")
        }
    }

    #if os(iOS)
    /// アプリの束に入っている（単体テストはアプリの中で走る）
    func testSoundFilesAreInTheAppBundle() {
        for effect in SoundEffect.allCases {
            XCTAssertNotNil(effect.url(), "\(effect.rawValue).caf がアプリの束に無い")
        }
    }
    #endif

    // MARK: カプセルの機械の手ごたえ

    /// 🔴 目盛りは回すほど重く、1周でかみ合う所がいちばん重い。音も同じ向き。大きさは見本の値
    func testCrankFeelGetsHeavier() {
        let teeth = (0..<12).map { TrunkFeel.tooth($0) }
        for (a, b) in zip(teeth, teeth.dropFirst()) {
            XCTAssertLessThan(a.touch.strength, b.touch.strength)
            XCTAssertLessThan(a.sounds()[0].volume, b.sounds()[0].volume)
        }
        XCTAssertEqual(teeth[0].touch.strength, 0.35, accuracy: 0.001)
        XCTAssertEqual(teeth[10].touch.kind, .rigid)
        XCTAssertEqual(teeth[11].touch.kind, .heavy)
        XCTAssertEqual(teeth[11].touch.strength, 0.9)
        XCTAssertEqual(teeth[0].sounds()[0].volume, 0.45, accuracy: 0.001)
        XCTAssertEqual(teeth[10].sounds()[0].volume, 0.922, accuracy: 0.001)
    }

    /// 🔴 目盛りは4種を混ぜ、同じ音は3つ以上あける。最後は重いかみ合い
    func testTicksDoNotRepeatTheSameSound() {
        let order = (0..<11).map { TrunkFeel.tooth($0).sounds()[0].effect }
        XCTAssertEqual(Set(order), [.trunkTick, .trunkTick2, .trunkTick3, .trunkTick4])
        for i in order.indices { XCTAssertFalse(order[max(0, i - 2)..<i].contains(order[i]), "\(i) 番目が近くの音と同じ") }
        XCTAssertEqual(TrunkFeel.tooth(11).sounds(), [SoundCue(.trunkLock), SoundCue(.capsuleKnock2, after: 0.06), SoundCue(.capsuleKnock1, 0.6, after: 0.15)])
    }

    /// 硬貨、転がる、着く、割れる、付くは音も出す。弾む音と座る音は、着く音と割れる音の中にある
    func testCapsuleFeelsAndSounds() {
        XCTAssertEqual(TrunkFeel.coin.sounds(), [SoundCue(.coinIn)])
        XCTAssertEqual(TrunkFeel.chute.sounds(), [SoundCue(.capsuleRoll)])
        XCTAssertEqual(TrunkFeel.land.sounds(), [SoundCue(.capsuleDrop)])
        XCTAssertEqual(TrunkFeel.pop.sounds(), [SoundCue(.capsuleOpen)])
        XCTAssertEqual(TrunkFeel.fit.sounds().map(\.effect), [.trunkTick, .labelStick])
        for feel in [TrunkFeel.bounce, .flap, .seat] { XCTAssertEqual(feel.sounds(), [], "\(feel) が音を重ねる") }
        for feel in [TrunkFeel.coin, .chute, .land, .bounce, .flap, .pop, .seat, .fit] {
            XCTAssertTrue((0.2...1).contains(feel.touch.strength), "\(feel)")
        }
    }

    /// 🔴 「視差効果を減らす」の人には、途中のカタカタを鳴らさない。かみ合う音は1つだけ残す
    func testStillKeepsOnlyTheLock() {
        for i in 0..<11 { XCTAssertEqual(TrunkFeel.tooth(i).sounds(still: true), [], "\(i) 番目が鳴る") }
        XCTAssertEqual(TrunkFeel.tooth(11).sounds(still: true), [SoundCue(.trunkLock)])
        XCTAssertEqual(TrunkFeel.land.sounds(still: true), TrunkFeel.land.sounds())
    }

    // MARK: 絵と音の時刻、重なり、大きさ

    /// ファイルの標本（-1〜1）
    private func samples(_ effect: SoundEffect) throws -> [Double] {
        let bytes = [UInt8](try Data(contentsOf: soundFile(effect)))
        return stride(from: 68, to: bytes.count - 1, by: 2).map { Double(Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8)) / 32768 }
    }

    private static let rate = 32000.0
    private typealias Hit = (at: Double, cue: SoundCue)

    /// 機械が自分で1周し、着いた瞬間に開けて、付けるまでの音（画面が鳴らす時刻）
    private func autoRun() -> [Hit] {
        var hits: [Hit] = [], t = TrunkMotion.coinSeconds
        func add(_ at: Double, _ feel: TrunkFeel) { hits += feel.sounds().map { (at + $0.after, $0) } }
        add(TrunkMotion.coinFlySeconds, .coin)
        for (i, seconds) in TrunkMotion.toothSeconds.enumerated() { add(t + seconds / 2, .tooth(i)); t += seconds }
        t += TrunkMotion.windUpOutSeconds + TrunkMotion.windUpBackSeconds
        add(t, .chute)
        t += TrunkMotion.chuteSeconds + TrunkMotion.landsAt
        add(t, .land)
        add(t + TrunkMotion.popAt, .pop)
        add(t + TrunkMotion.openSeconds + TrunkMotion.attachSeconds, .fit)
        return hits
    }

    /// 指でいちばん速く回す（画面の1こま 1/60 秒ごとに1つ）。硬貨は回し始めてから落ちる
    private func fastestTurn() -> [Hit] {
        TrunkFeel.coin.sounds().map { (0.05, $0) }
            + (0..<12).flatMap { i in TrunkFeel.tooth(i).sounds().map { (Double(i) / 60 + $0.after, $0) } }
    }

    /// 重ねた波のいちばん大きい所
    private func peak(_ hits: [Hit]) throws -> Double {
        var mix = [Double](repeating: 0, count: Int(((hits.map(\.at).max() ?? 0) + 1) * Self.rate))
        for hit in hits {
            let from = Int(hit.at * Self.rate)
            for (i, v) in try samples(hit.cue.effect).enumerated() { mix[from + i] += v * hit.cue.volume }
        }
        return mix.map(abs).max() ?? 0
    }

    /// 🔴 転がる音の終わりと、カプセルが底に着く絵が合う。弾みも、音の中の弾み（0.20 秒）と同じ
    func testRollEndsWhenTheCapsuleLands() throws {
        XCTAssertEqual(TrunkMotion.chuteSeconds + TrunkMotion.landsAt, 0.60, accuracy: 0.001)
        let roll = Double(try samples(.capsuleRoll).count) / Self.rate
        XCTAssertEqual(roll, TrunkMotion.chuteSeconds + TrunkMotion.landsAt, accuracy: 0.03, "転がる音が、着く前に切れるか、着いても続く")
        // 着く音の弾みは、弾む直前の静かな所より大きい
        let drop = try samples(.capsuleDrop)
        func loud(_ from: Double, _ to: Double) -> Double { drop[Int(from * Self.rate)..<Int(to * Self.rate)].map(abs).max() ?? 0 }
        let bounce = TrunkMotion.bounceSeconds
        XCTAssertGreaterThan(loud(bounce, bounce + 0.02), loud(bounce - 0.03, bounce - 0.005) * 2, "弾む絵と音がずれた")
        // 硬貨が受け皿に当たるのは、口の中を落ち切ったとき
        let coin = try samples(.coinIn), land = Int(TrunkMotion.coinSinkSeconds * Self.rate)
        XCTAssertGreaterThan(coin[land..<land + 640].map(abs).max() ?? 0, (coin[land - 640..<land - 32].map(abs).max() ?? 1) * 2)
    }

    /// 🔴 重ねても割れない（いちばん大きい所が 1.0 未満）
    func testMixDoesNotClip() throws {
        let auto = try peak(autoRun()), fast = try peak(fastestTurn())
        print("効果音を重ねた山: 自分で回す \(auto)、速く回す \(fast)")
        XCTAssertGreaterThan(auto, 0.3); XCTAssertLessThan(auto, 1)
        XCTAssertLessThan(fast, 1)
    }

    /// 🔴 自分で1周する間、同じ音が口の数を越えて重ならない（前の音が途中で切れない）
    func testVoicesAreEnoughForOneTurn() throws {
        let hits = autoRun()
        for effect in SoundEffect.allCases {
            let seconds = Double(try samples(effect).count) / Self.rate, starts = hits.filter { $0.cue.effect == effect }.map(\.at)
            for at in starts {
                let ringing = starts.filter { $0 <= at && $0 + seconds > at }.count
                XCTAssertLessThanOrEqual(ringing, effect.voices, "\(effect.rawValue) が \(at) 秒で切れる")
            }
        }
    }

    // MARK: 鳴らす口

    /// 記録だけする口
    private final class FakeVoice: SoundVoice {
        var isPlaying = false, volume: Float = 1, currentTime: TimeInterval = 0, deviceCurrentTime: TimeInterval = 100
        var works = true, startedAt: TimeInterval?, cuts = 0
        func prepareToPlay() -> Bool { true }
        func play() -> Bool { isPlaying = works; startedAt = works ? deviceCurrentTime : nil; return works }
        func play(atTime time: TimeInterval) -> Bool { isPlaying = works; startedAt = works ? time : nil; return works }
        func setVolume(_ volume: Float, fadeDuration duration: TimeInterval) { self.volume = volume }
        func stop() { cuts += isPlaying ? 1 : 0; isPlaying = false }
    }

    private final class Made: @unchecked Sendable { var voices: [FakeVoice] = [] }

    private func bench() -> (players: SoundEffectPlayers, made: Made) {
        let made = Made()
        return (SoundEffectPlayers { _ in made.voices.append(FakeVoice()); return made.voices.last }, made)
    }

    /// 🔴 同じ音が続いても、前の残りを切らない。口が足りなければ、いちばん古い物から使い回す
    func testRepeatedSoundUsesAnotherVoice() {
        let (players, made) = bench()
        players.play(SoundCue(.trunkTick, 0.5)); players.play(SoundCue(.trunkTick, 0.7))
        XCTAssertEqual(made.voices.count, 2)
        XCTAssertTrue(made.voices.allSatisfy { $0.isPlaying && $0.cuts == 0 }, "前の音を切った")
        XCTAssertEqual(made.voices.map(\.volume), [0.5, 0.7])
        players.play(SoundCue(.trunkTick, 0.9))
        XCTAssertEqual(made.voices.map(\.cuts), [1, 0]); XCTAssertEqual(made.voices[0].volume, 0.9)
    }

    /// 遅れて鳴る分は、端末の時計で決めた時刻に始まる
    func testDelayedCueIsScheduled() {
        let (players, made) = bench()
        players.play(SoundCue(.trunkLock, after: 0.06))
        XCTAssertEqual(made.voices.count, 1)
        XCTAssertEqual(made.voices[0].startedAt ?? 0, 100.06, accuracy: 0.0001)
    }

    /// 鳴らせなくなった口は捨てて、作り直した口で鳴らす
    func testBrokenVoiceIsRemade() {
        let (players, made) = bench()
        players.prepare(.capsuleOpen)
        made.voices[0].works = false
        players.play(SoundCue(.capsuleOpen, 0.8))
        XCTAssertEqual(made.voices.count, 2)
        XCTAssertTrue(made.voices[1].isPlaying); XCTAssertEqual(made.voices[1].volume, 0.8)
    }

    /// 🔴 画面を出たら、鳴っている物も待っている物も止まる。止めている間に始まった次の音は止めない
    func testLeavingSilencesWhatIsLeft() {
        let (players, made) = bench()
        players.play(SoundCue(.capsuleRoll)); players.play(SoundCue(.capsuleDrop, after: 0.15))
        players.fadeAll()
        XCTAssertEqual(made.voices.map(\.volume), [0, 0])
        players.play(SoundCue(.capsuleRoll, 0.6))
        players.stopFaded()
        XCTAssertEqual(made.voices.map(\.isPlaying), [true, false])
        XCTAssertEqual(made.voices[0].volume, 0.6)
    }
}
