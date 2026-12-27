import Foundation
// `ObservableObject` と `@Published` は Combine のもの（`MusicPreviewPlayer` と同じく明示する）
import Combine
import AVFoundation
import UIKit

/// 「見どころを聞く」の読み手（2026-12-22）。**アプリに1つ**で、旅のいま（着いた所の案内）と観光スポットのページが使う。
///
/// 押したときだけ話す。止まるのは、もう一度押した、読み終えた、画面を離れた、アプリが裏に回った、
/// 電話や別の音で途切れた、イヤホンが外れた、のどれか。止めたら続きからは始めない（次は頭から）
@MainActor
final class SpotTalkReader: ObservableObject {

    static let shared = SpotTalkReader(voice: SpotTalkVoice())

    /// どの画面の、どの場所を読んでいるか（別の画面の後始末が、いまの声を止めないように）
    struct Owner: Equatable {
        let screen: String
        let place: String
    }

    /// いま読んでいる1行
    struct Now: Equatable {
        let owner: Owner
        let text: String
        /// 1から
        let number: Int
        let total: Int
        /// 曲に重ねて読んでいるか（帯に「流している曲は小さくなります」と添える）
        var overMusic: Bool
    }

    @Published private(set) var now: Now?
    /// アプリの言葉の声が端末にあるか（聞くまでは false＝ボタンを出さない）
    @Published private(set) var hasVoice = false
    /// 声があるかを調べ終えた（調べている間は、着いた所の案内のボタンの場所を空けておく）
    @Published private(set) var isChecked = false

    private let voice: any SpotTalkVoicing
    private var lines: [SpotTalk.Line] = []

    init(voice: any SpotTalkVoicing) {
        self.voice = voice
        voice.onEvent = { [weak self] event in self?.handle(event) }
    }

    /// 声があるかを調べておく（画面を開いたとき。見つかったら聞き直さない）
    func prepare() async {
        guard !hasVoice else { return }
        let found = await voice.find(language: Locale.preferredAppLanguage)
        if found { hasVoice = true }
        isChecked = true
    }

    /// 「見どころを聞く」と「止める」
    func toggle(_ owner: Owner, lines next: [SpotTalk.Line]) {
        guard now?.owner != owner else { return stop() }
        guard let first = next.first else { return }
        lines = next
        let overMusic = voice.speak(next.map(\.spoken))
        now = Now(owner: owner, text: first.text, number: 1, total: next.count, overMusic: overMusic)
    }

    func stop() {
        guard now != nil else { return }
        voice.stop()
        now = nil
    }

    /// その場所を読んでいれば止める
    func stop(_ owner: Owner) {
        if now?.owner == owner { stop() }
    }

    private func handle(_ event: SpotTalkEvent) {
        guard let now else { return }
        switch event {
        case .line(let index):
            guard lines.indices.contains(index), index + 1 != now.number else { return }
            self.now = Now(owner: now.owner, text: lines[index].text, number: index + 1, total: now.total, overMusic: now.overMusic)
        case .overMusic:
            self.now?.overMusic = true
        case .ended:
            stop()
        }
    }
}

// MARK: - 声

/// 声から読み手への知らせ
enum SpotTalkEvent: Equatable, Sendable {
    /// この行（0から）を読み始めた
    case line(Int)
    /// ほかのアプリの曲に重ねて読む（音の場の用意ができたときに分かる）
    case overMusic
    /// 読み終えた、途中で途切れた、または音の場が取れなかった
    case ended
}

/// 読み手が声に頼むこと（試験は、鳴らない声に差し替える）
@MainActor
protocol SpotTalkVoicing: AnyObject {
    var onEvent: ((SpotTalkEvent) -> Void)? { get set }
    /// その言葉の声が端末にあるか
    func find(language: String) async -> Bool
    /// 頭から読む（前の分は止める）。返すのは、アプリの曲に重ねて読むか
    func speak(_ lines: [String]) -> Bool
    func stop()
}

/// 端末の声（`AVSpeechSynthesizer`）と、音の場の扱い。
///
/// **曲は止めずに小さくする。** ほかのアプリの音楽は `.duckOthers`、アプリの中の曲は再生器の側で下げる
/// （`MusicPreviewPlayer.beginTalk`。同じアプリの音には `.duckOthers` が効かない）。
/// アプリの曲が鳴っている間は、曲が持っている場（`.playback`）にそのまま重ね、場は触らない。
/// 裏での再生は足していない（アプリが裏に回ったら `SpotTalkScreen` が止める）
@MainActor
final class SpotTalkVoice: NSObject, SpotTalkVoicing {

    var onEvent: ((SpotTalkEvent) -> Void)?

    private var synthesizer: AVSpeechSynthesizer?
    private var voiceId: String?
    private var queue: [AVSpeechUtterance] = []
    /// 止めた分。遅れて届く取り消しの知らせを、次に読む分と取り違えないよう、次に止めるまで持っておく
    private var stopped: [AVSpeechUtterance] = []
    /// 場の準備の返事を待っている札。**声は返事が来てから出す**（待っている間に止めたら閉じる）
    private var preparing: AudioClaim?
    /// 返事を待っているか、声に渡した行の数（どちらもテスト用に読める）
    var waitsForScene: Bool { preparing != nil }
    private(set) var spokenLines = 0
    /// 場の形を変えたか（返し終えたら false）
    private var changedScene = false
    private var giveBack: Task<Void, Never>?

    private let scene: AudioScene
    private let music: MusicPreviewPlayer

    init(scene: AudioScene = .shared, music: MusicPreviewPlayer = .shared) {
        self.scene = scene
        self.music = music
        super.init()
    }

    /// 行と行の間（秒）
    private static let pause: TimeInterval = 0.35

    func find(language: String) async -> Bool {
        let code = language == "en" ? "en-US" : "ja-JP"
        // 初めて引くときは声の一覧の用意に時間がかかるので、主スレッドの外で
        voiceId = await OffMain.run { AVSpeechSynthesisVoice(language: code)?.identifier }
        return voiceId != nil
    }

    func speak(_ lines: [String]) -> Bool {
        silence()
        let overSong = music.isSounding
        let voice = voiceId.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
        queue = lines.map { line in
            let utterance = AVSpeechUtterance(string: line)
            utterance.voice = voice
            utterance.postUtteranceDelay = Self.pause
            return utterance
        }
        // 読んでいる途中で画面が自動で消えると、アプリが裏に回って声が切れる
        UIApplication.shared.isIdleTimerDisabled = true
        openSession(overSong: overSong)
        return overSong
    }

    func stop() {
        silence()
        UIApplication.shared.isIdleTimerDisabled = false
        closeSession()
    }

    private func makeSynthesizer() -> AVSpeechSynthesizer {
        let made = AVSpeechSynthesizer()
        made.delegate = self
        synthesizer = made
        return made
    }

    private func silence() {
        preparing?.close()
        preparing = nil
        guard !queue.isEmpty else { return }
        stopped = queue
        queue = []
        synthesizer?.stopSpeaking(at: .immediate)
    }

    private func began(_ id: ObjectIdentifier) {
        guard let index = queue.firstIndex(where: { ObjectIdentifier($0) == id }) else { return }
        onEvent?(.line(index))
    }

    /// 最後の行を読み終えた、または（こちらが止めたのではなく）取り消された
    private func finished(_ id: ObjectIdentifier, cancelled: Bool) {
        guard let index = queue.firstIndex(where: { ObjectIdentifier($0) == id }),
              cancelled || index == queue.count - 1 else { return }
        onEvent?(.ended)
    }

    // MARK: 音の場

    private func openSession(overSong: Bool) {
        giveBack?.cancel()
        giveBack = nil
        music.beginTalk { [weak self] in self?.onEvent?(.ended) }
        // アプリの曲が鳴っていれば、その場にそのまま重ねる（曲の場がまだ準備中なら、済むのを待つ）
        if !overSong { changedScene = true }
        preparing = scene.prepare(overSong ? .asIs : .talk) { [weak self] outcome in self?.sceneAnswered(outcome) }
    }

    /// 場の返事（止めたあとの返事は、札を閉じてあるので来ない）
    private func sceneAnswered(_ outcome: AudioScene.Outcome) {
        preparing = nil
        switch outcome {
        case .ready(let overOthers):
            if overOthers { onEvent?(.overMusic) }
            for utterance in queue {
                spokenLines += 1
                (synthesizer ?? makeSynthesizer()).speak(utterance)
            }
        case .failed:
            onEvent?(.ended)
        }
    }

    /// 場を返す（ほかのアプリの音楽が元の大きさに戻る）。止めた直後は断られることがあるので、少し待ってから何度か
    private func closeSession() {
        music.endTalk()
        guard changedScene else { return }
        giveBack = Task { [weak self] in
            for wait in [200, 500, 1000] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let self else { return }
                let done = await self.scene.giveBack(self.howToGiveBack)
                // 待っている間に次を読み始めていたら、その分は次に止めたときに返す
                guard !Task.isCancelled else { return }
                if done {
                    self.changedScene = false
                    return
                }
            }
        }
    }

    private var howToGiveBack: AudioScene.Return {
        // 読んでいる間に曲が鳴り始めた。場は曲のものにする
        if music.isSounding { return .handToSong }
        // ストーリーの動画などが使っている間は、場は返さずに形だけ戻す
        return music.activeStoryViewers == 0 ? .releaseAndRestore : .restore
    }
}

extension SpotTalkVoice: AVSpeechSynthesizerDelegate {
    // 知らせはどのスレッドで来るか決まっていない。行を見分ける印だけを持って主スレッドへ移る
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.began(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id, cancelled: false) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id, cancelled: true) }
    }
}
