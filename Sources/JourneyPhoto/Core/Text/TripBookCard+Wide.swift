import Foundation

/// 横長の表紙の置き方（2026-12-28・1.6.34）。
///
/// 前は横長の写真も縦長の枠を覆うように切ったので、3対2の写真は幅の約半分しか残らず、
/// 残った所にも字が重なった。**表紙が5対4より横長のときだけ**、写真を幅いっぱいに切らずに置き、
/// 暗くせず、字はすべて写真の下の黒い所に置く（ほかの共有の絵 `MagazineCard` と同じ考え）。
///
/// 写真の下: 「旅の一冊」と細い線と「Journey Photo」の1行 → 題 → 地域。期間と数字は下の余白にそろえる。
/// 縦長の表紙、写真の無い表紙は `TripBookCard` の前からの置き方のまま
extension TripBookCard {

    enum Wide {
        /// これより横長（幅 ÷ 高さ）のときだけ、この置き方にする
        static let minimumAspect: Double = 5.0 / 4
        /// 写真の下の端と「旅の一冊」の行の間
        static let gapAfterPhoto: Double = 56
        static let gapAfterEyebrow: Double = 14
        /// 題と地域の間
        static let gapAfterTitle: Double = 4
        /// 地域（無ければ題）と期間の間の、いちばん狭いとき
        static let gapBeforePeriod: Double = 24
        static let gapAfterPeriod: Double = 10
        /// 題の下限。5対4に近い写真でも2行入る大きさ
        static let titleMinimum: Double = 52
        /// 題が2行のときの、行の上端の間（字の大きさに対する割合）
        static let titlePitch: Double = 1.22
        /// 余った高さのうち、題のかたまりと期間の間に足す量。**残りは写真の上に回して、写真を下げる**
        /// （細長い写真で、字の下だけが大きく空かないように）
        static let spread: Double = 120
        /// 写真を下げる最小の量。これより少なければ下げない（上の端に細い黒い筋を出さない）
        static let minimumDrop: Double = margin
        /// 「旅の一冊」と「Journey Photo」をつなぐ線。左右の字との間と、太さと、左の端の濃さ（右へ消える）
        static let ruleGap: Double = 20
        static let ruleHeight: Double = 2
        static let ruleAlpha: Double = 0.55
        /// 線を出す最小の長さ
        static let ruleMinimumWidth: Double = 40
    }

    /// 描く側が字の形から測る高さ（px）。地域の行が無ければ `region` は 0
    struct WideHeights: Equatable {
        let eyebrow: Double
        let region: Double
        let period: Double
        let stats: Double
        /// 題の1行の高さ ÷ 字の大きさ
        let titleRatio: Double
    }

    /// 写真の枠と、字の行の上端
    struct WideLayout: Equatable {
        let photo: CGRect
        let title: ShareCardText.Fitted
        let eyebrowTop: Double
        let titleTop: Double
        /// 題の行の上端の間
        let titlePitch: Double
        let regionTop: Double
        let periodTop: Double
        let statsTop: Double
    }

    /// 幅いっぱいに置いたときの写真の高さ（px）。**5対4より横長のときだけ**。大きさが0や数でない写真は nil
    static func widePhotoHeight(image: CGSize) -> Double? {
        let width = Double(image.width), height = Double(image.height)
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              width / height > Wide.minimumAspect else { return nil }
        // 半端な高さにしない（写真の下の端の1画素が黒と混ざって線に見える）
        return max(1, (Double(size.width) * height / width).rounded())
    }

    /// 題のかたまりの高さ。行は `Wide.titlePitch` で詰め、最後の行だけ字の高さを丸ごと取る
    static func wideTitleHeight(size: Double, lines: Int, ratio: Double) -> Double {
        lines > 0 ? size * (ratio + Double(lines - 1) * Wide.titlePitch) : 0
    }

    /// 横長の表紙の置き方。**横長でない、または字が入り切らないときは nil**（前からの置き方で描く）。
    /// 題は、幅と、写真の下に残る高さの両方に入る大きさにする
    static func wideLayout(image: CGSize, title: String, heights: WideHeights,
                           measure: (String, CGFloat) -> CGFloat) -> WideLayout? {
        guard let photoHeight = widePhotoHeight(image: image) else { return nil }
        let canvas = Double(size.height)
        let regionBlock = heights.region > 0 ? Wide.gapAfterTitle + heights.region : 0
        let statsTop = canvas - margin - heights.stats
        let periodTop = statsTop - Wide.gapAfterPeriod - heights.period
        // 写真を上の端に付けたときに、題に使える高さ
        let above = photoHeight + Wide.gapAfterPhoto + heights.eyebrow + Wide.gapAfterEyebrow
        let room = periodTop - Wide.gapBeforePeriod - regionBlock - above
        // 1行でも高さに入る、いちばん大きい字（2px 刻み）
        let largest = min(Font.title, (room / heights.titleRatio / 2).rounded(.down) * 2)
        guard largest >= Wide.titleMinimum else { return nil }
        func titleHeight(_ size: CGFloat, _ lines: Int) -> Double {
            wideTitleHeight(size: Double(size), lines: lines, ratio: heights.titleRatio)
        }
        let fitted = ShareCardText.fit(title, maxWidth: size.width - margin * 2, preferredSize: largest,
                                       minimumSize: Wide.titleMinimum, step: 2,
                                       maxLines: { titleHeight($0, titleMaxLines) <= room ? titleMaxLines : 1 },
                                       measure: measure)
        let used = titleHeight(fitted.size, fitted.lines.count)
        let spare = room - used
        guard spare >= 0 else { return nil }
        let rest = (spare - Wide.spread).rounded(.down)
        let drop = rest >= Wide.minimumDrop ? rest : 0
        let titleTop = drop + above
        return WideLayout(photo: CGRect(x: 0, y: drop, width: Double(size.width), height: photoHeight),
                          title: fitted,
                          eyebrowTop: drop + photoHeight + Wide.gapAfterPhoto,
                          titleTop: titleTop,
                          titlePitch: Double(fitted.size) * Wide.titlePitch,
                          regionTop: titleTop + used + Wide.gapAfterTitle,
                          periodTop: periodTop,
                          statsTop: statsTop)
    }

    /// 「旅の一冊」と「Journey Photo」の間の線。間が狭ければ nil
    static func wideRule(eyebrowWidth: Double, footerWidth: Double, top: Double, height: Double) -> CGRect? {
        let left = margin + eyebrowWidth + Wide.ruleGap
        let right = Double(size.width) - margin - footerWidth - Wide.ruleGap
        guard right - left >= Wide.ruleMinimumWidth else { return nil }
        return CGRect(x: left, y: top + (height - Wide.ruleHeight) / 2, width: right - left, height: Wide.ruleHeight)
    }
}
