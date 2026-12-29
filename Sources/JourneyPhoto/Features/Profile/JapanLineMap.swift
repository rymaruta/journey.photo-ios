import SwiftUI

/// マイページの旅の記録の一行に置く、小さい日本地図（2026-12-28・案「一行」）。行った県は真鍮、まだの県は灰。
/// 見るだけ（押せる地図は行った県の画面）。`.equatable()` を付けて、県が変わったときだけ描き直す
struct JapanLineMap: View, Equatable {

    let visited: Set<String>

    /// 形は1回だけ、画面の処理の外で作って控える（同梱の JSON の読み込みを含む）。できるまでは場所だけ取る
    private static var made: JapanLineMapShapes?
    @State private var shapes = JapanLineMap.made

    nonisolated static let width: CGFloat = 33
    /// まだの県の灰（黒地で #474747 ほど。この大きさでは地図の画面の地の色だと見えない）
    nonisolated static let restWhite = 0.28

    nonisolated static func == (a: JapanLineMap, b: JapanLineMap) -> Bool { a.visited == b.visited }

    var body: some View {
        Canvas { ctx, _ in
            for piece in shapes?.pieces ?? [] {
                ctx.fill(piece.path, with: .color(visited.contains(piece.prefecture)
                                                  ? WebTheme.accent : Color.white.opacity(Self.restWhite)))
            }
        }
        .frame(width: Self.width, height: Self.width * JapanLineMapShapes.aspect)
        .accessibilityHidden(true)
        .task {
            guard shapes == nil else { return }
            if Self.made == nil {
                Self.made = await OffMain.run { PrefectureMapGeometry.bundled.map { JapanLineMapShapes($0, width: Self.width) } }
            }
            shapes = Self.made
        }
    }
}

/// 決まった幅に縮めた県の形
struct JapanLineMapShapes: Sendable {
    struct Piece: Sendable {
        let prefecture: String
        let polygons: [[CGPoint]]
        let path: Path
    }

    let pieces: [Piece]

    /// 縦と横の比（読み終える前に場所を取る。実際の形との差は試験で見張る）
    static let aspect: CGFloat = 1.13
    /// これより近い点はまとめる（1 画素より細かい線は見えない）
    static let step: CGFloat = 0.3

    init(_ geometry: PrefectureMapGeometry, width: CGFloat) {
        let scale = width / geometry.size.width
        pieces = geometry.pieces.map { piece in
            let polygons = Self.thinned(piece.polygons, scale: scale)
            var path = Path()
            for polygon in polygons {
                path.move(to: polygon[0])
                for point in polygon.dropFirst() { path.addLine(to: point) }
                path.closeSubpath()
            }
            return Piece(prefecture: piece.prefecture, polygons: polygons, path: path)
        }
    }

    /// 縮めて点をまとめる。点が3つ残らない小さい島は落とすが、**県のいちばん大きい形は必ず残す**
    static func thinned(_ polygons: [[CGPoint]], scale: CGFloat) -> [[CGPoint]] {
        let scaled = polygons.map { $0.map { CGPoint(x: $0.x * scale, y: $0.y * scale) } }
        let kept = scaled.compactMap { polygon -> [CGPoint]? in
            var out: [CGPoint] = []
            for point in polygon {
                if let last = out.last, abs(point.x - last.x) + abs(point.y - last.y) < step { continue }
                out.append(point)
            }
            return out.count >= 3 ? out : nil
        }
        guard kept.isEmpty else { return kept }
        return scaled.max { abs(PrefectureMapGeometry.signedArea($0)) < abs(PrefectureMapGeometry.signedArea($1)) }.map { [$0] } ?? []
    }
}
