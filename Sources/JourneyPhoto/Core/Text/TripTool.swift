import Foundation

/// 旅の記録のタブの頭の、荷札の道具の列（札 #714）。**並びは決まった順、新しい道具は最後に足す**。
/// 2026-11-29 判断（札 #763）: 「スタンプ帳」の荷札はなくした（5 → 4）。スタンプ帳への入口は「行った県」の中
enum TripTool: String, CaseIterable, Identifiable {
    case plans, albums, trunk, passBook

    var id: String { rawValue }

    /// 画面の目印（UI テスト）。今までの行と同じ名前
    var identifier: String {
        switch self {
        case .plans: return "trips.plans"
        case .albums: return "trips.albums"
        case .trunk: return "trips.trunk"
        case .passBook: return "trips.passBook"
        }
    }

    var title: String {
        switch self {
        case .plans: return L("旅行プラン", "Trip plans")
        case .albums: return Labels.Navigation.albums
        case .trunk: return TrunkEntryText.title
        case .passBook: return L("すれちがい帳", "Pass book")
        }
    }

    /// 列に出す道具。トランクは口が読めたことのある人だけ（`TrunkAvailability`）
    static func shown(trunkAvailable: Bool) -> [TripTool] {
        allCases.filter { $0 != .trunk || trunkAvailable }
    }

    /// 荷札を折り返して並べるか（横に送らない）。**アクセシビリティの大きさの字のときだけ**。
    /// 2026-11-23 判断（Mac run 1765 の `testCapturesTrunkLargeText`）: 大きな字では荷札が伸び、横に送る列では
    /// 3枚目の「旅のトランク」から先が画面の右の外に出て、送らないと見えず押せなかった。入口を隠さないよう、全部を画面の中に並べる
    static func wrapsTags(isAccessibilitySize: Bool) -> Bool {
        isAccessibilitySize
    }
}
