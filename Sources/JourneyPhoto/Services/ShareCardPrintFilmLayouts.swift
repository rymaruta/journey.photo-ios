import Foundation

/// 共有カードのプリントとフィルムの寸法。
///
/// どちらも字は `ShareCardSafeArea` の枠の中に、下から数えて置く（`textBase` が字の下端）。
/// 4:5・1:1 は端から 72（短い辺の 6.7%）、9:16 はストーリーの下の帯（20%）の上。写真は安全域の外にはみ出してよい（字ではない）。
/// 描く処理（`SignatureShareCardStyles.swift`）と単体テストが同じ数を使う。
extension ShareCardMap {
    /// 字の左右・上下の余白（短い辺の 6.7%。安全域 6% に字の形の張り出しの余りを足す）
    static let newStyleMargin: CGFloat = 72

    /// 字を置く下端。4:5・1:1 は下から 72、9:16 は安全域の下端（ストーリーの返信欄の上）
    static func textBase(ratio: SignatureShareCardRenderer.Ratio, bottomMargin: CGFloat = newStyleMargin) -> CGFloat {
        let height = 1080 / CGFloat(ratio.rawValue)
        return min(height - bottomMargin, ShareCardSafeArea.rect(ratio: ratio).maxY.rounded(.down))
    }

    // MARK: - プリント

    struct PrintLayout {
        static let width: CGFloat = 1080
        static let margin: CGFloat = ShareCardMap.newStyleMargin
        static var contentLeft: CGFloat { margin }
        static var contentRight: CGFloat { width - margin }
        static var contentWidth: CGFloat { contentRight - contentLeft }
        /// 撮影地（明朝）の大きさ
        static let placeFontSize: CGFloat = 60
        static let placeMinimumFontSize: CGFloat = 36
        static let subFontSize: CGFloat = 26
        static let nameFontSize: CGFloat = 26
        static let infoFontSize: CGFloat = 20
        /// 右の列（ロゴの字と Web の住所）の幅。撮影者と撮影情報はその手前まで
        static let brandColumnWidth: CGFloat = 300

        let height: CGFloat
        let base: CGFloat
        init(ratio: SignatureShareCardRenderer.Ratio) {
            height = Self.width / CGFloat(ratio.rawValue)
            base = ShareCardMap.textBase(ratio: ratio)
        }
        var infoTop: CGFloat { base - 26 }
        var authorTop: CGFloat { base - 71 }
        var subPlaceTop: CGFloat { base - 114 }
        var placeTop: CGFloat { base - 198 }
        var photoBottom: CGFloat { placeTop - 40 }
        var photoRect: CGRect {
            CGRect(x: Self.margin, y: Self.margin, width: Self.contentWidth, height: photoBottom - Self.margin)
        }
        /// 撮影者・撮影情報の幅（右の列の 24 手前まで）
        static var leftColumnWidth: CGFloat { contentWidth - brandColumnWidth - 24 }
    }

    // MARK: - フィルム

    /// 35mm のフィルムの1コマ。左右の端まで渡したフィルムの地に、上下の送り穴と写真。
    /// 下に撮影値（絞り・シャッター・ISO）を SF の等幅数字で大きく、その上に明朝の撮影地、下に機材と撮影者
    struct FilmLayout {
        static let width: CGFloat = 1080
        static let margin: CGFloat = ShareCardMap.newStyleMargin
        static var contentLeft: CGFloat { margin }
        static var contentRight: CGFloat { width - margin }
        static var contentWidth: CGFloat { contentRight - contentLeft }
        /// 送り穴（角丸の長方形）の大きさ・間隔・フィルムの縁からの距離
        static let holeWidth: CGFloat = 26
        static let holeHeight: CGFloat = 36
        static let holePitch: CGFloat = 60
        static let holeInset: CGFloat = 16
        /// 穴の列と写真の間
        static let frameGap: CGFloat = 20
        /// 写真の左右（フィルムの地の上の余白）
        static let photoInset: CGFloat = 40
        static let heroFontSize: CGFloat = 50
        static let heroMinimumFontSize: CGFloat = 30
        static let placeFontSize: CGFloat = 34
        static let placeMinimumFontSize: CGFloat = 24
        static let gearFontSize: CGFloat = 22
        static let nameFontSize: CGFloat = 24
        static let addressFontSize: CGFloat = 20
        /// 右の列（ロゴの字・住所）
        static let brandColumnWidth: CGFloat = 300
        static var leftColumnWidth: CGFloat { contentWidth - brandColumnWidth - 24 }

        let height: CGFloat
        let base: CGFloat
        /// フィルムの上端。9:16 はフィードの 4:5 の切り取りの上端にそろえる（上の穴の列が切られない）
        let stripTop: CGFloat
        init(ratio: SignatureShareCardRenderer.Ratio) {
            height = Self.width / CGFloat(ratio.rawValue)
            base = ShareCardMap.textBase(ratio: ratio)
            stripTop = max(56, ShareCardSafeArea.feedCropInset(width: Self.width, height: height).rounded(.up))
        }
        var authorTop: CGFloat { base - 30 }
        var gearTop: CGFloat { base - 71 }
        var heroTop: CGFloat { base - 147 }
        var placeTop: CGFloat { base - 201 }
        var stripBottom: CGFloat { placeTop - 36 }
        var stripRect: CGRect { CGRect(x: 0, y: stripTop, width: Self.width, height: stripBottom - stripTop) }
        var photoRect: CGRect {
            let top = stripTop + Self.holeInset + Self.holeHeight + Self.frameGap
            let bottom = stripBottom - Self.holeInset - Self.holeHeight - Self.frameGap
            return CGRect(x: Self.photoInset, y: top, width: Self.width - Self.photoInset * 2, height: bottom - top)
        }
        /// 送り穴の枠（上の列と下の列）
        var holeRects: [CGRect] {
            let count = Int(Self.width / Self.holePitch)
            let start = (Self.width - CGFloat(count) * Self.holePitch) / 2 + (Self.holePitch - Self.holeWidth) / 2
            let rows = [stripTop + Self.holeInset, stripBottom - Self.holeInset - Self.holeHeight]
            return rows.flatMap { y in
                (0..<count).map {
                    CGRect(x: start + CGFloat($0) * Self.holePitch, y: y, width: Self.holeWidth, height: Self.holeHeight)
                }
            }
        }
    }
}
