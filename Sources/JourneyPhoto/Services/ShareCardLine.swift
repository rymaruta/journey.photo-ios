import Foundation

/// 共有カードに描く字1本（1080 幅の画素・`baseline` は字の下の線）。
///
/// 置く所の計算を描く処理（CoreGraphics）から切り離し、Linux でも「枠からはみ出さない・重ならない」を試せるようにした
/// （`ShareCardPlanTests`）。字の幅を測る関数は外から渡す（描くときは本物の書体・試験では大まかな幅）。
struct ShareCardLine: Equatable {
    /// 書体。描くときの `UIFont` は `SignatureShareCardRenderer.font(_:_:for:)`
    enum Face: Equatable, Sendable, CaseIterable {
        case sans, sansSemibold, sansItalic
        /// 数字の幅をそろえた SF
        case digits, digitsMedium, digitsSemibold
        /// システムのセリフ（ロゴの字と、アイコンの無いときの頭文字）
        case serif
        /// システムのセリフの太字（帯・プリント・フィルムの大きな字）
        case serifBold
        /// 同梱の明朝（写真の色・雑誌の大きな字）
        case mincho
    }

    /// 字の幅（字間は含まない）
    typealias Measure = (_ text: String, _ face: Face, _ size: CGFloat) -> CGFloat

    let text: String
    let face: Face
    let size: CGFloat
    let x: CGFloat
    let baseline: CGFloat
    /// 描く幅（最後の字の後ろの字間は含まない）
    let width: CGFloat
    /// 字間（字の大きさに対する倍率）
    var kern: CGFloat = 0
    /// 幅に入らず末尾を「…」にした
    var truncated = false
    /// 左の空き（全角の「（」の左半分など）を、そろえる線より左へ出した量。見える字は `x + hang` から
    var hang: CGFloat = 0

    /// 字の見える上端と下端（下の線から・字の大きさに対する倍率。和文と、g・p の下に出る分まで）
    static let ascent: CGFloat = 0.92
    static let descent: CGFloat = 0.24
    /// SF の1行の高さと、行の上端から下の線まで（字の大きさに対する倍率）
    static let lineHeight: CGFloat = 1.193
    static let lineAscent: CGFloat = 0.952
    /// 大文字の高さの半分（字の横に印を置くときの、下の線から縦の中心まで）
    static let halfCap: CGFloat = 0.335

    var maxX: CGFloat { x + width }
    var box: CGRect {
        CGRect(x: x + hang, y: baseline - size * Self.ascent, width: width - hang, height: size * (Self.ascent + Self.descent))
    }

    /// 字間を入れた幅
    static func width(_ text: String, _ face: Face, _ size: CGFloat, kern: CGFloat = 0, measure: Measure) -> CGFloat {
        measure(text, face, size) + kern * size * CGFloat(max(0, text.count - 1))
    }

    /// 幅に入るまで `step` ずつ縮めて1行に置く（下限でも入らなければ末尾を「…」にする）
    static func fit(_ text: String, _ face: Face, size: CGFloat, minimum: CGFloat, step: CGFloat = 1, kern: CGFloat = 0,
                    x: CGFloat, baseline: CGFloat, maxWidth: CGFloat, measure: Measure) -> ShareCardLine {
        func wide(_ value: String, _ s: CGFloat) -> CGFloat { width(value, face, s, kern: kern, measure: measure) }
        var fitted = size
        while fitted > minimum, wide(text, fitted) > maxWidth { fitted = max(minimum, fitted - step) }
        let shown = ShareCardText.truncate(text, maxWidth: maxWidth, size: fitted, measure: wide)
        return ShareCardLine(text: shown, face: face, size: fitted, x: x, baseline: baseline,
                             width: min(maxWidth, wide(shown, fitted)), kern: kern, truncated: shown != text)
    }

    /// 右端を `right` にそろえて置く（縮めない・短い決まった字）
    static func right(_ text: String, _ face: Face, size: CGFloat, right: CGFloat, baseline: CGFloat,
                      measure: Measure) -> ShareCardLine {
        let width = measure(text, face, size)
        return ShareCardLine(text: text, face: face, size: size, x: right - width, baseline: baseline, width: width)
    }
}

/// ロゴのマークと「Journey Photo」の字（右揃え）
struct ShareCardWordmark: Equatable {
    static let text = "Journey Photo"
    static let gap: CGFloat = 12
    let line: ShareCardLine
    let mark: CGRect

    init(right: CGFloat, baseline: CGFloat, size: CGFloat, measure: ShareCardLine.Measure) {
        line = .right(Self.text, .serif, size: size, right: right, baseline: baseline, measure: measure)
        let side = size * 1.15
        mark = CGRect(x: line.x - Self.gap - side, y: baseline - size * ShareCardLine.halfCap - side / 2, width: side, height: side)
    }

    var minX: CGFloat { mark.minX }
}

/// 撮影者の名前と、その横の印（認証・Pro・初期・章）
struct ShareCardNameLine: Equatable {
    let name: ShareCardLine
    /// 印の左上（無ければ nil）
    let marks: CGPoint?
    let marksWidth: CGFloat

    /// 名前の字の下限（はじめの大きさの 0.72 倍か 16 の大きい方）
    static func minimumSize(_ size: CGFloat) -> CGFloat { max(16, size * 0.72) }
    /// 名前と印の間
    static let markGap: CGFloat = 5
    static let markHeight: CGFloat = 27

    init(_ credit: SignatureShareCardRenderer.Credit, x: CGFloat, baseline: CGFloat, maxWidth: CGFloat, size: CGFloat,
         measure: ShareCardLine.Measure) {
        let text = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let width = credit.marksWidth
        let room = max(120, maxWidth - width - (width > 0 ? Self.markGap : 0))
        name = .fit(text, .sansSemibold, size: size, minimum: Self.minimumSize(size), x: x, baseline: baseline,
                    maxWidth: room, measure: measure)
        marksWidth = width
        // 印の縦の中心は、名前の行の縦の中心
        let middle = baseline - name.size * (ShareCardLine.lineAscent - ShareCardLine.lineHeight / 2)
        marks = width > 0 ? CGPoint(x: name.maxX + Self.markGap, y: middle - Self.markHeight / 2) : nil
    }

    var maxX: CGFloat { marks.map { $0.x + marksWidth } ?? name.maxX }
}

extension SignatureShareCardRenderer.Credit {
    /// 名前の横の印の数
    var markCount: Int {
        (verified ? 1 : 0) + (proStyle == nil ? 0 : 1) + (early ? 1 : 0)
            + ((badge.map { BadgeCatalog.isKnown($0.key) } ?? false) ? 1 : 0)
    }
    /// 印の幅（1つ 30。横長の Pro の印は 46）
    var marksWidth: CGFloat { CGFloat(markCount * 30 + (proStyle == .plate ? 16 : 0)) }

    /// 撮影地の小さい単位（括弧を外した市区町村）。無ければ nil
    var smallPlace: String? {
        guard placeLines.count > 1 else { return nil }
        return placeLines[1].trimmingCharacters(in: CharacterSet(charactersIn: "（）()"))
    }

    /// 撮影地を1行にしたもの（「滋賀県 高島市」）。無ければ空文字
    var placeOneLine: String { [placeLines.first, smallPlace].compactMap { $0 }.joined(separator: " ") }

    /// 撮影情報の字（カメラ・レンズ・撮影値）。空の項目は空文字
    var exifValues: (camera: String, lens: String, exposure: String) {
        func clean(_ value: String?) -> String { value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
        let exposure = [clean(aperture), clean(exposure), iso.map { "ISO\($0)" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: "  ")
        return (clean(camera), clean(lens), exposure)
    }

    /// 撮影情報の1行（カメラ・レンズ・撮影値を全角の空きで）
    var exifLine: String {
        let exif = exifValues
        return [exif.camera, exif.lens, exif.exposure].filter { !$0.isEmpty }.joined(separator: "\u{2003}")
    }

    /// 撮影値だけの1行（フィルムの主役。絞り、シャッター、ISO を全角の空きで）
    var heroExposure: String {
        [aperture, exposure, iso.map { "ISO \($0)" }]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\u{2003}")
    }
}
