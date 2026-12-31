import Foundation

/// すれちがいの束の「‹ 1 / 7 枚 ›」（`PassViewerView`）。
///
/// **2026-11-14 判断（人間工学の点検・WCAG 2.5.1「指の動きだけに頼らない」）**: 前は次・前の乗車券へ行く方法が
/// 払うだけだった（読み上げの操作を除く）。払えない人・払うと回ってしまう人のために、下の「ありがとう」「すれちがい帳を開く」の
/// すぐ上（親指の届く帯）に「‹」「›」のボタンを置く。払う・回す操作は今のまま残す（速さの境目 `PassSpinGesture` は変えない）。
/// 手数: 次へは「払う1回」→「払う1回、または押す1回」。
///
/// - 枚数は上の眉の下（親指から遠い）から、このボタンの間へ移す
/// - 最初では「‹」、最後では「›」を押せなくする（板の「使えないとき 32%」で薄く・読み上げでは「淡色」と読まれる）
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum PassViewerPager {

    /// 押せない側の濃さ（板 Components「01 ボタン」の使えないとき 32%）
    static let disabledOpacity = 0.32

    static let previousIdentifier = "pass.viewer.previous"
    static let nextIdentifier = "pass.viewer.next"
    static let countIdentifier = "pass.viewer.count"

    static var previousLabel: String { L("前の乗車券", "Previous ticket") }
    static var nextLabel: String { L("次の乗車券", "Next ticket") }

    /// 前へ行けるか（最初の1枚では行けない）
    static func canGoBack(index: Int, count: Int) -> Bool {
        count > 0 && index > 0
    }

    /// 次へ行けるか（最後の1枚では行けない）
    static func canGoForward(index: Int, count: Int) -> Bool {
        index + 1 < count
    }

    /// 並びから券が抜けたあとの位置。見ている券が残っていればその券、抜けたなら次に残っている券、
    /// 後ろに1枚も無ければいちばん後ろの券。**1枚も残っていなければ nil**（画面を閉じる）。
    ///
    /// 数だけで詰めない（2026-12-30）: ブロックで同じ人の券が一度に何枚か抜けると、見ていた所より前が抜けた分だけ
    /// 先の券へ飛んでいた
    static func position(after index: Int, from old: [String], to new: [String]) -> Int? {
        guard !new.isEmpty else { return nil }
        for id in old.dropFirst(max(0, index)) {
            if let next = new.firstIndex(of: id) { return next }
        }
        return new.count - 1
    }

    /// 「1 / 7」と「枚」。数は白、単位は小さい灰色で描くので分けて返す（つなげて読むと「1 / 7枚」）
    static func countParts(index: Int, count: Int) -> (number: String, unit: String) {
        (L("\(index + 1) / \(count)", "\(index + 1) of \(count)"), L("枚", ""))
    }
}
