import Foundation

/// サーバーと端末の中の時刻の文字列（ISO 8601）を読む、書く、アプリで1つの部品。
///
/// **小数秒の有無どちらでも読む。** `ISO8601DateFormatter` は `withFractionalSeconds` の有無で片方しか読めないので、2つ持つ。
/// 時差つき（`+09:00`）も読む。
///
/// **読んだ答えを控える**（`ParsedDates`）。読みは重く、同じ文字列を body のたびに何度も読む。書式器は一度だけ作り、`Locked` の中で使う。
/// `Date.ISO8601FormatStyle` にしないのは、iOS 17 で小数秒と時差の読み方が同じかを確かめられないため
enum ServerDate {

    /// ISO 8601 の時刻を読む（小数秒あり・なし、`Z`・時差つき）。読めなければ nil
    static func parse(_ text: String) -> Date? {
        ParsedDates.shared.value(for: text) {
            formatters.withLock { $0.fractional.date(from: text) ?? $0.plain.date(from: text) }
        }
    }

    /// 時刻を ISO 8601 で書く（UTC・`Z`）。`fractionalSeconds` でミリ秒まで書く
    /// （端末に覚える時刻の並びに使う。同じ秒に2つ保存すると古い順が決まらない）
    static func string(_ date: Date, fractionalSeconds: Bool = false) -> String {
        formatters.withLock { (fractionalSeconds ? $0.fractional : $0.plain).string(from: date) }
    }

    private struct Formatters {
        let fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()
        let plain: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            return formatter
        }()
    }

    private static let formatters = Locked(Formatters())
}

/// `ServerDate.parse` の答えの控え。読めなかった文字列も「読めない」と控える。増えすぎたら一度に空にする（時刻の
/// 文字列は投稿・メッセージごとに違うので、長く使うと際限なく増える）
final class ParsedDates: @unchecked Sendable {
    static let shared = ParsedDates()

    /// 控える数の上限。2026-12-10 判断: 読む所が DM の会話・ホームの写真・お知らせに加えて、下書き・ハイライト・
    /// 旅の一冊の写真・バッジにも広がったので、4096 から倍にした（1件は数十バイトで、8192 件でも 1MB に届かない）
    static let limit = 8192

    private var dates: [String: Date?] = [:]
    private let lock = NSLock()
    /// 読んだ回数（テスト用・控えに無かった回）
    private(set) var misses = 0

    func value(for text: String, _ make: () -> Date?) -> Date? {
        lock.lock()
        if let hit = dates[text] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let date = make()
        lock.lock()
        if dates.count >= Self.limit { dates.removeAll(keepingCapacity: true) }
        dates[text] = .some(date)
        misses += 1
        lock.unlock()
        return date
    }

    /// 控えの数（テスト用）
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return dates.count
    }

    func removeAll() {
        lock.lock()
        dates.removeAll()
        lock.unlock()
    }
}
