import Foundation

/// 一部分だけ直す範囲（**純**・2026-12-29・くわしくの「範囲」）。まっすぐ、丸、人、空の4種。
///
/// **場所は切り抜く前の元の写真に対する割合で持つ**（左上が原点）。切り抜き、回転、左右反転を後から変えても、
/// 範囲は写真の同じ所に付いてくる。長さ（丸の半径、ぼかしの幅）は元の写真の長い辺に対する割合で、見本と書き出しで同じ形になる。
///
/// 場所に関わる物なので、「自分のフィルム」と「ほかの写真も同じ色に」には乗せない（`PhotoRecipe.withoutPlace`）
struct PhotoRegion: Equatable, Sendable {

    /// 1枚に置ける数
    static let limit = 4

    enum Kind: String, CaseIterable, Identifiable, Codable {
        case sky, person, linear, radial

        var id: String { rawValue }

        var label: String {
            switch self {
            case .sky: return L("空", "Sky")
            case .person: return L("人", "People")
            case .linear: return L("まっすぐ", "Linear")
            case .radial: return L("丸", "Circle")
            }
        }

        /// 写真から探して選ぶ物か（場所と大きさは動かせない）
        var isFound: Bool { self == .sky || self == .person }

        /// 印（SF Symbols の名前）
        var symbol: String {
            switch self {
            case .sky: return "cloud"
            case .person: return "person"
            case .linear: return "line.3.horizontal"
            case .radial: return "circle.circle"
            }
        }
    }

    var kind: Kind
    /// 真ん中（まっすぐは境目の線の上の点）
    var x: Double = 0.5
    var y: Double = 0.5
    /// まっすぐの、選んだ側の向き（ラジアン。0 が元の写真の右、正が時計回り）
    var angle: Double = -.pi / 2
    /// 丸の半径
    var radius: Double = 0.2
    /// ぼかしの幅（0…1）
    var feather: Double = 0.5
    /// 選んだ所と外を入れ替えてあるか
    var inverted = false
    /// 人と空の切り抜きの絵
    var matte: PhotoMatte?
    /// この範囲だけの直し。使うのは `dials` の7つだけ（意味と幅は写真全体のつまみと同じ）
    var recipe = PhotoRecipe()

    static let radiusRange: ClosedRange<Double> = 0.03...1.2

    /// この範囲で直せる項目（鍵はレシピに残す名前）
    static var dials: [(key: String, path: WritableKeyPath<PhotoRecipe, Double>)] { [
        ("exposure", \.exposure), ("contrast", \.contrast), ("highlights", \.highlights), ("shadows", \.shadows),
        ("temperature", \.temperature), ("saturation", \.saturation), ("clarity", \.clarity),
    ] }

    /// 絵を変えるか（足しただけで、まだ何も直していない範囲は変えない）
    var changesPicture: Bool { !recipe.isIdentity }

    /// 幅に収めたもの。切り抜きの絵の無い人と空は描けないので nil
    var sanitized: PhotoRegion? {
        guard !kind.isFound || matte != nil else { return nil }
        var next = self
        next.x = PhotoRecipe.clamp(x, 0...1)
        next.y = PhotoRecipe.clamp(y, 0...1)
        // 収まっている角度はそのまま（計算し直すと最後の桁が変わり、動かしていない範囲が「変わった」ことになる）
        if !angle.isFinite { next.angle = -.pi / 2 } else if abs(angle) > .pi { next.angle = atan2(sin(angle), cos(angle)) }
        next.radius = PhotoRecipe.clamp(radius, Self.radiusRange)
        next.feather = PhotoRecipe.clamp(feather, 0...1)
        if !kind.isFound { next.matte = nil }
        var only = PhotoRecipe()
        for dial in Self.dials { only[keyPath: dial.path] = recipe[keyPath: dial.path] }
        next.recipe = only.sanitized
        return next
    }

    // MARK: - 形

    /// まっすぐのぼかしの幅（長い辺に対する割合。線の両側に半分ずつ）
    var band: Double { max(0.004, 0.6 * feather) }
    /// 丸の、全部効く所の半径（ここから `radius` までで薄れる）
    var innerRadius: Double { radius * (1 - max(0.02, feather)) }
    /// 人と空の縁をならす幅（長い辺に対する割合）
    var softness: Double { 0.04 * feather }

    /// 足したときの始まりの値。人と空は縁をならさない
    static func startFeather(_ kind: Kind) -> Double { kind.isFound ? 0 : 0.5 }

    /// 場所と形は自分のまま、色の直しは `other` の物にしたもの（引いている間に、ほかの指でつまみを動かしても消さない）
    func keepingEdits(of other: PhotoRegion) -> PhotoRegion {
        var next = self
        (next.recipe, next.feather, next.inverted) = (other.recipe, other.feather, other.inverted)
        return next
    }
}

extension PhotoRegion: Codable {
    private enum RegionKeys: String, CodingKey { case kind, x, y, angle, radius, feather, inverted, matte, dials }

    func encode(to encoder: Encoder) throws {
        guard let s = sanitized else { return }
        var c = encoder.container(keyedBy: RegionKeys.self)
        try c.encode(s.kind, forKey: .kind)
        if !s.kind.isFound {
            try c.encode(s.x, forKey: .x)
            try c.encode(s.y, forKey: .y)
        }
        if s.kind == .linear { try c.encode(s.angle, forKey: .angle) }
        if s.kind == .radial { try c.encode(s.radius, forKey: .radius) }
        try c.encode(s.feather, forKey: .feather)
        if s.inverted { try c.encode(true, forKey: .inverted) }
        try c.encodeIfPresent(s.matte, forKey: .matte)
        let changed = Self.dials.filter { s.recipe[keyPath: $0.path] != 0 }.map { ($0.key, s.recipe[keyPath: $0.path]) }
        try c.encode(Dictionary(uniqueKeysWithValues: changed), forKey: .dials)
    }

    /// 知らない種類と、切り抜きの絵が読めない人と空は投げる（`PhotoRegion.List` がその1つだけを外す）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: RegionKeys.self)
        let kind = try c.decode(Kind.self, forKey: .kind)
        self.init(kind: kind)
        func number(_ key: RegionKeys, _ fallback: Double) -> Double { (try? c.decodeIfPresent(Double.self, forKey: key)) ?? fallback }
        x = number(.x, x)
        y = number(.y, y)
        angle = number(.angle, angle)
        radius = number(.radius, radius)
        feather = number(.feather, Self.startFeather(kind))
        inverted = (try? c.decodeIfPresent(Bool.self, forKey: .inverted)) ?? false
        if kind.isFound { matte = try c.decode(PhotoMatte.self, forKey: .matte) }
        let values = (try? c.decodeIfPresent([String: Double].self, forKey: .dials)) ?? [:]
        for dial in Self.dials { recipe[keyPath: dial.path] = values[dial.key] ?? 0 }
        if let s = sanitized { self = s }
    }

    /// 読める範囲だけを残す読み方（1つ壊れていても、ほかの範囲と編集は残す）
    struct List: Decodable {
        let regions: [PhotoRegion]

        private struct Item: Decodable {
            let region: PhotoRegion?
            init(from decoder: Decoder) throws { region = try? PhotoRegion(from: decoder) }
        }

        init(from decoder: Decoder) throws {
            regions = try decoder.singleValueContainer().decode([Item].self).compactMap(\.region)
        }
    }
}

/// 「人」「空」を探した答え
enum PhotoRegionSearch: Equatable {
    case found(PhotoMatte)
    case notFound
    /// 探す道具が動かなかった
    case failed

    /// 人として数える広さ（写真全体に対する割合）。遠くの点のような人では、直しても見えない
    static let personShare = 0.002

    /// Vision の人の切り抜き（0…255・1行 `bytesPerRow`）から。`photo` は写真の大きさ（切り抜きの絵とは縦横比が違うことがある）
    static func person(gray: [UInt8], width: Int, height: Int, bytesPerRow: Int,
                       photo: (width: Double, height: Double)) -> PhotoRegionSearch {
        guard width > 0, height > 0, bytesPerRow >= width, gray.count >= bytesPerRow * (height - 1) + width else { return .failed }
        var values = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width { values[y * width + x] = Float(gray[y * bytesPerRow + x]) / 255 }
        }
        guard Double(values.filter { $0 > 0.5 }.count) >= personShare * Double(values.count) else { return .notFound }
        let size = PhotoMatte.size(for: photo.width, photo.height)
        let fitted = PhotoMatte.resampled(values, width: width, height: height, to: size)
        return PhotoMatte(values: fitted, width: size.width, height: size.height).map(Self.found) ?? .failed
    }

    static func sky(rgba: [UInt8], width: Int, height: Int) -> PhotoRegionSearch {
        guard let values = PhotoSkyFinder.find(rgba: rgba, width: width, height: height) else { return .notFound }
        return PhotoMatte(values: values, width: width, height: height).map(Self.found) ?? .failed
    }

    static func searching(_ kind: PhotoRegion.Kind) -> String {
        L("\(kind.label)を探しています", "Looking for \(kind.label.lowercased())")
    }

    /// 足せなかったときの一言（見つかったら nil）
    func message(_ kind: PhotoRegion.Kind) -> String? {
        switch self {
        case .found: return nil
        case .notFound: return L("\(kind.label)が見つかりませんでした", "Couldn't find any \(kind.label.lowercased())")
        case .failed: return L("選べませんでした。もう一度お試しください", "Couldn't select it. Please try again.")
        }
    }
}
