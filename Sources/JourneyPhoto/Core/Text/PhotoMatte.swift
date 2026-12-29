import Foundation

/// 人や空の切り抜きの絵（**純**・2026-12-29・くわしくの「範囲」）。写真全体に対する濃さを左上から並べたもの。
///
/// **選んだ結果をレシピに小さく持つ。** 開き直すたびに選び直すと、端末や OS の版で違う形になり、前に見た色と変わる。
/// 長い辺 512 まで縮め、濃さは16段、上の行と同じ所をまとめて詰める（ふつうの写真で数 KB。
/// `packedLimit` を超える込み入った形は、半分の大きさにする）。書き出しも同じ絵を引き伸ばすので、見本と同じ所に効く
struct PhotoMatte: Equatable {

    static let longSide = 512
    /// 詰めた後の大きさの上限（バイト）
    static let packedLimit = 24_000

    let width: Int
    let height: Int
    /// 詰めた濃さ（`pack`）
    let packed: Data

    /// `values` は 0…1、左上から `width × height`
    init?(values: [Float], width: Int, height: Int) {
        guard width > 0, height > 0, values.count == width * height else { return nil }
        var values = values, width = width, height = height
        while true {
            let packed = Self.pack(values.map { UInt8((min(max($0.isFinite ? $0 : 0, 0), 1) * 15).rounded()) }, width: width)
            if packed.count <= Self.packedLimit || min(width, height) < 32 {
                (self.width, self.height, self.packed) = (width, height, packed)
                return
            }
            let next = (width: (width + 1) / 2, height: (height + 1) / 2)
            values = Self.resampled(values, width: width, height: height, to: next)
            (width, height) = next
        }
    }

    /// 0…255 の濃さ（左上から）。詰めた絵が壊れていれば nil
    var bytes: [UInt8]? { Self.unpack(packed, width: width, height: height)?.map { $0 * 17 } }

    /// 写真 `width × height` に合わせた、切り抜きの絵の大きさ（長い辺 `longSide`）
    static func size(for width: Double, _ height: Double) -> (width: Int, height: Int) {
        let scale = min(1, Double(longSide) / max(width, height, 1))
        return (max(1, Int((width * scale).rounded())), max(1, Int((height * scale).rounded())))
    }

    /// 大きさを替える（元の画素の、重なる面積での平均。大きくするときは近い画素のまま）
    static func resampled(_ values: [Float], width: Int, height: Int, to size: (width: Int, height: Int)) -> [Float] {
        guard size.width != width || size.height != height else { return values }
        /// 行き先の1画素に入る、元の画素と重み
        func shares(_ from: Int, _ to: Int) -> [[(index: Int, weight: Float)]] {
            (0..<to).map { k in
                let low = Double(k) * Double(from) / Double(to), high = Double(k + 1) * Double(from) / Double(to)
                return (Int(low)...min(from - 1, max(Int(low), Int(high.rounded(.up)) - 1))).map { i in
                    (i, Float((min(high, Double(i + 1)) - max(low, Double(i))) / (high - low)))
                }
            }
        }
        let columns = shares(width, size.width), rows = shares(height, size.height)
        var output = [Float](repeating: 0, count: size.width * size.height)
        for (y, row) in rows.enumerated() {
            for (x, column) in columns.enumerated() {
                var sum: Float = 0
                for r in row {
                    for c in column { sum += values[r.index * width + c.index] * r.weight * c.weight }
                }
                output[y * size.width + x] = sum
            }
        }
        return output
    }

    // MARK: - 詰める

    /// 16段の濃さを、上の画素との差が同じまま続く長さで詰める。1バイトは上の4つの桁が差、下の4つの桁が長さ − 1。
    /// 下が 15 なら、残りの長さが7桁ずつ続く
    static func pack(_ levels: [UInt8], width: Int) -> Data {
        var output = Data()
        var index = 0
        func delta(_ i: Int) -> UInt8 { (levels[i] &- (i >= width ? levels[i - width] : 0)) & 15 }
        while index < levels.count {
            let value = delta(index)
            var run = 1
            while index + run < levels.count, delta(index + run) == value { run += 1 }
            index += run
            output.append(value << 4 | UInt8(min(run - 1, 15)))
            guard run > 15 else { continue }
            var rest = run - 16
            repeat {
                output.append(UInt8(rest & 127) | (rest > 127 ? 128 : 0))
                rest >>= 7
            } while rest > 0
        }
        return output
    }

    /// 数が合わない、途中で切れているときは nil
    static func unpack(_ data: Data, width: Int, height: Int) -> [UInt8]? {
        guard width > 0, height > 0, width <= 4096, height <= 4096 else { return nil }
        let bytes = [UInt8](data), count = width * height
        var output: [UInt8] = []
        output.reserveCapacity(count)
        var index = 0
        while index < bytes.count {
            let value = bytes[index] >> 4
            var run = Int(bytes[index] & 15) + 1
            index += 1
            if run == 16 {
                var shift = 0
                while true {
                    guard index < bytes.count, shift < 28 else { return nil }
                    run += Int(bytes[index] & 127) << shift
                    shift += 7
                    index += 1
                    if bytes[index - 1] < 128 { break }
                }
            }
            guard output.count + run <= count else { return nil }
            for _ in 0..<run {
                let above = output.count >= width ? output[output.count - width] : 0
                output.append((above + value) & 15)
            }
        }
        return output.count == count ? output : nil
    }
}

extension PhotoMatte: Codable {
    private enum MatteKeys: String, CodingKey { case w, h, d }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: MatteKeys.self)
        try c.encode(width, forKey: .w)
        try c.encode(height, forKey: .h)
        try c.encode(packed, forKey: .d)
    }

    /// 壊れた絵は読めない扱い（その範囲だけを外す・`PhotoRegion`）
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: MatteKeys.self)
        width = try c.decode(Int.self, forKey: .w)
        height = try c.decode(Int.self, forKey: .h)
        packed = try c.decode(Data.self, forKey: .d)
        guard bytes != nil else {
            throw DecodingError.dataCorruptedError(forKey: .d, in: c, debugDescription: "切り抜きの絵が壊れている")
        }
    }
}
