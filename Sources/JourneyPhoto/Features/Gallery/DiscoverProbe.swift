import SwiftUI

// MARK: - UI テストのときだけ（`PreviewSession.discoverProbe`）

/// 文字の段の左右の端と、題の行（画面の座標）。写真ごとに覚える
final class DiscoverProbe: ObservableObject {
    enum Side { case caption, column, title }
    @Published var captionMinX: [String: CGFloat] = [:]
    @Published var columnMaxX: [String: CGFloat] = [:]
    @Published var titleFrame: [String: CGRect] = [:]
}

/// 場所名の段の左端、右の列の右端、題の行を測る。UI テストのときだけ。ふだんは何も足さない
struct DiscoverEdgeProbe: ViewModifier {
    let id: String
    let side: DiscoverProbe.Side
    let probe: DiscoverProbe

    func body(content: Content) -> some View {
        if PreviewSession.discoverProbe {
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                switch side {
                case .caption: probe.captionMinX[id] = frame.minX
                case .column: probe.columnMaxX[id] = frame.maxX
                case .title: probe.titleFrame[id] = frame
                }
            }
        } else {
            content
        }
    }
}

/// 見えている写真の形、文字の段の左右の端、題の行の中心（横と縦）を出す見えない要素（`discover.probe`）。
/// 1枚は読み上げで1つの要素なので、UI テストは題の行を名指しできない。押す所をここから読む
struct DiscoverProbeLabel: View {
    @ObservedObject var probe: DiscoverProbe
    let current: String?
    let landscape: Bool?

    var body: some View {
        Text(".")
            .font(.caption2)
            .foregroundStyle(Color.clear)
            .allowsHitTesting(false)
            .accessibilityIdentifier("discover.probe")
            .accessibilityValue(value)
    }

    private var value: String {
        guard let current, let landscape else { return "none" }
        let left = probe.captionMinX[current].map { String(Int($0.rounded())) } ?? "?"
        let right = probe.columnMaxX[current].map { String(Int($0.rounded())) } ?? "?"
        let title = probe.titleFrame[current].map { "\(Int($0.midX.rounded())) \(Int($0.midY.rounded()))" } ?? "? ?"
        return "\(landscape ? "landscape" : "portrait") \(left) \(right) \(title)"
    }
}
