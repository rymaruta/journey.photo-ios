import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import JourneyPhoto

// MARK: ソースの文字を読む試験

/// `parts` が、この順で `text` に出てくること
func assertInOrder(_ parts: [String], in text: String, _ what: String,
                   file: StaticString = #filePath, line: UInt = #line) {
    var cursor = text.startIndex
    for part in parts {
        guard let found = text.range(of: part, range: cursor..<text.endIndex) else {
            XCTFail("\(what): 「\(part)」が無いか、順が違う", file: file, line: line)
            return
        }
        cursor = found.upperBound
    }
}

/// `start` から次の `end` の手前まで（`start` を含む）。`start` が無ければ空、`end` が無ければ終わりまで
func section(_ text: String, from start: String, to end: String) -> String {
    guard let head = text.range(of: start) else { return "" }
    let rest = text[head.lowerBound...]
    let tail = rest.range(of: end, range: rest.index(after: rest.startIndex)..<rest.endIndex)
    return String(rest[..<(tail?.lowerBound ?? rest.endIndex)])
}

/// `section` の、`start` を含まない版
func sectionAfter(_ text: String, from start: String, to end: String) -> String {
    guard let head = text.range(of: start) else { return "" }
    let rest = text[head.upperBound...]
    return String(rest[..<(rest.range(of: end)?.lowerBound ?? rest.endIndex)])
}

/// `section` の、`start` か `end` が無ければ落ちる版
func requiredSection(_ text: String, from start: String, to end: String) throws -> String {
    let lower = try XCTUnwrap(text.range(of: start), "「\(start)」が見つからない")
    let upper = try XCTUnwrap(text.range(of: end, range: lower.upperBound..<text.endIndex), "「\(end)」が見つからない")
    return String(text[lower.lowerBound..<upper.lowerBound])
}

// MARK: 通信

/// 要求の本文を終わりまで読む
func readAll(_ stream: InputStream?) -> Data? {
    guard let stream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while stream.hasBytesAvailable {
        let n = stream.read(&buffer, maxLength: buffer.count)
        if n <= 0 { break }
        data.append(buffer, count: n)
    }
    return data
}

extension ScriptedProtocol {
    /// 写真の保存（`/upload/save`）で送った本文
    static func saveBodies() -> [[String: Any]] {
        calls.filter { $0.path == "/upload/save" }.compactMap { call in
            call.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }
    }
}

/// 送り終わるのを待つ
@MainActor
func settle(_ center: StoryUploadCenter) async {
    for _ in 0..<200 {
        guard case .sending = center.phase else { return }
        await Task.yield()
    }
}
