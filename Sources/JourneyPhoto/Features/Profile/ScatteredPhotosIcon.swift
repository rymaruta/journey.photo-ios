import SwiftUI

/// 札「日常」の印: 散らばった写真（2026-12-31 owner が選んだ独自の絵。SF Symbols には無い）。24 の升目の線画。
/// 塗りの版（`filled`）は手前の1枚を塗り、写真の下の余白の線を地の黒で抜く（札を置く地はいつも黒）
struct ScatteredPhotosIcon: View {

    nonisolated static let name = "scattered.photos"
    nonisolated static let side: CGFloat = 21

    let filled: Bool

    private static let unit = side / 24
    private static let line = 1.7 * unit

    var body: some View {
        ZStack {
            ScatteredPhotosBack()
                .stroke(.foreground, style: StrokeStyle(lineWidth: Self.line, lineCap: .butt, lineJoin: .round))
            ZStack {
                if filled { RoundedRectangle(cornerRadius: 1.6 * Self.unit).fill(.foreground) }
                RoundedRectangle(cornerRadius: 1.6 * Self.unit).stroke(.foreground, lineWidth: Self.line)
                Capsule()
                    .fill(filled ? AnyShapeStyle(Color.black) : AnyShapeStyle(.foreground))
                    .frame(width: 13.45 * Self.unit, height: 1.45 * Self.unit)
                    .offset(y: 3.05 * Self.unit)
            }
            .frame(width: 12 * Self.unit, height: 12.9 * Self.unit)
            .rotationEffect(.degrees(10))
            .position(x: 15 * Self.unit, y: 14.25 * Self.unit)
        }
        .frame(width: Self.side, height: Self.side)
    }
}

/// 後ろの1枚の、手前の写真に隠れない縁
private struct ScatteredPhotosBack: Shape {
    private nonisolated static let points: [(CGFloat, CGFloat)] = [
        (6.46, 16.05), (5.64, 16.26), (5.22, 16.30), (4.81, 16.24), (4.43, 16.08), (4.10, 15.82), (3.85, 15.48), (3.70, 15.09),
        (1.43, 5.97), (1.38, 5.56), (1.44, 5.14), (1.61, 4.76), (1.87, 4.43), (2.20, 4.18), (2.59, 4.03),
        (10.16, 2.14), (10.58, 2.10), (10.99, 2.16), (11.37, 2.32), (11.70, 2.58), (11.95, 2.92), (12.10, 3.31), (12.56, 5.14),
    ]

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        let points = Self.points.map { CGPoint(x: rect.minX + $0.0 * unit, y: rect.minY + $0.1 * unit) }
        var path = Path()
        path.move(to: points[0])
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }
}
