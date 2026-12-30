import Foundation
import CoreImage
import ImageIO

/// 編集レシピを写真に当てて描く（Core Image）。並びと数値は `PhotoRecipePlan`（純関数）が決め、
/// ここはそれを `CIFilter` に組んで描くだけ。**元の画素は変えない**（非破壊。毎回元から描く）。
///
/// - プレビュー: `loadPreview` で**画面の大きさに縮めて**読み、`preview` で描く
/// - 書き出し: `export` が最大辺 1920 に縮めて読み、描いて、`ImagePreparer.encodeStripped`
///   （原本と同じ関所）で JPEG 0.85 に焼く。EXIF / GPS が残っていたら投げる
///
/// **高解像度の対策。** 元の画像をそのまま `CIImage` にしない。4800 万画素の写真を
/// そのまま Core Image に渡すと、フィルターの途中の画像が数百 MB になり、古い端末では
/// メモリで落とされる。読むときに `kCGImageSourceThumbnailMaxPixelSize` で必要な大きさまで
/// 縮めてから `CIImage` にする（向きもここで画素に焼く）。
///
/// **色空間（2026-10-02 判断）**
/// - 作業は**拡張リニア Display P3**（Core Image の既定の拡張リニア sRGB から変えた）。
///   既定のままだと、P3 の鮮やかな色は sRGB の原色で表して**負の値**になる（P3 の純赤は
///   G・B が負）。色の曲線（`CIToneCurve`）を通すと、`inputExtrapolate` を渡していても
///   その負の値が 0 に切られ、P3 の赤が sRGB の赤に潰れた（Mac の run 37047301740:
///   書き出しを拡張 sRGB で読んで [1.06, 0.003, −0.003]。本来は G・B が約 −0.23 / −0.15）。
///   P3 の原色で作業すれば、P3 の写真の色はどれも 0…1 の中に収まり、どこで 0…1 に
///   切られても失われない。拡張（0…1 の外も持てる）にしてあるので、P3 より外の色も運べる
/// - 書き出しは、**元の画像が Display P3 なら Display P3、それ以外は sRGB**。
///   iPhone の写真（HEIC）は P3 で撮られているので、sRGB に潰すと赤や緑の鮮やかさが
///   落ちる。逆に sRGB の写真を P3 で書いても得は無い。どちらも ICC を画像に付ける
///   （`CGImageDestination` が画像の色空間を埋め込む）——付けないと Web 側の表示で色がずれる
/// - プレビューも同じ色空間で描く（画面で見た色と書き出しの色をそろえる）
///
/// **`CIContext` は1つを使い回す。** 作るたびに GPU の準備とキャッシュが捨てられ、
/// つまみを動かすたびに描き直すプレビューが重くなる（Apple の推奨も使い回し）
///
/// 2026-11-25（Swift 6）: 持つのは使い回す `CIContext`（Apple の文書で複数のスレッドから使ってよい・SDK でも Sendable）だけなので Sendable
final class PhotoRenderer: Sendable {

    static let shared = PhotoRenderer()

    /// 作業色空間は拡張リニア Display P3（上の注記）。作れない環境では既定のまま
    let context: CIContext = {
        guard let working = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) else { return CIContext() }
        return CIContext(options: [.workingColorSpace: working])
    }()

    /// 読んだ写真。描く元の画像と、書き出す色空間
    struct Loaded {
        let image: CIImage
        let colorSpace: CGColorSpace
    }

    // MARK: - 読む

    /// **長い辺** `maxPixelSize` に縮めて読む（向きは画素に焼く・HDR は SDR に直す。
    /// 指定は `ImagePreparer.downsampleOptions` と共通）。読めなければ nil。
    /// プレビューには `previewPixelSize`（表示枠に収めたときの長い辺の画素数）を渡す
    static func load(data: Data, maxPixelSize: Int) -> Loaded? {
        guard maxPixelSize > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let cgImage = ImagePreparer.downsampledImage(source: source, maxPixelSize: maxPixelSize) else {
            return nil
        }
        guard let space = outputColorSpace(for: cgImage.colorSpace) else { return nil }
        return Loaded(image: CIImage(cgImage: cgImage), colorSpace: space)
    }

    /// プレビューで読む大きさ: 写真を表示枠（点）に**収めた**ときの長い辺の画素数。
    /// `ThumbnailMaxPixelSize` は**長い辺**に効くので、枠の幅を渡すと縦長の写真が
    /// 縦に足りず粗くなる。写真の大きさ（点でも画素でも比が分かればよい）が分からなければ、
    /// 枠の長い辺（どの比の写真でも足りる側）。枠を埋める（はみ出す）表示には使えない
    static func previewPixelSize(box: CGSize, scale: Double, imageSize: CGSize? = nil) -> Int? {
        let w = Double(box.width), h = Double(box.height)
        guard w.isFinite, h.isFinite, w > 0, h > 0, scale.isFinite, scale > 0 else { return nil }
        var longSide = max(w, h)
        if let imageSize {
            let iw = Double(imageSize.width), ih = Double(imageSize.height)
            if iw.isFinite, ih.isFinite, iw > 0, ih > 0 {
                longSide = max(iw, ih) * min(w / iw, h / ih)
            }
        }
        let pixels = (longSide * scale).rounded(.up)
        guard pixels.isFinite, pixels >= 1, pixels <= 100_000 else { return nil }
        return Int(pixels)
    }

    /// 読んだ写真を長い辺 `maxPixelSize` に**縮める**（もう一度デコードしない・2026-10-03）。
    /// 編集画面のプリセットの見本は、画面用に読んだ写真から作る（以前は原本をもう一度読んでいた）。
    /// 縮める必要が無い・縮められなければ元のまま
    static func downscaled(_ loaded: Loaded, maxPixelSize: Int) -> Loaded {
        let extent = loaded.image.extent
        guard let scale = downscaleFactor(width: Double(extent.width), height: Double(extent.height),
                                          maxPixelSize: maxPixelSize),
              let filter = CIFilter(name: "CILanczosScaleTransform") else { return loaded }
        filter.setValue(loaded.image, forKey: kCIInputImageKey)
        filter.setValue(scale, forKey: "inputScale")
        filter.setValue(1.0, forKey: "inputAspectRatio")
        guard let output = filter.outputImage else { return loaded }
        // 縁の半端な画素を切る（描く範囲は `extent`）
        let e = output.extent
        let rect = CGRect(x: e.origin.x.rounded(.up), y: e.origin.y.rounded(.up),
                          width: e.width.rounded(.down), height: e.height.rounded(.down))
        guard rect.width >= 1, rect.height >= 1 else { return loaded }
        return Loaded(image: output.cropped(to: rect), colorSpace: loaded.colorSpace)
    }

    /// 長い辺を `maxPixelSize` にする倍率（1 未満）。もう小さい・値が壊れていれば nil
    static func downscaleFactor(width: Double, height: Double, maxPixelSize: Int) -> Double? {
        let longSide = max(width, height)
        guard maxPixelSize > 0, longSide.isFinite, width > 0, height > 0,
              longSide > Double(maxPixelSize) else { return nil }
        return Double(maxPixelSize) / longSide
    }

    /// 書き出す色空間: 元が Display P3 の系統なら Display P3、それ以外は sRGB
    static func outputColorSpace(for original: CGColorSpace?) -> CGColorSpace? {
        let name = original?.name.map { $0 as String } ?? ""
        if isDisplayP3(name: name), let p3 = CGColorSpace(name: CGColorSpace.displayP3) {
            return p3
        }
        return CGColorSpace(name: CGColorSpace.sRGB)
    }

    /// 色空間の名前が Display P3 の系統か（`kCGColorSpaceDisplayP3`、拡張・HDR の変種も含む。
    /// HDR の変種も書き出しは 8bit の Display P3 にする）
    static func isDisplayP3(name: String) -> Bool {
        name.contains("DisplayP3")
    }

    // MARK: - 当てる

    /// レシピを当てる。先に切り抜きと回転（`PhotoGeometryPlan`）、次にフィルターを順に（`PhotoRecipePlan`）。
    /// 無編集なら元の画像のまま。作れないフィルター・引数があっても**落とさず**、その段を飛ばす（写真は出す）。
    ///
    /// 返す画像の枠（`extent`）は、形を変えなければ元のまま、切り抜いたら左下が原点の仕上がりの大きさ。
    /// 描く側はいつも**返した画像の枠**で描く（`preview`・`export`）。
    ///
    /// `tint` の範囲は薄い色で示す（編集画面の見本だけ・`PhotoEditScreen.tintedRegion`）
    func apply(_ recipe: PhotoRecipe, to image: CIImage, tint: PhotoRegion? = nil) -> CIImage {
        let r = recipe.sanitized
        let original = image.extent
        let plan = PhotoGeometryPlan.plan(originX: Double(original.minX), originY: Double(original.minY),
                                          width: Double(original.width), height: Double(original.height),
                                          geometry: r.geometry)
        /// 写真の形を変える（切り抜き、回転、反転、遠近、傾き）。範囲の濃さの絵も同じものを通す
        func shaped(_ image: CIImage) -> CIImage {
            guard let plan else { return image }
            let rect = CGRect(x: plan.crop.x, y: plan.crop.y, width: plan.crop.width, height: plan.crop.height)
            return Self.moved(image, by: plan.transform, extent: original)
                .cropped(to: rect)
                .transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        }
        let frame = plan.map { CGRect(x: 0, y: 0, width: $0.crop.width, height: $0.crop.height) } ?? original
        /// 範囲の濃さ。縁の外へも伸ばし、後の段のぼかしが縁で直す前の色を拾わないようにする
        func mask(_ region: PhotoRegion) -> CIImage? {
            Self.regionMask(region, extent: original).map { shaped($0).cropped(to: frame).clampedToExtent() }
        }
        let steps = PhotoRecipePlan.steps(for: r, originX: Double(frame.minX), originY: Double(frame.minY),
                                          width: Double(frame.width), height: Double(frame.height))
        var output = shaped(image)
        if !steps.isEmpty {
            // ぼかしを使う段（明瞭度・シャープ・影の起こし）が縁で透明を拾わないよう、縁の画素を外へ伸ばしてから当てる
            output = Self.applying(steps, to: output.clampedToExtent()) { base, step in
                guard case .number(let index)? = step.parameters["index"], r.regions.indices.contains(Int(index)) else { return base }
                let region = r.regions[Int(index)]
                let changes = PhotoRecipePlan.steps(for: region.recipe, originX: Double(frame.minX), originY: Double(frame.minY),
                                                    width: Double(frame.width), height: Double(frame.height))
                guard let mask = mask(region) else { return base }
                return Self.mixed(Self.applying(changes, to: base), over: base, mask: mask) ?? base
            }
            // 縁を伸ばした分と、にじみで広がった枠を、仕上がりの枠で切る
            output = output.cropped(to: frame)
        }
        guard let tint, let mask = mask(tint) else { return output }
        return Self.tinting(output, mask: mask).cropped(to: frame)
    }

    /// 写真を動かす。`extent` は元の写真の枠
    private static func moved(_ image: CIImage, by t: PhotoPerspective.Projection, extent: CGRect) -> CIImage {
        if let t = t.affine {
            return image.transformed(by: CGAffineTransform(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty))
        }
        guard let filter = CIFilter(name: "CIPerspectiveTransform") else { return image }
        // 引き伸ばす所で縁の外の透明がにじまないよう、縁の画素を少し外へ伸ばした絵の四隅を動かす
        let edge = min(4, max(extent.width, extent.height) * 0.02)
        let area = extent.insetBy(dx: -edge, dy: -edge)
        filter.setValue(image.cropped(to: extent).clampedToExtent().cropped(to: area), forKey: kCIInputImageKey)
        for (key, x, y) in [("inputTopLeft", area.minX, area.maxY), ("inputTopRight", area.maxX, area.maxY),
                            ("inputBottomRight", area.maxX, area.minY), ("inputBottomLeft", area.minX, area.minY)] {
            let p = t.apply(Double(x), Double(y))
            filter.setValue(CIVector(x: CGFloat(p.x), y: CGFloat(p.y)), forKey: key)
        }
        return filter.outputImage ?? image
    }

    /// フィルターの並びを順に当てる。範囲の段（`PhotoRecipePlan.regionFilter`）は `region` に渡す
    private static func applying(_ steps: [PhotoRecipePlan.Step], to image: CIImage,
                                 region: (CIImage, PhotoRecipePlan.Step) -> CIImage = { image, _ in image }) -> CIImage {
        var output = image
        for step in steps {
            switch step.filter {
            case PhotoRecipePlan.regionFilter:
                output = region(output, step)
                continue
            case PhotoRecipePlan.grainFilter:
                output = Self.addingGrain(to: output, step: step)
                continue
            case PhotoRecipePlan.colorNoiseFilter:
                output = Self.reducingColorNoise(of: output, step: step)
                continue
            case PhotoRecipePlan.maskedSharpenFilter:
                output = Self.sharpeningEdges(of: output, step: step)
                continue
            default: break
            }
            guard let filter = CIFilter(name: step.filter) else { continue }
            filter.setValue(output, forKey: kCIInputImageKey)
            for (key, value) in step.parameters {
                // 古い OS に無い鍵を KVC で渡すと例外で落ちる。数以外は在るときだけ渡す
                switch value {
                case .number(let number):
                    filter.setValue(number, forKey: key)
                case .flag(let flag):
                    guard filter.inputKeys.contains(key) else { continue }
                    filter.setValue(flag, forKey: key)
                case .vector(let values):
                    guard let vector = Self.vector(values) else { continue }
                    filter.setValue(vector, forKey: key)
                case .data(let data):
                    guard filter.inputKeys.contains(key) else { continue }
                    filter.setValue(data, forKey: key)
                case .colorSpace(let name):
                    guard filter.inputKeys.contains(key), let space = CGColorSpace(name: name as CFString) else { continue }
                    filter.setValue(space, forKey: key)
                }
            }
            if let next = filter.outputImage {
                output = next
            }
        }
        return output
    }

    /// 2つか4つの値の `CIVector`（中立点・曲線の点・周辺光量の中心）
    private static func vector(_ values: [Double]) -> CIVector? {
        switch values.count {
        case 2: return CIVector(x: CGFloat(values[0]), y: CGFloat(values[1]))
        case 4: return CIVector(x: CGFloat(values[0]), y: CGFloat(values[1]),
                                z: CGFloat(values[2]), w: CGFloat(values[3]))
        default: return nil
        }
    }

    /// 粒子（フィルム風のざらつき）を足す。乱数の絵を灰色にして ±`amount` の幅に縮め、
    /// 粒の大きさ（`size` 画素）に引き伸ばしてから写真に足す。足すのは明るさだけ（色の点は出さない）。
    /// 引き伸ばしは一番近い値のまま（`samplingNearest`）。既定では隣の乱数とならされ、大きい絵ほど粒が弱くなる
    private static func addingGrain(to image: CIImage, step: PhotoRecipePlan.Step) -> CIImage {
        guard case .number(let amount)? = step.parameters["amount"],
              case .number(let size)? = step.parameters["size"],
              let noise = CIFilter(name: "CIRandomGenerator")?.outputImage,
              let blend = CIFilter(name: "CIBlendWithMask"),
              // 粒の明るさ。**透明度の乱数を使う**——色の乱数は透明度で割り戻されるので、明るい方へ偏る
              let mask = grayFromAlpha(noise.samplingNearest().transformed(by: CGAffineTransform(scaleX: CGFloat(size), y: CGFloat(size)))),
              // 足し引きは目で見た明るさの目盛りで。光の量の目盛りのままだと、暗い所だけざらざらになる
              let toEye = CIFilter(name: "CILinearToSRGBToneCurve"),
              let toLight = CIFilter(name: "CISRGBToneCurveToLinear") else { return image }
        toEye.setValue(image, forKey: kCIInputImageKey)
        guard let eye = toEye.outputImage,
              let light = shifted(eye, by: amount / 2),
              let dark = shifted(eye, by: -amount / 2) else { return image }
        // 明るくした写真と暗くした写真を、乱数の割合で混ぜる ＝ 写真 ＋ amount × (乱数 − 0.5)。
        // 2026-12-29: 前の「透明度 0 の灰色を足す」形は、透明度を掛け直されて粒が消える
        blend.setValue(light, forKey: kCIInputImageKey)
        blend.setValue(dark, forKey: kCIInputBackgroundImageKey)
        blend.setValue(mask, forKey: "inputMaskImage")
        toLight.setValue(blend.outputImage, forKey: kCIInputImageKey)
        return toLight.outputImage?.cropped(to: image.extent) ?? image
    }

    /// 透明度をそのまま灰色の明るさにして、透明度は 1 にした絵
    private static func grayFromAlpha(_ image: CIImage) -> CIImage? {
        guard let filter = CIFilter(name: "CIColorMatrix") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        for key in ["inputRVector", "inputGVector", "inputBVector"] {
            filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: key)
        }
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputAVector")
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputBiasVector")
        return filter.outputImage
    }

    /// 明るさを `by` だけ足した絵（透明度はそのまま）
    private static func shifted(_ image: CIImage, by value: Double) -> CIImage? {
        guard let filter = CIFilter(name: "CIColorMatrix") else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: CGFloat(value), y: CGFloat(value), z: CGFloat(value), w: 0), forKey: "inputBiasVector")
        return filter.outputImage
    }

    // MARK: - プレビュー

    /// 画面に出す画像。`loaded` は `load(data:maxPixelSize:)` で**画面の大きさに縮めたもの**
    func preview(_ recipe: PhotoRecipe, loaded: Loaded, tint: PhotoRegion? = nil) -> CGImage? {
        let output = apply(recipe, to: loaded.image, tint: tint)
        return context.createCGImage(output, from: output.extent,
                                     format: .RGBA8, colorSpace: loaded.colorSpace)
    }

    // MARK: - 光の分布とおまかせ（2026-12-29。どちらも画面の処理の外で呼ぶ）

    /// 絵の明るさと色の分布。長い辺 `PhotoLightStats.sampleSize` に縮め、sRGB にそろえて数える。読めなければ nil
    static func lightStats(of image: CGImage) -> PhotoLightStats? {
        pixels(of: image, maxPixelSize: PhotoLightStats.sampleSize).flatMap { PhotoLightStats(rgba: $0.rgba) }
    }

    /// 長い辺 `maxPixelSize` までに縮めた sRGB の画素（左上から、隙間なく並んだ RGBA）。読めなければ nil
    static func pixels(of image: CGImage, maxPixelSize: Int) -> (rgba: [UInt8], width: Int, height: Int)? {
        guard image.width > 0, image.height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = min(1, Double(maxPixelSize) / Double(max(image.width, image.height)))
        let width = max(1, Int((Double(image.width) * scale).rounded()))
        let height = max(1, Int((Double(image.height) * scale).rounded()))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drew = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let canvas = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                         bytesPerRow: width * 4, space: space,
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            canvas.draw(image, in: CGRect(x: 0, y: 0, width: Double(width), height: Double(height)))
            return true
        }
        return drew ? (bytes, width, height) : nil
    }

    /// この写真の「おまかせ」。**切り抜く前の元の写真**から決める（ほかの直しに左右されない）。読めなければ nil
    func autoLook(for loaded: Loaded) -> PhotoLook? {
        let small = Self.downscaled(loaded, maxPixelSize: PhotoLightStats.sampleSize)
        return preview(.identity, loaded: small).flatMap(Self.lightStats(of:)).map(PhotoAutoLook.look(for:))
    }

    // MARK: - 書き出し

    /// 上げる JPEG を作る。最大辺 1920・品質 0.85（`ImagePreparer` と同じ）、
    /// EXIF / GPS なし（関所で読み直して確かめる）、ICC 付き。
    ///
    /// 撮影情報（EXIF の項目・丸めた座標・撮影日）は**原本から** `ImagePreparer.prepare` で
    /// 取る。ここが返すのは画素だけ
    func export(data: Data, recipe: PhotoRecipe) throws -> Data {
        try export(data: data, recipe: recipe, maxPixelSize: ImagePreparer.maxPixelSize,
                   quality: ImagePreparer.jpegQuality)
    }

    /// 端末の写真に保存する大きさ（長い辺）と品質。投稿（1920）より大きく残す（2026-12-14・ひゃんさんの
    /// 「保存する時も」）。4096 は 1,200 万画素の写真の長い辺と同じくらいで、古い端末でもメモリで落ちない大きさ
    static let libraryMaxPixelSize = 4096
    static let libraryJPEGQuality = 0.92

    /// 編集した写真を、端末の写真に保存する JPEG にする（長い辺 4096・品質 0.92）。
    /// 投稿と同じ関所（`encodeStripped`）を通すので、撮影情報と位置は付かない
    func exportForLibrary(data: Data, recipe: PhotoRecipe) throws -> Data {
        try export(data: data, recipe: recipe, maxPixelSize: Self.libraryMaxPixelSize,
                   quality: Self.libraryJPEGQuality)
    }

    /// 書き出しで読む大きさ（長い辺）の上限。4800万画素の写真（長い辺 8064）をそのまま読むと約200MBになるので、
    /// 6144（約110MB）で止める
    static let maxReadPixelSize = 6144

    /// 書き出しで読む大きさ（長い辺）。**切り抜いた写真は、仕上がりが `maxPixelSize` に届く大きさで読む**（2026-12-30）。
    /// 前は先に `maxPixelSize` まで縮めてから切っていたので、幅3分の1に切ると、4800万画素の写真でも幅 640 で投稿されていた。
    /// 元の写真がそれより小さければ、読む側（ImageIO）が元の大きさで止める
    static func readPixelSize(width: Double, height: Double, geometry: PhotoGeometry, maxPixelSize: Int) -> Int {
        guard width > 0, height > 0, maxPixelSize > 1 else { return maxPixelSize }
        let output = PhotoGeometryPlan.outputSize(width: width, height: height, geometry: geometry)
        let kept = max(output.width, output.height) / max(width, height)
        guard kept.isFinite, kept > 0, kept < 1 else { return maxPixelSize }
        // 縮めたときの1画素の丸めで `maxPixelSize` を超えないよう、1つ小さく見積もる
        let wanted = min(Double(maxReadPixelSize), Double(maxPixelSize - 1) / kept)
        return max(maxPixelSize, Int(wanted))
    }

    private static func exportReadSize(data: Data, geometry: PhotoGeometry, maxPixelSize: Int) -> Int {
        guard !geometry.isIdentity, let size = ImagePreparer.uprightSize(of: data) else { return maxPixelSize }
        return readPixelSize(width: size.width, height: size.height, geometry: geometry, maxPixelSize: maxPixelSize)
    }

    private func export(data: Data, recipe: PhotoRecipe, maxPixelSize: Int, quality: Double) throws -> Data {
        let read = Self.exportReadSize(data: data, geometry: recipe.sanitized.geometry, maxPixelSize: maxPixelSize)
        guard let loaded = Self.load(data: data, maxPixelSize: read) else {
            throw ImagePreparer.PrepareError.unreadable
        }
        let output = apply(recipe, to: loaded.image)
        guard let cgImage = context.createCGImage(output, from: output.extent,
                                                  format: .RGBA8, colorSpace: loaded.colorSpace),
              max(cgImage.width, cgImage.height) <= maxPixelSize else {
            throw ImagePreparer.PrepareError.encodeFailed
        }
        return try ImagePreparer.encodeStripped(cgImage) { try ImagePreparer.encodeJPEG($0, quality: quality) }
    }

    /// 投稿の本体にする1枚（投稿画面・`UploadViewModel`）。`source` は**編集の元**
    /// （選んだときの原本の一時ファイル。無ければ整えた本体）、`base` は原本から整えた1枚。
    ///
    /// - 本体: `export`（最大辺 1920・EXIF / GPS の関所 `encodeStripped` を通る）
    /// - 一覧用のサムネイル: **書き出した本体から**作る（`ImagePreparer.makeThumbnail`・同じ関所）
    /// - 代表色: 書き出した本体から取り直す（白黒のプリセットで地の色が浮かないように）
    /// - 撮影情報・ファイル名: `base` のまま（原本から読んだもの。書き出しは画素しか持たない）
    func exportPrepared(source: Data, recipe: PhotoRecipe, base: ImagePreparer.Prepared) throws -> ImagePreparer.Prepared {
        let data = try export(data: source, recipe: recipe)
        return base.replacingPixels(data: data,
                                    thumbnail: ImagePreparer.makeThumbnail(fromJPEG: data),
                                    dominantColor: DominantColorExtractor.hex(from: data))
    }

    /// 長い辺 `maxPixelSize` に縮めて読み、レシピを当てた絵（投稿画面の帯のサムネ・編集画面の見本）。
    /// 読めなければ nil
    func render(data: Data, recipe: PhotoRecipe, maxPixelSize: Int) -> CGImage? {
        guard let loaded = Self.load(data: data, maxPixelSize: maxPixelSize) else { return nil }
        return preview(recipe, loaded: loaded)
    }
}
