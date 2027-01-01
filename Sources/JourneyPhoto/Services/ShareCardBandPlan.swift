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
    static let padding: CGFloat = 24
    static var left: CGFloat { L.margin + padding }
    static var right: CGFloat { L.width - L.margin - padding }
    static let avatarSize: CGFloat = 76
    /// 撮影情報のある段で、段の上端からアイコンの中心まで
    static let rowCenter: CGFloat = 62
    /// 名前の列の左（アイコンの左から）と幅。上限は、撮影地と地図の残りがあればそこまで広げる
    static let nameOffset: CGFloat = 96
    static let nameColumn: ClosedRange<CGFloat> = 165...240
    static let nameSize: CGFloat = 26
    /// 1行に入らない長い名前を2行に折るときの大きさ。入らなければ下限の大きさで3行
    static let foldedNameSize: ClosedRange<CGFloat> = 16...22
    /// 名前の列 → 縦の線 → ピン → 撮影地
    static let dividerGap: CGFloat = 12
    static let pinGap: CGFloat = 20
    static let pinSize: CGFloat = 37
    static let placeGap: CGFloat = 67
    static let placeSize: CGFloat = 30
    static let placeMinimumSize: CGFloat = 17
    /// 長い名前に場所を譲るとき、撮影地をここまで縮める
    static let placeYieldSize: CGFloat = 24
    static let placeLineHeight: CGFloat = 1.25
    /// 2行目の「（」を左へ出す量（字の大きさに対する倍率）。2行の字の頭がそろう
    static let bracketHang: CGFloat = 0.42
    /// 地図の幅の上限と、手前に空ける幅
    static let mapMaxWidth: CGFloat = 200
    static let mapGapToPlace: CGFloat = 24
    static let mapGapToRule: CGFloat = 28
    /// 地図の輪郭の線と、そのにじみ
    static let mapLineWidth: CGFloat = 1.3
    static let mapHaloWidth: CGFloat = 2.6
    /// 地図の点と光の輪の半径。低い地図では比例して縮める（輪が県を隠さない）
    static func mapDot(height: CGFloat) -> (dot: CGFloat, glow: CGFloat) {
        let scale = min(1, height / (L.bandHeight - L.mapPadding(true) * 2))
        return (5 * scale, 12 * scale)
    }
    /// 撮影情報の行（中心は段の中身の下端から）
    static let infoFromBottom: CGFloat = 39
    static let infoSize: CGFloat = 20
    static let infoMinimumSize: CGFloat = 17
    static let infoSymbolScale: CGFloat = 1.35
    static let infoSymbolGap: CGFloat = 8
    static let infoGap: ClosedRange<CGFloat> = 22...40
    /// 縮める途中で見る間
    static let infoPreferredGap: CGFloat = 28
    /// 下の端は地図の下の端（安全域の線）まで。1px でも長いと、ストーリーの返信欄の帯に入る
    static let infoDividerHalf: CGFloat = 15
    /// 字の下の線を行の中心から下げる量（字の大きさに対する倍率）
    static let infoBaseline: CGFloat = 0.36

    let layout: L
    let markRect: CGRect
    let wordmark: Line
    let tagline: Line
    let address: Line
    let avatar: CGRect
    let initial: Line
    /// 名前（ふつうは1行。長い名前は2行か3行）
    let name: [Line]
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

    init(credit: SignatureShareCardRenderer.Credit, ratio: SignatureShareCardRenderer.Ratio, photoAspect: CGFloat,
         map slot: MapSlot, measure: Line.Measure) {
        let exif = credit.exifValues
        let items = [("camera", exif.camera), ("camera.aperture", exif.lens), ("timer", exif.exposure)].filter { !$0.1.isEmpty }
        let layout = L(ratio: ratio, hasShotInfo: !items.isEmpty, photoAspect: photoAspect)
        self.layout = layout
        let bandTop = layout.bandRect.minY, content = layout.bandRect.height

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
        let mapPadding = L.mapPadding(layout.hasShotInfo), mapHeight = content - mapPadding * 2
        let mapWidth: CGFloat?
        switch slot {
        case .absent: mapWidth = nil
        case .shape(let bounds): mapWidth = ShareCardMap.mapWidth(bounds, maxWidth: Self.mapMaxWidth, height: mapHeight)
        case .unknown: mapWidth = min(Self.mapMaxWidth, mapHeight)
        }
        map = mapWidth.map { CGRect(x: Self.right - $0, y: bandTop + mapPadding, width: $0, height: mapHeight) }

        // 撮影者
        let rowY = items.isEmpty ? bandTop + content / 2 : bandTop + Self.rowCenter
        let avatar = CGRect(x: Self.left, y: rowY - Self.avatarSize / 2, width: Self.avatarSize, height: Self.avatarSize)
        self.avatar = avatar
        let trimmed = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = trimmed.isEmpty ? "J" : String(trimmed.prefix(1))
        let initialWidth = measure(first, .serif, 34)
        initial = Line(text: first, face: .serif, size: 34, x: avatar.midX - initialWidth / 2, baseline: rowY + 12, width: initialWidth)

        let nameX = Self.left + Self.nameOffset
        let rowRight = map.map { $0.minX - Self.mapGapToPlace } ?? Self.right
        let lines = credit.placeLines
        let placeWidth = lines.map { measure($0, .sansSemibold, Self.placeSize) }.max() ?? 0
        let author = Self.author(credit, x: nameX, centerY: rowY, measure: measure) { placeSize in
            // 撮影地を `placeSize` で置いた残りまで、名前の列を広げてよい（1 は字の幅の切り上げの分）
            let place = lines.isEmpty ? 0 : Self.dividerGap + Self.placeGap + placeWidth * placeSize / Self.placeSize + 1
            return max(Self.nameColumn.upperBound, rowRight - nameX - place)
        }
        (name, marks, username) = (author.name, author.marks, author.username)
        marksWidth = credit.marksWidth
        let column = author.column

        // 撮影地（決まった2行・行の中では折らない）
        let dividerX = nameX + column + Self.dividerGap
        if lines.isEmpty {
            rowDividerX = nil
            pin = nil
            place = []
        } else {
            rowDividerX = dividerX
            pin = CGRect(x: dividerX + Self.pinGap, y: rowY - Self.pinSize / 2, width: Self.pinSize, height: Self.pinSize)
            let placeX = dividerX + Self.placeGap
            let room = rowRight - placeX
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

    /// 撮影者の名前・印・@名と、列の幅。1行に入らない名前は「…」で切らず、撮影地を少し縮めて場所を空け、2行か3行に折る。
    /// - limit: 撮影地の字の大きさごとの、列の幅の上限
    private static func author(_ credit: SignatureShareCardRenderer.Credit, x: CGFloat, centerY: CGFloat, measure: Line.Measure,
                               limit: (CGFloat) -> CGFloat) -> (name: [Line], marks: CGPoint?, username: Line?, column: CGFloat) {
        let text = credit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let handle = credit.username?.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "@")) ?? ""
        let marksWidth = credit.marksWidth
        let beside = marksWidth > 0 ? marksWidth + ShareCardNameLine.markGap : 0
        // 印が3つ以上なら、名前の下に印の行を分ける（名前を縮めすぎない）
        let stacked = credit.markCount >= 3
        func wide(_ value: String, _ size: CGFloat) -> CGFloat { measure(value, .sansSemibold, size) }
        func fold(_ count: Int, _ sizes: ClosedRange<CGFloat>, width: CGFloat, natural: Bool) -> (lines: [String], size: CGFloat)? {
            for size in stride(from: sizes.upperBound, through: sizes.lowerBound, by: -1) {
                if let lines = ShareCardText.fold(text, into: count, maxWidth: width, size: size, naturalOnly: natural,
                                                  measure: wide) { return (lines, size) }
            }
            return nil
        }

        var widest = limit(placeSize)
        let minimum = ShareCardNameLine.minimumSize(nameSize)
        if wide(text, minimum) > widest - (stacked ? 0 : beside) {
            // 語の切れ目で折った2行が 20 以上で入るまで、撮影地に譲ってもらう
            for size in stride(from: placeSize, through: placeYieldSize, by: -1) {
                widest = limit(size)
                if fold(2, 20...foldedNameSize.upperBound, width: widest - beside, natural: true) != nil { break }
            }
        }
        let handleSize: CGFloat = stacked ? 16 : 22
        let natural = max(wide(text, nameSize) + (stacked || beside == 0 ? 0 : beside + 1),
                          handle.isEmpty ? 0 : measure("@" + handle, .sans, handleSize))
        let column = min(widest, max(nameColumn.lowerBound, natural))
        func username(_ size: CGFloat, minimum: CGFloat, top: CGFloat) -> Line? {
            handle.isEmpty ? nil : .fit("@" + handle, .sans, size: size, minimum: minimum, x: x,
                                        baseline: top + size * Line.lineAscent, maxWidth: column, measure: measure)
        }

        // 1行
        let markLine: CGFloat = stacked ? 28 : 0
        let nameLine = nameSize * Line.lineHeight
        let top = centerY - (nameLine + markLine + (handle.isEmpty ? 0 : handleSize * Line.lineHeight + 4)) / 2
        let baseline = top + nameSize * Line.lineAscent
        let below = username(handleSize, minimum: 16, top: top + nameLine + markLine + 4)
        let single: (name: Line, marks: CGPoint?)
        if stacked {
            single = (.fit(text, .sansSemibold, size: nameSize, minimum: minimum, x: x, baseline: baseline, maxWidth: column,
                           measure: measure), CGPoint(x: x, y: top + nameLine))
        } else {
            let line = ShareCardNameLine(credit, x: x, baseline: baseline, maxWidth: column, size: nameSize, measure: measure)
            single = (line.name, line.marks)
        }
        let room = column - beside, smallest = foldedNameSize.lowerBound...foldedNameSize.lowerBound
        guard single.name.truncated,
              let folded = fold(2, foldedNameSize, width: room, natural: true) ?? fold(2, foldedNameSize, width: room, natural: false)
                ?? fold(3, smallest, width: room, natural: true) ?? fold(3, smallest, width: room, natural: false)
        else { return ([single.name], single.marks, below, column) }

        // 2行か3行。@名と合わせてアイコンの高さに収める
        let two = folded.lines.count == 2
        let small: (size: CGFloat, minimum: CGFloat, gap: CGFloat) = two ? (16, 14, 3) : (15, 13, 1)
        let pitch = folded.size * Line.lineHeight, block = pitch * CGFloat(folded.lines.count)
        let foldedTop = centerY - (block + (handle.isEmpty ? 0 : small.size * Line.lineHeight + small.gap)) / 2
        let name = folded.lines.enumerated().map { index, value in
            Line(text: value, face: .sansSemibold, size: folded.size, x: x,
                 baseline: foldedTop + CGFloat(index) * pitch + folded.size * Line.lineAscent, width: wide(value, folded.size))
        }
        let marks = beside == 0 ? nil : CGPoint(x: (name.map(\.maxX).max() ?? x) + ShareCardNameLine.markGap,
                                                y: foldedTop + (block - ShareCardNameLine.markHeight) / 2)
        return (name, marks, username(small.size, minimum: small.minimum, top: foldedTop + block + small.gap), column)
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
        [wordmark, tagline, address, initial] + name + [username].compactMap { $0 } + place + info.map(\.line)
    }
}
