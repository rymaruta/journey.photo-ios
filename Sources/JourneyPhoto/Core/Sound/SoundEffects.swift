import AVFoundation
import Foundation

/// アプリに同梱した短い効果音（カプセル、硬貨、旅のトランクの手ざわり）。
///
/// 音は `Tools/make-sounds.py` で自分で合成した物（他人の音源は使わない）。
/// ファイルは `Resources/Sounds/<rawValue>.caf`（リニア PCM・16 bit・32 kHz・1つ 50KB 未満）
enum SoundEffect: String, CaseIterable, Sendable {
    /// カプセルのふたが外れる瞬間。「ポンッ」と弾けて、上へきらっと続く（0.62 秒・いちばん大きい所 -3 dBFS）
    case capsuleOpen = "capsule-open"
    /// 硬貨が入れ口に入る小さな「ちゃりん」（0.30 秒・-9 dBFS で控えめ）
    case coinIn = "coin-in"
    /// カプセルが受け皿に落ちる「ことっ」（0.22 秒）
    case capsuleDrop = "capsule-drop"
    /// ハンドルの目盛りの小さな「こつ」（0.20 秒・続けて鳴るのでいちばん静か）
    case trunkTick = "trunk-tick"
    /// ラベルを貼った「ぺた」（0.20 秒）
    case labelStick = "label-stick"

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

    private static let players = SoundEffectPlayers()

    /// 先に読み込む（画面が出たとき。押した瞬間の遅れを無くす）。鳴らさない場面では何もしない
    static func prepare(_ effects: [SoundEffect]) {
        guard isAllowed else { return }
        let players = players
        AudioScene.shared.playEffect(within: .seconds(5)) { effects.forEach { players.load($0)?.prepareToPlay() } }
    }

    /// 鳴らす（`volume` は 0〜1）。読み込みがまだなら、ここで読んでから鳴らす
    static func play(_ effect: SoundEffect, volume: Double = 1) {
        guard isAllowed else { return }
        let players = players
        AudioScene.shared.playEffect { players.play(effect, volume: volume) }
    }
}

/// 読み込んだ音（一度読んだらアプリが終わるまで持つ。小さいので捨てない）。**`AudioScene` の列の上でだけ触る**
private final class SoundEffectPlayers: @unchecked Sendable {
    private var loaded: [SoundEffect: AVAudioPlayer] = [:]

    func load(_ effect: SoundEffect) -> AVAudioPlayer? {
        if let player = loaded[effect] { return player }
        guard let url = effect.url(), let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        loaded[effect] = player
        return player
    }

    /// 前の音が残っていたら、頭から鳴らし直す。鳴らせなければ、読み直して1回だけ試す
    /// （端末の音声の仕組みが作り直されると、持っていた分は使えなくなる）
    func play(_ effect: SoundEffect, volume: Double) {
        guard let player = load(effect) else { return }
        player.currentTime = 0
        player.volume = Float(volume)
        if player.play() { return }
        loaded[effect] = nil
        let again = load(effect)
        again?.volume = Float(volume)
        again?.play()
    }
}
