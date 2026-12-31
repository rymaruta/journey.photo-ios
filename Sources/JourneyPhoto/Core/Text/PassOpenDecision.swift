import Foundation

/// すれちがいの知らせを押した後、ホームで束を開くか（2026-12-30）。
///
/// 開くには、届いた券の写真を公開一覧から引き終えている必要がある。前は「どれかの写真を引けているか」で決めていたので、
/// 前の券の写真を持っている人が新しい券の知らせを押すと、引く前に「見せる物が無い」と諦めて、何も開かなかった
enum PassOpenDecision: Equatable {
    /// 束を開く
    case open
    /// 公開一覧で確かめるのを待つ
    case wait
    /// 見せる物が無い。押した合図を片づける
    case giveUp

    /// - Parameters:
    ///   - showable: いま見せられる、まだ開いていない券の枚数
    ///   - hasUnopened: 届いた未開封の券があるか（見せられない券も数える・`PassStore.hasUnopened`）
    ///   - hasUnchecked: 届いた未開封の券に、まだ公開一覧で確かめていない物があるか（`PassStore.hasUnchecked`）
    ///   - finished: 引き終えたか（読めなかった回も。取り消された回は違う）
    static func decide(showable: Int, hasUnopened: Bool, hasUnchecked: Bool, finished: Bool) -> PassOpenDecision {
        if hasUnchecked, !finished { return .wait }
        if showable > 0 { return .open }
        // 前に確かめて一覧に無かった券も、押した回にもう一度引き直す。その答えが出るまで諦めない
        return hasUnopened && !finished ? .wait : .giveUp
    }
}
