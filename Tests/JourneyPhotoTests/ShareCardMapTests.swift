import XCTest
@testable import JourneyPhoto

/// SNS 共有カードの地図（案A-3・2026-11-04 owner 了承）と撮影地の折り返しの計算。
/// 描く処理は Linux では空なので、計算だけを切り出して試す（`ShareCardMap`・`ShareCardText`）。
final class ShareCardMapTests: XCTestCase {

    private static func shapes(_ name: String) throws -> [ShareCardMap.Shape] {
        let data = try AppSources.data("Sources/JourneyPhoto/Resources/\(name).json")
        return try JSONDecoder().decode([ShareCardMap.Shape].self, from: data)
    }

    private static let countries: [ShareCardMap.Shape] = (try? shapes("country-outlines")) ?? []

    private func country(_ name: String) throws -> ShareCardMap.Shape {
        try XCTUnwrap(Self.countries.first { $0.n == name }, "\(name) が国の輪郭に無い")
    }

    // MARK: - 枠の寸法

    /// 写真の面と下の段は左右の端がそろい、隙間も重なりも無く接する（2026-11-04 owner「フェードする境界線いらない」）。
    /// 9:16 と 1:1 は中身を縦の真ん中に置き、9:16 の地図は返信欄の帯の上で終わる
    func testBandLayoutFramesInEveryRatio() {
        typealias L = ShareCardMap.Layout
        for ratio in [SignatureShareCardRenderer.Ratio.portrait, .story, .square] {
            let safe = ShareCardSafeArea.rect(ratio: ratio)
            for aspect in [0.5, 0.75, 1, 1.5, 3] as [CGFloat] {
                for hasInfo in [true, false] {
                    let layout = L(ratio: ratio, hasShotInfo: hasInfo, photoAspect: aspect), label = "\(ratio) \(aspect) \(hasInfo)"
                    XCTAssertEqual(layout.photoArea.maxY, layout.bandRect.minY, label)
                    XCTAssertEqual(layout.photoArea.minX, 72, label)
                    XCTAssertEqual(layout.photoArea.width, 936, label)
                    XCTAssertEqual(layout.bandRect.width, 936, label)
                    XCTAssertEqual(layout.bandRect.height, hasInfo ? 210 : 124, label)
                    // 上の空き（見出しまで）と下の空き（段の下 72）が同じだけずれる
                    XCTAssertEqual(layout.height - 72 - layout.bandRect.maxY, layout.topShift, accuracy: 1, label)
                    if ratio != .portrait { XCTAssertEqual(layout.height, 1080 / CGFloat(ratio.rawValue), label) }
                    if ratio == .story {
                        XCTAssertLessThanOrEqual(layout.bandRect.maxY - L.mapPadding(hasInfo), safe.maxY, label)
                    }
                }
            }
        }
        XCTAssertEqual(L(ratio: .story, photoAspect: 0.75).topShift, 288)
        XCTAssertEqual(L(ratio: .portrait, photoAspect: 0.75).topShift, 0)
    }

    /// 地図の枠の幅は形の実際の幅。高さに合わせ、上限を超える横長の国は幅に合わせる
    func testMapWidthFollowsTheShape() throws {
        func width(_ name: String, _ latitude: Double, _ longitude: Double) throws -> CGFloat {
            let focused = try XCTUnwrap(ShareCardMap.focus(try country(name), latitude: latitude, longitude: longitude))
            return ShareCardMap.mapWidth(focused.bounds, maxWidth: 236, height: 236)
        }
        XCTAssertEqual(try width("Russia", 55.5, 37.5), 236, accuracy: 0.01)
        XCTAssertLessThan(try width("Chile", -33.5, -70.5), 120)
        // 枠に合わせて描いても、輪郭は枠の 2 内側に収まる
        let focused = try XCTUnwrap(ShareCardMap.focus(try country("Japan"), latitude: 38, longitude: 140.5))
        let w = ShareCardMap.mapWidth(focused.bounds, maxWidth: 236, height: 236)
        let rect = CGRect(x: 976 - w, y: 1026, width: w, height: 236)
        let projection = ShareCardMap.Projection(bounds: focused.bounds, rect: rect)
        let west = projection.point(longitude: focused.bounds.west, latitude: focused.bounds.north)
        let east = projection.point(longitude: focused.bounds.east, latitude: focused.bounds.south)
        XCTAssertGreaterThanOrEqual(west.x, rect.minX + 2 - 0.01)
        XCTAssertGreaterThanOrEqual(west.y, rect.minY + 2 - 0.01)
        XCTAssertEqual(east.x, rect.maxX - 2, accuracy: 0.01)
        XCTAssertLessThanOrEqual(east.y, rect.maxY - 2 + 0.01)
    }

    /// 2026-11-05: カードの上の隅に入れる Web の住所。サイトの本物の住所で、2行の塊が見出しに収まる
    func testSiteAddressIsTheRealDomainAndFitsTheHeader() {
        typealias L = ShareCardMap.Layout
        XCTAssertEqual(L.siteAddress, "journey-photo.com")
        XCTAssertGreaterThanOrEqual(L.siteAddressFontSize, 20, "字は最小 20（1080 幅）")
        // 一文 24 の行（約29）+ 間 + 住所 22 の行（約26）の塊
        let block = 29 + L.taglineAddressGap + 26
        XCTAssertLessThanOrEqual(block / 2, L.headerTextHalfHeight)
        XCTAssertLessThan(block / 2, L.header / 2 - 12, "額縁の内側に収まる")
    }

    // MARK: - 残す島

    private func focusBounds(_ name: String, _ latitude: Double, _ longitude: Double) throws
        -> (bounds: ShareCardMap.Bounds, zoom: Double) {
        let shape = try country(name)
        // 島選びと縮尺の確認は、枠の寸法の変更に引きずられないよう固定の枠（旧 290×250）で測る
        let rect = CGRect(x: 722, y: 947, width: 290, height: 250)
        let focused = try XCTUnwrap(ShareCardMap.focus(shape, latitude: latitude, longitude: longitude))
        let projection = ShareCardMap.Projection(bounds: focused.bounds, rect: rect, inset: 8)
        // 前の描き方（国の全体を 250×185 に収める）と比べた縮尺
        let rings = ShareCardMap.unwrap(shape.r, aroundLongitude: longitude)
        let whole = ShareCardMap.Projection(bounds: try XCTUnwrap(ShareCardMap.Bounds(rings)),
                                            rect: CGRect(x: 0, y: 0, width: 250, height: 185), inset: 8)
        return (focused.bounds, projection.scale / whole.scale)
    }

    func testJapanMainlandDropsRemoteIslands() throws {
        // 山梨（0.5° に丸めたピン）。小笠原（27°N）・沖ノ鳥島（20°N）・南鳥島（154°E）を外す
        let (bounds, zoom) = try focusBounds("Japan", 35.5, 138.5)
        XCTAssertGreaterThan(bounds.south, 30, "小笠原・沖縄が残っている")
        XCTAssertLessThan(bounds.east, 146.5, "南鳥島が残っている")
        XCTAssertGreaterThan(bounds.north, 45, "北海道が外れている")
        XCTAssertLessThan(bounds.west, 130, "九州が外れている")
        XCTAssertEqual(zoom, 1.93, accuracy: 0.03, "板（290×245）では 1.88。枠を測って 250 にした分")
    }

    func testOkinawaKeepsOkinawa() throws {
        // 那覇（26.21, 127.68）は丸めると海の上（26.0, 127.5）。いちばん近い島＝沖縄本島が残る
        let pin = try XCTUnwrap(SignatureShareCardRenderer.approximateShareCoordinate(
            Photo.Coords(lat: 26.2124, lng: 127.6809)))
        let (bounds, zoom) = try focusBounds("Japan", pin.latitude, pin.longitude)
        XCTAssertLessThanOrEqual(bounds.south, 26.2)
        XCTAssertLessThanOrEqual(bounds.west, 127.7)
        XCTAssertGreaterThan(bounds.north, 45, "本土（一番大きい陸）も残す")
        XCTAssertEqual(zoom, 1.51, accuracy: 0.03)
    }

    func testOgasawaraKeepsOgasawara() throws {
        let (bounds, _) = try focusBounds("Japan", 27.0, 142.0)
        XCTAssertLessThanOrEqual(bounds.south, 27.0, "撮った小笠原が外れている")
        XCTAssertGreaterThanOrEqual(bounds.east, 142.1)
        XCTAssertLessThan(bounds.east, 146.5, "南鳥島は 60km より遠い")
    }

    func testFranceDropsOverseasDepartments() throws {
        let (bounds, zoom) = try focusBounds("France", 48.5, 2.5)
        XCTAssertGreaterThan(bounds.west, -6)
        XCTAssertLessThan(bounds.east, 10)
        XCTAssertGreaterThan(bounds.south, 41)
        XCTAssertLessThan(bounds.north, 52)
        XCTAssertEqual(zoom, 12.98, accuracy: 0.2)
    }

    func testHawaiiKeepsHawaiiAndMainland() throws {
        let (bounds, _) = try focusBounds("United States of America", 21.5, -158.0)
        XCTAssertLessThanOrEqual(bounds.west, -158, "撮ったハワイが外れている")
        XCTAssertLessThan(bounds.south, 21.5)
        XCTAssertGreaterThan(bounds.east, -70, "一番大きい陸（本土）も残す")
        XCTAssertLessThan(bounds.north, 50, "アラスカは 60km より遠い")
    }

    func testUSMainlandDropsHawaiiAndAlaska() throws {
        let (bounds, _) = try focusBounds("United States of America", 40.5, -74.0)
        XCTAssertGreaterThan(bounds.west, -125)
        XCTAssertGreaterThan(bounds.south, 24)
        XCTAssertLessThan(bounds.north, 50)
    }

    func testItalyKeepsSicilyAndSardinia() throws {
        let (bounds, zoom) = try focusBounds("Italy", 41.5, 12.5)
        XCTAssertLessThan(bounds.south, 37, "シチリア")
        XCTAssertLessThan(bounds.west, 8.5, "サルデーニャ")
        XCTAssertEqual(zoom, 1.38, accuracy: 0.03)
    }

    func testFocusAcrossAntimeridianStaysNarrow() throws {
        // フィジーは ±180° をまたぐ。開いて 360° 幅にならない
        let (bounds, _) = try focusBounds("Fiji", -16.5, 179.8)
        XCTAssertLessThan(bounds.east - bounds.west, 10)
        let (russia, _) = try focusBounds("Russia", 66.0, -179.0)
        XCTAssertLessThan(russia.east - russia.west, 200)
    }

    // MARK: - 塗る県

    func testPrefectureNameFromShareCardLocation() {
        XCTAssertEqual(ShareCardMap.prefectureName(in: "千葉県（市原市）"), "千葉県")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "山梨県（山中湖村）"), "山梨県")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "北海道（札幌市）"), "北海道")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "東京都"), "東京都")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "清水寺 (京都府, 京都市)"), "京都府")
        XCTAssertNil(ShareCardMap.prefectureName(in: "Florence, Italy"))
        XCTAssertNil(ShareCardMap.prefectureName(in: "Versailles, Île-de-France, フランス"))
        XCTAssertNil(ShareCardMap.prefectureName(in: "イヴリーヌ県（フランス）"), "海外の「県」は塗らない")
        XCTAssertNil(ShareCardMap.prefectureName(in: "千葉"), "県名がそのまま無ければ塗らない")
        XCTAssertNil(ShareCardMap.prefectureName(in: nil))
    }

    func testBundledPrefecturesMatchRegionList() throws {
        let prefectures = try Self.shapes("japan-prefectures")
        XCTAssertEqual(prefectures.map(\.n), RegionList.prefectures)
        let yamanashi = try XCTUnwrap(prefectures.first { $0.n == "山梨県" })
        // 山中湖（35.42, 138.87）が山梨県の輪の中
        XCTAssertTrue(yamanashi.r.contains {
            ShareCardMap.ringContains($0, longitude: 138.87, latitude: 35.42)
        })
        let okinawa = try XCTUnwrap(prefectures.first { $0.n == "沖縄県" })
        XCTAssertFalse(okinawa.r.contains {
            ShareCardMap.ringContains($0, longitude: 138.87, latitude: 35.42)
        })
    }

    func testPrefectureShapeRequiresNearbyPin() throws {
        let prefectures = try Self.shapes("japan-prefectures")
        XCTAssertEqual(ShareCardMap.prefectureShape(named: "千葉県", among: prefectures,
                                                    latitude: 35.5, longitude: 140.0)?.n, "千葉県")
        // 文字は千葉県なのにピンが沖縄: 食い違うので塗らない
        XCTAssertNil(ShareCardMap.prefectureShape(named: "千葉県", among: prefectures,
                                                  latitude: 26.0, longitude: 127.5))
        XCTAssertNil(ShareCardMap.prefectureShape(named: nil, among: prefectures,
                                                  latitude: 35.5, longitude: 140.0))
    }

    func testEnglishPrefectureNamesAreFilled() throws {
        // 英語の環境の日本の写真でも県を塗る（2026-11-04 確かめ役の指摘）
        XCTAssertEqual(ShareCardMap.prefectureName(in: "Kyoto, (Higashiyama)"), "京都府")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "Miyagi Prefecture"), "宮城県")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "Hyōgo Prefecture"), "兵庫県")
        XCTAssertEqual(ShareCardMap.prefectureName(in: "Tokyo"), "東京都")
        XCTAssertNil(ShareCardMap.prefectureName(in: "Paris, (Versailles)"))
        XCTAssertEqual(ShareCardMap.englishPrefectures.count, RegionList.prefectures.count)
    }

    // MARK: - 撮影地の2行（2026-11-04 owner）

    private func lines(_ raw: String?) -> [String] {
        LocationMatch.shareCardPlace(raw)?.lines ?? []
    }

    func testJapanPlaceIsPrefectureThenCity() {
        XCTAssertEqual(lines("月崎, 大多喜里見線, 市原市, 千葉県, 290-0000, 日本"), ["千葉県", "（市原市）"])
        XCTAssertEqual(lines("山中湖村, 山梨県, 日本"), ["山梨県", "（山中湖村）"], "座標からの自動入力の形")
        XCTAssertEqual(lines("富士山, 静岡県, 日本"), ["静岡県"], "市区町村が無ければ1行")
        XCTAssertEqual(lines("東京タワー, 港区, 東京都, 105-0011, 日本"), ["東京都", "（港区）"])
        XCTAssertEqual(lines("札幌市時計台, 中央区, 札幌市, 北海道, 060-0001, 日本"), ["北海道", "（札幌市）"])
        XCTAssertEqual(lines("横浜赤レンガ倉庫, 中区, 横浜市, 神奈川県, 231-0001, 日本"), ["神奈川県", "（横浜市）"])
        XCTAssertEqual(lines("北海道"), ["北海道"])
        XCTAssertEqual(lines("千葉県（市原市）"), ["千葉県", "（市原市）"], "shareCardDisplay の形も割る")
        XCTAssertEqual(lines("宮城県, 白石市, 蔵王キツネ村"), ["宮城県", "（白石市）"], "人が大きい順に打った形")
    }

    func testJapanPlaceInEnglish() {
        XCTAssertEqual(lines("Kiyomizu-dera, 1, Kiyomizu, Higashiyama Ward, Kyoto, Kyoto Prefecture, 605-0862, Japan"),
                       ["Kyoto", "(Higashiyama)"])
        XCTAssertEqual(lines("Zao Fox Village, Minamizao Shichikashuku Line, Fukuoka Hachimiya, Shiroishi, Miyagi Prefecture, 989-0733, Japan"),
                       ["Miyagi", "(Shiroishi)"])
        XCTAssertEqual(lines("Tokyo, Japan"), ["Tokyo"])
    }

    func testOverseasPlaceIsCountryThenSmallestName() {
        XCTAssertEqual(lines("ヴェルサイユ, Versailles, Yvelines, イル＝ド＝フランス地域圏, フランス・メトロポリテーヌ, 78000, フランス"),
                       ["フランス", "（ヴェルサイユ）"])
        XCTAssertEqual(lines("ニューヨーク, ニューヨーク州, アメリカ合衆国"), ["アメリカ合衆国", "（ニューヨーク）"])
        XCTAssertEqual(lines("ローマ, ラツィオ州, イタリア"), ["イタリア", "（ローマ）"])
        XCTAssertEqual(lines("ソウル, 韓国"), ["韓国", "（ソウル）"])
        // ラテン文字だけなら半角の括弧（中身との間に空白を入れない）
        XCTAssertEqual(lines("Versailles, Yvelines, Île-de-France, Metropolitan France, 78000, France"),
                       ["France", "(Versailles)"])
        XCTAssertEqual(lines("Paris, Île-de-France, France"), ["France", "(Paris)"])
        // 人が打った短い文字・大きい順の英文は1行のまま
        XCTAssertEqual(lines("山中湖"), ["山中湖"])
        XCTAssertEqual(lines("Paris"), ["Paris"])
        XCTAssertEqual(lines("オペラ・ガルニエ（パリ）"), ["オペラ・ガルニエ（パリ）"])
        XCTAssertEqual(lines("Miyagi Prefecture, Shiroishi, Zao Fox Village"),
                       ["Miyagi Prefecture, Shiroishi, Zao Fox Village"])
        XCTAssertEqual(lines(nil), [])
        XCTAssertEqual(lines("  "), [])
    }

    /// Web の app/data/photos.json の 30 件の `location`（2026-11-04 に写した実データ）
    func testAllWebSampleLocations() {
        let cases: [(String?, [String])] = [
            ("山中湖", ["山中湖"]), ("山中湖", ["山中湖"]), ("バルセロナ", ["バルセロナ"]), ("パリ", ["パリ"]),
            ("大阪", ["大阪"]), ("東京", ["東京"]), ("東京", ["東京"]), ("フィンランド", ["フィンランド"]),
            (nil, []), ("福岡", ["福岡"]), ("フランス", ["フランス"]), (nil, []), (nil, []),
            ("フランス ヴェルサイユ", ["フランス ヴェルサイユ"]), ("パリ, フランス", ["フランス", "（パリ）"]),
            ("フランス ヴェルサイユ", ["フランス ヴェルサイユ"]), ("北海道", ["北海道"]),
            ("オペラ・ガルニエ（パリ）", ["オペラ・ガルニエ（パリ）"]),
            ("香川県 観音寺市 高屋神社", ["香川県", "（観音寺市）"]),
            (nil, []), (nil, []), (nil, []), (nil, []), (nil, []), (nil, []), (nil, []), (nil, []), (nil, []), (nil, []),
            ("茨城県 ひたちなか市 国営ひたち海浜公園", ["茨城県", "（ひたちなか市）"]),
        ]
        XCTAssertEqual(cases.count, 30)
        for (raw, expected) in cases {
            XCTAssertEqual(lines(raw), expected, raw ?? "nil")
        }
    }

    // MARK: - 字の収め方

    /// 和文は1字＝字の大きさ、欧文は半分で測る（Linux には字の形が無いため）
    private func measure(_ text: String, _ size: CGFloat) -> CGFloat {
        text.reduce(CGFloat(0)) { width, character in
            width + (character.isASCII || "Îé".contains(character) ? size * 0.5 : size)
        }
    }

    func testPlaceLinesShareOneSizeAndNeverWrap() {
        let fitted = ShareCardText.fitLines(["山梨県", "（山中湖村）"], maxWidth: 140, preferredSize: 26,
                                            minimumSize: 18.72, measure: measure)
        // 2行目（6字）が入る 23 に、1行目もそろえる
        XCTAssertEqual(fitted.size, 23)
        XCTAssertEqual(fitted.lines, ["山梨県", "（山中湖村）"])
        XCTAssertFalse(fitted.truncated)
    }

    func testLongOverseasCityKeepsClosingBracket() {
        let fitted = ShareCardText.fitLines(["フランス", "（サン＝ジェルマン＝アン＝レー）"], maxWidth: 140,
                                            preferredSize: 26, minimumSize: 18.72, measure: measure)
        XCTAssertTrue(fitted.truncated)
        XCTAssertEqual(fitted.size, 18.72)
        XCTAssertEqual(fitted.lines[0], "フランス")
        XCTAssertTrue(fitted.lines[1].hasPrefix("（サン"), fitted.lines[1])
        XCTAssertTrue(fitted.lines[1].hasSuffix("…）"), fitted.lines[1])
        XCTAssertLessThanOrEqual(measure(fitted.lines[1], fitted.size), 140)
        let latin = ShareCardText.fitLines(["France", "(Saint-Germain-en-Laye-sur-Seine)"], maxWidth: 140,
                                           preferredSize: 26, minimumSize: 18.72, measure: measure)
        XCTAssertTrue(latin.lines[1].hasSuffix("…)"), latin.lines[1])
    }

    func testSegmentsBreakOnlyAtSeparators() {
        XCTAssertEqual(ShareCardText.segments("Versailles, Île-de-France, フランス"),
                       ["Versailles, ", "Île-de-France, ", "フランス"])
        XCTAssertEqual(ShareCardText.segments("清水寺 (京都府, 京都市)"), ["清水寺 ", "(京都府, 京都市)"],
                       "括弧の中では折らない")
        XCTAssertEqual(ShareCardText.segments("東京・浅草、雷門"), ["東京・", "浅草、", "雷門"])
        // 「/」は後ろが空白のときだけ（「f/2.8」で折らない）
        XCTAssertEqual(ShareCardText.segments("NIKKOR Z 24-70mm f/2.8 S"),
                       ["NIKKOR ", "Z ", "24-70mm ", "f/2.8 ", "S"])
        XCTAssertEqual(ShareCardText.segments("A / B"), ["A ", "/ ", "B"])
    }

    func testEquipmentFitShrinksWithoutMidWordBreak() {
        let fitted = ShareCardText.fit("Hasselblad XCD 35-100E f/2.8-4 Zoom Lens", maxWidth: 120,
                                       preferredSize: 22, minimumSize: 7, step: 0.5,
                                       maxLines: { _ in 3 }, measure: measure)
        XCTAssertFalse(fitted.truncated)
        XCTAssertEqual(fitted.lines.joined(separator: " ").split(separator: " "),
                       "Hasselblad XCD 35-100E f/2.8-4 Zoom Lens".split(separator: " "))
        for line in fitted.lines { XCTAssertLessThanOrEqual(measure(line, fitted.size), 120) }
    }

    /// 島選びの所要時間（輪の多い国）。Mac の記録に出す（2026-11-04 確かめ役の指摘）
    func testFocusTimeForCountriesWithManyIslands() throws {
        for (name, latitude, longitude) in [("Canada", 45.5, -73.5), ("Russia", 55.5, 37.5),
                                           ("United States of America", 40.5, -74.0),
                                           ("Indonesia", -6.0, 107.0)] {
            let shape = try country(name)
            let start = Date()
            _ = ShareCardMap.focus(shape, latitude: latitude, longitude: longitude)
            let seconds = Date().timeIntervalSince(start)
            print("SHARECARD-TIME \(name) rings=\(shape.r.count) seconds=\(String(format: "%.3f", seconds))")
            XCTAssertLessThan(seconds, 2, "\(name) の島選びが重い")
        }
    }

    /// 上の帯（高さ 152）。字の塊は、額縁と写真のどちらにも当たらず、上端は安全域（短い辺の 6%）の中。
    /// 9:16 はフィードの 4:5 の切り取り（285）+ 6% = 349.8 の内側
    func testHeaderBandCentersItsContentAndKeepsItInside() {
        typealias L = ShareCardMap.Layout
        XCTAssertEqual(L.header, 152)
        let top = L.headerCenter - L.headerTextHalfHeight, bottom = L.headerCenter + L.headerTextHalfHeight
        XCTAssertGreaterThanOrEqual(top, ShareCardSafeArea.rect(ratio: .portrait).minY)
        XCTAssertGreaterThanOrEqual(top - (L.frameInset + L.frameWidth), 40, "額縁の内側から")
        XCTAssertGreaterThanOrEqual(L.header - bottom, 24, "写真まで")
        for ratio in [SignatureShareCardRenderer.Ratio.portrait, .story, .square] {
            for aspect in [0.5, 1, 1.5, 3] as [CGFloat] {
                let layout = L(ratio: ratio, photoAspect: aspect)
                XCTAssertEqual(layout.photoArea.minY, L.header + layout.topShift, "\(ratio) 写真は帯の下から")
                XCTAssertGreaterThan(layout.photoRect.height, 0)
                let safe = ShareCardSafeArea.rect(width: 1080, height: layout.height, isStory: ratio == .story)
                XCTAssertGreaterThanOrEqual(layout.headerCenterY - L.headerTextHalfHeight, safe.minY, "\(ratio) \(aspect)")
            }
        }
    }
}
