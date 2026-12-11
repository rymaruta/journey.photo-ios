import SwiftUI

/// 貼ったラベルの層（胴の座標・360×268）。**正面の胴（`TrunkBoxView`）と背面（`TrunkFaceView`）で同じ描き方**
/// （2026-12-11 背面にもラベルを貼る）。並びは `TrunkPlacement.layout`（面ごと）で作って渡す。
///
/// 古いものが下。ラベルの id で見分ける（何番目かで見分けると、はがした直後に前のラベルが残る・`TrunkSlots.Placed.id`）
struct TrunkLabelsLayer: View {
    let placed: [TrunkSlots.Placed]
    /// 描かないラベル（自分の手で貼る画面で、指で持ち上げている1枚）
    var hidden: String?
    /// 動かしてよれたラベル（id → よれの強さ 0〜1）
    var wrinkles: [String: Double] = [:]
    /// 貼った瞬間に押さえる1枚と、その大きさ
    var pop: String?
    var popScale: Double = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(placed) { p in
                if p.label.id != hidden {
                    TrunkLabelView(label: p.label, w: p.w, h: p.h, age: p.age, rot: p.rot,
                                   wrinkle: wrinkles[p.label.id] ?? 0)
                        // 中身が同じラベルは描き直さない（2026-12-11 軽量化・#870）
                        .equatable()
                        .scaleEffect(p.label.id == pop ? popScale : 1)
                        .position(x: p.x + p.w / 2, y: p.y + p.h / 2)
                }
            }
        }
        .frame(width: TrunkLooks.bodyWidth, height: TrunkLooks.bodyHeight, alignment: .topLeading)
    }
}
