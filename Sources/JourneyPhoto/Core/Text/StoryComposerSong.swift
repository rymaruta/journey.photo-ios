import Foundation
// `ObservableObject` は Combine のもの（`MusicPreviewPlayer` と同じく明示する）
import Combine

/// ストーリーを作る画面で、付けた曲をその場で流す決まり。鳴らすのは共有の `MusicPreviewPlayer`。
///
/// - **流し始めから表示秒数ぶんを繰り返す**（見る人に流れる部分と同じ）。曲や位置を直したら流し直し、外したら止める
/// - シート、カメラ、写真選びで覆われた間と、アプリが前面にいない間は一時停止し、戻ったら続きから。覆いの間に試し聴きで回が替わっていたら、
///   流し始めから。🔴 カメラを開いても**止めない**（場を返すと他のアプリの音楽が一瞬戻り、頭から流れ直す）
/// - 文字を打つ、投票の欄、撮影地の入力は覆いに数えない
/// - 見る画面の「音を消す」の好みは使わない（作る画面には音を戻す口が無い）。マナーモードでも鳴る
/// - 全体の再生器（`MiniPlayerBar`）には出さない（`song: nil` で鳴らす）
/// - 試聴の URL が無い、配信元が試聴のホストでない曲は黙って鳴らさない（`StoryPlayback.isAllowedPreview`）
enum StoryComposerSong {

    /// 鳴らす中身（どの曲を・どこから・何秒ぶん）。変わったら流し直す
    struct Cue: Equatable {
        let url: URL
        let start: Double
        let length: Double
    }

    /// 付けた曲から鳴らす中身を作る。鳴らせない曲なら nil
    static func cue(song: Photo.Song?, durationSec: Int) -> Cue? {
        guard let song, let url = song.previewURL, StoryPlayback.isAllowedPreview(url) else { return nil }
        let window = durationSec
        let start = song.fitting(window: window).startSec ?? 0
        return Cue(url: url, start: Double(start), length: Double(window))
    }

    enum Action: Equatable {
        case none
        /// 頭（流し始め）から鳴らす
        case play(Cue)
        case pause
        case resume
        /// 自分の鳴らした曲を止める
        case stop
    }

    /// - Parameters:
    ///   - cue: いま付いている曲（鳴らせなければ nil）
    ///   - played: この画面が最後に鳴らした中身
    ///   - owns: いま鳴っているのがこの画面の鳴らした回か（`MusicPreviewPlayer.session`）
    ///   - paused: 再生器が一時停止中か
    ///   - held: 覆われている・前面にいない（鳴らさない）
    static func action(cue: Cue?, played: Cue?, owns: Bool, paused: Bool, held: Bool) -> Action {
        guard let cue else { return owns ? .stop : .none }
        if held { return owns && !paused ? .pause : .none }
        if !owns || played != cue { return .play(cue) }
        return paused ? .resume : .none
    }

    /// この画面が鳴らした回を持つ係（作る画面の `@StateObject`）。**画面が消えたら（どの道で閉じても）自分の回を止める**
    /// ——カメラを開いている間は onDisappear で止めないので、そのまま外から閉じられても鳴り残らないように
    ///
    /// 2026-11-25（Swift 6）: 全体の再生器（メインアクタ）を触るのでメインアクタに置く
    @MainActor
    final class Owner: ObservableObject {
        /// この画面が鳴らした回（`MusicPreviewPlayer.session`）と中身
        private(set) var session: Int?
        private(set) var played: Cue?
        private let player: MusicPreviewPlayer

        init(player: MusicPreviewPlayer = .shared) { self.player = player }

        /// 消えるときは `stop()` と同じく、自分の回だけ止める。deinit はアクタに属さないので、
        /// メインスレッドならその場で、ほかの糸ならメインアクタへ渡して止める（2026-11-25 Swift 6）
        deinit {
            let player = player
            let session = session
            let stopMine: @MainActor @Sendable () -> Void = {
                guard session != nil, session == player.session, player.playingURL != nil else { return }
                player.stop()
            }
            if Thread.isMainThread {
                MainActor.assumeIsolated { stopMine() }
            } else {
                Task { @MainActor in stopMine() }
            }
        }

        /// いま鳴っているのがこの画面の鳴らした回か（見る画面の `ownsSong` と同じ見分け）
        var owns: Bool {
            session != nil && session == player.session && player.playingURL != nil
        }

        /// 開いたとき: **ほかで鳴っている曲（マイページの BGM の試聴など）は止める**（見る画面と同じ・
        /// Web の `stopGlobalMusic`）。全体の再生器はこのシートに覆われて止める口が無く、付けた曲と重なる。
        /// 自分の回（カメラから戻った）は止めない
        func stopOthers() {
            if !owns, player.playingURL != nil { player.stop() }
        }

        /// 流し始めから表示秒数ぶんを繰り返す。`song` は渡さない——全体の再生器（`MiniPlayerBar`）に出さない
        func play(_ cue: Cue) {
            session = player.play(cue.url, song: nil, loops: true, from: cue.start, length: cue.length)
            played = cue
        }

        /// **自分が鳴らした曲だけ止める**（見る画面の `stopSong` と同じ）
        func stop() {
            defer {
                session = nil
                played = nil
            }
            guard owns else { return }
            player.stop()
        }
    }
}
