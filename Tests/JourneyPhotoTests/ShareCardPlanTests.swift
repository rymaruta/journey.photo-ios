import XCTest
import CoreLocation
@testable import JourneyPhoto

/// 共有カードの写真の枠と字の置き場（2026-12-29 owner 承認の寸法）。描く処理を通さず Linux で、
/// 比率 × 写真の形 × 字の中身のすべての組で「はみ出さない・重ならない・写真の枠が決めた数」を見る。
/// 字の幅は大まかに測る（和文は字の大きさの 1 倍、英数字は 0.55〜0.62 倍）。本物の書体での点検は Mac の `ShareCardAuditTests`、
/// 雑誌の分は `MagazineCardPlanTests`
final class ShareCardPlanTests: XCTestCase {
    typealias R = SignatureShareCardRenderer
    typealias Line = ShareCardLine
    typealias L = ShareCardMap.Layout

    static let ratios: [(String, R.Ratio)] = [("4:5", .portrait), ("9:16", .story), ("1:1", .square)]
    /// 写真の幅 ÷ 高さ
    static let shapes: [(String, CGFloat)] = [("4:3", 4.0 / 3), ("3:2", 1.5), ("3:4", 0.75), ("1:1", 1), ("4:5", 0.8),
                                              ("16:9", 16.0 / 9), ("9:16", 9.0 / 16), ("4:1", 4), ("1:3", 1.0 / 3)]

    /// 大まかな字の幅
    static func measure(_ text: String, _ face: Line.Face, _ size: CGFloat) -> CGFloat {
        let latin: CGFloat
        switch face {
        case .sansSemibold, .digitsSemibold, .serifBold, .mincho: latin = 0.62
        default: latin = 0.55
        }
        return text.reduce(CGFloat(0)) { width, character in
            let wide = character.unicodeScalars.contains { $0.value > 0x2100 } || character == "\u{2003}"
            return width + (wide ? 1 : character == " " ? 0.28 : latin)
        } * size
    }

    // MARK: - 中身

    static let day = TripBook.utcCalendar.date(from: DateComponents(year: 2026, month: 9, day: 23))!

    static func credit(name: String = "なまえ", username: String? = "namae", location: String? = "宮城県（蔵王町）",
                       camera: String? = "SONY ILCE-7M4", lens: String? = "FE 24-105mm F4 G OSS",
                       exposure: String? = "1/250s", aperture: String? = "f/8", iso: Int? = 100, verified: Bool = true,
                       pro: ProMarkStyle? = .iris, early: Bool = false, day: Date? = ShareCardPlanTests.day,
                       title: String? = "御釜", volume: Int? = 12) -> R.Credit {
        R.Credit(name: name, username: username, location: location, coords: nil, camera: camera, lens: lens,
                 exposure: exposure, aperture: aperture, iso: iso, verified: verified, proStyle: pro, early: early,
                 badge: nil, takenDay: day, title: title, volume: volume)
    }

    static let contents: [(String, R.Credit)] = [
        ("ふつう", credit()),
        ("英語", credit(name: "Emily Carter", username: "emily.travels",
                      location: "Saint-Germain-en-Laye, Île-de-France, France", title: "An evening walk through the old town")),
        ("長い", credit(name: "写真と旅とコーヒーを愛する週末フォトグラファー山田太郎", username: "weekend_photographer_yamada_taro",
                      location: "和歌山県（東牟婁郡那智勝浦町）", camera: "Hasselblad X2D II 100C Earth Explorer",
                      lens: "XCD 2,8-4/35-100E Zoom Lens Ultra Wide", exposure: "1/4000s", aperture: "f/2.8", iso: 12800,
                      pro: .plate, early: true,
                      title: "朝霧の向こうにゆっくりと浮かび上がる那智の大滝と青岸渡寺の三重塔、そして熊野の深い森と遠い海の光", volume: 12345)),
        ("印が3つ", credit(name: "週末の旅人", username: "weekend", early: true)),
        ("撮影情報なし", credit(camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil)),
        ("カメラだけ", credit(lens: nil, exposure: nil, aperture: nil, iso: nil)),
        ("撮影値だけ", credit(camera: nil, lens: nil)),
        ("県だけ・題なし", credit(location: "北海道", title: nil)),
        ("中身なし", credit(name: "J", username: nil, location: nil, camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
                        verified: false, pro: nil, day: nil, title: nil, volume: nil)),
    ]

    /// 地図の枠に入れる形の範囲（日本・フランス・細長いチリ）と、表に無い島・地図なし
    static let slots: [(String, ShareCardBandPlan.MapSlot)] = [
        ("日本", .shape(.init(west: 129.4, east: 145.8, south: 31.0, north: 45.5))),
        ("フランス", .shape(.init(west: -4.8, east: 9.6, south: 41.4, north: 51.1))),
        ("チリ", .shape(.init(west: -75.7, east: -66.4, south: -55.9, north: -17.5))),
        ("表に無い島", .unknown), ("地図なし", .absent)]

    /// 名前・枠
    typealias Box = (name: String, rect: CGRect)

    /// 字の見える枠。数字だけの字は和文より背が低い（字の大きさの 0.78 倍）
    static func boxes(_ lines: [Line]) -> [Box] {
        lines.map { line in
            var rect = line.box
            if line.text.allSatisfy(\.isNumber) {
                rect = CGRect(x: rect.minX, y: line.baseline - line.size * 0.78, width: rect.width, height: line.size * 0.78)
            }
            return (line.text, rect)
        }
    }
    private static func box(_ name: ShareCardNameLine) -> [Box] {
        name.marks.map { [("印", CGRect(x: $0.x, y: $0.y, width: name.marksWidth - 3, height: ShareCardNameLine.markHeight))] } ?? []
    }

    /// 枠どうしが重ならない・字が安全域と左右の余白の中
    static func check(_ boxes: [Box], left: CGFloat = 72, right: CGFloat = 1008, ratio: R.Ratio, height: CGFloat? = nil,
                       _ label: String, line: UInt = #line) {
        let safe = ShareCardSafeArea.rect(width: 1080, height: height ?? 1080 / CGFloat(ratio.rawValue), isStory: ratio == .story)
        for (index, a) in boxes.enumerated() {
            XCTAssertGreaterThanOrEqual(a.rect.minX, left - 2, "\(a.name) が左にはみ出す \(label) \(a.rect)", line: line)
            XCTAssertLessThanOrEqual(a.rect.maxX, right + 0.5, "\(a.name) が右にはみ出す \(label) \(a.rect)", line: line)
            XCTAssertGreaterThanOrEqual(a.rect.minY, safe.minY - 1, "\(a.name) が上にはみ出す \(label) \(a.rect)", line: line)
            XCTAssertLessThanOrEqual(a.rect.maxY, safe.maxY + 1, "\(a.name) が下にはみ出す \(label) \(a.rect)", line: line)
            for b in boxes[(index + 1)...] {
                let overlap = a.rect.insetBy(dx: 0.5, dy: 0.5).intersection(b.rect.insetBy(dx: 0.5, dy: 0.5))
                XCTAssertTrue(overlap.isNull || overlap.width <= 0 || overlap.height <= 0,
                              "\(a.name) と \(b.name) が重なる \(label) \(a.rect) \(b.rect)", line: line)
            }
        }
    }

    // MARK: - はみ出さない・重ならない

    func testBandNeverOverlapsOrOverflows() {
        for (ratioName, ratio) in Self.ratios {
            for (contentName, credit) in Self.contents {
                for (index, slot) in Self.slots.enumerated() {
                    // 写真の形は段の中身に効かないので、組み合わせごとに順に替える（写真の枠の全部の組は `testBandKeepsTheWholePhoto`）
                    let (shapeName, aspect) = Self.shapes[(index + contentName.count) % Self.shapes.count]
                    let plan = ShareCardBandPlan(credit: credit, ratio: ratio, photoAspect: aspect, map: slot.1, measure: Self.measure)
                    let height = plan.layout.height
                    let label = "帯 \(ratioName) \(shapeName) \(contentName) \(slot.0)"
                    var inner = Self.boxes(plan.name + [plan.username].compactMap { $0 } + plan.place + plan.info.map(\.line))
                        + plan.info.map { ($0.symbol, $0.symbolRect) } + [("アイコン", plan.avatar)]
                    if let marks = plan.marks {
                        inner.append(("印", CGRect(x: marks.x, y: marks.y, width: plan.marksWidth - 3, height: 27)))
                    }
                    if let pin = plan.pin { inner.append(("ピン", pin)) }
                    if let map = plan.map { inner.append(("地図", map)) }
                    Self.check(inner, left: 96, right: 984, ratio: ratio, height: height, label)
                    for item in inner { XCTAssertTrue(plan.layout.bandRect.contains(item.rect), "\(item.name) が段の外 \(label)") }
                    Self.check([("ロゴ", plan.markRect)] + Self.boxes([plan.wordmark, plan.address]), ratio: ratio, height: height, label)
                    // 一文は字の見える端が写真の端にそろう分だけ右へ出す
                    XCTAssertEqual(plan.tagline.maxX, 1020, accuracy: 0.001, label)
                    XCTAssertGreaterThan(plan.tagline.x, 540, label)
                    XCTAssertLessThan(plan.tagline.box.maxY, plan.address.box.maxY, label)
                    // 頭の1字は輪の中
                    XCTAssertTrue(plan.avatar.contains(plan.initial.box), label)
                    // 縦の線は名前の列とピンの間、撮影情報の線は字と記号の間
                    if let x = plan.rowDividerX, let pin = plan.pin {
                        XCTAssertGreaterThan(x, max(plan.name.map(\.maxX).max() ?? 0, plan.username?.maxX ?? 0), label)
                        XCTAssertLessThan(x, pin.minX, label)
                    }
                    // 撮影情報の間の線も安全域の中（1px でも出ると、ストーリーの返信欄の帯に入る）
                    if !plan.infoDividerXs.isEmpty {
                        let safe = ShareCardSafeArea.rect(width: 1080, height: height, isStory: ratio == .story)
                        XCTAssertLessThanOrEqual(plan.infoCenterY + ShareCardBandPlan.infoDividerHalf, safe.maxY, "撮影情報の線 \(label)")
                    }
                    for (index, x) in plan.infoDividerXs.enumerated() {
                        XCTAssertGreaterThan(x, plan.info[index].line.maxX + 10, label)
                        XCTAssertLessThan(x, plan.info[index + 1].symbolRect.minX - 10, label)
                    }
                    if let end = plan.separator {
                        XCTAssertGreaterThan(end.y, plan.avatar.maxY + 10, label)
                        XCTAssertLessThan(end.y, plan.infoCenterY - 20, label)
                        if let map = plan.map { XCTAssertEqual(end.x, map.minX - 28, accuracy: 0.001, label) }
                    }
                    // 1行の撮影情報は 17 より小さくしない（1本にまとめた字だけ 15 まで）
                    XCTAssertTrue(plan.info.allSatisfy { $0.line.size >= (plan.info.count > 1 ? 17 : 15) }, label)
                }
            }
        }
    }

    func testPrintNeverOverlapsOrOverflows() {
        for (ratioName, ratio) in Self.ratios {
            for (contentName, credit) in Self.contents {
                let layout = ShareCardMap.PrintLayout(ratio: ratio)
                let plan = layout.plan(credit, measure: Self.measure)
                let boxes = Self.boxes(plan.lines) + Self.box(plan.name) + [("ロゴ", plan.wordmark.mark)]
                Self.check(boxes, ratio: ratio, "プリント \(ratioName) \(contentName)")
                for item in boxes { XCTAssertGreaterThan(item.rect.minY, layout.photoRect.maxY, "\(item.name) が写真に掛かる") }
            }
        }
    }

    func testFilmNeverOverlapsOrOverflows() {
        for (ratioName, ratio) in Self.ratios {
            for (contentName, credit) in Self.contents {
                let layout = ShareCardMap.FilmLayout(ratio: ratio)
                let plan = layout.plan(credit, measure: Self.measure)
                let boxes = Self.boxes(plan.lines) + Self.box(plan.name) + [("ロゴ", plan.wordmark.mark)]
                Self.check(boxes, ratio: ratio, "フィルム \(ratioName) \(contentName)")
                for item in boxes { XCTAssertGreaterThan(item.rect.minY, layout.stripRect.maxY, "\(item.name) がフィルムに掛かる") }
            }
        }
    }

    func testPhotoColorNeverOverlapsOrOverflows() {
        for (ratioName, ratio) in Self.ratios {
            for (shapeName, aspect) in Self.shapes {
                for (contentName, credit) in Self.contents {
                    let placed = PhotoColorCard.place(aspect: aspect, in: .post(ratio))
                    let plan = PhotoColorCard.plan(PhotoColorCard.texts(for: credit), in: placed.text, measure: Self.measure)
                    let boxes = Self.boxes(plan.lines) + [("ロゴ", plan.wordmark.mark)]
                    let label = "写真の色 \(ratioName) \(shapeName) \(contentName)"
                    Self.check(boxes, left: placed.text.minX, right: placed.text.maxX, ratio: ratio, label)
                    for item in boxes { XCTAssertGreaterThan(item.rect.minY, placed.photo.maxY, "\(item.name) が写真に掛かる \(label)") }
                    XCTAssertTrue(plan.lines.allSatisfy { !$0.truncated }, "字が切れた \(label)")
                }
            }
        }
    }

    // MARK: - 写真の枠（決めた表）

    typealias Row = (R.Ratio, [[Int]])

    /// 比 × 写真の形（4:3・3:2・3:4）ごとの写真の枠（x, y, 幅, 高さ・丸めた数）
    static func checkFrames(_ name: String, _ rows: [Row], _ frame: (R.Ratio, CGFloat) -> CGRect) {
        for (ratio, expected) in rows {
            for (index, aspect) in [CGFloat(4.0 / 3), 1.5, 0.75].enumerated() {
                let r = frame(ratio, aspect)
                for (value, want) in zip([r.minX, r.minY, r.width, r.height], expected[index]) {
                    XCTAssertEqual(value, CGFloat(want), accuracy: 1, "\(name) \(ratio) \(aspect) \(r)")
                }
            }
        }
    }

    func testPhotoFramesMatchTheTable() {
        func same(_ frame: [Int]) -> [[Int]] { [frame, frame, frame] }
        Self.checkFrames("帯", [(.portrait, [[72, 152, 936, 702], [72, 152, 936, 624], [196, 152, 687, 916]]),
                       (.story, [[72, 544, 936, 702], [72, 583, 936, 624], [198, 440, 683, 910]]),
                       (.square, [[72, 152, 936, 646], [72, 163, 936, 624], [297, 152, 485, 646]])]) {
            L(ratio: $0, photoAspect: $1).photoRect
        }
        Self.checkFrames("プリント", [(.portrait, same([72, 72, 936, 968])), (.story, same([72, 72, 936, 1226])), (.square, same([72, 72, 936, 698]))]) {
            ratio, _ in ShareCardMap.PrintLayout(ratio: ratio).photoRect
        }
        Self.checkFrames("写真の色", [(.portrait, [[108, 266, 864, 648], [108, 302, 864, 576], [164, 88, 753, 1004]]),
                         (.story, [[108, 551, 864, 648], [108, 587, 864, 576], [108, 192, 864, 1152]]),
                         (.square, [[108, 131, 864, 648], [108, 167, 864, 576], [265, 88, 551, 734]])]) {
            PhotoColorCard.place(aspect: $1, in: .post($0)).photo
        }
        Self.checkFrames("フィルム", [(.portrait, [[17, 128, 1046, 841], [17, 128, 1046, 841], [40, 128, 1000, 841]]),
                        (.story, [[17, 357, 1046, 870], [17, 357, 1046, 870], [40, 357, 1000, 870]]),
                        (.square, same([40, 128, 1000, 571]))]) {
            ShareCardMap.FilmLayout(ratio: $0).photoRect(aspect: $1)
        }
    }

    // MARK: - 決めた寸法

    private static func band(_ credit: R.Credit, ratio: R.Ratio = .portrait, aspect: CGFloat = 0.75,
                             map: ShareCardBandPlan.MapSlot = .absent) -> ShareCardBandPlan {
        ShareCardBandPlan(credit: credit, ratio: ratio, photoAspect: aspect, map: map, measure: measure)
    }

    /// 2026-12-31 owner「横も縦も対応」: どの写真も切らない（正方形に近い写真だけ 8% まで）。写真の形 × 3つの比 × 撮影情報の有無
    func testBandKeepsTheWholePhoto() {
        for (ratioName, ratio) in Self.ratios {
            for (shapeName, aspect) in Self.shapes + [("2:3", 2.0 / 3), ("ほぼ正方形", 0.96), ("2:1", 2)] {
                for hasInfo in [true, false] {
                    let layout = L(ratio: ratio, hasShotInfo: hasInfo, photoAspect: aspect), photo = layout.photoRect
                    let label = "\(ratioName) \(shapeName) 情報\(hasInfo) \(photo)"
                    let shown = photo.width / photo.height
                    XCTAssertLessThanOrEqual(1 - min(aspect / shown, shown / aspect), 0.0801, "写真が切れる \(label)")
                    XCTAssertTrue(layout.photoArea.contains(photo), label)
                    // 縦か横のどちらかは面いっぱい（1:1 と 9:16 の横長も、写真に合わせて段が上がる）
                    XCTAssertTrue(photo.width == 936 || photo.height == layout.photoArea.height, label)
                    XCTAssertEqual(photo.midX, 540, accuracy: 0.5, label)
                    if ratio == .portrait {
                        // フィードで端を切られない比（4:5 〜 1.91:1）
                        XCTAssertGreaterThanOrEqual(1080 / layout.height, 0.8, label)
                        XCTAssertLessThanOrEqual(1080 / layout.height, 1.91, label)
                    }
                    // 横長は、写真の真下に段が付く
                    if (1.4...2).contains(aspect) { XCTAssertEqual(photo.maxY, layout.bandRect.minY, accuracy: 1, label) }
                }
            }
        }
        // 投稿の画像の高さ: 縦長は 4:5 のまま、横長は写真に合わせて低い
        XCTAssertEqual([0.75, 1, 4.0 / 3, 1.5, 16.0 / 9].map { L(ratio: .portrait, photoAspect: $0).height }, [1350, 1350, 1136, 1058, 961])
        XCTAssertEqual(L(ratio: .portrait, photoAspect: .nan).height, L(ratio: .portrait, photoAspect: 1).height)
    }

    /// 撮影情報の字は、写真の形や比で変わらない（ふつうの機材なら、地図があっても 19 以上）
    func testBandInfoKeepsOneSize() {
        for slot in Self.slots {
            let sizes = Self.ratios.flatMap { ratio in
                Self.shapes.map { Self.band(Self.credit(lens: "FE 24-105mm F4 G"), ratio: ratio.1, aspect: $0.1, map: slot.1).info[0].line.size }
            }
            XCTAssertEqual(Set(sizes).count, 1, slot.0)
            XCTAssertGreaterThanOrEqual(sizes[0], 19, slot.0)
        }
    }

    /// 長い名前は「…」で切らず、撮影地を 24 まで縮めて場所を空け、2行か3行に折る
    func testBandFoldsLongNames() {
        let names = ["写真と旅とコーヒーを愛する週末フォトグラファー", "Alexandra Montgomery-Whitfield", "Wolfeschlegelsteinhausenbergerdorff",
                     "Alexandra Montgomery-Whitfield Photography"]
        for name in names {
            for location in ["宮城県（蔵王町）", "和歌山県（東牟婁郡那智勝浦町）"] {
                // 印が3つ（名前の下に印の行が付く形）は、名前が1行に入らない和文で見る
                for (early, pro) in [(false, ProMarkStyle.iris), (true, .iris), (false, .plate)] where !early || name == names[0] {
                    let plan = Self.band(Self.credit(name: name, location: location, pro: pro, early: early), map: Self.slots[0].1)
                    let label = "\(name) \(location) 印\(plan.marksWidth) \(plan.name.map(\.text))"
                    XCTAssertTrue(plan.name.allSatisfy { !$0.truncated && $0.size >= 16 }, label)
                    XCTAssertTrue((2...3).contains(plan.name.count), label)
                    // 字を落とさない（折り目の空白だけ消える）
                    XCTAssertEqual(plan.name.map(\.text).joined().filter { $0 != " " }, name.filter { $0 != " " }, label)
                    XCTAssertTrue(plan.place.allSatisfy { !$0.truncated && $0.size >= 23 }, "\(label) \(plan.place.map(\.size))")
                    // 名前と@名はアイコンの高さの中
                    let block = (plan.name + [plan.username].compactMap { $0 }).map(\.box)
                    XCTAssertGreaterThanOrEqual(block.map(\.minY).min() ?? 0, plan.avatar.minY - 1, label)
                    XCTAssertLessThanOrEqual(block.map(\.maxY).max() ?? 9999, plan.avatar.maxY + 1, label)
                }
            }
        }
        // 折るのは語の切れ目
        XCTAssertEqual(Self.band(Self.credit(name: names[0]), map: Self.slots[0].1).name.map(\.text),
                       ["写真と旅とコーヒーを愛する", "週末フォトグラファー"])
        XCTAssertEqual(Self.band(Self.credit(name: names[1]), map: Self.slots[0].1).name.first?.text, "Alexandra")
        // ふつうの名前は1行のまま、撮影地も 30 のまま
        let usual = Self.band(Self.credit(), map: Self.slots[0].1)
        XCTAssertEqual(usual.name.map(\.text), ["なまえ"])
        XCTAssertEqual(usual.name.first?.size, 26)
    }

    func testBandNumbers() {
        let plan = Self.band(Self.credit(), map: Self.slots[0].1)
        let top: CGFloat = 1068
        XCTAssertEqual(plan.layout.bandRect, CGRect(x: 72, y: top, width: 936, height: 210))
        XCTAssertEqual(plan.address.size, 22)
        XCTAssertEqual(plan.address.maxX, 1008, accuracy: 0.001)
        // 段の内側の余白 24・アイコンの中心は上端+62
        XCTAssertEqual(plan.avatar, CGRect(x: 96, y: top + 24, width: 76, height: 76))
        XCTAssertEqual(plan.initial.box.midX, plan.avatar.midX, accuracy: 0.001)
        XCTAssertEqual(plan.name.first?.x, 192)
        // 名前の列 165 → 縦の線は 12 右、ピンは線の 20 右、撮影地は線の 67 右
        XCTAssertEqual(plan.rowDividerX, 369)
        XCTAssertEqual(plan.pin?.minX, 389)
        XCTAssertEqual(plan.place.first?.x, 436)
        XCTAssertEqual(plan.place.map(\.size), [30, 30])
        XCTAssertEqual(plan.place.map(\.text), ["宮城県", "（蔵王町）"])
        // 「（」は 0.42 倍だけ左へ。行の送りは 1.25 倍
        XCTAssertEqual(plan.place[1].x, 436 - 30 * 0.42, accuracy: 0.001)
        XCTAssertEqual(plan.place[1].baseline - plan.place[0].baseline, 37.5, accuracy: 0.001)
        // 地図は段の +24 から高さ 162、右端 984、幅は形の幅（200 まで）
        XCTAssertEqual(plan.map?.minY, top + 24)
        XCTAssertEqual(plan.map?.height, 162)
        XCTAssertEqual(plan.map?.maxX ?? 0, 984, accuracy: 0.001)
        XCTAssertLessThanOrEqual(plan.map?.width ?? 999, 200)
        XCTAssertGreaterThan(plan.map?.width ?? 0, 120)
        // 撮影情報は1行・中心は段の下端の 39 上
        XCTAssertEqual(plan.infoCenterY, top + 210 - 39)
        XCTAssertEqual(plan.info.map(\.symbol), ["camera", "camera.aperture", "timer"])
        XCTAssertEqual(Set(plan.info.map(\.line.size)).count, 1)
        XCTAssertEqual(plan.info[0].symbolRect.minX, 96)
        XCTAssertEqual(plan.info[0].line.x, plan.info[0].symbolRect.maxX + 8, accuracy: 0.001)
        XCTAssertEqual(plan.infoDividerXs.count, 2)
        // 細長い国は枠も細く、その分だけ撮影情報の行が伸びる
        let chile = Self.band(Self.credit(), map: Self.slots[2].1)
        XCTAssertLessThan(chile.map?.width ?? 999, 120)
        XCTAssertGreaterThan(chile.separator?.x ?? 0, plan.separator?.x ?? 999)

        // 撮影情報が無ければ段は 124、アイコンは段の真ん中、線も撮影情報も無い。地図の点も小さくなる
        let none = Self.band(Self.contents[4].1, map: Self.slots[0].1)
        XCTAssertEqual(none.layout.bandRect.height, 124)
        XCTAssertEqual(none.layout.photoRect.height, 1002)
        XCTAssertEqual(none.avatar.midY, none.layout.bandRect.midY)
        XCTAssertNil(none.separator)
        XCTAssertTrue(none.info.isEmpty && none.infoDividerXs.isEmpty)
        XCTAssertEqual(none.map?.height, 96)
        XCTAssertEqual(ShareCardBandPlan.mapDot(height: 162).glow, 12)
        XCTAssertEqual(ShareCardBandPlan.mapDot(height: 81).glow, 6)
        // 撮影地が無ければ縦の線も描かない
        let nowhere = Self.band(Self.credit(location: nil))
        XCTAssertNil(nowhere.rowDividerX)
        XCTAssertNil(nowhere.pin)
        // 1つだけなら縦の線は無い。入りきらない長さなら記号1つと1本の字
        XCTAssertTrue(Self.band(Self.contents[5].1).infoDividerXs.isEmpty)
        let long = Self.band(Self.contents[2].1, map: Self.slots[0].1)
        XCTAssertEqual(long.info.map(\.symbol), ["camera"])
        XCTAssertTrue(long.info[0].line.truncated && long.info[0].line.text.hasSuffix("…"))
    }

    /// 型の小さな見本は、カードの縦横の比のまま縮める（横長の写真の帯がつぶれない・切れない）
    func testStyleThumbnailKeepsTheCardShape() {
        XCTAssertEqual(ShareCardStyleTile.thumbnailSize(of: CGSize(width: 1080, height: 1350)), CGSize(width: 144, height: 180))
        XCTAssertEqual(ShareCardStyleTile.thumbnailSize(of: CGSize(width: 1080, height: 1058)), CGSize(width: 144, height: 141))
    }

    func testPrintNumbers() {
        let plan = ShareCardMap.PrintLayout(ratio: .portrait).plan(Self.credit(), measure: Self.measure)
        let b: CGFloat = 1278
        XCTAssertEqual([plan.place, plan.sub, plan.info].map { $0?.baseline }, [b - 149, b - 103, b - 7])
        XCTAssertEqual([plan.place, plan.sub, plan.info].map { $0?.size }, [60, 26, 20])
        XCTAssertEqual(plan.name.name.baseline, b - 50)
        XCTAssertEqual(plan.name.name.size, 24)
        XCTAssertEqual(plan.wordmark.line.baseline, b - 50)
        XCTAssertEqual(plan.wordmark.line.size, 26)
        XCTAssertEqual(plan.wordmark.line.maxX, 1008, accuracy: 0.001)
        XCTAssertEqual(plan.address.baseline, b - 7)
        // 撮影情報が無ければ、撮影者を住所の行に下ろす
        let none = ShareCardMap.PrintLayout(ratio: .portrait).plan(Self.contents[4].1, measure: Self.measure)
        XCTAssertEqual(none.name.name.baseline, b - 7)
        XCTAssertNil(none.info)
    }

    func testFilmNumbers() {
        let layout = ShareCardMap.FilmLayout(ratio: .portrait)
        let b: CGFloat = 1278
        let plan = layout.plan(Self.credit(), measure: Self.measure)
        XCTAssertEqual([plan.place, plan.hero, plan.gear].map { $0?.baseline }, [b - 178, b - 105, b - 56])
        XCTAssertEqual([plan.place, plan.hero, plan.gear].map { $0?.size }, [34, 52, 22])
        XCTAssertEqual(plan.place?.kern, 0.02)
        XCTAssertEqual(plan.name.name.baseline, b - 7)
        XCTAssertEqual(plan.address.baseline, b - 7)
        XCTAssertEqual(plan.wordmark.line.baseline, b - 178)
        // 撮影値が無い: 撮影地 50 を下の行に下ろし、ロゴもそろえる（機材があればその上の行）
        let gearOnly = layout.plan(Self.contents[5].1, measure: Self.measure)
        XCTAssertEqual(gearOnly.place?.baseline, b - 105)
        XCTAssertEqual(gearOnly.place?.size, 50)
        XCTAssertEqual(gearOnly.wordmark.line.baseline, b - 105)
        let bare = layout.plan(Self.contents[4].1, measure: Self.measure)
        XCTAssertEqual(bare.place?.baseline, b - 56)
        XCTAssertEqual(bare.wordmark.line.baseline, b - 56)
        // 写真を広げるのは、上下の切れ方が増えない所まで（1046 は外の穴の端）
        XCTAssertEqual(layout.photoRect(aspect: 1.2).width, 841 * 1.2, accuracy: 0.001)
        XCTAssertEqual(layout.holeRects.map(\.minX).min(), 17)
        XCTAssertEqual(layout.photoRect(aspect: 1.5).minX, 17)
    }

    func testPhotoColorNumbers() {
        let placed = PhotoColorCard.place(aspect: 1.5, in: .post(.portrait))
        let plan = PhotoColorCard.plan(PhotoColorCard.texts(for: Self.credit()), in: placed.text, measure: Self.measure)
        let top = placed.photo.maxY + 56
        XCTAssertEqual(plan.place?.text, "蔵王町")
        XCTAssertEqual(plan.place?.baseline, top + 51)
        XCTAssertEqual(plan.place?.size, 56)
        XCTAssertEqual(plan.region?.baseline, top + 114)
        XCTAssertEqual(plan.date?.baseline, top + 114)
        XCTAssertEqual(plan.date?.kern, 0)
        XCTAssertEqual(plan.date?.maxX ?? 0, placed.photo.maxX, accuracy: 0.001)
        XCTAssertEqual(plan.wordmark.line.baseline, top + 51)
        XCTAssertEqual(plan.wordmark.line.size, 26)
        XCTAssertEqual(plan.wordmark.line.maxX, placed.photo.maxX, accuracy: 0.001)
        // 写真の上の余白と、下の行の字の下の余白が同じ
        XCTAssertEqual(placed.photo.minY, 1350 - (top + 114), accuracy: 0.001)
        // ロゴの 32 手前に入らない長い地名は、一つ上の単位を大きく出す
        let long = PhotoColorCard.plan(.init(place: "Llanfairpwllgwyngyllgogerychwyrndrobwll", region: "United Kingdom", date: nil),
                                       in: placed.text, measure: Self.measure)
        XCTAssertEqual(long.place?.text, "United Kingdom")
        XCTAssertNil(long.region)
        XCTAssertLessThanOrEqual(long.place?.maxX ?? 9999, long.wordmark.minX - 32)
    }

    // MARK: - 字1本

    func testFitShrinksThenTruncates() {
        let short = Line.fit("宮城県", .serifBold, size: 60, minimum: 36, x: 0, baseline: 0, maxWidth: 936, measure: Self.measure)
        XCTAssertEqual(short.size, 60)
        XCTAssertEqual(short.width, 180)
        let shrunk = Line.fit(String(repeating: "あ", count: 20), .serifBold, size: 60, minimum: 36, x: 0, baseline: 0,
                              maxWidth: 936, measure: Self.measure)
        XCTAssertEqual(shrunk.size, 46)
        XCTAssertFalse(shrunk.truncated)
        let cut = Line.fit(String(repeating: "あ", count: 60), .serifBold, size: 60, minimum: 36, x: 0, baseline: 0,
                           maxWidth: 936, measure: Self.measure)
        XCTAssertEqual(cut.size, 36)
        XCTAssertTrue(cut.truncated)
        XCTAssertTrue(cut.text.hasSuffix("…"))
        XCTAssertLessThanOrEqual(cut.width, 936)
        // 字間は字と字の間だけに入る
        XCTAssertEqual(Line.width("宮城県", .mincho, 50, kern: 0.1, measure: Self.measure), 150 + 10, accuracy: 0.001)
    }
}
