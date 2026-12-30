import SwiftUI

/// 「旅のいま」を開いたとき、前に戻ったとき、今日の場所が変わったときに、近くで撮った写真を見て
/// 「着いた」を付ける場所を渡す（決まりは `TripNowPhotos`）。
/// **ほかの画面がかぶさっている間は付けない**（6秒の「元に戻す」を見せないまま付けてしまう）。閉じたときに見る
struct TripNowPhotoArrivals: ViewModifier {
    let day: TripNowDay
    /// 画面が出ていて、経路の画面がかぶさっていない
    let isShown: Bool
    /// 札から開くカメラと投稿（かぶさっても、下の画面は「離れた」にならない）
    @ObservedObject var camera: TripNowCamera
    @ObservedObject var launcher: ComposeGuideLauncher
    /// まだ付けてよい場所の鍵。無ければ写真を読まない
    let wanted: @MainActor () -> Set<String>
    let found: @MainActor ([String: Date]) -> Void

    @Environment(\.scenePhase) private var scenePhase

    /// 読み直すきっかけ
    private struct Trigger: Equatable {
        let planId: String
        let ymd: String
        let keys: [String]
        let coords: [Photo.Coords?]
        let ready: Bool
    }

    /// 撮影地の位置が届くまで待つ（近くに並ぶ場所を見落として、違う場所に付けない）
    private var trigger: Trigger {
        Trigger(planId: day.planId, ymd: day.ymd, keys: day.stops.map(\.key), coords: day.stops.map(\.coords),
                ready: scenePhase == .active && day.placesSettled && isShown && launcher.launch == nil && !camera.showUpload)
    }

    func body(content: Content) -> some View {
        content.task(id: trigger) {
            guard trigger.ready else { return }
            // 読んでいる間にログアウトしたら、次の人に残さない
            let session = TripNowProgress.shared.session
            let arrivals = await TripNowPhotoReader.arrivals(day.stops, wanted: wanted(), ymd: day.ymd)
            guard !Task.isCancelled, session == TripNowProgress.shared.session, !arrivals.isEmpty else { return }
            found(arrivals)
        }
    }
}
