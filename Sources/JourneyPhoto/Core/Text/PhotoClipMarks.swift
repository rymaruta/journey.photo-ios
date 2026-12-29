import Foundation

/// 白く飛んだ所と黒くつぶれた所（**純**・2026-12-29・くわしくの「光の分布」を押したとき）。
///
/// 見本の絵の画素を見て、白く飛んだ所は赤、黒くつぶれた所は青に塗り替える。**塗るのは画面の見本だけ**で、
/// 書き出しと保存には入らない。
/// 白飛びは「どれかの色が振り切れていて、ほかの色も明るい」所。真っ赤な花や黄色い看板のように、1色だけが
/// いっぱいの所は白く飛んだのではないので外す
enum PhotoClipMarks {

    enum Mark: Equatable { case blown, crushed }

    /// 振り切れたと見る値、白いと見るほかの色の下限、つぶれたと見る値（0…255）
    static let full: UInt8 = 254
    static let whiteFloor: UInt8 = 178
    static let black: UInt8 = 7

    static let blownColor: (UInt8, UInt8, UInt8) = (255, 41, 41)
    static let crushedColor: (UInt8, UInt8, UInt8) = (38, 102, 255)

    static func mark(_ r: UInt8, _ g: UInt8, _ b: UInt8) -> Mark? {
        let high = max(r, g, b)
        if high <= black { return .crushed }
        return high >= full && min(r, g, b) >= whiteFloor ? .blown : nil
    }

    /// 白く飛んだ所と黒くつぶれた所の割合（0…1）
    struct Share: Equatable, Sendable {
        var blown = 0.0
        var crushed = 0.0
    }

    /// 隙間なく並んだ RGBA の割合を数える。`paints` なら、その画素を塗り替えもする。
    /// ほぼ透明の画素は数えず、触らない（`DominantColor.alphaFloor`）。
    /// **割合は塗るのと同じ画素で数える**（縮めた絵で数えると、小さな白飛びが周りとならされて「なし」になる）
    static func scan(_ rgba: inout [UInt8], paints: Bool) -> Share {
        var blown = 0, crushed = 0, count = 0
        rgba.withUnsafeMutableBufferPointer { p in
            var i = 0
            while i + 3 < p.count {
                defer { i += 4 }
                guard p[i + 3] >= DominantColor.alphaFloor else { continue }
                count += 1
                guard let mark = mark(p[i], p[i + 1], p[i + 2]) else { continue }
                if mark == .blown { blown += 1 } else { crushed += 1 }
                if paints { (p[i], p[i + 1], p[i + 2]) = mark == .blown ? blownColor : crushedColor }
            }
        }
        return count > 0 ? Share(blown: Double(blown) / Double(count), crushed: Double(crushed) / Double(count)) : Share()
    }
}
