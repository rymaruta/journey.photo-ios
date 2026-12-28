import SwiftUI

/// 行きたい場所の観光スポットを読めなかったときの言葉（マイページ、メニューの地図、マップのシートで同じ）
enum WishSpotIndexText {
    static var failed: String { L("観光スポットを読み込めませんでした", "Couldn't load photo spots") }
    static var partlyFailed: String { L("一部の観光スポットを読み込めませんでした", "Some photo spots couldn't be loaded") }
    static var reading: String { L("観光スポットを読み込んでいます", "Loading photo spots") }

    /// マイページの失敗（見出しを足さない形なので、1つの文にする）
    static var failedMessage: String {
        failed + L("。", ". ") + Labels.Common.checkConnection
    }

    /// 帯の1行。言うことが無ければ nil（帯を出さない）
    static func band(_ phase: WishSpotIndex.Phase, hasSpots: Bool) -> String? {
        switch phase {
        case .firstRead, .current: return nil
        case .catchingUp: return reading
        case .failed, .retrying: return hasSpots ? partlyFailed : failed
        }
    }
}

/// 並べられる行があるときに、その上に出す帯。1行も無いときは `ErrorBanner` か骨組み
struct WishSpotIndexBand: View {
    let phase: WishSpotIndex.Phase
    /// 観光スポットの行が1つでも出ているか
    let hasSpots: Bool
    let retry: () -> Void

    /// 帯の1行。言うことが無ければ nil（帯を出さない）
    var title: String? { WishSpotIndexText.band(phase, hasSpots: hasSpots) }
    /// 読んでいる間は「もう一度」を止める
    var isBusy: Bool { phase == .catchingUp || phase == .retrying }

    var body: some View {
        if let title {
            JPStateBand(kind: phase == .catchingUp ? .empty(symbol: "hourglass") : .partial, title: title,
                        isBusy: isBusy, actionIdentifier: "wishSpots.retry", action: retry)
        }
    }
}
