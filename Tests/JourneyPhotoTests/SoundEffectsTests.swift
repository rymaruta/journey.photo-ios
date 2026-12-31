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

    /// 🔴 目盛りは回すほど重く、1周でかみ合う所がいちばん重い。音も同じ向き
    func testCrankFeelGetsHeavier() {
        let teeth = (0..<12).map { TrunkFeel.tooth($0) }
        for (a, b) in zip(teeth, teeth.dropFirst()) {
            XCTAssertLessThan(a.touch.strength, b.touch.strength)
            XCTAssertLessThan(a.sound?.volume ?? 0, b.sound?.volume ?? 0)
        }
        XCTAssertEqual(teeth[0].touch.strength, 0.35, accuracy: 0.001)
        XCTAssertEqual(teeth[10].touch.kind, .rigid)
        XCTAssertEqual(teeth[11].touch.kind, .heavy)
        XCTAssertEqual(teeth[11].touch.strength, 0.9)
    }

    /// 硬貨、底に着く、割れる、付くは音も出す。割れるのがいちばん硬い。強さと音量は 0〜1
    func testCapsuleFeelsAndSounds() {
        XCTAssertEqual(TrunkFeel.coin.sound?.effect, .coinIn)
        XCTAssertEqual(TrunkFeel.land.sound?.effect, .capsuleDrop)
        XCTAssertEqual(TrunkFeel.pop.sound?.effect, .capsuleOpen)
        XCTAssertEqual(TrunkFeel.fit.sound?.effect, .trunkTick)
        XCTAssertNil(TrunkFeel.flap.sound)
        XCTAssertLessThan(TrunkFeel.bounce.sound?.volume ?? 1, TrunkFeel.land.sound?.volume ?? 0, "弾む音が着く音より大きい")
        for feel in [TrunkFeel.coin, .chute, .land, .bounce, .flap, .pop, .seat, .fit] {
            XCTAssertTrue((0.2...1).contains(feel.touch.strength), "\(feel)")
            if let sound = feel.sound { XCTAssertTrue((0.2...1).contains(sound.volume), "\(feel)") }
        }
    }
}
