import Foundation

/// 写真の編集画面の札と道具（**純**）。2026-12-14（ひゃんさん「写真の編集機能を Lightroom ぐらいに」）に
/// 「フィルム」「調整」の2つから、**フィルム・明るさ・色・効果・切り抜き**の5つに分けた。
///
/// 札の名前は Lightroom の「ライト」「カラー」ではなく、初めて見て分かるふつうの言葉にした
/// （CLAUDE.md「平易で自然な日本語」）。
///
/// 2026-12-29（owner 承認）: この5つに「範囲」を足した6つは「くわしく」の札。札の中はつまみを縦に並べた列で、つまみでは足りない道具
/// （トーンカーブ、色ごと）は、行を押すと専用の板に替わる。**道具を足すときは `Tab.items` に1行足す**
/// （つまみなら `Adjustment`、専用の板なら `Board`）。「かんたん」の札は `SimpleTab`
extension PhotoEditScreen {

    /// 札。`adjust` の名前は UI テストの目印（`photoEdit.tab.adjust`）を変えないために残した（今は「明るさ」）
    enum Tab: String, CaseIterable, Equatable, PagedTab {
        case film, adjust, color, effects, region, crop

        var tabTitle: String {
            switch self {
            case .film: return L("フィルム", "Film")
            case .adjust: return L("明るさ", "Light")
            case .color: return L("色", "Color")
            case .effects: return L("効果", "Effects")
            case .region: return L("範囲", "Area")
            case .crop: return L("切り抜き", "Crop")
            }
        }

        var tabIdentifier: String { "photoEdit.tab.\(rawValue)" }

        /// 札の中の行の並び（フィルム、範囲、切り抜きは専用の中身を持つ）。親の下に開く項目（`Adjustment.children`）も入れてあり、
        /// 閉じている間は画面が外す（`PhotoEditScreen.rows`）
        var items: [Item] {
            switch self {
            case .film, .region, .crop: return []
            case .adjust:
                return [.exposure, .contrast, .highlights, .shadows, .whites, .blacks].map(Item.adjustment) + [.board(.curve)]
            case .color:
                return [.whitePicker, .board(.grading)] + [.temperature, .tint, .vibrance, .saturation].map(Item.adjustment) + [.board(.mixer)]
            case .effects:
                return [.clarity, .dehaze, .vignette, .grain, .sharpness, .noiseReduction]
                    .flatMap { [$0] + $0.children }.map(Item.adjustment)
            }
        }
    }

    /// 札の中の行1つ。つまみ1本の項目か、押すと開く専用の板か、写真の白い所を選ぶ行
    enum Item: Hashable, Identifiable {
        case adjustment(Adjustment)
        case board(Board)
        case whitePicker

        var id: String {
            switch self {
            case .adjustment(let a): return a.rawValue
            case .board(let b): return b.rawValue
            case .whitePicker: return "whitePicker"
            }
        }

        var identifier: String { "photoEdit.item.\(id)" }

        var label: String {
            switch self {
            case .adjustment(let a): return a.label
            case .board(let b): return b.label
            case .whitePicker: return L("白い所を選んで色を合わせる", "Pick something white")
            }
        }

        func isChanged(in recipe: PhotoRecipe) -> Bool {
            switch self {
            case .adjustment(let a): return a.isChanged(in: recipe)
            case .board(let b): return b.isChanged(in: recipe)
            case .whitePicker: return false
            }
        }

        /// 読み上げ（「露出、変えてあります」。ストーリーの道具と同じ言い方）
        func accessibilityLabel(changed: Bool) -> String {
            changed ? L("\(label)、変えてあります", "\(label), adjusted") : label
        }
    }

    /// 専用の板（道具の段の中で、行の列の代わりに開く）
    enum Board: String, Hashable {
        case curve, mixer, grading

        var label: String {
            switch self {
            case .curve: return L("トーンカーブ", "Curve")
            case .mixer: return L("色ごと", "Color mix")
            case .grading: return L("影と光の色", "Color grading")
            }
        }

        func isChanged(in recipe: PhotoRecipe) -> Bool {
            switch self {
            case .curve: return !recipe.sanitized.curves.isIdentity
            case .mixer: return !recipe.sanitized.mixer.isIdentity
            case .grading: return !recipe.sanitized.grading.isIdentity
            }
        }
    }

    /// つまみ1本の項目（並びは `Tab.items`）
    enum Adjustment: String, CaseIterable, Identifiable, Equatable {
        case exposure, contrast, highlights, shadows, whites, blacks
        case temperature, tint, vibrance, saturation
        case clarity, dehaze, vignette, grain, sharpness, noiseReduction
        // 2026-12-29: 親の項目の下に開く細かい所（`children`）
        case vignetteSpread, grainSize, sharpenRadius, sharpenMasking, colorNoise

        var id: String { rawValue }

        var label: String {
            switch self {
            case .exposure: return L("露出", "Exposure")
            case .contrast: return L("コントラスト", "Contrast")
            case .highlights: return L("ハイライト", "Highlights")
            case .shadows: return L("シャドウ", "Shadows")
            case .whites: return L("白レベル", "Whites")
            case .blacks: return L("黒レベル", "Blacks")
            case .temperature: return L("色温度", "Warmth")
            case .tint: return L("色かぶり", "Tint")
            case .vibrance: return L("自然な彩度", "Vibrance")
            case .saturation: return L("彩度", "Saturation")
            case .clarity: return L("明瞭度", "Clarity")
            case .dehaze: return L("かすみの除去", "Dehaze")
            case .vignette: return L("周辺光量", "Vignette")
            case .grain: return L("粒子", "Grain")
            case .sharpness: return L("シャープ", "Sharpen")
            case .noiseReduction: return L("ノイズ軽減", "Noise")
            case .vignetteSpread: return L("広がり", "Spread")
            case .grainSize: return L("粒の大きさ", "Size")
            case .sharpenRadius: return L("線の太さ", "Radius")
            case .sharpenMasking: return L("ざらつき防止", "Masking")
            case .colorNoise: return L("色のノイズ", "Color noise")
            }
        }

        /// この項目の下に開く細かい所
        var children: [Adjustment] {
            switch self {
            case .vignette: return [.vignetteSpread]
            case .grain: return [.grainSize]
            case .sharpness: return [.sharpenRadius, .sharpenMasking]
            case .noiseReduction: return [.colorNoise]
            default: return []
            }
        }

        /// どの項目の下に開くか（ふつうの項目は nil）
        var parent: Adjustment? { Self.allCases.first { $0.children.contains(self) } }

        /// 読み上げの名前（「広がり」だけでは何の広がりか分からない）
        var spokenLabel: String {
            guard let parent else { return label }
            return L("\(parent.label)の\(label)", "\(parent.label) \(label)")
        }

        private var keyPath: WritableKeyPath<PhotoRecipe, Double> {
            switch self {
            case .exposure: return \.exposure
            case .contrast: return \.contrast
            case .highlights: return \.highlights
            case .shadows: return \.shadows
            case .whites: return \.whites
            case .blacks: return \.blacks
            case .temperature: return \.temperature
            case .tint: return \.tint
            case .vibrance: return \.vibrance
            case .saturation: return \.saturation
            case .clarity: return \.clarity
            case .dehaze: return \.dehaze
            case .vignette: return \.vignette
            case .grain: return \.grain
            case .sharpness: return \.sharpness
            case .noiseReduction: return \.noiseReduction
            case .vignetteSpread: return \.vignetteSpread
            case .grainSize: return \.grainSize
            case .sharpenRadius: return \.sharpenRadius
            case .sharpenMasking: return \.sharpenMasking
            case .colorNoise: return \.colorNoise
            }
        }

        /// 片側だけの項目（0…100）。粒子、シャープ、ノイズ軽減などは「足すだけ」で、負の向きが無い
        var isOneSided: Bool { [.grain, .sharpness, .noiseReduction, .sharpenMasking, .colorNoise].contains(self) }

        /// 絵に効くか。親の効き方だけを決める項目（粒の大きさなど・`PhotoRecipe.helperKeys`）は、
        /// フィルムも足した後の親が 0 なら効かない
        func matters(in look: PhotoLook) -> Bool {
            switch self {
            case .vignetteSpread: return look.vignette != 0
            case .grainSize: return look.grain != 0
            case .sharpenRadius, .sharpenMasking: return look.sharpness != 0
            default: return true
            }
        }

        /// つまみの幅
        var sliderRange: ClosedRange<Double> {
            isOneSided ? PhotoEditScreen.strengthSliderRange : PhotoEditScreen.adjustmentSliderRange
        }

        /// レシピの値（露出は EV・ほかは −1…+1 か 0…1）
        func value(in recipe: PhotoRecipe) -> Double { recipe[keyPath: keyPath] }

        func setting(_ value: Double, in recipe: PhotoRecipe) -> PhotoRecipe {
            var next = recipe
            next[keyPath: keyPath] = value
            return next.sanitized
        }

        /// レシピの値の幅の端（つまみの端の 100 がここに当たる）
        private var unit: Double {
            self == .exposure ? PhotoRecipe.exposureRange.upperBound : PhotoRecipe.unitRange.upperBound
        }

        /// つまみの位置（−100…+100 か 0…100）
        func sliderValue(in recipe: PhotoRecipe) -> Double {
            PhotoRecipe.clamp(value(in: recipe) / unit * 100, sliderRange)
        }

        /// つまみの位置 → レシピの値。**整数に丸める**（表示する値と描く値をそろえる）
        func recipeValue(slider: Double) -> Double {
            PhotoRecipe.clamp(slider, sliderRange).rounded() / 100 * unit
        }

        /// 変えてあるか（つまみの表示で 0 でない）。名前と値を真鍮にするかを決める
        func isChanged(in recipe: PhotoRecipe) -> Bool {
            sliderValue(in: recipe).rounded() != 0
        }
    }

    /// 色ごとの調整の3本（色相・彩度・明るさ）
    enum MixerPart: String, CaseIterable, Identifiable, Equatable {
        case hue, saturation, luminance

        var id: String { rawValue }

        var label: String {
            switch self {
            case .hue: return L("色相", "Hue")
            case .saturation: return L("彩度", "Saturation")
            case .luminance: return L("明るさ", "Luminance")
            }
        }

        func value(in shift: PhotoColorShift) -> Double {
            switch self {
            case .hue: return shift.hue
            case .saturation: return shift.saturation
            case .luminance: return shift.luminance
            }
        }

        func setting(_ value: Double, in shift: PhotoColorShift) -> PhotoColorShift {
            var next = shift
            switch self {
            case .hue: next.hue = value
            case .saturation: next.saturation = value
            case .luminance: next.luminance = value
            }
            return next.sanitized
        }
    }
}
