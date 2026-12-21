import SwiftUI

/// 三分割の線（縦2本・横2本）。構図の目安として写真の上に重ねる、**見た目だけ**の部品。
///
/// 使う所（2026-12-21 に切り抜きの枠から切り出して1つにした。同じ線を二度書かない）:
///  - 写真の切り抜きの枠（`PhotoCropOverlay`）: 枠を引いている間
///  - ストーリーを作る画面（`StoryCanvas`）: 文字を打っている間と、文字・札・スタンプを指で動かしている間
///    （出す条件は `StoryTextEditing.showsThirdsGrid`。owner「文字書くときとかなど写真にグリッドでたほうがいいね」）
///
/// 写真の上なので白だけ（白 60%・0.5pt。デザインシステム「黒塗りの真鍮」: 写真の上に真鍮を置かない）。
/// 指に触れず、読み上げにも出さない。**書き出しには描かない**——焼き込み・動画の重ね・下書き・送る物は
/// データ（札・線・合わせ方・フィルター）から描き直し、画面を写さない（`Tools/check-config.py` が見張る）
struct ThirdsGrid: Shape {

    /// 1本の線の両端
    struct Segment: Equatable {
        let from: CGPoint
        let to: CGPoint
    }

    /// `rect` を三等分する線。縦2本（左から）・横2本（上から）の順
    static func segments(in rect: CGRect) -> [Segment] {
        let vertical = (1...2).map { i -> Segment in
            let x = rect.minX + rect.width * CGFloat(i) / 3
            return Segment(from: CGPoint(x: x, y: rect.minY), to: CGPoint(x: x, y: rect.maxY))
        }
        let horizontal = (1...2).map { i -> Segment in
            let y = rect.minY + rect.height * CGFloat(i) / 3
            return Segment(from: CGPoint(x: rect.minX, y: y), to: CGPoint(x: rect.maxX, y: y))
        }
        return vertical + horizontal
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for segment in Self.segments(in: rect) {
                path.move(to: segment.from)
                path.addLine(to: segment.to)
            }
        }
    }
}

/// 三分割の線を、決まった見た目（白 60%・0.5pt）で描く。置いた枠いっぱいに引く
struct ThirdsGridLines: View {
    nonisolated static let opacity = 0.6
    nonisolated static let lineWidth = 0.5

    var body: some View {
        ThirdsGrid()
            .stroke(Color.white.opacity(Self.opacity), lineWidth: Self.lineWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
