import Foundation

/// 写真の編集画面の札と道具（**純**）。2026-12-14（ひゃんさん「写真の編集機能を Lightroom ぐらいに」）に
/// 「フィルム」「調整」の2つから、**フィルム・明るさ・色・効果・切り抜き**の5つに分けた。
///
/// 札の名前は Lightroom の「ライト」「カラー」ではなく、初めて見て分かるふつうの言葉にした
/// （CLAUDE.md「平易で自然な日本語」）。それぞれの札の中は、今の調整と同じ「丸い印の横の列 → つまみ」の形。
/// つまみでは足りない道具（トーンカーブ・色ごとの調整）だけ、印を押すと専用の板に替わる
extension PhotoEditScreen {

    /// 札。`adjust` の名前は UI テストの目印（`photoEdit.tab.adjust`）を変えないために残した（今は「明るさ」）
    enum Tab: String, CaseIterable, Equatable, PagedTab {
        case film, adjust, color, effects, crop

        var tabTitle: String {
            switch self {
            case .film: return L("フィルム", "Film")
            case .adjust: return L("明るさ", "Light")
            case .color: return L("色", "Color")
            case .effects: return L("効果", "Effects")
            case .crop: return L("切り抜き", "Crop")
            }
        }

        var tabIdentifier: String { "photoEdit.tab.\(rawValue)" }

        /// 札の中の印の並び（フィルムと切り抜きは印の列を持たない）
        var items: [Item] {
            switch self {
            case .film, .crop: return []
            case .adjust:
                return [.exposure, .contrast, .highlights, .shadows, .whites, .blacks].map(Item.adjustment) + [.curve]
            case .color:
                return [.temperature, .tint, .vibrance, .saturation].map(Item.adjustment) + [.mixer]
            case .effects:
                return [.clarity, .dehaze, .vignette, .grain, .sharpness, .noiseReduction].map(Item.adjustment)
            }
        }
    }

    /// 札の中で選ぶもの。つまみ1本の項目か、専用の板（トーンカーブ・色ごとの調整）
    enum Item: Hashable, Identifiable {
        case adjustment(Adjustment)
        case curve
        case mixer

        var id: String {
            switch self {
            case .adjustment(let a): return a.rawValue
            case .curve: return "curve"
            case .mixer: return "mixer"
            }
        }

        var label: String {
            switch self {
            case .adjustment(let a): return a.label
            case .curve: return L("トーンカーブ", "Curve")
            case .mixer: return L("色ごと", "Color mix")
            }
        }

        var symbol: String {
            switch self {
            case .adjustment(let a): return a.symbol
            case .curve: return "point.topleft.down.to.point.bottomright.curvepath"
            case .mixer: return "paintpalette"
            }
        }

        func isChanged(in recipe: PhotoRecipe) -> Bool {
            switch self {
            case .adjustment(let a): return a.isChanged(in: recipe)
            case .curve: return !recipe.sanitized.curves.isIdentity
            case .mixer: return !recipe.sanitized.mixer.isIdentity
            }
        }

        /// 読み上げ（「露出、変えてあります」。ストーリーの道具と同じ言い方）
        func accessibilityLabel(changed: Bool) -> String {
            changed ? L("\(label)、変えてあります", "\(label), adjusted") : label
        }
    }

    /// つまみ1本の項目（並びは `Tab.items`）
    enum Adjustment: String, CaseIterable, Identifiable, Equatable {
        case exposure, contrast, highlights, shadows, whites, blacks
        case temperature, tint, vibrance, saturation
        case clarity, dehaze, vignette, grain, sharpness, noiseReduction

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
            }
        }

        /// SF Symbols の名前
        var symbol: String {
            switch self {
            case .exposure: return "sun.max"
            case .contrast: return "circle.lefthalf.filled"
            case .highlights: return "circle.tophalf.filled"
            case .shadows: return "circle.bottomhalf.filled"
            case .whites: return "sun.max.circle"
            case .blacks: return "moon.circle"
            case .temperature: return "thermometer.medium"
            case .tint: return "eyedropper"
            case .vibrance: return "drop.halffull"
            case .saturation: return "drop"
            case .clarity: return "circle.grid.cross"
            case .dehaze: return "cloud.sun"
            case .vignette: return "smallcircle.filled.circle"
            case .grain: return "circle.grid.3x3"
            case .sharpness: return "triangle"
            case .noiseReduction: return "wand.and.rays"
            }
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
            }
        }

        /// この項目が並ぶ札
        var tab: Tab {
            Tab.allCases.first { $0.items.contains(.adjustment(self)) } ?? .adjust
        }

        /// 片側だけの項目（0…100）。粒子・シャープ・ノイズ軽減は「足すだけ」で、負の向きが無い
        var isOneSided: Bool { self == .grain || self == .sharpness || self == .noiseReduction }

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

        /// 変えてあるか（つまみの表示で 0 でない）。真鍮の点とアイコンの色を決める
        func isChanged(in recipe: PhotoRecipe) -> Bool {
            sliderValue(in: recipe).rounded() != 0
        }

        /// 読み上げ（「露出、変えてあります」）
        func accessibilityLabel(changed: Bool) -> String {
            Item.adjustment(self).accessibilityLabel(changed: changed)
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
