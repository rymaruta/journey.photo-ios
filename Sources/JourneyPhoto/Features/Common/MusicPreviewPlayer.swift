import Foundation
// `ObservableObject` と `@Published` は Combine のもの。SwiftUI を読む
// ファイルは再輸出で使えるが、ここは読んでいないので明示する
import Combine
import AVFoundation
import UIKit

/// 曲の試聴（30秒）。
///
/// **1つだけ鳴らす。** 画面を送るたびに増えると重なって鳴る。
/// アプリ全体で1つのプレイヤーを使い回す。
///
/// **メインアクタに置く**（2026-11-25 判断・Swift 6）。触るのは画面からだけで、前から常にメインスレッドで動いていた。
/// 前は `@ObservedObject private var player = MusicPreviewPlayer.shared` という View のプロパティの初期値から
/// 触れなくなるので付けていなかったが、Swift 6 では画面（`View`）の初期値もメインアクタの上で作られるので触れる。
/// OS の知らせ（`queue: .main`）の受け手は、メインスレッドで呼ばれるので `MainActor.assumeIsolated` で中に入る
@MainActor
final class MusicPreviewPlayer: ObservableObject {

    static let shared = MusicPreviewPlayer()

    // **2026-10-28 判断（owner「音楽再生しながらスクロールすると重い」）: 変わったときだけ書く（`update`）。**
    // `@Published` は同じ値を入れ直しても知らせを出し、見ている画面（下の再生器・マイページの BGM・
    // 写真の曲の行・曲選び）が全部描き直される。鳴っている最中の `resume()`・何も鳴っていない
    // ときの `stop()`・同じ曲の鳴らし直しで、変わっていない値を毎回入れ直していた。
    // 書いた回数は `publishCount`（テスト用）で数える
    @Published private(set) var playingURL: URL? { didSet { publishCount += 1 } }
    /// いま鳴っている曲。**画面をまたいで操作するために要る**
    /// （`MiniPlayerBar` が題と絵を出す）。URL だけでは何の曲か分からない
    @Published private(set) var playingSong: Photo.Song? { didSet { publishCount += 1 } }
    /// どの画面で鳴らしたか。**曲選びで鳴らした曲は全体のバーに出さない**
    /// （`SongPickerText.showsBar`）。止めたら nil
    @Published private(set) var origin: PlaybackOrigin? { didSet { publishCount += 1 } }

    /// 一時停止中か。**止めた（stop）とは別。** 一時停止の間も `playingURL` は
    /// 残るので、これを見ないと他の画面の ▶ が「再生中」のままになる
    @Published private(set) var isPaused = false { didSet { publishCount += 1 } }
    /// 鳴らし始めるたびに増える番号。**「自分が鳴らした曲か」を URL ではなく
    /// これで見分ける**——同じ曲を別の画面が鳴らし直したとき、前の画面の後始末が
    /// 新しい方を止めないように。
    ///
    /// **`@Published` にする**（2026-10-28）——同じ曲・同じ画面から鳴らし直すと、ほかの値は
    /// 変わらないので知らせが出ない。「自分が鳴らした回か」を見ている画面（`SongStartSheet`）の
    /// ▶ ⏸ が古いままにならないよう、回が進んだことだけは知らせる（鳴らし直し1回に1つ）
    @Published private(set) var session = 0 { didSet { publishCount += 1 } }

    /// 見張っている値を書いた回数（＝見ている画面へ「変わった」を知らせた回数。テスト用に読める）
    private(set) var publishCount = 0

    /// 試聴の読み込みの状態（2026-11-12・曲の流し始めの「読み込み中」「流せない」）
    enum PreviewLoad: Equatable {
        /// 鳴らしていない・まだ分からない
        case idle
        /// 鳴らそうとしているが、まだ音が出ていない
        case loading
        /// 音が出ている
        case ready
        /// 項目の読み込みに失敗した（圏外・URL が開けない）
        case failed
    }

    /// 鳴らしている項目の読み込みの状態。**項目の `status` と `timeControlStatus` を見張って入れる**（KVO・`start`）。
    /// 2026-11-12 判断（確かめ役の指摘）: 以前は曲の流し始めが `currentItem?.status` を直に読んでいたが、どちらの値も
    /// 見張っておらず、変わっても知らせが出ない——圏外で開くと「読み込み中」のまま描き直されなかった
    /// （`TimelineView` も鳴っている間しか回さない）。変わったときだけ書く。**`publishCount` には数えない**
    /// （鳴らし直しで知らせる回数の試験は、この値と関わりなく今までどおり）
    @Published private(set) var previewLoad: PreviewLoad = .idle
    /// 読み込みの状態の見張り（鳴らし直す・止めるたびに外す）
    private var loadObservations: [NSKeyValueObservation] = []

    /// 読み込みの状態を決める（画面を持たない・単体テスト用）。失敗が先、次に待っているか
    nonisolated static func previewLoad(itemFailed: Bool, waiting: Bool, playing: Bool) -> PreviewLoad {
        if itemFailed { return .failed }
        guard playing else { return .idle }
        return waiting ? .loading : .ready
    }

    /// 見張りから呼ぶ。**いま鳴らしている再生器の知らせだけ**受ける（前の曲の遅れた知らせで上書きしない）。
    /// 音の場の準備を待っている間も「まだ音が出ていない」に数える
    func noteLoad(itemFailed: Bool, waiting: Bool, from source: AVPlayer?) {
        guard source == nil || source === player else { return }
        let next = Self.previewLoad(itemFailed: itemFailed, waiting: waiting || sceneState.isPreparing,
                                    playing: playingURL != nil)
        if previewLoad != next { previewLoad = next }
    }

    /// 値が変わったときだけ書く（同じ値なら知らせを出さない）
    private func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<MusicPreviewPlayer, Value>,
                                          _ value: Value) {
        guard self[keyPath: keyPath] != value else { return }
        self[keyPath: keyPath] = value
    }

    private var player: AVPlayer?

    /// 曲を鳴らす前に、音の場（`AudioScene`）が用意できているか（2026-12-28・1.6.33）
    private enum SceneState {
        /// 待つものは無い（鳴らしてよい）
        case ready
        /// 返事を待っている。**印（`playingURL`）は押した瞬間に変え、音は返事が来てから出す**
        case preparing(AudioClaim)
        /// 待っている間に電話が来た、イヤホンが外れた、裏に回ったので取りやめた。次に鳴らすときに頼み直す
        case dropped

        var isPreparing: Bool { claim != nil }
        var claim: AudioClaim? {
            if case .preparing(let claim) = self { return claim }
            return nil
        }
    }
    private var sceneState = SceneState.ready
    private let scene: AudioScene
    /// 音を出し始めた回数（テスト用に読める。準備を待っている間に音が出ていないことを見る）
    private(set) var soundStarts = 0

    /// 場を返す予約。**鳴らし直したら取り消す**——止めた直後（200ms 以内）に
    /// 次の曲を鳴らすと、遅れて届いた「返す」が新しい曲を止めていた
    private var deactivateTask: Task<Void, Never>?
    /// 鳴り終わり・途中で途切れたときの見張り。**外さないと積み上がる**
    private var endObservers: [NSObjectProtocol] = []
    /// 開始位置の頭出しの見張り（`startSeeker`）と、それを付けたプレイヤー
    private var startSeeker: (player: AVPlayer, token: Any)?

    /// 音の中断（電話・Siri）の見張り。アプリ全体で1つなので外さない
    private var interruptionObserver: NSObjectProtocol?
    /// 音の出口の変化の見張り(イヤホン・Bluetooth の切断)。アプリ全体で1つなので外さない
    private var routeChangeObserver: NSObjectProtocol?
    /// アプリが裏に回った見張り。アプリ全体で1つなので外さない
    private var backgroundObserver: NSObjectProtocol?

    /// アプリは `shared` だけを使う（作るのは、場の口を差し替えた試験だけ）
    init(scene: AudioScene = .shared) {
        self.scene = scene
        // 🔴 **中断されたら「一時停止」に揃える。** OS はプレイヤーを止めるが、
        // こちらの状態は「再生中」のまま残り、無音なのにミニプレイヤーと ▶ が
        // 再生中の表示のまま・▶ を2回押さないと鳴らなかった
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = note.userInfo?["AVAudioSessionInterruptionTypeKey"] as? UInt
            // 1 = 始まり（`AVAudioSession.InterruptionType.began`）
            guard type == 1 else { return }
            MainActor.assumeIsolated { self?.audioCut() }
        }
        // 🔴 **イヤホン・Bluetooth が外れたら「一時停止」に揃える**(2026-11-07)。OS はプレイヤーを止めるが、
        // 中断の通知(上)は来ないので、こちらの状態は「再生中」のまま残っていた(無音なのに ▶ が再生中の表示)
        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?["AVAudioSessionRouteChangeReasonKey"] as? UInt
            MainActor.assumeIsolated {
                guard Self.pausesOnRouteChange(reason: reason) else { return }
                self?.audioCut()
            }
        }
        // 準備を待っている間に裏へ回ったら、鳴らさずに一時停止に揃える（裏で場を取ったり、鳴り出したりしない）。
        // もう鳴っている曲は OS に任せる（前からの動き）
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.sceneState.isPreparing else { return }
                self.markInterrupted()
            }
        }
    }

    /// 音の出口の変化で止めるか。**2 = 前の出口が無くなった**(`AVAudioSession.RouteChangeReason.oldDeviceUnavailable`・
    /// イヤホンを抜いた・Bluetooth が切れた)だけ。新しい出口がつながった・カテゴリの変更などでは止めない
    nonisolated static func pausesOnRouteChange(reason: UInt?) -> Bool {
        reason == 2
    }

    /// 音が途切れた（電話や別の音の中断、イヤホンが外れた）: 曲は一時停止に揃え、「見どころを聞く」は止める
    private func audioCut() {
        markInterrupted()
        talkCut?()
    }

    /// 中断された（`interruptionNotification` の始まり）。鳴っていれば一時停止の扱いにする。
    /// 場の準備を待っていたら取りやめる（電話の最中に場を取りに行かない）
    func markInterrupted() {
        if let claim = sceneState.claim {
            claim.close()
            sceneState = .dropped
        }
        guard playingURL != nil, !isPaused else { return }
        player?.pause()
        update(\.isPaused, true)
    }

    // deinit は置かない（2026-11-25 Swift 6）。アプリが使うのは `shared` の1つだけで、終わりまで消えない。
    // deinit はアクタに属さず、知らせの受け手の控え（`endObservers`）に触れない

    private func removeEndObserver() {
        for observer in endObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        endObservers = []
        for observation in loadObservations { observation.invalidate() }
        loadObservations = []
        removeStartSeeker()
    }

    private func removeStartSeeker() {
        if let seeker = startSeeker { seeker.player.removeTimeObserver(seeker.token) }
        startSeeker = nil
    }

    func isPlaying(_ url: URL?) -> Bool {
        guard let url else { return false }
        return playingURL == url && !isPaused
    }

    /// 試聴の長さ（秒）。曲の長さがまだ読めないときの分母
    nonisolated static let previewSeconds: Double = 30

    /// 試聴の進み（0〜1）。**`@Published` にしない**——毎フレーム publish すると、
    /// この再生器を見ている画面（マイページ全体・ミニプレイヤー）が毎回描き直される。
    /// 見たい行が `TimelineView` の中で自分から読みに来る（`ProfileBgmLine`）。
    /// その曲が鳴っていない（止めた・一時停止・別の曲）ときは 0
    /// `from` は流し始め（秒）。進みは流し始めから試聴の終わりまでで数える（マイページの曲・2026-12-16）
    func previewProgress(for url: URL?, from start: Double = 0) -> Double {
        guard isPlaying(url), let player else { return 0 }
        return Self.previewProgress(current: player.currentTime().seconds,
                                    duration: player.currentItem?.duration.seconds, from: start)
    }

    /// 試聴のいまの位置（秒）。その曲が鳴っていなければ nil。進みと同じく知らせ（publish）にはしない
    /// （曲の流し始めの帯が `TimelineView` の中で読みに来る・2026-11-12）
    func previewTime(for url: URL?) -> Double? {
        guard isPlaying(url), let player else { return nil }
        let seconds = player.currentTime().seconds
        return seconds.isFinite ? max(0, seconds) : nil
    }

    /// 進みの計算（画面を持たない・単体テスト用）。いつも 0〜1 に収める。
    /// 長さが読めない（nil・NaN・無限・0 以下）なら 30 秒で割る。今の位置が NaN なら 0。
    /// `from`（流し始め）があれば、流し始めを 0・試聴の終わりを 1 として数える
    nonisolated static func previewProgress(current: Double, duration: Double?, from start: Double = 0) -> Double {
        guard current.isFinite, current > 0 else { return 0 }
        var total = previewSeconds
        if let duration, duration.isFinite, duration > 0 { total = duration }
        let begin = start.isFinite ? min(max(0, start), total) : 0
        guard total > begin else { return 1 }
        return min(1, max(0, (current - begin) / (total - begin)))
    }

    /// `from` は鳴らし始める位置（秒・マイページの曲の流し始め）
    func toggle(_ url: URL?, song: Photo.Song? = nil, from startSeconds: Double = 0, origin: PlaybackOrigin = .app) {
        guard let url else { return }
        // **鳴っているときだけ止める。** 一時停止中の同じ曲は ▶ を出しているので、
        // 押したら鳴らす（止めると、▶ を押したのに何も起きない）
        if isPlaying(url) {
            stop()
            return
        }
        start(url, song: song, origin: origin, from: startSeconds)
    }

    /// 頭から鳴らす（鳴っていても頭出しし直す）。ストーリーの曲に使う——
    /// **同じ曲のストーリーが2本続いても、2本目は頭から**（Web の `itemChanged` と同じ）。
    /// `loops` なら鳴り終わっても止めずに頭から繰り返す（Web の `onEnded`）。
    /// 戻り値は `session`（後始末で「自分の曲か」を見分ける）
    /// `from` は鳴らし始める位置（秒）。繰り返すときもそこへ戻る（Web と同じ）
    /// `length` は繰り返す幅（秒）。`loops` のとき、`from` から `length` 秒鳴ったら `from` へ戻る
    /// （ストーリーを作る画面で、表示秒数ぶんだけを繰り返す・2026-10-29 判断）。nil なら試聴の終わりまで。
    /// 幅の終わりは項目の終わり（`forwardPlaybackEndTime`）にする——そこで鳴り終わりの知らせが来て、
    /// 下の「流し始めへ戻す」がそのまま繰り返す（時刻を見張って戻すより、ずれも手間も無い）
    @discardableResult
    func play(_ url: URL?, song: Photo.Song? = nil, loops: Bool = false, from startSeconds: Double = 0,
              length: Double? = nil, origin: PlaybackOrigin = .app) -> Int {
        guard let url else { return session }
        start(url, song: song, loops: loops, origin: origin, from: startSeconds, length: length)
        return session
    }

    /// 繰り返す幅の終わり（秒）。繰り返さない・幅が無い・0 以下なら nil（試聴の終わりまで）
    nonisolated static func loopEnd(loops: Bool, start: Double, length: Double?) -> Double? {
        guard loops, let length, length > 0, length.isFinite else { return nil }
        return max(0, start) + length
    }

    /// 止めずに一時停止する（場は返さない。すぐ `resume()` するため）
    func pause() {
        guard player != nil else { return }
        player?.pause()
        update(\.isPaused, true)
    }

    /// `pause()` の続きから鳴らす。鳴らしていなければ何もしない。
    /// 場の準備を待っている間は印だけ変え、音は準備ができたときに出す
    func resume() {
        guard player != nil else { return }
        update(\.isPaused, false)
        switch sceneState {
        case .ready:
            // 声が終わったあとの「返す」が列に残っていたら、この曲を止めないように取りやめる
            scene.keep()
            // もう始まっている「返す」は止められない。済んでから場を取り直して鳴らす
            if scene.isReleasing { prepareScene() } else { sound() }
        case .preparing: break
        case .dropped: prepareScene()
        }
    }

    // MARK: 音の場の準備（`AudioScene`）

    private func sound() {
        player?.play()
        soundStarts += 1
    }

    /// 場を頼む。返事が来たら音を出す
    private func prepareScene() {
        let mine = session
        sceneState = .preparing(scene.prepare(.song) { [weak self] outcome in self?.sceneAnswered(outcome, for: mine) })
    }

    /// 場の返事。**いまの回が待っていた返事だけ**受ける（止めたあと、別の曲に替わったあとの返事では鳴らさない）
    private func sceneAnswered(_ outcome: AudioScene.Outcome, for asked: Int) {
        guard asked == session, sceneState.isPreparing, player != nil else { return }
        sceneState = .ready
        switch outcome {
        case .ready:
            if !isPaused { sound() }
        case .failed:
            // 取れない、返事が来ない: 「再生中」の印だけを残さない。もう一度押せば頼み直す
            stop()
        }
    }

    /// 曲の音が出ているか（一時停止は含めない）
    var isSounding: Bool { playingURL != nil && !isPaused }

    // MARK: 「見どころを聞く」の声（`SpotTalkReader`・2026-12-22）

    /// 声で読んでいる間の曲の大きさ。**止めずに小さくする**（同じアプリの音には `.duckOthers` が効かないので、ここで下げる）
    nonisolated static let talkVolume: Float = 0.2
    /// 声で読んでいる間だけ持つ札（場を返さない印を兼ねる・`storyViewers`）
    private var talkToken: UUID?
    /// 音が途切れたときに、読むのを止めてもらう
    private var talkCut: (() -> Void)?

    /// いまの曲の音の大きさ（テスト用に読める）。鳴らしていなければ nil
    var songVolume: Float? { player?.volume }
    /// 消音しているか（テスト用に読める）。鳴らしていなければ nil
    var isMuted: Bool? { player?.isMuted }

    /// 声で読み始める。曲を小さくし、**曲が先に終わっても場を返さない**（返すと声まで切れる）
    func beginTalk(onCut: @escaping () -> Void) {
        let token = talkToken ?? UUID()
        talkToken = token
        talkCut = onCut
        beginStoryViewing(token)
        player?.volume = Self.talkVolume
    }

    /// 声で読み終えた。曲の大きさを戻す（曲がもう終わっていれば、待たせていた場をここで返す）
    func endTalk() {
        guard let token = talkToken else { return }
        talkToken = nil
        talkCut = nil
        player?.volume = 1
        endStoryViewing(token)
    }

    /// 消音。**止めない**——消音を解いたとき、映像と同じ位置で鳴っていてほしい
    func setMuted(_ muted: Bool) {
        player?.isMuted = muted
    }

    private func start(_ url: URL, song: Photo.Song?, loops: Bool = false,
                       origin: PlaybackOrigin = .app, from startSeconds: Double = 0, length: Double? = nil) {
        let startTime = CMTime(seconds: max(0, startSeconds), preferredTimescale: 600)
        cancelRelease()
        session += 1
        update(\.isPaused, false)
        // 前の曲の準備がまだ始まっていなければ、飛ばす（続けて押したとき、列に溜めない）
        sceneState.claim?.close()
        prepareScene()

        let player = AVPlayer(url: url)
        if talkToken != nil { player.volume = Self.talkVolume }
        self.player = player
        update(\.playingURL, url)
        update(\.playingSong, song)
        update(\.origin, origin)
        // **30秒で鳴り終わったら自分で止める。**
        //
        // 見張らないと (1) ボタンが「一時停止」のまま固まる
        // (2) 奪った場を返さないので、**他のアプリの音楽が
        // 二度と戻らない**——止めるつもりで押した人しか回復できない
        removeEndObserver()
        // 読み込みの状態を見張る（2026-11-12）。項目の失敗（圏外）は鳴り終わり・失敗の知らせでは来ないので、
        // `status` を直に見張る。待っている間（`timeControlStatus`）も同じ
        let reportLoad: @Sendable (AVPlayer) -> Void = { [weak self] observed in
            let failed = observed.currentItem?.status == .failed
            let waiting = observed.timeControlStatus == .waitingToPlayAtSpecifiedRate
            let owner = self  // 弱い参照は1度読んでから渡す（2026-11-25 Swift 6）
            DispatchQueue.main.async { owner?.noteLoad(itemFailed: failed, waiting: waiting, from: observed) }
        }
        loadObservations = [
            player.observe(\.currentItem?.status, options: [.initial, .new]) { observed, _ in reportLoad(observed) },
            player.observe(\.timeControlStatus, options: [.initial, .new]) { observed, _ in reportLoad(observed) },
        ]
        endObservers.append(NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self, weak player] _ in
            if loops, let player {
                player.seek(to: startTime)
                player.play()
            } else {
                MainActor.assumeIsolated { self?.stop() }
            }
        })
        // **途中で再生に失敗したときも止める。** そのときは
        // 鳴り終わりの知らせは来ないので、ボタンが「一時停止」のまま固まり、
        // 奪った場も返さない＝他のアプリの音楽が戻らない。
        // ループ中でも鳴らし直さない（同じ理由でまた落ちるだけ）。
        // ⚠️ 回線が細って止まる（stalled）・読み込みの時点で失敗する（status .failed）
        // はこの知らせを出さないので、ここでは拾えない（実機で未確認）
        endObservers.append(NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        })
        if startSeconds > 0 {
            // 🔴 **読み込む前の頭出しは捨てられることがある**（Web の `seekWhenReady` と同じ心配）。
            // すぐ頭出ししたうえで、鳴り始めたときにまだ頭の近くなら頭出しし直す
            player.seek(to: startTime)
            let token = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
            ) { [weak self, weak player] time in
                guard let player, time.seconds > 0 else { return }
                if time.seconds < startSeconds - 1 { player.seek(to: startTime) }
                // 外すのは**このプレイヤーの見張りだけ**（間に次の曲が始まっていたら、その見張りを外さない）。
                // 弱い参照は1度読んでから渡す（つかんだ変数を別の糸で読まない・2026-11-25 Swift 6）
                let owner = self
                DispatchQueue.main.async {
                    guard let self = owner, self.startSeeker?.player === player else { return }
                    self.removeStartSeeker()
                }
            }
            startSeeker = (player, token)
        }
        if let end = Self.loopEnd(loops: loops, start: startSeconds, length: length) {
            // 幅の終わりを項目の終わりにする。来たら鳴り終わりの知らせ → 上で流し始めへ戻す。
            // 試聴が幅より短ければ、試聴の終わりで同じ知らせが来る
            player.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        }
        // 音は `sceneAnswered` で出す（場の準備ができてから）
    }

    /// 止める。`releaseSession` が false なら場は返さない——ストーリーの中で
    /// 曲の無い1本に移るとき、場を返すと**その1本の動画の音まで切れる**
    func stop(releaseSession: Bool = true) {
        removeEndObserver()
        let waiting = sceneState.claim
        sceneState = .ready
        player?.pause()
        player = nil
        update(\.playingURL, nil)
        update(\.playingSong, nil)
        update(\.origin, nil)
        update(\.isPaused, false)
        if previewLoad != .idle { previewLoad = .idle }
        // 返さないときは、頼んだ準備をそのまま済ませる（ストーリーの次の動画が、その場で鳴る）
        guard releaseSession else { return }
        if activeStoryViewers == 0 { waiting?.close() }
        scheduleRelease()
    }

    /// 開いているストーリーの閲覧画面（画面ごとの札）。**1つでも開いている間は
    /// 場を返さない**——閲覧画面の動画も同じ場で鳴っているので、返すとその音が切れる。
    /// 返すのは最後の1つが閉じたとき（`endStoryViewing`）。
    ///
    /// **数ではなく札の集合で持つ。** onAppear が2回来ても同じ札なので増えず、
    /// 対の無い onDisappear は何も抜かない——数だと一度ずれたら永久に場を返さない
    /// （他のアプリの音楽が戻らない）。作り直しで新旧が前後しても札が別なので崩れない。
    /// 「見どころを聞く」の声も、読んでいる間は同じ札を持つ（`beginTalk`）
    private var storyViewers: Set<UUID> = []
    var activeStoryViewers: Int { storyViewers.count }

    /// 鳴らしている項目（テスト用に読める。途切れた知らせを送る相手）
    var currentItem: AVPlayerItem? { player?.currentItem }

    /// 返す予約が残っているか（テスト用に読める）
    var hasPendingRelease: Bool { deactivateTask != nil }

    func beginStoryViewing(_ token: UUID) {
        storyViewers.insert(token)
        // 直前に止めた曲の予約が、この画面の動画の音を切らないように
        cancelRelease()
    }

    /// 返す予約を取り消す。待っている間の分も、列に並んでまだ始まっていない分も
    private func cancelRelease() {
        deactivateTask?.cancel()
        deactivateTask = nil
        scene.keep()
    }

    /// **曲を鳴らしたかは見ない。** 閲覧画面の動画（`StoryMedia`）はこの再生器を
    /// 通らずに場を有効にするので、曲を鳴らしていなくても返す（有効でない場を
    /// 返しても害は無い）
    func endStoryViewing(_ token: UUID) {
        storyViewers.remove(token)
        guard storyViewers.isEmpty, player == nil else { return }
        scheduleRelease()
    }

    private func scheduleRelease() {
        // **止めたら場を返す。** 返さないと、止めたあとも他のアプリの
        // 音楽が戻らない（奪ったまま）。
        //
        // **少し待ってから返す。** 止めた直後は `isBusy` で断られることがある
        // 閲覧画面が開いている間は返さない（閉じたときに返す）
        guard activeStoryViewers == 0 else { return }
        deactivateTask?.cancel()
        deactivateTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            // 待つ間に鳴らし直した・閲覧画面が開いたなら、取り消されている（`cancelRelease`）
            guard !Task.isCancelled, let scene = self?.scene else { return }
            // 返せなかった（isBusy など）ときは、次に止めたとき・閲覧画面を閉じたときに返し直す
            _ = await scene.giveBack(.release)
            guard !Task.isCancelled else { return }
            self?.deactivateTask = nil
        }
    }
}
