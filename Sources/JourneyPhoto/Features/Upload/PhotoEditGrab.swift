import SwiftUI

/// 編集画面の点や枠を引く指の控え（切り抜きの枠と四隅、トーンカーブの点・2026-12-30）。
///
/// - 引き始めの値を覚え、そこからの動きで決める
/// - **引けるのは1度に1つ。** 2本目の指で別の隅を引いても受けない（起点を取り合って枠が跳んでいた）。
///   受けなかった指は、離すまで受けない（途中から受けると、それまでの動きがもう一度足されて跳ぶ）
struct PhotoEditGrab<Handle: Hashable, Start> {
    private var held: (handle: Handle, start: Start)?
    private var refused: Set<Handle> = []

    /// いま引いている物
    var handle: Handle? { held?.handle }

    /// `handle` の指が動いた。引き始めの値を返す。ほかの指が先に引いていれば nil
    mutating func start(_ handle: Handle, at current: Start) -> Start? {
        if let held {
            if held.handle == handle { return held.start }
            refused.insert(handle)
            return nil
        }
        guard !refused.contains(handle) else { return nil }
        held = (handle, current)
        return current
    }

    /// `handle` の指が離れた（着信などで取り消された回も）。引いていた指なら true（1手にまとめる）
    mutating func end(_ handle: Handle) -> Bool {
        refused.remove(handle)
        guard held?.handle == handle else { return false }
        held = nil
        return true
    }
}

/// 点や枠を引く指。**取り消された回も `finished` を呼ぶ**——着信などで取り消されると `onEnded` が届かないので、
/// 触れているかを別に持つ（`PhotoColorWheelView` と同じ）。点ごとに1つ持つので、ほかの点の指が離れても混ざらない。
/// `.position` の後ろに付ける（付ける相手が指と一緒に動くと、動いた分が揺れる）
struct PhotoEditDrag: ViewModifier {
    var minimumDistance: CGFloat = 0
    let changed: (CGSize) -> Void
    let finished: () -> Void

    @GestureState private var touching = false

    func body(content: Content) -> some View {
        content
            .highPriorityGesture(
                DragGesture(minimumDistance: minimumDistance)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { changed($0.translation) }
                    .onEnded { _ in finished() }
            )
            .onChange(of: touching) { _, now in if !now { finished() } }
            // 引いている途中で札や板が替わったら、離したことにして1手にまとめる
            .onDisappear(perform: finished)
    }
}
