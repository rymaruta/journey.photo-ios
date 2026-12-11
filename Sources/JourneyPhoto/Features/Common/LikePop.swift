import SwiftUI

/// いいねの手応え（案1「いいねの手触り」・2026-12-11・板 15a）。
///
/// いいねを**付けた**瞬間に、次の3つをまとめて出す:
///
/// 1. 軽く震える（`sensoryFeedback(.impact(weight: .light))`）
/// 2. ハートが一度弾む（大きく → ばねで戻す。ストーリーの反応のハート `popHeart` と同じ形）
/// 3. 真鍮の粒が6つ、ハートの周りへ散る（0.5秒で消える）
///
/// 決まり:
/// - **取り消しでは何も出さない**（震えも弾みも無し・板 15a の付箋）。呼ぶ側は「付けた」ときだけ `pops` を増やす
/// - **「動きを減らす」では弾みと粒を止める。** 震えは動きではないので残す
/// - 粒は飾りなので、読み上げと押す範囲から外す
///
/// 使い方: ハートの絵に `.likePop(pops)` を付け、付けたときに `pops += 1` する。
/// 読み込みや他の画面で灯った（サーバーの値が来た）ときは増やさない——押した人にだけ返す手応え
struct LikePopModifier: ViewModifier {

    /// 付けた回数。増えたときだけ手応えを出す（減らさない・0 に戻さない）
    let pops: Int
    /// 粒が散る距離（pt）。ハートの大きさに合わせる
    var spread: CGFloat = LikePop.spread

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var popped = false
    /// 今まさに散っている粒の回（散り終えたら nil）。**画面に戻ったときに粒をもう一度出さない**ため、
    /// `pops` ではなく、押したときだけ立てる値で描く
    @State private var burst: Int?

    func body(content: Content) -> some View {
        content
            .scaleEffect(popped ? LikePop.popScale : 1)
            .overlay {
                if let burst {
                    LikeSparkBurst(spread: spread)
                        .id(burst)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: pops)
            .onChange(of: pops) { old, new in
                guard new > old, !reduceMotion else { return }
                pop(new)
            }
    }

    private func pop(_ round: Int) {
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { popped = true }
        burst = round
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(LikePop.popHoldMs))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { popped = false }
            try? await Task.sleep(for: .milliseconds(LikePop.sparkMs))
            // 後から次の回が始まっていたら、その回の粒は消さない
            if burst == round { burst = nil }
        }
    }
}

/// 数と時間（試験から読む）
enum LikePop {
    /// 弾んだときの大きさ（ストーリーの反応のハートと同じ 1.3）
    static let popScale: CGFloat = 1.3
    /// 大きいまま止める時間（ミリ秒）
    static let popHoldMs = 160
    /// 粒が散り終えるまでの残り（ミリ秒）。弾みの戻りと合わせて約 0.5 秒
    static let sparkMs = 360
    /// 粒の数
    static let sparkCount = 6
    /// 粒が散る既定の距離（pt）
    static let spread: CGFloat = 18

    /// 粒 `index` の向き（ラジアン）。真上から時計回りに等分する
    static func sparkAngle(_ index: Int, of count: Int = sparkCount) -> Double {
        guard count > 0 else { return 0 }
        return Double(index) / Double(count) * 2 * .pi - .pi / 2
    }
}

/// 真鍮の粒（飾り）。出たときに外へ広がりながら消える
private struct LikeSparkBurst: View {
    let spread: CGFloat
    @State private var out = false

    var body: some View {
        ZStack {
            ForEach(0..<LikePop.sparkCount, id: \.self) { index in
                let angle = LikePop.sparkAngle(index)
                Circle()
                    .fill(WebTheme.accent)
                    .frame(width: 5, height: 5)
                    .offset(x: out ? cos(angle) * spread : 0, y: out ? sin(angle) * spread : 0)
                    .opacity(out ? 0 : 1)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) { out = true }
        }
    }
}

extension View {
    /// いいねを付けたときの手応え（震え・弾み・真鍮の粒）。`LikePopModifier` の注記
    func likePop(_ pops: Int, spread: CGFloat = LikePop.spread) -> some View {
        modifier(LikePopModifier(pops: pops, spread: spread))
    }
}
