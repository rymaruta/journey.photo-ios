import SwiftUI

/// 行きたい場所の観光スポットを読めなかったときの言葉（マイページ、メニューの地図、マップのシートで同じ）
enum WishSpotIndexText {
    static var failed: String { L("観光スポットを読み込めませんでした", "Couldn't load photo spots") }
    static var partlyFailed: String { L("一部の観光スポットを読み込めませんでした", "Some photo spots couldn't be loaded") }
    static var reading: String { L("観光スポットを読み込んでいます", "Loading photo spots") }

    /// 撮影地のもとになる公開の写真を読めず、1行も並べられないとき
    static var placesFailed: String { L("行きたい場所を読み込めませんでした", "Couldn't load your places") }

    static func errorTitle(_ phase: WishSpotIndex.Phase) -> String { phase == .current ? placesFailed : failed }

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

/// 1行も並べられないときの失敗の画面（マップのシートとメニューの地図）。何を読めなかったかを見出しで言い分ける
struct WishPlacesError: View {
    let phase: WishSpotIndex.Phase
    /// 写真を読み直している最中か
    var isLoadingPhotos = false
    let retry: () -> Void

    var body: some View {
        ErrorBanner(title: WishSpotIndexText.errorTitle(phase), message: ErrorBanner.defaultMessage,
                    isBusy: phase == .retrying || isLoadingPhotos, retryIdentifier: "wishSpots.retry", retry: retry)
    }
}

/// 並べられる行があるときに、その上に出す帯。1行も無いときは `WishPlacesError` か骨組み
struct WishSpotIndexBand: View {
    let phase: WishSpotIndex.Phase
    /// 観光スポットの索引が手元にあるか（あれば「一部の」と言う）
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
