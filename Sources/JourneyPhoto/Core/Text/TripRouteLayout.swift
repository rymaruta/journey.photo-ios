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
}
