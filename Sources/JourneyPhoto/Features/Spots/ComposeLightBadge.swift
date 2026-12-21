import SwiftUI

/// 構図を重ねて撮るカメラの上の「**光の残り時間**」の札（頁40 案3・2026-12-19・板 40e）。中身は `ComposeLight`。
///
/// - ガラスの札（高さ 44・角 22）に太陽の印と「夕方のいい光」、真鍮の「あと18分」。その下に細い進み具合の棒
///   （幅 150・高さ 3・白 22% の地に真鍮）、さらに下に白 85% の小さな一文「このあと 17:08 に日の入り、17:36 までブルーアワー」
/// - いい光（ゴールデンアワー）の最中だけ、縁を真鍮にして、ゆっくり光らせる（2.4秒で行き来）。
///   **「視差効果を減らす」では光らせない**（縁の色だけ残す）
/// - 1分ごとに描き直す（`TimelineView(.everyMinute)`。細かい更新はしない）
/// - 出さないとき（昼、夜、白夜、極夜）は何も描かない
/// - 読み上げは札と一文を1つにまとめる。映像のタップ（ピント）を邪魔しないよう、指は下へ通す
struct ComposeLightBadge: View {
    let place: ComposeLight.Place

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    /// 板の進み具合の棒の幅と高さ
    static let barWidth: CGFloat = 150
    static let barHeight: CGFloat = 3
    /// 札の高さ（押せる物と同じ 44）
    static let height: CGFloat = 44

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let badge = ComposeLight.badge(at: place, now: context.date) {
                content(badge)
            }
        }
        .allowsHitTesting(false)
    }

    private func content(_ badge: ComposeLight.Badge) -> some View {
        VStack(spacing: 6) {
            pill(badge)
            if let progress = badge.progress { bar(progress) }
            if let note = badge.note {
                Text(note)
                    .font(JPFont.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: Color.black.opacity(0.8), radius: 1.5, x: 0, y: 1)
                    .padding(.top, 2)
                    .padding(.horizontal, 24)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(badge.spoken)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("composeGuide.light")
    }

    private func pill(_ badge: ComposeLight.Badge) -> some View {
        HStack(spacing: 8) {
            // 🔴 **写真の上なので白**（2026-12-21 owner「おすすめで」）。真鍮は黒い地の上だけ（CLAUDE.md・写真の上では読めない）。
            // 板 40f は真鍮で描いていたが、決まりに合わせて白にした
            Image(systemName: "sun.max")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WebTheme.foreground)
            Text(badge.title)
                .font(JPFont.body.weight(.semibold))
                .foregroundStyle(WebTheme.foreground)
            Text(badge.remaining)
                .font(JPFont.number(15, weight: .semibold, relativeTo: .subheadline))
                .foregroundStyle(WebTheme.foreground)
        }
        .lineLimit(1)
        .minimumScaleFactor(WebTheme.minimumScale(forTextSize: JPTypeScale.footnote))
        .padding(.horizontal, 16)
        .frame(minHeight: Self.height)
        .jpGlass(in: Capsule())
        .overlay {
            if badge.glowing {
                Capsule().strokeBorder(Color.white.opacity(0.75), lineWidth: 1)
            }
        }
        // いい光の間だけ、白い光がゆっくり行き来する（板の jpGlow・0 → 6pt → 0。色は写真の上なので白）
        .shadow(color: Color.white.opacity(badge.glowing && pulse && !reduceMotion ? 0.35 : 0),
                radius: badge.glowing && pulse && !reduceMotion ? 6 : 0)
        .onChange(of: badge.glowing && !reduceMotion, initial: true) { _, on in
            if on {
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                // 止めるときは動きを付けない（行き来の途中で止まった光を残さない）
                withAnimation(nil) { pulse = false }
            }
        }
        // 札が消えたら止めておく（次に出たとき、止まったままの光から始めない）
        .onDisappear { pulse = false }
    }

    private func bar(_ progress: Double) -> some View {
        Capsule()
            .fill(Color.white.opacity(0.22))
            .frame(width: Self.barWidth, height: Self.barHeight)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(Color.white)
                    .frame(width: Self.barWidth * CGFloat(progress), height: Self.barHeight)
            }
            .clipShape(Capsule())
    }
}
