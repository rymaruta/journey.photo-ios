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
        let overMusic: Bool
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
    /// 読み終えた、または途中で途切れた
    case ended
}

/// 読み手が声に頼むこと（試験は、鳴らない声に差し替える）
@MainActor
protocol SpotTalkVoicing: AnyObject {
    var onEvent: ((SpotTalkEvent) -> Void)? { get set }
    /// その言葉の声が端末にあるか
    func find(language: String) async -> Bool
    /// 頭から読む（前の分は止める）。返すのは、曲に重ねて読むか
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

    /// 読む前の音の場
    private struct Scene {
        let category: AVAudioSession.Category
        let mode: AVAudioSession.Mode
        let options: AVAudioSession.CategoryOptions
    }

    private var synthesizer: AVSpeechSynthesizer?
    private var voiceId: String?
    private var queue: [AVSpeechUtterance] = []
    /// 止めた分。遅れて届く取り消しの知らせを、次に読む分と取り違えないよう、次に止めるまで持っておく
    private var stopped: [AVSpeechUtterance] = []
    /// 場を変えたときだけ持つ（返し終えたら nil）
    private var before: Scene?
    private var giveBack: Task<Void, Never>?

    private var music: MusicPreviewPlayer { .shared }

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
        let overMusic = music.isSounding || AVAudioSession.sharedInstance().isOtherAudioPlaying
        openSession()
        let synthesizer = self.synthesizer ?? makeSynthesizer()
        let voice = voiceId.flatMap { AVSpeechSynthesisVoice(identifier: $0) }
        queue = lines.map { line in
            let utterance = AVSpeechUtterance(string: line)
            utterance.voice = voice
            utterance.postUtteranceDelay = Self.pause
            return utterance
        }
        // 読んでいる途中で画面が自動で消えると、アプリが裏に回って声が切れる
        UIApplication.shared.isIdleTimerDisabled = true
        for utterance in queue { synthesizer.speak(utterance) }
        return overMusic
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

    private func openSession() {
        giveBack?.cancel()
        giveBack = nil
        let songOwnsSession = music.isSounding
        music.beginTalk { [weak self] in self?.onEvent?(.ended) }
        guard !songOwnsSession else { return }
        let session = AVAudioSession.sharedInstance()
        if before == nil {
            before = Scene(category: session.category, mode: session.mode, options: session.categoryOptions)
        }
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
    }

    /// 場を返す（ほかのアプリの音楽が元の大きさに戻る）。止めた直後は断られることがあるので、少し待ってから何度か
    private func closeSession() {
        music.endTalk()
        guard before != nil else { return }
        giveBack = Task { [weak self] in
            for wait in [200, 500, 1000] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard !Task.isCancelled, let self, !self.returnSession() else { return }
            }
        }
    }

    /// 返せたら true
    private func returnSession() -> Bool {
        guard let before else { return true }
        let session = AVAudioSession.sharedInstance()
        if music.isSounding {
            // 読んでいる間に曲が鳴り始めた。場は曲のものにする（`MusicPreviewPlayer.start` と同じ形）
            try? session.setCategory(.playback, mode: .default)
        } else {
            // ストーリーの動画などが使っている間は、場は返さずに形だけ戻す
            if music.activeStoryViewers == 0 {
                do { try session.setActive(false, options: .notifyOthersOnDeactivation) } catch { return false }
            }
            try? session.setCategory(before.category, mode: before.mode, options: before.options)
        }
        self.before = nil
        return true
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
