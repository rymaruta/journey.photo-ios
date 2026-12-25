import SwiftUI

/// シャッターの押し方（2026-12-22）。ふつうに押すと、指を離したときに今までどおり1枚。押し続けている間は続けて撮る。
///
/// `Button` のまま押し方だけを替えるので、読み上げ、音声コントロール、外付けのキーボードからは、今までどおり
/// 「撮影」のボタンとして1枚撮れる。押し続けはシャッターの上で触れた指だけを読み、始まったら、指が外へ出ても
/// 離すまで続ける（映像の上の指の割り当てとはぶつからない）。
///
/// 読み分けの決まりは `BurstShooting.Press`
struct ShutterPressStyle: PrimitiveButtonStyle {

    /// 押し続けたときに続けて撮るか（前の写真を重ねている間は1枚だけ）
    let holds: Bool
    /// 押し続けた（続けて撮り始める）
    let onHold: () -> Void
    /// 指を離した、取り消された
    let onEnd: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        ShutterPressArea(label: configuration.label, holds: holds, onTap: { configuration.trigger() },
                         onHold: onHold, onEnd: onEnd)
    }
}

private struct ShutterPressArea<Label: View>: View {

    let label: Label
    let holds: Bool
    let onTap: () -> Void
    let onHold: () -> Void
    let onEnd: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    /// 指が触れている間だけ true（取り消されても自動で戻る）
    @GestureState private var touching = false
    @State private var press = BurstShooting.Press()
    @State private var holdTask: Task<Void, Never>?

    var body: some View {
        label
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, state, _ in state = true }
                .onChanged { _ in touched() }
                .onEnded { value in
                    let size = Double(ComposeGuideView.shutterSize)
                    finish(press.lift(inside: BurstShooting.isOnShutter(x: Double(value.location.x),
                                                                        y: Double(value.location.y), size: size)))
                })
            .onChange(of: touching) { _, now in if !now { checkCancelled() } }
            // 撮り終えて次を撮れるようになったら、残った状態を持ち越さない（指が触れたまま選ぶ画面が開いた）
            .onChange(of: isEnabled) { _, now in if now, !touching { finish(press.cancel()) } }
            .onDisappear { finish(press.cancel()) }
    }

    private func touched() {
        guard isEnabled, press.touch(), holds else { return }
        holdTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(BurstShooting.holdSeconds * 1_000_000_000))
            guard !Task.isCancelled, press.held() else { return }
            onHold()
        }
    }

    /// 指が取り消された（`onEnded` が来ない）ときの後始末。ふつうに離したときは `onEnded` が先に片づけるので、
    /// 一拍おいて、まだ残っていたら終える（映像の指の `touchActivityChanged` と同じ）
    private func checkCancelled() {
        Task { @MainActor in
            guard !touching else { return }
            finish(press.cancel())
        }
    }

    private func finish(_ release: BurstShooting.Press.Release) {
        holdTask?.cancel()
        holdTask = nil
        switch release {
        case .single: onTap()
        case .endHold: onEnd()
        case .nothing: break
        }
    }
}
