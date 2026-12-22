import Foundation

/// 旅の一冊のたどった場所の図（`TripBookRouteCard`）の置き方。
///
/// 点は左から右へ等間隔、高さは交互（偶数番は低く・奇数番は高く）。**図の中は番号の丸だけ**。
///
/// 札 #859（2026-12-09 owner 承認）: 前は点の上下に2行の地名の札（「1日目」と地名）を置き、札が重ならないよう
/// 点を4つに間引いて図を高くしていた。地名は図の下の行（1か所1行・押すとその日へ飛ぶ）に移し、図は点と線の分の高さにした
enum TripRouteLayout {

    struct Layout: Equatable {
        let points: [CGPoint]
        let height: CGFloat
    }

    /// 端の点の内側への寄せ（板の波打つ線の見た目）
    static let inset: CGFloat = 44
    /// 図の縁から点の帯までの余白
    static let margin: CGFloat = 8
    /// 点の直径（番号の丸 `TripStyle.routeDot` より小さく見積もる線の帯）・高い点と低い点の差
    static let dot: CGFloat = 14
    static let amplitude: CGFloat = 28
    /// 番号の丸がはみ出さない上下の足し（丸は 18・点の帯は 14 で見積もる）
    static let pad: CGFloat = 4

    /// 図の高さ（点の帯と余白・案の頁の 76）
    static var height: CGFloat { margin + dot + amplitude + dot + margin + pad }

    static func layout(count: Int, width: CGFloat) -> Layout {
        let upperY = margin + dot / 2 + pad
        let lowerY = upperY + amplitude
        guard count > 0 else { return Layout(points: [], height: height) }

        // 2026-10-18: 三項の中に CGFloat の四則を連ねた式が型検査に約4秒かかった（Linux の模型で計測）。
        // 段に分けて型を書く（値: inset + span × index ÷ (count − 1)、1つなら真ん中）
        let span: CGFloat = max(0, width - inset * 2)
        let gaps: CGFloat = CGFloat(max(1, count - 1))
        let points: [CGPoint] = (0..<count).map { (index: Int) -> CGPoint in
            let y = index.isMultiple(of: 2) ? lowerY : upperY
            guard count > 1 else { return CGPoint(x: width / 2, y: y) }
            let along: CGFloat = span * CGFloat(index)
            return CGPoint(x: inset + along / gaps, y: y)
        }
        return Layout(points: points, height: height)
    }

    // MARK: - 線

    /// 隣り合う2つの丸をつなぐ曲線（3次のベジェ）。横の中ほどで上下が入れ替わる、板の波打つ線
    struct Curve: Equatable {
        let from: CGPoint
        let control1: CGPoint
        let control2: CGPoint
        let to: CGPoint

        init(from: CGPoint, control1: CGPoint, control2: CGPoint, to: CGPoint) {
            self.from = from
            self.control1 = control1
            self.control2 = control2
            self.to = to
        }

        init(from: CGPoint, to: CGPoint) {
            let half = (to.x - from.x) / 2
            self.init(from: from, control1: CGPoint(x: from.x + half, y: from.y),
                      control2: CGPoint(x: to.x - half, y: to.y), to: to)
        }

        /// 横の割合（0 = 始まりの丸、1 = 次の丸）の所までの曲線。**終わりの点 `to` は、いつもこの線の上の点**
        ///
        /// 横の割合から曲線の媒介変数を二分探索で引き（横は左から右へ戻らずに進む）、その点で曲線を割る（ド・カステリョ）
        func head(toFraction fraction: CGFloat) -> Curve {
            let u = parameter(atFraction: fraction)
            func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u)
            }
            let a = mix(from, control1), b = mix(control1, control2), c = mix(control2, to)
            let ab = mix(a, b), bc = mix(b, c)
            return Curve(from: from, control1: a, control2: ab, to: mix(ab, bc))
        }

        private func parameter(atFraction fraction: CGFloat) -> CGFloat {
            let target = min(1, max(0, fraction))
            let width = to.x - from.x
            // 端と、幅が無い図（丸が縦に重なる）は、割合をそのまま使う
            guard target > 0, target < 1, width > 0 else { return target }
            var low: CGFloat = 0, high: CGFloat = 1
            for _ in 0..<24 {
                let u = (low + high) / 2
                let v = 1 - u
                let near: CGFloat = 3 * v * v * u * (control1.x - from.x)
                let far: CGFloat = 3 * v * u * u * (control2.x - from.x)
                let x: CGFloat = near + far + u * u * u * width
                if x < target * width { low = u } else { high = u }
            }
            return (low + high) / 2
        }
    }

    /// 丸を順につなぐ曲線（丸が1つ以下なら空）
    static func curves(_ points: [CGPoint]) -> [Curve] {
        zip(points, points.dropFirst()).map { Curve(from: $0, to: $1) }
    }

    /// 始まりの丸から `position`（丸の番号の並び。1.5 は2つ目と3つ目の丸の真ん中）までの曲線。
    /// 最後の曲線の終わりが、指に付いて動く玉の場所（`TripRouteTrace`）
    static func walked(_ curves: [Curve], to position: Double) -> [Curve] {
        guard !curves.isEmpty else { return [] }
        let place = min(Double(curves.count), max(0, position))
        let index = min(curves.count - 1, Int(place))
        return Array(curves[..<index]) + [curves[index].head(toFraction: CGFloat(place - Double(index)))]
    }
}
