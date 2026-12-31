import AVFoundation
import Foundation

/// アプリに同梱した短い効果音（カプセル、硬貨、旅のトランクの手ざわり）。
///
/// 音は `Tools/make-sounds.py` で自分で合成した物（他人の音源は使わない）。
/// ファイルは `Resources/Sounds/<rawValue>.caf`（リニア PCM・16 bit・32 kHz・1つ 50KB 未満）
enum SoundEffect: String, CaseIterable, Sendable {
    /// 硬貨が口に触れ、まっすぐ入って、0.15 秒後に受け皿へ1回当たる
    case coinIn = "coin-in"
    /// 歯車が1つかみ合う「コク」（4つの違い）。1つ目は、トランクの留め金と、物を選んだときにも使う
    case trunkTick = "trunk-tick", trunkTick2 = "trunk-tick-2", trunkTick3 = "trunk-tick-3", trunkTick4 = "trunk-tick-4"
    /// 1周して最後の歯がかみ合う（いちばん重い）
    case trunkLock = "trunk-lock"
    /// ガラスの中でカプセルどうしが当たる（3つの違い）
    case capsuleKnock1 = "capsule-knock-1", capsuleKnock2 = "capsule-knock-2", capsuleKnock3 = "capsule-knock-3"
    /// 機械の中をゴロゴロ転がる。頭から 0.60 秒で底に着く
    case capsuleRoll = "capsule-roll"
    /// 受け皿に着き、0.20 秒と 0.31 秒に弾み、転がって止まる
    case capsuleDrop = "capsule-drop"
    /// 2つに割れる「ぽこっ」。0.37 秒に部品が座る短い余韻
    case capsuleOpen = "capsule-open"
    /// ラベルを貼った「ぺた」
    case labelStick = "label-stick"

    /// 重ねて鳴らせる数。長い1回きりの音は1つ、続けて鳴る短い音は、前の残りを切らないように2つ
    var voices: Int {
        switch self {
        case .trunkLock, .capsuleRoll, .capsuleDrop, .capsuleOpen: return 1
        default: return 2
        }
    }

    static let fileExtension = "caf"

    /// UI テストが渡す起動の引数（`XCUIApplication.jp()`）。これがあると鳴らさない
    static let muteArgument = "-JPNoSounds"

    /// 鳴らしてよいか。UI テスト（`-JPNoSounds`・見本の利用者 `-JPPreviewUserId`）、
    /// Xcode のプレビュー、単体テストの間は鳴らさない
    static func allowed(environment: [String: String], arguments: [String]) -> Bool {
        if arguments.contains(muteArgument) || arguments.contains("-" + PreviewSession.defaultsKey) { return false }
        if environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" { return false }
        if UnitTestRun.isRunning(environment: environment) { return false }
        return true
    }

    /// 束の中の音のファイル（無ければ nil）
    func url(in bundle: Bundle = .main) -> URL? {
        bundle.url(forResource: rawValue, withExtension: Self.fileExtension)
            ?? bundle.url(forResource: rawValue, withExtension: Self.fileExtension, subdirectory: "Sounds")
    }
}

/// 鳴らす1つ（音・大きさ 0〜1・何秒後か）
struct SoundCue: Equatable, Sendable {
    let effect: SoundEffect
    let volume: Double
    let after: TimeInterval

    init(_ effect: SoundEffect, _ volume: Double = 1, after: TimeInterval = 0) {
        self.effect = effect; self.volume = volume; self.after = after
    }
}

/// 効果音を鳴らす1か所の部品。
///
/// **2026-12-28 owner「ガチャガチャの効果音などはミュートにしたら鳴らさないで欲しい」**: 鳴らし方を端末の効果音
/// （`AudioServicesPlaySystemSound`）から `AVAudioPlayer` に替えた。前の道は大きさが「着信音と通知音」に従うので、
/// 横のボタンで音量を 0 にしても鳴った。いまは
/// - マナーモード（消音）でも、横のボタンで音量を 0 にしても鳴らない（場の形が `.ambient`・`AudioScene.playEffect`）
/// - ほかのアプリの音楽は止めない、小さくしない
/// - アプリの曲や声が鳴っている間は鳴らさない（その間は消音に従わせられない）
/// - 場の切り替えも音を出すのも、画面を動かす列（main）の外で行う
///
/// 設定の切り替えは置かない（CLAUDE.md「既定で正しく動く」）。
/// UI テスト・プレビュー・単体テストの間は鳴らさない（`SoundEffect.allowed`）
@MainActor
enum SoundEffects {
    static let isAllowed = SoundEffect.allowed(environment: ProcessInfo.processInfo.environment,
                                   arguments: ProcessInfo.processInfo.arguments)

    private static let players = SoundEffectPlayers { effect in effect.url().flatMap { try? AVAudioPlayer(contentsOf: $0) } }

    /// 先に読み込む（画面が出たとき。押した瞬間の遅れを無くす）。鳴らさない場面では何もしない
    static func prepare(_ effects: [SoundEffect]) {
        guard isAllowed else { return }
        let players = players
        AudioScene.shared.playEffect(within: .seconds(5)) { effects.forEach { players.prepare($0) } }
    }

    /// 鳴らす（`volume` は 0〜1）。読み込みがまだなら、ここで読んでから鳴らす
    static func play(_ effect: SoundEffect, volume: Double = 1) { play([SoundCue(effect, volume)]) }

    /// いくつかを重ねて鳴らす（1つの頼みで同時に始める）
    static func play(_ cues: [SoundCue]) {
        guard isAllowed, !cues.isEmpty else { return }
        let players = players
        AudioScene.shared.playEffect { cues.forEach { players.play($0) } }
    }

    /// 画面を出た: 鳴り残しと、これから鳴る分を止める（ぷつっと切れないよう、短く小さくしてから）
    static func stop() {
        guard isAllowed else { return }
        let players = players
        AudioScene.shared.quietEffects(fade: { players.fadeAll() }, stop: { players.stopFaded() })
    }
}

/// 音を1つ鳴らす口（本物は `AVAudioPlayer`。試験では、記録だけする口に差し替える）
protocol SoundVoice: AnyObject {
    var isPlaying: Bool { get }
    var volume: Float { get set }
    var currentTime: TimeInterval { get set }
    var deviceCurrentTime: TimeInterval { get }
    @discardableResult func prepareToPlay() -> Bool
    @discardableResult func play() -> Bool
    @discardableResult func play(atTime time: TimeInterval) -> Bool
    func setVolume(_ volume: Float, fadeDuration duration: TimeInterval)
    func stop()
}

extension AVAudioPlayer: SoundVoice {}

/// 読み込んだ音（一度読んだらアプリが終わるまで持つ。小さいので捨てない）。**`AudioScene` の列の上でだけ触る**
final class SoundEffectPlayers: @unchecked Sendable {
    private let make: @Sendable (SoundEffect) -> (any SoundVoice)?
    /// 音ごとの口。前にあるほど、鳴らしたのが古い
    private var loaded: [SoundEffect: [any SoundVoice]] = [:]
    /// 小さくしている途中の口（鳴らし直したら外す）
    private var faded: Set<ObjectIdentifier> = []

    init(make: @escaping @Sendable (SoundEffect) -> (any SoundVoice)?) { self.make = make }

    private func load(_ effect: SoundEffect) -> [any SoundVoice] {
        if let voices = loaded[effect] { return voices }
        let voices = (0..<effect.voices).compactMap { _ in make(effect) }
        if !voices.isEmpty { loaded[effect] = voices }
        return voices
    }

    func prepare(_ effect: SoundEffect) { load(effect).forEach { $0.prepareToPlay() } }

    /// 空いている口で鳴らす。全部鳴っていたら、いちばん古い物を頭から。鳴らせなければ、読み直して1回だけ試す
    /// （端末の音声の仕組みが作り直されると、持っていた分は使えなくなる）
    func play(_ cue: SoundCue) {
        var voices = load(cue.effect)
        guard !voices.isEmpty else { return }
        let voice = voices.remove(at: voices.firstIndex { !$0.isPlaying } ?? 0)
        if start(voice, cue) {
            loaded[cue.effect] = voices + [voice]
            return
        }
        loaded[cue.effect] = nil
        if let again = load(cue.effect).first { _ = start(again, cue) }
    }

    private func start(_ voice: any SoundVoice, _ cue: SoundCue) -> Bool {
        faded.remove(ObjectIdentifier(voice))
        // 鳴っている（または待っている）物は、止めてからでないと始まり直さない
        if voice.isPlaying { voice.stop() }
        voice.currentTime = 0
        voice.volume = Float(cue.volume)
        return cue.after > 0 ? voice.play(atTime: voice.deviceCurrentTime + cue.after) : voice.play()
    }

    /// 鳴っている物と待っている物を小さくする
    func fadeAll() {
        for voice in loaded.values.joined() where voice.isPlaying {
            voice.setVolume(0, fadeDuration: 0.03)
            faded.insert(ObjectIdentifier(voice))
        }
    }

    /// 小さくした物を止める（そのあとに鳴らし直した物は止めない）
    func stopFaded() {
        for voice in loaded.values.joined() where faded.contains(ObjectIdentifier(voice)) { voice.stop() }
        faded = []
    }
}
