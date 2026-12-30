import Foundation

/// ストーリー閲覧の決まりごと。**Web の `StoryViewer.tsx` と同じ約束。**
///
/// 画面（`StoryViewerView`）はここの答えを描くだけにして、
/// 決まりは Linux の `swift test` で縛る。
///
/// 守っているのは「**動いていないものを動いているふりで描かない**」:
///
/// - 写真は投稿者が選んだ秒数（`durationSec`・3〜15）で実際に送り、
///   その経過だけをバーに塗る
/// - 動画は**再生器が知らせた位置**（`VideoProgress`）で塗る。まだ知らせが無い間
///   （読み込み中・長さが分からない）は塗らず、区切りで「何枚目か」だけ分かるようにする
enum StoryPlayback {

    // MARK: - 表示秒数

    /// 写真1枚の表示秒数。**Web の `storyDurationMs` と同じ丸め**
    /// （無ければ 5・3〜15 に収める）。サーバーも同じ範囲に丸めて保存する
    /// （`stories.ts`）が、古い行や手で書かれた値が来ても画面で壊れないように
    /// こちらでももう一度収める。
    static func duration(seconds: Int?) -> TimeInterval {
        guard let seconds else { return TimeInterval(StoryService.defaultDurationSec) }
        let range = StoryService.durationRange
        return TimeInterval(min(range.upperBound, max(range.lowerBound, seconds)))
    }

    // MARK: - 進行バー

    /// 区切りごとの塗り（0〜1）。**`nil` は「今ここだが経過は描けない」**
    /// ——位置の知らせがまだ無い動画の区切りがこれ。前は満・後は空。
    ///
    /// - Parameter videoFraction: 動画の位置（0〜1）。再生器が知らせた位置から
    ///   `VideoProgress.fraction(at:)` で出したもの。**nil なら動画は塗らない**
    static func segmentFills(count: Int, current: Int, elapsed: TimeInterval,
                             duration: TimeInterval, isVideo: Bool,
                             videoFraction: Double? = nil) -> [Double?] {
        guard count > 0 else { return [] }
        return (0..<count).map { index in
            if index < current { return 1.0 }
            if index > current { return 0.0 }
            if isVideo { return videoFraction.map { min(1.0, max(0.0, $0)) } }
            guard duration > 0 else { return 0.0 }
            return min(1.0, max(0.0, elapsed / duration))
        }
    }

    // MARK: - 時間を進める

    /// 動画の位置。**再生器が知らせた位置と、その時刻**だけを持ち、間は時刻から伸ばす
    /// （写真の `Clock` と同じ考え方——知らせの間隔で伸ばすと、知らせの遅れで止まって見える）。
    ///
    /// 知らせは 0.5 秒ごとに来るが、**画面の状態を書き換えるのは `needsUpdate` が真のときだけ**
    /// （再生・停止が替わった・長さが替わった・伸ばした位置と実際が `maxDrift` 以上ずれた）。
    /// 毎回書くと、閲覧画面の全体を1秒に2回描き直す
    struct VideoProgress: Equatable {
        /// 知らせが来た時点の位置（秒）
        var seconds: Double
        /// 動画の長さ（秒）。0 以下・無限は「分からない」
        var duration: Double
        /// 知らせが来た時刻
        var at: Date
        /// 再生中か（止めている・読み込み中なら伸ばさない）
        var playing: Bool

        /// 伸ばした位置と実際のずれを、これ以上なら書き直す（秒）
        static let maxDrift: Double = 0.3

        var hasDuration: Bool { duration.isFinite && duration > 0 }

        /// `now` の時点の位置（秒）。**長さを超えない・負にしない**
        func seconds(at now: Date) -> Double {
            let moved = playing ? max(0, now.timeIntervalSince(at)) : 0
            let raw = seconds + moved
            return hasDuration ? min(duration, max(0, raw)) : max(0, raw)
        }

        /// `now` の時点の割合（0〜1）。長さが分からなければ nil（塗らない）
        func fraction(at now: Date) -> Double? {
            guard hasDuration else { return nil }
            return seconds(at: now) / duration
        }

        /// 新しい知らせで画面を書き直すか
        static func needsUpdate(from old: VideoProgress?, to new: VideoProgress) -> Bool {
            guard let old else { return true }
            if old.playing != new.playing { return true }
            // 長さが分からない（NaN）同士は同じとみなす——`NaN != NaN` は真なので、読み込み前は
            // 毎回書き直していた
            if old.hasDuration != new.hasDuration { return true }
            if new.hasDuration, old.duration != new.duration { return true }
            return abs(old.seconds(at: new.at) - new.seconds) >= maxDrift
        }
    }

    /// 写真1枚の時計。**「いつから動いているか」だけを持ち、経過はその場で計算する。**
    ///
    /// 以前は 50ms ごとに `elapsed` を書き換え、刻みの間を同じ長さの線のアニメーションで
    /// つないでいた。`Task.sleep` は遅れて起きることがあり、遅れるとアニメーションが先に
    /// 終わって**バーが一瞬止まってから動く**（owner「もっと進捗バー滑らかにしたい」
    /// 2026-09-29）。さらに書き換えのたびに閲覧画面の全体を1秒に20回描き直していた。
    /// いまは状態が変わるのは**動く／止まるが切り替わったときだけ**で、バーは画面の
    /// 描画（`TimelineView(.animation)`）ごとに `elapsed(at:)` を読んで伸びる
    /// （Web の `StoryViewer` が CSS アニメーション・requestAnimationFrame で解いたのと同じ考え方）
    struct Clock: Equatable {
        /// 止まっていた間までに貯まった経過
        private(set) var base: TimeInterval = 0
        /// 動き出した時刻。止まっていれば nil
        private(set) var runningSince: Date?

        var isRunning: Bool { runningSince != nil }

        /// `now` の時点の経過。`now` が動き出しより前なら動き出しの時点の値（負にしない）
        func elapsed(at now: Date) -> TimeInterval {
            base + (runningSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        }

        /// 動かす／止める。**同じ向きの2回目は何もしない**（止めた時刻・動き出した時刻を
        /// 書き直さない）。変わったら true（呼ぶ側はそのときだけ `@State` を書く）
        @discardableResult
        mutating func set(running: Bool, at now: Date) -> Bool {
            switch (running, runningSince) {
            case (true, nil):
                runningSince = now
                return true
            case (false, let since?):
                base += max(0, now.timeIntervalSince(since))
                runningSince = nil
                return true
            default:
                return false
            }
        }

        /// 動いている間の `seconds` を**無かったことにする**（`StoryPlayback.stalledSeconds`）。
        /// 止まっていれば何もしない。
        ///
        /// 🔴 **捨てるのは動いていた長さまで**（動き出しを `now` より先へずらさない）。
        /// 背面から戻る合図で先に動き出し、そのあと背面の前から眠っていた見回りが
        /// 1時間の間で起きると、1時間ぶんを捨てて**戻った後もバーが1時間止まった**
        /// （a46fed7 のレビュー）
        mutating func discard(_ seconds: TimeInterval, at now: Date) {
            guard seconds > 0, let since = runningSince else { return }
            runningSince = min(since.addingTimeInterval(seconds), now)
        }

        /// 最初から（同じ1本を頭から・別の1本へ移った）
        mutating func restart(running: Bool, at now: Date) {
            base = 0
            runningSince = running ? now : nil
        }
    }

    /// 自動送りを止める条件。**どれか1つでも立てば止まる。**
    ///
    /// `isSending` を外さない——Web が実際に踏んだ穴で、送信中に次へ送られて
    /// 「送りました」が別のストーリーの画面に出た。`mediaReady` は
    /// 「絵が出る前から秒数が減る」を防ぐ（回線が遅いと表示時間が短くなる）。
    ///
    /// `inBackground` は**アプリが前面に居ない間**（ホームへ戻った・電話・
    /// 通知センター）。見ていない時間で秒数を減らさない
    /// 動画が終わった（読めずに諦めた回も）と知らされたときにどうするか。
    enum MediaEnd: Equatable {
        /// 別の1本の知らせ（古い1本・同じ1本の2回目）。捨てる
        case ignore
        /// 止めている間（ブロックの確認・通報・返信を打っている…）。解けるまで待つ
        case hold
        case advance
    }

    /// 🔴 **止めている間は進めない・見ている1本の知らせだけ採る。** 読めない動画の
    /// 失敗は止めていても届くので、ブロックの確認を出している間に次の1本へ移り、
    /// 確認の「ブロック」が**次の投稿者**に効いていた（通報・返信の書きかけも同じ）。
    /// 失敗の通知と状態の見張りの両方が来ると、1本飛ばしてもいた
    ///
    /// **読み上げ（VoiceOver）が動いている間は進めない**（`autoAdvances`）——終わっても
    /// その1本に留まり（`.hold` で控える）、人が「次へ」の操作で送る。読み上げを切ったら
    /// 控えた終わりで進む（止めていた間と同じ。捨てるとその1本で止まったままになる）
    static func mediaEnded(storyId: String, currentId: String?, frozen: Bool,
                           voiceOver: Bool = false) -> MediaEnd {
        guard storyId == currentId else { return .ignore }
        return frozen || !autoAdvances(voiceOver: voiceOver) ? .hold : .advance
    }

    // MARK: - 読み上げ（VoiceOver）

    /// 表示時間を使い切った・動画が終わったときに**ひとりでに次へ送るか**。
    ///
    /// 読み上げを使う人は、名前と文字を読み上げ終わる前に次の1本へ送られると
    /// 何が写っていたか分からない。左右の押す場所も払いも読み上げでは使えないので、
    /// 送るのは読み上げの操作（「次へ」「前へ」）だけにする（2026-10-02）
    static func autoAdvances(voiceOver: Bool) -> Bool { !voiceOver }

    /// 写真の時計の見回りで、**いま次へ送るか**。止めている・知らせが出ている・
    /// 読み上げが動いている間は送らない
    static func timeUp(elapsed: TimeInterval, duration: TimeInterval, frozen: Bool,
                       messageShown: Bool, voiceOver: Bool) -> Bool {
        guard autoAdvances(voiceOver: voiceOver), !frozen, !messageShown else { return false }
        return elapsed >= duration
    }

    /// - Parameter draftHeld: 送っていない返信が欄に残っている（`draftHolds`）。**キーボードを閉じても
    ///   止めたまま**にする——進むと書きかけが画面から消え、送ったのか消えたのか分からなかった
    /// - Parameter findingPhoto: 「写真を見る」「写真にしました」で開く写真を探している（`PhotoOpening`）。
    ///   進むと別の1本へ移り、押したのに何も開かなかった
    static func isFrozen(pressing: Bool, paused: Bool, menuOpen: Bool, sheetOpen: Bool,
                         replyFocused: Bool, isSending: Bool, mediaReady: Bool,
                         inBackground: Bool = false, draftHeld: Bool = false, findingPhoto: Bool = false) -> Bool {
        pressing || paused || menuOpen || sheetOpen || replyFocused || isSending || !mediaReady
            || inBackground || draftHeld || findingPhoto
    }

    /// 「写真を見る」「写真にしました」で開く写真を探している間の印（2026-12-25）。
    /// **二度押しで2回探さない。探し終えたら必ず `finish` で下ろす**（下ろし忘れるとストーリーが止まったままになる）
    struct PhotoOpening: Equatable {
        private var storyId: String?

        var isFinding: Bool { storyId != nil }

        /// いま見ている1本の写真を探しているか。待ちきれずに次へ進んだ先の1本は止めない
        func isFinding(on current: String?) -> Bool { storyId != nil && storyId == current }

        /// 探し始める。もう探していれば false（何もしない）
        mutating func begin(on storyId: String) -> Bool {
            guard self.storyId == nil else { return false }
            self.storyId = storyId
            return true
        }

        /// 探し終えた。押した1本をまだ見ていて、ほかの画面が出ていなければ true（写真か、開けない知らせを出してよい）
        mutating func finish(on current: String?, otherScreenOpen: Bool) -> Bool {
            defer { storyId = nil }
            return storyId != nil && storyId == current && !otherScreenOpen
        }
    }

    /// 上に重ねた画面（会話・写真・作者のページ）を閉じたとき、この人のストーリーをもう見せないか（中でブロックした）
    static func leavesAfterSheet(ownerId: String?, blocked: Set<String>) -> Bool {
        ownerId.map(blocked.contains) ?? false
    }

    /// 返信を送り終えたあとの欄（2026-12-25）
    struct ReplySent: Equatable {
        let clearsField: Bool
        let closesKeyboard: Bool

        /// **送っている間に続きを打っていたら、文もキーボードも残す**（前は送れた時点で欄を空にし、続きごと消えていた）。
        /// 一言の候補（`fromDraft` が false）は書きかけを消さず、キーボードだけ閉じる
        init(typed: String, sent: String, fromDraft: Bool) {
            // 前後の空白だけの違いは続きと見ない（`TypingDrafts.sent` と同じ比べ方）
            let untouched = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                == sent.trimmingCharacters(in: .whitespacesAndNewlines)
            clearsField = fromDraft && untouched
            closesKeyboard = !fromDraft || untouched
        }
    }

    /// 時計の見回りの間で、**数えてよい長さの上限**。
    ///
    /// 経過は時刻から計算するので、**アプリが止まっていた時間もそのまま入る**
    /// ——ホームへ戻って帰ってくると、その瞬間に表示時間を使い切って次の1本へ
    /// 飛んでいた（2026-09-26 のバグ探し）。止まる条件（`inBackground`）で防ぐが、
    /// 前面に戻る合図より先に見回りが走ることもあるので、ここでも抑える
    /// （超えた分は `stalledSeconds` → `Clock.discard` で捨てる）。
    /// 捨てた直後は、バーが捨てた分だけ一瞬戻って見えることがある
    static let maxTickSeconds: TimeInterval = 0.25

    /// 見回りの間があいた分のうち、**数えない分**。`maxTickSeconds` を超えた分は
    /// アプリが止まっていた（背面・メインの詰まり）とみなして捨てる
    static func stalledSeconds(gap: TimeInterval) -> TimeInterval {
        max(0, gap - maxTickSeconds)
    }

    // MARK: - 前後

    /// 次の位置。**最後なら `nil`＝閉じる**（最初に戻して回し続けない）。
    static func next(after index: Int, count: Int) -> Int? {
        let candidate = index + 1
        return candidate < count ? candidate : nil
    }

    /// 先読みする**次の動画**（いまの1本より後で最初の動画）。無ければ nil。
    ///
    /// 2026-10-16: 次の1本（写真）の先読みに加えて、次の動画の再生器も1つだけ作っておく
    /// （`StoryVideoPreloader`）。いちばん近い1本だけ——並び全部の動画を読むと重い
    static func nextVideo(after index: Int, isVideo: [Bool]) -> Int? {
        guard index + 1 < isVideo.count else { return nil }
        return (index + 1..<isVideo.count).first { isVideo[$0] }
    }

    // MARK: - 読めなかった写真

    /// 写真の読み込みが片付いたあとの扱い（`RemoteImage.onSettled`）。
    ///
    /// 2026-10-16: **読めなかった写真で時計を回さない。** 以前は失敗でも `mediaReady` にして秒数を
    /// 減らし、何も出ないまま次へ送っていた。読み直しのボタンを出して待つ（右を押せば次へは行ける）。
    /// 押して読み直せるのは `RemoteImageRetry.manualLimit` 回まで——使い切ったら前と同じく進める
    /// （圏外のままで永久に固まらないように）。URL が無い1本は読み直しても同じなので、すぐ進める
    struct MediaSettle: Equatable {
        /// 時計を回してよい（絵が出た・諦めた）
        let ready: Bool
        /// 読み直しのボタンを出す
        let offersRetry: Bool
    }

    static func mediaSettled(loaded: Bool, hasURL: Bool, retriesUsed: Int) -> MediaSettle {
        if loaded { return MediaSettle(ready: true, offersRetry: false) }
        if hasURL, retriesUsed < RemoteImageRetry.manualLimit {
            return MediaSettle(ready: false, offersRetry: true)
        }
        return MediaSettle(ready: true, offersRetry: false)
    }

    // MARK: - 読み上げ

    /// 進み線の読み上げ。「4本中2本目」、**止めている間は「・止まっています」**（板 StoryViewerMenu・
    /// Paused・Reply の `aria-label`）。ハイライトも同じ「本」（2026-11-30 判断: 中身はストーリーなので、
    /// 板 HighlightPlayer の「5件中1件目」から単位をそろえた。見出しの「ストーリーハイライト 5本」・一覧の「5本」と同じ）
    static func progressLabel(count: Int, index: Int, paused: Bool, inHighlight: Bool) -> String {
        let n = index + 1
        let base = L("\(count)本中\(n)本目", "\(n) of \(count)")
        return paused ? base + L("、止まっています", ", paused") : base
    }

    // MARK: - 押したとき・読み上げの操作

    /// 押す・払う・読み上げの操作の前に**先に片づけるもの**。返信を打っている・反応の並びが
    /// 開いている間は、送らずにそれを閉じるだけ（送ると `go(to:)` が返信の書きかけを消す）
    enum TapGuard: Equatable {
        case dismissKeyboard
        case closeReactions
    }

    static func tapGuard(replyFocused: Bool, showReactions: Bool) -> TapGuard? {
        if replyFocused { return .dismissKeyboard }
        if showReactions { return .closeReactions }
        return nil
    }

    /// 右（次へ）を押した・読み上げの「次へ」。**同じ判定を通す**（読み上げの「次へ」が
    /// 返信を打っている最中に書きかけを消して送っていた・2026-10-02 のレビュー）
    enum Forward: Equatable {
        case guarded(TapGuard)
        /// 止めていたら、押すと続きから（送らない）
        case resume
        case advance
        /// 送っている間は送らない
        case none
    }

    static func forward(replyFocused: Bool, showReactions: Bool, paused: Bool, isSending: Bool) -> Forward {
        if let guarded = tapGuard(replyFocused: replyFocused, showReactions: showReactions) {
            return .guarded(guarded)
        }
        if paused { return .resume }
        return isSending ? .none : .advance
    }

    /// 読み上げの「前へ」。左タップ（`leftTap`）と同じ行き先（1つ前へ・束の先頭なら前の人、
    /// 前の人もいなければ頭から）。2026-10-22 から左タップも経過を見ないので、同じ答えになる
    static func voiceOverPrevious(index: Int, hasPreviousGroup: Bool) -> LeftTap {
        leftTap(index: index, hasPreviousGroup: hasPreviousGroup)
    }

    enum LeftTap: Equatable {
        /// 同じ1枚を最初から（最初の人の1本目で、前が無いときだけ）
        case restart
        /// 1つ前へ
        case previous(Int)
        /// 前の人へ（束の先頭で、前の人がいるとき。`StoryReel`）
        case previousGroup
    }

    /// 左タップの行き先。**いつも1つ前へ**（束の先頭なら前の人へ・Instagram と同じ）。
    ///
    /// 2026-10-22 判断（owner「インスタみたいに使いやすく」）: 以前は Web と同じく「0.8 秒を
    /// 過ぎたら今の1本の頭へ」だったが、写真は数秒で読み終わるので、左を押しても前へ戻れず
    /// 同じ1枚が頭からやり直すだけに見えた。頭から見直したいときは長押しで止めて見られる。
    /// 前が無い（最初の人の1本目）ときだけ頭から
    ///
    /// - Parameter hasPreviousGroup: 前の人がいる（人から人への並びの中で、最初の人でない）
    static func leftTap(index: Int, hasPreviousGroup: Bool = false) -> LeftTap {
        if index > 0 { return .previous(index - 1) }
        return hasPreviousGroup ? .previousGroup : .restart
    }

    /// 左の当たりの幅（画面の幅に対する割合）。**左は細く・右は広く**（Instagram と同じ 1/3）
    /// ——進むほうが多いので、真ん中あたりを押したら次へ（2026-10-22 判断。以前は半々）
    static let leftTapFraction: CGFloat = 1.0 / 3.0

    /// 頭から見直したときの終わりの控え（`pendingEnd`）と受け取った印（`endedIds`）。
    ///
    /// **控えは捨て、いまの1本の印も外す。** 知らせが出ている間に動画が終わると控えに入る。
    /// そのまま見直すと、知らせが消えたときに控えが効き、見直している途中の動画が次へ
    /// 飛ばされた。印を外すのは、見直した回の終わりをもう一度受けるため。
    /// **読めなかった動画**はもう終わりを知らせてこないので、見直しの合図を受けた側が
    /// 知らせ直す（`restartAction`）——控えを捨てても止まったままにならない
    static func afterRestart(pendingEnd: String?, endedIds: Set<String>,
                             currentId: String?) -> (pendingEnd: String?, endedIds: Set<String>) {
        var ended = endedIds
        if let currentId { ended.remove(currentId) }
        return (nil, ended)
    }

    enum RestartAction: Equatable {
        /// 0 へ戻して鳴らし直す
        case seekToStart
        /// 読めなかった動画。**終わりをもう一度知らせる**（見直しで控えが捨てられたので、
        /// 知らせないと黒い画面のまま進まない）
        case reportEnd
    }

    /// 動画が見直しの合図（`restartToken`）を受けたときにすること
    static func restartAction(mediaFailed: Bool) -> RestartAction {
        mediaFailed ? .reportEnd : .seekToStart
    }

    // MARK: - スワイプ

    /// スワイプで何をするか。
    ///
    /// **左右タップと同じ行き先に寄せる**（`leftTap` / `next`）——同じ
    /// 画面に「押すと進む」と「払うと別の動き」が並ぶと、どちらが本当かを
    /// 人が覚えられない。
    enum Swipe: Equatable {
        /// 次の1本へ（無ければ閉じる）
        case next
        /// 前の1本へ／今のを最初から（`leftTap` と同じ判断）
        case back
        /// 閉じる
        case close
        /// 上へ払った（返信欄を開く・自分の投稿なら見た人の一覧・`swipeUpAction`）
        case up
        /// 何もしない（短すぎる・斜め）
        case ignore
    }

    /// これ未満は払ったと見なさない（指の揺れ）。
    /// Apple の標準的な線（44pt＝押せるものの最小）に合わせる
    static let swipeThreshold: CGFloat = 44

    /// **縦横で迷ったら何もしない。** 斜めの払いを「次へ」と読むと、
    /// 閉じようとして進んでしまう——戻る手が無い操作ほど慎重に倒す。
    /// 縦横の差がこの倍率に満たなければ捨てる
    static let swipeDominance: CGFloat = 1.5

    /// - Parameters:
    ///   - dx: 横の移動（右が正）
    ///   - dy: 縦の移動（下が正）
    static func swipe(dx: CGFloat, dy: CGFloat) -> Swipe {
        let ax = abs(dx), ay = abs(dy)
        // **上へ払うと返信欄を開く**（2026-10-22 判断・Instagram と同じ。以前は何もしなかった）。
        // 何が開くかは `swipeUpAction` が決める
        if ay > ax * swipeDominance {
            if dy >= swipeThreshold { return .close }
            return dy <= -swipeThreshold ? .up : .ignore
        }
        if ax > ay * swipeDominance, ax >= swipeThreshold {
            // **払った向きと進む向きを合わせる。** 左へ払う＝次（紙をめくる向き）
            return dx < 0 ? .next : .back
        }
        return .ignore
    }

    /// 上へ払ったときに開くもの
    enum SwipeUp: Equatable {
        /// 返信欄に入る（キーボードを出す）
        case reply
        /// 自分の投稿の「見た人」の一覧（足元の反応の札と同じ）
        case insights
        /// ♡ の長押しの並びが開いていた。**閉じるだけ**（並びが ♡ の上に残ったまま返信欄が開かない）
        case closeReactions
        /// 何もしない
        case none
    }

    /// 上へ払ったとき。**人の投稿は返信欄、自分の投稿は見た人の一覧**（Instagram と同じ）。
    /// 返信を受けない投稿・期限切れの自分の投稿（見た人の記録が無い）・ハイライトの中
    /// （足元に返信欄も見た人の札も無い）は何もしない——足元に無い物を払いで開かない
    static func swipeUpAction(isMine: Bool, acceptsReplies: Bool, expired: Bool, inHighlight: Bool,
                              reactionsOpen: Bool = false) -> SwipeUp {
        if reactionsOpen { return .closeReactions }
        guard !inHighlight else { return .none }
        if isMine { return expired ? .none : .insights }
        return acceptsReplies ? .reply : .none
    }

    // MARK: - 兄弟

    /// 押した1本と同じ投稿者のストーリーを、古い順に並べる。
    ///
    /// **この端末が持つ一覧の中だけ**（サーバーの最新とは限らない）。
    /// `userId` が無い行は兄弟を探しようがないので、その1本だけ。
    static func siblings(of story: Story, in stories: [Story]) -> (stories: [Story], index: Int) {
        guard let userId = story.userId, !userId.isEmpty else { return ([story], 0) }
        let same = stories
            .filter { $0.userId == userId }
            .sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
        guard let index = same.firstIndex(where: { $0.id == story.id }) else { return ([story], 0) }
        return (same, index)
    }

    /// 横並びの輪。**1人＝1つ。**
    ///
    /// 1本＝1つにしていた頃は、2本出した人が輪2つで並び、owner の目には
    /// 「わたしが2人いる」と映った（2026-09-25）。押すと同じ束が開くので、
    /// 輪を分けても見られるものは増えない。
    ///
    /// - 並びは一覧で最初に出てきた順（サーバーの並びを崩さない）
    /// - 輪に出す1本は**まだ見ていない中で一番古いもの**、全部見ていれば
    ///   一番古いもの。押すとそこから始まる（見たものを見直させない）
    /// - `userId` の無い行は束ねようがないので、1本ずつ
    static func rings(_ stories: [Story], isSeen: (String) -> Bool) -> [Story] {
        var order: [String] = []
        var groups: [String: [Story]] = [:]
        var loose: [String: Story] = [:]
        for story in stories {
            if let userId = story.userId, !userId.isEmpty {
                let key = "u:" + userId
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(story)
            } else {
                let key = "s:" + story.id
                if loose[key] == nil { order.append(key) }
                loose[key] = story
            }
        }
        return order.compactMap { key in
            if let single = loose[key] { return single }
            guard let group = groups[key] else { return nil }
            let oldestFirst = group.sorted { ($0.createdAt ?? "") < ($1.createdAt ?? "") }
            return oldestFirst.first { !isSeen($0.id) } ?? oldestFirst.first
        }
    }

    /// 1人のストーリーの輪（プロフィールの顔・写真の作者の顔・2026-10-22）。
    struct PersonRing: Equatable {
        /// 開く束（輪を押すとここから。ホームの輪と同じく**まだ見ていない中で一番古い1本**から）
        let group: StoryReel.Group
        /// まだ見ていない1本がある（真鍮の輪）。全部見ていれば白 22% の輪
        let unseen: Bool
        /// 本数（輪の切れ目）
        var count: Int { group.stories.count }
    }

    /// その人の輪。**`GET /stories` の一覧から選ぶだけ**（新しい口は作らない）。
    /// ストーリーが無い人・`userId` が分からないときは nil（顔は今までどおり・輪を出さない）
    static func personRing(userId: String?, in stories: [Story], isSeen: (String) -> Bool) -> PersonRing? {
        guard let userId, !userId.isEmpty else { return nil }
        guard let ring = rings(stories.filter { $0.userId == userId }, isSeen: isSeen).first else { return nil }
        let group = siblings(of: ring, in: stories)
        return PersonRing(group: StoryReel.Group(stories: group.stories, start: group.index),
                          unseen: group.stories.contains { !isSeen($0.id) })
    }

    /// 顔の輪の控え（`StoryRingDirectory`）をこれより古ければ読み直す。人のページを行き来する
    /// たびに読まない（通信を増やしすぎない）。ストーリーは 24 時間もつので 1 分の遅れは困らない
    static let ringFreshness: TimeInterval = 60

    /// 読めなかったあと、これだけは読み直さない（圏外で顔を開くたびに読みに行かない）
    static let ringRetryAfterFailure: TimeInterval = 15

    /// 顔の輪の控えを読み直すか。**読んだことが無い・見ている人が替わった・古い**とき。
    /// ただし**その人の分を読めなかったばかり**（`failedAt` から `ringRetryAfterFailure` 以内）なら読まない
    static func needsRingRefresh(fetchedAt: Date?, sameViewer: Bool, failedAt: Date? = nil,
                                 now: Date = Date(), maxAge: TimeInterval = ringFreshness) -> Bool {
        if let failedAt, now >= failedAt, now.timeIntervalSince(failedAt) < ringRetryAfterFailure { return false }
        guard let fetchedAt, sameViewer else { return true }
        return now.timeIntervalSince(fetchedAt) >= maxAge || now < fetchedAt
    }

    /// 輪を出してすぐ先に読む数。**画面に見えている輪だけ**（幅を輪1つ分＋間で割り、端の
    /// 半分まで含める）。全員ぶん読むと、見ない人の写真で通信と記憶を食う
    static func visibleRingCount(width: CGFloat, ringSize: CGFloat = 64, spacing: CGFloat = 14,
                                 inset: CGFloat = 16) -> Int {
        guard width > 0, ringSize + spacing > 0 else { return 0 }
        let usable = max(0, width - inset)
        return Int((usable / (ringSize + spacing)).rounded(.up))
    }

    /// ホームの輪の先読み（2026-10-22）。開く1本（輪に出している1本）のうち、見えている輪の分だけ。
    ///
    /// - **写真は輪のサムネが同じ URL を読む**（`StoryThumb` が `src` をそのまま `RemoteImage` に
    ///   渡す・`URLCache.shared`）ので、ここでは重ねて読まない（同じ写真を2回落とさない）
    /// - **動画は輪に記号しか出さない**ので、見えている中で最初の1本だけ再生器を作っておく
    ///   （`StoryVideoPreloader` は1つしか持たない・先に読むのは数秒）
    static func ringPrefetchVideo(openers: [Story], visibleCount: Int) -> URL? {
        openers.prefix(max(0, visibleCount)).first { $0.isVideo && $0.imageURL != nil }?.imageURL
    }

    /// ホームの輪の並び（板 27「いつもの並び」）。**自分は先頭に別に取り出し、
    /// 残りは未読 → 既読の順**。未読どうし・既読どうしはサーバーの並びのまま
    /// （同じ順を保つ——開くたびに輪が入れ替わると覚えられない）
    static func orderedRings(_ rings: [Story], me: String?,
                             isUnseen: (Story) -> Bool) -> (mine: Story?, others: [Story]) {
        let mine = me.flatMap { id in rings.first { $0.userId == id } }
        let others = rings.filter { me == nil || $0.userId != me }
        let unseen = others.filter(isUnseen)
        let seen = others.filter { !isUnseen($0) }
        return (mine, unseen + seen)
    }

    /// 輪を本数で区切るときの1区切り（0...1 の始まりと終わり）。
    /// **1本なら切れ目の無い輪**。切れ目は円周のうち `gap` の割合。
    /// 既定は板 v2 の 4pt を輪の線の円周（外径 64・線 2 → r=31・194.8）で割ったもの
    /// （2026-10-16 判断: 以前の 182.2 は v1 の輪の円周のままだった）
    static func ringSegments(count: Int, gap: Double = 4.0 / 194.8) -> [(start: Double, end: Double)] {
        guard count > 1 else { return [(0, 1)] }
        // **型を言い切って1式ずつ書く。** 名前付きの組を返す式を1行で書くと、
        // Xcode の型検査が時間切れで止まる（TestFlight run #113）
        let step: Double = 1.0 / Double(count)
        let half: Double = gap / 2
        var segments: [(start: Double, end: Double)] = []
        segments.reserveCapacity(count)
        for i in 0..<count {
            let start: Double = Double(i) * step + half
            let end: Double = Double(i + 1) * step - half
            segments.append((start: start, end: end))
        }
        return segments
    }

    /// 端末側で落とす。
    ///
    /// サーバーの一覧はブロックを両向きに落として返すが、**通報した1本は
    /// 落とさない**（読むのは人で、すぐには終わらない）。通報した人の画面に
    /// 出続けるなら押した意味がないので、写真の一覧と同じく端末で消す。
    /// ブロックも、サーバーの一覧を読み直すまでの間はここで消す
    static func visible(_ stories: [Story], blockedUserIds: Set<String>,
                        reportedPhotoIds: Set<String>) -> [Story] {
        stories.filter { story in
            if reportedPhotoIds.contains(story.id) { return false }
            if let userId = story.userId, blockedUserIds.contains(userId) { return false }
            return true
        }
    }

    // MARK: - 「…」のメニュー

    enum MenuItem: Equatable, CaseIterable {
        case pause
        case hideCaption
        case block
        case report
        /// 自分の投稿を消す（確かめてから）
        case delete
    }

    /// 出す項目。**押しても何も起きない項目は出さない。**
    ///
    /// - 2026-12-22 判断（板 P41 案2）: 「音を消す」はここから外した。見出しの段のスピーカーの丸
    ///   （`showsSpeaker`）と同じ操作で、出る条件も同じ（入口を2つ置かない）
    /// - 「テキストを非表示」はサーバーの `caption` があるときだけ。
    ///   写真に焼き込んだ文字は消せない
    /// - ブロック・通報は他人の投稿だけ（自分は通報できない。サーバーも 400）。
    ///   ブロックは相手が分かるときだけ
    /// - 削除は自分の投稿だけ（足元を1行にしたので「…」にしまう）。
    ///   **ハイライトの中では出さない**（以前もハイライトには無かった操作）
    /// - 2026-12-21 判断: 「写真として残す」はここから外した。写真の下の「投稿として残す」のボタン
    ///   （`StoryPhotoLink.offersPost`）と同じ操作で、出る条件も同じ（入口を2つ置かない）
    static func menuItems(isMine: Bool, hasCaption: Bool, hasOwner: Bool,
                          inHighlight: Bool = false) -> [MenuItem] {
        var items: [MenuItem] = [.pause]
        if hasCaption { items.append(.hideCaption) }
        if isMine {
            if !inHighlight { items.append(.delete) }
        } else {
            if hasOwner { items.append(.block) }
            items.append(.report)
        }
        return items
    }

    /// 見出しの段に音の入切の丸（スピーカー）を出すか（板 P41 案2・2026-12-22）。**音が出る1本だけ**
    /// ＝動画か、曲が付いているとき（Web の `hasAudio = isVideo || !!item.song`）。自分の1本にも人の1本にも、
    /// ハイライトにも出す。写真だけで曲の無い1本には出さない（押しても何も変わらない丸を置かない）。
    /// 動画は曲が無くても自分の音を持つ（`StoryVideoPipeline` が音の線を残す）ので出す
    static func showsSpeaker(isVideo: Bool, hasSong: Bool) -> Bool {
        isVideo || hasSong
    }

    /// スピーカーの丸の読み上げ（押すと起きること。前に「…」にあった行と同じ言葉）
    static func speakerLabel(muted: Bool) -> String {
        muted ? L("音を出す", "Unmute") : L("音を消す", "Mute")
    }

    /// スピーカーの丸の印は**いまの状態**（板: 鳴っている間は波、消している間は斜線）
    static func speakerSymbol(muted: Bool) -> String {
        muted ? "speaker.slash" : "speaker.wave.2"
    }

    /// 上（見出しの横）に「…」を出すか。人の投稿は必ず（通報とブロックの入口・審査 1.2）。
    /// 自分の投稿は**ハイライトの中なら必ず**——ハイライトには足元の「…」が無く、「一時停止」
    /// 「テキストを非表示」の口がここにしか無い（2026-10-16 判断。以前は音があるときだけで、
    /// 写真だけのハイライトでは止める・文字を隠すができなかった）。
    /// ハイライト以外の自分の投稿は足元に「…」があるので出さない（上下に2つ並ぶ）
    static func showsTopMenu(isMine: Bool, inHighlight: Bool) -> Bool {
        !isMine || inHighlight
    }

    /// 読み直したあとの一覧。
    ///
    /// - 取れた → それを絞り込む（通報した1本はサーバーが落とさないので端末で消す）
    /// - **取れなかった → 前の一覧を残す**（閉じるたびに読み直すので、圏外で1本
    ///   見て閉じると輪が全部消えていた）。ただし**絞り込みはかけ直す**——
    ///   圏外で通報・ブロックした1本が残らないように
    /// - 取れなかったうえに見ている人が変わった → 空（前の人の輪を見せない）
    /// - Parameter now: **期限（24時間）を過ぎた1本は落とす**——取れなかった回に前の一覧を
    ///   残すと、日をまたいで戻ったとき昨日の輪が並んだままになっていた
    static func afterLoad(fetched: [Story]?, previous: [Story], sameViewer: Bool,
                          blockedUserIds: Set<String>, reportedPhotoIds: Set<String>,
                          now: Date = Date()) -> [Story] {
        guard let base = fetched ?? (sameViewer ? previous : nil) else { return [] }
        // **期限で絞るのは前の一覧を使う回だけ。** 取れた一覧はサーバーが既に
        // `expiresAt > now` で絞っている——端末の時計が進んでいると正しい輪まで消えた
        let live = fetched != nil ? base : base.filter { story in
            guard let iso = story.expiresAt, let expires = parse(iso) else { return true }
            return expires > now
        }
        return visible(live, blockedUserIds: blockedUserIds, reportedPhotoIds: reportedPhotoIds)
    }

    // MARK: - 曲

    /// 曲を鳴らし始める位置（秒）。選ばれていなければ頭から
    static func songStart(for story: Story) -> Double {
        Double(story.song?.startSec ?? 0)
    }

    /// 鳴らす曲。題の無い曲・URL の無い曲は鳴らさない（曲名の行を出さない条件と同じ）。
    ///
    /// 🔴 **音源のホストを確かめる。** ストーリーは開いた瞬間に曲を取りに行くので、
    /// 任意の URL が入った行があると、トレイから開いた全員の IP と時刻がその先へ
    /// 渡る（Web の `safeSongPreviewUrl`・`lib/utils/mediaHosts.ts` と同じ規則）
    static func songURL(for story: Story) -> URL? {
        guard story.songLine != nil, let url = story.song?.previewURL,
              isAllowedPreview(url) else { return nil }
        return url
    }

    /// 試聴の配信元（iTunes Search API が返すホスト）。**完全一致かサブドメインだけ**
    /// ——末尾一致だと `evil-mzstatic.com` が通る
    static let previewHosts = ["itunes.apple.com", "mzstatic.com"]

    static func isAllowedPreview(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return previewHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// 動画の音を消すか。**曲が付いている動画は動画側を常に消す**
    /// （2つ重ねて鳴らさない。Web の `muted={muted || !!item.song}`）
    static func videoMuted(muted: Bool, hasSong: Bool) -> Bool {
        muted || hasSong
    }

    // MARK: - 返信の候補

    /// 返信欄の上に並べる一言（板「25d 返信を書く」）。**押すとそのまま送る**
    /// ——ふつうの返信（`text`）として送るので、サーバーの変更は要らない
    static let quickReplies = ["きれい", "行ってみたい", "どこですか？"]
    static let quickRepliesEnglish = ["Beautiful", "I want to go", "Where is this?"]

    // MARK: - 一時停止の札

    /// 止めている間の画面の出し方。
    ///
    /// - `longHeld`: **0.35秒押し続けた**（指が触れただけでは立てない——
    ///   `onPressingChanged` は触れた瞬間に true になるので、それで隠すと
    ///   ふつうのタップのたびに見出しと足元が点滅した）
    /// - `paused`: メニューの「一時停止」で止めた
    ///
    /// 見出しと足元を隠すのは**長押しの間**（板 25b）と、下の「…」のシート・削除の確認の間。
    /// メニューの「一時停止」で止めただけのときは隠さない（「…」（再開）と ✕ に手が届かなくなる）
    ///
    /// `hidesChrome` で隠すのは見出し（名前・…・✕）・足元・ひとこと・撮影地・曲・上下の暗がり。
    /// 進み線は残す（板 StoryViewerPaused は進み線・写真・札だけ）。
    /// **「…」のシート・削除の確認の間も隠す**（2026-10-16・板 StoryViewerMenu・StoryDeleteConfirm は
    /// 進み線と写真に暗幕だけ。閉じる口はシートの「キャンセル」と外を押すこと）
    struct Chrome: Equatable {
        let hidesChrome: Bool
        let showsPill: Bool
        /// 札の言い方（`pausedNote`）
        let note: PauseNote
    }

    /// 札の言い方。何で止まっているかで、どうすれば続くかを言い分ける
    enum PauseNote: Equatable {
        /// 長押しで止めた（指を離すと続く）
        case release
        /// メニューの「一時停止」で止めた（押すと続く）
        case tap
        /// 送っていない返信が欄に残っている（送るか消すまで止める・2026-11-30 判断）
        case draft
    }

    /// - Parameter draftHeld: 送っていない返信が欄に残っていて、キーボードは閉じている（`draftHolds`）。
    ///   **見出しと足元は隠さない**（返信欄に手が届かなくなる）。札だけで止まっていることを言う
    static func chrome(longHeld: Bool, paused: Bool, overlayOpen: Bool, draftHeld: Bool = false) -> Chrome {
        guard !overlayOpen else {
            return Chrome(hidesChrome: true, showsPill: false, note: .tap)
        }
        // 長押しだけなら「指を離すと」。メニューでも止めているなら離しても続かないので「押すと」。
        // 書きかけがあると、離しても押しても続かないので、書きかけの話をする
        let note: PauseNote = draftHeld ? .draft : (longHeld && !paused ? .release : .tap)
        return Chrome(hidesChrome: longHeld,
                      showsPill: longHeld || paused || draftHeld,
                      note: note)
    }

    /// 止めている間に出す札の文言。**長押しなら「指を離すと」、メニューから
    /// 止めたなら「押すと」**——メニューで止めた人に「指を離すと」と言っても
    /// 離す指が無い。書きかけの返信で止めているなら、そう言う
    static func pausedNote(_ note: PauseNote) -> String {
        switch note {
        // 2026-12-21 判断: 長押しとメニューの札もダッシュで区切らず句点で区切る（書きかけの札と同じ形）。
        // 書きかけの札は1行の札に収まるよう短くした
        case .release: return L("一時停止中。指を離すと続きから", "Paused. Release to continue")
        case .tap: return L("一時停止中。押すと続きから", "Paused. Tap to continue")
        // 2026-11-30 判断: 「—」「・」で区切らず、どうすれば続くかまで言う（確かめ役の指摘）
        case .draft: return L("返信が書きかけです。送るか消すと続きます",
                              "Reply not sent. Send or clear it to continue.")
        }
    }

    /// 書きかけの返信で止めるか。**文字が入っていて、打っていない（キーボードを閉じた）・送っていない間。**
    /// 打っている間・送っている間は、それぞれ別の理由（`replyFocused`・`isSending`）で止まっていて札は出さない
    static func draftHolds(reply: String, replyFocused: Bool, isSending: Bool) -> Bool {
        !replyFocused && !isSending && TypingDrafts.hasText(reply)
    }

    /// 打ちかけの返信（ストーリーごと）。**別の1本へ移っても、並びを閉じても消さず、また開いたら欄に戻す**（2026-11-30 判断）。
    ///
    /// 以前は `go(to:)` が欄を空にしていたので、打ちかけのまま次へ進む（右を押す・時間が来る）と文が消えた。
    /// 覚える所はメッセージ・コメントと同じ `TypingDrafts`（2026-11-30 にまとめた・アプリを開いている間だけ）。
    /// ここはストーリーの期限を渡すだけ: **期限が過ぎた書きかけは返さず、次に覚えるときに捨てる**。送ったら空で覚え直す
    enum ReplyDrafts {
        /// その1本の書きかけを `store` から読む（閲覧画面を開いたとき・別の1本へ移ったとき）
        static func recalled(on story: Story, from store: Locked<TypingDrafts> = TypingDrafts.session,
                             now: Date = Date()) -> String {
            TypingDrafts.recalled(.story(story.id), from: store, now: now)
        }

        /// その1本の書きかけを `store` に覚える（空なら忘れる・送ったあとは空で呼ぶ）
        static func remember(_ text: String, on story: Story, in store: Locked<TypingDrafts> = TypingDrafts.session,
                             now: Date = Date()) {
            TypingDrafts.remember(text, on: .story(story.id), expiresAt: story.expiresAt.flatMap(StoryPlayback.parse),
                                  in: store, now: now)
        }

        /// 送れた文を忘れる。送っている間に打った続きは残す（`TypingDrafts.sent`）
        static func sent(_ text: String, on story: Story, in store: Locked<TypingDrafts> = TypingDrafts.session) {
            TypingDrafts.sent(text, on: .story(story.id), in: store)
        }
    }

    // MARK: - 時刻

    /// 「あと 22 時間で消えます」（自分のストーリーの見出し・板 25e）。
    /// **1時間を切ったら分で言う**。読めない・過ぎているときは出さない
    static func remaining(until iso: String?, now: Date = Date()) -> String? {
        guard let iso, let date = parse(iso) else { return nil }
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        let minutes = Int(seconds / 60)
        if minutes < 60 {
            return L("あと\(max(1, minutes))分で消えます", "Disappears in \(max(1, minutes))m")
        }
        return L("あと\(minutes / 60)時間で消えます", "Disappears in \(minutes / 60)h")
    }

    /// 投稿した日時（反応の画面の副題「9月24日 18:20に投稿」）。**端末の時刻帯で**
    static func postedAt(_ iso: String?, timeZone: TimeZone = .current) -> String? {
        guard let iso, let date = parse(iso) else { return nil }
        return L("\(format(date, "M月d日 H:mm", locale: "ja_JP", timeZone))に投稿",
                 "Posted \(format(date, "MMM d, HH:mm", locale: "en_US_POSIX", timeZone))")
    }

    /// ハイライトの左下の日付（「2026年9月12日」「September 12, 2026」）。**端末の時刻帯で**日を決め、
    /// 書き方はほかの画面と同じ `TakenDay.label`（2026-11-30 判断: 板の「2026.09.12」はアプリの中でここだけの形だった）
    static func dotDate(_ iso: String?, timeZone: TimeZone = .current) -> String? {
        guard let iso, let date = parse(iso) else { return nil }
        return TakenDay.label(format(date, "yyyy-MM-dd", locale: "en_US_POSIX", timeZone))
    }

    /// **書式器は使い回す。** ハイライトの足元は閲覧画面が描き直されるたびに
    /// 呼ばれるので、呼ぶたびに作ると重い
    /// 控えはロックの中（`Locked`・2026-11-25 Swift 6）。書式器を使うのもロックの中で済ませる
    private static let formatters = Locked<[String: DateFormatter]>([:])

    private static func format(_ date: Date, _ pattern: String, locale: String, _ timeZone: TimeZone) -> String {
        let key = "\(pattern)|\(locale)|\(timeZone.identifier)"
        return formatters.withLock { formatters in
            let f: DateFormatter
            if let cached = formatters[key] {
                f = cached
            } else {
                f = DateFormatter()
                f.locale = Locale(identifier: locale)
                f.timeZone = timeZone
                f.dateFormat = pattern
                formatters[key] = f
            }
            return f.string(from: date)
        }
    }

    /// 小数秒の有無どちらでも読む（`ServerDate`）
    private static func parse(_ iso: String) -> Date? {
        ServerDate.parse(iso)
    }

    // MARK: - 反応

    /// 反応を送ったあとの知らせ。**❤️ は今までどおり「いいね」**、ほかは「反応」
    static func reactionSentMessage(_ emoji: String) -> String {
        emoji == StoryService.reactions.first
            ? L("いいねを送りました", "Like sent")
            : L("\(emoji) を送りました", "Sent \(emoji)")
    }

    /// この閲覧で送った反応（ストーリー id → 送った絵文字）。
    ///
    /// 🔴 **同じ1本に反応を二度送らない**（バグ探し 2026-10-03）。♡ は押しても形が
    /// 変わらなかったので、届いたか分からず何度も押せた。サーバーは反応を**重ねて消さない**
    /// ——反応は返信の1件として毎回新しい id で足され（`api-user/src/storyReplies.ts` の
    /// `postStoryReply`。同じ id の再送だけを見分ける）、そのたびに投稿者へ通知が飛び、
    /// 1人10件の返信の枠（`REPLIES_MAX_PER_USER`）も食う。だから送れた1本は覚えて、
    /// 2回目は送らずに ♡ を塗りつぶす（印）。
    ///
    /// 2026-10-03 判断:
    ///  - **別の絵文字でも2回目は送らない**（長押しの並びから選び直しても）。サーバーは
    ///    差し替えられず足すだけなので、「選び直し」は2件目の通知になる
    ///  - **覚えるのはストーリーを開いている間だけ。** 人から人への並び（`StoryReelView`）が
    ///    覚えて閲覧画面へ渡すので、人を回して戻っても忘れない（票の `voteStates` と同じ形）。
    ///    並びを閉じて輪から開き直したら忘れる。ハイライトは開くたびに新しく始まる。
    ///    サーバーは閲覧者に「自分がもう反応したか」を返さない（返信を読めるのは投稿者だけ）ので、
    ///    開き直したあとは送れてしまう。端末に残すほどの害ではないと見た
    ///  - 送れなかった回は覚えない（もう一度押せる）
    struct SentReactions: Equatable {
        private var sent: [String: String] = [:]

        init() {}

        /// その1本で送った絵文字（まだなら nil）。♡ を塗りつぶすかに使う
        func emoji(on storyId: String) -> String? { sent[storyId] }

        /// 送るか。**その1本にまだ送っていなければ**
        func shouldSend(on storyId: String) -> Bool { sent[storyId] == nil }

        /// 送れた（サーバーが受けた）ときだけ呼ぶ
        mutating func record(_ emoji: String, on storyId: String) { sent[storyId] = emoji }

        /// **返事を待たずに先に塗る**（2026-10-22 判断・Instagram と同じ）。送る前に印を付け、
        /// 付けられたら true（その1本にまだ送っていなかった）。返事を待つ間に2回目を押しても
        /// 印があるので送らない（サーバーは重ねて消さないので、二重に送らない決まりはそのまま）
        mutating func begin(_ emoji: String, on storyId: String) -> Bool {
            guard shouldSend(on: storyId) else { return false }
            sent[storyId] = emoji
            return true
        }

        /// 送れなかった。**先に付けた印を外す**（♡ の塗りを戻し、もう一度押せるようにする）。
        /// 外すのは `emoji` で付けた印のときだけ（別の絵文字の印は触らない）
        mutating func rollback(_ emoji: String, on storyId: String) {
            if sent[storyId] == emoji { sent[storyId] = nil }
        }
    }

    /// 返信を送れなかった知らせ（欄のすぐ上に危険の色で出し、「もう一度送る」を並べる・板 DesignSystem 06）。
    /// **打った文は欄に残す**ので、何をすればよいかはボタンで言う
    static var replyFailedMessage: String {
        L("返信を送れませんでした", "Couldn't send your reply")
    }

    /// 送り直しても通らない断りの文（1つのストーリーに10件まで・消えた・返信を受け付けていない）。通信の失敗や混雑は nil で、
    /// 「もう一度送る」を出す（2026-12-30。前は断りの訳を捨てて、押しても通らない「もう一度送る」だけを出していた）。
    /// サーバーが理由を付けた回だけ。本文の無い 429 は混雑、本文の無い 404 は道が無い回
    static func replyRefusalText(for error: Error) -> String? {
        guard case let .server(status, message)? = error as? APIError, !message.isEmpty else { return nil }
        switch status {
        case 404: return L("このストーリーはもう見られません", "This story is no longer available")
        case 403, 429: return error.localizedDescription
        default: return nil
        }
    }

    /// 返信を送れなかった（どの1本に、何を送ろうとしたか）。欄のすぐ上に危険の色で出し、「もう一度送る」で送り直す
    struct ReplyFailure: Equatable {
        let storyId: String
        /// 送ろうとした文（一言の候補なら候補の文）
        let text: String
        /// 欄の文を送った（一言の候補ではない）。**送り直すときは欄の今の文を送る**
        let fromDraft: Bool

        /// 送り直す文。欄の文を送った回は欄の今の文（打ち直していても今のもの）、一言の候補はその文
        func retryText(draft: String) -> String { fromDraft ? draft : text }

        /// 欄を打ち直したら知らせを消すか（板 DesignSystem 06「打ち直したら知らせを消す」）。
        /// 一言の候補の失敗は欄と関係ないので残す
        var clearsOnEdit: Bool { fromDraft }
    }

    /// 返信がどこに残るか（返信を打つ画面の欄の下と、返信の一覧の下・2026-11-30 に1つの言い方にそろえた）。
    /// 文字の返信は会話の1通として写る（札 #505）
    static var repliesStayInMessages: String {
        L("返信はメッセージに残ります。ストーリーが消えても残ります。",
          "Replies stay in Messages, even after the story is gone.")
    }

    /// 通報の項目（ストーリーの「…」と返信の「…」で同じ言葉・2026-11-30）
    static var reportTitle: String { Labels.Common.report }

    /// ブロックの項目（ストーリーの「…」と返信の「…」で同じ言葉）。**だれをブロックするかを書く**。
    /// 名前が無い人・退会した人は `nil` で渡し、「この人をブロック」と言う（2026-11-30 判断・「ユーザー をブロック」
    /// 「退会したユーザー をブロック」は読みにくい）
    static func blockTitle(_ name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return L("この人をブロック", "Block this person")
        }
        return L("\(name) をブロック", "Block \(name)")
    }

    /// 自分のストーリーを消す確認の説明（写真にしていない1本）。サーバーは見た人・返信・反応・票の記録を消すが、
    /// **文字の返信は会話の1通として写っているので残る**（札 #505）。反応（絵文字）は会話に写らないので消える
    /// （2026-11-30 確かめ役の指摘: 前の「届いた返信はメッセージに残ります」は反応も残るように読めた）
    static var deleteMessage: String {
        L("見た人とリアクションの記録が消えます。文字の返信はメッセージに残ります。元に戻せません。",
          "Your viewers and reactions will be deleted. Text replies stay in Messages. This can't be undone.")
    }

    /// 反応を送れなかったときの知らせ（先に塗った ♡ は戻す）。**控えめに・何が送れなかったかを言う**
    /// ——送っている間に次の1本へ移っていても、どの操作の話か分かるように
    static func reactionFailedMessage(_ emoji: String) -> String {
        emoji == StoryService.reactions.first
            ? L("いいねを送れませんでした", "Couldn't send your like")
            : L("\(emoji) を送れませんでした", "Couldn't send \(emoji)")
    }

    /// 送れたときに知らせを出すか。**♡ は出さない**（押した瞬間に塗って弾むので、文字で
    /// 重ねて言わない・Instagram と同じ）。並びや返信欄の絵文字は ♡ の形でしか見えないので知らせる
    static func announcesReactionSent(_ emoji: String) -> Bool {
        emoji != StoryService.reactions.first
    }

    /// もう送った1本で、もう一度反応しようとしたときの知らせ（黙って何もしないと壊れて見える）
    static func reactionAlreadySentMessage(_ emoji: String) -> String {
        emoji == StoryService.reactions.first
            ? L("いいねは送ってあります", "You already liked this")
            : L("\(emoji) は送ってあります", "You already sent \(emoji)")
    }

    /// 反応の読み上げの名前（絵文字の読みは端末で違うので、ここで決める）
    static func reactionName(_ emoji: String) -> String {
        switch emoji {
        case "❤️": return L("いいね", "Like")
        case "😍": return L("大好き", "Love it")
        case "😂": return L("笑った", "Haha")
        case "😮": return L("びっくり", "Wow")
        case "😢": return L("悲しい", "Sad")
        case "👏": return L("拍手", "Applause")
        default: return emoji
        }
    }

    /// 反応の並びを閉じるか。**返信欄・メニュー・シート・確認のどれかが開いたら閉じる**
    /// （並びは ♡ の上に出るので、♡ が隠れる・別の画面が上に来たら残す理由が無い）
    static func closesReactionPicker(replyFocused: Bool, menuOpen: Bool, sheetOpen: Bool) -> Bool {
        replyFocused || menuOpen || sheetOpen
    }
}
