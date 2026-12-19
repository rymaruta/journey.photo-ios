import SwiftUI

/// 投稿の知らせの下に足す、その県の自分の写真の列（`PostedShelf`・頁32 下の案8）。
///
/// - 前の写真が左に並び、今の写真が右から滑り込む（白の縁）
/// - 「山形県のあなたの写真」と、数が前の数から今の数へくるっと上がる（`numericText`）。軽く震える
/// - 「動きを減らす」では滑り込みも数の回りもせず、最初から今の形で出す（震えは残す）
/// - 自分の写真だけを並べる（他人の写真は出さない）
struct PostedShelfRow: View {
    let shelf: PostedShelf

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false

    private static let side: CGFloat = 40

    var body: some View {
        HStack(spacing: JPSpace.xs) {
            HStack(spacing: 6) {
                ForEach(Array(shelf.thumbs.dropLast().enumerated()), id: \.offset) { _, url in
                    thumb(url, isNew: false)
                }
                if let newest = shelf.thumbs.last, arrived {
                    thumb(newest, isNew: true)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .frame(minWidth: Self.side * CGFloat(shelf.thumbs.count) + 6 * CGFloat(max(0, shelf.thumbs.count - 1)),
                   alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(PostedShelfText.title(shelf.prefecture))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
                Text(PostedShelfText.count(arrived ? shelf.after : shelf.before))
                    .font(JPFont.footnote.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(arrived ? shelf.after : shelf.before)))
                    .foregroundStyle(WebTheme.foreground)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PostedShelfText.spoken(shelf))
        .accessibilityIdentifier("toast.shelf")
        .sensoryFeedback(.impact(weight: .light), trigger: arrived)
        .task {
            if reduceMotion {
                arrived = true
            } else {
                try? await Task.sleep(nanoseconds: 300_000_000)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { arrived = true }
            }
        }
    }

    private func thumb(_ url: URL, isNew: Bool) -> some View {
        RemoteImage(url: url)
            .frame(width: Self.side, height: Self.side)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay {
                if isNew { RoundedRectangle(cornerRadius: 10).strokeBorder(WebTheme.foreground, lineWidth: 2) }
            }
            .accessibilityHidden(true)
    }
}
