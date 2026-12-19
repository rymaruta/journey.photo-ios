import SwiftUI

/// 留守の間に届いたもの（`AwayDigest`・頁32 下の案5）。ホームの上に出すガラスの札。
///
/// - 上から降りてきて、顔が並び、数が 0 からくるっと上がる（`numericText`）。軽く震える
/// - 押すとお知らせを開く。上へ払うと閉じる。4秒で消える
/// - ガラスの上なので字は白（真鍮は黒地の上だけ）
/// - 「動きを減らす」では数を最初から出す（震えは残す）
/// - 読み上げは1つの要素（「留守の間に、いいね 23件、コメント 4件。お知らせを開く」）
struct AwayDigestBanner: View {
    let digest: AwayDigest
    let open: () -> Void
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var counted = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: JPSpace.s) {
                if !digest.faces.isEmpty { faces }
                VStack(alignment: .leading, spacing: 2) {
                    Text(AwayDigestText.eyebrow)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                    HStack(spacing: 12) {
                        ForEach(digest.parts) { part in
                            HStack(spacing: 4) {
                                Text(part.label)
                                Text("\(counted ? part.count : 0)")
                                    .font(JPFont.footnote.weight(.semibold).monospacedDigit())
                                    .contentTransition(.numericText(value: Double(counted ? part.count : 0)))
                            }
                        }
                    }
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
            }
            .padding(.leading, JPSpace.s)
            .padding(.trailing, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(WebTheme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { value in
            if value.translation.height < -16 { close() }
        })
        .padding(.horizontal, JPSpace.s)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AwayDigestText.spoken(digest))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(named: AwayDigestText.close) { close() }
        .accessibilityIdentifier("awayDigest")
        .sensoryFeedback(.impact(weight: .light), trigger: counted)
        .task(id: digest.id) {
            if reduceMotion {
                counted = true
            } else {
                try? await Task.sleep(nanoseconds: 250_000_000)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { counted = true }
            }
            try? await Task.sleep(nanoseconds: UInt64(AwayDigestGate.seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            close()
        }
    }

    /// 顔（新しい順・少し重ねる・黒の縁）
    private var faces: some View {
        HStack(spacing: -8) {
            ForEach(digest.faces) { face in
                DMAvatar(userId: face.id, name: face.name, size: 30)
                    .overlay(Circle().strokeBorder(WebTheme.background, lineWidth: 2))
            }
        }
        .accessibilityHidden(true)
    }
}
