import Foundation

// 編集レシピ（`PhotoRecipe`）の部品（2026-12-14・写真の編集を Lightroom に近い細かさへ）。
// トーンカーブ・カラーミキサー・切り抜きと回転。どれも**純**で、Linux の試験で確かめる。
// 読み書きは `PhotoRecipe` と同じく**投げない**（壊れた値・欠けた鍵は無変更として読む）

// MARK: - トーンカーブ

/// 明るさ・赤・緑・青の4本の曲線（各5点・x は `PhotoToneCurve.xs` に固定）。
/// 明るさは `CIToneCurve`、赤・緑・青は色の表（`PhotoColorLUT`）で当てる
struct PhotoCurves: Equatable {

    enum Channel: String, CaseIterable, Identifiable, Equatable {
        case master, red, green, blue

        var id: String { rawValue }

        var label: String {
            switch self {
            case .master: return L("明るさ", "Light")
            case .red: return L("赤", "Red")
            case .green: return L("緑", "Green")
            case .blue: return L("青", "Blue")
            }
        }
    }

    var master: PhotoToneCurve = .identity
    var red: PhotoToneCurve = .identity
    var green: PhotoToneCurve = .identity
    var blue: PhotoToneCurve = .identity

    static let identity = PhotoCurves()

    var isIdentity: Bool { Channel.allCases.allSatisfy { self[$0].isIdentity } }
    /// 赤・緑・青のどれかを変えてあるか（色の表が要るか）
    var hasColorCurves: Bool { !red.isIdentity || !green.isIdentity || !blue.isIdentity }

    /// 4本とも、まっすぐな線との線形補間で薄める
    func scaled(by strength: Double) -> PhotoCurves {
        map { self[$0].scaled(by: strength) }
    }

    /// 4本とも重ねる
    func adding(_ other: PhotoCurves) -> PhotoCurves {
        map { self[$0].stacked(with: other[$0]) }
    }

    private func map(_ curve: (Channel) -> PhotoToneCurve) -> PhotoCurves {
        var next = PhotoCurves()
        for channel in Channel.allCases { next[channel] = curve(channel) }
        return next
    }

    subscript(channel: Channel) -> PhotoToneCurve {
        get {
            switch channel {
            case .master: return master
            case .red: return red
            case .green: return green
            case .blue: return blue
            }
        }
        set {
            switch channel {
            case .master: master = newValue
            case .red: red = newValue
            case .green: green = newValue
            case .blue: blue = newValue
            }
        }
    }
}

extension PhotoCurves: Codable {
    /// 変えてある曲線だけを `{"master": [5つの y]}` の形で書く
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        for channel in Channel.allCases where !self[channel].isIdentity {
            try c.encode(self[channel].ys, forKey: DynamicKey(channel.rawValue))
        }
    }

    init(from decoder: Decoder) throws {
        self = .identity
        guard let c = try? decoder.container(keyedBy: DynamicKey.self) else { return }
        for channel in Channel.allCases {
            if let ys = try? c.decodeIfPresent([Double].self, forKey: DynamicKey(channel.rawValue)) {
                self[channel] = PhotoToneCurve(ys: ys)
            }
        }
    }
}

// MARK: - カラーミキサー

/// 色の帯（Lightroom のカラーミキサーと同じ8色）。`hue` は帯の中心の色相（度）
enum PhotoColorBand: String, CaseIterable, Identifiable, Equatable {
    case red, orange, yellow, green, aqua, blue, purple, magenta

    var id: String { rawValue }

    var hue: Double {
        switch self {
        case .red: return 0
        case .orange: return 30
        case .yellow: return 60
        case .green: return 120
        case .aqua: return 180
        case .blue: return 225
        case .purple: return 270
        case .magenta: return 315
        }
    }

    var label: String {
        switch self {
        case .red: return L("レッド", "Red")
        case .orange: return L("オレンジ", "Orange")
        case .yellow: return L("イエロー", "Yellow")
        case .green: return L("グリーン", "Green")
        case .aqua: return L("アクア", "Aqua")
        case .blue: return L("ブルー", "Blue")
        case .purple: return L("パープル", "Purple")
        case .magenta: return L("マゼンタ", "Magenta")
        }
    }
}

/// 1つの色の帯のずらし（どれも −1…+1・0 が無変更）
struct PhotoColorShift: Equatable {
    var hue: Double = 0
    var saturation: Double = 0
    var luminance: Double = 0

    static let zero = PhotoColorShift()

    var isZero: Bool { hue == 0 && saturation == 0 && luminance == 0 }

    var sanitized: PhotoColorShift {
        PhotoColorShift(hue: PhotoRecipe.clamp(hue, PhotoRecipe.unitRange),
                        saturation: PhotoRecipe.clamp(saturation, PhotoRecipe.unitRange),
                        luminance: PhotoRecipe.clamp(luminance, PhotoRecipe.unitRange))
    }
}

/// 色ごとの色相・彩度・輝度（Lightroom の HSL / カラーミキサー）
struct PhotoColorMixer: Equatable {
    private(set) var shifts: [PhotoColorBand: PhotoColorShift] = [:]

    static let identity = PhotoColorMixer()

    var isIdentity: Bool { shifts.values.allSatisfy(\.isZero) }

    subscript(band: PhotoColorBand) -> PhotoColorShift {
        get { shifts[band] ?? .zero }
        set {
            let value = newValue.sanitized
            shifts[band] = value.isZero ? nil : value
        }
    }

    var sanitized: PhotoColorMixer {
        var next = PhotoColorMixer()
        for (band, shift) in shifts { next[band] = shift }
        return next
    }

    /// どの帯も同じ割合で薄める
    func scaled(by strength: Double) -> PhotoColorMixer {
        var next = PhotoColorMixer()
        for (band, s) in shifts {
            next[band] = PhotoColorShift(hue: s.hue * strength, saturation: s.saturation * strength,
                                         luminance: s.luminance * strength)
        }
        return next
    }

    /// 帯ごとに足す（幅に収める）
    func adding(_ other: PhotoColorMixer) -> PhotoColorMixer {
        var next = self
        for (band, s) in other.shifts {
            let base = self[band]
            next[band] = PhotoColorShift(hue: base.hue + s.hue, saturation: base.saturation + s.saturation,
                                         luminance: base.luminance + s.luminance)
        }
        return next
    }
}

extension PhotoColorMixer: Codable {
    /// 変えてある帯だけを `{"red": [色相, 彩度, 輝度]}` の形で書く
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        for band in PhotoColorBand.allCases {
            let s = self[band]
            guard !s.isZero else { continue }
            try c.encode([s.hue, s.saturation, s.luminance], forKey: DynamicKey(band.rawValue))
        }
    }

    init(from decoder: Decoder) throws {
        self = .identity
        guard let c = try? decoder.container(keyedBy: DynamicKey.self) else { return }
        for band in PhotoColorBand.allCases {
            guard let values = try? c.decodeIfPresent([Double].self, forKey: DynamicKey(band.rawValue)),
                  values.count == 3 else { continue }
            self[band] = PhotoColorShift(hue: values[0], saturation: values[1], luminance: values[2])
        }
    }
}

// MARK: - 切り抜きと回転

/// 切り抜きの枠。**回して傾きを直した後の写真**に対する割合（0…1・左上が原点）
struct PhotoCropRect: Equatable, Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    static let full = PhotoCropRect(x: 0, y: 0, width: 1, height: 1)
    /// 枠の最小の幅と高さ（割合）。これより小さくは切らない
    static let minimumSide = 0.1

    var isFull: Bool {
        abs(x) < 1e-6 && abs(y) < 1e-6 && abs(width - 1) < 1e-6 && abs(height - 1) < 1e-6
    }

    /// 0…1 に収める。幅と高さは最小を守る。NaN は全体
    var sanitized: PhotoCropRect {
        guard [x, y, width, height].allSatisfy(\.isFinite) else { return .full }
        let w = min(max(width, Self.minimumSide), 1)
        let h = min(max(height, Self.minimumSide), 1)
        return PhotoCropRect(x: min(max(x, 0), 1 - w), y: min(max(y, 0), 1 - h), width: w, height: h)
    }

    private enum CropKeys: String, CodingKey { case x, y, w, h }

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CropKeys.self)
        try c.encode(x, forKey: .x)
        try c.encode(y, forKey: .y)
        try c.encode(width, forKey: .w)
        try c.encode(height, forKey: .h)
    }

    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CropKeys.self) else {
            self = .full
            return
        }
        func read(_ key: CropKeys, _ fallback: Double) -> Double {
            (try? c.decodeIfPresent(Double.self, forKey: key)) ?? fallback
        }
        self = PhotoCropRect(x: read(.x, 0), y: read(.y, 0), width: read(.w, 1), height: read(.h, 1)).sanitized
    }
}

/// 切り抜きの縦横比の選び方。`id` はレシピに残す（名前を変えても変えない）
enum PhotoCropAspect: String, CaseIterable, Identifiable, Equatable {
    case free, original, square
    case portrait4x5 = "4:5", landscape5x4 = "5:4"
    case portrait2x3 = "2:3", landscape3x2 = "3:2"
    case portrait9x16 = "9:16", landscape16x9 = "16:9"

    var id: String { rawValue }

    /// 画面に並べる形（縦横の組は片方だけ。もう片方は「縦横を入れ替える」で選ぶ）
    static let choices: [PhotoCropAspect] = [.free, .original, .square, .portrait4x5, .portrait2x3, .portrait9x16]

    var label: String {
        switch self {
        case .free: return L("自由", "Free")
        case .original: return L("元の比率", "Original")
        case .square: return "1:1"
        default: return rawValue
        }
    }

    /// 幅 ÷ 高さ。自由と元の比率は nil（元の比率は写真から決まる）
    var ratio: Double? {
        switch self {
        case .free, .original: return nil
        case .square: return 1
        case .portrait4x5: return 4.0 / 5
        case .landscape5x4: return 5.0 / 4
        case .portrait2x3: return 2.0 / 3
        case .landscape3x2: return 3.0 / 2
        case .portrait9x16: return 9.0 / 16
        case .landscape16x9: return 16.0 / 9
        }
    }

    /// 縦横を入れ替えたもの（正方形・自由・元の比率はそのまま）
    var swapped: PhotoCropAspect {
        switch self {
        case .portrait4x5: return .landscape5x4
        case .landscape5x4: return .portrait4x5
        case .portrait2x3: return .landscape3x2
        case .landscape3x2: return .portrait2x3
        case .portrait9x16: return .landscape16x9
        case .landscape16x9: return .portrait9x16
        default: return self
        }
    }

    /// 画面の札で同じ組として光らせるもの（5:4 を選んでいても 4:5 の札を光らせる）
    var choice: PhotoCropAspect {
        Self.choices.contains(self) ? self : swapped
    }
}

/// 回転・反転・遠近と傾きの補正・切り抜き。並びは「90° ずつ回す → 左右反転 → 遠近を直す → 傾きを直す → 切り抜く」
/// （描き方は `PhotoGeometryPlan`）
struct PhotoGeometry: Equatable {
    /// 右回りに 90° ずつ（0…3）
    var quarterTurns: Int = 0
    /// 左右反転（回した後の向きで）
    var flipped = false
    /// 傾きの補正（度・＋が右回り）。直した後は、元と同じ縦横比の一番大きい枠で切る
    var straighten: Double = 0
    /// 遠近の直し（−1…+1）。`vertical` は＋で上を広げ、`horizontal` は＋で右を広げる（`PhotoPerspective`）
    var vertical: Double = 0
    var horizontal: Double = 0
    /// 切り抜き（全体なら nil）
    var crop: PhotoCropRect? = nil
    /// 選んでいる縦横比（画面で枠を動かすときに保つ）
    var aspect: PhotoCropAspect = .free

    static let identity = PhotoGeometry()
    /// 傾きの補正の幅（度）
    static let straightenRange: ClosedRange<Double> = -45...45

    /// 写真の形を変えないか（縦横比の選びだけは見た目に効かない）
    var isIdentity: Bool {
        quarterTurns == 0 && !flipped && straighten == 0 && !hasPerspective && (crop?.isFull ?? true)
    }

    var hasPerspective: Bool { vertical != 0 || horizontal != 0 }

    /// 右へ 90° 回したもの（今見えている絵がそのまま回る）。切り抜きの枠、比、遠近の向きも一緒に回す
    var turnedClockwise: PhotoGeometry {
        var next = self
        // 反転は回した後に掛かるので、反転してある写真では逆へ回す（2026-12-29 まで、反転した写真は左に回っていた）
        next.quarterTurns = (quarterTurns + (flipped ? 3 : 1)) % 4
        (next.vertical, next.horizontal) = (0 - horizontal, vertical)
        next.crop = crop.map(PhotoGeometryPlan.turnedClockwise)
        next.aspect = aspect.swapped
        return next
    }

    /// 左右反転したもの（今見えている絵がそのまま裏返る）。切り抜きの枠、傾き、遠近の向きも一緒に返す
    var flippedHorizontally: PhotoGeometry {
        var next = self
        next.flipped.toggle()
        next.straighten = 0 - straighten
        next.horizontal = 0 - horizontal
        next.crop = crop.map(PhotoGeometryPlan.flipped)
        return next
    }

    var sanitized: PhotoGeometry {
        var next = PhotoGeometry()
        next.quarterTurns = ((quarterTurns % 4) + 4) % 4
        next.flipped = flipped
        next.straighten = PhotoRecipe.clamp(straighten, Self.straightenRange)
        next.vertical = PhotoRecipe.clamp(vertical, PhotoRecipe.unitRange)
        next.horizontal = PhotoRecipe.clamp(horizontal, PhotoRecipe.unitRange)
        if let crop {
            let s = crop.sanitized
            next.crop = s.isFull ? nil : s
        }
        next.aspect = aspect
        return next
    }
}

extension PhotoGeometry: Codable {
    private enum GeometryKeys: String, CodingKey { case turns, flip, angle, vertical, horizontal, crop, aspect }

    func encode(to encoder: Encoder) throws {
        let s = sanitized
        var c = encoder.container(keyedBy: GeometryKeys.self)
        if s.quarterTurns != 0 { try c.encode(s.quarterTurns, forKey: .turns) }
        if s.flipped { try c.encode(true, forKey: .flip) }
        if s.straighten != 0 { try c.encode(s.straighten, forKey: .angle) }
        if s.vertical != 0 { try c.encode(s.vertical, forKey: .vertical) }
        if s.horizontal != 0 { try c.encode(s.horizontal, forKey: .horizontal) }
        try c.encodeIfPresent(s.crop, forKey: .crop)
        if s.aspect != .free { try c.encode(s.aspect.rawValue, forKey: .aspect) }
    }

    init(from decoder: Decoder) throws {
        self = .identity
        guard let c = try? decoder.container(keyedBy: GeometryKeys.self) else { return }
        quarterTurns = (try? c.decodeIfPresent(Int.self, forKey: .turns)) ?? 0
        flipped = (try? c.decodeIfPresent(Bool.self, forKey: .flip)) ?? false
        straighten = (try? c.decodeIfPresent(Double.self, forKey: .angle)) ?? 0
        vertical = (try? c.decodeIfPresent(Double.self, forKey: .vertical)) ?? 0
        horizontal = (try? c.decodeIfPresent(Double.self, forKey: .horizontal)) ?? 0
        crop = (try? c.decodeIfPresent(PhotoCropRect.self, forKey: .crop)) ?? nil
        aspect = ((try? c.decodeIfPresent(String.self, forKey: .aspect)) ?? nil)
            .flatMap(PhotoCropAspect.init(rawValue:)) ?? .free
        self = sanitized
    }
}

/// 名前を後で決める鍵（曲線・色の帯の名前で読み書きする）
struct DynamicKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}
