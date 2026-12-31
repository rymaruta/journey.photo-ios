import Foundation

/// 投稿のあとと、起動のときに続けて出るものの順番。全画面どうしを重ねない。`RootView` は `wait` で待ち、決め方はここの関数だけを使う。
///
/// 1. **初めての投稿の「この1枚をカバーに」**。決めている、出している間（`coverOfferBusy`）は、下の全部を待たせる
/// 2. **通知の説明**
/// 3. **評価のお願い**: 通知の説明が決め終わり、ほかの画面が出ておらず、届いた画面に出すものも残っていないとき
/// 4. **旅のトランクの届いた画面**: 通知の説明と評価のお願いが決め終わってから
/// 5. **はじめての硬貨の案内**（`TrunkWelcome`）: アプリが前に出ていて、起動のときの案内と、上のどれもが終わってから。出ている間は 3 と 4 を待たせる
/// 6. **アイコンとカバーのお礼、いいねの差し出し**
struct PostModalSnapshot: Equatable {
    var modalPresenting = false
    var pushPrimerDeciding = false
    var pushPrimerShowing = false
    var reviewDeciding = false
    var trunkPending = false
    var trunkShowing = false
    /// 起動のときの案内（新しくなったこと・初期ユーザー章）を決めている・出している
    var launchNoticesDeciding = false
    /// はじめての硬貨の案内を出している（出そうとしている間も含む）
    var welcomeShowing = false
    /// アプリが前面に出ている（`scenePhase == .active`）。裏にいる間は案内を出さない
    var sceneActive = true
    /// 初めての投稿の「この1枚をカバーに」を決めている・出している（出す待ちも含む）
    var coverOfferBusy = false
    /// はじめての硬貨の案内が出す待ちに残っている
    var welcomePending = false
    /// お礼かいいねの差し出しを出している
    var extrasShowing = false
}

enum PostModalGate {

    /// 評価のお願いの待ちが終わったか（通知の説明が決め終わり、ほかの画面が出ていない）
    static func reviewWaitIsOver(_ s: PostModalSnapshot) -> Bool {
        !s.modalPresenting && !s.pushPrimerDeciding
    }

    /// 評価のお願いを頼んでよいか
    static func reviewMayAsk(_ s: PostModalSnapshot) -> Bool {
        !s.modalPresenting && !s.pushPrimerShowing && !s.pushPrimerDeciding && !s.trunkPending && !s.trunkShowing
            && !s.welcomeShowing && !s.coverOfferBusy && !s.extrasShowing
    }

    /// 届いた画面を出してよいか
    static func trunkMayShow(_ s: PostModalSnapshot) -> Bool {
        !s.modalPresenting && !s.pushPrimerDeciding && !s.pushPrimerShowing && !s.reviewDeciding && !s.trunkShowing
            && !s.welcomeShowing && !s.coverOfferBusy && !s.extrasShowing
    }

    /// はじめての硬貨の案内を出してよいか（いちばん後ろ。ほかのどれも出ていない・決めていない・残っていない）
    static func welcomeMayShow(_ s: PostModalSnapshot) -> Bool {
        s.sceneActive && !s.modalPresenting && !s.launchNoticesDeciding && !s.pushPrimerDeciding && !s.pushPrimerShowing
            && !s.reviewDeciding && !s.trunkPending && !s.trunkShowing && !s.welcomeShowing
            && !s.coverOfferBusy && !s.extrasShowing
    }

    /// 通知の説明の待ちが終わったか（ほかの画面が出ていない・初めての投稿の差し出しを決め終えて閉じた）
    static func pushPrimerWaitIsOver(_ s: PostModalSnapshot) -> Bool {
        !s.modalPresenting && !s.coverOfferBusy && !s.extrasShowing
    }

    /// 初めてのフォロー・コメント・メッセージのあとの通知の説明を出してよいか。前面に出ていて、ほかの画面
    /// （会話・コメントのシート・投稿のあとの案内）が出ていない・決めていないとき
    static func reachOutPrimerMayShow(_ s: PostModalSnapshot) -> Bool {
        s.sceneActive && !s.modalPresenting && !s.pushPrimerDeciding && !s.pushPrimerShowing && !s.reviewDeciding
            && !s.trunkPending && !s.trunkShowing && !s.launchNoticesDeciding && !s.welcomeShowing
            && !s.coverOfferBusy && !s.extrasShowing
    }

    /// 上の説明を、ほかの画面が閉じるまで待てる長さ（秒）。過ぎたら出さず、次に送ったときにもう一度
    static let reachOutWaitLimit: TimeInterval = 600

    /// アイコン・カバーのお礼を出してよいか（はじめての硬貨の案内のあと）
    static func rewardMayShow(_ s: PostModalSnapshot) -> Bool {
        welcomeMayShow(s) && !s.welcomePending
    }

    /// いいねが集まった1枚の差し出しを出してよいか（いちばん後ろ）。お礼が残っていれば、`RootView` がお礼を先に出す
    static func likedOfferMayShow(_ s: PostModalSnapshot) -> Bool {
        welcomeMayShow(s) && !s.welcomePending
    }

    /// `ready` になるまで最大 `tries` 回待つ。なったら true（`sleep` はテストで差し替える）
    ///
    /// 2026-11-25（Swift 6）: 見るのは画面の状態（メインアクタ）なので、メインアクタの上で待つ。渡す関数もメインアクタのもの
    @MainActor
    static func wait(tries: Int, snapshot: @MainActor () -> PostModalSnapshot,
                     until ready: @MainActor (PostModalSnapshot) -> Bool,
                     sleep: @MainActor () async -> Void) async -> Bool {
        for _ in 0..<max(1, tries) {
            await sleep()
            if Task.isCancelled { return false }
            if ready(snapshot()) { return true }
        }
        return ready(snapshot())
    }
}

/// はじめての硬貨の全画面を出したあと、**本当に出たか**を見る。
///
/// 決まった秒数で「出なかった」と決めない——全画面が出るのが遅い端末で、待ちへ戻したあとに遅れて出て、
/// 一瞬出て閉じ、もう一度出ていた。決め方:
/// - 出た合図（`TrunkWelcomeView` の onAppear）が来た → 出た
/// - 何かが出ている（`ModalProbe`・自分の全画面が出かけている間も含む）→ 待ち続ける
/// - 何も出ていない状態が `quietSeconds` 続いた → 出なかった（待ちへ戻す）
/// - 前面に出ていない間は数えない（裏へ回った直後の起点が残ると、前面に戻った瞬間に「出なかった」となり一瞬二度出る）
///
/// 問い合わせの間隔（`pollInterval`）は 0.1 秒。何かが出たまま（または裏にいるまま）`slowAfterSeconds` 続いたら 1 秒に延ばし、
/// 閉じたら 0.1 秒に戻す（長く開いている写真の全画面の間、毎秒10回問わない）
struct WelcomePresentationWatch {
    enum Outcome: Equatable { case shown, waiting, giveBack }

    /// 何も出ていない状態がこれだけ続いたら「出なかった」
    static let quietSeconds: TimeInterval = 1
    /// 何かが出たままの状態がこれだけ続いたら、問い合わせを延ばす
    static let slowAfterSeconds: TimeInterval = 3
    static let fastInterval: TimeInterval = 0.1
    static let slowInterval: TimeInterval = 1

    private var quietSince: Date?
    private var busySince: Date?
    /// 次に問うまでの間（秒）
    private(set) var pollInterval: TimeInterval = fastInterval

    mutating func check(appeared: Bool, modalPresenting: Bool, sceneActive: Bool = true, now: Date) -> Outcome {
        if appeared { return .shown }
        if modalPresenting || !sceneActive {
            quietSince = nil
            let since = busySince ?? now
            busySince = since
            pollInterval = now.timeIntervalSince(since) >= Self.slowAfterSeconds ? Self.slowInterval : Self.fastInterval
            return .waiting
        }
        busySince = nil
        pollInterval = Self.fastInterval
        guard let since = quietSince else {
            quietSince = now
            return .waiting
        }
        return now.timeIntervalSince(since) >= Self.quietSeconds ? .giveBack : .waiting
    }
}
