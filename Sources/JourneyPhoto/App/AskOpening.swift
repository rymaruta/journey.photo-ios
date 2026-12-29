import Foundation

/// 「AI に頼む」を押されたときにすること。メニューが出ていれば、閉じ終えてから開く
/// （閉じている途中に開こうとすると、SwiftUI が黙って無視して「開いている」の印だけが残る）
enum AskOpening: Equatable {
    /// もうメニューの閉じ終わりを待っている（続けて2回押した）
    case waiting
    case closeMenuFirst
    case open

    /// - Parameters:
    ///   - pending: メニューが閉じたら開く、と決めてある
    ///   - presenting: 何かの画面が上に出ている（閉じている途中も含む）。出ていないのに `pending` が残っていれば待たずに開く
    static func next(menuShown: Bool, pending: Bool, presenting: Bool) -> AskOpening {
        guard presenting else { return .open }
        if pending { return .waiting }
        return menuShown ? .closeMenuFirst : .open
    }
}
