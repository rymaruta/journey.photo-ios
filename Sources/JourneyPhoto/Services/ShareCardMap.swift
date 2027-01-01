import Foundation

/// SNS 共有カード（`SignatureShareCardRenderer`）の帯の型の寸法と、地図の計算。
///
/// 描く処理（CoreGraphics）から切り出し、Linux でも枠の寸法・残す島・塗る県を試せるようにした。
/// - 国の全体ではなく「撮った場所の島」と「一番大きい陸」から 60km 以内でつながる島だけを収める
/// - 日本の写真は、撮影地の文字の県を真鍮 75% で塗る
enum ShareCardMap {
    /// Natural Earth 由来の輪郭（国: `country-outlines.json`、県: `japan-prefectures.json`）。
    /// `r` は輪の並び、輪は `[経度, 緯度]` の並び。
    struct Shape: Decodable {
        let n: String
        let r: [[[Double]]]
    }

    struct Bounds: Equatable {
        var west: Double
        var east: Double
        var south: Double
        var north: Double

        init(west: Double, east: Double, south: Double, north: Double) {
            self.west = west; self.east = east; self.south = south; self.north = north
        }

        init?(_ rings: [[[Double]]]) {
            var west = Double.infinity, east = -Double.infinity
            var south = Double.infinity, north = -Double.infinity
            for ring in rings {
                for point in ring where point.count == 2 {
                    west = min(west, point[0]); east = max(east, point[0])
                    south = min(south, point[1]); north = max(north, point[1])
                }
            }
            guard west.isFinite, south.isFinite else { return nil }
            self.init(west: west, east: east, south: south, north: north)
        }

        func contains(longitude: Double, latitude: Double, margin: Double = 0) -> Bool {
            (west - margin...east + margin).contains(longitude)
                && (south - margin...north + margin).contains(latitude)
        }
    }

    // MARK: - 枠の寸法

    /// 帯の型の寸法。字と記号の置き場は `ShareCardBandPlan`（描画とテストが同じ数を使う）。決まり:
    /// - **写真を切らない（2026-12-31 owner「横も縦も対応」）。** 横長は写真に合わせてカードを低くし、縦長は写真を全部入れて
    ///   左右を段と同じ黒にする。8% までの切れで枠いっぱいに届くとき（正方形に近い写真）だけ、枠いっぱいに広げる
    /// - 9:16 と 1:1 は画像の大きさを変えず、同じ中身を縦の真ん中に置く
    /// - 外の余白 72。写真の面と下の段の左右の端はここにそろえる。額縁は 18 内側に 3px
    /// - 2026-11-04 owner「フェードする境界線いらない」: 写真は下の段の開始位置できれいに終わり、写真の上には何も重ねない
    /// - 区切り線・縦線は 2px・真鍮 45% の1種類
    struct Layout {
        static let width: CGFloat = 1080
        /// カードの上の隅に小さく入れる Web の住所（owner「WEB版をもっと認知してもらいたい」）。Instagram の投稿は
        /// 本文のリンクが押せず画像だけが回るので、画像に住所の字を焼き込む
        static let siteAddress = "journey-photo.com"
        /// 見出しの右の一文
        static let tagline = "旅の一瞬を、誰かの次の旅へ。"
        static let taglineFontSize: CGFloat = 24
        static let siteAddressFontSize: CGFloat = 22
        static let taglineAddressGap: CGFloat = 4
        /// 一文を右へ出す量。末尾の「。」の右の空きの分で、字の見える端が写真の端にそろう
        static let taglineOverhang: CGFloat = 12
        /// 写真と下の段の左右の余白（外の余白）。
        /// 2026-11-14（owner「文字などがギリギリの端すぎて SNS で見にくい、みたいなことないように」）: 60 → 72
        static let margin: CGFloat = ShareCardMap.newStyleMargin
        static var contentLeft: CGFloat { margin }
        static var contentRight: CGFloat { width - margin }
        /// 上の帯（ロゴと一文）の高さ。写真はこの下から始まる
        static let header: CGFloat = 152
        /// ロゴのマーク（45 角）と字（39）の縦の中心。これより上げると一文が安全域（6%）の外に出る
        static let headerCenter: CGFloat = 96
        /// 見出しの字の塊（一文と住所の2行・約 60）の高さの半分。上端 = 見出しの中心 − これ
        static let headerTextHalfHeight: CGFloat = 30
        static let headerMarkSize: CGFloat = 45
        static let headerWordmarkSize: CGFloat = 39
        /// 額縁（画像の端から内側へ）
        static let frameInset: CGFloat = 18
        static let frameWidth: CGFloat = 3
        /// 区切り線・縦線（1種類）
        static let lineWidth: CGFloat = 2
        static let lineAlpha: CGFloat = 0.45

        /// 下の段の高さ（撮影情報があるとき・無いとき）。
        /// 2026-11-13（owner 承認）: 撮影情報が1つも無ければ、その行の分だけ段を縮めて写真を伸ばす
        static let bandHeight: CGFloat = 210
        static let bandHeightWithoutInfo: CGFloat = 124
        /// いちばん低いカード（フィードが受ける、いちばん横長の 1.91:1）
        static let minimumHeight: CGFloat = 566

        /// 画像の高さ
        let height: CGFloat
        /// 撮影情報（カメラ・レンズ・撮影値）が1つでもあるか。無いときは撮影情報の行と区切り線を描かない
        let hasShotInfo: Bool
        /// 中身（見出し・写真・段）を画像の真ん中へ下げる量。中身の高さの画像なら 0
        let topShift: CGFloat
        /// 見出しと段の間の面。写真が埋めない所は段と同じ黒
        let photoArea: CGRect
        /// 写真を置く所
        let photoRect: CGRect

        /// - photoAspect: 写真の幅 ÷ 高さ
        init(ratio: SignatureShareCardRenderer.Ratio, hasShotInfo: Bool = true, photoAspect: CGFloat) {
            self.hasShotInfo = hasShotInfo
            let aspect = photoAspect.isFinite && photoAspect > 0 ? photoAspect : 1
            let full = Layout.width / CGFloat(ratio.rawValue)
            let areaWidth = Layout.width - Layout.margin * 2
            let rest = Layout.header + Self.contentHeight(hasShotInfo) + Layout.margin
            // 真ん中に置いても、段のいちばん下の部品（地図）が安全域を出ない高さまで
            let lowest = ShareCardSafeArea.rect(ratio: ratio).maxY + Layout.margin + Self.mapPadding(hasShotInfo)
            let tallest = min(full, (lowest * 2 - full).rounded(.down))
            let card = min(tallest, max(Layout.minimumHeight, (rest + areaWidth / aspect).rounded()))
            height = ratio == .portrait ? card : full
            topShift = ((height - card) / 2).rounded(.down)
            photoArea = CGRect(x: Layout.margin, y: Layout.header + topShift, width: areaWidth, height: card - rest)
            photoRect = Self.place(aspect: aspect, in: photoArea)
        }

        /// 写真の置き場。切れる量が 8% 以下（雑誌の型と同じ数）なら `area` いっぱい、超えるなら切らずに全体を真ん中へ
        static func place(aspect: CGFloat, in area: CGRect) -> CGRect {
            let areaAspect = area.width / area.height
            guard 1 - min(aspect / areaAspect, areaAspect / aspect) > MagazineCard.fullBleedMaxCrop else { return area }
            let width = min(area.width, (area.height * aspect).rounded())
            let height = min(area.height, (area.width / aspect).rounded())
            return CGRect(x: area.minX + ((area.width - width) / 2).rounded(.down),
                          y: area.minY + ((area.height - height) / 2).rounded(.down), width: width, height: height)
        }

        static func contentHeight(_ hasShotInfo: Bool) -> CGFloat { hasShotInfo ? bandHeight : bandHeightWithoutInfo }
        /// 段の上下の端から地図まで
        static func mapPadding(_ hasShotInfo: Bool) -> CGFloat { hasShotInfo ? 24 : 14 }

        /// 見出し（ロゴ・一文・住所）の縦の中心
        var headerCenterY: CGFloat { Layout.headerCenter + topShift }
        /// 下の段
        var bandRect: CGRect {
            CGRect(x: photoArea.minX, y: photoArea.maxY, width: photoArea.width, height: Self.contentHeight(hasShotInfo))
        }
    }

    // MARK: - 残す島

    /// 2つの島がこれより近ければ「つながっている」とみなす（owner 了承の 60km）
    static let islandGapKm: Double = 60

    /// 経度を撮った場所の側へそろえる。±180° をまたぐ国（ロシア・フィジー）が
    /// 360° 幅に伸びないよう、輪ごとに隣の頂点へつなげて開く。
    static func unwrap(_ rings: [[[Double]]], aroundLongitude pinLongitude: Double) -> [[[Double]]] {
        rings.map { ring -> [[Double]] in
            guard let first = ring.first, first.count == 2 else { return ring }
            var previous = first[0] + 360 * ((pinLongitude - first[0]) / 360).rounded()
            return ring.enumerated().map { index, point in
                guard point.count == 2 else { return point }
                if index == 0 { return [previous, point[1]] }
                let unwrapped = point[0] + 360 * ((previous - point[0]) / 360).rounded()
                previous = unwrapped
                return [unwrapped, point[1]]
            }
        }
    }

    /// 開いた輪の中に点があるか（偶奇の規則）
    static func ringContains(_ ring: [[Double]], longitude x: Double, latitude y: Double) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if a.count == 2, b.count == 2, (a[1] > y) != (b[1] > y),
               x < (b[0] - a[0]) * (y - a[1]) / (b[1] - a[1]) + a[0] {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    /// 2点の距離（km）。60km を見分けるだけなので正距円筒の近似で足りる
    static func distanceKm(_ a: [Double], _ b: [Double]) -> Double {
        let latitude = (a[1] + b[1]) / 2 * .pi / 180
        let dx = (a[0] - b[0]) * cos(latitude) * 111.32
        let dy = (a[1] - b[1]) * 110.57
        return (dx * dx + dy * dy).squareRoot()
    }

    /// 面積（緯度で経度を縮めた平面の上で）
    private static func area(_ ring: [[Double]], longitudeScale: Double) -> Double {
        guard ring.count >= 3 else { return 0 }
        var sum = 0.0
        var j = ring.count - 1
        for i in ring.indices {
            sum += ring[j][0] * longitudeScale * ring[i][1] - ring[i][0] * longitudeScale * ring[j][1]
            j = i
        }
        return abs(sum) / 2
    }

    /// 地図に収める輪の番号。`rings` は `unwrap` 済み。
    ///
    /// 撮った場所を含む島（無ければいちばん近い島）と一番大きい陸から始め、60km 以内の島を次々に足す。日本の本州で
    /// 撮れば小笠原・沖ノ鳥島・南鳥島が外れ、沖縄で撮れば沖縄が残る。フランスは海外県が、米国は（ハワイで撮らなければ）
    /// ハワイとアラスカが外れる。重い総当たりはしない: 外接矩形を 60km 広げても重ならない輪は比べず、比べるときも相手の
    /// 矩形の近くの頂点だけを比べる。
    static func focusRingIndices(_ rings: [[[Double]]], latitude: Double, longitude: Double) -> [Int] {
        let usable = rings.indices.filter { rings[$0].count >= 3 }
        guard !usable.isEmpty else { return [] }
        let bounds = rings.map { Bounds([$0]) }
        var seeds = usable.filter { ringContains(rings[$0], longitude: longitude, latitude: latitude) }
        if seeds.isEmpty {
            let pin = [longitude, latitude]
            // 輪ごとに1回だけ測る（比べるたびに測り直さない）
            var nearest: (index: Int, km: Double)?
            for index in usable {
                var best = Double.infinity
                for point in rings[index] where point.count == 2 {
                    best = min(best, distanceKm(point, pin))
                }
                if best < (nearest?.km ?? .infinity) { nearest = (index, best) }
            }
            if let nearest { seeds = [nearest.index] }
        }
        let longitudeScale = max(0.2, cos(latitude * .pi / 180))
        var largest: (index: Int, area: Double)?
        for index in usable {
            let size = area(rings[index], longitudeScale: longitudeScale)
            if size > (largest?.area ?? -1) { largest = (index, size) }
        }
        if let largest { seeds.append(largest.index) }
        var kept = Set(seeds)
        var queue = Array(kept)
        let latitudeMargin = islandGapKm / 110.57
        while let current = queue.popLast() {
            guard let a = bounds[current] else { continue }
            for index in usable where !kept.contains(index) {
                guard let b = bounds[index] else { continue }
                let widest = max(abs(a.south), abs(a.north), abs(b.south), abs(b.north))
                let longitudeMargin = islandGapKm / (111.32 * max(0.05, cos(widest * .pi / 180)))
                guard b.west <= a.east + longitudeMargin, b.east >= a.west - longitudeMargin,
                      b.south <= a.north + latitudeMargin, b.north >= a.south - latitudeMargin else { continue }
                if isNear(rings[current], rings[index], a, b,
                          longitudeMargin: longitudeMargin, latitudeMargin: latitudeMargin) {
                    kept.insert(index)
                    queue.append(index)
                }
            }
        }
        return kept.sorted()
    }

    private static func isNear(_ ringA: [[Double]], _ ringB: [[Double]], _ a: Bounds, _ b: Bounds,
                               longitudeMargin: Double, latitudeMargin: Double) -> Bool {
        // 湖や飛び地のような内側の輪は、外の輪から遠くても同じ陸として残す
        if let first = ringB.first, first.count == 2,
           ringContains(ringA, longitude: first[0], latitude: first[1]) { return true }
        if let first = ringA.first, first.count == 2,
           ringContains(ringB, longitude: first[0], latitude: first[1]) { return true }
        let nearA = ringA.filter { $0.count == 2
            && b.contains(longitude: $0[0], latitude: $0[1], margin: max(longitudeMargin, latitudeMargin)) }
        guard !nearA.isEmpty else { return false }
        let nearB = ringB.filter { $0.count == 2
            && a.contains(longitude: $0[0], latitude: $0[1], margin: max(longitudeMargin, latitudeMargin)) }
        for p in nearA {
            for q in nearB where distanceKm(p, q) < islandGapKm { return true }
        }
        return false
    }

    // MARK: - 収め方

    /// 収める範囲を枠に入れる縮尺と置き方（緯度で経度を縮めた正距円筒）
    struct Projection {
        let bounds: Bounds
        let rect: CGRect
        let longitudeScale: Double
        let scale: Double

        init(bounds: Bounds, rect: CGRect, inset: CGFloat = ShareCardMap.mapInset) {
            self.bounds = bounds
            self.rect = rect
            longitudeScale = max(0.2, cos(((bounds.south + bounds.north) / 2) * .pi / 180))
            let spanX = max((bounds.east - bounds.west) * longitudeScale, 0.01)
            let spanY = max(bounds.north - bounds.south, 0.01)
            scale = min(Double(rect.width - inset * 2) / spanX, Double(rect.height - inset * 2) / spanY)
        }

        func point(longitude: Double, latitude: Double) -> CGPoint {
            CGPoint(x: Double(rect.midX) + (longitude - (bounds.west + bounds.east) / 2) * longitudeScale * scale,
                    y: Double(rect.midY) - (latitude - (bounds.south + bounds.north) / 2) * scale)
        }
    }

    /// 国の輪郭を撮った場所に合わせて開いたものと、収める範囲
    static func focus(_ shape: Shape, latitude: Double, longitude: Double) -> (rings: [[[Double]]], bounds: Bounds)? {
        let rings = unwrap(shape.r, aroundLongitude: longitude)
        let kept = focusRingIndices(rings, latitude: latitude, longitude: longitude)
        guard let bounds = Bounds(kept.map { rings[$0] }) else { return nil }
        return (rings, bounds)
    }

    /// 枠の縁と輪郭の間（線の太さの分だけ）
    static let mapInset: CGFloat = 2

    /// 高さ `height` の枠に収めたときの、形の実際の幅（`maxWidth` まで）。字や区切り線を形のすぐ手前まで使えるように、
    /// 枠を形の幅に詰める
    static func mapWidth(_ bounds: Bounds, maxWidth: CGFloat, height: CGFloat) -> CGFloat {
        let box = CGRect(x: 0, y: 0, width: maxWidth, height: height)
        let projection = Projection(bounds: bounds, rect: box, inset: mapInset)
        let span = CGFloat(max((bounds.east - bounds.west) * projection.longitudeScale, 0.01) * projection.scale)
        return min(maxWidth, span + mapInset * 2)
    }

    // MARK: - 塗る県

    /// 撮影地の文字（`LocationMatch.shareCardDisplay` の「千葉県（市原市）」など）から県を選ぶ。
    ///
    /// 県は**カードに出す撮影地の文字**で決める。ピンは 0.5° に丸めた座標（`approximateShareCoordinate`）なので、県の
    /// 境の近くでは隣の県に入る。丸める前の座標はSNS に出さない約束なので、描く側に渡さない。文字に 47 都道府県の
    /// 名前がそのまま無ければ塗らない（「イヴリーヌ県」のような海外の県を拾わないよう、末尾の「県」では見ない）。
    static func prefectureName(in location: String?) -> String? {
        guard let location else { return nil }
        let separators = CharacterSet(charactersIn: "（）()、，,・ 　/")
        let parts = location.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if let japanese = parts.first(where: { RegionList.prefectures.contains($0) }) { return japanese }
        // 英語の環境の撮影地（"Kyoto"・"Miyagi Prefecture"・"Hyōgo Prefecture"）。「,」で区切った欠片ごとに英語名の表で
        // 引く
        let pieces = location.components(separatedBy: CharacterSet(charactersIn: "（）()、，,"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return pieces.lazy.compactMap { prefecture(english: $0) }.first
    }

    /// 共有カードの地図の県（**ピンと塗りの両方がこれで決める**）。`prefectureName(in:)` で取れなければ、区切りの無い
    /// 和文の住所（「東京都新宿区西新宿2-8-1」「石川県金沢市 兼六園」）から47都道府県の正式名を探す
    /// （`RegionList.prefecture(inText:)`・いちばん前のもの。海外の「〜県」は47の名前に無いので拾わない）。前はピン
    /// （`SignatureShareCardRenderer.shareMapPoint`）だけが後者も見て、塗りは前者だけだったので、区切りの無い住所では
    /// ピンを打つのに県を塗らなかった
    static func cardPrefecture(in text: String?) -> String? {
        prefectureName(in: text) ?? RegionList.prefecture(inText: text)
    }

    /// 地図で塗る県の形（`CountryOutline.outline` が使う）。県は `cardPrefecture(in:)`、形は `prefectureShape`
    static func fillShape(place: String?, among prefectures: [Shape], latitude: Double, longitude: Double) -> Shape? {
        prefectureShape(named: cardPrefecture(in: place), among: prefectures, latitude: latitude, longitude: longitude)
    }

    /// 英語の県名（JIS の順・RegionList.prefectures と同じ並び）
    static let englishPrefectures = [
        "Hokkaido", "Aomori", "Iwate", "Miyagi", "Akita", "Yamagata", "Fukushima",
        "Ibaraki", "Tochigi", "Gunma", "Saitama", "Chiba", "Tokyo", "Kanagawa",
        "Niigata", "Toyama", "Ishikawa", "Fukui", "Yamanashi", "Nagano", "Gifu",
        "Shizuoka", "Aichi", "Mie", "Shiga", "Kyoto", "Osaka", "Hyogo",
        "Nara", "Wakayama", "Tottori", "Shimane", "Okayama", "Hiroshima", "Yamaguchi",
        "Tokushima", "Kagawa", "Ehime", "Kochi", "Fukuoka", "Saga", "Nagasaki",
        "Kumamoto", "Oita", "Miyazaki", "Kagoshima", "Okinawa",
    ]

    /// 英語の県名 → 和文の県名。"Kyoto"・"Kyoto Prefecture"・"Hyōgo"・"Tokyo Metropolis" を受ける
    /// （長音の記号と大文字小文字は落として比べる）。それ以外は nil
    static func prefecture(english raw: String) -> String? {
        var name = raw.folding(options: [.diacriticInsensitive, .caseInsensitive],
                               locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespaces)
        for suffix in [" prefecture", " metropolis"] where name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        guard let index = englishPrefectures.firstIndex(where: { $0.lowercased() == name }) else { return nil }
        return RegionList.prefectures[index]
    }

    /// 塗る県の形。文字と丸めた位置が食い違う（県の外接矩形から 1° 以上離れている）ときは塗らない
    static func prefectureShape(named name: String?, among prefectures: [Shape],
                                latitude: Double, longitude: Double) -> Shape? {
        guard let name, let shape = prefectures.first(where: { $0.n == name }),
              let bounds = Bounds(shape.r),
              bounds.contains(longitude: longitude, latitude: latitude, margin: 1) else { return nil }
        return shape
    }

    // MARK: - 同梱の輪郭

    static func loadShapes(resource: String, bundle: Bundle = .main) -> [Shape] {
        guard let url = bundle.url(forResource: resource, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode([Shape].self, from: data) else { return [] }
        return result
    }
}
