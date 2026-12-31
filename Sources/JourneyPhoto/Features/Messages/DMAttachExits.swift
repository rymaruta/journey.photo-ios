import SwiftUI

/// 会話の「＋」で行きたい場所が0件のときの一手の行き先（2026-12-26）。47都道府県の画面を**会話の上に積む**ので、
/// 戻れば会話、書きかけの文、開いたトレイがそのまま残る。地図のタブへは移らない（受信箱のシートが閉じ、会話に戻れなくなる）
struct DMAttachExits: ViewModifier {
    @Binding var findingSpots: Bool

    /// 47都道府県の画面の箱（渡す物は変わらないので、作り直さない・`PageBox`）
    @StateObject private var finder = PageBox(target: SpotDestination.prefectures, input: .none)

    func body(content: Content) -> some View {
        content
            .navigationDestination(isPresented: $findingSpots) {
                PageHost(box: finder)
            }
    }
}
