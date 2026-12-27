import SwiftUI

/// 「長押しでほかの反応」の案内（板 P41StoryViewNew・2026-12-27）。**この端末で1回だけ**、♡ の上に数秒出す
enum StoryReactionHint {

    static var text: String { L("長押しでほかの反応", "Hold for more reactions") }

    /// 開いてすぐは写真を見せ、少し待ってから出す
    static let delaySeconds: Double = 1
    static let seconds: Double = 4
    static let shownKey = "story.reactionHintShown"

    /// - Parameters:
    ///   - reacted: もう反応を送った1本（送り直せないので言わない）
    ///   - held: 止まっている間（読み込み中、返信を書いている間、シートの間、人から人へ回している間）
    ///   - voiceOver: 読み上げには ♡ の説明が同じことを言っている
    static func shouldShow(reacted: Bool, held: Bool, voiceOver: Bool, defaults: UserDefaults = .standard) -> Bool {
        !reacted && !held && !voiceOver && !defaults.bool(forKey: shownKey)
    }

    /// 出した印。長押しを使えた人にも付ける（もう知っている）
    static func markShown(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: shownKey)
    }
}

/// 案内の吹き出し（ガラス、写真の上なので白い字）。押しても下へ通し、再生は止めない
struct StoryReactionHintBubble: View {

    let reacted: Bool
    let held: Bool
    let voiceOver: Bool

    @State private var visible = false

    private var allowed: Bool { !reacted && !held && !voiceOver }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Color.clear.frame(width: 1, height: 1)
            if visible && allowed { bubble.storyTypeBoundary() }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: allowed) { await run() }
    }

    private func run() async {
        guard StoryReactionHint.shouldShow(reacted: reacted, held: held, voiceOver: voiceOver) else { return }
        try? await Task.sleep(for: .seconds(StoryReactionHint.delaySeconds))
        // 待つ間に止まった・離れた回は、まだ見せていないので次に回す
        guard !Task.isCancelled else { return }
        StoryReactionHint.markShown()
        withAnimation(.easeOut(duration: 0.2)) { visible = true }
        try? await Task.sleep(for: .seconds(StoryReactionHint.seconds))
        withAnimation(.easeOut(duration: 0.3)) { visible = false }
    }

    private var bubble: some View {
        Text(StoryReactionHint.text)
            .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .jpGlass(in: RoundedRectangle(cornerRadius: 18), border: 0.35)
            // しっぽ（板: 10 の四角を 45 度）。♡ の真ん中（右端から 22）を指す
            .overlay(alignment: .bottomTrailing) {
                Rectangle()
                    .fill(Color.black.opacity(0.55))
                    .frame(width: 10, height: 10)
                    .rotationEffect(.degrees(45))
                    .offset(x: -17, y: 5)
            }
            .fixedSize()
            .transition(.opacity)
    }
}
