import Foundation

/// レシピ →「Core Image のフィルター名と引数の並び」。**純関数**（Core Image に触らない）。
/// 実際にフィルターを組むのは `PhotoRenderer`。ここを分けてあるのは、並びと数値の対応を
/// Linux のテストで確かめるため（本物の Core Image の見た目は Mac でしか見られない）。
///
/// **並び（2026-10-02 判断）**
/// 1. `CITemperatureAndTint` — 白の基準（ホワイトバランス）。カメラの現像と同じく最初に置く。
///    あとの露出・コントラストは「正しい白」を前提にした方が破綻しにくい
/// 2. `CIExposureAdjust` — 露出。Core Image の作業色空間（リニア）で掛け算するので、
///    カメラの露出と同じ効き方になる。明るさの土台なので、階調をいじる前に決める
/// 3. `CIHighlightShadowAdjust` — 明るい所を抑える・暗い所を起こす。露出を決めたあとの
///    明るさを見て効くものなので露出の後
/// 4. `CIColorControls` — コントラストと彩度。階調を整えたあとに全体の強さを決める
/// 5. `CIToneCurve` — プリセットの「見た目」（色あせた黒・S 字）。**最後に置く**——
///    コントラストのあとに置かないと、持ち上げた黒がコントラストで沈み、色あせが消える
///
/// **2026-12-14 に足した段**（Lightroom に近い細かさ・ひゃんさんの依頼）。上の並びに次を差し込む:
/// - 色かぶり（tint）は 1 の `CITemperatureAndTint` に一緒に渡す
/// - ノイズ軽減 `CINoiseReduction` は露出の後（ほかの調整でノイズが目立つ前にならす）
/// - 自然な彩度 `CIVibrance` は 4 の後
/// - 白レベル・黒レベル・かすみの除去（の黒の締め）・明るさのトーンカーブは 5 の曲線に重ねる
/// - 赤・緑・青のトーンカーブとカラーミキサーは色の表 `CIColorCubeWithColorSpace`（`PhotoColorLUT`）
/// - 明瞭度 `CIUnsharpMask`（大きい半径）→ シャープ `CISharpenLuminance` → 周辺光量 `CIVignetteEffect`
///   → 粒子（`grainFilter`・描く側で組む）。どれも仕上がりの枠で効くもの（切り抜きの後）
///
/// **2026-12-29 に足した段**（くわしくの2段目）:
/// - 色のノイズ（`colorNoiseFilter`）はいちばん前。カメラの現像と同じく、ほかの直しで目立つ前に落とす
/// - 影と光の色は、赤・緑・青の曲線とミキサーの後に、同じ色の表で当てる
/// - 「ざらつき防止」を使うシャープは `maskedSharpenFilter`（細かい段と平らな所を見分けて、平らな所を避ける）
/// - 範囲（`regionFilter`）は、写真全体の色が決まった後、明瞭度の前。範囲ごとの直しは、写真全体と同じ並びをもう一度使う
/// どれも描く側が組む。半径は長い辺に対する割合で決め、見本と書き出しで同じ効き方にする
/// 切り抜きと回転は並びの**前**に描く側が当てる（`PhotoGeometryPlan`）
///
/// **無変更の項目はフィルターを足さない。** 無編集のレシピなら空の並び（描く側は元の画像の
/// まま返す）。0 の調整でも Core Image は1段ぶんの計算と丸めをするため
enum PhotoRecipePlan {

    /// フィルターの引数の値。`CIVector` は `.vector` で表す（2つか4つの値）
    enum Value: Equatable {
        case number(Double)
        case vector([Double])
        /// 真偽の引数（`inputExtrapolate`）
        case flag(Bool)
        /// バイト列（色の表 `inputCubeData`）
        case data(Data)
        /// 色空間の名前（`inputColorSpace`。描く側で `CGColorSpace` にする）
        case colorSpace(String)
    }

    /// 粒子の段の名前。Core Image に1つのフィルターでは無いので、描く側（`PhotoRenderer`）が
    /// 乱数の絵を重ねて作る。引数は `amount`（濃さ）と `size`（粒の大きさ・画素）
    static let grainFilter = "JPGrain"

    /// 色のノイズの段の名前（描く側が組む）。引数は `amount`（0…1）と `radius`（ならす半径・画素）
    static let colorNoiseFilter = "JPColorNoise"
    /// 平らな所を避けるシャープの段の名前（描く側が組む）。引数は `CISharpenLuminance` の2つと、
    /// `masking`（避ける量・0…1）、`scale`（`pixelScale`）
    static let maskedSharpenFilter = "JPMaskedSharpen"

    /// 一部分だけ直す段の名前（描く側が組む・`PhotoRegion`）。引数は `index`（収めたレシピの `regions` の何番目か）
    static let regionFilter = "JPRegion"

    struct Step: Equatable {
        let filter: String
        let parameters: [String: Value]
    }

    /// これより小さいずれは「無変更」と見る（足し引きの丸めの誤差で 1 段足さない）
    static let epsilon = 1e-6

    // MARK: - 数値の対応（控えめに。写真が壊れない幅）

    /// 白の基準（K）。Core Image の `CITemperatureAndTint` の既定と同じ
    static let neutralKelvin = 6500.0
    /// 色温度の振れ幅（ミレッド）。±1 で 6500K から ±40 ミレッド
    /// （約 8800K / 約 5200K）。ケルビンは見た目に対して非線形なので、ミレッド（1e6/K）で
    /// 等しく振ると、暖・寒の効き方がそろう
    static let temperatureMireds = 40.0

    /// `CITemperatureAndTint` の inputNeutral（K）。**＋（暖かく）は高い K を申告する**——
    /// このフィルターは「写真は inputNeutral の光で撮られた」として inputTargetNeutral へ
    /// 直すので、青い光（高い K）で撮ったと言えば黄の側へ補正される。
    /// 向きは Apple の説明と一般の使われ方からの判断で、**実機の見た目では確かめていない**
    static func neutralKelvin(temperature t: Double) -> Double {
        let mired = 1e6 / neutralKelvin - t * temperatureMireds
        return 1e6 / mired
    }

    /// `CIColorControls` の inputContrast。±1 → 0.75…1.25（既定 1）
    static func contrastAmount(_ c: Double) -> Double { 1 + 0.25 * c }

    /// `CIColorControls` の inputSaturation。−1 → 0（白黒）、0 → 1、＋1 → 1.5。
    /// 下げる側は白黒まで届かせ、上げる側は肌が赤く転ばない 1.5 で止める
    static func saturationAmount(_ s: Double) -> Double { s >= 0 ? 1 + 0.5 * s : 1 + s }

    /// `CIHighlightShadowAdjust` の inputHighlightAmount（既定 1・下げると明るい所が抑えられる）。
    /// −1 → 0.3（Apple のつまみの下限）。**このフィルターは明るい所を上げられない**ので、
    /// ＋の側は色の曲線の上の方を持ち上げて作る（`highlightLift`）
    static func highlightAmount(_ h: Double) -> Double { h < 0 ? 1 + 0.7 * h : 1 }

    /// `CIHighlightShadowAdjust` の inputShadowAmount（既定 0・幅 −1…1）。
    /// 全幅は使わず ±0.6 に止める（影を起こし過ぎると灰色に浮く）
    static func shadowAmount(_ s: Double) -> Double { 0.6 * s }

    /// 明るい所を上げる（＋の highlights）ための曲線のずれ。0.75 の点を最大 +0.06、
    /// 0.5 の点を +0.02。白（1）は動かさない（白飛びを増やさない）
    static func highlightLift(_ h: Double) -> PhotoToneCurve {
        guard h > 0 else { return .identity }
        return PhotoToneCurve(ys: [0, 0.25, 0.5 + 0.02 * h, 0.75 + 0.06 * h, 1])
    }

    /// `CITemperatureAndTint` の inputNeutral の色かぶり。＋1 でマゼンタへ 50。
    /// 色温度と同じ考え（「写真は緑の光で撮った」と申告するとマゼンタの側へ直る）。
    /// 向きは Mac の試験（`PhotoRendererExportTests`）で確かめる
    static func tintAmount(_ t: Double) -> Double { 50 * t }

    /// 白レベル・黒レベルの曲線のずれ。白は明るい所（0.75 の点と白の点）、黒は暗い所（黒の点と 0.25 の点）を動かす
    static func whitesBlacksCurve(whites w: Double, blacks b: Double) -> PhotoToneCurve {
        PhotoToneCurve(ys: [0.10 * max(b, 0),
                            0.25 + 0.05 * b,
                            0.5 + 0.01 * (w + b),
                            0.75 + 0.06 * w,
                            1 + 0.15 * min(w, 0)])
    }

    /// かすみの除去の曲線のずれ。＋は暗い所を締め、−は黒を持ち上げて霞ませる
    static func dehazeCurve(_ d: Double) -> PhotoToneCurve {
        d >= 0 ? PhotoToneCurve(ys: [0, 0.25 - 0.04 * d, 0.5 - 0.01 * d, 0.75, 1])
               : PhotoToneCurve(ys: [0.12 * -d, 0.25 + 0.05 * -d, 0.5 + 0.02 * -d, 0.75, 1])
    }

    /// かすみの除去がコントラスト・彩度に足す分
    static func dehazeContrast(_ d: Double) -> Double { 0.3 * d }
    static func dehazeSaturation(_ d: Double) -> Double { 0.25 * d }

    /// 写真の長い辺（画素）に対する倍率。半径を「長い辺 1920 の写真での値」で決め、大きさに合わせる
    /// （プレビューと書き出しで効き方をそろえる）
    static func pixelScale(longSide: Double) -> Double {
        guard longSide.isFinite, longSide > 0 else { return 1 }
        return longSide / 1920
    }

    /// 明瞭度の `CIUnsharpMask`。半径は長い辺の 2%（細部ではなく、面の明暗の差を強める）
    static func clarityRadius(longSide: Double) -> Double { max(2, 0.02 * longSide) }
    static func clarityIntensity(_ c: Double) -> Double { 0.6 * c }

    /// シャープの `CISharpenLuminance`
    static func sharpness(_ s: Double) -> Double { 1.2 * s }
    /// `width` は「線の太さ」（−1…+1）
    static func sharpenRadius(longSide: Double, width: Double = 0) -> Double {
        max(0.5, 1.5 * factor(width) * pixelScale(longSide: longSide))
    }

    /// 0 で 1 倍、±1 で 約2.3倍と 約0.43倍（粒の大きさとシャープの線の太さ）
    static func factor(_ value: Double) -> Double { pow(2, 1.2 * value) }

    /// ノイズ軽減の `CINoiseReduction`（既定の 0.02 の倍まで）
    static func noiseLevel(_ n: Double) -> Double { 0.04 * n }

    /// 色のノイズをならす半径（画素）。長い辺の約 0.3%
    static func colorNoiseRadius(longSide: Double) -> Double { max(1, 6 * pixelScale(longSide: longSide)) }

    /// 周辺光量の `CIVignetteEffect` の強さ（−で暗く。Core Image は＋で暗くなるので向きを返す）
    static func vignetteIntensity(_ v: Double) -> Double { -v }
    /// 効き始める所（中心から四隅までの割合）。0 で 75%、広げると 40%、狭めると 95%
    static func vignetteStart(spread s: Double) -> Double { 0.75 - (s > 0 ? 0.35 : 0.2) * s }

    /// 粒の大きさ（画素）。写真に対していつも同じ割合にするが、1画素より小さくは描けない。`size` は「粒の大きさ」（−1…+1）
    static func grainSize(longSide: Double, size: Double = 0) -> Double {
        max(1, idealGrainSize(longSide: longSide, size: size))
    }
    /// 粒子の濃さ。粒を1画素に広げて描く小さい絵（編集画面の見本など）では、広げた分だけ薄くする
    /// ——濃さ × 粒の大きさ ÷ 長い辺 が同じなら、同じ大きさに縮めて見たときの粒の強さがそろう
    static func grainAmount(_ g: Double, longSide: Double, size: Double = 0) -> Double {
        0.12 * g * min(1, idealGrainSize(longSide: longSide, size: size))
    }
    private static func idealGrainSize(longSide: Double, size: Double) -> Double {
        1.4 * factor(size) * pixelScale(longSide: longSide)
    }

    // MARK: - 解く

    /// レシピを最終の見た目に解く: **フィルム（強さで薄めたもの）＋つまみの値**を足し、幅に収める。
    /// 「今の色を残す」（`PhotoEditScreen.currentLook`）もこれを使う（切り抜きと回転は入らない）
    static func resolve(_ recipe: PhotoRecipe) -> PhotoLook {
        let r = recipe.sanitized
        let film = r.preset.flatMap { choice in choice.resolvedLook?.scaled(by: choice.strength) }
        return (film ?? .identity).adding(r.sliders)
    }

    /// フィルターの並び。無編集なら空。`originX`・`originY`・`width`・`height` は**切り抜いた後の**
    /// 写真の枠（画素・明瞭度とシャープの半径、周辺光量の中心に使う）
    static func steps(for recipe: PhotoRecipe, originX: Double = 0, originY: Double = 0,
                      width: Double = 1920, height: Double = 1280) -> [Step] {
        let a = resolve(recipe)
        func changed(_ v: Double) -> Bool { abs(v) > epsilon }
        let longSide = max(width, height)
        var steps: [Step] = []

        if changed(a.colorNoise) {
            steps.append(Step(filter: colorNoiseFilter, parameters: [
                "amount": .number(a.colorNoise),
                "radius": .number(colorNoiseRadius(longSide: longSide)),
            ]))
        }

        if changed(a.temperature) || changed(a.tint) {
            steps.append(Step(filter: "CITemperatureAndTint", parameters: [
                "inputNeutral": .vector([neutralKelvin(temperature: a.temperature), tintAmount(a.tint)]),
                "inputTargetNeutral": .vector([neutralKelvin, 0]),
            ]))
        }
        if changed(a.exposure) {
            steps.append(Step(filter: "CIExposureAdjust", parameters: ["inputEV": .number(a.exposure)]))
        }
        if changed(a.noiseReduction) {
            steps.append(Step(filter: "CINoiseReduction", parameters: [
                "inputNoiseLevel": .number(noiseLevel(a.noiseReduction)),
                "inputSharpness": .number(0.4),
            ]))
        }
        if a.highlights < -epsilon || changed(a.shadows) {
            steps.append(Step(filter: "CIHighlightShadowAdjust", parameters: [
                "inputHighlightAmount": .number(highlightAmount(a.highlights)),
                "inputShadowAmount": .number(shadowAmount(a.shadows)),
            ]))
        }
        let contrast = PhotoRecipe.clamp(a.contrast + dehazeContrast(a.dehaze), PhotoRecipe.unitRange)
        let saturation = PhotoRecipe.clamp(a.saturation + dehazeSaturation(a.dehaze), PhotoRecipe.unitRange)
        if changed(contrast) || changed(saturation) {
            steps.append(Step(filter: "CIColorControls", parameters: [
                "inputContrast": .number(contrastAmount(contrast)),
                "inputSaturation": .number(saturationAmount(saturation)),
                "inputBrightness": .number(0),
            ]))
        }
        if changed(a.vibrance) {
            steps.append(Step(filter: "CIVibrance", parameters: ["inputAmount": .number(a.vibrance)]))
        }
        let curve = a.curve
            .adding(highlightLift(a.highlights))
            .adding(whitesBlacksCurve(whites: a.whites, blacks: a.blacks))
            .adding(dehazeCurve(a.dehaze))
            .adding(a.curves.master)
        if zip(curve.ys, PhotoToneCurve.xs).contains(where: { changed($0 - $1) }) {
            // **0…1 の外を切り詰めない**（iOS 17 の `extrapolate`。既定は false）。
            // 作業色空間は拡張リニア sRGB で、P3 の鮮やかな色は 0…1 の外にある。
            // 切り詰めると、曲線を通しただけで P3 の赤や緑が sRGB の域に潰れる（2026-10-02 のレビュー）
            var parameters: [String: Value] = ["inputExtrapolate": .flag(true)]
            for (i, (x, y)) in zip(PhotoToneCurve.xs, curve.ys).enumerated() {
                parameters["inputPoint\(i)"] = .vector([x, y])
            }
            steps.append(Step(filter: "CIToneCurve", parameters: parameters))
        }
        if PhotoColorLUT.isNeeded(curves: a.curves, mixer: a.mixer, grading: a.grading) {
            steps.append(Step(filter: "CIColorCubeWithColorSpace", parameters: [
                "inputCubeDimension": .number(Double(PhotoColorLUT.dimension)),
                "inputCubeData": .data(PhotoColorLUT.cubeData(curves: a.curves, mixer: a.mixer, grading: a.grading)),
                "inputColorSpace": .colorSpace(PhotoColorLUT.colorSpaceName),
            ]))
        }
        for (index, region) in recipe.sanitized.regions.enumerated() where region.changesPicture {
            steps.append(Step(filter: regionFilter, parameters: ["index": .number(Double(index))]))
        }
        if changed(a.clarity) {
            steps.append(Step(filter: "CIUnsharpMask", parameters: [
                "inputRadius": .number(clarityRadius(longSide: longSide)),
                "inputIntensity": .number(clarityIntensity(a.clarity)),
            ]))
        }
        if changed(a.sharpness) {
            var parameters: [String: Value] = [
                "inputSharpness": .number(sharpness(a.sharpness)),
                "inputRadius": .number(sharpenRadius(longSide: longSide, width: a.sharpenRadius)),
            ]
            let masks = changed(a.sharpenMasking)
            if masks {
                parameters["masking"] = .number(a.sharpenMasking)
                parameters["scale"] = .number(pixelScale(longSide: longSide))
            }
            steps.append(Step(filter: masks ? maskedSharpenFilter : "CISharpenLuminance", parameters: parameters))
        }
        if changed(a.vignette) {
            steps.append(Step(filter: "CIVignetteEffect", parameters: [
                "inputCenter": .vector([originX + width / 2, originY + height / 2]),
                "inputRadius": .number(vignetteStart(spread: a.vignetteSpread) * (width * width + height * height).squareRoot() / 2),
                "inputIntensity": .number(vignetteIntensity(a.vignette)),
                "inputFalloff": .number(0.6),
            ]))
        }
        if changed(a.grain) {
            steps.append(Step(filter: grainFilter, parameters: [
                "amount": .number(grainAmount(a.grain, longSide: longSide, size: a.grainSize)),
                "size": .number(grainSize(longSide: longSide, size: a.grainSize)),
            ]))
        }
        return steps
    }
}
