import XCTest
@testable import JourneyPhoto

/// 旅の本棚の試験の共通の道具（元のファイルを読む・見本の写真と旅・色の明るさと差）。
/// 2026-12-08: `TripBookshelfTests` をテーマごとに分けたときに、写しを作らないよう1つにまとめた
protocol TripShelfFixture {}

extension TripShelfFixture {

    func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/JourneyPhoto")
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func photo(_ id: String, date: String, color: String? = nil) throws -> Photo {
        var fields = ["\"id\":\"\(id)\"", "\"src\":\"https://x/\(id).jpg\"", "\"userId\":\"owner\"", "\"date\":\"\(date)\"",
                      "\"location\":\"金沢\""]
        if let color { fields.append("\"dominantColor\":\"\(color)\"") }
        return try JSONDecoder.api.decode(Photo.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    func trip(_ id: String, year: Int, month: Int, photos: Int = 2, days: Int = 1,
              color: String? = nil, isPrivate: Bool = false) throws -> TripBook.Trip {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let start = calendar.date(from: DateComponents(year: year, month: month, day: 10))!
        let end = calendar.date(byAdding: .day, value: days - 1, to: start)!
        let list = try (0..<photos).map { try photo("\(id)-\($0)", date: "\(year)-\(String(format: "%02d", month))-10", color: color) }
        return TripBook.Trip(id: id, place: "金沢", start: start, end: end, photos: list, isPrivate: isPrivate)
    }

    /// 元のファイルの `name` から、次の型の終わり（行頭の `}`）までの文
    func declaration(_ name: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: name), name)
        let rest = text[start.upperBound...]
        return rest.range(of: "\n}\n").map { String(rest[..<$0.lowerBound]) } ?? String(rest)
    }

    static func rgb(_ c: UInt32) -> [Double] {
        [Double(c >> 16 & 0xFF), Double(c >> 8 & 0xFF), Double(c & 0xFF)]
    }

    static func linear(_ v: Double) -> Double {
        let x = v / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ c: [Double]) -> Double {
        0.2126 * linear(c[0]) + 0.7152 * linear(c[1]) + 0.0722 * linear(c[2])
    }

    /// OKLab（人の目に近い色の差）での2色の距離
    static func oklabDistance(_ a: UInt32, _ b: UInt32) -> Double {
        func lab(_ c: UInt32) -> [Double] {
            let v = rgb(c).map(linear)
            let l = cbrt(0.4122214708 * v[0] + 0.5363325363 * v[1] + 0.0514459929 * v[2])
            let m = cbrt(0.2119034982 * v[0] + 0.6806995451 * v[1] + 0.1073969566 * v[2])
            let s = cbrt(0.0883024619 * v[0] + 0.2817188376 * v[1] + 0.6299787005 * v[2])
            return [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
                    1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
                    0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]
        }
        let x = lab(a), y = lab(b)
        return sqrt(zip(x, y).map { ($0 - $1) * ($0 - $1) }.reduce(0, +))
    }
}
