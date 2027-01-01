import XCTest
import UIKit
import ImageIO
import CoreLocation
@testable import JourneyPhoto

#if !os(Linux)
final class SignatureShareCardRendererTests: XCTestCase {
    func testPortraitCardRendersExpectedDimensionsAndRemovesMetadata() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600), format: .unitScale).jpegData(
            withCompressionQuality: 0.95) { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: "photographer", location: "Kyoto",
            coords: nil, camera: "Camera", lens: "35mm", exposure: "1/125s",
            aperture: "f/2", iso: 100, verified: false, proStyle: nil,
            early: false, badge: nil)
        let result = await SignatureShareCardRenderer.render(source, credit: credit)
        let data = try XCTUnwrap(result)
        let image = try XCTUnwrap(UIImage(data: data))
        // 4:3 の写真は切らないので、カードは 4:5 より低い
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1136))
        // JPEGの画素を書き直しており、元のGPS/EXIFを受け渡さない。
        let imageSource = CGImageSourceCreateWithData(data as CFData, nil)
        let properties = imageSource.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any] }
        XCTAssertNil(properties?[kCGImagePropertyGPSDictionary as String])
    }

    func testExportedCardBorderReachesImageCorners() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: .unitScale)
            .jpegData(withCompressionQuality: 0.95) { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Creator", username: nil, location: nil, coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil)
        let rendered = await SignatureShareCardRenderer.render(source, credit: credit)
        let data = try XCTUnwrap(rendered)
        let image = try XCTUnwrap(UIImage(data: data))
        // 正方形の写真は切らずに、カードを低くする（見出し 152 + 写真 936 + 段 124 + 余白 72）
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1284))
        // 共有JPEGの四隅は黒背景。真鍮フレームは画像境界から18px内側にあり、
        // 線幅3pxの中心が19.5pxなので、(19,19)は真鍮色になる。
        // (0,0)に金色を要求すると、意図した18pxの余白を不具合と誤判定する。
        let bitmap = try XCTUnwrap(image.cgImage)
        func pixel(at x: Int, _ y: Int) throws -> [UInt8] { try RGBAPixels.pixel(bitmap, x, y) }
        let corner = try pixel(at: 0, 0)
        XCTAssertLessThan(Int(corner[0]), 30, "画像の四隅は黒い背景で統一する")
        let frame = try pixel(at: 19, 19)
        XCTAssertGreaterThan(Int(frame[0]), 60, "18px内側の真鍮フレームが描かれていない")
    }

    func testSquareCardRenders() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: .unitScale).jpegData(
            withCompressionQuality: 0.9) { context in
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Creator", username: nil, location: nil, coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil, verified: false, proStyle: nil,
            early: false, badge: nil)
        let result = await SignatureShareCardRenderer.render(source, credit: credit, ratio: .square)
        XCTAssertEqual(UIImage(data: try XCTUnwrap(result))?.size, CGSize(width: 1080, height: 1080))
    }
    func testStoryCardRendersExpectedDimensions() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Long Photographer Name", username: "journey_photo",
            location: "Florence, Italy", coords: nil,
            camera: "Hasselblad X2D II 100C", lens: "XCD 35-100mm f/2.8-4 E",
            exposure: "1/125s", aperture: "f/4", iso: 200, verified: false, proStyle: nil,
            early: false, badge: nil)
        let result = await SignatureShareCardRenderer.render(
            source, credit: credit, ratio: .story)
        let image = try XCTUnwrap(UIImage(data: try XCTUnwrap(result)))
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1920))
    }

    func testWideLandscapePhotoCanBeExportedInAllRatios() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1800, height: 650), format: .unitScale)
            .jpegData(withCompressionQuality: 0.85) { context in
                UIColor.blue.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1800, height: 650))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: "photo", location: "Venice",
            coords: nil, camera: nil, lens: nil, exposure: nil,
            aperture: nil, iso: nil, verified: false, proStyle: nil,
            early: false, badge: nil)
        for (ratio, height) in [
            // 152 + 936 ÷ (1800/650) + 段 124（撮影情報なし）+ 72
            (SignatureShareCardRenderer.Ratio.portrait, CGFloat(686)),
            (.story, CGFloat(1920)),
            (.square, CGFloat(1080))
        ] {
            let rendered = await SignatureShareCardRenderer.render(
                source, credit: credit, ratio: ratio)
            let data = try XCTUnwrap(rendered)
            XCTAssertEqual(UIImage(data: data)?.size,
                           CGSize(width: 1080, height: height))
        }
    }

    func testLongCameraLensAndVisibleMarksRenderForAllRatios() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.darkGray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: "journey",
            location: "月崎, 大多喜里見線, 市原市, 千葉県",
            coords: CLLocationCoordinate2D(latitude: 35.34, longitude: 140.14),
            camera: "Hasselblad X2D II 100C Medium Format Camera",
            lens: "Hasselblad XCD 35-100E f/2.8-4 Zoom Lens",
            exposure: "1/125s", aperture: "f/4.8", iso: 200,
            verified: true, proStyle: .iris, early: true, badge: nil)
        for ratio in [SignatureShareCardRenderer.Ratio.portrait, .story, .square] {
            let result = await SignatureShareCardRenderer.render(source, credit: credit, ratio: ratio)
            let image = try XCTUnwrap(UIImage(data: try XCTUnwrap(result)))
            XCTAssertEqual(image.size.width, 1080)
        }
    }

    typealias R = SignatureShareCardRenderer

    private func bandPlan(_ credit: R.Credit, map: ShareCardBandPlan.MapSlot = .unknown) -> ShareCardBandPlan {
        ShareCardBandPlan(credit: credit, ratio: .portrait, photoAspect: 0.8, map: map, measure: R.measure)
    }

    /// 本物の書体で: ふつうの長さの機材と撮影値は1行に全部入り、とても長い機材だけ1本の字にまとめる
    func testShotInfoFitsOnOneLineWithRealFont() {
        func credit(_ camera: String, _ lens: String) -> R.Credit {
            R.Credit(name: "なまえ", username: "namae", location: "宮城県（蔵王町）", coords: nil, camera: camera, lens: lens,
                     exposure: "1/250s", aperture: "f/8", iso: 100, verified: true, proStyle: .iris, early: false, badge: nil)
        }
        let japan = ShareCardBandPlan.MapSlot.shape(.init(west: 129.4, east: 145.8, south: 31.0, north: 45.5))
        let usual = bandPlan(credit("SONY ILCE-7M4", "FE 24-105mm F4 G OSS"), map: japan)
        XCTAssertEqual(usual.info.map(\.line.text), ["SONY ILCE-7M4", "FE 24-105mm F4 G OSS", "f/8  1/250s  ISO100"])
        XCTAssertTrue(usual.info.allSatisfy { !$0.line.truncated && $0.line.size >= 17 })
        // 端ぴったりに置く形なので、足し算の丸めの分（1/1000 画素）だけ許す
        XCTAssertLessThanOrEqual(usual.info.last?.line.maxX ?? 9999, (usual.map?.minX ?? 0) - 28 + 0.001)
        let long = bandPlan(credit("Hasselblad X2D II 100C Medium Format Camera", "Hasselblad XCD 35-100E f/2.8-4 Zoom Lens"))
        XCTAssertEqual(long.info.count, 1)
        XCTAssertLessThanOrEqual(long.info[0].line.maxX, (long.map?.minX ?? 0) - 28 + 0.001)
    }

    /// 本物の書体で: 決まった2行の撮影地は、地図があっても切れずに入る（行の中では折らない・2026-11-04 owner）
    func testPlaceTwoLinesWithRealFont() {
        let cases: [(String, [String])] = [
            ("千葉県（市原市）", ["千葉県", "（市原市）"]),
            ("山中湖村, 山梨県, 日本", ["山梨県", "（山中湖村）"]),
            ("札幌市時計台, 中央区, 札幌市, 北海道, 060-0001, 日本", ["北海道", "（札幌市）"]),
            ("ヴェルサイユ, Versailles, Yvelines, イル＝ド＝フランス地域圏, フランス・メトロポリテーヌ, 78000, フランス",
             ["フランス", "（ヴェルサイユ）"]),
            ("Paris, Île-de-France, France", ["France", "(Paris)"]),
            ("かすみがうら市, 茨城県, 日本", ["茨城県", "（かすみがうら市）"]),
            ("和歌山県（東牟婁郡那智勝浦町）", ["和歌山県", "（東牟婁郡那智勝浦町）"])
        ]
        for (raw, expected) in cases {
            for name in ["なまえ", "写真と旅とコーヒーを愛する週末フォトグラファー"] {
                let plan = bandPlan(R.Credit(name: name, username: nil, location: raw, coords: nil, camera: nil, lens: "35mm",
                                             exposure: nil, aperture: nil, iso: nil, verified: true, proStyle: .iris, early: false,
                                             badge: nil))
                XCTAssertEqual(plan.place.map(\.text), expected, "\(raw) \(name) が切れた（\(plan.place.first?.size ?? 0)）")
                for line in plan.place { XCTAssertLessThanOrEqual(line.maxX, (plan.map?.minX ?? 0) - 24 + 0.5, "\(raw) \(line.text)") }
            }
        }
    }

    /// 字の下の線が `baseline` に来る（描き方の土台）。「H」の下端の画素で見る
    func testLinesAreDrawnOnTheBaseline() throws {
        for face in ShareCardLine.Face.allCases {
            let line = ShareCardLine(text: "H", face: face, size: 60, x: 20, baseline: 100, width: 60)
            let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 140), format: .unitScale).image { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 120, height: 140))
                R.draw(line, color: .white)
            }
            let cg = try XCTUnwrap(image.cgImage)
            let rgba = try RGBAPixels.of(cg)
            let lowest = (0..<cg.height).last { y in (0..<cg.width).contains { rgba[(y * cg.width + $0) * 4] > 128 } }
            XCTAssertEqual(try XCTUnwrap(lowest, "\(face) の字が描かれない"), 99, accuracy: 1, "\(face)")
        }
    }

    /// ロゴの字の大文字の高さの中心が、マークの中心にそろう（2026-11-04 owner「文字とアイコン中央がずれてる」）
    func testWordmarkCapHeightCenterMatchesMarkCenter() {
        let mark = ShareCardWordmark(right: 1008, baseline: 500, size: 39, measure: R.measure)
        let font = R.font(.serif, 39, for: ShareCardWordmark.text)
        XCTAssertEqual(500 - font.capHeight / 2, mark.mark.midY, accuracy: 1.5)
    }

    /// 日本の写真は、撮影地の文字の県を真鍮 75% で塗る（案A-3）。海外の写真・県名の無い文字は塗らない
    func testJapanCardFillsPrefectureNamedInPlace() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.95) { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let pin = try XCTUnwrap(SignatureShareCardRenderer.approximateShareCoordinate(
            Photo.Coords(lat: 35.41, lng: 138.86)))   // 山中湖 → 35.5, 139.0
        func card(_ place: String) async throws -> CGImage {
            let credit = SignatureShareCardRenderer.Credit(
                name: "Photographer", username: "photographer", location: place, coords: pin,
                camera: "Hasselblad X2D II 100C", lens: "XCD 35-100E", exposure: "1/100s",
                aperture: "f/4", iso: 50, verified: false, proStyle: nil, early: false, badge: nil)
            let rendered = await SignatureShareCardRenderer.render(source, credit: credit)
            let data = try XCTUnwrap(rendered)
            let image = try XCTUnwrap(UIImage(data: data))
            let attachment = XCTAttachment(image: image)
            attachment.name = "共有カード_\(place)"
            attachment.lifetime = .keepAlways
            add(attachment)
            return try XCTUnwrap(image.cgImage)
        }
        let japan = try XCTUnwrap(ShareCardMap.loadShapes(resource: "country-outlines")
            .first(where: { $0.n == "Japan" }))
        let focused = try XCTUnwrap(ShareCardMap.focus(japan, latitude: pin.latitude, longitude: pin.longitude))
        let layout = ShareCardMap.Layout(ratio: .portrait, photoAspect: 1.5)
        let mapPadding = ShareCardMap.Layout.mapPadding(true), mapHeight = layout.bandRect.height - mapPadding * 2
        let mapWidth = ShareCardMap.mapWidth(focused.bounds, maxWidth: ShareCardBandPlan.mapMaxWidth, height: mapHeight)
        let projection = ShareCardMap.Projection(bounds: focused.bounds, rect: CGRect(
            x: ShareCardBandPlan.right - mapWidth,
            y: layout.bandRect.minY + mapPadding, width: mapWidth, height: mapHeight))
        // 山梨県の中で、ピンの点から最も離れた所（点の半径 5 の外・光の輪の半径 12 の内側）。
        // 2026-11-04: 地図が黒い帯の中（200×146）になり縮尺が小さくなったので、固定の座標でなく、
        // 山梨県の輪の中の点を 0.05° 刻みで探し、ピンからの距離が最大の点を選ぶ
        let yamanashi = try XCTUnwrap(ShareCardMap.loadShapes(resource: "japan-prefectures")
            .first(where: { $0.n == "山梨県" }))
        let pinPoint = projection.point(longitude: pin.longitude, latitude: pin.latitude)
        var found: CGPoint?
        var foundDistance: CGFloat = 0
        for latStep in 0..<30 {
            for lonStep in 0..<30 {
                let lon = 138.1 + Double(lonStep) * 0.05, lat = 35.2 + Double(latStep) * 0.05
                // 県の端の画素は塗りが薄まるので、周り（約1画素）も県の中の点だけ
                let around: [(Double, Double)] = [(0, 0), (-0.08, 0), (0.08, 0), (0, -0.08), (0, 0.08)]
                let isInside = around.allSatisfy { step in
                    yamanashi.r.contains { ShareCardMap.ringContains($0, longitude: lon + step.0, latitude: lat + step.1) }
                }
                guard isInside else { continue }
                let candidate = projection.point(longitude: lon, latitude: lat)
                let distance = hypot(candidate.x - pinPoint.x, candidate.y - pinPoint.y)
                if distance > foundDistance, distance <= 11.5 { found = candidate; foundDistance = distance }
            }
        }
        XCTAssertGreaterThanOrEqual(foundDistance, 5.5, "山梨県の中に、点（半径 5）の外の所が無い（地図の縮尺を確かめる）")
        let probe = try XCTUnwrap(found)
        func red(_ image: CGImage) throws -> Int {
            try Int(RGBAPixels.pixel(image, Int(probe.x), Int(probe.y))[0])
        }
        let filledCard = try await card("山梨県（山中湖村）")
        let plainCard = try await card("Mount Fuji")
        let filled = try red(filledCard)
        let plain = try red(plainCard)
        // 県の端に近い点を見るので、縁の薄まり（アンチエイリアス）を見込んで、塗りあり／なしの差で比べる
        // （2026-11-04 Mac の実測: 塗りあり 96・塗りなしは光の輪だけで 60 未満）
        XCTAssertGreaterThan(filled, plain + 30, "山梨県が塗られていない（塗りあり \(filled)・なし \(plain)・\(probe)）")
        XCTAssertLessThan(plain, 60, "県名が無いのに塗っている")
    }

    func testOverseasCardRenders() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.95) { context in
                UIColor.darkGray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: "photographer",
            location: "Versailles, Île-de-France, フランス",
            coords: CLLocationCoordinate2D(latitude: 49.0, longitude: 2.0),
            camera: "Hasselblad X2D II 100C Medium Format Camera",
            lens: "Hasselblad XCD 35-100E f/2.8-4 Zoom Lens",
            exposure: "1/125s", aperture: "f/4", iso: 200,
            verified: false, proStyle: nil, early: false, badge: nil)
        for ratio in [SignatureShareCardRenderer.Ratio.portrait, .story, .square] {
            let rendered = await SignatureShareCardRenderer.render(source, credit: credit, ratio: ratio)
            let data = try XCTUnwrap(rendered)
            let image = try XCTUnwrap(UIImage(data: data))
            let attachment = XCTAttachment(image: image)
            attachment.name = "共有カード_フランス_\(ratio)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    func testMultiplePhotographerMarksRenderWithLongNameAcrossRatios() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.darkGray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Long Photographer Display Name", username: "long_photographer_username",
            location: "神奈川県（横浜市）", coords: nil,
            camera: "Hasselblad X2D II 100C", lens: "XCD 35-100E",
            exposure: "1/125s", aperture: "f/4", iso: 200,
            verified: true, proStyle: .plate, early: true, badge: nil)
        for (ratio, height) in [
            (SignatureShareCardRenderer.Ratio.portrait, CGFloat(1058)),
            (.square, CGFloat(1080)), (.story, CGFloat(1920))
        ] {
            let rendered = await SignatureShareCardRenderer.render(source, credit: credit, ratio: ratio)
            let data = try XCTUnwrap(rendered)
            let image = try XCTUnwrap(UIImage(data: data))
            XCTAssertEqual(image.size, CGSize(width: 1080, height: height))
        }
    }

    func testRegionalMapWithCoarsePinRendersAcrossAllRatios() async throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
            }
        let coords = SignatureShareCardRenderer.approximateShareCoordinate(
            Photo.Coords(lat: 35.6812, lng: 139.7671))
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: "photographer",
            location: "東京都（千代田区）", coords: coords,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil)
        for ratio in [SignatureShareCardRenderer.Ratio.portrait, .square, .story] {
            let result = await SignatureShareCardRenderer.render(photo, credit: credit, ratio: ratio)
            XCTAssertNotNil(result, "Regional map must render for \\(ratio)")
        }
    }

    func testShareMapRendersCoastalAndIslandLocationsInAllRatios() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 400, height: 400), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 400, height: 400))
            }
        let locations: [(String, Double, Double)] = [
            ("Tokyo", 35.6812, 139.7671),
            ("Venice", 45.4408, 12.3155),
            ("Okinawa", 26.2124, 127.6809),
            ("Sapporo", 43.0618, 141.3545)
        ]
        for (name, latitude, longitude) in locations {
            let coords = SignatureShareCardRenderer.approximateShareCoordinate(
                Photo.Coords(lat: latitude, lng: longitude))
            let credit = SignatureShareCardRenderer.Credit(
                name: "Photographer", username: nil, location: name,
                coords: coords, camera: nil, lens: nil, exposure: nil,
                aperture: nil, iso: nil, verified: false, proStyle: nil,
                early: false, badge: nil)
            for ratio in [SignatureShareCardRenderer.Ratio.portrait, .square, .story] {
                let result = await SignatureShareCardRenderer.render(source, credit: credit, ratio: ratio)
                XCTAssertNotNil(result, "\\(name) / \\(ratio) must export")
            }
        }
    }

    func testWorldwideMapExportAcrossAllRatios() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 300), format: .unitScale)
            .jpegData(withCompressionQuality: 0.8) { context in
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
            }
        // Include northern/southern hemispheres, islands, coastal cities and the dateline.
        let locations: [(String, Double, Double)] = [
            ("Helsinki", 60.17, 24.94),
            ("Oslo", 59.91, 10.75),
            ("Reykjavik", 64.15, -21.94),
            ("London", 51.51, -0.13),
            ("Cairo", 30.04, 31.24),
            ("Nairobi", -1.29, 36.82),
            ("Cape Town", -33.92, 18.42),
            ("Mumbai", 19.08, 72.88),
            ("Singapore", 1.35, 103.82),
            ("Manila", 14.60, 120.98),
            ("Jakarta", -6.21, 106.85),
            ("Sydney", -33.87, 151.21),
            ("Auckland", -36.85, 174.76),
            ("Suva", -18.14, 178.44),
            ("Fiji dateline", -16.5, 179.8),
            ("Chukotka", 66.0, -179.0),
            ("New York", 40.71, -74.01),
            ("Vancouver", 49.28, -123.12),
            ("Rio de Janeiro", -22.91, -43.20),
            ("Santiago", -33.45, -70.67)
        ]
        let jobs = locations.flatMap { location in
            [SignatureShareCardRenderer.Ratio.portrait, .square, .story].map { (location, $0) }
        }
        // 60枚の書き出しは互いに独立した CPU の仕事なので、CPU の数だけ同時に流す（`ConcurrentTestJobs`・札 #610）
        let rendered = try await ConcurrentTestJobs.map(jobs.count) { index in
            let ((name, latitude, longitude), ratio) = jobs[index]
            let credit = SignatureShareCardRenderer.Credit(
                name: "Photographer", username: nil, location: name,
                coords: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
                verified: false, proStyle: nil, early: false, badge: nil)
            return await SignatureShareCardRenderer.render(source, credit: credit, ratio: ratio)
        }
        for (((name, _, _), ratio), result) in zip(jobs, rendered) {
            let data = try XCTUnwrap(result, "\(name) / \(ratio) must export")
            XCTAssertNotNil(UIImage(data: data), "\(name) / \(ratio) must decode")
        }
    }

    func testStoryLandscapePhotoRendersWithoutInsetComposite() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 600), format: .unitScale)
            .jpegData(withCompressionQuality: 0.95) { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Photographer", username: nil, location: nil, coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil)
        let result = await SignatureShareCardRenderer.render(source, credit: credit, ratio: .story)
        let image = try XCTUnwrap(UIImage(data: try XCTUnwrap(result)))
        XCTAssertEqual(image.size, CGSize(width: 1080, height: 1920))
    }

    func testShareMapPinUsesCoarseCoordinateAndRejectsInvalidValues() {
        let original = Photo.Coords(lat: 35.6812, lng: 139.7671)
        let approximate = SignatureShareCardRenderer.approximateShareCoordinate(original)
        XCTAssertEqual(approximate?.latitude, 35.5)
        XCTAssertEqual(approximate?.longitude, 140.0)
        XCTAssertNil(SignatureShareCardRenderer.approximateShareCoordinate(nil))
        XCTAssertNil(SignatureShareCardRenderer.approximateShareCoordinate(
            Photo.Coords(lat: .nan, lng: 139)))
        XCTAssertNil(SignatureShareCardRenderer.approximateShareCoordinate(
            Photo.Coords(lat: 91, lng: 139)))
    }

    func testInvalidPhotoDataReturnsNil() async {
        let credit = SignatureShareCardRenderer.Credit(
            name: "Creator", username: nil, location: nil, coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil, verified: false, proStyle: nil,
            early: false, badge: nil)
        let result = await SignatureShareCardRenderer.render(
            Data("not a photo".utf8), credit: credit)
        XCTAssertNil(result)
    }

    func testAvatarImageCanBeRendered() async throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1000), format: .unitScale)
            .jpegData(withCompressionQuality: 0.9) { context in
                UIColor.gray.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 800, height: 1000))
            }
        let avatar = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 100), format: .unitScale)
            .pngData { context in
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
            }
        let credit = SignatureShareCardRenderer.Credit(
            name: "Creator", username: "creator", location: "Tokyo",
            coords: nil, camera: nil, lens: nil, exposure: nil,
            aperture: nil, iso: nil, verified: false, proStyle: nil,
            early: false, badge: nil)
        let rendered = await SignatureShareCardRenderer.render(
            photo, credit: credit, avatarData: avatar)
        XCTAssertNotNil(UIImage(data: try XCTUnwrap(rendered)))
    }


    // MARK: - 撮影情報が無いとき（2026-11-12）

    /// 描いたカードの、ある範囲の中でいちばん明るい赤の値（線があれば真鍮で明るくなる）
    private func maxRed(_ data: Data, in rect: CGRect) throws -> Int {
        let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
        let rgba = try RGBAPixels.of(XCTUnwrap(image.cropping(to: rect.integral)))
        return stride(from: 0, to: rgba.count, by: 4).map { Int(rgba[$0]) }.max() ?? 0
    }

    /// 描いたカードの、ある範囲の中でいちばん暗い赤の値（黒い帯が混じれば帯の地の 14 前後まで下がる）
    private func minRed(_ data: Data, in rect: CGRect) throws -> Int {
        let image = try XCTUnwrap(UIImage(data: data)?.cgImage)
        let rgba = try RGBAPixels.of(XCTUnwrap(image.cropping(to: rect.integral)))
        return stride(from: 0, to: rgba.count, by: 4).map { Int(rgba[$0]) }.min() ?? 0
    }

    /// 描いたカード（XCTUnwrap の autoclosure に await を入れられないので、いったん受けてから）
    private func renderCard(_ data: Data, credit: SignatureShareCardRenderer.Credit,
                            ratio: SignatureShareCardRenderer.Ratio,
                            style: SignatureShareCardRenderer.Style) async throws -> Data {
        let rendered = await SignatureShareCardRenderer.render(data, credit: credit, ratio: ratio, style: style)
        return try XCTUnwrap(rendered)
    }

    private func grayPhoto() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1000), format: .unitScale).jpegData(withCompressionQuality: 0.95) { context in
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 1000))
        }
    }

    private func credit(camera: String?, lens: String?, exposure: String?) -> SignatureShareCardRenderer.Credit {
        SignatureShareCardRenderer.Credit(
            name: "Creator", username: "creator", location: nil, coords: nil,
            camera: camera, lens: lens, exposure: exposure, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil)
    }

    /// 帯の型（4:5）: 撮影情報が無ければ、区切り線も縦の線も描かず、段が低い分だけ写真が伸びる。
    /// 1つだけなら縦の線は描かない。線は真鍮 45%（赤 ≈ 98）、段の地は赤 14
    func testBandCardDrawsNoInfoLinesWithoutExif() async throws {
        typealias L = ShareCardMap.Layout
        let threshold = 55
        let fullCredit = credit(camera: "Camera", lens: "35mm", exposure: "1/125s")
        let plan = bandPlan(fullCredit, map: .absent)
        let separator = CGRect(x: 124, y: (plan.separator?.y ?? 0) - 3, width: 200, height: 6)
        let dividers = plan.infoDividerXs.map { CGRect(x: $0 - 3, y: plan.infoCenterY - 13, width: 6, height: 26) }
        XCTAssertEqual(dividers.count, 2)

        let empty = try await renderCard(
            grayPhoto(), credit: credit(camera: nil, lens: " ", exposure: nil), ratio: .portrait, style: .band)
        let none = L(ratio: .portrait, hasShotInfo: false, photoAspect: 0.8)
        XCTAssertEqual(none.photoArea.maxY, 1154)
        // 段があった所（1068 → 1154）は写真（暗い灰色・赤 ≈ 85）で埋まる。黒い段（赤 14）が残っていれば最小が閾値を下回る
        let formerTop = plan.layout.photoArea.maxY + 2
        let formerBand = CGRect(x: none.photoRect.minX + 4, y: formerTop, width: none.photoRect.width - 8,
                                height: none.photoArea.maxY - formerTop - 4)
        XCTAssertGreaterThan(try minRed(empty, in: formerBand), threshold, "撮影情報が無いのに写真の下に黒い段が残った")
        // アイコンの下から段の下端までに線が無い
        let belowRow = CGRect(x: 72, y: none.bandRect.midY + 42, width: 936, height: 20)
        XCTAssertLessThan(try maxRed(empty, in: belowRow), threshold, "撮影情報が無いのに撮影者の下に線を描いた")

        let full = try await renderCard(grayPhoto(), credit: fullCredit, ratio: .portrait, style: .band)
        XCTAssertGreaterThan(try maxRed(full, in: separator), threshold, "撮影情報があるのに区切り線が無い")
        for (index, rect) in dividers.enumerated() {
            XCTAssertGreaterThan(try maxRed(full, in: rect), threshold, "撮影情報があるのに縦の線 \(index) が無い")
        }

        // カメラだけ: 区切り線は描き、字の右には何も描かない
        let cameraCredit = credit(camera: "Camera", lens: nil, exposure: nil)
        let cameraOnly = try await renderCard(grayPhoto(), credit: cameraCredit, ratio: .portrait, style: .band)
        XCTAssertGreaterThan(try maxRed(cameraOnly, in: separator), threshold)
        let end = try XCTUnwrap(bandPlan(cameraCredit, map: .absent).info.first?.line.maxX)
        let right = CGRect(x: end + 4, y: plan.infoCenterY - 16, width: 970 - end, height: 32)
        XCTAssertLessThan(try maxRed(cameraOnly, in: right), threshold, "1つだけなのに縦の線を描いた")
    }
}

#endif
