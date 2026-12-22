import Foundation

/// みんなで埋める旅行プラン（2026-12-21・最高の案 16・ひゃんさんの「まかせる」）。
///
/// 共有したプランを開いている間は、数秒おきにサーバーを読み直し、仲間が足した場所や日付をすぐ画面に出す。
/// サーバーと保存の形は変えない（`GET /user/trips` を読み直すだけ。日程を送る側は今までどおり版 `rev` を添え、
/// 先に仲間が変えていれば 409 で読み直して重ね直す・`TripAutosave`）。
///
/// - 読み直すのは、共有の仲間が2人以上いて、アプリが前に出ていて、電波があるときだけ
/// - 最初の2分は5秒おき。変わらない間が続いたら15秒おきに下げる（仲間が開いていない間に読みすぎない）。
///   変わったらまた5秒おきに戻す
/// - 手元で直している間（送っていない直しがある、送っている、送れない事情がある）は読み直さない
///   （画面の直しを消さない）
/// - 仲間が足した場所には、この画面を開いている間だけ「新しい」を付ける
/// - 空いている日が無くなったら「全部の日が埋まりました」を1回だけ出す
enum TripTogether {
    /// 速く読み直す間隔と、その回数（5秒 × 24回 = 2分）
    static let quickInterval: Duration = .seconds(5)
    static let quickRounds = 24
    /// 変わらない間が続いたあとの間隔
    static let slowInterval: Duration = .seconds(15)

    /// 次に読み直すまでの間（変わらなかった回数で決める）
    static func interval(quietRounds: Int) -> Duration {
        quietRounds < quickRounds ? quickInterval : slowInterval
    }

    /// 読み直すか。共有の仲間が自分のほかにもいて、前に出ていて、圏外でないときだけ
    static func polls(plan: TripPlan?, offline: Bool, active: Bool) -> Bool {
        guard let share = plan?.share, share.memberIds.count > 1 else { return false }
        return active && !offline
    }

    /// 手元で直していないか（直している間は読み直しで上書きしない）
    static func mayReplace(dirty: Bool, sending: Bool, hasProblem: Bool, reviewing: Bool) -> Bool {
        !dirty && !sending && !hasProblem && !reviewing
    }

    /// 読み直しの答えが届いたときにすること
    enum Step: Equatable {
        /// 今回は使わない（読んでいる間に直し始めた、または自分の直しを送り終えて答えが古くなった）。次の回に読み直す
        case askAgain
        /// 変わっていない（読めなかった回も同じ）
        case same
        /// 仲間の変更がある。`before` は今の姿、`after` は届いた姿
        case show(before: TripPlan, after: TripPlan)
    }

    /// 届いた答えを使ってよいか。`asked` は読み始めたときの姿、`now` は届いたときの姿（2026-12-22）
    static func step(asked: TripPlan?, now: TripPlan?, fresh: TripPlan?, mayReplace: Bool) -> Step {
        guard mayReplace, asked == now else { return .askAgain }
        // サーバーが少し古い姿を返した回は使わない（保存した直後の読み直しで、足した場所が一度消えて見える）
        if let seen = now?.share?.rev, let got = fresh?.share?.rev, got < seen { return .askAgain }
        guard let fresh, let now, changed(before: now, after: fresh) else { return .same }
        return .show(before: now, after: fresh)
    }

    /// サーバーの姿が、いま見ている姿と違うか（版、日程、日付、題）
    static func changed(before: TripPlan, after: TripPlan) -> Bool {
        before.share?.rev != after.share?.rev || before.days != after.days
            || before.startDate != after.startDate || before.endDate != after.endDate || before.title != after.title
    }

    /// 読み直しで新しく出てきた、自分以外の仲間が足した場所（`TripShareText.itemKey`）
    static func newFromOthers(before: TripPlan, after: TripPlan, me: String?) -> Set<String> {
        let had = Set(before.days.flatMap(\.items).map(TripShareText.itemKey))
        var keys = Set<String>()
        for item in after.days.flatMap(\.items) {
            let key = TripShareText.itemKey(item)
            guard !had.contains(key), let who = after.addedBy[key], who != me else { continue }
            keys.insert(key)
        }
        return keys
    }

    /// どの日にも場所が1つ以上あるか（日が無ければ埋まっていない）
    static func allFilled(_ days: [TripDay]) -> Bool {
        !days.isEmpty && days.allSatisfy { !$0.items.isEmpty }
    }

    /// 空いている日があった姿から、全部埋まった姿になったか（開いたときの読み込みでは出さない）
    static func justFilled(before: [TripDay], after: [TripDay]) -> Bool {
        !before.isEmpty && !allFilled(before) && allFilled(after)
    }

    static var filledToast: String { L("全部の日が埋まりました", "Every day is filled") }
    static var newMark: String { L("新しい", "New") }
}
