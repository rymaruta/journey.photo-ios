import SwiftUI

/// 会話の「＋」で行きたい場所、旅行プランが0件のときの一手の行き先（2026-12-26）。
///
/// どちらも**会話の上に重ねる**ので、戻れば会話、書きかけの文、開いたトレイがそのまま残る。
/// - 観光スポットを探す: 47都道府県の画面を積む。地図のタブへは移らない（受信箱のシートが閉じ、会話に戻れなくなる）
/// - 旅行プランを作る: いつもの作る画面。保存したら、板が閉じ切ってからそのプランを積む
struct DMAttachExits: ViewModifier {
    @Binding var findingSpots: Bool
    @Binding var makingPlan: Bool
    let plans: TripPlansModel
    /// 書きかけの旅行プランを残す持ち主
    let owner: String?
    let onMade: (String) -> Void
    /// 保存せずに閉じた。返事だけを失って、サーバーには出来ていることがあるので読み直す（`TripPlansView` と同じ）
    let onClosedUnsaved: () -> Void

    /// 保存したプラン。**板が閉じ切ってから積む**（閉じている途中に積むと捨てられる・`TripPlansView` と同じ）
    @State private var made: String?
    /// 47都道府県の画面の箱（渡す物は変わらないので、作り直さない・`PageBox`）
    @StateObject private var finder = PageBox(target: SpotDestination.prefectures, input: .none)

    /// 板が閉じ切った
    func closed(made planId: String?) {
        guard let planId else { return onClosedUnsaved() }
        onMade(planId)
    }

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $findingSpots) {
                PageHost(box: finder)
            }
            .fullScreenCover(isPresented: $makingPlan, onDismiss: {
                let planId = made
                made = nil
                closed(made: planId)
            }) {
                TripCreateView(plans: plans, draftOwner: owner) { planId in
                    guard makingPlan else { return }
                    made = planId
                    makingPlan = false
                }
            }
    }
}
