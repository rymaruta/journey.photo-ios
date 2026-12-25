import XCTest
import UIKit
import CoreLocation
@testable import JourneyPhoto

#if !os(Linux)
/// SNS 共有カードの厳しい点検（2026-11-14 owner「SNS に載せる、はちゃんとデザイン壊れてないか厳しく確認して」）。
///
/// すべての型 × すべての比 × 難しい中身（長い名前・長い撮影地・英語・絵文字・中身なし）× 写真（白・黒・パノラマ・縦長・空）で
/// **書き出した画像そのもの**を作り、画素で測る:
/// - 部品を描いた絵と、部品を描かない絵（写真・影・黒い面・額縁だけ・`ShareCardProbe.skipContent`）の画素の差＝部品の所。
///   その外枠と画像の端の距離（短い辺に対する %）が `ShareCardSafeArea` の枠に収まるか。9:16 の上 14%・下 20% に部品が無いか
/// - 字の下の背景（部品を描かない絵の、字の画素の所）の一番明るい所と字の色の明暗の比が 4.5:1 以上か。地図の線は 3:1 以上
/// - 字が切れていないか（「…」）・部品の枠が重なっていないか（記録した枠で）
/// - SNS ごとの切り取り（フィードの 4:5・3:4、プロフィールの格子の 3:4・`ShareCardSafeArea.PlatformCrop`）の内側に、
///   切り取った画像の端から 6% 以上離れて部品が残るか（2026-11-14 owner「別の SNS に投稿しようとしたら変になる、みたいなことないよね？」）
/// 数は `measured [sharecard] …`・`measured [sharecard-crop] …` の行でログに出す（Mac の `xcodebuild-full.log`）。
final class ShareCardAuditTests: XCTestCase {
    typealias R = SignatureShareCardRenderer

    // MARK: - 中身

    struct Content {
        let name: String
        let credit: R.Credit
        /// 長さの限界を試す中身（字が「…」で切れるのは設計どおりの逃げ）。それ以外は切れてはいけない
        let allowsTruncation: Bool
    }

    static let kyoto = CLLocationCoordinate2D(latitude: 35.0, longitude: 135.5)
    static let paris = CLLocationCoordinate2D(latitude: 49.0, longitude: 2.5)

    /// 日付を描く型（暦・写真の色）の撮った日（2026-11-18・節気がいちばん長い字の「啓蟄」KEICHITSU の日。ほかの型は使わない）。
    /// 撮った日の無い中身（長い・絵文字・中身なし）では、暦は撮影地を大きく出す形になる
    static let koyomiDay = TripBook.utcCalendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!

    static let contents: [Content] = [
        Content(name: "ふつう", credit: R.Credit(
            name: "旅灯", username: "tabi_akari", location: "京都府（京都市東山区）", coords: kyoto,
            camera: "Sony α7 IV", lens: "FE 24-70mm F2.8 GM II", exposure: "1/250s", aperture: "f/8", iso: 100,
            verified: true, proStyle: nil, early: false, badge: nil,
            takenDay: ShareCardAuditTests.koyomiDay,
            // 雑誌の型の題と Vol.（2026-11-18・ほかの型は使わない）
            title: "清水の舞台から望む紅葉の東山", volume: 12), allowsTruncation: false),
        Content(name: "長い", credit: R.Credit(
            name: "写真と旅とコーヒーを愛する週末フォトグラファー山田太郎", username: "weekend_photographer_yamada_taro",
            location: "和歌山県（東牟婁郡那智勝浦町）", coords: kyoto,
            camera: "Hasselblad X2D II 100C Earth Explorer", lens: "XCD 2,8-4/35-100E Zoom Lens Ultra Wide",
            exposure: "1/4000s", aperture: "f/2.8", iso: 12800,
            verified: true, proStyle: .plate, early: true, badge: nil,
            title: "朝霧の向こうにゆっくりと浮かび上がる那智の大滝と青岸渡寺の三重塔、そして熊野の深い森と遠い海の光",
            volume: 12345), allowsTruncation: true),
        Content(name: "英語", credit: R.Credit(
            name: "Emily Carter", username: "emily.travels", location: "Saint-Germain-en-Laye, Île-de-France, France",
            coords: paris, camera: "FUJIFILM X100VI", lens: "23mm F2", exposure: "1/500s", aperture: "f/5.6", iso: 160,
            verified: false, proStyle: nil, early: false, badge: nil,
            takenDay: ShareCardAuditTests.koyomiDay, volume: 3), allowsTruncation: false),
        Content(name: "絵文字", credit: R.Credit(
            name: "🌸さくら🌸旅人📷", username: "sakura_tabi", location: "東京都（台東区）", coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil), allowsTruncation: false),
        Content(name: "中身なし", credit: R.Credit(
            name: "J", username: nil, location: nil, coords: nil,
            camera: nil, lens: nil, exposure: nil, aperture: nil, iso: nil,
            verified: false, proStyle: nil, early: false, badge: nil), allowsTruncation: false)
    ]

    // MARK: - 写真

    static func photo(_ kind: String) -> Data {
        let size: CGSize
        switch kind {
        case "パノラマ": size = CGSize(width: 4000, height: 1000)
        case "縦長": size = CGSize(width: 1000, height: 2400)
        // 雑誌の型の全面に敷く形を試す写真（2026-11-18・切れる量 8% 以下になる比）
        case "白4:5", "空4:5": size = CGSize(width: 1080, height: 1350)
        case "白1:1": size = CGSize(width: 1200, height: 1200)
        case "空9:16": size = CGSize(width: 1080, height: 1920)
        default: size = CGSize(width: 1600, height: 1200)
        }
        // 倍率は 1（2026-12-17 判断・札 #879）。`UIGraphicsImageRenderer(size:)` だけだと画面の倍率 3 で作り、
        // パノラマが 12000×3000（3600 万画素）になる。1 本で 26 回読み込む上に 3 本を同時に流すので、重く、メモリも食う
        return UIGraphicsImageRenderer(size: size, format: .unitScale).jpegData(withCompressionQuality: 0.95) { context in
            let cg = context.cgContext
            switch kind {
            case "白", "白4:5", "白1:1": UIColor.white.setFill(); cg.fill(CGRect(origin: .zero, size: size))
            case "黒": UIColor.black.setFill(); cg.fill(CGRect(origin: .zero, size: size))
            default:
                // 明るい空 → 白い雲 → 明るい地面（明るい写真の典型。字の下が明るくなりやすい）
                let colors = [UIColor(red: 0.62, green: 0.80, blue: 0.98, alpha: 1).cgColor,
                              UIColor(red: 0.97, green: 0.97, blue: 0.95, alpha: 1).cgColor,
                              UIColor(red: 0.85, green: 0.78, blue: 0.62, alpha: 1).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                             locations: [0, 0.55, 1]) {
                    cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
                }
            }
        }
    }

    /// 試す写真（5種）。中身は毎回同じなので、全部の試験で1回だけ作る（札 #610・2026-11-14 判断）
    static let photos: [String: Data] = Dictionary(uniqueKeysWithValues:
        ["白", "黒", "パノラマ", "縦長", "空"].map { ($0, photo($0)) })

    /// 雑誌の型だけで足す写真（全面に敷く形・2026-11-18）。ほかの型の試験の数は変えない
    static let fullBleedPhotos = ["白4:5", "空4:5", "白1:1", "空9:16"]
    static let extraPhotos: [String: Data] = Dictionary(uniqueKeysWithValues: fullBleedPhotos.map { ($0, photo($0)) })

    // MARK: - 測る

    struct Bitmap {
        let width: Int, height: Int
        let pixels: [UInt8]
        init(width: Int, height: Int, pixels: [UInt8]) {
            self.width = width; self.height = height; self.pixels = pixels
        }
        init?(_ data: Data) {
            guard let image = UIImage(data: data)?.cgImage else { return nil }
            let w = image.width, h = image.height
            var buffer = [UInt8](repeating: 0, count: w * h * 4)
            let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
                guard let context = CGContext(data: raw.baseAddress, width: w, height: h,
                                              bitsPerComponent: 8, bytesPerRow: w * 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            width = w; height = h
            pixels = buffer
        }
    }

    struct Measure {
        var box: CGRect?
        var unsafePixels = 0
        var unsafeBox: CGRect?
        var minTextContrast = Double.infinity
        var minTextItem = ""
        /// 見出しの字（48pt 以上・明朝の撮影地や撮影値）の一番低い明暗の比
        var minHeadlineContrast = Double.infinity
        var minHeadlineItem = ""
        var minMapContrast = Double.infinity  // 地図・印（部品）
        var truncated: [String] = []
        /// 明暗の比が 7 を下回った部品（名前:比）。直す所を数で見るため
        var lowContrast: [String] = []
        var overlaps: [String] = []
        var items: [ShareCardProbe.Item] = []
        /// 1つの組み合わせの段ごとの時間（秒）。単体テストの時間の内訳を数で見るため（札 #610・2026-11-14 判断）
        var renderSeconds = 0.0, decodeSeconds = 0.0, diffSeconds = 0.0, contrastSeconds = 0.0
    }

    /// 4バイト（R G B 詰め物）を1つの数で読んだときの、R G B の所（メモリの並びは R が下位）
    static let rgbMask: UInt32 = UInt32(littleEndian: 0x00FF_FFFF)

    static func seconds(_ d: Duration) -> Double {
        Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    /// 部品を描いた絵と描かない絵の差（部品の所・外枠・安全域の外の画素）
    struct PartDiff {
        var mask: [Bool]
        var box: CGRect?
        var unsafePixels = 0
        var unsafeBox: CGRect?
    }

    static func partDiff(_ a: Bitmap, _ b: Bitmap, safe: CGRect) -> PartDiff {
        let width = a.width, height = a.height
        // 部品の所（JPEG のにじみを拾わないよう、どれかの色で 48 以上の差）
        var minX = width, minY = height, maxX = -1, maxY = -1
        var uMinX = width, uMinY = height, uMaxX = -1, uMaxY = -1
        var d = PartDiff(mask: [Bool](repeating: false, count: width * height))
        guard a.width == b.width, a.height == b.height, a.pixels.count == width * height * 4,
              b.pixels.count == width * height * 4 else { return d }
        // **RGB が同じ画素は先に飛ばす**（札 #610・2026-11-14 判断）。差（3色の差の大きい方）は 0 で、下の 48 に届かないので
        // 結果は前と同じ。run 1332 で、この差の計算が 30件の合計 136.5秒（Debug の組み立てで1画素ずつ6回の読みと引き算）。
        // 部品の無い所（画像の大半）は書き出しが同じなので、4バイトを1回で比べる（4バイト目は詰め物なので見ない）。
        // **行の中身がそっくり同じ行は、1画素ずつ見ずに飛ばす**（2026-11-28 判断）。それでも差の計算が 30件の合計で
        // 123秒（run 1878・`measured [sharecard-time]` の diff の和）で、1画素ずつの比べが Debug の組み立てで重かった。
        // 全部のバイトが同じなら R・G・B も同じなので、部品と数える画素は前と同じ
        let rowBytes = width * 4
        let rgbMask = Self.rgbMask
        a.pixels.withUnsafeBufferPointer { pa in
            b.pixels.withUnsafeBufferPointer { pb in
              pa.withMemoryRebound(to: UInt32.self) { wa in
                pb.withMemoryRebound(to: UInt32.self) { wb in
                for y in 0..<height {
                    if memcmp(pa.baseAddress! + y * rowBytes, pb.baseAddress! + y * rowBytes, rowBytes) == 0 { continue }
                    let inY = CGFloat(y) >= safe.minY && CGFloat(y) < safe.maxY
                    for x in 0..<width {
                        let j = y * width + x
                        if (wa[j] ^ wb[j]) & rgbMask == 0 { continue }
                        let i = j * 4
                        let delta = max(abs(Int(pa[i]) - Int(pb[i])), abs(Int(pa[i + 1]) - Int(pb[i + 1])),
                                        abs(Int(pa[i + 2]) - Int(pb[i + 2])))
                        guard delta >= 48 else { continue }
                        d.mask[j] = true
                        minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
                        if !(inY && CGFloat(x) >= safe.minX && CGFloat(x) < safe.maxX) {
                            d.unsafePixels += 1
                            uMinX = min(uMinX, x); uMaxX = max(uMaxX, x); uMinY = min(uMinY, y); uMaxY = max(uMaxY, y)
                        }
                    }
                }
                }
              }
            }
        }
        if maxX >= 0 { d.box = CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1) }
        if uMaxX >= 0 { d.unsafeBox = CGRect(x: uMinX, y: uMinY, width: uMaxX - uMinX + 1, height: uMaxY - uMinY + 1) }
        return d
    }

    /// 1つの組み合わせを書き出して測る（組み合わせごとに同時に流すので、試験の実体（self）に触らない）
    static func measure(_ photo: Data, credit: R.Credit, ratio: R.Ratio, style: R.Style) async throws -> (Measure, Data) {
        let clock = ContinuousClock()
        var mark = clock.now
        func lap() -> Double { let now = clock.now; defer { mark = now }; return Self.seconds(now - mark) }
        let probe = ShareCardProbe(skipContent: false)
        let full = await ShareCardProbe.$current.withValue(probe) {
            await R.render(photo, credit: credit, ratio: ratio, style: style)
        }
        let bare = await ShareCardProbe.$current.withValue(ShareCardProbe(skipContent: true)) {
            await R.render(photo, credit: credit, ratio: ratio, style: style)
        }
        let renderSeconds = lap()
        let fullData = try XCTUnwrap(full), bareData = try XCTUnwrap(bare)
        let a = try XCTUnwrap(Bitmap(fullData)), b = try XCTUnwrap(Bitmap(bareData))
        let decodeSeconds = lap()
        XCTAssertEqual(a.width, b.width); XCTAssertEqual(a.height, b.height)
        let width = a.width, height = a.height
        let safe = ShareCardSafeArea.rect(ratio: ratio, width: CGFloat(width))
        var m = Measure()
        m.renderSeconds = renderSeconds
        m.decodeSeconds = decodeSeconds
        let diff = partDiff(a, b, safe: safe)
        let mask = diff.mask
        m.box = diff.box
        m.unsafePixels = diff.unsafePixels
        m.unsafeBox = diff.unsafeBox
        m.diffSeconds = lap()

        // 明暗の比: 部品の画素の所の背景（部品を描かない絵）の一番明るい所と、部品の色
        func backdropMaxLuminance(_ rect: CGRect) -> Double? {
            let x0 = max(0, Int(rect.minX.rounded(.down))), x1 = min(width, Int(rect.maxX.rounded(.up)))
            let y0 = max(0, Int(rect.minY.rounded(.down))), y1 = min(height, Int(rect.maxY.rounded(.up)))
            guard x0 < x1, y0 < y1 else { return nil }
            var best: Double?
            for y in y0..<y1 {
                for x in x0..<x1 where mask[y * width + x] {
                    let i = (y * width + x) * 4
                    let l = ShareCardSafeArea.luminance(red: Double(b.pixels[i]), green: Double(b.pixels[i + 1]),
                                                        blue: Double(b.pixels[i + 2]))
                    best = max(best ?? 0, l)
                }
            }
            return best
        }
        func luminance(_ color: UIColor) -> Double {
            var r: CGFloat = 0, g: CGFloat = 0, bl: CGFloat = 0, al: CGFloat = 0
            color.getRed(&r, green: &g, blue: &bl, alpha: &al)
            return ShareCardSafeArea.luminance(red: Double(r * 255), green: Double(g * 255), blue: Double(bl * 255))
        }
        m.items = probe.items
        for item in probe.items {
            switch item.kind {
            case .text:
                guard let bg = backdropMaxLuminance(item.rect) else { continue }
                let c = ShareCardSafeArea.contrast(luminance(item.color), bg)
                if c < m.minTextContrast { m.minTextContrast = c; m.minTextItem = item.text }
                if item.fontSize >= Self.headlineFontSize, c < m.minHeadlineContrast {
                    m.minHeadlineContrast = c; m.minHeadlineItem = item.text
                }
                if c < 7 { m.lowContrast.append("\(item.text.prefix(10))@\(Int(item.rect.minY)):\(String(format: "%.2f", c))") }
                if item.truncated { m.truncated.append(item.text) }
            case .logo:
                guard let bg = backdropMaxLuminance(item.rect) else { continue }
                let c = ShareCardSafeArea.contrast(luminance(item.color), bg)
                if c < m.minTextContrast { m.minTextContrast = c; m.minTextItem = "ロゴ" }
            case .map, .symbol, .marks:
                if let bg = backdropMaxLuminance(item.rect) {
                    let c = ShareCardSafeArea.contrast(luminance(item.color), bg)
                    m.minMapContrast = min(m.minMapContrast, c)
                    if c < 4 { m.lowContrast.append("\(item.kind.rawValue)@\(Int(item.rect.minY)):\(String(format: "%.2f", c))") }
                }
            default: break
            }
        }
        // 重なり（記録した枠どうし。1px は丸めの誤差として見ない）
        let boxes = probe.items
        for i in boxes.indices {
            for j in boxes.indices where j > i {
                // アバターの中の頭文字（写真の無いときの代わり）は重なりではない
                let pair = [boxes[i], boxes[j]]
                if let avatar = pair.first(where: { $0.kind == .avatar }),
                   let other = pair.first(where: { $0.kind != .avatar }),
                   avatar.rect.insetBy(dx: -1, dy: -1).contains(other.rect) { continue }
                let overlap = boxes[i].rect.insetBy(dx: 1, dy: 1).intersection(boxes[j].rect.insetBy(dx: 1, dy: 1))
                if !overlap.isNull, overlap.width > 0, overlap.height > 0 {
                    m.overlaps.append("\(boxes[i].kind.rawValue):\(boxes[i].text.prefix(12))×\(boxes[j].kind.rawValue):\(boxes[j].text.prefix(12))")
                }
            }
        }
        m.contrastSeconds = lap()
        return (m, fullData)
    }

    /// 見出しとみなす字の大きさと、見出しの明暗の比の下限（2026-11-14 判断）。
    /// 表紙の型の明朝の撮影地（112pt）が、白い写真の上で 4.67:1（run 1296）と下限 4.5 のすぐ上だった。
    /// 主役の字は WCAG の AAA（7:1）までくっきりさせる
    static let headlineFontSize: CGFloat = 48
    static let minimumHeadlineContrast: Double = 7

    static func percent(_ value: CGFloat) -> String { String(format: "%.2f%%", Double(value * 100)) }

    // MARK: - 全部の組み合わせ

    /// 1つの型 × 比を、全部の中身 × 写真で測る。Xcode の試験は1本 1 分で打ち切られる
    /// （run 1287: 全部を1本にしたら 164 件目で止まった）ので、型 × 比ごとに1本にする
    func audit(_ style: R.Style, _ ratio: R.Ratio, extraPhotos: [String] = []) async throws {
        var cases: [(String, R.Credit, Bool, String)] = []
        for content in Self.contents {
            for photo in ["白", "黒"] { cases.append((content.name, content.credit, content.allowsTruncation, photo)) }
        }
        let typical = Self.contents[0]
        for photo in ["パノラマ", "縦長", "空"] + extraPhotos { cases.append((typical.name, typical.credit, false, photo)) }
        let clock = ContinuousClock()
        let started = clock.now
        // 見本の写真は `static let` で、最初に使った試験（`testBandPortrait`）が全部を作る時間を払う。
        // 測る前に作っておき、かかった時間を下の内訳に別に出す（札 #879）
        _ = Self.photos.count
        if !extraPhotos.isEmpty { _ = Self.extraPhotos.count }
        let sampled = clock.now
        let measured = try await Self.measureAll(cases.map { ($0.1, $0.3) }, ratio: ratio, style: style)
        let measuredAt = clock.now
        var failures: [String] = []
        // 数の行はためて、1回で出す（2026-12-25 判断・札 #879）。2分かかった run 2398 は、最後の写真の読み込みが
        // 開始から 19 秒後で、残りの約 105 秒は、そのあと（ほぼ、ここの繰り返しの1行ずつの `print`）に過ぎていた。
        // 見本を軽くしたあとの run 2764 も、7.2 秒のうち約 5 秒が同じ所。どちらもログの受け手が 27〜49 秒遅れていたので、
        // 出力を待たされたとみている（待ちそのものは測っていない。次からは下の内訳の log に出る）
        var lines: [String] = []
        var count = 0
        var spent = (render: 0.0, decode: 0.0, diff: 0.0, contrast: 0.0)
        do {
            do {
                for (index, (contentName, _, allowsTruncation, photoName)) in cases.enumerated() {
                    let m = measured[index]
                    count += 1
                    spent.render += m.renderSeconds; spent.decode += m.decodeSeconds
                    spent.diff += m.diffSeconds; spent.contrast += m.contrastSeconds
                    let width: CGFloat = 1080, height = 1080 / CGFloat(ratio.rawValue)
                    let label = "\(style.rawValue) \(ratio) \(contentName) \(photoName)"
                    let edges = m.box.map { ShareCardSafeArea.edgeDistances(of: $0, width: width, height: height) } ?? []
                    let edgeText = edges.map(Self.percent).joined(separator: " ")
                    lines.append("measured [sharecard] \(label) edges(L T R B)=\(edgeText) unsafePx=\(m.unsafePixels)"
                          + " unsafeBox=\(m.unsafeBox.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.maxX)),\(Int($0.maxY))" } ?? "-")"
                          + " textContrast=\(String(format: "%.2f", m.minTextContrast))(\(m.minTextItem.prefix(16)))"
                          + " headline=\(String(format: "%.2f", m.minHeadlineContrast))(\(m.minHeadlineItem.prefix(12)))"
                          + " mapContrast=\(String(format: "%.2f", m.minMapContrast))"
                          + " truncated=\(m.truncated.map { String($0.prefix(16)) })"
                          + " overlaps=\(m.overlaps) low=\(m.lowContrast)")
                    // SNS ごとの切り取り（2026-11-14 判断・`ShareCardSafeArea.PlatformCrop`）。部品の外枠が、切り取った画像の端から
                    // その短い辺の 6% 以上内側にあるか。フィードは投稿そのものなので落とす。格子（小さな見本）は数を出すだけ
                    if let box = m.box {
                        for crop in ShareCardSafeArea.PlatformCrop.allCases {
                            guard let cropRect = crop.rect(width: width, height: height) else { continue }
                            let margin = min(cropRect.width, cropRect.height) * ShareCardSafeArea.edgeFraction
                            let gaps = [box.minX - cropRect.minX, box.minY - cropRect.minY,
                                        cropRect.maxX - box.maxX, cropRect.maxY - box.maxY]
                            let worst = gaps.min() ?? 0
                            let verdict = worst < 0 ? "切れる" : (worst < margin - 0.5 ? "端に近い" : "内側")
                            lines.append("measured [sharecard-crop] \(label) \(crop.rawValue) gaps(L T R B)="
                                  + gaps.map { String(format: "%.0f", Double($0)) }.joined(separator: " ")
                                  + " margin=\(String(format: "%.1f", Double(margin))) \(verdict)")
                            if crop.mustKeepText, worst < margin - 0.5 {
                                failures.append("\(label): \(crop.rawValue) の切り取りで部品が\(verdict)（端からの距離 L T R B "
                                                + gaps.map { String(format: "%.0f", Double($0)) }.joined(separator: " ") + "px）")
                            }
                        }
                    }
                    if m.unsafePixels > 0 {
                        failures.append("\(label): 安全域の外に部品 \(m.unsafePixels)px（端からの距離 \(edgeText)）")
                    }
                    if m.minTextContrast < ShareCardSafeArea.minimumTextContrast {
                        failures.append("\(label): 字の明暗の比 \(String(format: "%.2f", m.minTextContrast))（\(m.minTextItem.prefix(16))）")
                    }
                    if m.minHeadlineContrast < Self.minimumHeadlineContrast {
                        failures.append("\(label): 見出しの明暗の比 \(String(format: "%.2f", m.minHeadlineContrast))（\(m.minHeadlineItem.prefix(16))）")
                    }
                    if m.minMapContrast < ShareCardSafeArea.minimumGraphicContrast {
                        failures.append("\(label): 地図の線の明暗の比 \(String(format: "%.2f", m.minMapContrast))")
                    }
                    if !allowsTruncation, !m.truncated.isEmpty {
                        failures.append("\(label): 字が切れた \(m.truncated.map { String($0.prefix(16)) })")
                    }
                    if !m.overlaps.isEmpty {
                        failures.append("\(label): 部品が重なった \(m.overlaps)")
                    }
                }
            }
        }
        lines.append("measured [sharecard] \(style.rawValue) \(ratio) 組み合わせ \(count) 件 崩れ \(failures.count) 件")
        let logStarted = clock.now
        print(lines.joined(separator: "\n"))
        let finished = clock.now
        // render〜contrast は同時に流した分の合計、samples・measure・log・wall は時計の時間（log は上の行を出すのにかかった時間）
        let times: [(String, Double)] = [
            ("render", spent.render), ("decode", spent.decode), ("diff", spent.diff), ("contrast", spent.contrast),
            ("samples", Self.seconds(sampled - started)), ("measure", Self.seconds(measuredAt - sampled)),
            ("log", Self.seconds(finished - logStarted)), ("wall", Self.seconds(finished - started))
        ]
        let timeText = times.map { "\($0.0)=" + String(format: "%.2f", $0.1) + "s" }.joined(separator: " ")
        print("measured [sharecard-time] \(style.rawValue) \(ratio) \(timeText) workers=\(ConcurrentTestJobs.workers)")
        XCTAssertTrue(failures.isEmpty, "共有カードの崩れ \(failures.count) 件 / \(count) 件:\n" + failures.joined(separator: "\n"))
    }

    /// 組み合わせを、使える CPU の数だけ同時に書き出して測る（`ConcurrentTestJobs`）。返す並びは `jobs` と同じ（ログと崩れの一覧の順は前と同じ）。
    /// **2026-11-14 判断（札 #610）:** run 1332 で、この点検 30件が単体テスト全体（683秒）のうち約 300秒。1件 13 組み合わせを
    /// 1つずつ順に書き出し（2回）・読み込み・画素の差を取っていて、どれも CPU だけを使う独立した仕事だった。
    /// 書き出し（`SignatureShareCardRenderer.render`）は MainActor に縛られず、`ShareCardProbe` は鍵で守られ、
    /// 組み合わせごとに別の記録（`$current` の値）を持つので、同時に流しても互いの記録は混ざらない
    static func measureAll(_ jobs: [(R.Credit, String)], ratio: R.Ratio, style: R.Style) async throws -> [Measure] {
        try await ConcurrentTestJobs.map(jobs.count) { index in
            let (credit, photoName) = jobs[index]
            let photo = try XCTUnwrap(Self.photos[photoName] ?? Self.extraPhotos[photoName])
            return try await Self.measure(photo, credit: credit, ratio: ratio, style: style).0
        }
    }

    /// 差の計算の速い道（RGB が同じ画素を先に飛ばす・札 #610）が、前の数え方と同じ画素を部品とするか。
    /// 詰め物（4バイト目）だけの違いは部品ではなく、R・G・B のどれか1色の 48 以上の差は部品
    func testPartDiffFastPathKeepsTheSameParts() {
        // 1 行 5 画素: 詰め物だけ違う／B が 48 違う／R が 47 違う／G が 200 違う（安全域の外）／R だけ 60 違う（安全域の外）
        let base: [UInt8] = [10, 20, 30, 0, 10, 20, 30, 0, 100, 20, 30, 0, 10, 20, 30, 0, 10, 20, 30, 0]
        var other = base
        other[3] = 255
        other[4 + 2] = 30 + 48
        other[8] = 100 + 47
        other[12 + 1] = 220
        other[16] = 70
        let a = Bitmap(width: 5, height: 1, pixels: base), b = Bitmap(width: 5, height: 1, pixels: other)
        let safe = CGRect(x: 0, y: 0, width: 3, height: 1)
        let d = Self.partDiff(a, b, safe: safe)
        XCTAssertEqual(d.mask, [false, true, false, true, true])
        XCTAssertEqual(d.box, CGRect(x: 1, y: 0, width: 4, height: 1))
        XCTAssertEqual(d.unsafePixels, 2)
        XCTAssertEqual(d.unsafeBox, CGRect(x: 3, y: 0, width: 2, height: 1))
        // そっくり同じ行（上）を飛ばしても、違う行（下）の部品と数え方は同じ（2026-11-28・行ごとの速い道）
        let twoRows = Self.partDiff(Bitmap(width: 5, height: 2, pixels: base + base),
                                    Bitmap(width: 5, height: 2, pixels: base + other),
                                    safe: CGRect(x: 0, y: 0, width: 3, height: 2))
        XCTAssertEqual(twoRows.mask, [false, false, false, false, false, false, true, false, true, true])
        XCTAssertEqual(twoRows.box, CGRect(x: 1, y: 1, width: 4, height: 1))
        XCTAssertEqual(twoRows.unsafePixels, 2)
        XCTAssertEqual(twoRows.unsafeBox, CGRect(x: 3, y: 1, width: 2, height: 1))
    }

    /// 同時に測った結果が、1つずつ順に測った結果と同じか（記録が組み合わせの間で混ざらない・並びが崩れない）
    func testMeasuringTogetherMatchesOneByOne() async throws {
        let photo = try XCTUnwrap(Self.photos["白"])
        let jobs = [0, 1, 4].map { (Self.contents[$0].credit, "白") }
        let together = try await Self.measureAll(jobs, ratio: .portrait, style: .band)
        XCTAssertEqual(together.count, jobs.count)
        for (index, job) in jobs.enumerated() {
            let (one, _) = try await Self.measure(photo, credit: job.0, ratio: .portrait, style: .band)
            XCTAssertEqual(together[index].box, one.box, "\(index)")
            XCTAssertEqual(together[index].unsafePixels, one.unsafePixels, "\(index)")
            XCTAssertEqual(together[index].items.map(\.text), one.items.map(\.text), "\(index)")
            XCTAssertEqual(together[index].truncated, one.truncated, "\(index)")
            XCTAssertEqual(String(format: "%.4f", together[index].minTextContrast),
                           String(format: "%.4f", one.minTextContrast), "\(index)")
        }
    }

    /// 見本の写真は、書いた大きさのとおりの画素で作る（倍率 3 に戻すと、1600×1200 が 4800×3600 になって落ちる・札 #879）
    func testSamplePhotosAreOneToOne() throws {
        let expected: [String: CGSize] = ["白": CGSize(width: 1600, height: 1200), "パノラマ": CGSize(width: 4000, height: 1000),
                                          "縦長": CGSize(width: 1000, height: 2400)]
        for (name, size) in expected {
            let image = try XCTUnwrap(UIImage(data: try XCTUnwrap(Self.photos[name])), name)
            let cg = try XCTUnwrap(image.cgImage, name)
            XCTAssertEqual(CGSize(width: cg.width, height: cg.height), size, "\(name) の見本が書いた大きさと違う")
        }
        let extra = try XCTUnwrap(UIImage(data: try XCTUnwrap(Self.extraPhotos["空9:16"]))?.cgImage)
        XCTAssertEqual(CGSize(width: extra.width, height: extra.height), CGSize(width: 1080, height: 1920))
    }

    /// 全部の型が下の試験に並んでいるか（型を足したら試験も足す）
    func testEveryStyleHasAnAudit() {
        XCTAssertEqual(R.Style.allCases.count, 13)
    }

    func testBandPortrait() async throws { try await audit(.band, .portrait) }
    func testBandStory() async throws { try await audit(.band, .story) }
    func testBandSquare() async throws { try await audit(.band, .square) }
    func testFadePortrait() async throws { try await audit(.fade, .portrait) }
    func testFadeStory() async throws { try await audit(.fade, .story) }
    func testFadeSquare() async throws { try await audit(.fade, .square) }
    func testLabelPortrait() async throws { try await audit(.label, .portrait) }
    func testLabelStory() async throws { try await audit(.label, .story) }
    func testLabelSquare() async throws { try await audit(.label, .square) }
    func testCoverPortrait() async throws { try await audit(.cover, .portrait) }
    func testCoverStory() async throws { try await audit(.cover, .story) }
    func testCoverSquare() async throws { try await audit(.cover, .square) }
    func testPrintedPortrait() async throws { try await audit(.printed, .portrait) }
    func testPrintedStory() async throws { try await audit(.printed, .story) }
    func testPrintedSquare() async throws { try await audit(.printed, .square) }
    func testTicketPortrait() async throws { try await audit(.ticket, .portrait) }
    func testTicketStory() async throws { try await audit(.ticket, .story) }
    func testTicketSquare() async throws { try await audit(.ticket, .square) }
    func testCinemaPortrait() async throws { try await audit(.cinema, .portrait) }
    func testCinemaStory() async throws { try await audit(.cinema, .story) }
    func testCinemaSquare() async throws { try await audit(.cinema, .square) }
    func testMatPortrait() async throws { try await audit(.mat, .portrait) }
    func testMatStory() async throws { try await audit(.mat, .story) }
    func testMatSquare() async throws { try await audit(.mat, .square) }
    func testFilmPortrait() async throws { try await audit(.film, .portrait) }
    func testFilmStory() async throws { try await audit(.film, .story) }
    func testFilmSquare() async throws { try await audit(.film, .square) }
    func testTanzakuPortrait() async throws { try await audit(.tanzaku, .portrait) }
    func testTanzakuStory() async throws { try await audit(.tanzaku, .story) }
    func testTanzakuSquare() async throws { try await audit(.tanzaku, .square) }
    func testKoyomiPortrait() async throws { try await audit(.koyomi, .portrait) }
    func testKoyomiStory() async throws { try await audit(.koyomi, .story) }
    func testKoyomiSquare() async throws { try await audit(.koyomi, .square) }
    func testPhotoColorPortrait() async throws { try await audit(.photoColor, .portrait) }
    func testPhotoColorStory() async throws { try await audit(.photoColor, .story) }
    func testPhotoColorSquare() async throws { try await audit(.photoColor, .square) }
    // 雑誌（2026-11-18）。全面に敷く形（4:5・1:1・9:16 の写真）も白い写真と空の写真で測る
    func testMagazinePortrait() async throws { try await audit(.magazine, .portrait, extraPhotos: Self.fullBleedPhotos) }
    func testMagazineStory() async throws { try await audit(.magazine, .story, extraPhotos: Self.fullBleedPhotos) }
    func testMagazineSquare() async throws { try await audit(.magazine, .square, extraPhotos: Self.fullBleedPhotos) }
}
#endif
