import Foundation

/// フィルムの中身（2026-12-29・組ごと）。並びは画面の順。決まりは `PhotoPresets`、画面に出す組は `PhotoPresets.groups`。
///
/// どれも写真12枚（海、街、花、紅葉、雪、市場、人など）に強さ 1 で当て、見比べて決めた自作の値。
/// 最初の8つ（夕凪、旅の葉書、朝の青、港町、夏草、薄霞、墨、銀の朝）は値を変えない（`PhotoLookTests`）
extension PhotoPresets {

    /// 赤、緑、青の曲線
    private static func curves(_ red: [Double], _ green: [Double], _ blue: [Double]) -> PhotoCurves {
        PhotoCurves(red: PhotoToneCurve(ys: red), green: PhotoToneCurve(ys: green), blue: PhotoToneCurve(ys: blue))
    }

    /// 色ごとのずらし（色相、彩度、明るさ）
    private static func mixer(_ shifts: [PhotoColorBand: (Double, Double, Double)]) -> PhotoColorMixer {
        var mixer = PhotoColorMixer()
        for (band, shift) in shifts {
            mixer[band] = PhotoColorShift(hue: shift.0, saturation: shift.1, luminance: shift.2)
        }
        return mixer
    }

    /// 旅の光
    static let travelLight: [PhotoPreset] = [
        // 色はそのまま、明るくすっきり。迷ったらこれ
        PhotoPreset(id: "departure", nameJa: "旅立ち", nameEn: "Departure",
            look: PhotoLook(exposure: 0.2, highlights: -0.25, shadows: 0.25, vibrance: 0.3,
                            clarity: 0.15,
                            curves: curves([0, 0.245, 0.533, 0.79, 1],
                                           [0, 0.245, 0.533, 0.79, 1],
                                           [0, 0.248, 0.533, 0.79, 1]))),
        // 明るい所に琥珀色の日差し。昼すぎの景色と散歩に
        PhotoPreset(id: "golden", nameJa: "金色の午後", nameEn: "Golden Hour",
            look: PhotoLook(exposure: 0.14, temperature: 0.28, vibrance: 0.15,
                            curves: curves([0, 0.25, 0.555, 0.825, 1],
                                           [0, 0.24, 0.51, 0.77, 0.98],
                                           [0.015, 0.23, 0.465, 0.71, 0.92]),
                            mixer: mixer([.orange: (0.05, -0.05, 0.08), .yellow: (-0.2, 0.05, 0.05), .green: (-0.3, 0, 0)]))),
        // 黄寄りで空の色を残す。夕方の景色に
        PhotoPreset(id: "dusk", nameJa: "夕凪", nameEn: "Evening Calm",
            look: PhotoLook(contrast: 0.1, saturation: 0.15, temperature: 0.55, highlights: -0.2,
                            curve: PhotoToneCurve(ys: [0, 0.23, 0.5, 0.78, 1]))),
        // 影は紫、光は橙。日が沈むころの空に
        PhotoPreset(id: "afterglow", nameJa: "茜空", nameEn: "Afterglow",
            look: PhotoLook(exposure: 0.06, vibrance: 0.1,
                            curves: curves([0.015, 0.25, 0.54, 0.815, 1],
                                           [0.003, 0.22, 0.48, 0.755, 0.97],
                                           [0.04, 0.285, 0.525, 0.74, 0.9]),
                            mixer: mixer([.red: (0.1, -0.1, 0.03), .orange: (0.05, 0, 0.05), .yellow: (-0.25, 0.1, 0),
                                          .blue: (0.12, 0, -0.05)]))),
        // 暖かく少し色あせ。町並みに
        PhotoPreset(id: "postcard", nameJa: "旅の葉書", nameEn: "Postcard",
            look: PhotoLook(contrast: 0.1, saturation: -0.15, temperature: 0.3,
                            curve: PhotoToneCurve(ys: [0.06, 0.28, 0.52, 0.74, 0.92]))),
    ]

    /// 海と空
    static let seaAndSky: [PhotoPreset] = [
        // 海が明るい青緑に。浜辺と晴れた空に
        PhotoPreset(id: "lagoon", nameJa: "南の海", nameEn: "Lagoon",
            look: PhotoLook(exposure: 0.18, vibrance: 0.2,
                            curves: curves([0, 0.23, 0.51, 0.78, 1],
                                           [0, 0.25, 0.53, 0.79, 1],
                                           [0, 0.25, 0.53, 0.795, 1]),
                            mixer: mixer([.green: (0.2, 0, 0), .aqua: (-0.1, 0.3, 0.15), .blue: (-0.38, 0.15, 0.12)]))),
        // 白く明るい、淡い色。海辺と白い建物に
        PhotoPreset(id: "whitesand", nameJa: "白い波", nameEn: "White Waves",
            look: PhotoLook(exposure: 0.35, highlights: -0.25, shadows: 0.3,
                            curves: curves([0.02, 0.31, 0.59, 0.83, 1],
                                           [0.022, 0.315, 0.6, 0.835, 1],
                                           [0.03, 0.33, 0.615, 0.845, 1]),
                            mixer: mixer([.red: (0, -0.1, 0), .orange: (0, -0.2, 0.1), .yellow: (0, -0.3, 0.1),
                                          .green: (0, -0.3, 0.1), .aqua: (0, -0.1, 0.2), .blue: (-0.2, -0.2, 0.25)]))),
        // 青寄りで軽い空気。朝の海と空に
        PhotoPreset(id: "morning", nameJa: "朝の青", nameEn: "Blue Morning",
            look: PhotoLook(exposure: 0.15, saturation: -0.1, temperature: -0.45, shadows: 0.2,
                            curve: PhotoToneCurve(ys: [0.04, 0.27, 0.52, 0.76, 1]))),
        // 締まった影と鮮やかな青。港と海に
        PhotoPreset(id: "harbor", nameJa: "港町", nameEn: "Harbor",
            look: PhotoLook(contrast: 0.25, saturation: 0.2, temperature: -0.2, highlights: -0.3,
                            curve: PhotoToneCurve(ys: [0, 0.24, 0.5, 0.76, 1]))),
        // 影に青緑を沈めた静かな色。水族館と雨の日に
        PhotoPreset(id: "deepsea", nameJa: "深い海", nameEn: "Deep Sea",
            look: PhotoLook(saturation: -0.1,
                            curves: curves([0, 0.15, 0.4, 0.69, 0.93],
                                           [0.01, 0.225, 0.475, 0.745, 0.97],
                                           [0.03, 0.265, 0.505, 0.75, 0.96]),
                            mixer: mixer([.yellow: (-0.1, -0.35, 0), .green: (0.45, -0.25, -0.15), .aqua: (0.05, 0, -0.15),
                                          .blue: (-0.35, -0.05, -0.25)]))),
    ]

    /// 街と夜
    static let cityAndNight: [PhotoPreset] = [
        // 影は青緑、明かりは琥珀色。夕暮れから夜の街に
        PhotoPreset(id: "city-dusk", nameJa: "宵の街", nameEn: "City Dusk",
            look: PhotoLook(vibrance: 0.12,
                            curves: curves([0, 0.2, 0.5, 0.79, 1],
                                           [0.005, 0.235, 0.5, 0.76, 0.99],
                                           [0.035, 0.275, 0.5, 0.7, 0.92]),
                            mixer: mixer([.orange: (0, 0.12, 0.05), .aqua: (0, 0.1, 0), .blue: (-0.3, 0.05, -0.05)]))),
        // 灯りをこっくり暖かく。提灯や窓の明かりに
        PhotoPreset(id: "lamplight", nameJa: "街あかり", nameEn: "Lamplight",
            look: PhotoLook(temperature: 0.22, highlights: -0.25,
                            curves: curves([0.01, 0.255, 0.54, 0.81, 1],
                                           [0, 0.235, 0.5, 0.76, 0.98],
                                           [0, 0.21, 0.45, 0.7, 0.93]),
                            mixer: mixer([.orange: (0, 0.1, 0.12), .yellow: (-0.25, 0.15, 0.1), .blue: (0, -0.2, -0.15)]))),
        // 藍色に沈む夜。夜景や青い時間に
        PhotoPreset(id: "late-night", nameJa: "夜更け", nameEn: "Late Night",
            look: PhotoLook(exposure: -0.08, temperature: -0.35,
                            curves: curves([0.005, 0.18, 0.435, 0.75, 1],
                                           [0.015, 0.215, 0.475, 0.77, 1],
                                           [0.075, 0.305, 0.55, 0.8, 1]),
                            mixer: mixer([.orange: (0, 0.2, 0.1), .yellow: (-0.1, 0.1, 0.05), .blue: (0.12, 0.12, 0)]))),
        // すっと冷えた空気。ぬれた道やビルに
        PhotoPreset(id: "after-rain", nameJa: "雨上がり", nameEn: "After Rain",
            look: PhotoLook(saturation: -0.3, temperature: -0.34, clarity: 0.08,
                            curves: curves([0, 0.195, 0.465, 0.765, 0.99],
                                           [0.005, 0.225, 0.5, 0.785, 1],
                                           [0.03, 0.255, 0.535, 0.81, 1]),
                            mixer: mixer([.red: (0, 0.25, 0), .orange: (0, 0.1, 0.05), .green: (0.2, -0.25, 0)]))),
    ]

    /// 花と緑
    static let flowersAndGreens: [PhotoPreset] = [
        // 葉を明るい黄緑に。新緑と公園に
        PhotoPreset(id: "youngleaf", nameJa: "若葉", nameEn: "Young Leaves",
            look: PhotoLook(exposure: 0.2, shadows: 0.25,
                            curves: curves([0.01, 0.26, 0.54, 0.79, 1],
                                           [0.01, 0.27, 0.55, 0.8, 1],
                                           [0.01, 0.25, 0.51, 0.76, 0.98]),
                            mixer: mixer([.yellow: (0.25, 0.1, 0.15), .green: (-0.3, 0.15, 0.35)]))),
        // 明るく鮮やか。緑と花に
        PhotoPreset(id: "summer", nameJa: "夏草", nameEn: "Midsummer",
            look: PhotoLook(exposure: 0.2, saturation: 0.3, temperature: 0.15, shadows: 0.25)),
        // 緑を深く落ち着かせる。森や苔、山道に
        PhotoPreset(id: "forest", nameJa: "深い森", nameEn: "Deep Forest",
            look: PhotoLook(exposure: -0.05,
                            curves: curves([0.01, 0.175, 0.43, 0.725, 0.955],
                                           [0.02, 0.215, 0.468, 0.745, 0.965],
                                           [0.018, 0.195, 0.425, 0.69, 0.9]),
                            mixer: mixer([.yellow: (0.55, -0.25, -0.25), .green: (0.3, -0.12, -0.4), .aqua: (-0.1, -0.2, -0.1),
                                          .blue: (-0.25, -0.25, -0.1)]))),
        // 花の桃色をやわらかく明るく。桜と花畑に
        PhotoPreset(id: "petal", nameJa: "花びら", nameEn: "Petals",
            look: PhotoLook(exposure: 0.22, shadows: 0.2,
                            curves: curves([0.02, 0.29, 0.575, 0.82, 1],
                                           [0.02, 0.275, 0.55, 0.8, 0.995],
                                           [0.022, 0.275, 0.55, 0.8, 1]),
                            mixer: mixer([.red: (-0.15, -0.05, 0.2), .orange: (0, -0.05, 0.1), .yellow: (0.1, -0.35, 0.1),
                                          .green: (0.1, -0.5, 0.15), .aqua: (0, -0.2, 0.1), .blue: (-0.1, -0.2, 0.1),
                                          .purple: (0.6, -0.15, 0.35), .magenta: (0.25, 0, 0.35)]))),
        // 緑を黄金色へ、赤を深く。紅葉と秋の野に
        PhotoPreset(id: "autumn", nameJa: "秋の道", nameEn: "Autumn Path",
            look: PhotoLook(shadows: 0.1, vibrance: 0.1,
                            curves: curves([0.01, 0.25, 0.54, 0.79, 1],
                                           [0.01, 0.24, 0.505, 0.765, 0.985],
                                           [0.015, 0.235, 0.48, 0.735, 0.955]),
                            mixer: mixer([.red: (0.1, 0.05, 0), .orange: (0, 0.12, 0.05), .yellow: (-0.45, 0.1, 0.05),
                                          .green: (-0.95, -0.1, 0.12)]))),
    ]

    /// 食べもの
    static let food: [PhotoPreset] = [
        // 自然なまま、おいしそうに。いつものごはんに
        PhotoPreset(id: "table", nameJa: "食卓", nameEn: "Our Table",
            look: PhotoLook(exposure: 0.22, temperature: 0.14, vibrance: 0.25, sharpness: 0.2,
                            curves: curves([0, 0.25, 0.53, 0.785, 1],
                                           [0, 0.24, 0.51, 0.77, 1],
                                           [0, 0.23, 0.49, 0.755, 0.99]),
                            mixer: mixer([.red: (0.05, 0.12, 0.08), .orange: (0, 0.18, 0.15), .yellow: (-0.05, 0.1, 0.08),
                                          .green: (-0.05, 0.12, 0.08), .blue: (0, -0.15, 0)]))),
        // 白いお皿がすっきり。パンや果物、朝の光に
        PhotoPreset(id: "breakfast", nameJa: "朝ごはん", nameEn: "Breakfast",
            look: PhotoLook(exposure: 0.48, saturation: -0.05, temperature: -0.25, highlights: -0.45,
                            shadows: 0.25,
                            curves: curves([0.01, 0.275, 0.55, 0.795, 0.98],
                                           [0.01, 0.28, 0.56, 0.8, 0.985],
                                           [0.015, 0.285, 0.565, 0.805, 0.985]),
                            mixer: mixer([.orange: (0, 0.12, 0.12), .yellow: (0, -0.15, 0.15), .green: (0.05, 0.1, 0.15)]))),
        // ふんわり明るく暖かく。汁ものや焼きたてに
        PhotoPreset(id: "steam", nameJa: "湯気", nameEn: "Steam",
            look: PhotoLook(exposure: 0.3, temperature: 0.2, highlights: -0.3, clarity: -0.12,
                            curves: curves([0.06, 0.325, 0.59, 0.815, 1],
                                           [0.05, 0.3, 0.56, 0.79, 0.985],
                                           [0.045, 0.275, 0.525, 0.755, 0.95]),
                            mixer: mixer([.red: (0.1, 0.05, 0.05), .orange: (0, 0.1, 0.1)]))),
        // 深い茶色と落ち着いた影。コーヒーやケーキに
        PhotoPreset(id: "old-cafe", nameJa: "喫茶店", nameEn: "Old Cafe",
            look: PhotoLook(saturation: -0.22, temperature: 0.35,
                            curves: curves([0.04, 0.255, 0.51, 0.76, 0.97],
                                           [0.03, 0.23, 0.48, 0.735, 0.95],
                                           [0.03, 0.2, 0.43, 0.68, 0.88]),
                            mixer: mixer([.orange: (0, 0.08, 0), .green: (-0.35, -0.3, -0.1), .blue: (-0.1, -0.4, -0.1),
                                          .purple: (0, -0.3, 0)]))),
    ]

    /// フィルム風
    static let filmLike: [PhotoPreset] = [
        // 明るくてやわらかい色。昼の散歩や人に
        PhotoPreset(id: "soft-light", nameJa: "淡い光", nameEn: "Soft Light",
            look: PhotoLook(exposure: 0.45, saturation: -0.22, highlights: -0.45, grain: 0.05,
                            curves: curves([0.055, 0.33, 0.59, 0.805, 0.98],
                                           [0.07, 0.345, 0.6, 0.805, 0.975],
                                           [0.075, 0.345, 0.595, 0.8, 0.97]),
                            mixer: mixer([.orange: (0, 0, 0.1), .green: (0.25, -0.2, 0.1), .blue: (-0.25, -0.1, 0.15)]))),
        // こがね色の光と青緑の空。海や夏の休みに
        PhotoPreset(id: "summer-memory", nameJa: "夏の記憶", nameEn: "Summer Memory",
            look: PhotoLook(exposure: 0.12, temperature: 0.2, grain: 0.04,
                            curves: curves([0.06, 0.285, 0.565, 0.82, 0.99],
                                           [0.065, 0.28, 0.535, 0.785, 0.97],
                                           [0.1, 0.295, 0.495, 0.695, 0.86]),
                            mixer: mixer([.orange: (0, 0.12, 0.08), .green: (-0.25, -0.05, 0), .aqua: (-0.1, 0.1, 0),
                                          .blue: (-0.5, 0.05, 0.05)]))),
        // ほんのり桃色の空気。花や人、夕方の空に
        PhotoPreset(id: "peach-day", nameJa: "桃色日和", nameEn: "Peach Day",
            look: PhotoLook(exposure: 0.18, saturation: -0.1, highlights: -0.2, tint: 0.12, grain: 0.03,
                            curves: curves([0.065, 0.3, 0.57, 0.81, 1],
                                           [0.04, 0.26, 0.51, 0.755, 0.96],
                                           [0.06, 0.28, 0.53, 0.77, 0.96]),
                            mixer: mixer([.green: (-0.1, -0.25, 0.05), .blue: (0.2, -0.15, 0.1), .magenta: (0, 0.1, 0.05)]))),
        // 影に深い緑、少しざらり。駅や車窓に
        PhotoPreset(id: "night-train", nameJa: "夜汽車", nameEn: "Night Train",
            look: PhotoLook(saturation: -0.2, vignette: -0.2, grain: 0.05,
                            curves: curves([0.01, 0.19, 0.46, 0.75, 0.97],
                                           [0.045, 0.25, 0.505, 0.765, 0.97],
                                           [0.045, 0.235, 0.47, 0.715, 0.91]),
                            mixer: mixer([.red: (0.1, 0.1, 0), .green: (0.2, -0.15, -0.05), .blue: (-0.45, -0.1, -0.05)]))),
        // やわらかい色あせ。静かな景色に
        PhotoPreset(id: "haze", nameJa: "薄霞", nameEn: "Haze",
            look: PhotoLook(contrast: -0.15, saturation: -0.25, temperature: 0.1,
                            curve: PhotoToneCurve(ys: [0.08, 0.3, 0.53, 0.76, 0.95]))),
    ]

    /// 白黒
    static let monochrome: [PhotoPreset] = [
        // 明暗のきれいな白黒。白黒で迷ったらこれ
        PhotoPreset(id: "stone-town", nameJa: "石の町", nameEn: "Stone Town",
            look: PhotoLook(saturation: -1, temperature: -0.3, highlights: -0.35, shadows: 0.3,
                            vibrance: -1, clarity: 0.12, sharpness: 0.15,
                            curves: curves([0, 0.24, 0.52, 0.79, 0.985],
                                           [0, 0.24, 0.52, 0.79, 0.985],
                                           [0, 0.24, 0.52, 0.79, 0.985]),
                            mixer: mixer([.red: (0, -1, 0), .orange: (0, -1, 0), .yellow: (0, -1, 0),
                                          .green: (0, -1, 0), .aqua: (0, -1, 0), .blue: (0, -1, 0),
                                          .purple: (0, -1, 0), .magenta: (0, -1, 0)]))),
        // 強い白黒。形のはっきりした写真に
        PhotoPreset(id: "sumi", nameJa: "墨", nameEn: "Sumi",
            look: PhotoLook(contrast: 0.5, saturation: -1, shadows: -0.1,
                            curve: PhotoToneCurve(ys: [0, 0.18, 0.5, 0.83, 1]))),
        // やわらかい白黒。霧や雪に
        PhotoPreset(id: "silver", nameJa: "銀の朝", nameEn: "Silver",
            look: PhotoLook(contrast: -0.1, saturation: -1,
                            curve: PhotoToneCurve(ys: [0.07, 0.29, 0.52, 0.76, 0.97]))),
        // 青みのある白黒。夜や水辺、静かな景色に
        PhotoPreset(id: "moonlight", nameJa: "月明かり", nameEn: "Moonlight",
            look: PhotoLook(saturation: -1, vibrance: -1,
                            curves: curves([0.01, 0.2, 0.46, 0.76, 0.98],
                                           [0.02, 0.23, 0.495, 0.785, 0.995],
                                           [0.045, 0.265, 0.535, 0.81, 1]),
                            mixer: mixer([.red: (0, -1, 0), .orange: (0, -1, 0), .yellow: (0, -1, 0),
                                          .green: (0, -1, 0), .magenta: (0, -1, 0)]))),
        // 深い茶色の白黒。古い町や思い出の一枚に
        PhotoPreset(id: "coffee", nameJa: "珈琲色", nameEn: "Coffee",
            look: PhotoLook(saturation: -1, vibrance: -1,
                            curves: curves([0.045, 0.29, 0.56, 0.81, 0.99],
                                           [0.03, 0.245, 0.505, 0.765, 0.96],
                                           [0.02, 0.195, 0.435, 0.695, 0.89]),
                            mixer: mixer([.green: (0, -1, 0), .aqua: (0, -1, 0), .blue: (0, -1, 0),
                                          .purple: (0, -1, 0), .magenta: (0, -1, 0)]))),
    ]
}
