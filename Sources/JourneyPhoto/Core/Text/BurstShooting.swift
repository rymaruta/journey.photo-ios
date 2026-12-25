import Foundation

/// **続けて撮って、いい1枚を選ぶ**（2026-12-22・板 Tz3New、Tz3New2）の、画面を持たない決まり。
///
/// 「構図を重ねて撮る」のシャッターを押し続けている間、続けて撮る。指を離すと、撮れた中から選ぶ画面が開く。
/// ここに置くのは、いつ始めていつ終わるか（`Press`、`Run`）と、選びの状態（`Pick`）と、画面の言葉だけ。
/// カメラを触るのは `BurstShooter` と `ComposeCamera`、画面は `ShutterPressStyle` と `BurstChooserView`。
///
/// **端末の中だけで終わる。** 通信もサーバーも AI の回数も使わない（いい1枚は `SimilarShots` が選ぶ）
enum BurstShooting {

    // MARK: - 決まり

    /// 押し続けたとみなすまでの時間（秒）。1回だけ押す指（ふつう 0.2 秒まで）と間違えず、待たされた感じもしない長さ。
    /// 少し長く押してしまっても、撮れるのが1枚なら今までの1枚撮りと同じに扱う（`Outcome.single`）
    static let holdSeconds: TimeInterval = 0.35
    /// 1枚ごとの間（秒）。1秒に4枚まで。1枚が撮れてから次を頼むので、遅い端末ではこれより間が空く
    static let interval: TimeInterval = 0.25
    /// 一度に撮れる枚数。小さく並べて見くらべられる数で、押し続けてもおよそ5秒で終わる
    static let limit = 20
    /// 読み上げの「続けて撮る」で撮る枚数。押し続けられない人のために、決まった数で終える
    static let spokenLimit = 10
    /// 撮った写真のファイルの合計の上限（80MB）。選び終わるまでメモリに持つので、枚数とは別に止める。
    /// 1200万画素の HEIF は1枚 2〜4MB で20枚でも届かない。効くのは、1枚が大きい JPEG の設定と細かい景色のとき。
    /// 前に残して「投稿」に進めるようにしてある写真（10枚まで）と合わせても、小さい端末で無理のない量
    static let byteLimit = 80_000_000
    /// 続けてこの枚数撮れなければやめる（電話が来た、ほかのアプリがカメラを使った）
    static let missLimit = 3
    /// 撮れた知らせを待つ上限（秒）。来なければ、その1枚は撮れなかったことにして先へ進む
    static let answerLimit: TimeInterval = 8

    // MARK: - シャッターの指

    /// シャッターを押してから離すまで
    struct Press: Equatable {
        private enum Phase { case idle, down, holding }
        private var phase = Phase.idle

        /// 指を離したときに何をするか
        enum Release: Equatable {
            /// 1枚撮る（今までのボタンと同じ、離したとき）
            case single
            /// 続けて撮るのを終える
            case endHold
            case nothing
        }

        /// 指が触れた。初めてなら true（押し続けたかの時計を始める）
        mutating func touch() -> Bool {
            guard phase == .idle else { return false }
            phase = .down
            return true
        }

        /// `holdSeconds` 押し続けた。まだ触れていれば true（続けて撮り始める）
        mutating func held() -> Bool {
            guard phase == .down else { return false }
            phase = .holding
            return true
        }

        /// 離した。`inside` はシャッターの上か（1枚だけのときは、外へ滑らせて離すと撮らない）
        mutating func lift(inside: Bool) -> Release {
            defer { phase = .idle }
            switch phase {
            case .idle: return .nothing
            case .down: return inside ? .single : .nothing
            case .holding: return .endHold
            }
        }

        /// 指が取り消された（電話、画面の端の操作）。撮った分は残す
        mutating func cancel() -> Release {
            defer { phase = .idle }
            return phase == .holding ? .endHold : .nothing
        }
    }

    /// 指がシャッターの上か。標準のボタンと同じく、縁から少し外れても押したとみなす
    static func isOnShutter(x: Double, y: Double, size: Double) -> Bool {
        let dx = x - size / 2, dy = y - size / 2
        return (dx * dx + dy * dy).squareRoot() <= size / 2 + 40
    }

    // MARK: - 続けて撮っている間

    /// 終わったわけ
    enum End: Equatable {
        /// 指を離した（読み上げの操作なら、決まった枚数を撮り終えた）
        case released
        /// 枚数か、メモリに持つ量の上限
        case full
        /// 本体が熱い
        case hot
        /// 続けて撮れなかった
        case failed
        /// アプリを離れた
        case interrupted
    }

    /// 1回分の数え方。**`end` が入ったら次を頼まない**——どの終わり方でも必ずここを通る
    struct Run: Equatable {
        let limit: Int
        private(set) var count = 0
        private(set) var bytes = 0
        private(set) var misses = 0
        private(set) var end: End?

        init(limit: Int = BurstShooting.limit) { self.limit = limit }

        /// 頼んだ1枚の答え（撮れなければ nil）。終わりを決めたあとに届いた1枚も数える
        mutating func answered(bytes size: Int?) {
            if let size {
                count += 1
                bytes += size
                misses = 0
                // 読み上げの操作は、決まった枚数を撮り終えただけ（上限に当たったと言わない）
                if count >= limit { stop(limit < BurstShooting.limit ? .released : .full) }
                if bytes >= BurstShooting.byteLimit { stop(.full) }
            } else {
                misses += 1
                if misses >= BurstShooting.missLimit { stop(.failed) }
            }
        }

        /// 終える（最初のわけを残す）
        mutating func stop(_ reason: End) {
            if end == nil { end = reason }
        }
    }

    /// 次の1枚を頼むまで待つ時間（秒）
    static func wait(sinceLast elapsed: TimeInterval) -> TimeInterval {
        guard elapsed.isFinite, elapsed >= 0 else { return interval }
        return max(0, interval - elapsed)
    }

    /// 終わったあとに何をするか
    enum Outcome: Equatable {
        /// 1枚も撮れなかった
        case nothing
        /// 1枚だけ。選ぶ画面は出さず、今までの1枚撮りと同じに保存する
        case single
        case choose
    }

    static func outcome(count: Int) -> Outcome {
        switch count {
        case ..<1: return .nothing
        case 1: return .single
        default: return .choose
        }
    }

    // MARK: - 選ぶ

    /// 選ぶ画面の状態。写真は撮った順の id で持つ
    struct Pick: Equatable {
        let ids: [String]
        /// 大きく見せている1枚
        private(set) var shown: String
        /// 残す写真
        private(set) var kept: Set<String>
        /// 選び終わった、いい1枚（読んでいる間は nil）
        private(set) var best: String?
        /// 人がもう触ったか
        private(set) var touched = false

        /// 読み終わるまで待たせず、1枚目を見せて選んでおく
        init(ids: [String]) {
            self.ids = ids
            shown = ids.first ?? ""
            kept = Set(ids.prefix(1))
        }

        /// 残す写真（撮った順）
        var keptIds: [String] { ids.filter(kept.contains) }

        /// いい1枚が決まった。人がもう触っていたら、見せている写真も選びも替えない
        mutating func suggest(_ id: String) {
            guard ids.contains(id) else { return }
            best = id
            guard !touched else { return }
            shown = id
            kept = [id]
        }

        /// 小さい写真を押した。見ていない写真なら大きく見せて足す（もう選んであれば見せるだけ）。
        /// 見ている写真なら足す、外す
        mutating func tap(_ id: String) {
            guard ids.contains(id) else { return }
            touched = true
            guard id == shown else {
                shown = id
                kept.insert(id)
                return
            }
            toggleShown()
        }

        /// 大きい写真を押した
        mutating func toggleShown() {
            touched = true
            if kept.contains(shown) { kept.remove(shown) } else { kept.insert(shown) }
        }

        /// 隣の写真を見る（選びは変えない）
        mutating func step(_ by: Int) {
            guard let next = ids.firstIndex(of: shown).map({ $0 + by }), ids.indices.contains(next) else { return }
            touched = true
            shown = ids[next]
        }
    }

    /// 大きい写真を横に払ったときの行き先（左へ払うと次、右へ払うと前）。短い払いと縦の動きは 0
    static func step(dx: Double, dy: Double) -> Int {
        guard dx.isFinite, dy.isFinite, abs(dx) >= ComposeGuide.swipeThreshold, abs(dx) > abs(dy) else { return 0 }
        return dx < 0 ? 1 : -1
    }

    // MARK: - 一度だけの案内

    static let hintShownKey = "composeGuide.burstHintShown"

    /// この端末でまだ伝えていないか
    static func shouldShowHint(defaults: UserDefaults = .standard) -> Bool { !defaults.bool(forKey: hintShownKey) }

    /// 伝えた（出した時点で付ける。自分で見つけて使った人にも、もう出さない）
    static func markHintShown(defaults: UserDefaults = .standard) { defaults.set(true, forKey: hintShownKey) }

    // MARK: - 言葉

    static var hint: String {
        L("シャッターを押し続けると、続けて撮れます", "Hold the shutter to keep shooting")
    }
    static var actionName: String { L("続けて撮る", "Shoot continuously") }

    static func countLabel(_ count: Int) -> String { L("\(count)枚", "\(count)") }
    static func spokenCount(_ count: Int) -> String { L("\(count)枚撮りました", Plural.count(count, "photo") + " taken") }

    static var nothingTaken: String {
        L("撮れませんでした。もう一度お試しください", "Couldn't take a photo. Please try again.")
    }

    /// 指を離す前に終わったわけ。言わなくてよいときは nil
    static func note(for end: End) -> String? {
        switch end {
        case .released, .interrupted: return nil
        case .full: return L("一度に続けて撮れるのは、ここまでです", "That's the most you can shoot at once.")
        case .hot: return L("本体が熱くなったので、続けて撮るのを止めました", "Your iPhone is hot, so continuous shooting stopped.")
        case .failed: return L("カメラが途中で止まりました。ここまでの写真から選べます",
                               "The camera stopped. You can choose from the photos so far.")
        }
    }

    /// 熱くて1枚で止まったとき（押し続けたのに1枚しか無いわけも言う）
    static var savedOneBecauseHot: String {
        L("保存しました。本体が熱いので、1枚だけ撮りました", "Saved to Photos. Took just one because your iPhone is hot.")
    }

    static func title(count: Int) -> String { L("\(count)枚から選ぶ", "Choose from \(count)") }
    static var retake: String { L("撮り直す", "Retake") }
    static func retakeHint(_ count: Int) -> String {
        L("撮った\(count)枚は残さずに、カメラへ戻ります", "Goes back to the camera without keeping the \(count) shots")
    }
    static var bestBadge: String { L("おすすめの1枚", "Best shot") }

    /// 大きい写真の下の一言のうち、いちばん長い文（この高さを先に空けておく）
    static var longestCaption: String {
        L("ぶれが少なく、目を開けている1枚を選んであります。ほかの1枚を足しても残せます",
          "We picked a sharp shot with eyes open. You can add others too.")
    }

    /// 大きい写真の下の一言。`faces` は顔も見て選んだか（顔の無い景色で「目を開けている」と言わない）
    static func caption(_ pick: Pick, reading: Bool, faces: Bool) -> String {
        if pick.best != nil, !pick.touched {
            return faces
                ? longestCaption
                : L("ぶれの少ない1枚を選んであります。ほかの1枚を足しても残せます",
                    "We picked the sharpest shot. You can add others too.")
        }
        if reading, !pick.touched {
            return L("いい1枚を探しています。先に選んでもかまいません", "Finding the best shot. You can choose right away.")
        }
        return L("写真を押すと、残す写真に足したり外したりできます", "Tap a photo to add or remove it.")
    }

    static func keepTitle(_ count: Int) -> String {
        guard count > 0 else { return L("残す写真を選んでください", "Choose photos to keep") }
        return L("\(count)枚を残す", "Keep " + Plural.count(count, "photo"))
    }
    static func keepAllTitle(_ count: Int) -> String { L("\(count)枚とも残す", "Keep all \(count)") }
    static var saving: String { L("保存しています", "Saving") }
    static var saveFailed: String {
        L("保存できませんでした。もう一度押すと、保存し直します", "Couldn't save. Tap again to retry.")
    }
    static var postAnyway: String { L("保存せずに投稿へ進む", "Post without saving") }

    static var closeTitle: String { L("写真を残しますか？", "Keep your photos?") }
    static func closeMessage(_ count: Int) -> String {
        L("保存せずに閉じると、撮った\(count)枚は残りません。", "If you close without saving, all \(count) shots will be lost.")
    }

    /// 保存できたときの知らせ。投稿の画面が一度に受けられる枚数より多く残したら、それも言う
    static func savedMessage(count: Int, postLimit: Int?) -> String {
        guard count > 1 else { return ComposeGuide.message(for: .saved) }
        let saved = L("\(count)枚を保存しました", "Saved " + Plural.count(count, "photo"))
        guard let postLimit, count > postLimit else { return saved }
        return saved + L("。投稿に進めるのは、はじめの\(postLimit)枚です", ". You can post the first \(postLimit).")
    }
}
