import Foundation
import AVFoundation

/// 音の場（`AVAudioSession`）の切り替えを、画面を動かす列（main）の外で、頼んだ順に1つずつ行う部品（2026-12-28・1.6.33）。
///
/// 場の切り替えは、端末の音声の仕組みが詰まると返ってこないことがある（Mac の試験で約50秒）。main で呼ぶと、その間
/// 画面が固まる。場を触るのはこの部品だけにし、曲（`MusicPreviewPlayer`）と「見どころを聞く」（`SpotTalkVoice`）が使う。
///
/// - 頼む側は、返事（`Outcome`）が来てから音を出す。前の「返す」が残っていても、列の順に「返す → 取る → 鳴らす」と
///   なるので、遅れた「返す」が新しい音を止めない
/// - まだ始まっていない準備は `AudioClaim.close()` で、まだ始まっていない「返す」は `keep()` で取りやめられる
/// - もう始まっている「返す」は止められない。場を取らずに鳴らす所（動画の `AVPlayer`）は `afterRelease` を通し、済んでから鳴らす
/// - `limit` 秒待っても返事が無ければ、できなかったことにして知らせる（再生中の印だけが残らないように）
@MainActor
final class AudioScene {

    /// 単体テストの間は本物の場を触らない（試験の速さと結果が、その Mac の音声の仕組みに左右されないように）
    static let shared = AudioScene(driver: UnitTestRun.isRunning() ? QuietAudioScene() : DeviceAudioScene())

    /// 何のために場を取るか
    enum Use: Sendable {
        /// 曲の試聴（ほかのアプリの音は止まる。消音スイッチに従わない）
        case song
        /// 声（ほかのアプリの音は小さくする）。前の形を控えておき、返すときに戻す
        case talk
        /// 場はそのまま使う。先に頼まれた切り替えが済むのを待つだけ
        case asIs
    }

    enum Outcome: Equatable, Sendable {
        /// 鳴らしてよい。`overOthers` は、声を重ねる前にほかのアプリの音が鳴っていたか
        case ready(overOthers: Bool)
        /// 取れなかった、または返事が来なかった
        case failed
    }

    /// 場の返し方
    enum Return: Sendable {
        /// 返す（ほかのアプリの音楽が戻る）
        case release
        /// 返してから、控えた形に戻す
        case releaseAndRestore
        /// 使っている音があるので返さず、控えた形にだけ戻す
        case restore
        /// 曲が使っているので返さず、曲の形にする
        case handToSong

        var deactivates: Bool {
            switch self {
            case .release, .releaseAndRestore: return true
            case .restore, .handToSong: return false
            }
        }
    }

    private let driver: any AudioSceneDriving
    private let limit: Duration
    private let queue = DispatchQueue(label: "JourneyPhoto.AudioScene", qos: .userInitiated)
    /// 曲か声が場を使っているか（列の上でだけ触る）
    private let hold = Hold()
    /// 効果音の形（ほかのアプリの音と混ざる）にしたままか。次に動画を鳴らす前に、混ざらない形へ戻す
    private var leftForEffects = false
    /// 頼まれて、まだ済んでいない「返す」の札（始まっていない分は `keep` でまとめて取りやめる）
    private var releases: [AudioClaim] = []
    /// 「返す」が済むのを待っている再生（`afterRelease`）
    private var waiters: [(claim: AudioClaim, play: @MainActor () -> Void, watch: Task<Void, Never>)] = []

    init(driver: any AudioSceneDriving, limit: Duration = .seconds(8)) {
        self.driver = driver
        self.limit = limit
    }

    /// 場を取る。返事は main に1回だけ届く（札を閉じたら届かない）
    @discardableResult
    func prepare(_ use: Use, answer: @escaping @MainActor @Sendable (Outcome) -> Void) -> AudioClaim {
        keep()
        if use == .song { leftForEffects = false }
        let claim = AudioClaim()
        let driver = driver
        let limit = limit
        let hold = hold
        let watch = Task { @MainActor in
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            if claim.close() { answer(.failed) }
        }
        queue.async {
            defer { watch.cancel() }
            guard claim.begin() else { return }
            let outcome = Self.take(use, hold: hold, with: driver)
            Task { @MainActor in
                if claim.close() { answer(outcome) }
            }
        }
        return claim
    }

    /// 場を返す。返せたら true（`keep` で取りやめた、または断られたら false）
    func giveBack(_ how: Return) async -> Bool {
        let claim = AudioClaim()
        let driver = driver
        let hold = hold
        if how.deactivates { releases.append(claim) }
        let done = await withCheckedContinuation { answer in
            queue.async { answer.resume(returning: Self.giveBack(how, claim: claim, hold: hold, with: driver)) }
        }
        releases.removeAll { $0 === claim }
        playWaiters()
        return done
    }

    /// 「返す」が動いているか、これから動くか（取りやめた分は数えない）。この間に鳴らすと、済んだときに止められる
    var isReleasing: Bool { releases.contains { $0.isOpen || $0.hasBegun } }

    /// 場を取らずに鳴らす。**「返す」が無ければその場で、あれば済んでから `play` を呼ぶ。**
    /// 止めた、画面を閉じたときは、返した札を閉じる（あとから鳴り出さない）。
    /// `limit` 秒待っても済まなければ先に鳴らし、済んだときにもう一度呼ぶ（そこで止められていても、鳴り直す）
    func afterRelease(_ play: @escaping @MainActor () -> Void) -> AudioClaim? {
        guard isReleasing || leftForEffects else {
            play()
            return nil
        }
        let claim = AudioClaim()
        let limit = limit
        let watch = Task { @MainActor in
            guard (try? await Task.sleep(for: limit)) != nil else { return }
            if claim.isOpen { play() }
        }
        guard isReleasing else {
            // 効果音のあと: ほかのアプリの音楽に動画の音が重ならないよう、形を戻してから鳴らす
            leftForEffects = false
            let driver = driver
            let hold = hold
            queue.async {
                if !hold.isHeld { driver.setShape(.video) }
                Task { @MainActor in
                    watch.cancel()
                    if claim.close() { play() }
                }
            }
            return claim
        }
        waiters.append((claim, play, watch))
        return claim
    }

    private func playWaiters() {
        guard !waiters.isEmpty, !isReleasing else { return }
        let ready = waiters
        waiters = []
        for waiter in ready {
            waiter.watch.cancel()
            if waiter.claim.close() { waiter.play() }
        }
    }

    /// 場を使い続ける。まだ始まっていない「返す」を取りやめる
    func keep() {
        for release in releases { release.close() }
        playWaiters()
    }

    // MARK: 効果音

    /// 頼んでからこれだけ過ぎた効果音は鳴らさない（場が詰まったあとに、操作と関係なく鳴り出さないように）
    nonisolated static let effectLimit: Duration = .milliseconds(400)

    /// 効果音を鳴らす。**マナーモード（消音）と音量のボタンのどちらにも従う形（`.ambient`）にしてから** `sound` を呼ぶ。
    /// 曲か声が場を使っている間は鳴らさない——そのときの形（`.playback`）は消音に従わないので、効果音まで鳴ってしまう
    /// （形を替えると、今度は曲が黙る）
    func playEffect(within limit: Duration = effectLimit, _ sound: @escaping @Sendable () -> Void) {
        let driver = driver
        let hold = hold
        let asked = ContinuousClock.now
        leftForEffects = true
        queue.async {
            guard !hold.isHeld, asked.duration(to: .now) < limit else { return }
            // 消音に従う形にできなかったら鳴らさない
            guard driver.setShape(.effect) else { return }
            sound()
        }
    }

    /// 鳴り残した効果音を小さくしてから止める。場の形には触らない（曲が使っていても止められる）
    func quietEffects(fade: @escaping @Sendable () -> Void, stop: @escaping @Sendable () -> Void) {
        queue.async(execute: fade)
        queue.asyncAfter(deadline: .now() + .milliseconds(50), execute: stop)
    }

    // MARK: 列の上で動く所

    /// 場を曲か声が使っている印。`AudioScene` の列の上でだけ触る
    private final class Hold: @unchecked Sendable { var isHeld = false }

    nonisolated private static func take(_ use: Use, hold: Hold, with driver: any AudioSceneDriving) -> Outcome {
        var overOthers = false
        switch use {
        case .asIs:
            return .ready(overOthers: false)
        case .song:
            driver.setShape(.song)
        case .talk:
            overOthers = driver.isOtherAudioPlaying
            driver.keepShape()
            driver.setShape(.talk)
        }
        do { try driver.activate() } catch { return .failed }
        hold.isHeld = true
        return .ready(overOthers: overOthers)
    }

    nonisolated private static func giveBack(_ how: Return, claim: AudioClaim, hold: Hold,
                                             with driver: any AudioSceneDriving) -> Bool {
        switch how {
        case .release, .releaseAndRestore:
            guard claim.begin() else { return false }
            // 断られても、曲と声はもう使っていない
            hold.isHeld = false
            do { try driver.deactivate() } catch { return false }
            if case .releaseAndRestore = how { driver.restoreShape() }
        case .restore:
            driver.restoreShape()
        case .handToSong:
            driver.forgetShape()
            driver.setShape(.song)
        }
        return true
    }
}

/// 頼んだことの札。閉じたら、まだ始まっていない分は動かず、返事も届かない
final class AudioClaim: @unchecked Sendable {  // 中身は鍵（`lock`）で守る
    private let lock = NSLock()
    private var open = true
    private var begun = false

    var isOpen: Bool { lock.withLock { open } }
    /// 列の上で始まったか（始まったあとに閉じても true のまま）
    var hasBegun: Bool { lock.withLock { begun } }

    /// 列の上で始める。閉じていたら false。`close` とすれ違わないよう、同じ鍵の中で確かめて印を付ける
    func begin() -> Bool {
        lock.withLock {
            if open { begun = true }
            return open
        }
    }

    /// 閉じる。いま閉じたなら true（もう閉じていたら false）
    @discardableResult
    func close() -> Bool {
        lock.withLock {
            defer { open = false }
            return open
        }
    }
}

// MARK: - 場を触る口

/// 場の形。`effect` は効果音（消音と音量のボタンに従い、ほかのアプリの音も止めない）、
/// `video` は動画（消音に従い、ほかのアプリの音とは混ぜない。アプリを開いたときの既定と同じ）
enum AudioSceneShape: Sendable { case song, talk, effect, video }

/// 場を触る口。`AudioScene` の列の上でだけ呼ばれる（試験は、触らない口に差し替える）
protocol AudioSceneDriving: Sendable {
    /// ほかのアプリの音が鳴っているか
    var isOtherAudioPlaying: Bool { get }
    /// 替えられたら true
    @discardableResult func setShape(_ shape: AudioSceneShape) -> Bool
    func activate() throws
    /// 場を返し、ほかのアプリに知らせる
    func deactivate() throws
    /// いまの形を控える（もう控えていれば、そのまま）
    func keepShape()
    /// 控えた形に戻して、控えを消す（控えが無ければ何もしない）
    func restoreShape()
    func forgetShape()
}

/// 本物の場
final class DeviceAudioScene: AudioSceneDriving, @unchecked Sendable {  // `kept` は `AudioScene` の列の上でだけ触る

    struct Look {
        let category: AVAudioSession.Category
        let mode: AVAudioSession.Mode
        let options: AVAudioSession.CategoryOptions
    }

    private var kept: Look?
    private var session: AVAudioSession { .sharedInstance() }

    /// **曲と声は `.playback`。`.ambient` にしない。** あれは消音スイッチに従うので、本人が ▶ を押したのに
    /// マナーモードだと何も鳴らず、壊れているとしか読めない。曲はほかのアプリの音を止め、声は小さくする（`.duckOthers`）
    static func look(of shape: AudioSceneShape) -> Look {
        switch shape {
        case .song: return Look(category: .playback, mode: .default, options: [])
        case .talk: return Look(category: .playback, mode: .spokenAudio, options: [.duckOthers])
        case .effect: return Look(category: .ambient, mode: .default, options: [])
        case .video: return Look(category: .soloAmbient, mode: .default, options: [])
        }
    }

    var isOtherAudioPlaying: Bool { session.isOtherAudioPlaying }

    @discardableResult func setShape(_ shape: AudioSceneShape) -> Bool {
        let look = Self.look(of: shape)
        // 効果音は続けて何度も鳴る（ハンドルの目盛り）。もう同じ形なら触らない
        if shape == .effect && session.category == look.category { return true }
        return apply(look)
    }

    func activate() throws { try session.setActive(true) }

    func deactivate() throws { try session.setActive(false, options: .notifyOthersOnDeactivation) }

    func keepShape() {
        guard kept == nil else { return }
        let session = session
        kept = Look(category: session.category, mode: session.mode, options: session.categoryOptions)
    }

    func restoreShape() {
        guard let kept else { return }
        apply(kept)
        self.kept = nil
    }

    func forgetShape() { kept = nil }

    @discardableResult private func apply(_ look: Look) -> Bool {
        (try? session.setCategory(look.category, mode: look.mode, options: look.options)) != nil
    }
}

/// 何も触らない場（単体テストの間の `AudioScene.shared`）
struct QuietAudioScene: AudioSceneDriving {
    var isOtherAudioPlaying: Bool { false }
    @discardableResult func setShape(_ shape: AudioSceneShape) -> Bool { true }
    func activate() throws {}
    func deactivate() throws {}
    func keepShape() {}
    func restoreShape() {}
    func forgetShape() {}
}

/// 単体テストの中で動いているか（UI テストで起動したアプリは含まない）
enum UnitTestRun {
    static func isRunning(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
    }
}
