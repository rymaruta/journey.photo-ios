import XCTest
import CoreLocation
@testable import JourneyPhoto

/// 共有の絵「暦（差し色）」の寸法と字（`KoyomiCard`・2026-11-18 owner「暦 差し色採用」）。描く処理を通さず Linux で見る。
/// 書き出した画像の画素での点検（安全域・明暗の比・重なり）は Mac の `ShareCardAuditTests`（`testKoyomi…`）
final class KoyomiCardTests: XCTestCase {
    typealias K = KoyomiCard

    static let aspects: [(String, CGFloat)] = [("縦長3:4", 3.0 / 4.0), ("横長3:2", 3.0 / 2.0), ("正方形", 1),
                                               ("パノラマ4:1", 4), ("縦長9:16", 9.0 / 16.0)]
    /// 写真の大きさ
    func testPhotoSizes() {
        func size(_ aspect: CGFloat) -> (Int, Int) {
            let p = K.place(aspect: aspect).photo
            return (Int(p.width.rounded()), Int(p.height.rounded()))
        }
        XCTAssert(size(3.0 / 2.0) == (1080, 720))
        print("measured [koyomi-size] story 3:4=\(size(0.75)) 3:2=\(size(1.5)) 1:1=\(size(1))")
        XCTAssertEqual(K.Frame.textBottom, 1536, accuracy: 0.001)
        XCTAssertEqual(K.Frame.textTop, 268.8, accuracy: 0.001)
    }

    /// 写真の上の余白は 96 以上で、写真の左右の余白以上（幅いっぱいの写真は上 14% の帯の下から）。
    /// 2026-11-18 owner「上の余白がないのでバランス悪い」（前は縦長の写真の上端が 0 だった）
    func testPhotoHasATopMarginAtLeastItsSideMargin() {
        for (name, aspect) in Self.aspects {
            let p = K.place(aspect: aspect).photo
            let side = (K.width - p.width) / 2
            let label = "\(name) \(p)"
            XCTAssertGreaterThanOrEqual(p.minY, K.photoTopMinimum - 0.01, label)
            XCTAssertGreaterThanOrEqual(p.minY, side - 0.01, label)
            if side < 0.5 { XCTAssertGreaterThanOrEqual(p.minY, K.Frame.textTop - 0.01, label) }
            // 写真は大きさを保つ: 幅か高さが 400px 以上（小さな切手のようにしない）
            XCTAssertGreaterThanOrEqual(max(p.width, p.height), 400, label)
            XCTAssertLessThanOrEqual(p.maxY + K.gap + K.blockHeight, K.Frame.textBottom + 0.01, label)
        }
    }

    /// 写真を切らない（枠の縦横比が写真と同じ）・絵の中・左右の真ん中・字の段と重ならない
    func testPhotoIsNeverCropped() {
        for (name, aspect) in Self.aspects {
            let p = K.place(aspect: aspect)
            XCTAssertEqual(p.photo.width / p.photo.height, aspect, accuracy: 0.0005, name)
            XCTAssertGreaterThanOrEqual(p.photo.minX, -0.001, name)
            XCTAssertLessThanOrEqual(p.photo.maxX, K.width + 0.001, name)
            XCTAssertGreaterThanOrEqual(p.photo.minY, -0.001, name)
            XCTAssertEqual(p.photo.midX, K.width / 2, accuracy: 0.001, name)
            XCTAssertEqual(p.blockTop, p.photo.maxY + K.gap, accuracy: 0.001, name)
        }
    }

    /// 字の段（左 65〜右 1008、上端〜下端）が安全域（`ShareCardSafeArea`）の中
    func testTextBlockIsInsideTheSafeArea() {
        let safe = ShareCardSafeArea.rect(width: 1080, height: 1920, isStory: true)
        for (name, aspect) in Self.aspects {
            let p = K.place(aspect: aspect)
            let block = CGRect(x: K.headingX, y: p.blockTop + K.headingY,
                               width: K.right - K.headingX, height: K.blockHeight - K.headingY)
            XCTAssertTrue(ShareCardSafeArea.overflow(of: block, in: safe).isInside, "\(name) \(block)")
            XCTAssertLessThanOrEqual(p.blockTop + K.blockHeight, K.Frame.textBottom + 0.001, name)
            XCTAssertGreaterThanOrEqual(p.blockTop, K.Frame.textTop - 0.001, name)
        }
        // 模型の 64 は安全域（64.8）の外なので 65 にした
        XCTAssertGreaterThanOrEqual(K.headingX, ShareCardSafeArea.rect(ratio: .portrait).minX)
        XCTAssertLessThanOrEqual(K.right, ShareCardSafeArea.rect(ratio: .portrait).maxX)
        // 3列は幅 300 で、隣の列と重ならず右端 1008 を越えない
        for (index, x) in K.columnX.enumerated() {
            XCTAssertLessThanOrEqual(x + K.columnWidth, index + 1 < K.columnX.count ? K.columnX[index + 1] : K.right)
            // 値は幅 276 まで。隣の列の値との間は最低 24px（2026-11-18 確かめ役）
            if index + 1 < K.columnX.count {
                XCTAssertGreaterThanOrEqual(K.columnX[index + 1] - (x + K.valueWidth), K.columnGapMinimum)
            }
        }
        XCTAssertLessThanOrEqual(K.columnX.last! + K.valueWidth, K.right)
        XCTAssertEqual(K.columnGapMinimum, 24)
        // 字の大きさ（インスタで 1080px = 393pt）。眉 30px は 11pt 以上、本文 34px は 12pt 以上（板の最小）
        XCTAssertGreaterThanOrEqual(K.eyebrowSize * 393 / 1080, 10.9)
        XCTAssertGreaterThanOrEqual(K.meaningSize * 393 / 1080, 12)
        XCTAssertGreaterThanOrEqual(K.valueMinimumSize * 393 / 1080, 12)
    }

    /// 地の色（写真の色の暗い色）と白の字は 7:1 以上。薄めた白（英字 72%・眉 65%・意味 75%）も 4.5:1 以上
    func testGroundContrastWithWhiteText() {
        let photos: [(Double, Double, Double)] = [(255, 255, 255), (0, 0, 0), (250, 220, 40), (30, 90, 220),
                                                  (200, 30, 40), (120, 160, 90), (128, 128, 128)]
        for photo in photos {
            let ground = K.Ground.color(red: photo.0, green: photo.1, blue: photo.2)
            XCTAssertGreaterThanOrEqual(K.contrast(ground: ground, whiteAlpha: 1), 7, "\(photo)")
            for alpha in [K.Ink.latin, K.Ink.eyebrow, K.Ink.meaning] {
                XCTAssertGreaterThanOrEqual(K.contrast(ground: ground, whiteAlpha: alpha),
                                            ShareCardSafeArea.minimumTextContrast, "\(photo) \(alpha)")
            }
        }
    }

    /// 地の色: どんな写真の色でも、白の字 7:1 以上・灰（#B8B8B8）の字 4.5:1 以上。色相は写真のまま
    func testGroundColorKeepsTextReadableForAnyPhoto() {
        let white = ShareCardSafeArea.luminance(red: 255, green: 255, blue: 255)
        let gray = ShareCardSafeArea.luminance(red: 184, green: 184, blue: 184)
        let samples: [(Double, Double, Double)] = [
            (255, 255, 255), (0, 0, 0), (158, 204, 250), (250, 120, 30), (30, 160, 60), (128, 128, 128),
            (255, 0, 0), (0, 0, 255), (220, 190, 140), (12, 40, 90)
        ]
        for sample in samples {
            let mat = K.Ground.color(red: sample.0, green: sample.1, blue: sample.2)
            let luminance = ShareCardSafeArea.luminance(red: mat.red, green: mat.green, blue: mat.blue)
            XCTAssertLessThanOrEqual(luminance, K.Ground.targetLuminance + 0.001, "\(sample)")
            XCTAssertGreaterThanOrEqual(ShareCardSafeArea.contrast(white, luminance), 7, "\(sample)")
            XCTAssertGreaterThanOrEqual(ShareCardSafeArea.contrast(gray, luminance), 4.5, "\(sample)")
        }
        // 青い空の写真 → 青い地（青が一番強い）。灰の写真 → 色の無い地
        let sky = K.Ground.color(red: 158, green: 204, blue: 250)
        XCTAssertGreaterThan(sky.blue, sky.red)
        let neutral = K.Ground.color(red: 128, green: 128, blue: 128)
        XCTAssertEqual(neutral.red, neutral.blue, accuracy: 0.5)
    }

    // MARK: - 字

    static let october10 = SolarTermTests.day(2026, 10, 10)

    /// 2026-11-30 判断: カードの日付は板どおりの絵の字「2026.10.10」。今年の写真でも年を付け、
    /// 旅のストーリーの日付（`TravelStory.dateText`）と同じ形にする（アプリの「10月10日」にはしない）
    func testDateTextKeepsTheBoardFormatWithYear() {
        XCTAssertEqual(K.dateText(Self.october10), "2026.10.10")
        XCTAssertEqual(K.dateText(SolarTermTests.day(2025, 1, 5)), "2025.01.05")
        let now = SolarTermTests.day(2026, 11, 30)
        XCTAssertEqual(K.dateText(Self.october10),
                       TravelStory.dateText(Self.october10, level: .date, now: now, timeZone: TimeZone(identifier: "UTC")!))
    }

    func testNorthernPhotoShowsTheSolarTerm() {
        let t = K.texts(takenDay: Self.october10, showsDate: true, latitude: 36.56, place: "兼六園", country: nil)
        XCTAssertEqual(t.heading, "寒露")
        XCTAssertTrue(t.isSolarTerm)
        XCTAssertEqual(t.latin, "KANRO")
        XCTAssertEqual(t.columns.map(\.key), ["DATE", "PLACE", "SOLAR TERM"])
        XCTAssertEqual(t.columns.map(\.value), ["2026.10.10", "兼六園", "17 / 24"])
        XCTAssertEqual(t.columns.map(\.serif), [false, true, false])
        XCTAssertEqual(t.meaning, SolarTerm.all[16].meaning)
        // 北半球の海外（パリ）はそのまま節気
        let paris = K.texts(takenDay: Self.october10, showsDate: true, latitude: 48.85, place: "Paris", country: "France")
        XCTAssertEqual(paris.heading, "寒露")
    }

    /// 南半球では節気を出さない（座標の緯度、座標が無ければ撮影地の国）。大きな名前に撮影地、英字は国の英名、列は DATE だけ
    func testSouthernHemisphereNeverShowsASolarTerm() {
        let byLatitude = K.texts(takenDay: Self.october10, showsDate: true, latitude: -33.86, place: "シドニー",
                                 country: "オーストラリア")
        XCTAssertFalse(byLatitude.isSolarTerm)
        XCTAssertEqual(byLatitude.heading, "シドニー")
        XCTAssertEqual(byLatitude.latin, "AUSTRALIA")
        XCTAssertEqual(byLatitude.columns.map(\.key), ["DATE"])
        XCTAssertNil(byLatitude.meaning)
        let byCountry = K.texts(takenDay: Self.october10, showsDate: true, latitude: nil, place: "Queenstown",
                                country: "New Zealand")
        XCTAssertFalse(byCountry.isSolarTerm)
        XCTAssertEqual(byCountry.latin, "NEW ZEALAND")
        // 緯度が先（南半球の国の名でも、座標が北なら節気）
        XCTAssertTrue(K.texts(takenDay: Self.october10, showsDate: true, latitude: 10, place: "x", country: "ブラジル").isSolarTerm)
        // 節気の名前がどの字にも出ない
        for t in [byLatitude, byCountry] {
            let all = ([t.heading, t.latin ?? "", t.meaning ?? ""] + t.columns.flatMap { [$0.key, $0.value] }).joined()
            for term in SolarTerm.all { XCTAssertFalse(all.contains(term.name), term.name) }
            XCTAssertFalse(all.contains("SOLAR TERM"))
        }
    }

    /// 節気を出さないとき、同じ地名を2度出さない（名前・英字・列の値に同じ字が無い。大文字小文字を問わない）
    func testNoPlaceNameAppearsTwice() {
        let cases: [(String?, String?, Double?)] = [
            ("シドニー", "オーストラリア", -33.9), ("Sydney", "Australia", -33.9), ("Australia", "Australia", -33.9),
            ("オーストラリア", "オーストラリア", nil), (nil, "Australia", -33.9), ("京都市", nil, 35),
            ("ケープタウン", "南アフリカ", nil), ("Lima", "ペルー", nil), ("ある町", "ガラパゴスの国", -1),
        ]
        for (place, country, latitude) in cases {
            for takenDay in [Self.october10, nil] as [Date?] {
                let t = K.texts(takenDay: takenDay, showsDate: true, latitude: latitude, place: place, country: country)
                XCTAssertFalse(t.isSolarTerm && latitude.map { $0 < 0 } == true)
                let shown = ([t.heading] + [t.latin].compactMap { $0 } + t.columns.map(\.value)).map { $0.lowercased() }
                XCTAssertEqual(Set(shown).count, shown.count, "\(place ?? "-") \(country ?? "-") \(shown)")
            }
        }
        // 英字の作れない国は列に出す（呼ぶ側が国とみなした名前だけが来る・`isCountryName`）
        let unknown = K.texts(takenDay: Self.october10, showsDate: true, latitude: -1, place: "ある町", country: "ガラパゴスの国")
        XCTAssertNil(unknown.latin)
        XCTAssertEqual(unknown.columns.map(\.key), ["DATE", "COUNTRY"])
        // 国だけのとき: 大きな名前が国で、英字は和名なら英名、英名なら出さない
        XCTAssertEqual(K.texts(takenDay: nil, showsDate: true, latitude: nil, place: nil, country: "オーストラリア").latin,
                       "AUSTRALIA")
        XCTAssertNil(K.texts(takenDay: nil, showsDate: true, latitude: nil, place: nil, country: "Australia").latin)
    }

    /// 撮った日が無い・日付を出さないなら、節気も出さない（節気は日付の手がかり）
    func testNoDateMeansNoSolarTerm() {
        let none = K.texts(takenDay: nil, showsDate: true, latitude: 35, place: "京都市", country: nil)
        XCTAssertFalse(none.isSolarTerm)
        XCTAssertEqual(none.heading, "京都市")
        XCTAssertTrue(none.columns.isEmpty)
        let hidden = K.texts(takenDay: Self.october10, showsDate: false, latitude: 35, place: "京都市", country: nil)
        XCTAssertFalse(hidden.isSolarTerm)
        XCTAssertFalse(hidden.columns.contains { $0.key == "DATE" })
        let nothing = K.texts(takenDay: nil, showsDate: true, latitude: nil, place: nil, country: nil)
        XCTAssertEqual(nothing.heading, TravelStory.onTheRoad)
        XCTAssertTrue(nothing.columns.isEmpty)
    }

    /// 字に「・」「·」を使わない・「撮りどき」を使わない
    func testNoMiddleDots() {
        let samples = [
            K.texts(takenDay: Self.october10, showsDate: true, latitude: 35, place: "兼六園", country: nil),
            K.texts(takenDay: Self.october10, showsDate: true, latitude: -33, place: "シドニー", country: "オーストラリア"),
        ]
        for t in samples {
            let all = ([t.heading, t.latin ?? "", t.meaning ?? ""] + t.columns.flatMap { [$0.key, $0.value] }).joined()
            XCTAssertFalse(all.contains("・"))
            XCTAssertFalse(all.contains("·"))
            XCTAssertFalse(all.contains("撮りどき"))
        }
    }

    func testCountryOfLocation() {
        XCTAssertEqual(K.country(of: "Sydney, New South Wales, Australia"), "Australia")
        XCTAssertEqual(K.country(of: "シドニー, ニューサウスウェールズ州, オーストラリア"), "オーストラリア")
        XCTAssertNil(K.country(of: "山中湖村, 山梨県, 日本"))
        XCTAssertNil(K.country(of: "京都府（京都市東山区）"))
        XCTAssertNil(K.country(of: "金沢, 石川"), "手で打った「石川」を国とみなした")
        XCTAssertEqual(K.country(of: "Paris, France"), "France")
        XCTAssertFalse(K.isCountryName("Ishikawa Pref"))
        XCTAssertTrue(K.isCountryName("New Zealand"))
        XCTAssertTrue(K.isCountryName("オーストラリア"))
        XCTAssertNil(K.country(of: "山中湖"))
        XCTAssertEqual(K.country(of: "オーストラリア"), "オーストラリア")
        XCTAssertTrue(K.isSouthern(latitude: nil, country: "南アフリカ共和国"))
        XCTAssertTrue(K.isSouthern(latitude: nil, country: "australia"))
        XCTAssertFalse(K.isSouthern(latitude: nil, country: "France"))
        XCTAssertFalse(K.isSouthern(latitude: nil, country: nil))
    }

    // MARK: - 共有画面の「日付」の入切のつなぎ（型の並びと入切の決まりは `ShareCardStyleChoiceTests`）

    /// 共有画面は入切を写した中身で描き、入切を出す（画面は Linux で描けないので、作りを文字で見る）
    func testShareSheetDrawsWithTheDateChoice() throws {
        let sheet = try AppSources.text("Sources/JourneyPhoto/Features/Common/SignatureShareCardSheet.swift")
        XCTAssertTrue(sheet.contains("SignatureShareCardRenderer.render(photoData, credit: drawnCredit,"))
        XCTAssertFalse(sheet.contains("SignatureShareCardRenderer.render(photoData, credit: credit,"),
                       "入切を写さない中身で描いている")
        XCTAssertTrue(sheet.contains("ShareCardDateChoice.showsToggle(style: style, credit: credit)"))
        XCTAssertTrue(sheet.contains("\"signatureShare.date\""))
        XCTAssertTrue(sheet.contains("ShareCardDateChoice.save(newValue)"))
    }

    /// 日付の入切を替えたら、日付を描く型の見本を作り直す（作りを文字で見る）
    func testDateToggleRefreshesThumbnails() throws {
        let sheet = try AppSources.text("Sources/JourneyPhoto/Features/Common/SignatureShareCardSheet.swift")
        XCTAssertTrue(sheet.contains("where ShareCardDateChoice.drawsDate(option) {\n                    thumbnails.removeValue(forKey: option.rawValue)"))
        XCTAssertTrue(sheet.contains(".task(id: showsDate) {"))
    }

    // MARK: - 日付を出さないとき・長い撮影地

    /// 日付を出さない国内の写真: 英字に都道府県の英名、列が空なら段を線まで詰め、塊を上下の真ん中に置き直す
    func testDateOffDomesticKeepsRegionLatinAndTightBlock() {
        var choice = TravelStory.Choice()
        choice.dateLevel = .none
        choice.placeLevel = .city
        let facts = TravelStory.Facts(location: "兼六園, 兼六町, 金沢市, 石川県, 920-0936, 日本",
                                      takenDay: Self.october10, name: "旅灯", latitude: 36.56)
        let t = TravelStory.koyomi(facts, choice: choice)
        XCTAssertEqual(t.heading, "金沢市")
        XCTAssertEqual(t.latin, "ISHIKAWA")
        XCTAssertTrue(t.columns.isEmpty)
        XCTAssertNil(t.meaning)
        let all = ([t.heading, t.latin ?? ""] + t.columns.flatMap { [$0.key, $0.value] }).joined()
        for term in SolarTerm.all { XCTAssertFalse(all.contains(term.name) || all.contains(term.latin), term.name) }
        let block = K.blockHeight(for: t)
        XCTAssertEqual(block, K.ruleY + 1)
        // 段が低いぶん、塊（写真＋間＋段）が上下の真ん中に来る
        let p = K.place(aspect: 1.5, block: block)
        XCTAssertEqual(p.photo.minY, K.Frame.height - (p.blockTop + block), accuracy: 1, "\(p)")
        choice.placeLevel = .none
        XCTAssertNil(TravelStory.koyomi(facts, choice: choice).latin)
        // 節気を出すときの段は 340
        choice.dateLevel = .date
        XCTAssertEqual(K.blockHeight(for: TravelStory.koyomi(facts, choice: choice)), 340)
    }

    /// 日本の「〇〇郡〇〇町」は郡を落とす（列が詰まらないように）
    func testDistrictIsDropped() {
        XCTAssertEqual(K.withoutDistrict("東牟婁郡那智勝浦町"), "那智勝浦町")
        XCTAssertEqual(K.withoutDistrict("南都留郡山中湖村"), "山中湖村")
        XCTAssertEqual(K.withoutDistrict("金沢市"), "金沢市")
        XCTAssertEqual(K.withoutDistrict("郡山市"), "郡山市")
        let t = K.texts(takenDay: Self.october10, showsDate: true, latitude: 33.67, place: "東牟婁郡那智勝浦町", country: nil)
        XCTAssertEqual(t.columns.first { $0.key == "PLACE" }?.value, "那智勝浦町")
    }

    // MARK: - 並び（今ある形は変えない・撮った日が無ければ外す）

    func testStoryKindsAddKoyomiAtTheEnd() {
        // 2026-11-18: 写真の色と雑誌を暦の後ろに足した（どちらも撮った日が無くても選べる）
        XCTAssertEqual(TravelStory.Kind.allCases, [.pass, .stamp, .film, .koyomi, .photoColor, .magazine])
        XCTAssertFalse(TravelStory.Kind.koyomi.supportsSticker)
        XCTAssertFalse(TravelStory.Kind.koyomi.usesPhase)
        let dated = TravelStory.Facts(location: "石川県", takenDay: Self.october10, name: "旅灯")
        let undated = TravelStory.Facts(location: "石川県", takenDay: nil, name: "旅灯")
        XCTAssertEqual(TravelStory.kinds(for: dated), [.pass, .stamp, .film, .koyomi, .photoColor, .magazine])
        // 写真の色と雑誌は撮った日が無くても選べる（暦だけ外す）
        XCTAssertEqual(TravelStory.kinds(for: undated), [.pass, .stamp, .film, .photoColor, .magazine])
        XCTAssertEqual(TravelStory.nearby(.film, in: TravelStory.kinds(for: undated)), [.film, .stamp, .photoColor])
        XCTAssertEqual(TravelStory.nearby(.koyomi), [.koyomi, .film, .photoColor])
        // ステッカーを選んでいても、暦は写真に重ねる絵（1枚の JPEG）
        var choice = TravelStory.Choice()
        choice.mode = .sticker
        XCTAssertEqual(choice.with(kind: .koyomi).effectiveMode, .photo)
    }

    /// ストーリーの暦は選んだ細かさを守る（県まで・日付を出さない・場所を出さない）
    func testStoryKoyomiKeepsTheChosenDetail() {
        let facts = TravelStory.Facts(location: "兼六園, 兼六町, 金沢市, 石川県, 920-0936, 日本",
                                      takenDay: Self.october10, name: "旅灯", latitude: 36.56)
        var choice = TravelStory.Choice()
        let pref = TravelStory.koyomi(facts, choice: choice)
        XCTAssertEqual(pref.heading, "寒露")
        XCTAssertEqual(pref.columns.map(\.value), ["2026.10.10", "石川県", "17 / 24"])
        XCTAssertNil(pref.columns[1].fallback)
        choice.placeLevel = .city
        XCTAssertEqual(TravelStory.koyomi(facts, choice: choice).columns[1].fallback, "石川県")
        choice.placeLevel = .prefecture
        choice.dateLevel = .none
        let noDate = TravelStory.koyomi(facts, choice: choice)
        XCTAssertFalse(noDate.isSolarTerm)
        XCTAssertFalse(noDate.columns.contains { $0.key == "DATE" })
        choice.dateLevel = .today
        choice.placeLevel = .none
        let noPlace = TravelStory.koyomi(facts, choice: choice)
        XCTAssertEqual(noPlace.columns.map(\.key), ["DATE", "SOLAR TERM"])
        // 南半球で場所を出さない: 国も出さないが、節気も出さない（座標の無い写真でも国で見分ける）
        let sydney = TravelStory.Facts(location: "Sydney, New South Wales, Australia", takenDay: Self.october10, name: "E")
        let hiddenSouth = TravelStory.koyomi(sydney, choice: choice)
        XCTAssertFalse(hiddenSouth.isSolarTerm)
        XCTAssertNil(hiddenSouth.latin)
        XCTAssertFalse(hiddenSouth.columns.contains { $0.value.contains("Australia") })
    }
}
