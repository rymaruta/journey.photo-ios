import Foundation
import UserNotifications

/// 通知の予約を消す呼び出しを、**主スレッドの外の1本の列**で順に流す（2026-11-19・#647）。
///
/// 🔴 **iOS 27.2 のシミュレーターで、プロセスで最初の `removePendingNotificationRequests` が 44〜85秒戻らない**
/// （run 1588 で 84377ms、1589 で 44095ms、2回目からは 1ms 未満）。主スレッドで呼んでいた
/// `SeasonReminderScheduler` の取り消しが、起動の直後に主スレッドを 44316.8ms 止めていた（run 1592、
/// 主スレッドの記録の遅い行 227 のうち 135 行がここ）。列で消すと、その行は 0 になった（run 1594）。
///
/// 予約を入れる側は `drained()` を待ってから入れる。**同じ識別子を「消す → 入れる」順は崩れない**
/// （列は1本で、前に積んだ取り消しが終わってから `drained()` が戻る）
enum PendingNotificationRemoval {
    /// UI テストのときだけ、システムの通知の窓口に触らない（`-JPNoSystemNotifications YES`・UI テストの `XCUIApplication.jp()` が渡す）。
    ///
    /// iOS 27.2 のシミュレーターでは窓口の最初の呼び出しが 44〜120秒戻らず（run 1588〜1596）、その間に主スレッドで触った所が
    /// 止まり、DM の試験が落ちた。主スレッドの外へ移したあとも、DM の試験のあとでアプリを終わらせる操作が 71〜216秒戻らない回が
    /// あった（run 1594、1597。DM の試験が最後まで進んだ回の3回中2回）。UI テストでは通知の許可を出しておらず、予約・バッジ・
    /// 届いた通知の操作は画面の確かめに関わらないので、窓口を呼ばない
    ///
    /// **Mac の CI の単体テストも窓口に触らない**（2026-12-07・札 #848。`Tools/xcode-test.sh unit` が
    /// `TEST_RUNNER_JP_NO_SYSTEM_NOTIFICATIONS=1` を渡し、テストを載せるアプリでは環境変数 `JP_NO_SYSTEM_NOTIFICATIONS` になる）。
    /// 束の頭の最初の1回（`NotificationCenterWarmup`）が回ごとに 0.01〜385秒と大きく揺れ、PR の検証を 30 分に収められなかった
    /// （2026-12-06〜07 の単体の台 8 回: 0.01・11・12・40・116・212・295・385秒。212秒は PR #853 の回）。
    /// 単体テストは窓口の答えを確かめていないので、確かめる中身は変わらない（予約と消すは結果を読まない。許可は差し替えて試すか、
    /// 試験のシミュレーターでは一度も許可していないので、窓口を呼んでも呼ばなくても「まだ聞いていない」「許可なし」になる）
    static let disabled = isDisabled(defaults: .standard, environment: ProcessInfo.processInfo.environment)

    /// 起動の引数（`-JPNoSystemNotifications YES`・UI テスト）か、環境変数（`JP_NO_SYSTEM_NOTIFICATIONS=1`・Mac の CI の単体テスト）
    static func isDisabled(defaults: UserDefaults, environment: [String: String]) -> Bool {
        defaults.bool(forKey: "JPNoSystemNotifications") || environment["JP_NO_SYSTEM_NOTIFICATIONS"] == "1"
    }

    private static let queue = DispatchQueue(label: "jp.notification.pending-removal", qos: .utility)

    /// 予約を消す。呼んだ所は待たない（消すのは列の中で順に）
    static func remove(_ identifiers: [String]) {
        guard !identifiers.isEmpty, !disabled else { return }
        queue.async {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
        }
    }

    /// それまでに積んだ取り消しが全部終わるまで待つ（主スレッドは止めない）
    static func drained() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async { done.resume() }
        }
    }
}
