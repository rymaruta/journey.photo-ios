import Foundation

/// 写真の編集レシピ（**非破壊**）。元の画素には手を付けず、「どう補正するか」だけを持つ。
/// 描くのは `PhotoRenderer`、Core Image のフィルターの並びに直すのは `PhotoRecipePlan`。
///
/// owner の指示（2026-10-02）: Core Image 中心の写真編集。
/// 2026-12-14（ひゃんさん「写真の編集機能を Lightroom ぐらいにして、保存する時もね」）: 項目を足した。
///
/// 項目と幅（**0 が無変更**）:
/// - `exposure`: 露出（EV）。−2…+2
/// - `contrast` / `saturation` / `temperature` / `highlights` / `shadows` / `whites` / `blacks` /
///   `tint` / `vibrance` / `clarity` / `dehaze` / `vignette`: −1…+1 の正規化値。
///   フィルターの引数への直し方は `PhotoRecipePlan` に1か所だけ置く（ここは「つまみの位置」）
/// - `temperature` は＋で暖かく（黄）、−で冷たく（青）。`tint` は＋でマゼンタ、−でグリーン
/// - `vignette` は−で四隅を暗く、＋で明るく（Lightroom と同じ向き）
/// - `grain` / `sharpness` / `noiseReduction`: 0…1（片側だけ）
/// - `colorNoise`: 0…1。2026-12-29 に足した（くわしくの「細かい所」）
/// - `vignetteSpread` / `grainSize` / `sharpenRadius`（−1…+1）と `sharpenMasking`（0…1）: 親の項目
///   （周辺光量、粒子、シャープ）の効き方。**0 で前と同じ絵**、親が 0 なら絵は変わらない（`helperKeys`）
/// - `grading`: 影、中間、明るい所に足す色（`PhotoColorGrading`）
/// - `regions`: 一部分だけ直す範囲（`PhotoRegion`・4つまで）
/// - `curves`（トーンカーブ）・`mixer`（カラーミキサー）・`geometry`（切り抜きと回転）: `PhotoRecipeParts`
/// - `preset`: フィルムの id と強さ（0…1）。「おまかせ」と「自分のフィルム」は見た目（`PhotoLook`）も持つ。
///   つまみの値はフィルムの上に**足す**
///
/// **版番号 `v`** を書き出す。版を上げるのは**既存の鍵の意味が変わるとき**だけ
/// （鍵を足すだけなら上げない——古いアプリは知らない鍵を読み飛ばす）。
/// 読めない新しい版は「無編集」として読む（意味の変わった値で、違う見た目に焼かない）。
/// 壊れた値・欠けた鍵・知らない鍵で**落ちない**（`PhotoFraming` と同じ作り）
struct PhotoRecipe: Equatable, Codable {

    /// 今の版。鍵の意味を変えたら上げ、`init(from:)` に読み替えを足す
    static let currentVersion = 1

    var exposure: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var temperature: Double = 0
    var highlights: Double = 0
    var shadows: Double = 0
    var preset: PresetChoice? = nil
    var whites: Double = 0
    var blacks: Double = 0
    var tint: Double = 0
    var vibrance: Double = 0
    var clarity: Double = 0
    var dehaze: Double = 0
    var vignette: Double = 0
    var grain: Double = 0
    var sharpness: Double = 0
    var noiseReduction: Double = 0
    var curves: PhotoCurves = .identity
    var mixer: PhotoColorMixer = .identity
    var geometry: PhotoGeometry = .identity
    var grading: PhotoColorGrading = .identity
    var vignetteSpread: Double = 0
    var grainSize: Double = 0
    var sharpenRadius: Double = 0
    var sharpenMasking: Double = 0
    var colorNoise: Double = 0
    /// 一部分だけ直す範囲。上から順に当てる
    var regions: [PhotoRegion] = []
    /// 今のつまみを「自分のフィルム」に残した控え（フィルムの id → 残したときのつまみ、トーンカーブ、色ごと）。
    /// **見た目には関わらない。** そのフィルムをこの写真で選んだとき、同じ直しを二重にかけないために持つ
    /// （写真ごとのレシピに持つので、たまたま同じ値のほかの写真とは取り違えない）
    var savedDials: [String: PhotoRecipe] = [:]

    /// 選んだフィルム。`id` は `PhotoPresets` の id（画面の名前ではない・変えない）。
    ///
    /// `look` が入っていれば、台帳ではなく**その見た目で描く**（2026-12-29）。「おまかせ」（写真ごとに決まる）と
    /// 「自分のフィルム」に使う。レシピが見た目を持つので、自分のフィルムを後で消しても、使った下書きの色は変わらない
    struct PresetChoice: Equatable, Codable {
        var id: String
        var strength: Double = 1
        var look: PhotoLook?

        /// 「おまかせ」の id
        static let autoId = "auto"
        /// 「自分のフィルム」の id の頭（`own-<UUID>`・`OwnPhotoFilm`）
        static let ownPrefix = "own-"

        init(id: String, strength: Double = 1, look: PhotoLook? = nil) {
            self.id = id
            self.strength = strength
            self.look = look
        }

        /// 描く見た目（強さ 1 のとき）。台帳に無い id で `look` も無ければ nil
        var resolvedLook: PhotoLook? { look ?? PhotoPresets.preset(id: id)?.look }

        /// 画面に出す名前。自分のフィルムは後から名前を変えられるので、レシピには名前を残さず、まとめた呼び名にする
        var name: String {
            if let preset = PhotoPresets.preset(id: id) { return preset.name }
            return id == Self.autoId ? L("おまかせ", "Auto") : L("自分のフィルム", "My film")
        }

        /// 幅に収めたもの。描けない選び（台帳に無い id で `look` も無い）は nil
        var sanitized: PresetChoice? {
            guard !id.isEmpty, resolvedLook != nil else { return nil }
            return PresetChoice(id: id, strength: PhotoRecipe.clamp(strength, PhotoRecipe.strengthRange),
                                look: look?.sanitized)
        }

        private enum CodingKeys: String, CodingKey { case id, strength, look }

        /// 投げない。壊れた `look` は無かったことにする（台帳の id なら台帳の色で、それ以外は `sanitized` が外す）
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
            strength = (try? c.decodeIfPresent(Double.self, forKey: .strength)) ?? 1
            look = (try? c.decodeIfPresent(PhotoLook.self, forKey: .look)) ?? nil
        }
    }

    static let identity = PhotoRecipe()

    /// 露出の幅（EV）。それ以上は白飛び・黒つぶれで写真が壊れる
    static let exposureRange: ClosedRange<Double> = -2...2
    /// 正規化した項目の幅
    static let unitRange: ClosedRange<Double> = -1...1
    /// 片側だけの項目（粒子・シャープ・ノイズ軽減）とプリセットの強さの幅
    static let strengthRange: ClosedRange<Double> = 0...1

    init(exposure: Double = 0, contrast: Double = 0, saturation: Double = 0,
         temperature: Double = 0, highlights: Double = 0, shadows: Double = 0,
         preset: PresetChoice? = nil,
         whites: Double = 0, blacks: Double = 0, tint: Double = 0, vibrance: Double = 0,
         clarity: Double = 0, dehaze: Double = 0, vignette: Double = 0,
         grain: Double = 0, sharpness: Double = 0, noiseReduction: Double = 0,
         curves: PhotoCurves = .identity, mixer: PhotoColorMixer = .identity,
         geometry: PhotoGeometry = .identity, grading: PhotoColorGrading = .identity,
         vignetteSpread: Double = 0, grainSize: Double = 0, sharpenRadius: Double = 0,
         sharpenMasking: Double = 0, colorNoise: Double = 0, regions: [PhotoRegion] = []) {
        self.exposure = exposure
        self.contrast = contrast
        self.saturation = saturation
        self.temperature = temperature
        self.highlights = highlights
        self.shadows = shadows
        self.preset = preset
        self.whites = whites
        self.blacks = blacks
        self.tint = tint
        self.vibrance = vibrance
        self.clarity = clarity
        self.dehaze = dehaze
        self.vignette = vignette
        self.grain = grain
        self.sharpness = sharpness
        self.noiseReduction = noiseReduction
        self.curves = curves
        self.mixer = mixer
        self.geometry = geometry
        self.grading = grading
        self.vignetteSpread = vignetteSpread
        self.grainSize = grainSize
        self.sharpenRadius = sharpenRadius
        self.sharpenMasking = sharpenMasking
        self.colorNoise = colorNoise
        self.regions = regions
    }

    /// 両側（−1…+1）の項目。読み書き・無編集の判定・幅の収め方を1か所で回す
    static var unitKeys: [WritableKeyPath<PhotoRecipe, Double>] { [
        \.contrast, \.saturation, \.temperature, \.highlights, \.shadows,
        \.whites, \.blacks, \.tint, \.vibrance, \.clarity, \.dehaze, \.vignette,
    ] }
    /// 片側（0…1）の項目
    static var positiveKeys: [WritableKeyPath<PhotoRecipe, Double>] { [
        \.grain, \.sharpness, \.noiseReduction, \.colorNoise,
    ] }
    /// 親の項目の効き方だけを決める項目と幅（粒の大きさなど）。**親が 0 なら絵は変わらない**ので、無編集の判定には入れない
    static var helperKeys: [(path: WritableKeyPath<PhotoRecipe, Double>, range: ClosedRange<Double>)] { [
        (\.vignetteSpread, unitRange), (\.grainSize, unitRange), (\.sharpenRadius, unitRange),
        (\.sharpenMasking, strengthRange),
    ] }

    /// 何も変えないレシピか。**幅に収めてから**見る（NaN や 0 の強さのプリセットも無編集）
    var isIdentity: Bool {
        let s = sanitized
        return s.exposure == 0
            && (Self.unitKeys + Self.positiveKeys).allSatisfy { s[keyPath: $0] == 0 }
            && (s.preset == nil || s.preset?.strength == 0 || s.preset?.resolvedLook?.isIdentity == true)
            && s.curves.isIdentity && s.mixer.isIdentity && s.grading.isIdentity && s.geometry.isIdentity
            && !s.regions.contains(where: \.changesPicture)
    }

    /// つまみのどれかを動かしてあるか（絵を変えない「粒の大きさ」だけでも真。フィルムに溶かしたつまみの控えに使う）
    var hasDials: Bool { sliders != .identity }

    /// つまみの値だけの見た目（フィルムと、切り抜きは入れない）
    var sliders: PhotoLook {
        PhotoLook(exposure: exposure, contrast: contrast, saturation: saturation, temperature: temperature,
                  highlights: highlights, shadows: shadows, tint: tint, vibrance: vibrance,
                  whites: whites, blacks: blacks, clarity: clarity, dehaze: dehaze, vignette: vignette,
                  grain: grain, sharpness: sharpness, noiseReduction: noiseReduction, curves: curves, mixer: mixer,
                  vignetteSpread: vignetteSpread, grainSize: grainSize, sharpenRadius: sharpenRadius,
                  sharpenMasking: sharpenMasking, colorNoise: colorNoise, grading: grading)
    }

    /// 切り抜きだけを外したもの（回転・反転・傾きは残す）。切り抜きの札で、枠の外まで見せて描くのに使う
    var withoutCrop: PhotoRecipe {
        var next = self
        next.geometry.crop = nil
        return next
    }

    /// 場所に関わる物（切り抜き、回転、範囲）を外したもの。ほかの写真に写す、フィルムに残すときの色だけ
    var withoutPlace: PhotoRecipe {
        var next = self
        next.geometry = .identity
        next.regions = []
        return next
    }

    /// 場所に関わる物を `other` の物に替えたもの
    func withPlace(of other: PhotoRecipe) -> PhotoRecipe {
        var next = self
        next.geometry = other.geometry
        next.regions = other.regions
        return next
    }

    /// 控え（`savedDials`）を外したもの。見た目が同じかを比べるときに使う
    var withoutSavedDials: PhotoRecipe {
        var next = self
        next.savedDials = [:]
        return next
    }

    /// 幅に収めたもの。NaN・無限大は 0（無変更）。**描けないプリセットは外す**
    /// （新しい版のアプリで選んだもの・消したもので、見た目も持っていないもの）。
    /// 強さ 0 のプリセットは残す——つまみを 0 まで下げても、どれを選んでいるかは残したい
    var sanitized: PhotoRecipe {
        var next = PhotoRecipe(exposure: Self.clamp(exposure, Self.exposureRange))
        for key in Self.unitKeys { next[keyPath: key] = Self.clamp(self[keyPath: key], Self.unitRange) }
        for key in Self.positiveKeys { next[keyPath: key] = Self.clamp(self[keyPath: key], Self.strengthRange) }
        for item in Self.helperKeys { next[keyPath: item.path] = Self.clamp(self[keyPath: item.path], item.range) }
        next.preset = preset?.sanitized
        next.curves = curves
        next.mixer = mixer.sanitized
        next.grading = grading.sanitized
        next.geometry = geometry.sanitized
        next.regions = Array(regions.compactMap(\.sanitized).prefix(PhotoRegion.limit))
        next.savedDials = savedDials
        return next
    }

    /// 幅に収める。NaN・無限大は 0
    static func clamp(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: - 読み書き

    private enum CodingKeys: String, CodingKey {
        case v, exposure, contrast, saturation, temperature, highlights, shadows, preset
        case whites, blacks, tint, vibrance, clarity, dehaze, vignette, grain, sharpness, noiseReduction
        case curves, mixer, geometry, savedDials
        case grading, vignetteSpread, grainSize, sharpenRadius, sharpenMasking, colorNoise, regions
    }

    /// 数の項目と鍵の組（読み書きを1か所で回す）
    private static var numberKeys: [(CodingKeys, WritableKeyPath<PhotoRecipe, Double>)] { [
        (.exposure, \.exposure), (.contrast, \.contrast), (.saturation, \.saturation),
        (.temperature, \.temperature), (.highlights, \.highlights), (.shadows, \.shadows),
        (.whites, \.whites), (.blacks, \.blacks), (.tint, \.tint), (.vibrance, \.vibrance),
        (.clarity, \.clarity), (.dehaze, \.dehaze), (.vignette, \.vignette), (.grain, \.grain),
        (.sharpness, \.sharpness), (.noiseReduction, \.noiseReduction),
        (.vignetteSpread, \.vignetteSpread), (.grainSize, \.grainSize), (.sharpenRadius, \.sharpenRadius),
        (.sharpenMasking, \.sharpenMasking), (.colorNoise, \.colorNoise),
    ] }
    /// 2026-10-02 からある鍵（無変更でも書く。古いアプリが読む形を変えない）
    private static let originalKeys: Set<CodingKeys> = [.exposure, .contrast, .saturation, .temperature,
                                                        .highlights, .shadows]

    /// **幅に収めてから書く。** NaN のまま渡すと `JSONEncoder` が投げ、下書きごと保存に失敗する。
    /// その後に足した鍵は、変えてあるときだけ書く（下書きを小さく保つ）
    func encode(to encoder: Encoder) throws {
        let s = sanitized
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.currentVersion, forKey: .v)
        for (key, path) in Self.numberKeys where Self.originalKeys.contains(key) || s[keyPath: path] != 0 {
            try c.encode(s[keyPath: path], forKey: key)
        }
        try c.encodeIfPresent(s.preset, forKey: .preset)
        if !s.curves.isIdentity { try c.encode(s.curves, forKey: .curves) }
        if !s.mixer.isIdentity { try c.encode(s.mixer, forKey: .mixer) }
        if s.grading != .identity { try c.encode(s.grading, forKey: .grading) }
        if s.geometry != .identity { try c.encode(s.geometry, forKey: .geometry) }
        if !s.regions.isEmpty { try c.encode(s.regions, forKey: .regions) }
        if !s.savedDials.isEmpty { try c.encode(s.savedDials, forKey: .savedDials) }
    }

    /// **投げない。** 鍵が無い・型が違う値は 0（無変更）。`v` が無ければ 1 として読む。
    /// 読めない新しい版は無編集にする（上の注記）
    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            self = .identity
            return
        }
        let version = (try? c.decodeIfPresent(Int.self, forKey: .v)) ?? 1
        guard version <= Self.currentVersion else {
            self = .identity
            return
        }
        var next = PhotoRecipe()
        for (key, path) in Self.numberKeys {
            next[keyPath: path] = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? 0
        }
        next.preset = (try? c.decodeIfPresent(PresetChoice.self, forKey: .preset)) ?? nil
        next.curves = (try? c.decodeIfPresent(PhotoCurves.self, forKey: .curves)) ?? .identity
        next.mixer = (try? c.decodeIfPresent(PhotoColorMixer.self, forKey: .mixer)) ?? .identity
        next.grading = (try? c.decodeIfPresent(PhotoColorGrading.self, forKey: .grading)) ?? .identity
        next.geometry = (try? c.decodeIfPresent(PhotoGeometry.self, forKey: .geometry)) ?? .identity
        next.regions = (try? c.decodeIfPresent(PhotoRegion.List.self, forKey: .regions))?.regions ?? []
        next.savedDials = ((try? c.decodeIfPresent([String: PhotoRecipe].self, forKey: .savedDials)) ?? nil) ?? [:]
        self = next.sanitized
    }
}
