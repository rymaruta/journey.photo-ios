import Foundation

/// 共有の絵「雑誌」（2026-11-18 owner 採用・模型は Artifact「共有の絵の新しい形」の「雑誌の表紙（新しい型）」8版）。
///
/// - 字は4つだけ: 上の帯（「JOURNEY PHOTO」と細い線と「Vol. N」）、題（明朝）、撮影地と日付の1行、撮影の値の1行
///   （写真の外に置けるときだけ）。副題・座標・2列は出さない（2026-11-18 owner「文字多すぎて、写真が見えない」）
/// - **写真は切らない。** 全面に敷くのは切れる量が 8% 以下のときだけ（題は上か下の静かな端。
///   字の側から黒をなだらかに敷く・`Shade`）。それ以外は写真を切らずに置き、余白はその写真をぼかして埋め、字はすべて余白に置く（写真の上に字を載せない）
/// - 字の明暗の比は 4.5:1 以上（題と番号は 5.5:1・`requiredContrast`）。届くまで地を暗くし、字には薄い影を2枚だけ置く
///
/// ストーリー（`TravelStory.Kind.magazine`・1080×1920）と投稿（`SignatureShareCardRenderer.Style.magazine`・4:5・1:1・9:16）の両方で使う。
/// 寸法・置き方・字の中身はここに1か所（Linux の `swift test` で見張る）。描くのは `MagazineCardRenderer`（UIKit）。
/// 仕様メモ（1080 幅の画素）は scratchpad の `share-new/magazine-spec.md`（模型との違いの判断も書いた）
enum MagazineCard {

    // MARK: - 寸法（1080 幅の画素）

    static let width: CGFloat = 1080
    /// 左右の余白と字の幅
    static let margin: CGFloat = 72
    static let contentWidth: CGFloat = 936
    static var right: CGFloat { margin + contentWidth }
    /// 全面に敷いてよい、切れる量の上限（8%）
    static let fullBleedMaxCrop: CGFloat = 0.08

    /// 上の帯。上端（`Frame.textTop`）からの位置
    enum Band {
        /// 「JOURNEY PHOTO」「Vol.」番号の下の線（1本にそろえる）
        static let baseline: CGFloat = 48
        /// 番号（明朝 700 60px・白）
        static let numberSize: CGFloat = 60
        /// 「JOURNEY PHOTO」（SF 500 33px・字間 0.42em）
        static let eyebrowSize: CGFloat = 33
        static let eyebrowKern: CGFloat = 0.42
        static let eyebrow = "JOURNEY PHOTO"
        /// 「Vol.」（SF italic 400 33px・白 90%）。番号の左 14
        static let volSize: CGFloat = 33
        static let volGap: CGFloat = 14
        static let vol = "Vol."
        /// 細い線（幅 150・高さ 2・白 75%）。帯の字の右 28。Vol. には 28 より近づけない
        static let ruleY: CGFloat = 35
        static let ruleWidth: CGFloat = 150
        static let ruleHeight: CGFloat = 2
        static let ruleGap: CGFloat = 28
        /// 線を出す最小の幅（これより短くなるなら線を出さない）
        static let ruleMinimumWidth: CGFloat = 40
        /// 帯の字の下端（題までの間を数える所）
        static let bottom: CGFloat = 49
        /// 暗がりを敷くときに見る、帯の高さ
        static let height: CGFloat = 60
    }

    /// 題（明朝 700・字間 0.06em・行の高さ 1.25）
    enum Title {
        static let fullSize: CGFloat = 84
        static let storySize: CGFloat = 88
        static let postSize: CGFloat = 76
        static let minimumSize: CGFloat = 60
        static let kern: CGFloat = 0.06
        static let lineHeight: CGFloat = 1.25
        /// 行の上端から字の下の線まで（字の大きさに対する倍率）
        static let baseline: CGFloat = 1.05
        /// 左へ出す量（字の大きさに対する倍率）。明朝の字の左の空きの分で、下の行と左端がそろって見える
        static let hang: CGFloat = 0.02
        /// 帯の字の下から題までの間（全面・余白の形）
        static let gapFull: CGFloat = 48
        static let gapMargin: CGFloat = 44
    }

    /// 撮影地と日付の1行（撮影地 SF 600 36px、30 空けて日付 SF 400 36px）
    enum Sub {
        static let gap: CGFloat = 16
        static let size: CGFloat = 36
        static let minimumSize: CGFloat = 33
        static let dateGap: CGFloat = 30
        /// 行の上端から字の下の線まで
        static let baseline: CGFloat = 34
        static let lineHeight: CGFloat = 1.15
        static var height: CGFloat { size * lineHeight }
    }

    /// 撮影の値の1行（33px・カメラ 500、値 400・間 30）
    enum Exif {
        static let size: CGFloat = 33
        static let gap: CGFloat = 30
        static var height: CGFloat { size * 1.15 }
        /// 行の上端から字の下の線まで
        static var baseline: CGFloat { size * ShareCardLine.lineAscent }
        /// 写真の下に置くときの写真との間
        static let below: CGFloat = 40
        /// 写真の上（撮影地の行の下）に置くときの、撮影地の行との間と、写真との間
        static let above: CGFloat = 14
        static let abovePhoto: CGFloat = 44
    }

    /// 撮影地の行（か題）と写真の間
    static let photoGap: CGFloat = 44
    /// 幅いっぱいに広げてよい差（幅が 97% を超えるなら、端の細い余白を出さず幅いっぱいに）
    static let snapWidthFraction: CGFloat = 0.97

    /// 字の白の濃さ。**不透明の灰で描く**（点検 `ShareCardAuditTests` が字の色をそのまま明暗の比に使う。
    /// 模型の白 90%・88%・84%・75% を、黒に近い地の上の見え方で灰にした）
    enum Ink {
        static let text: Double = 1
        static let vol: Double = 230.0 / 255
        static let date: Double = 224.0 / 255
        static let exif: Double = 214.0 / 255
        static let rule: Double = 0.75
    }

    /// 余白の地（ぼかした写真）。覆う大きさの 1.15 倍。黒 32% を重ねて写真と分け、
    /// 明るい写真では字が読めるまで 1% ずつ濃くする（60% まで）
    enum Backdrop {
        static let overscan: CGFloat = 1.15
        static let dimRange: ClosedRange<Double> = 0.32...0.60
        /// ぼかしの強さ（地の幅に対するガウスのぼかしの σ の割合）と、ぼかす前に縮める割合。
        /// **2026-11-18 判断（Mac run 1557 の絵）:** 模型の「18 → 72 幅に縮めて広げる」を写したら、余白が 18 の格子の
        /// モザイクになった（縦長 3:4 のストーリー・1:1 の投稿の左右）。縮めて広げるのをやめ、4 分の 1 の大きさで
        /// ガウスのぼかしをかけてから広げる（広げ方に依らずなめらか）。σ は地の幅の 3%（模型の 18 幅の粗さに近い）
        static let sigmaFraction: CGFloat = 0.03
        static let workScale: CGFloat = 0.25

        /// 重ねる黒の濃さ。`brightest` はぼかした写真のいちばん明るい所（相対輝度）。
        /// その上で白い字が 5.5:1、いちばん薄い灰（撮影の値）が影を入れて 4.5:1 になるまで
        static func dim(brightest: Double) -> Double {
            for percent in Int((dimRange.lowerBound * 100).rounded())..<Int((dimRange.upperBound * 100).rounded()) {
                let alpha = Double(percent) / 100
                if MagazineCard.contrast(ink: Ink.text, background: darkened(brightest, by: alpha)) >= headlineContrast,
                   MagazineCard.contrast(ink: Ink.exif, background: darkened(brightest, by: [alpha, Shadow.cover(fontSize: Exif.size)]))
                    >= ShareCardSafeArea.minimumTextContrast * contrastMargin { return alpha }
            }
            return dimRange.upperBound
        }
    }

    // MARK: - 字の明暗

    /// 字の影。ぼかしの標準偏差 3・黒 45% と、標準偏差 10・黒 40%・下へ 1 の2枚。
    /// 2026-12-29: 前の、字の形に太らせた影の重ね塗り（最大 12 回）は字のまわりが黒くにじんで見えたのでやめた
    enum Shadow {
        static let layers: [(sigma: CGFloat, alpha: Double, dy: CGFloat)] = [(3, 0.45, 0), (10, 0.40, 1)]

        /// 2枚の影で字の下の地が暗くなる分（黒の濃さに直した値）。大きい字は線の中ほどまで影が届くが端は薄い。
        /// 白い写真の上の字を画素で測った少なめの値（題 0.08・本文 0.10）
        static func cover(fontSize: CGFloat) -> Double { fontSize >= headlineSize ? 0.08 : 0.10 }
    }

    /// 見出しとみなす字の大きさ（点検 `ShareCardAuditTests.headlineFontSize` と同じ 48）
    static let headlineSize: CGFloat = 48
    /// 題と番号の、守る明暗の比（2026-12-29 owner 承認の寸法。大きい字の WCAG AAA は 4.5:1）
    static let headlineContrast: Double = 5.5
    /// 上の帯を暗くするときに狙う比
    static let bandContrast: Double = 7

    /// 守る明暗の比。題と Vol. の番号は 5.5:1、ほかは 4.5:1
    static func requiredContrast(fontSize: CGFloat) -> Double {
        fontSize >= headlineSize ? headlineContrast : ShareCardSafeArea.minimumTextContrast
    }

    /// 狙う比の余り（5%）。書き出しの JPEG を読み直すと、圧縮のにじみの分だけ比が少し下がる
    static let contrastMargin: Double = 1.05

    /// 相対輝度 `luminance` の所に、黒を `alphas` の順に重ねたあとの相対輝度（黒は sRGB の値の上で重なるので、2.2 乗で近づける）
    static func darkened(_ luminance: Double, by alphas: [Double]) -> Double {
        alphas.reduce(luminance) { $0 * pow(1 - $1, 2.2) }
    }
    static func darkened(_ luminance: Double, by alpha: Double) -> Double { darkened(luminance, by: [alpha]) }

    /// 灰（0〜1）の字と、相対輝度 `background` の地の明暗の比
    static func contrast(ink: Double, background: Double) -> Double {
        let v = ink * 255
        return ShareCardSafeArea.contrast(ShareCardSafeArea.luminance(red: v, green: v, blue: v), background)
    }

    // MARK: - 絵の枠

    /// 絵の高さと、字を置いてよい上下の線と、写真の下端の上限
    struct Frame: Equatable {
        let height: CGFloat
        /// 字の上端（ストーリーは 352、投稿は 72）
        let textTop: CGFloat
        /// 字の下端（ストーリーは 1528、投稿は下から 72）
        let textBottom: CGFloat
        /// 写真の下端の上限（ストーリーは下 10% の返信欄に写真も置かない）
        let photoFloor: CGFloat
        let isStory: Bool

        /// ストーリー（1080×1920）。**2026-11-18 判断:** 模型の上端は 277。9:16 は投稿でも選べ、フィードで真ん中を 4:5 に切られる
        /// （`ShareCardSafeArea.rect` の上 349.8）。帯の字が切られないよう、ストーリーも同じ 352 にそろえた（画面ごとに割らない）
        static let story = Frame(height: 1920, textTop: 352, textBottom: 1528, photoFloor: 1728, isStory: true)

        static func post(_ ratio: SignatureShareCardRenderer.Ratio) -> Frame {
            if ratio == .story { return story }
            let height = (MagazineCard.width / CGFloat(ratio.rawValue)).rounded()
            // **2026-11-18 判断（Mac run 1557 の絵）:** 写真の床を絵の下端にすると、撮影の値を上に回した形（1:1・4:5 の正方形の写真）で
            // 写真が下の端に付き、左右だけ余白がある崩れた形になった。投稿も下に左右と同じ 72 を残す
            return Frame(height: height, textTop: MagazineCard.margin, textBottom: height - MagazineCard.margin,
                         photoFloor: height - MagazineCard.margin, isStory: false)
        }

        /// 絵の幅 ÷ 高さ
        var aspect: CGFloat { MagazineCard.width / height }
    }

    /// 写真（幅 ÷ 高さ = `aspect`）を枠いっぱいに覆ったときに切れる量（0〜1）
    static func crop(aspect: CGFloat, in frame: Frame) -> CGFloat {
        let a = sanitized(aspect), f = frame.aspect
        return 1 - min(a / f, f / a)
    }

    /// 全面に敷くか（切れる量が 8% 以下）
    static func isFullBleed(aspect: CGFloat, in frame: Frame) -> Bool {
        crop(aspect: aspect, in: frame) <= fullBleedMaxCrop + 0.0001
    }

    /// 題のはじめの大きさ（全面 84、余白に置く形はストーリー 88・投稿 76）
    static func titleSize(full: Bool, frame: Frame) -> CGFloat {
        full ? Title.fullSize : (frame.isStory ? Title.storySize : Title.postSize)
    }

    private static func sanitized(_ aspect: CGFloat) -> CGFloat {
        aspect.isFinite && aspect > 0 ? aspect : 1
    }

    // MARK: - 置き方

    /// 題の置き場（全面に敷くときだけ）
    enum Edge: String, Equatable { case top, bottom }

    /// 題と撮影地の行の大きさ（描く側が字を測って決める）
    struct Head: Equatable {
        /// 題の大きさと行の数（題が無ければ 0 行）
        var titleSize: CGFloat
        var titleLines: Int
        /// 撮影地と日付の行があるか
        var hasSub: Bool

        /// 題の上端から、撮影地の行の下端（無ければ題の下端）までの高さ
        var height: CGFloat { subTop + (hasSub ? Sub.height : 0) }
        /// 題の上端から撮影地の行の上端まで
        var subTop: CGFloat {
            titleLines > 0 ? CGFloat(titleLines) * titleSize * Title.lineHeight + Sub.gap : 0
        }
    }

    /// 写真の枠と字の位置
    struct Layout: Equatable {
        let photo: CGRect
        let full: Bool
        /// 全面のときの題の置き場（余白の形では nil）
        let edge: Edge?
        /// 帯の上端
        let bandTop: CGFloat
        /// 題の上端
        let titleTop: CGFloat
        /// 撮影地の行の上端
        let subTop: CGFloat
        /// 撮影の値の行の上端（全面のときは nil・出さない）
        let exifTop: CGFloat?
        /// 切れた量（全面のときだけ 0 より大きい）
        let crop: CGFloat
    }

    /// 写真の置き方と字の位置（模型の `layout` を写した）。
    /// - 全面（切れる量 8% 以下）: 写真で覆う。題は上の端（帯の字の下 48）か下の端（撮影地の行の下端 = 字の下端）。撮影の値は出さない
    /// - それ以外: 写真を切らずに置く。上に帯・題・撮影地、写真、下に撮影の値。入らなければ撮影の値を写真の上に上げ、
    ///   それでも入らない高さは写真を縮める（切らない）
    /// - `hasExif`: 撮影の値の行があるか。無ければ写真の上に値の行の場所を取らない（真ん中の決まりは同じ）
    static func layout(aspect: CGFloat, in frame: Frame, head: Head, hasExif: Bool = true, edge: Edge = .top) -> Layout {
        let a = sanitized(aspect)
        let zT = frame.textTop, zB = frame.textBottom
        if isFullBleed(aspect: a, in: frame) {
            var w = width, h = width / a
            if h < frame.height { h = frame.height; w = h * a }
            let photo = CGRect(x: (width - w) / 2, y: (frame.height - h) / 2, width: w, height: h)
            let titleTop = edge == .bottom ? zB - head.height : zT + Band.bottom + Title.gapFull
            return Layout(photo: photo, full: true, edge: edge, bandTop: zT, titleTop: titleTop,
                          subTop: titleTop + head.subTop, exifTop: nil, crop: crop(aspect: a, in: frame))
        }
        let titleTop = zT + Band.bottom + Title.gapMargin
        let headBottom = titleTop + head.height
        let top = headBottom + photoGap
        let floor = frame.photoFloor
        var h = width / a, w = width
        // 撮影の値を写真の下に置けるか（写真の下 40 + 値の行が字の下端に入り、写真が床を越えない）
        // **2026-11-18 判断:** 模型は値の行の高さを 33 で見ていたが、行の枠（33 × 1.15）が字の下端を 5px 越えるので枠で見る
        let split = (!hasExif || top + h + Exif.below + Exif.height <= zB + 0.5) && top + h <= floor
        var exifTop: CGFloat
        var photoTop = top
        if split || !hasExif {
            exifTop = 0
        } else {
            exifTop = headBottom + Exif.above
            photoTop = exifTop + Exif.height + Exif.abovePhoto
        }
        let available = floor - photoTop
        if h > available { h = available; w = h * a }
        // 端に細い余白が出るほどの差なら幅いっぱいに（床を越えない・切らない）
        if w < width, w > width * snapWidthFraction, photoTop + width / a <= floor { w = width; h = width / a }
        var y = photoTop
        if split {
            let room = min(floor, zB - Exif.below - Exif.height) - photoTop - h
            y = photoTop + max(0, room / 2)
            exifTop = y + h + Exif.below
        }
        let photo = CGRect(x: (width - w) / 2, y: y, width: w, height: h)
        return Layout(photo: photo, full: false, edge: nil, bandTop: zT, titleTop: titleTop,
                      subTop: titleTop + head.subTop, exifTop: hasExif ? exifTop : nil, crop: 0)
    }

    // MARK: - 題の置き場と暗がり（全面のときだけ）

    /// 写真の明るさの格子（写真を `side`×`side` に縮めた相対輝度・左上から行の順）。`photo` は絵の上の写真の枠
    struct LumaGrid {
        /// `PhotoColorCard.sampleSide` と同じ 64
        static let side = 64
        let values: [Double]
        let photo: CGRect

        /// 画素の読めない写真（`values` の数が合わない）は、いちばん明るいとみなす（字が読めなくなる側に倒さない）
        init(values: [Double], photo: CGRect) {
            let count = Self.side * Self.side
            self.values = values.count == count ? values : [Double](repeating: 1, count: count)
            self.photo = photo
        }

        /// 真ん中が枠に入る格子の範囲
        private func range(_ low: CGFloat, _ high: CGFloat, origin: CGFloat, length: CGFloat) -> Range<Int> {
            let cell = length / CGFloat(Self.side)
            func index(_ v: CGFloat) -> Int {
                Int(min(CGFloat(Self.side), max(0, ((v - origin) / cell - 0.5).rounded(.up))))
            }
            let start = index(low)
            return start..<max(start, index(high))
        }

        func columns(_ rect: CGRect) -> Range<Int> { range(rect.minX, rect.maxX, origin: photo.minX, length: photo.width) }
        func rows(_ rect: CGRect) -> Range<Int> { range(rect.minY, rect.maxY, origin: photo.minY, length: photo.height) }

        func luminances(in rect: CGRect) -> [Double] {
            let xs = columns(rect)
            return rows(rect).flatMap { row in xs.map { values[row * Self.side + $0] } }
        }

        /// 明るい方から 1.5% の所の明るさ（小さな光の点1つに引きずられない）
        func bright(in rect: CGRect) -> Double {
            let sorted = luminances(in: rect).sorted()
            guard !sorted.isEmpty else { return 0 }
            return sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.985))]
        }

        /// 静かさ（小さいほど静か）。目で見た明るさ（相対輝度の 0.45 乗）の、ばらつき ＋ 隣との差の平均 ＋ 明るさ × 0.15。
        /// 明るさは暗がりで直せるので小さく見る
        func noise(in rect: CGRect) -> Double {
            let seen = luminances(in: rect).map { pow($0, 0.45) }
            guard !seen.isEmpty else { return 0 }
            let mean = seen.reduce(0, +) / Double(seen.count)
            let variance = seen.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(seen.count)
            func at(_ row: Int, _ column: Int) -> Double { pow(values[row * Self.side + column], 0.45) }
            var edges = 0.0, count = 0
            for row in rows(rect) where row < Self.side - 1 {
                for column in columns(rect) where column < Self.side - 1 {
                    edges += abs(at(row, column) - at(row, column + 1)) + abs(at(row, column) - at(row + 1, column))
                    count += 1
                }
            }
            return variance.squareRoot() + (count > 0 ? edges / Double(count) : 0) + mean * 0.15
        }
    }

    /// 題と撮影地の行が載る所（`textWidth` は字の幅）で比べて、静かなほうの端（同じなら上）
    static func quieterEdge(_ grid: LumaGrid, head: Head, textWidth: CGFloat, in frame: Frame) -> Edge {
        let width = min(contentWidth, max(200, textWidth))
        func noise(_ y: CGFloat) -> Double {
            grid.noise(in: CGRect(x: margin, y: y, width: width, height: head.height))
        }
        return noise(frame.textBottom - head.height) < noise(frame.textTop + Band.bottom + Title.gapFull) ? .bottom : .top
    }

    /// 写真の端から字の所まで敷く、黒のなだらかな帯。端がいちばん濃く、`reach` で消える
    struct Shade: Equatable {
        let edge: Edge
        /// 端の濃さ
        let strength: Double
        /// 端からの長さ
        let reach: CGFloat

        /// 端から `distance` の所の濃さ。形は 3x² − 2x³
        func alpha(distance: CGFloat) -> Double {
            let x = Double(min(1, max(0, 1 - distance / reach)))
            return strength * x * x * (3 - 2 * x)
        }

        /// グラデーションの点の数と、点（端から消える所へ・位置 0〜1 と濃さ）
        static let stopCount = 17
        var stops: [(location: CGFloat, alpha: CGFloat)] {
            (0..<Self.stopCount).map {
                let t = CGFloat($0) / CGFloat(Self.stopCount - 1)
                return (t, CGFloat(alpha(distance: t * reach)))
            }
        }

        /// 探すときの上限と、描くときの割り増しと上限、長さ（字の所の何倍か）
        static let maximumNeed = 0.62
        static let boost = 1.18
        static let maximumStrength = 0.8
        static let lengths: ClosedRange<CGFloat> = 1.9...4

        /// `rect` の明るい所の上で白い字が `contrast` になる濃さ
        static func need(_ grid: LumaGrid, in rect: CGRect, contrast: Double) -> Double {
            let bright = grid.bright(in: rect)
            var alpha = 0.0
            while alpha < maximumNeed,
                  MagazineCard.contrast(ink: Ink.text, background: darkened(bright, by: alpha)) < contrast { alpha += 0.02 }
            return alpha
        }
    }

    /// 全面の形の暗がり。題の側（題と撮影地の行）と、題が下なら上の帯の側にも敷く。要らない暗い写真では空。
    ///
    /// **2026-12-29 判断:** 決めた形（濃さ × 1.18・長さ 1.9 倍）のままだと、白い写真では日付の行が 2.4:1 まで下がった
    /// （帯は字の下の方ほど薄いため）。字の1本ずつの所で守る比に届くかを見て、届かないときだけ、濃さ（0.8 まで）、
    /// 長さ（4 倍まで）の順に足す。ふつうの明るさの写真では決めた形のまま
    static func shades(_ grid: LumaGrid, layout: Layout, head: Head, lines: [Line], in frame: Frame) -> [Shade] {
        guard layout.full, let titleEdge = layout.edge else { return [] }
        let top = frame.textTop, headBottom = layout.titleTop + head.height
        func shade(_ edge: Edge, area: CGRect, contrast: Double, lines: [Line]) -> Shade? {
            let need = Shade.need(grid, in: area, contrast: contrast)
            let span = edge == .top ? area.maxY : frame.height - area.minY
            var strength = need > 0.02 ? min(Shade.maximumStrength, need * Shade.boost) : 0
            var length = Shade.lengths.lowerBound
            func made() -> Shade { Shade(edge: edge, strength: strength, reach: span * length) }
            func readable() -> Bool {
                let shade = made()
                return lines.allSatisfy { item in
                    // 字の、帯のいちばん薄い所
                    let far = edge == .top ? item.line.baseline : frame.height - (item.line.baseline - item.line.size * 0.8)
                    let ground = darkened(grid.bright(in: item.line.box.insetBy(dx: -9, dy: -4)),
                                          by: [shade.alpha(distance: far), Shadow.cover(fontSize: item.line.size)])
                    return MagazineCard.contrast(ink: item.ink, background: ground)
                        >= requiredContrast(fontSize: item.line.size) * contrastMargin
                }
            }
            while !readable() {
                if strength < Shade.maximumStrength {
                    strength = min(Shade.maximumStrength, strength + 0.02)
                } else if length < Shade.lengths.upperBound {
                    length = min(Shade.lengths.upperBound, length + 0.1)
                } else {
                    break
                }
            }
            return strength > 0.02 ? made() : nil
        }
        let band = lines.filter { $0.part == .band }, title = lines.filter { $0.part != .band }
        func area(_ y: CGFloat, _ bottom: CGFloat) -> CGRect { CGRect(x: margin, y: y, width: contentWidth, height: bottom - y) }
        if titleEdge == .top {
            return [shade(.top, area: area(top, headBottom), contrast: headlineContrast, lines: lines)].compactMap { $0 }
        }
        return [shade(.top, area: area(top, top + Band.height), contrast: bandContrast, lines: band),
                shade(.bottom, area: area(layout.titleTop, headBottom), contrast: headlineContrast, lines: title)].compactMap { $0 }
    }

    // MARK: - 字の置き場

    /// 描く字1本と、灰の濃さ（`Ink`）
    struct Line: Equatable {
        enum Part: Equatable { case band, title, sub, exif }
        let part: Part
        let line: ShareCardLine
        let ink: Double
    }

    /// 幅に入れた題と、撮影地と日付の行（置く所が決まる前の字）
    struct HeadTexts: Equatable {
        let title: FittedTitle?
        let place: ShareCardLine?
        let date: ShareCardLine?

        var metrics: Head {
            Head(titleSize: title?.size ?? 0, titleLines: title?.lines.count ?? 0, hasSub: place != nil || date != nil)
        }
    }

    /// 題を幅に入れ（縮める・2行・最後は「…」）、撮影地と日付の行を幅に入れる（33 まで縮める・大きい単位だけにする・「…」）
    static func headTexts(_ texts: Texts, full: Bool, in frame: Frame, measure: ShareCardLine.Measure) -> HeadTexts {
        let title = texts.title.map { text in
            fitTitle(text, base: titleSize(full: full, frame: frame)) {
                ShareCardLine.width($0, .mincho, $1, kern: Title.kern, measure: measure)
            }
        }
        func dateSpace(_ size: CGFloat) -> CGFloat {
            texts.date.map { measure($0, .digits, size) + (texts.place == nil ? 0 : Sub.dateGap) } ?? 0
        }
        // 撮影地と日付が入る組（撮影地の全部か大きい単位だけか・字の大きさ）
        var placeText = texts.place, size = Sub.size, fits = texts.place == nil
        for candidate in [texts.place, texts.placeFallback].compactMap({ $0 }) where !fits {
            size = Sub.size
            while true {
                fits = measure(candidate, .digitsSemibold, size) + dateSpace(size) <= contentWidth
                if fits || size <= Sub.minimumSize { break }
                size -= 1
            }
            if fits { placeText = candidate }
        }
        let place = placeText.map {
            ShareCardLine.fit($0, .digitsSemibold, size: size, minimum: size, x: margin, baseline: 0,
                              maxWidth: contentWidth - dateSpace(size), measure: measure)
        }
        let date = texts.date.map { text in
            ShareCardLine(text: text, face: .digits, size: size, x: place.map { $0.maxX + Sub.dateGap } ?? margin, baseline: 0,
                          width: measure(text, .digits, size))
        }
        return HeadTexts(title: title, place: place, date: date)
    }

    /// 決まった置き方に字を全部置く
    static func lines(_ texts: Texts, head: HeadTexts, layout: Layout, measure: ShareCardLine.Measure) -> [Line] {
        func moved(_ line: ShareCardLine, to baseline: CGFloat) -> ShareCardLine {
            ShareCardLine(text: line.text, face: line.face, size: line.size, x: line.x, baseline: baseline, width: line.width,
                          kern: line.kern, truncated: line.truncated)
        }
        // 帯
        let band = layout.bandTop + Band.baseline
        var result = [Line(part: .band, line: ShareCardLine(
            text: Band.eyebrow, face: .digitsMedium, size: Band.eyebrowSize, x: margin, baseline: band,
            width: ShareCardLine.width(Band.eyebrow, .digitsMedium, Band.eyebrowSize, kern: Band.eyebrowKern, measure: measure),
            kern: Band.eyebrowKern), ink: Ink.text)]
        if let volume = texts.volume {
            let number = ShareCardLine.right("\(volume)", .mincho, size: Band.numberSize, right: right, baseline: band, measure: measure)
            result.append(Line(part: .band, line: .right(Band.vol, .sansItalic, size: Band.volSize, right: number.x - Band.volGap,
                                                         baseline: band, measure: measure), ink: Ink.vol))
            result.append(Line(part: .band, line: number, ink: Ink.text))
        }
        // 題
        if let title = head.title {
            for (index, text) in title.lines.enumerated() {
                let top = layout.titleTop + CGFloat(index) * title.size * Title.lineHeight
                let line = ShareCardLine.fit(text, .mincho, size: title.size, minimum: title.size, kern: Title.kern,
                                             x: margin - title.size * Title.hang, baseline: top + title.size * Title.baseline,
                                             maxWidth: contentWidth, measure: measure)
                result.append(Line(part: .title, line: line, ink: Ink.text))
            }
        }
        // 撮影地と日付
        let sub = layout.subTop + Sub.baseline
        if let place = head.place { result.append(Line(part: .sub, line: moved(place, to: sub), ink: Ink.text)) }
        if let date = head.date { result.append(Line(part: .sub, line: moved(date, to: sub), ink: Ink.date)) }
        // 撮影の値。入らなければカメラを落とし、それでも入らなければ後ろの値から落とす（33px より小さくしない）
        if let top = layout.exifTop {
            var parts: [(String, ShareCardLine.Face)] = texts.values.map { ($0, .digits) }
            if let camera = texts.camera { parts.insert((camera, .digitsMedium), at: 0) }
            func width(_ list: [(String, ShareCardLine.Face)]) -> CGFloat {
                list.reduce(0) { $0 + measure($1.0, $1.1, Exif.size) } + CGFloat(max(0, list.count - 1)) * Exif.gap
            }
            if width(parts) > contentWidth, texts.camera != nil { parts.removeFirst() }
            while width(parts) > contentWidth, !parts.isEmpty { parts.removeLast() }
            var x = margin
            for (text, face) in parts {
                let line = ShareCardLine(text: text, face: face, size: Exif.size, x: x, baseline: top + Exif.baseline,
                                         width: measure(text, face, Exif.size))
                result.append(Line(part: .exif, line: line, ink: Ink.exif))
                x = line.maxX + Exif.gap
            }
        }
        return result
    }

    /// 帯の細い線の枠（「JOURNEY PHOTO」と Vol. の間。短くなるなら nil）
    static func rule(_ lines: [Line], layout: Layout) -> CGRect? {
        let band = lines.filter { $0.part == .band }.map(\.line)
        guard let eyebrow = band.first else { return nil }
        let x = eyebrow.maxX + Band.ruleGap
        let end = band.count > 1 ? band[1].x : right
        let width = min(Band.ruleWidth, end - Band.ruleGap - x)
        guard width >= Band.ruleMinimumWidth else { return nil }
        return CGRect(x: x, y: layout.bandTop + Band.ruleY, width: width, height: Band.ruleHeight)
    }

    // MARK: - 題を幅に入れる

    /// 題の大きさと行。はじめの大きさから 60 まで縮めて1行に入れ、入らなければ2行に入る一番大きい大きさ（「・」や空きの後ろで折る）。
    /// 60 の2行でも入らなければ2行目を「…」で切る（`truncated`）。`measure` は字の幅（字間込み）
    struct FittedTitle: Equatable {
        let size: CGFloat
        let lines: [String]
        let truncated: Bool
    }

    static func fitTitle(_ text: String, base: CGFloat, maxWidth: CGFloat = contentWidth,
                         measure: (String, CGFloat) -> CGFloat) -> FittedTitle {
        var size = base
        while size >= Title.minimumSize {
            if measure(text, size) <= maxWidth { return FittedTitle(size: size, lines: [text], truncated: false) }
            size -= 1
        }
        // 「・」や空きの後ろで分けた2行（長い方がいちばん短くなる所）。どの大きさでも入らなければ、入る長さで分ける
        let parts = splitAtSeparator(text) { measure($0, Title.minimumSize) }
        size = base
        while size >= Title.minimumSize {
            if let lines = parts, lines.allSatisfy({ measure($0, size) <= maxWidth }) {
                return FittedTitle(size: size, lines: lines, truncated: false)
            }
            size -= 1
        }
        size = base
        while size >= Title.minimumSize {
            let lines = wrap(text, maxWidth: maxWidth) { measure($0, size) }
            if lines.count == 2, measure(lines[1], size) <= maxWidth {
                return FittedTitle(size: size, lines: lines, truncated: false)
            }
            size -= 1
        }
        let lines = wrap(text, maxWidth: maxWidth) { measure($0, Title.minimumSize) }
        return FittedTitle(size: Title.minimumSize, lines: lines, truncated: true)
    }

    /// 「・」や空きの後ろで2行に分ける。分けられる所が無ければ nil。いくつもあれば、長い方の行がいちばん短くなる所
    static func splitAtSeparator(_ text: String, measure: (String) -> CGFloat) -> [String]? {
        let chars = Array(text)
        let separators: Set<Character> = ["・", " ", "\u{3000}"]
        var best: (lines: [String], width: CGFloat)?
        for index in chars.indices.dropFirst() where separators.contains(chars[index - 1]) {
            let lines = [String(chars[..<index]), String(chars[index...])].map { $0.trimmingCharacters(in: .whitespaces) }
            guard lines.allSatisfy({ !$0.isEmpty }) else { continue }
            let width = lines.map(measure).max() ?? 0
            if width < best?.width ?? .infinity { best = (lines, width) }
        }
        return best?.lines
    }

    /// 2行に分ける（1行目は幅に入る一番長い頭。ラテン文字の語の途中では切らない・行頭に句読点を置かない）
    static func wrap(_ text: String, maxWidth: CGFloat, measure: (String) -> CGFloat) -> [String] {
        let chars = Array(text)
        guard chars.count > 1 else { return [text] }
        var cut = 0
        for end in 1...chars.count {
            if measure(String(chars[0..<end])) <= maxWidth { cut = end } else { break }
        }
        if cut >= chars.count { return [text] }
        cut = max(1, cut)
        // ラテン文字の語の途中なら、その語の頭まで戻す（空白があれば）
        if chars[cut].isLetter, chars[cut - 1].isLetter, chars[cut].isASCII,
           let space = chars[0..<cut].lastIndex(of: " "), space > 0 {
            cut = space + 1
        }
        // 行頭に来てはいけない字（句読点・閉じ括弧・長音）は前の行に寄せず、1字前で切る
        let noStart: Set<Character> = ["、", "。", "，", "．", "」", "』", "）", ")", "！", "？", "!", "?", "ー", "…", ",", "."]
        while cut > 1, noStart.contains(chars[cut]) { cut -= 1 }
        let first = String(chars[0..<cut]).trimmingCharacters(in: .whitespaces)
        let rest = String(chars[cut...]).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? [first] : [first, rest]
    }

    // MARK: - 字の中身

    struct Texts: Equatable {
        /// 題（投稿の題。無ければ撮影地）。無ければ題の行を出さない
        let title: String?
        /// 撮影地（題が撮影地のときは nil・重ねない）
        let place: String?
        /// 撮影地を大きい単位だけにした字（撮影地の行が入らないとき）
        var placeFallback: String? = nil
        /// 「2026.10.10」。出さないなら nil
        let date: String?
        /// カメラ（無ければ nil）
        let camera: String?
        /// 絞り・シャッター・ISO（無い値は入れない）
        let values: [String]
        /// 自分の何番目の投稿か（`volume(of:among:)`）。分からなければ nil（「Vol.」も出さない）
        let volume: Int?

        var hasExif: Bool { camera != nil || !values.isEmpty }
    }

    /// 字を組む。`title` が空なら撮影地を題にし、撮影地の行には重ねない
    static func texts(title: String?, place: String?, placeFallback: String? = nil, takenDay: Date?, showsDate: Bool,
                      camera: String?, aperture: String?, exposure: String?, iso: Int?, volume: Int?) -> Texts {
        let ownTitle = title.flatMap(oneLine)
        let placeText = place.flatMap(oneLine)
        let date = showsDate ? takenDay.map(KoyomiCard.dateText) : nil
        // 大きい単位だけの字は、撮影地を出すときだけ（撮影地を伏せたら出さない）
        let fallback = placeText == nil ? nil : placeFallback.flatMap(oneLine).flatMap { $0 == placeText ? nil : $0 }
        let values = [aperture.flatMap(oneLine), exposure.flatMap(oneLine), iso.map { "ISO \($0)" }].compactMap { $0 }
        return Texts(title: ownTitle ?? placeText,
                     place: ownTitle == nil ? nil : placeText,
                     placeFallback: ownTitle == nil ? nil : fallback,
                     date: date,
                     camera: camera.flatMap(oneLine),
                     values: values,
                     volume: volume.flatMap { $0 > 0 ? $0 : nil })
    }

    /// 投稿の共有カード（`SignatureShareCardRenderer.Credit`）の字。撮影地は共有カードの2行（大きい単位・小さい単位）を1行に
    static func texts(for credit: SignatureShareCardRenderer.Credit) -> Texts {
        let place = credit.place ?? LocationMatch.shareCardPlace(credit.location)
        return texts(title: credit.title, place: placeLine(place), placeFallback: place?.primary,
                     takenDay: credit.takenDay, showsDate: credit.showsDate,
                     camera: credit.camera, aperture: credit.aperture, exposure: credit.exposure, iso: credit.iso,
                     volume: credit.volume)
    }

    /// 撮影地の2行を1行に。和文（日本・和名の国）は大きい順「石川県 金沢市」、ラテン文字は小さい順「Versailles, France」。
    /// 区切りに「・」を使わない
    static func placeLine(_ place: LocationMatch.ShareCardPlace?) -> String? {
        guard let place, let primary = oneLine(place.primary) else { return nil }
        guard let secondary = place.secondary.flatMap(oneLine), secondary != primary else { return primary }
        if LocationMatch.hasJapaneseScript(primary) { return "\(primary) \(secondary)" }
        return "\(secondary), \(primary)"
    }

    /// 改行・前後の空白を1行にそろえ、空なら nil
    static func oneLine(_ value: String) -> String? {
        let joined = value.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return joined.isEmpty ? nil : joined
    }

    // MARK: - Vol. の番号

    /// その写真が自分の何番目の投稿か（2026-11-18 まとめ役の決定・判断）。
    /// - 数えるのは**自分の公開した投稿**（`/user/photos` の全件から下書き `published == false` を除く）
    /// - **同じ投稿の束（`groupId`）は1つ**と数える（何枚まとめて投稿しても1号）。束の時刻はいちばん早い1枚
    /// - 投稿した日時（`createdAt`・ISO8601 なので文字の順＝時刻の順）の古い順に 1 から。前の投稿を消すと繰り上がる
    /// - **分からないときは nil**（「Vol.」を出さない）: 一覧が無い（読めない・圏外）、写真が一覧に無い、
    ///   どれかの投稿に `createdAt` が無い（順が決められない）
    /// - `justPosted`: 投稿したばかりで、まだ一覧（利用者の索引・結果整合）に無い写真（`PostedPhotos` と同じ考え）
    /// - **下書きを後で公開すると番号がずれる**（並びは作った時刻 `createdAt` で、公開した時刻ではない）。直さない
    ///   （2026-11-19 まとめ役の判断）。サーバーの `firstPublishedAt` は配らない欄なので、返すかは owner の判断待ちの札（#644）
    static func volume(of photoId: String?, among mine: [Photo]?, justPosted: Photo? = nil) -> Int? {
        guard let photoId, !photoId.isEmpty, var all = mine else { return nil }
        if let justPosted, justPosted.id == photoId, !all.contains(where: { $0.id == photoId }) {
            all.append(justPosted)
        }
        let posts = all.filter { $0.published != false }
        guard let target = posts.first(where: { $0.id == photoId }) else { return nil }
        func key(_ photo: Photo) -> String {
            if let group = photo.groupId, !group.isEmpty { return "g:" + group }
            return "p:" + photo.id
        }
        var earliest: [String: String] = [:]
        for photo in posts {
            guard let created = photo.createdAt, !created.isEmpty else { return nil }
            let k = key(photo)
            if let known = earliest[k], known <= created { continue }
            earliest[k] = created
        }
        let ordered = earliest.sorted { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }
        guard let index = ordered.firstIndex(where: { $0.key == key(target) }) else { return nil }
        return index + 1
    }
}
