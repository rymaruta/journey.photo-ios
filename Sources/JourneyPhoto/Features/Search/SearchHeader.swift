import Foundation

/// 探すの頭（明朝の「探す」・探す欄・範囲のチップ）の出し方。
///
/// - 大見出しは、**下へ送ったら・字を打ったら畳む**（頭に戻って空なら出し直す）
/// - 範囲のチップは**検索を送ってから**出す。範囲を選んだまま字を消したら、外せるように残す
/// - **欄に焦点がある間は、大見出しも範囲のチップも出さない**（候補 `SearchSuggestionsView` を画面の上から出す）
enum SearchHeader {

    /// 畳み始める送りの量（頭の印が見えている枠の上からこれだけ上へ出たら畳む）
    static let collapseAfter: CGFloat = 24
    /// 出し直す送りの量（畳んだ・出したを行き来して頭がちらつかないよう、戻すのはほぼ頭まで戻ってから）
    static let expandBefore: CGFloat = 4

    /// 下へ送ったか。`top` は結果の頭の印の、送りの枠の中での上端（下へ送るほど負に大きい）
    static func scrolledDown(top: CGFloat, was: Bool) -> Bool {
        was ? top < -expandBefore : top < -collapseAfter
    }

    static func showsTitle(scrolledDown: Bool, query: String, focused: Bool = false) -> Bool {
        !scrolledDown && isBlank(query) && !focused
    }

    static func showsScopeChips(query: String, scopeIsAll: Bool, focused: Bool = false) -> Bool {
        !focused && (!isBlank(query) || !scopeIsAll)
    }

    private static func isBlank(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
