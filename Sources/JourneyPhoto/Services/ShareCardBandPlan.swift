import Foundation

/// 帯の型の、字と記号の置き場（寸法の土台は `ShareCardMap.Layout`）。描く処理は `SignatureShareCardRenderer.render`。
///
/// 下の段は、上の行が「撮影者 | 撮影地」、区切り線、下の行が撮影情報、右に地図。
struct ShareCardBandPlan {
    typealias L = ShareCardMap.Layout
    typealias Line = ShareCardLine

    /// 地図の枠に入れるもの
    enum MapSlot: Equatable {
        /// 地図を出さない（場所が分からない）
        case absent
        /// 国の輪郭の、収める範囲
        case shape(ShareCardMap.Bounds)
        /// 点はあるが、輪郭の表に無い所（小さな島・海の上）
        case unknown
    }

    /// 撮影情報の1つ（記号と字）
    struct Info: Equatable {
        let symbol: String
        let symbolRect: CGRect
        let line: Line
    }

    // 寸法
    /// 段の端から中身まで
    static let padding: CGFloat = 32
    static var left: CGFloat { L.margin + padding }
    static var right: CGFloat { L.width - L.margin - padding }
    static let avatarSize: CGFloat = 76
    /// 撮影情報のある段で、段の上端からアイコンの中心まで
    static let rowCenter: CGFloat = 64
    /// 名前の列の左（アイコンの左から）と幅
    static let nameOffset: CGFloat = 96
    static let nameColumn: ClosedRange<CGFloat> = 165...240
    /// 名前の列 → 縦の線 → ピン → 撮影地
    static let dividerGap: CGFloat = 12
    static let pinGap: CGFloat = 20
    static let pinSize: CGFloat = 37
    static let placeGap: CGFloat = 67
    static let placeSize: CGFloat = 30
    static let placeMinimumSize: CGFloat = 17
    static let placeLineHeight: CGFloat = 1.25
    /// 2行目の「（」を左へ出す量（字の大きさに対する倍率）。2行の字の頭がそろう
    static let bracketHang: CGFloat = 0.42
    /// 地図（段の上下の余白・幅の上限）と、手前に空ける幅
    static let mapPadding: CGFloat = 16
    static let mapMaxWidth: CGFloat = 236
    static let mapGapToPlace: CGFloat = 24
    static let mapGapToRule: CGFloat = 28
    /// 撮影情報の行（中心は段の中身の下端から）
    static let infoFromBottom: CGFloat = 42
    static let infoSize: CGFloat = 22
    static let infoMinimumSize: CGFloat = 16
    static let infoSymbolScale: CGFloat = 1.35
    static let infoSymbolGap: CGFloat = 8
    static let infoGap: ClosedRange<CGFloat> = 22...40
    /// 縮める途中で見る間
    static let infoPreferredGap: CGFloat = 30
    static let infoDividerHalf: CGFloat = 16
    /// 字の下の線を行の中心から下げる量（字の大きさに対する倍率）
    static let infoBaseline: CGFloat = 0.36

    let layout: L
    let markRect: CGRect
    let wordmark: Line
    let tagline: Line
    let address: Line
    let avatar: CGRect
    let initial: Line
    let name: Line
    let marks: CGPoint?
    let marksWidth: CGFloat
    let username: Line?
    /// 撮影者と撮影地の間の縦の線（撮影地が無ければ nil）
    let rowDividerX: CGFloat?
    let pin: CGRect?
    let place: [Line]
    let map: CGRect?
    /// 区切り線の縦の中心と右端（撮影情報が無ければ nil）
    let separator: CGPoint?
    let info: [Info]
    let infoDividerXs: [CGFloat]
    let infoCenterY: CGFloat

    init(credit: SignatureShareCardRenderer.Credit, ratio: SignatureShareCardRenderer.Ratio, map slot: MapSlot,
         measure: Line.Measure) {
        let exif = credit.exifValues
        let items = [("camera", exif.camera), ("camera.aperture", exif.lens), ("timer", exif.exposure)].filter { !$0.1.isEmpty }
        let layout = L(ratio: ratio, hasShotInfo: !items.isEmpty)
        self.layout = layout
        let bandTop = layout.photoBottom, content = layout.contentHeight

        // 見出し
        let middle = layout.headerCenterY
        markRect = CGRect(x: L.contentLeft, y: middle - L.headerMarkSize / 2, width: L.headerMarkSize, height: L.headerMarkSize)
        wordmark = .fit(ShareCardWordmark.text, .serif, size: L.headerWordmarkSize, minimum: L.headerWordmarkSize,
                        x: L.contentLeft + L.headerMarkSize + 17,
                        baseline: middle + L.headerWordmarkSize * Line.halfCap, maxWidth: 365, measure: measure)
        let taglineLine = L.taglineFontSize * Line.lineHeight
        let block = taglineLine + L.taglineAddressGap + L.siteAddressFontSize * Line.lineHeight
        let blockTop = middle - block / 2
        tagline = .right(L.tagline, .sans, size: L.taglineFontSize, right: L.contentRight + L.taglineOverhang,
                         baseline: blockTop + L.taglineFontSize * Line.lineAscent, measure: measure)
        address = .right(L.siteAddress, .sans, size: L.siteAddressFontSize, right: L.contentRight,
                         baseline: blockTop + taglineLine + L.taglineAddressGap + L.siteAddressFontSize * Line.lineAscent,
                         measure: measure)

        // 地図
        let mapHeight = content - Self.mapPadding * 2
        let mapWidth: CGFloat?
        switch slot {
        case .absent: mapWidth = nil
        case .shape(let bounds): mapWidth = ShareCardMap.mapWidth(bounds, maxWidth: Self.mapMaxWidth, height: mapHeight)
        case .unknown: mapWidth = min(Self.mapMaxWidth, mapHeight)
        }
        map = mapWidth.map { CGRect(x: Self.right - $0, y: bandTop + Self.mapPadding, width: $0, height: mapHeight) }

        // 撮影者
        let rowY = items.isEmpty ? bandTop + content / 2 : bandTop + Self.rowCenter
        let avatar = CGRect(x: Self.left, y: rowY - Self.avatarSize / 2, width: Self.avatarSize, height: Self.avatarSize)
        self.avatar = avatar
        let trimmed = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = trimmed.isEmpty ? "J" : String(trimmed.prefix(1))
        let initialWidth = measure(first, .serif, 34)
        initial = Line(text: first, face: .serif, size: 34, x: avatar.midX - initialWidth / 2, baseline: rowY + 12, width: initialWidth)

        let nameX = Self.left + Self.nameOffset
        let nameSize: CGFloat = 26
        // 印が3つ以上なら、名前の下に印の行を分ける（名前を縮めすぎない）
        let stacked = credit.markCount >= 3
        let marksWidth = credit.marksWidth
        self.marksWidth = marksWidth
        let natural = measure(trimmed, .sansSemibold, nameSize) + (stacked || marksWidth == 0 ? 0 : marksWidth + ShareCardNameLine.markGap + 1)
        let column = min(Self.nameColumn.upperBound, max(Self.nameColumn.lowerBound, natural))
        let handle = credit.username?.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@")) ?? ""
        let handleSize: CGFloat = stacked ? 16 : 21
        let markLine: CGFloat = stacked ? 28 : 0
        let nameLine = nameSize * Line.lineHeight
        let rowBlock = nameLine + markLine + (handle.isEmpty ? 0 : handleSize * Line.lineHeight + 4)
        let nameTop = rowY - rowBlock / 2
        if stacked {
            name = .fit(trimmed, .sansSemibold, size: nameSize, minimum: ShareCardNameLine.minimumSize(nameSize), x: nameX,
                        baseline: nameTop + nameSize * Line.lineAscent, maxWidth: column, measure: measure)
            marks = CGPoint(x: nameX, y: nameTop + nameLine)
        } else {
            let author = ShareCardNameLine(credit, x: nameX, baseline: nameTop + nameSize * Line.lineAscent, maxWidth: column,
                                           size: nameSize, measure: measure)
            name = author.name
            marks = author.marks
        }
        username = handle.isEmpty ? nil
            : .fit("@" + handle, .sans, size: handleSize, minimum: 16, x: nameX,
                   baseline: nameTop + nameLine + markLine + 4 + handleSize * Line.lineAscent, maxWidth: column, measure: measure)

        // 撮影地（決まった2行・行の中では折らない）
        let lines = credit.placeLines
        let dividerX = nameX + column + Self.dividerGap
        if lines.isEmpty {
            rowDividerX = nil
            pin = nil
            place = []
        } else {
            rowDividerX = dividerX
            pin = CGRect(x: dividerX + Self.pinGap, y: rowY - Self.pinSize / 2, width: Self.pinSize, height: Self.pinSize)
            let placeX = dividerX + Self.placeGap
            let room = (map.map { $0.minX - Self.mapGapToPlace } ?? Self.right) - placeX
            let fitted = ShareCardText.fitLines(lines, maxWidth: room, preferredSize: Self.placeSize,
                                                minimumSize: Self.placeMinimumSize, measure: { measure($0, .sansSemibold, $1) })
            let pitch = fitted.size * Self.placeLineHeight
            let top = rowY - CGFloat(fitted.lines.count) * pitch / 2
            place = fitted.lines.enumerated().map { index, text in
                let hang = index > 0 && text.hasPrefix("（") ? fitted.size * Self.bracketHang : 0
                return Line(text: text, face: .sansSemibold, size: fitted.size, x: placeX - hang,
                            baseline: top + (CGFloat(index) + 0.8) * pitch, width: min(room, measure(text, .sansSemibold, fitted.size)),
                            truncated: text != lines[index], hang: hang)
            }
        }

        // 区切り線と撮影情報
        let infoY = bandTop + content - Self.infoFromBottom
        infoCenterY = infoY
        let infoRight = map.map { $0.minX - Self.mapGapToRule } ?? Self.right
        separator = items.isEmpty ? nil : CGPoint(x: infoRight, y: (avatar.maxY + infoY - Self.infoDividerHalf) / 2)
        (info, infoDividerXs) = Self.infoRow(items, centerY: infoY, right: infoRight, measure: measure)
    }

    /// 撮影情報の1行。1つの大きさで全部が入るまで縮め、下限でも入らなければ記号1つと1本の字にする
    private static func infoRow(_ items: [(String, String)], centerY: CGFloat, right: CGFloat,
                                measure: Line.Measure) -> ([Info], [CGFloat]) {
        guard !items.isEmpty else { return ([], []) }
        let room = right - left
        func total(_ size: CGFloat) -> CGFloat {
            items.reduce(0) { $0 + size * infoSymbolScale + infoSymbolGap + measure($1.1, .sansSemibold, size) }
        }
        let gaps = CGFloat(items.count - 1)
        var size = infoSize
        while size > infoMinimumSize, total(size) + gaps * infoPreferredGap > room { size -= 0.5 }
        guard total(size) + gaps * infoGap.lowerBound <= room else {
            let line = Line.fit(items.map(\.1).joined(separator: "\u{3000}"), .sansSemibold, size: 18, minimum: 15,
                                x: left + 36, baseline: 0, maxWidth: room - 36, measure: measure)
            let placed = Line(text: line.text, face: line.face, size: line.size, x: line.x,
                              baseline: centerY + line.size * infoBaseline, width: line.width, truncated: line.truncated)
            return ([Info(symbol: "camera", symbolRect: CGRect(x: left, y: centerY - 14, width: 28, height: 28), line: placed)], [])
        }
        let gap = gaps > 0 ? min(infoGap.upperBound, (room - total(size)) / gaps) : 0
        let side = size * infoSymbolScale
        var x = left
        var row: [Info] = [], dividers: [CGFloat] = []
        for (index, item) in items.enumerated() {
            if index > 0 { dividers.append(x - gap / 2) }
            let line = Line(text: item.1, face: .sansSemibold, size: size, x: x + side + infoSymbolGap,
                            baseline: centerY + size * infoBaseline, width: measure(item.1, .sansSemibold, size))
            row.append(Info(symbol: item.0, symbolRect: CGRect(x: x, y: centerY - side / 2, width: side, height: side), line: line))
            x = line.maxX + gap
        }
        return (row, dividers)
    }

    /// 置いた字の全部
    var lines: [Line] {
        [wordmark, tagline, address, initial, name] + [username].compactMap { $0 } + place + info.map(\.line)
    }
}
