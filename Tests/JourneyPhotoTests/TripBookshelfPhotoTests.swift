import XCTest
@testable import JourneyPhoto

/// 写真集の背の絵（2026-12-08 owner 承認・案の頁「旅の本棚の写真集」）: 月の色の無地、影の帯、主役の寄せ先、背の細い絵と控え、壁と棚板、つや。
/// 2026-12-08 に `TripBookshelfTests` から分けた
final class TripBookshelfPhotoTests: XCTestCase, TripShelfFixture {

    /// 背の地は撮った月の伝統色（2026-11-24 owner「Bにして」）。12か月の色が決まっていて、範囲の外の月は回す
    func testMonthColorIsTheTraditionalColor() {
        XCTAssertEqual(TripBookshelf.monthColors, [0x261E47, 0x6D2E5B, 0x8E354A, 0x71605E, 0x187438, 0x20706E,
                                              0x0D5661, 0x005CAF, 0x736327, 0x9C4F31, 0xD0104C, 0x77428D])
        XCTAssertEqual(Set(TripBookshelf.monthColors).count, 12, "同じ色の月がある")
        for month in 1...12 {
            XCTAssertEqual(TripBookshelf.monthColor(month: month), TripBookshelf.monthColors[month - 1])
        }
        XCTAssertEqual(TripBookshelf.monthColor(month: 13), TripBookshelf.monthColor(month: 1))
        XCTAssertEqual(TripBookshelf.monthColor(month: 0), TripBookshelf.monthColor(month: 12))
    }

    /// 隣り合う月（12月と1月も）と、赤茶に寄りやすい 9〜11月のどの組も、並べて見分けられるだけ離れている
    func testNeighbouringMonthColorsAreDistinct() {
        let monthColors = TripBookshelf.monthColors
        let minimum = 0.075
        for i in 0..<12 {
            let j = (i + 1) % 12
            let d = Self.oklabDistance(monthColors[i], monthColors[j])
            XCTAssertGreaterThanOrEqual(d, minimum, "\(i + 1)月と\(j + 1)月の背の色が近すぎる（\(d)）")
        }
        for (a, b) in [(9, 10), (10, 11), (9, 11)] {
            let d = Self.oklabDistance(monthColors[a - 1], monthColors[b - 1])
            XCTAssertGreaterThanOrEqual(d, minimum, "\(a)月と\(b)月の背の色が近すぎる（\(d)）")
        }
    }

    /// 🔴 写真の無い旅は撮った月の色の無地。いちばん明るい所（左上の淡い光）でも、字の下の影の帯を重ねて白い県名が読める
    func testPlainSpineIsTheMonthColorAndReadable() throws {
        // 写真の無い旅の色は撮った月の色（写真の色には左右されない）
        let book = TripBookshelf.book(try trip("n", year: 2026, month: 2, photos: 0))
        XCTAssertEqual(book.monthColor, 0x6D2E5B)
        XCTAssertEqual(TripBookshelf.plainColor(book.monthColor), TripBookshelf.plainColor(TripBookshelf.monthColor(month: 2)))
        XCTAssertEqual(TripBookshelf.plainScrim, 0.15, accuracy: 0.0001, "無地の影の帯が明るさ 0 の濃さでない")
        for (index, monthColor) in TripBookshelf.monthColors.enumerated() {
            let shine = TripBookshelf.plainShine, scrim = TripBookshelf.plainScrim
            let lightest = Self.rgb(TripBookshelf.plainColor(monthColor))
                .map { $0 * (1 - shine) + 255 * shine }
                .map { $0 * (1 - scrim) }
            let ratio = 1.05 / (Self.luminance(lightest) + 0.05)
            XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(index + 1)月の無地の背で白い字が読みにくい（\(ratio):1）")
        }
    }

    /// 無地の色は月の色の彩度を少し落として深くしたもの。元の月の色（`monthColors`）は変えない
    func testPlainColorIsDeeperAndCalmer() {
        XCTAssertEqual(TripBookshelf.plainDesaturation, 0.15)
        XCTAssertEqual(TripBookshelf.plainDepth, 0.88)
        XCTAssertEqual(TripBookshelf.plainColor(0x9C4F31), 0x814731, "10月 柿の色")
        XCTAssertEqual(TripBookshelf.plainColor(0xD0104C), 0xA41441, "11月 韓紅の色")
        XCTAssertEqual(TripBookshelf.plainColor(0x000000), 0x000000)
        for (index, monthColor) in TripBookshelf.monthColors.enumerated() {
            let before = Self.rgb(monthColor), after = Self.rgb(TripBookshelf.plainColor(monthColor))
            XCTAssertLessThan(Self.luminance(after), Self.luminance(before), "\(index + 1)月の色が深くなっていない")
            let spread = { (c: [Double]) in (c.max() ?? 0) - (c.min() ?? 0) }
            XCTAssertLessThan(spread(after), spread(before), "\(index + 1)月の色の彩度が落ちていない")
        }
    }

    /// 無地にしても、隣り合う月と 9〜11月は並べて見分けられる
    func testPlainColorsStayDistinct() {
        let looks = TripBookshelf.monthColors.map(TripBookshelf.plainColor)
        XCTAssertEqual(Set(looks).count, 12)
        for i in 0..<12 {
            let j = (i + 1) % 12
            let d = Self.oklabDistance(looks[i], looks[j])
            XCTAssertGreaterThanOrEqual(d, 0.06, "\(i + 1)月と\(j + 1)月の色が近すぎる（\(d)）")
        }
        for (a, b) in [(9, 10), (10, 11), (9, 11)] {
            XCTAssertGreaterThanOrEqual(Self.oklabDistance(looks[a - 1], looks[b - 1]), 0.06)
        }
    }

    /// 🔴 ウォルナットの棚（2026-12-10 owner・案の頁の値）: 枠 9pt（#5A3B27 → #3E2819）、奥の板（#2E1E14 → #21150D）、
    /// 棚板は上の面 4pt・前の面 12pt。黒い画面の中で、木はどこも写真の背より暗い（いちばん明るい所が写真の背）
    func testWalnutShelf() {
        XCTAssertEqual(TripBookshelf.frameWidth, 9)
        XCTAssertEqual(TripBookshelf.frameColors, [0x5A3B27, 0x3E2819])
        XCTAssertEqual(TripBookshelf.backTop, 0x2E1E14)
        XCTAssertEqual(TripBookshelf.backBottom, 0x21150D)
        XCTAssertEqual(TripBookshelf.plankTop, 4)
        XCTAssertEqual(TripBookshelf.plankFront, 12)
        XCTAssertEqual(TripBookshelf.plankTopColors, [0x6E4A30, 0x573925])
        XCTAssertEqual(TripBookshelf.plankFrontColors, [0x5C3D28, 0x4B311F, 0x352214])
        let wood = TripBookshelf.frameColors + [TripBookshelf.backTop, TripBookshelf.backBottom]
            + TripBookshelf.plankTopColors + TripBookshelf.plankFrontColors
        for color in wood {
            XCTAssertLessThan(TripBookshelf.brightness(color), 0.35, String(format: "木 #%06X が明るすぎる（写真の背より目立つ）", color))
        }
        XCTAssertGreaterThan(TripBookshelf.brightness(TripBookshelf.backTop), TripBookshelf.brightness(TripBookshelf.backBottom))
        XCTAssertLessThan(TripBookshelf.brightness(TripBookshelf.backTop), TripBookshelf.brightness(TripBookshelf.frameColors[1]),
                          "奥の板が枠より明るい（奥が手前に見える）")
        // 画面の端から本までは前と同じ 24pt（段に並ぶ冊数を変えない）
        XCTAssertEqual(TripBookshelf.wallInset + TripBookshelf.frameWidth + TripBookshelf.rowInset, 24)
        // 板に落ちる影と接地の影は、光が左上からの向き（右へ・上へ）。暗い板の上でも本が立って見える濃さ
        XCTAssertGreaterThan(TripBookshelf.castX, 0)
        XCTAssertLessThanOrEqual(TripBookshelf.castY, 0)
        XCTAssertEqual(TripBookshelf.castOpacity, 0.45)
        XCTAssertEqual(TripBookshelf.castColor, 0x000000)
        XCTAssertEqual(TripBookshelf.footOpacity, 0.7)
        XCTAssertEqual(TripBookshelf.plankShadow, 0.7)
        // 空の棚の点線の1冊は、暗い木の上で見える白 30%
        XCTAssertEqual(TripBookshelf.emptyGhostOpacity, 0.30)
    }

    /// 🔴 木目は縦横とも絵の一辺でつながる（敷き詰めて継ぎ目が出ない）。明暗は -1〜1 で、暗い筋と明るい筋の両方がある
    func testWoodGrainTiles() {
        let tile = TripBookshelf.grainTile
        XCTAssertEqual(tile.width, 48)
        XCTAssertEqual(tile.height, 192)
        var dark = 0, light = 0
        for y in 0..<tile.height {
            for x in 0..<tile.width {
                let v = TripBookshelf.grain(x: x, y: y)
                XCTAssertTrue((-1...1).contains(v), "木目の明暗が範囲の外（\(x), \(y)）")
                if v < -0.5 { dark += 1 }
                if v > 0.3 { light += 1 }
                XCTAssertEqual(v, TripBookshelf.grain(x: x + tile.width, y: y), accuracy: 0.0001, "横の継ぎ目（\(x), \(y)）")
                XCTAssertEqual(v, TripBookshelf.grain(x: x, y: y + tile.height), accuracy: 0.0001, "縦の継ぎ目（\(x), \(y)）")
            }
        }
        XCTAssertGreaterThan(dark, 0, "暗い筋（年輪）が無い")
        XCTAssertGreaterThan(light, 0, "明るい筋が無い")
        XCTAssertLessThan(Double(dark) / Double(tile.width * tile.height), 0.4, "暗い筋が多すぎる（木が黒く潰れる）")
        // 列ごとの筋も絵の幅でつながる（右端の列の隣は左端の列）
        XCTAssertEqual(TripBookshelf.grainStripe(tile.width), TripBookshelf.grainStripe(0))
        XCTAssertEqual(TripBookshelf.grainStripe(-1), TripBookshelf.grainStripe(tile.width - 1))
        // 筋は控えめ（木が黒く潰れない・明るい筋で光らない）
        XCTAssertLessThanOrEqual(TripBookshelf.grainDark, 0.4)
        XCTAssertLessThanOrEqual(TripBookshelf.grainLight, 0.1)
    }

    /// つやは光の筋1本（白 26% まで）と左右の陰、上下の端の反射。溝は端から 4pt、本の頭は 3pt、角の丸み 2pt
    func testGlossGrooveAndHead() {
        XCTAssertEqual(TripBookshelf.glossWidth, 5)
        XCTAssertEqual(TripBookshelf.glossAt, 0.27)
        XCTAssertLessThanOrEqual(TripBookshelf.glossPeak, 0.26, "光の筋が強い（プラスチックに見える）")
        XCTAssertEqual(TripBookshelf.grooveInset, 4)
        XCTAssertEqual(TripBookshelf.headHeight, 3)
        XCTAssertEqual(TripBookshelf.cornerRadius, 2)
        XCTAssertGreaterThan(TripBookshelf.roundLeft, TripBookshelf.roundRight, "光は左から（左の陰が濃い）")
        // 溝は背の幅の中に、左右で重ならずに収まる
        XCTAssertLessThan(TripBookshelf.grooveInset * 2 + 4, TripBookshelf.spineMinWidth)
    }

    /// 背・木の棚・押した印に真鍮を置かない（真鍮は黒地の上だけ・板の決まり）。押した印は白（暗い木の上・板の「白＝選択」）
    func testNoBrassOnTheShelf() throws {
        let shelf = try source("Features/Trips/TripShelf.swift") + source("Features/Trips/ShelfWood.swift")
        for name in ["struct BookSpine: View", "struct SpineSurface: View", "struct SpineLettering: View", "struct ShelfWall: View",
                     "struct ShelfPlank: View", "struct EmptyShelfCase: View",
                     "struct SpineLiftLook: ViewModifier", "struct BookHead: View"] {
            let start = try XCTUnwrap(shelf.range(of: name), name)
            let rest = shelf[start.upperBound...]
            let body = rest.range(of: "\n}\n").map { String(rest[..<$0.lowerBound]) } ?? String(rest)
            XCTAssertFalse(body.contains("WebTheme.accent") || body.contains("C9A66B"), "\(name) に真鍮")
        }
        XCTAssertEqual(TripBookshelf.ringColor, 0xFFFFFF, "押した印の縁が白でない（暗い木の上で墨は見えない）")
    }

    /// 🔴 背の字は県名も月も白の明朝（2026-12-10 owner・案A）: 県名 15pt・字の間 0.3 字・上 20pt、月は 12pt の漢数字・字の間 0.12 字・
    /// 下 12pt、月の上の線は置かない。同梱の明朝（JIS 第1水準まで）に無い字を含む語は、語ぜんぶを端末の明朝にする。
    /// 表紙と見開きの題も明朝のまま（背から開いた一冊まで1つの書体）
    func testSpineLettersAreMincho() throws {
        XCTAssertEqual(TripBookshelf.titleFontName, JPFont.displayName)
        XCTAssertEqual(TripBookshelf.titleSize, 15)
        XCTAssertEqual(TripBookshelf.titleTracking, 0.3)
        XCTAssertEqual(TripBookshelf.titleTop, 20)
        XCTAssertEqual(TripBookshelf.monthSize, 12)
        XCTAssertEqual(TripBookshelf.monthTracking, 0.12)
        XCTAssertEqual(TripBookshelf.monthBottom, 12)
        let shelf = try source("Features/Trips/TripShelf.swift")
        let body = try declaration("struct SpineLettering: View {", in: shelf)
        XCTAssertTrue(body.contains("JPFont.fixedMincho(TripBookshelf.titleSize, for: TripBookshelf.fontProbe(title))"),
                      "県名が明朝でない（元の字の語ぜんぶで書体を決めていない）")
        XCTAssertTrue(body.contains("JPFont.fixedMincho(TripBookshelf.monthSize, for: month.joined())"), "月が明朝でない")
        XCTAssertTrue(body.contains("TripBookshelf.monthLetters(book.month)"), "月が漢数字の縦並びでない")
        XCTAssertFalse(body.contains("monthRule") || body.contains("Color.white.opacity(0.85)"), "月の上に線が残っている")
        XCTAssertFalse(body.contains("HiraginoSans"), "背にゴシックが残っている")
        let stage = try source("Features/Trips/TripBookStage.swift")
        XCTAssertTrue(stage.contains("JPFont.display(18, relativeTo: .headline)"), "表紙と見開きの題が明朝でない")
    }

    /// 🔴 書体が足りるかは、縦に置き換える前の元の字で確かめる（同梱の明朝は縦書きの字形を持たない。
    /// 縦の字形で確かめると、長い題や括弧・読点を含む題だけ端末の明朝に落ち、段の中で書体が割れる）
    func testFontProbeHasNoVerticalForms() {
        let usa = TripBookshelf.spineTitle("アメリカ合衆国")
        XCTAssertEqual(usa.last, "︙", "7字の題が切れていない（前提）")
        XCTAssertEqual(TripBookshelf.fontProbe(usa), "アメリカ合")
        let bracket = TripBookshelf.spineTitle("（京都）、旅")
        XCTAssertEqual(TripBookshelf.fontProbe(bracket), "（京都）、旅")
        // 縦の字形に置き換えた後の字を渡しても、縦の字形は除く
        let glyphs = bracket.map { TripBookshelf.spineGlyph($0).text }
        XCTAssertTrue(glyphs.contains("︵") && glyphs.contains("︑"), "縦の字形に置き換わっていない（前提）")
        let probe = TripBookshelf.fontProbe(glyphs)
        XCTAssertEqual(probe, "京都旅")
        for name in ["アメリカ合衆国", "（京都）", "北海道、旅。", "『旅』「秋」【冬】"] {
            let checked = TripBookshelf.fontProbe(TripBookshelf.spineTitle(name)) + TripBookshelf.fontProbe(TripBookshelf.spineTitle(name).map { TripBookshelf.spineGlyph($0).text })
            XCTAssertFalse(checked.unicodeScalars.contains(where: TripBookshelf.isVerticalForm), "「\(name)」で縦の字形を書体の確かめに渡している")
        }
    }

    /// 🔴 背の月は漢数字（2026-12-10 owner・案A）。十・十一・十二は「十」「十一」「十二」（「一〇」にしない）。英語は数字だけ
    func testSpineMonthIsKanji() {
        let expected = ["一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
        for (index, name) in expected.enumerated() {
            XCTAssertEqual(TripBookshelf.monthLetters(index + 1, language: "ja"), name.map(String.init), "\(index + 1)月")
            XCTAssertEqual(TripBookshelf.monthLetters(index + 1, language: "en"), ["\(index + 1)"], "英語の \(index + 1)月")
        }
        XCTAssertEqual(TripBookshelf.monthLetters(10, language: "ja"), ["十", "月"])
        XCTAssertEqual(TripBookshelf.monthLetters(11, language: "ja"), ["十", "一", "月"])
        XCTAssertEqual(TripBookshelf.monthLetters(12, language: "ja"), ["十", "二", "月"])
        XCTAssertEqual(TripBookshelf.monthLetters(13, language: "ja"), ["一", "月"], "範囲の外の月を 12 で回していない")
        XCTAssertEqual(TripBookshelf.monthLetters(0, language: "ja"), ["十", "二", "月"])
        XCTAssertEqual(TripBookshelf.kanjiNumber(20), "二十")
        XCTAssertEqual(TripBookshelf.kanjiNumber(31), "三十一")
        XCTAssertEqual(TripBookshelf.kanjiNumber(0), "〇")
    }

    /// 同梱の明朝に無い字の扱いは JPFont の1か所だけ（共有の絵の描き手ごとに写さない・2026-12-10 にまとめた）
    func testMinchoFallbackIsOnePlace() throws {
        let font = try source("Core/Design/JPFont.swift")
        XCTAssertTrue(font.contains("static func mincho(_ size: CGFloat, for text: String) -> UIFont {"))
        XCTAssertTrue(font.contains("static func fixedMincho(_ size: Double, for text: String) -> Font {"))
        XCTAssertTrue(font.contains("static func covers(_ font: UIFont, _ text: String) -> Bool {"))
        for path in ["Services/KoyomiCardRenderer.swift", "Services/PhotoColorCardRenderer.swift", "Services/MagazineCardRenderer.swift"] {
            let text = try source(path)
            XCTAssertFalse(text.contains("CTFontGetGlyphsForCharacters"), "\(path) に字の有無を見る写しがある")
            XCTAssertFalse(text.contains("static func mincho("), "\(path) に明朝の写しがある")
        }
    }

    /// 背の地は写真の色に左右されず、撮った月の色（灰の写真でも色が付く。投稿した旅も端末の旅も同じ）
    func testBookMonthColorFollowsTheMonth() throws {
        let gray = TripBookshelf.book(try trip("c", year: 2026, month: 10, color: "#8E979F"))
        XCTAssertEqual(gray.monthColor, 0x9C4F31)
        let orange = TripBookshelf.book(try trip("o", year: 2026, month: 10, color: "#FF8000"))
        XCTAssertEqual(orange.monthColor, gray.monthColor)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let device = TripBookshelf.book(LibraryTrip(id: "d", shots: [], start: start, end: start, days: [],
                                                    center: nil, timeZone: .current), name: nil)
        XCTAssertEqual(device.monthColor, TripBookshelf.monthColor(month: 3))
    }

    /// 🔴 字の下の影の帯の濃さは 0.15 ＋ 0.55 × 写真の明るさ（夜 0.19、雪 0.65）。範囲の外は丸める
    func testScrimFollowsBrightness() {
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: 0), 0.15, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: 1), 0.70, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: 0.08), 0.194, accuracy: 0.0001, "夜の写真")
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: 0.92), 0.656, accuracy: 0.0001, "雪の写真")
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: -1), 0.15, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.scrimOpacity(brightness: 3), 0.70, accuracy: 0.0001)
        XCTAssertLessThan(TripBookshelf.scrimOpacity(brightness: 0.3), TripBookshelf.scrimOpacity(brightness: 0.6), "明るいほど濃くない")
        // 写真の無い旅（測った値が無い）は明るさ 0 の濃さ
        let plain = TripBookshelf.book(try! trip("p", year: 2026, month: 2, photos: 0))
        XCTAssertEqual(TripBookshelf.scrimOpacity(plain, tone: nil), TripBookshelf.plainScrim)
    }

    /// 🔴 上の影の帯は題の下端まで濃さを保つ（4字以上の題が白っぽい写真の上で帯の外に出ない）。明るさを測る行も同じ範囲
    func testTopScrimCoversTheWholeTitle() throws {
        for (name, days) in [("金沢", 1), ("鹿児島", 1), ("アイスランド", 1), ("アイスランド", 5)] {
            var book = TripBookshelf.book(try trip("t", year: 2026, month: 1, days: days))
            book.prefecture = name
            let end = TripBookshelf.titleEndFraction(book)
            let height = TripBookshelf.spineHeight(days: days)
            XCTAssertEqual(end * height, TripBookshelf.titleEnd(characters: name.count, marks: 0), accuracy: 0.0001)
            let stops = TripBookshelf.topScrim(0.6, titleEnd: end)
            // 題の下端（いちばん下の字）でも、帯は a × 0.55 以上
            XCTAssertEqual(stops[1].location, end, accuracy: 0.0001, "「\(name)」の題の下端で帯が終わっている")
            XCTAssertGreaterThanOrEqual(stops[1].opacity, 0.6 * 0.55 - 0.0001)
            XCTAssertLessThanOrEqual(stops.last?.location ?? 0, 1)
            // 下の帯は月の塊の上端まで
            let monthTop = TripBookshelf.monthTopFraction(book)
            XCTAssertEqual(TripBookshelf.bottomScrim(0.6, monthTop: monthTop)[1].location, 1 - monthTop, accuracy: 0.0001)
        }
        // 長い題ほど帯が下まで伸びる
        var short = TripBookshelf.book(try trip("s", year: 2026, month: 1)), long = short
        short.prefecture = "金沢"
        long.prefecture = "アイスランド"
        XCTAssertLessThan(TripBookshelf.titleEndFraction(short), TripBookshelf.titleEndFraction(long))
        // 明るさも題の長さの範囲で測る: 上の 4割は暗く、その下（6字の題の所）が白っぽい写真
        let rows = (0..<32).map { $0 < 13 ? 0.1 : ($0 < 26 ? 0.95 : 0.1) }
        let tone = TripBookshelf.SpineTone(rows: rows, focusX: 0.5, edgeColor: 0)
        XCTAssertGreaterThan(TripBookshelf.scrimOpacity(long, tone: tone), TripBookshelf.scrimOpacity(short, tone: tone) + 0.1,
                             "長い題の下の白っぽい所を測っていない（帯が薄いまま）")
    }

    /// 🔴 白っぽい写真（雪）の上でも、影の帯の濃いところで白い字が読める（暗い写真は帯が薄い）
    func testWhiteTitleReadsOnLightPhotos() {
        for brightness in [0.5, 0.7, 0.92, 1.0] {
            // 題の下端の濃さ（a × 0.55）でも読める
            let a = TripBookshelf.scrimOpacity(brightness: brightness) * 0.55
            let under = Array(repeating: 255 * brightness * (1 - a), count: 3)
            let ratio = 1.05 / (Self.luminance(under) + 0.05)
            XCTAssertGreaterThanOrEqual(ratio, 2.0, "明るさ \(brightness) の写真で題の下端の地が明るすぎる（\(ratio):1）")
        }
        XCTAssertLessThan(TripBookshelf.scrimOpacity(brightness: 0.08), 0.2, "夜の写真の帯が濃すぎる（写真が沈む）")
    }

    /// 主役の寄せ先: 投稿した写真は格子と同じ寄せ先（左・真ん中・右）、端末の写真は Vision の注目点の四角の真ん中。
    /// 測った値が無いときは真ん中（長押しの表紙・開く表紙）
    func testFocusFollowsTheSubject() {
        XCTAssertEqual(TripBookshelf.focusX(.leading), 0)
        XCTAssertEqual(TripBookshelf.focusX(.bottomTrailing), 1)
        XCTAssertEqual(TripBookshelf.focusX(.top), 0.5)
        XCTAssertEqual(TripBookshelf.focusX(FocalCrop.bucket(x: 0.1, y: 0.5)), 0, "持ち主が選んだ左寄せを使っていない")
        XCTAssertEqual(TripBookshelf.focusX(salient: []), 0.5, "注目点が無いのに真ん中でない")
        XCTAssertEqual(TripBookshelf.focusX(salient: [(x: 0.6, width: 0.2)]), 0.7, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.focusX(salient: [(x: 0.1, width: 0.1), (x: 0.5, width: 0.2)]), 0.4, accuracy: 0.0001,
                       "注目点が2つのとき、両方を囲む真ん中でない")
        XCTAssertEqual(TripBookshelf.focusX(tone: nil), 0.5, "測った値が無いのに真ん中でない")
        XCTAssertEqual(TripBookshelf.focusX(tone: TripBookshelf.SpineTone(rows: [], focusX: 0.2, edgeColor: 0)), 0.2)
    }

    /// 🔴 切り出し: 主役を枠の真ん中に寄せ、写真の端より外は見せない（背の細い絵・表紙・見開き）
    func testCropCentersTheSubjectWithoutGaps() {
        // 横 300 × 縦 200 の写真を、厚さ 50 × 高さ 200 の枠に（そのままの大きさで覆う）
        XCTAssertEqual(TripBookshelf.cropOffset(imageWidth: 300, imageHeight: 200, boxWidth: 50, boxHeight: 200, focusX: 0.5), -125)
        XCTAssertEqual(TripBookshelf.cropOffset(imageWidth: 300, imageHeight: 200, boxWidth: 50, boxHeight: 200, focusX: 0.7), -185,
                       accuracy: 0.0001, "主役が真ん中に来ない")
        XCTAssertEqual(TripBookshelf.cropOffset(imageWidth: 300, imageHeight: 200, boxWidth: 50, boxHeight: 200, focusX: 0), 0, "左の端より外を見せた")
        XCTAssertEqual(TripBookshelf.cropOffset(imageWidth: 300, imageHeight: 200, boxWidth: 50, boxHeight: 200, focusX: 1), -250, "右の端より外を見せた")
        // 縦長の写真は横に余りが無い（上下で切る）
        XCTAssertEqual(TripBookshelf.cropOffset(imageWidth: 40, imageHeight: 400, boxWidth: 50, boxHeight: 200, focusX: 0.9), 0)
        // 背の細い絵は、いちばん厚く低い背からいちばん薄く高い背までを、真ん中で覆える縦横比
        let art = Double(TripBookshelf.spineArtSize.width) / Double(TripBookshelf.spineArtSize.height)
        XCTAssertGreaterThanOrEqual(art, TripBookshelf.spineMinWidth / TripBookshelf.spineHeight(days: 5) - 0.0001)
        XCTAssertEqual(Double(TripBookshelf.spineArtSize.width), TripBookshelf.spineMaxWidth * 3, "3 倍の画面で粗い")
        XCTAssertEqual(Double(TripBookshelf.spineArtSize.height), TripBookshelf.spineHeight(days: 5) * 3)
    }

    /// 明るさは画素の行を 32 行にまとめて持ち、字が載る行（題の下端まで・月の上端から）の平均を取る
    func testBrightnessIsMeasuredWhereTheTextSits() {
        // 660 行を 32 行に（どの行も 0.5 なら 0.5、上半分が 1 なら上の行が 1）
        XCTAssertEqual(TripBookshelf.toneRows(from: Array(repeating: 0.5, count: 660)), Array(repeating: 0.5, count: 32))
        let half = TripBookshelf.toneRows(from: Array(repeating: 1, count: 330) + Array(repeating: 0, count: 330))
        XCTAssertEqual(half.count, 32)
        XCTAssertEqual(half.first, 1)
        XCTAssertEqual(half.last, 0)
        XCTAssertEqual(TripBookshelf.toneRows(from: []), [])
        // 10行: 題は 40% まで、月は 70% から。真ん中の3行は明るくても数えない
        let rows: [Double] = [0.2, 0.2, 0.2, 0.2, 1, 1, 1, 0.4, 0.4, 0.4]
        XCTAssertEqual(TripBookshelf.textBandBrightness(rows: rows, titleEnd: 0.4, monthTop: 0.7), (0.2 * 4 + 0.4 * 3) / 7, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.textBandBrightness(rows: [], titleEnd: 0.4, monthTop: 0.7), 0)
        XCTAssertEqual(TripBookshelf.brightness(0xFFFFFF), 1, accuracy: 0.0001)
        XCTAssertEqual(TripBookshelf.brightness(0x000000), 0)
    }

    /// 🔴 明るさと注目点は表紙ごとに1回だけ測って控える。2回目からは控えから読み、測らない（描くたびに測らない）
    func testToneIsMeasuredOnceAndReadFromTheMemo() {
        let memo = TripBookshelf.LimitedMemo<TripBookshelf.SpineTone>(limit: 2)
        var measured = 0
        let snow = TripBookshelf.SpineTone(rows: [0.92], focusX: 0.4, edgeColor: 0xEEF2F5)
        func measure() -> TripBookshelf.SpineTone? { measured += 1; return snow }
        XCTAssertNil(memo.value(for: "a"), "測る前に値がある")
        XCTAssertEqual(memo.value(for: "a", make: measure), snow)
        XCTAssertEqual(memo.value(for: "a", make: measure), snow)
        XCTAssertEqual(memo.value(for: "a"), snow)
        XCTAssertEqual(measured, 1, "2回目も測った")
        XCTAssertEqual(memo.madeCount, 1)
        // 測れなかった（表紙が読めない）ときは控えない。次に読めたら測る
        XCTAssertNil(memo.value(for: "b", make: { nil }))
        XCTAssertNil(memo.value(for: "b"))
        XCTAssertEqual(memo.value(for: "b", make: measure), snow)
        XCTAssertEqual(measured, 2)
        // 上限を超えたら、いちばん長く読まれていないものから落とす（読んだものは残る）
        _ = memo.value(for: "a")
        _ = memo.value(for: "c", make: measure)
        XCTAssertNil(memo.value(for: "b"), "長く読まれていない値を持ち続けている")
        XCTAssertNotNil(memo.value(for: "a"), "いま読んだ値を落とした")
        XCTAssertNotNil(memo.value(for: "c"))
    }

    /// 🔴 メモリ: 冊数を決めて、背の細い絵・測った値・開く表紙・小さな写真の控えが、どれも上限で止まる。
    /// 背は絵を持たない（控えの数がそのまま背の絵の数）。背の絵の控えいっぱいでも 30MB 以下
    func testMemosStopAtTheirLimits() {
        for (limit, books) in [(TripBookshelf.spineArtLimit, 100), (TripBookshelf.spineArtLimit, 500), (TripBookshelf.toneLimit, 1000),
                               (TripBookshelf.coverLimit, 50), (TripBookshelf.thumbLimit, 100)] {
            let memo = TripBookshelf.LimitedMemo<Int>(limit: limit)
            for index in 0..<books { memo.store(index, for: "book-\(index)") }
            XCTAssertEqual(memo.count, min(limit, books), "\(books)冊で上限 \(limit) を超えた")
            XCTAssertNotNil(memo.value(for: "book-\(books - 1)"), "いちばん新しい一冊を落とした")
        }
        XCTAssertLessThanOrEqual(TripBookshelf.spineArtBytes, 450_000, "背の細い絵が 0.45MB を超える")
        XCTAssertLessThanOrEqual(TripBookshelf.spineArtLimit * TripBookshelf.spineArtBytes, 30_000_000, "背の絵の控えが 30MB を超える")
        XCTAssertLessThanOrEqual(TripBookshelf.coverLimit, 8, "大きな表紙を持ちすぎる")
        let memo = TripBookshelf.LimitedMemo<Int>(limit: 3)
        memo.store(1, for: "a")
        memo.removeAll()
        XCTAssertEqual(memo.count, 0)
    }

    /// 🔴 表紙を読んで背の絵を作る仕事は、同時に2本まで。終わったら、待っている中でいちばん新しい背を始める
    func testSpineLoadsRunAtMostTwoAtOnce() {
        XCTAssertLessThanOrEqual(TripBookshelf.spineLoadTurns, 2)
        let turns = TripBookshelf.Turns(limit: TripBookshelf.spineLoadTurns)
        var started: [Int] = []
        for id in 0..<6 where turns.ask(id) { started.append(id) }
        XCTAssertEqual(started, [0, 1], "最初に全冊がいっぺんに走る")
        XCTAssertEqual(turns.running, 2)
        XCTAssertEqual(turns.waiting, 4)
        var order: [Int] = []
        while let next = turns.done() {
            order.append(next)
            XCTAssertLessThanOrEqual(turns.running, 2)
        }
        XCTAssertEqual(order, [5, 4, 3, 2], "新しく出た背から始めていない（流れて見えない背が先に読まれる）")
        XCTAssertEqual(turns.running, 1)
        XCTAssertNil(turns.done())
        XCTAssertEqual(turns.running, 0)
    }

    /// 背は控えの細い絵を読むだけ。大きな表紙と測る部品は背から呼ばない。格子の控えに表紙を入れない
    func testSpineReadsTheMemoInsteadOfMeasuring() throws {
        let shelf = try source("Features/Trips/TripShelf.swift")
        let stage = try source("Features/Trips/TripBookStage.swift")
        let spine = try declaration("struct BookSpine: View {", in: shelf)
        XCTAssertFalse(spine.contains("UIImage") || spine.contains("SpineArt?"), "背が絵を @State に持っている（冊数ぶんメモリが増える）")
        XCTAssertFalse(shelf.contains("SpineToneMeter"), "背を描く所で写真を測っている")
        XCTAssertEqual(stage.components(separatedBy: "SpineToneMeter.make(").count - 1, 1, "測る所が1か所でない")
        XCTAssertTrue(stage.contains("DownsampledRemoteImage.unkeptImage(url, pixels: pixels)"), "表紙を格子の控えに入れずに読んでいない")
        XCTAssertFalse(stage.contains("DownsampledRemoteImage.cached(") || stage.contains("DownsampledRemoteImage.preload("),
                       "格子の控えに大きな表紙を入れている")
        let unkept = try declaration("static func unkeptImage(", in: try source("Features/Common/DownsampledRemoteImage.swift"))
        XCTAssertFalse(unkept.prefix(600).contains("memory.store"), "控えに入れない口が格子の控えに入れている")
    }

    /// 🔴 ログアウトで、背の細い絵・測った値・開く表紙・小さな写真の控えが全部空になる。空にする前に始めた仕事は書き込めない
    func testMemosEmptyOnSignOut() throws {
        let memos = TripBookshelf.ShelfMemos<String>()
        let tone = TripBookshelf.SpineTone(rows: [0.5], focusX: 0.5, edgeColor: 0)
        let started = memos.generation
        memos.spineArts.store(.init(image: "前の人の背", tone: tone), for: "a")
        memos.tones.store(tone, for: "a")
        memos.covers.store("前の人の表紙", for: "a")
        memos.thumbs.store("前の人の写真", for: "b")
        XCTAssertEqual(memos.count, 4)
        XCTAssertTrue(memos.isCurrent(started))
        memos.removeAll()
        XCTAssertEqual(memos.count, 0, "前の人の絵がメモリに残る")
        XCTAssertNil(memos.covers.value(for: "a"))
        XCTAssertFalse(memos.isCurrent(started), "空にする前に始めた仕事が書き込める")
        XCTAssertTrue(memos.isCurrent(memos.generation))
        // つなぎ: ログアウトと設定の「控えを空にする」が呼ぶ口から空にし、作る仕事は世代を確かめてから書く
        let memory = try declaration("static func removeAllMemory() {", in: try source("Features/Common/DownsampledRemoteImage.swift"))
        XCTAssertTrue(memory.contains("BookCoverCache.removeAll()"), "ログアウトで本棚の絵を空にしていない")
        let auth = try source("Core/Auth/AuthStore.swift")
        XCTAssertTrue(auth.contains("DownsampledRemoteImage.removeAllMemory()"))
        let stage = try source("Features/Trips/TripBookStage.swift")
        XCTAssertTrue(stage.contains("guard let art = made ?? nil, !Task.isCancelled, memos.isCurrent(started) else { return nil }"))
        XCTAssertTrue(stage.contains("if let image, memos.isCurrent(started) { memos.covers.store(image, for: key) }"))
        let clear = try declaration("static func removeAll() {", in: stage)
        XCTAssertTrue(clear.contains("entry.job.cancel()") && clear.contains("making = [:]"), "作りかけの仕事を止めていない")
    }

    /// 🔴 背の絵を作る仕事: 待つ背がいなくなったら取り消す。時間の上限 5 秒。端末の写真は iCloud から落とさない
    func testSpineLoadIsCancellableAndBounded() throws {
        XCTAssertLessThanOrEqual(TripBookMotion.spineLoadDeadline, 5)
        let stage = try source("Features/Trips/TripBookStage.swift")
        let load = try declaration("static func loadSpineArt(", in: stage)
        XCTAssertTrue(load.contains("withTaskCancellationHandler"), "画面から消えた背の仕事が止まらない")
        XCTAssertTrue(stage.contains("job.cancel()"))
        // 型の名前は分けて書く（検査は文字列の中の「型.関数(」も呼び出しと数える）
        let deadline = "Spine" + "Deadline"
        XCTAssertTrue(stage.contains("\(deadline).first(within: TripBookMotion.spineLoadDeadline)"), "時間の上限が無い")
        XCTAssertTrue(stage.contains("LibraryThumbnails.shared.image(for: id, pixels: height, allowsNetwork: false)"),
                      "背の絵のために iCloud から落としている")
        let meter = try source("Services/SpineToneMeter.swift")
        XCTAssertTrue(meter.contains("data: nil, width: width, height: height"), "画素の入れ物を自前で持っている")
        XCTAssertTrue(meter.contains("context.data"))
    }
}
