import UIKit
import MapKit
import ImageIO

/// SNS向けの1枚画像。写真と帰属情報を画素に焼き込み、元画像のEXIFを引き継がない。
/// デザイン: docs/design/ios-artifact/DesignSystem.dc.html（黒塗りの真鍮）
enum SignatureShareCardRenderer {
    enum Ratio: Double {
        case portrait = 0.8
        case story = 0.5625
        case square = 1
    }

    /// カードの型（2026-11-05 owner「ユーザが選べるように」）。
    /// 2026-12-29: 13 から 5 に減らした（owner 承認）。消した型の `rawValue` を覚えている端末は帯になる（`ShareCardStyleChoice.style`）
    enum Style: String, CaseIterable {
        /// 写真の下に黒い帯（既定）
        case band
        /// 白い紙の焼き増し。白いフチと下の広いフチに墨の字
        case printed
        /// 写真から取った淡い色の地に写真を切らずに置き、濃い色の字で撮影地と日付（`PhotoColorCard`）
        case photoColor
        /// 35mm のフィルムの1コマ。撮影値を等幅数字で主役に（`ShareCardMap.FilmLayout`）
        case film
        /// 写真を切らずに置き（切れる量 8% 以下なら全面）、題・撮影地と日付・撮影の値・Vol. を余白に（`MagazineCard`）
        case magazine
    }

    struct Credit {
        let name: String
        let username: String?
        let location: String?
        let coords: CLLocationCoordinate2D?
        let camera: String?
        let lens: String?
        let exposure: String?
        let aperture: String?
        let iso: Int?
        let verified: Bool
        let proStyle: ProMarkStyle?
        let early: Bool
        let badge: EarnedBadge?
        /// 撮影地の2行（大きい単位／（小さい単位））。無ければ `location` から分ける
        /// （`LocationMatch.shareCardPlace`・2026-11-04 owner）
        var place: LocationMatch.ShareCardPlace? = nil
        /// 撮った日（`TripBook.day(of:)`・その日の UTC 0 時）。日付を描く型（写真の色・雑誌）の日付。分からなければ nil
        var takenDay: Date? = nil
        /// 撮った日を絵に出すか（共有画面の「日付」の入切・`ShareCardDateChoice`）。切ると日付を出さない
        var showsDate: Bool = true
        /// 投稿の題（雑誌の型の題・2026-11-18）。無ければ撮影地を題にする
        var title: String? = nil
        /// 写真の id（雑誌の型の Vol. の番号を数えるため・絵には描かない）
        var photoId: String? = nil
        /// 自分の何番目の投稿か（雑誌の型の「Vol.」・`MagazineCard.volume`）。分からなければ nil（出さない）
        var volume: Int? = nil

        var placeLines: [String] {
            (place ?? LocationMatch.shareCardPlace(location))?.lines ?? []
        }

        /// 地図を描く型（帯）がピンを打つ点。無ければ地図を出さない。
        /// 座標のある写真は今までどおり約50km単位に丸めた `coords`。座標の無い写真は、カードに出す撮影地の文字から
        /// 市区町村か都道府県の代表点（`shareMapPoint`）。
        /// 投稿の共有カードには場所の細かさの選びが無く、撮影地の2行目（市区町村）をいつも出すので、市まで引く
        var mapCoordinate: CLLocationCoordinate2D? { mapCoordinate(offices: MunicipalOffices.bundled) }

        /// `mapCoordinate` の中身。表を渡せるのは試験のため（Linux の `swift test` には同梱の表が無い）
        func mapCoordinate(offices: [MunicipalOffices.Entry]) -> CLLocationCoordinate2D? {
            coords ?? SignatureShareCardRenderer.shareMapPoint(place: place ?? LocationMatch.shareCardPlace(location),
                                                               location: location, cityLevel: true, offices: offices)
        }
    }

    /// 座標の無い写真の地図の点（2026-11-19 owner「位置情報が無い写真でも、撮影地の名前（県など）が分かるなら地図を出してほしい」
    /// 「金沢市, 石川県なら金沢市にピン」）。
    ///
    /// 2026-11-19 判断:
    /// - 県は**カードに出す撮影地の文字**（2行の `place` と `location`）から `ShareCardMap.cardPrefecture(in:)` で引く
    ///   （地図の塗る県と同じ引き方・和文の「金沢市, 石川県」も英文の "Kanazawa, Ishikawa Prefecture, Japan" も取れる）。
    ///   （取れなければ区切りの無い和文の住所から。地図の塗る県と同じ引き方）
    /// - 市区町村は、カードに出す撮影地の2行目（`place.secondary`。県が1行目に無い形では1行目）。
    ///   `cityLevel`（市まで出す選び）のときだけ、その市区町村の代表点＝役所・役場の位置（`MunicipalOffices`・同梱の表）。
    ///   同じ名前の市区町村は県と組み合わせて引き、県が分からず名前が重なるときは引かない。英語の市名（"Kanazawa"）は表に無いので県まで
    /// - 市区町村が引けなければ県の代表点＝都道府県庁のおおよその位置（`PassExchange.prefectureOffices` の表を使い回す）。
    ///   北海道のような広い県でも代表点1つ
    /// - **代表点はぼかさない**（座標のある写真の `approximateShareCoordinate` を通さない）。役所・県庁の位置はそれ自体が
    ///   その市・県を表す粗い点で、写真を撮った所ではない。約50kmに丸めると、小さい市では隣の市や海の上に動き、
    ///   県の境の近くの市では隣の県に入って塗る県と食い違う
    /// - 選んだ細かさより細かい場所は出さない（県までなら県の代表点・市までなら市の代表点）
    /// - 海外・県も市も分からない・撮影地が無い（出さない）ときは nil（地図を出さない）
    static func shareMapPoint(place: LocationMatch.ShareCardPlace?, location: String?, cityLevel: Bool,
                              offices: [MunicipalOffices.Entry] = MunicipalOffices.bundled) -> CLLocationCoordinate2D? {
        let text = ((place?.lines ?? []) + [location ?? ""]).filter { !$0.isEmpty }.joined(separator: ", ")
        guard !text.isEmpty else { return nil }
        // 県は塗りと同じ引き方（`ShareCardMap.cardPrefecture`・区切りの無い和文の住所も取る）
        let prefecture = ShareCardMap.cardPrefecture(in: text)
        if cityLevel, let place {
            let city = RegionList.prefectures.contains(place.primary) ? place.secondary : (place.secondary ?? place.primary)
            if let city, let office = MunicipalOffices.office(named: city, prefecture: prefecture, among: offices) {
                return CLLocationCoordinate2D(latitude: office.lat, longitude: office.lng)
            }
        }
        guard let prefecture, let office = PassExchange.prefectureOffices[prefecture] else { return nil }
        return CLLocationCoordinate2D(latitude: office.lat, longitude: office.lng)
    }

    /// SNSでは撮影地点をそのまま描かず、約50km単位の概略ピンにする。
    /// 位置が不正な場合は地図を表示しない。
    static func approximateShareCoordinate(_ coords: Photo.Coords?) -> CLLocationCoordinate2D? {
        guard let coords, coords.lat.isFinite, coords.lng.isFinite,
              (-90...90).contains(coords.lat), (-180...180).contains(coords.lng) else { return nil }
        let step = 0.5
        return CLLocationCoordinate2D(
            latitude: (coords.lat / step).rounded() * step,
            longitude: (coords.lng / step).rounded() * step)
    }

    static let surface = UIColor(red: 14/255, green: 14/255, blue: 15/255, alpha: 1)
    static let brass = UIColor(red: 201/255, green: 166/255, blue: 107/255, alpha: 1)
    static let secondary = UIColor(red: 184/255, green: 184/255, blue: 184/255, alpha: 1)

    #if os(Linux)
    // LinuxのSDK模型にはCoreGraphics/MapKit描画APIがない。実描画はiOSのXcodeで検証する。
    static func render(_ data: Data, credit: Credit, ratio: Ratio = .portrait, style: Style = .band, avatarData: Data? = nil) async -> Data? { nil }
    #else
    static func render(_ data: Data, credit: Credit, ratio: Ratio = .portrait, style: Style = .band, avatarData: Data? = nil) async -> Data? {
        // 1080px幅のSNSカードに原本の全画素を展開しない。
        // 画質の余裕を持たせて最大3072pxへ縮小デコードし、失敗時は従来方式へ戻す。
        let photo: UIImage?
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3072,
                kCGImageSourceShouldCacheImmediately: true
            ]
            if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                photo = UIImage(cgImage: thumbnail)
            } else {
                photo = UIImage(data: data)
            }
        } else {
            photo = UIImage(data: data)
        }
        guard let photo, photo.size.width > 0, photo.size.height > 0 else { return nil }
        switch style {
        case .printed: return renderPrint(photo: photo, credit: credit, ratio: ratio)
        case .photoColor: return PhotoColorCardRenderer.render(photo: photo, texts: PhotoColorCard.texts(for: credit),
                                                               frame: .post(ratio))
        case .film: return renderFilm(photo: photo, credit: credit, ratio: ratio)
        case .magazine: return MagazineCardRenderer.render(photo: photo, texts: MagazineCard.texts(for: credit),
                                                           frame: .post(ratio))
        case .band: break   // 帯の型
        }
        return renderBand(photo: photo, credit: credit, ratio: ratio, avatarData: avatarData)
    }

    // MARK: - 帯

    /// 帯の型。上にロゴと一文、大きな写真、下の段に撮影者・撮影地・輪郭地図・撮影情報、真鍮の額縁。
    /// 寸法は `ShareCardMap.Layout`、字と記号の置き場は `ShareCardBandPlan`
    private static func renderBand(photo: UIImage, credit: Credit, ratio: Ratio, avatarData: Data?) -> Data? {
        typealias L = ShareCardMap.Layout
        // 地図は概略位置の周りの輪郭だけ（道路・施設名は描画しない）。塗る県は、撮影地の1行目（県）と元の文字の両方から引く
        let pin = credit.mapCoordinate.flatMap { CountryOutline.isValid($0) ? $0 : nil }
        let outline = pin.flatMap { CountryOutline.outline(at: $0, place: (credit.placeLines + [credit.location ?? ""])
            .joined(separator: ", ")) }
        let slot: ShareCardBandPlan.MapSlot = pin == nil ? .absent : outline.map { .shape($0.bounds) } ?? .unknown
        let plan = ShareCardBandPlan(credit: credit, ratio: ratio, map: slot, measure: measure)
        let layout = plan.layout
        let size = CGSize(width: L.width, height: layout.height)
        return canvas(size).jpegData(withCompressionQuality: 0.93) { context in
            let cg = context.cgContext
            // JPEG の画像境界をそのままカード境界とする（角丸で切り抜くと四隅に黒い余白が焼き込まれる）
            UIColor.black.setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            drawPhotoFill(photo, in: layout.photoRect, context: cg)
            surface.setFill()
            cg.fill(layout.bandRect)

            // 線（真鍮 45% の1種類）
            func rule(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
                guard ShareCardProbe.drawsContent else { return }
                cg.setStrokeColor(brass.withAlphaComponent(L.lineAlpha).cgColor)
                cg.setLineWidth(L.lineWidth)
                cg.move(to: CGPoint(x: x0, y: y0))
                cg.addLine(to: CGPoint(x: x1, y: y1))
                cg.strokePath()
            }

            // 上の帯
            drawMark(in: plan.markRect, color: .white)
            draw(plan.wordmark, color: .white)
            rule(L.width / 2, layout.headerCenterY - 29, L.width / 2, layout.headerCenterY + 28)
            draw(plan.tagline, color: .white)
            draw(plan.address, color: brass)

            // 撮影者
            drawAvatar(avatarData, in: plan.avatar, initial: plan.initial, context: cg)
            draw(plan.name, color: .white)
            if let marks = plan.marks { drawNameMarks(credit, at: marks) }
            if let username = plan.username { draw(username, color: secondary) }
            // 撮影地
            if let x = plan.rowDividerX { rule(x, plan.avatar.minY, x, plan.avatar.maxY) }
            if let rect = plan.pin { drawSymbol("mappin.circle", in: rect, color: brass) }
            for line in plan.place { draw(line, color: .white) }
            // 地図
            if let rect = plan.map, let pin { CountryOutline.draw(outline, pin: pin, in: rect, color: brass, context: cg) }
            // 区切り線と撮影情報
            if let end = plan.separator { rule(ShareCardBandPlan.left, end.y, end.x, end.y) }
            for item in plan.info {
                drawSymbol(item.symbol, in: item.symbolRect, color: brass)
                draw(item.line, color: .white)
            }
            for x in plan.infoDividerXs {
                rule(x, plan.infoCenterY - ShareCardBandPlan.infoDividerHalf, x, plan.infoCenterY + ShareCardBandPlan.infoDividerHalf)
            }

            // 真鍮の額縁（端から 12 内側・3px）。SNS 側で端が切り取られても線が消えにくい
            let inset = L.frameInset + L.frameWidth / 2
            cg.setStrokeColor(brass.withAlphaComponent(0.9).cgColor)
            cg.setLineWidth(L.frameWidth)
            cg.stroke(CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset))
        }
    }

    /// 撮影者のアイコン（真鍮の輪）。絵が無ければ名前の頭の1字
    private static func drawAvatar(_ data: Data?, in rect: CGRect, initial: ShareCardLine, context cg: CGContext) {
        let image = data.flatMap(UIImage.init(data:))
        if ShareCardProbe.note(.avatar, rect: rect, color: brass) {
            if let image {
                cg.saveGState()
                cg.addEllipse(in: rect)
                cg.clip()
                drawPhotoFill(image, in: rect, context: cg)
                cg.restoreGState()
            } else {
                cg.setFillColor(brass.withAlphaComponent(0.15).cgColor)
                cg.fillEllipse(in: rect)
            }
            cg.setStrokeColor(brass.cgColor)
            cg.setLineWidth(2)
            cg.strokeEllipse(in: rect)
        }
        if image == nil { draw(initial, color: .white) }
    }

    // Natural Earth admin-0 countries由来の輪郭をJSONとして同梱する。
    // 解像度は同梱リソースに依存し、ここでは固定しない。
    enum CountryOutline {
        typealias Shape = ShareCardMap.Shape
        static let shapes: [Shape] = ShareCardMap.loadShapes(resource: "country-outlines")
        /// 日本の47都道府県（Tools/generate-japan-prefectures.py）。日本の写真で撮った県を塗る
        static let prefectures: [Shape] = ShareCardMap.loadShapes(resource: "japan-prefectures")

        static func contains(_ point: CLLocationCoordinate2D, ring: [[Double]]) -> Bool {
            guard ring.count >= 3 else { return false }
            // Unwrap each segment around the query longitude. A polygon that
            // crosses ±180° must not become a 360-degree-wide polygon.
            var vertices: [(x: Double, y: Double)] = []
            vertices.reserveCapacity(ring.count)
            for vertex in ring where vertex.count == 2 {
                let longitude = vertex[0]
                let x: Double
                if let previous = vertices.last {
                    x = longitude + 360 * round((previous.x - longitude) / 360)
                } else {
                    x = longitude + 360 * round((point.longitude - longitude) / 360)
                }
                vertices.append((x, vertex[1]))
            }
            guard vertices.count >= 3 else { return false }
            var west = Double.infinity
            var east = -Double.infinity
            var south = Double.infinity
            var north = -Double.infinity
            for vertex in vertices {
                west = min(west, vertex.x)
                east = max(east, vertex.x)
                south = min(south, vertex.y)
                north = max(north, vertex.y)
            }
            let queryLongitude = point.longitude +
                360 * round(((west + east) / 2 - point.longitude) / 360)
            guard (west...east).contains(queryLongitude),
                  (south...north).contains(point.latitude) else { return false }
            var inside = false
            var previous = vertices.count - 1
            for index in vertices.indices {
                let a = vertices[index], b = vertices[previous]
                if (a.y > point.latitude) != (b.y > point.latitude) {
                    let intersection = (b.x - a.x) *
                        (point.latitude - a.y) / (b.y - a.y) + a.x
                    if queryLongitude < intersection { inside.toggle() }
                }
                previous = index
            }
            return inside
        }

        static func find(at coordinate: CLLocationCoordinate2D) -> Shape? {
            guard coordinate.latitude.isFinite, coordinate.longitude.isFinite,
                  (-90...90).contains(coordinate.latitude),
                  (-180...180).contains(coordinate.longitude) else { return nil }
            return shapes.first { shape in
                // Match the renderer's even-odd fill: holes are water, not land.
                shape.r.reduce(false) { inside, ring in
                    inside != contains(coordinate, ring: ring)
                }
            }
        }

        /// Use the complete country silhouette. If coarse coordinates land just offshore,
        /// use the nearest country within a conservative geographic threshold.
        static func shapeForDisplay(at pin: CLLocationCoordinate2D) -> Shape? {
            if let contained = find(at: pin) { return contained }
            let longitudeWeight = max(0.2, cos(pin.latitude * .pi / 180))
            var closest: Shape?
            var bestDistance = Double.greatestFiniteMagnitude
            for shape in shapes {
                for ring in shape.r {
                    for point in ring where point.count == 2 {
                        let dx = (point[0] - pin.longitude) * longitudeWeight
                        let dy = point[1] - pin.latitude
                        let distance = dx * dx + dy * dy
                        if distance < bestDistance {
                            bestDistance = distance
                            closest = shape
                        }
                    }
                }
            }
            // 0.5-degree rounding can move a coastal pin offshore; never infer
            // a distant country for a point in open water.
            return bestDistance <= 0.15 * 0.15 ? closest : nil
        }

        static func isValid(_ pin: CLLocationCoordinate2D) -> Bool {
            pin.latitude.isFinite && pin.longitude.isFinite
                && (-90...90).contains(pin.latitude) && (-180...180).contains(pin.longitude)
        }

        /// 地図に描く輪郭（撮った場所の側へ開いた国の輪・収める範囲・塗る県）
        struct Outline {
            let rings: [[[Double]]]
            let bounds: ShareCardMap.Bounds
            let prefecture: Shape?
        }

        /// その場所の国の輪郭。小さな島や海の上など、輪郭の表に無い所は nil
        static func outline(at pin: CLLocationCoordinate2D, place: String?) -> Outline? {
            // 国の全体ではなく、撮った場所の島と一番大きい陸から 60km 以内でつながる島だけを枠に収める
            // （`ShareCardMap.focusRingIndices`）。経度は撮った場所の側へ開く（±180° をまたぐ国が 360° 幅にならない）
            guard let shape = shapeForDisplay(at: pin),
                  let focused = ShareCardMap.focus(shape, latitude: pin.latitude, longitude: pin.longitude) else { return nil }
            // 日本だけ、撮影地の文字の県を塗る（海外は国の輪郭だけ）
            let prefecture = shape.n == "Japan"
                ? ShareCardMap.fillShape(place: place, among: prefectures,
                                         latitude: pin.latitude, longitude: pin.longitude)
                : nil
            return Outline(rings: focused.rings, bounds: focused.bounds, prefecture: prefecture)
        }

        /// 地図を描く。輪郭が無ければ目盛りと点（地図の所を空のままにしない）
        static func draw(_ outline: Outline?, pin: CLLocationCoordinate2D, in rect: CGRect, color: UIColor,
                         context: CGContext) {
            guard ShareCardProbe.note(.map, rect: rect, color: color) else { return }
            guard let outline else {
                SignatureShareCardRenderer.drawLocationFallback(in: rect, color: color, context: context)
                return
            }
            // 収めた範囲の外の島も同じ国なら描く（枠で切れるだけ）
            let prefecture = outline.prefecture
            let rings = outline.rings
            let projection = ShareCardMap.Projection(bounds: outline.bounds, rect: rect)
            func project(_ p: [Double]) -> CGPoint {
                projection.point(longitude: p[0], latitude: p[1])
            }
            context.saveGState()
            context.clip(to: rect)
            context.setShouldAntialias(true)
            context.setAllowsAntialiasing(true)
            context.setLineJoin(.round)
            context.setLineCap(.round)
            // Reference card: a fine gold country silhouette with a single
            // restrained luminous location dot. Avoid thick strokes at 195x128.
            context.beginPath()
            for ring in rings where ring.count >= 3 {
                context.move(to: project(ring[0]))
                for point in ring.dropFirst() where point.count == 2 {
                    context.addLine(to: project(point))
                }
                context.closePath()
            }
            if let silhouette = context.path {
                context.addPath(silhouette)
                context.setFillColor(color.withAlphaComponent(0.045).cgColor)
                context.drawPath(using: .eoFill)
                // 撮った県を真鍮 75% で塗る（板 MapA3）。輪郭の線はその上に引く
                if let prefecture {
                    context.beginPath()
                    for ring in ShareCardMap.unwrap(prefecture.r, aroundLongitude: pin.longitude)
                    where ring.count >= 3 {
                        context.move(to: project(ring[0]))
                        for point in ring.dropFirst() where point.count == 2 {
                            context.addLine(to: project(point))
                        }
                        context.closePath()
                    }
                    context.setFillColor(color.withAlphaComponent(0.75).cgColor)
                    context.drawPath(using: .eoFill)
                }
                // Subtle halo and crisp hairline keep small islands legible.
                context.addPath(silhouette)
                context.setStrokeColor(color.withAlphaComponent(0.22).cgColor)
                context.setLineWidth(2.1)
                context.strokePath()
                context.addPath(silhouette)
                context.setStrokeColor(color.withAlphaComponent(0.94).cgColor)
                context.setLineWidth(0.95)
                context.strokePath()
            }
            // 点と光の輪は枠で切らない（形の幅に詰めた枠では、端の県の点が欠ける）
            context.restoreGState()
            let center = project([pin.longitude, pin.latitude])
            // The point should glow gently rather than obscure nearby coastline.
            // 2026-11-04 owner「地図の点もうちょい大きくていい」: 点は半径 4・光の輪は半径 10。
            // 地図が黒い帯の中（200×146）になって縮尺が小さくなったので、以前の 8/18 では県の塗りが点に隠れた。
            // 約50km に丸めた位置なので、輪を点より大きく取り「この辺り」と見せる
            // 2026-11-05 owner「地図の点少し小さい」: 地図が 236×244 に広がって点が相対的に小さく見えたので、
            // 点は半径 4 → 6、光の輪は半径 10 → 14
            context.setFillColor(color.withAlphaComponent(0.22).cgColor)
            context.fillEllipse(in: CGRect(x: center.x - 14, y: center.y - 14,
                                           width: 28, height: 28))
            context.setFillColor(color.withAlphaComponent(0.95).cgColor)
            context.fillEllipse(in: CGRect(x: center.x - 6, y: center.y - 6,
                                           width: 12, height: 12))
        }
    }

    private static func drawLocationFallback(in rect: CGRect, color: UIColor, context: CGContext) {
        context.saveGState()
        context.clip(to: rect)
        context.setStrokeColor(color.withAlphaComponent(0.32).cgColor)
        context.setLineWidth(1)
        for fraction in [CGFloat(0.25), 0.5, 0.75] {
            let x = rect.minX + rect.width * fraction
            let y = rect.minY + rect.height * fraction
            context.move(to: CGPoint(x: x, y: rect.minY + 8))
            context.addLine(to: CGPoint(x: x, y: rect.maxY - 8))
            context.move(to: CGPoint(x: rect.minX + 8, y: y))
            context.addLine(to: CGPoint(x: rect.maxX - 8, y: y))
        }
        context.strokePath()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26))
        context.restoreGState()
    }

    /// 名前の横の印の色。黒地の上は真鍮、白い紙の上（プリント型）は墨（真鍮は黒地の上だけ・2026-11-14）
    struct MarkPalette {
        let gold: UIColor
        let inner: UIColor
        let plateFill: UIColor
        static let onBlack = MarkPalette(gold: brass, inner: UIColor(red: 26/255, green: 20/255, blue: 10/255, alpha: 1),
                                         plateFill: UIColor(red: 12/255, green: 12/255, blue: 13/255, alpha: 1))
        static let onPaper = MarkPalette(gold: UIColor(red: 7/255, green: 9/255, blue: 10/255, alpha: 1),
                                         inner: UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1),
                                         plateFill: UIColor(red: 240/255, green: 240/255, blue: 240/255, alpha: 1))
    }

    /// 既存の ProMarkGeometry / EarlyMemberMarkGeometry を使い、画面と同じ輪郭を描く。
    static func drawNameMarks(_ credit: Credit, at origin: CGPoint, palette: MarkPalette = .onBlack) {
        guard credit.markCount > 0 else { return }
        let width = credit.marksWidth - 3
        guard ShareCardProbe.note(.marks, rect: CGRect(x: origin.x, y: origin.y - 2, width: width, height: 30),
                                  color: palette.gold) else { return }
        var x = origin.x
        func advance(_ width: CGFloat = 30) { x += width }
        if credit.verified {
            // VerifiedBadge と同じ2色の封印（チェック＝墨、封印＝真鍮）。
            // 単色 SF Symbol では公式マークの意匠が失われる。
            let palette = UIImage.SymbolConfiguration(pointSize: 25, weight: .regular)
                .applying(UIImage.SymbolConfiguration(paletteColors: [palette.inner, palette.gold]))
            if let symbol = UIImage(systemName: "checkmark.seal.fill", withConfiguration: palette) {
                symbol.draw(in: CGRect(x: x, y: origin.y, width: 27, height: 27))
            }
            advance()
        }
        if let style = credit.proStyle {
            let rect = CGRect(x: x, y: origin.y, width: style == .plate ? 43 : 27, height: 27)
            drawProMark(style, in: rect, palette: palette)
            advance(style == .plate ? 46 : 30)
        }
        if credit.early {
            let rect = CGRect(x: x, y: origin.y, width: 27, height: 27)
            let shield = EarlyMemberMarkShape(part: .shield).path(in: rect)
            let star = EarlyMemberMarkShape(part: .star).path(in: rect)
            palette.gold.setFill()
            UIBezierPath(cgPath: shield.cgPath).fill()
            palette.inner.setFill()
            UIBezierPath(cgPath: star.cgPath).fill()
            advance()
        }
        if let badge = credit.badge, BadgeCatalog.isKnown(badge.key),
           let image = MedalArt.image(BadgeCatalog.nameSideImage(badge.key, tier: badge.tier)) {
            image.draw(in: CGRect(x: x, y: origin.y - 2, width: 30, height: 30))
        }
    }

    private static func drawProMark(_ style: ProMarkStyle, in rect: CGRect, palette: MarkPalette) {
        let gold = palette.gold
        let ink = palette.inner
        if style == .plate {
            let pill = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 3), cornerRadius: 10)
            palette.plateFill.setFill()
            pill.fill()
            gold.setStroke()
            pill.lineWidth = 1.8
            pill.stroke()
            let font = UIFont.systemFont(ofSize: 13, weight: .heavy)
            let label = "PRO" as NSString
            let size = label.size(withAttributes: [.font: font])
            label.draw(at: CGPoint(x: rect.midX - size.width / 2,
                                   y: rect.midY - size.height / 2),
                       withAttributes: [.font: font, .foregroundColor: gold])
            return
        }
        let k = min(rect.width, rect.height) / 24
        let ox = rect.midX - 12 * k, oy = rect.midY - 12 * k
        func point(_ p: CGPoint) -> CGPoint {
            CGPoint(x: ox + p.x * k, y: oy + p.y * k)
        }
        let disc = CGRect(x: ox + 0.8 * k, y: oy + 0.8 * k,
                          width: 22.4 * k, height: 22.4 * k)
        gold.setFill()
        UIBezierPath(ovalIn: disc).fill()
        let aperture = ProMarkGeometry.aperture(small: false)
        ink.setStroke()
        for (start, end) in zip(aperture, ProMarkGeometry.bladeEnds) {
            let line = UIBezierPath()
            line.move(to: point(start))
            line.addLine(to: point(end))
            line.lineWidth = 1.05 * k
            line.stroke()
        }
        let hole = UIBezierPath()
        if let first = aperture.first {
            hole.move(to: point(first))
            for p in aperture.dropFirst() { hole.addLine(to: point(p)) }
            hole.close()
            ink.setFill()
            hole.fill()
        }
    }

    /// SF Symbols の記号を、正方形の枠の真ん中に縦横比のまま描く
    static func drawSymbol(_ name: String, in rect: CGRect, color: UIColor) {
        let size = rect.width
        let config = UIImage.SymbolConfiguration(pointSize: size, weight: .regular)
        guard let symbol = UIImage(systemName: name, withConfiguration: config)?
            .withTintColor(color, renderingMode: .alwaysOriginal) else { return }
        // SF Symbols have different intrinsic aspect ratios (e.g. camera is wider
        // than it is tall). Fit the symbol inside the square slot without stretching.
        let intrinsicSize = symbol.size
        guard intrinsicSize.width > 0, intrinsicSize.height > 0 else { return }
        let scale = min(size / intrinsicSize.width, size / intrinsicSize.height)
        let fittedSize = CGSize(width: intrinsicSize.width * scale,
                                height: intrinsicSize.height * scale)
        let fittedOrigin = CGPoint(x: rect.minX + (size - fittedSize.width) / 2,
                                   y: rect.minY + (size - fittedSize.height) / 2)
        guard ShareCardProbe.note(.symbol, name, rect: CGRect(origin: fittedOrigin, size: fittedSize),
                                  color: color) else { return }
        symbol.draw(in: CGRect(origin: fittedOrigin, size: fittedSize))
    }

    // MARK: - 字

    /// 書体。明朝は、同梱の書体に `text` の字が全部あるときだけ同梱のもの（`JPFont.mincho`）
    static func font(_ face: ShareCardLine.Face, _ size: CGFloat, for text: String) -> UIFont {
        func serif(_ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            return base.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? base
        }
        switch face {
        case .sans: return UIFont.systemFont(ofSize: size, weight: .regular)
        case .sansSemibold: return UIFont.systemFont(ofSize: size, weight: .semibold)
        case .sansItalic: return UIFont.italicSystemFont(ofSize: size)
        case .digits: return UIFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        case .digitsMedium: return UIFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        case .digitsSemibold: return UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        case .serif: return serif(.regular)
        case .serifBold: return serif(.bold)
        case .mincho: return JPFont.mincho(size, for: text)
        }
    }

    /// 本物の書体で測った字の幅（`ShareCardLine.Measure`）
    static func measure(_ text: String, _ face: ShareCardLine.Face, _ size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font(face, size, for: text)]).width)
    }

    /// 字1本を描き、点検（`ShareCardProbe`）に枠と色を記録する
    static func draw(_ line: ShareCardLine, color: UIColor) {
        guard ShareCardProbe.note(.text, line.text, rect: line.box, color: color, fontSize: line.size,
                                  truncated: line.truncated) else { return }
        drawGlyphs(line, font: font(line.face, line.size, for: line.text), color: color)
    }

    /// 字の下の線を `baseline` に合わせて描く。縮める・切るのは置き場を決めるとき（`ShareCardLine.fit`）に済んでいる
    static func drawGlyphs(_ line: ShareCardLine, font: UIFont, color: UIColor, dx: CGFloat = 0) {
        (line.text as NSString).draw(at: CGPoint(x: line.x + dx, y: line.baseline - font.ascender),
                                     withAttributes: [.font: font, .foregroundColor: color, .kern: line.kern * line.size])
    }

    /// ロゴのマーク
    static func drawMark(in rect: CGRect, color: UIColor) {
        guard ShareCardProbe.note(.logo, "BrandMark", rect: rect, color: color),
              let mark = UIImage(named: "BrandMark")?.withRenderingMode(.alwaysTemplate) else { return }
        mark.withTintColor(color).draw(in: rect)
    }

    /// ロゴのマークと字
    static func draw(_ wordmark: ShareCardWordmark, color: UIColor) {
        drawMark(in: wordmark.mark, color: color)
        draw(wordmark.line, color: color)
    }

    /// 撮影者の名前と印
    static func draw(_ name: ShareCardNameLine, of credit: Credit, color: UIColor, palette: MarkPalette = .onBlack) {
        draw(name.name, color: color)
        if let marks = name.marks { drawNameMarks(credit, at: marks, palette: palette) }
    }
    #endif
}
