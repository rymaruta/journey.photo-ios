import Foundation

/// 共有カードのプリントとフィルムの寸法と、字の置き場。
///
/// どちらも字は `ShareCardSafeArea` の枠の中に、下から数えて置く（`textBase` が字の下端）。
/// 4:5・1:1 は端から 72（短い辺の 6.7%）、9:16 はストーリーの下の帯（20%）の上。写真は安全域の外にはみ出してよい（字ではない）。
/// 描く処理（`SignatureShareCardStyles.swift`）と単体テストが同じ数を使う。
extension ShareCardMap {
    /// 字の左右・上下の余白（短い辺の 6.7%。安全域 6% に字の形の張り出しの余りを足す）
    static let newStyleMargin: CGFloat = 72

    /// 字を置く下端。4:5・1:1 は下から 72、9:16 は安全域の下端（ストーリーの返信欄の上）
    static func textBase(ratio: SignatureShareCardRenderer.Ratio) -> CGFloat {
        let height = 1080 / CGFloat(ratio.rawValue)
        return min(height - newStyleMargin, ShareCardSafeArea.rect(ratio: ratio).maxY.rounded(.down))
    }

    // MARK: - プリント

    /// 白い紙の焼き増し。写真の周りに白いフチ、下の広いフチに明朝の撮影地と撮影者（墨の字。真鍮は黒地の上だけなので使わない）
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
        static let subMinimumFontSize: CGFloat = 19
        static let nameFontSize: CGFloat = 24
        static let infoFontSize: CGFloat = 20
        static let infoMinimumFontSize: CGFloat = 16
        static let wordmarkSize: CGFloat = 26
        /// 撮影者の幅（右のロゴの手前まで）
        static let nameWidth: CGFloat = 612
        /// 撮影情報と住所の間
        static let infoGap: CGFloat = 32

        let height: CGFloat
        let base: CGFloat
        init(ratio: SignatureShareCardRenderer.Ratio) {
            height = Self.width / CGFloat(ratio.rawValue)
            base = ShareCardMap.textBase(ratio: ratio)
        }
        /// 字の下の線（撮影地・市・撮影者とロゴ・撮影情報と住所）
        var placeBaseline: CGFloat { base - 149 }
        var subBaseline: CGFloat { base - 103 }
        var nameBaseline: CGFloat { base - 50 }
        var infoBaseline: CGFloat { base - 7 }
        var photoRect: CGRect {
            CGRect(x: Self.margin, y: Self.margin, width: Self.contentWidth, height: base - 238 - Self.margin)
        }

        /// 字の置き場
        struct Plan: Equatable {
            let place: ShareCardLine?
            let sub: ShareCardLine?
            let name: ShareCardNameLine
            let info: ShareCardLine?
            let wordmark: ShareCardWordmark
            let address: ShareCardLine

            var lines: [ShareCardLine] {
                [place, sub, name.name, info, wordmark.line, address].compactMap { $0 }
            }
        }

        func plan(_ credit: SignatureShareCardRenderer.Credit, measure: ShareCardLine.Measure) -> Plan {
            let address = ShareCardLine.right(Layout.siteAddress, .sans, size: Self.infoFontSize, right: Self.contentRight,
                                              baseline: infoBaseline, measure: measure)
            let info = credit.exifLine
            return Plan(
                place: credit.placeLines.first.map {
                    .fit($0, .serifBold, size: Self.placeFontSize, minimum: Self.placeMinimumFontSize, x: Self.contentLeft,
                         baseline: placeBaseline, maxWidth: Self.contentWidth, measure: measure)
                },
                sub: credit.smallPlace.map {
                    .fit($0, .sansSemibold, size: Self.subFontSize, minimum: Self.subMinimumFontSize, x: Self.contentLeft,
                         baseline: subBaseline, maxWidth: Self.contentWidth, measure: measure)
                },
                // 撮影情報が無ければ、撮影者を下の行に下ろす
                name: ShareCardNameLine(credit, x: Self.contentLeft, baseline: info.isEmpty ? infoBaseline : nameBaseline,
                                        maxWidth: Self.nameWidth, size: Self.nameFontSize, measure: measure),
                info: info.isEmpty ? nil
                    : .fit(info, .sans, size: Self.infoFontSize, minimum: Self.infoMinimumFontSize, x: Self.contentLeft,
                           baseline: infoBaseline, maxWidth: address.x - Self.infoGap - Self.contentLeft, measure: measure),
                wordmark: ShareCardWordmark(right: Self.contentRight, baseline: nameBaseline, size: Self.wordmarkSize,
                                            measure: measure),
                address: address)
        }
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
        /// 写真の幅。横長の写真は、上下の切れ方が増えない所まで、いちばん外の穴の端（17・1063）まで広げる
        static let photoWidth: ClosedRange<CGFloat> = 1000...1046
        static let heroFontSize: CGFloat = 52
        static let heroMinimumFontSize: CGFloat = 30
        static let placeFontSize: CGFloat = 34
        static let placeMinimumFontSize: CGFloat = 24
        static let placeKern: CGFloat = 0.02
        /// 撮影値が無いときの撮影地
        static let largePlaceFontSize: CGFloat = 50
        static let largePlaceMinimumFontSize: CGFloat = 30
        static let gearFontSize: CGFloat = 22
        static let gearMinimumFontSize: CGFloat = 18
        static let nameFontSize: CGFloat = 24
        static let addressFontSize: CGFloat = 20
        static let wordmarkSize: CGFloat = 26
        /// 左の列（撮影地・撮影者）の幅。右はロゴと住所
        static let leftColumnWidth: CGFloat = 612
        static let gearWidth: CGFloat = 636

        let height: CGFloat
        let base: CGFloat
        /// フィルムの上端。9:16 はフィードの 4:5 の切り取りの上端にそろえる（上の穴の列が切られない）
        let stripTop: CGFloat
        init(ratio: SignatureShareCardRenderer.Ratio) {
            height = Self.width / CGFloat(ratio.rawValue)
            base = ShareCardMap.textBase(ratio: ratio)
            stripTop = max(56, ShareCardSafeArea.feedCropInset(width: Self.width, height: height).rounded(.up))
        }
        /// 字の下の線（撮影地・撮影値・機材・撮影者と住所）
        var placeBaseline: CGFloat { base - 178 }
        var heroBaseline: CGFloat { base - 105 }
        var gearBaseline: CGFloat { base - 56 }
        var nameBaseline: CGFloat { base - 7 }
        var stripBottom: CGFloat { base - 237 }
        var stripRect: CGRect { CGRect(x: 0, y: stripTop, width: Self.width, height: stripBottom - stripTop) }
        /// 写真（幅 ÷ 高さ = `aspect`）の枠
        func photoRect(aspect: CGFloat) -> CGRect {
            let top = stripTop + Self.holeInset + Self.holeHeight + Self.frameGap
            let bottom = stripBottom - Self.holeInset - Self.holeHeight - Self.frameGap
            let natural = aspect.isFinite && aspect > 0 ? (bottom - top) * aspect : 0
            let width = min(Self.photoWidth.upperBound, max(Self.photoWidth.lowerBound, natural))
            return CGRect(x: (Self.width - width) / 2, y: top, width: width, height: bottom - top)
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

        /// 字の置き場
        struct Plan: Equatable {
            let place: ShareCardLine?
            let hero: ShareCardLine?
            let gear: ShareCardLine?
            let name: ShareCardNameLine
            let wordmark: ShareCardWordmark
            let address: ShareCardLine

            var lines: [ShareCardLine] {
                [place, hero, gear, name.name, wordmark.line, address].compactMap { $0 }
            }
        }

        func plan(_ credit: SignatureShareCardRenderer.Credit, measure: ShareCardLine.Measure) -> Plan {
            let hero = credit.heroExposure, placeText = credit.placeOneLine
            let exif = credit.exifValues
            let gear = [exif.camera, exif.lens].filter { !$0.isEmpty }.joined(separator: "\u{2003}")
            let place: ShareCardLine?
            if placeText.isEmpty {
                place = nil
            } else if hero.isEmpty {
                // 撮影値が無いときは、撮影地を大きく、下の行に詰める（機材があればその上）
                place = .fit(placeText, .serifBold, size: Self.largePlaceFontSize, minimum: Self.largePlaceMinimumFontSize,
                             x: Self.contentLeft, baseline: gear.isEmpty ? gearBaseline : heroBaseline,
                             maxWidth: Self.leftColumnWidth, measure: measure)
            } else {
                place = .fit(placeText, .serifBold, size: Self.placeFontSize, minimum: Self.placeMinimumFontSize,
                             kern: Self.placeKern, x: Self.contentLeft, baseline: placeBaseline,
                             maxWidth: Self.leftColumnWidth, measure: measure)
            }
            return Plan(
                place: place,
                hero: hero.isEmpty ? nil
                    : .fit(hero, .digitsSemibold, size: Self.heroFontSize, minimum: Self.heroMinimumFontSize,
                           x: Self.contentLeft, baseline: heroBaseline, maxWidth: Self.contentWidth, measure: measure),
                gear: gear.isEmpty ? nil
                    : .fit(gear, .sans, size: Self.gearFontSize, minimum: Self.gearMinimumFontSize, x: Self.contentLeft,
                           baseline: gearBaseline, maxWidth: Self.gearWidth, measure: measure),
                name: ShareCardNameLine(credit, x: Self.contentLeft, baseline: nameBaseline, maxWidth: Self.leftColumnWidth,
                                        size: Self.nameFontSize, measure: measure),
                // ロゴは撮影地と同じ線
                wordmark: ShareCardWordmark(right: Self.contentRight, baseline: place?.baseline ?? placeBaseline,
                                            size: Self.wordmarkSize, measure: measure),
                address: .right(Layout.siteAddress, .sans, size: Self.addressFontSize, right: Self.contentRight,
                                baseline: nameBaseline, measure: measure))
        }
    }
}
