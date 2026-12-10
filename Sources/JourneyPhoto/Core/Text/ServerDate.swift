import Foundation

/// サーバーと端末の中の時刻の文字列（ISO 8601）を読む・書く、アプリで1つの部品（2026-12-10 判断）。
///
/// 前は12のファイルが、それぞれ「小数秒あり → なし」の2つの書式器を持っていた（呼ぶたびに作る所もあった）。
///
/// **小数秒の有無どちらでも読む。** `ISO8601DateFormatter` は `withFractionalSeconds` を付けると
/// 小数秒の無い文字列を読めなくなる（付けなければ逆）。いまのサーバーは `new Date().toISOString()` なので
/// 小数秒つきだが、片方しか読めない作りにすると、書き方が変わった日に時刻が丸ごと消える。
/// 前の版の下書き（ミリ秒なし）も読む。時差つき（`+09:00`）も読む。
///
/// 2026-11-26 判断（アプリを軽く）: **読んだ答えを控える**（`ParsedDates`）。`ISO8601DateFormatter` の読みは重く
/// （Mac run 1804 の積みの見本で、ホームの止まりの最中に ICU の `DateFormatSymbols::loadAllSymbols` まで降りていた）、
/// 同じ文字列を何度も読んでいた——DM の1通は描くたびに時刻を出すか・前とつなげるか・日の区切りで 4〜8 回、
/// ホームの新しい投稿・今週のお題・コメントの見出しも写真ごとに body のたびに読む。文字列が同じなら答えも同じ。
///
/// 2026-12-10 判断（Swift 6）: 書式器は**一度だけ作り、`Locked` の中で使う**（前は `nonisolated(unsafe)` で
/// 持っていた）。`Date.ISO8601FormatStyle` にしなかったのは、iOS 17 では Foundation の作りが iOS 18 と違い、
/// 小数秒と時差の読み方が今と同じかをここ（Linux）と Mac の試験（iOS 18 以降）で確かめられないため。
/// 書式器はそのままにして、読み方を変えない。読んだ答えは控えるので、ロックで待つのは初めての文字列だけ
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

/// `ServerDate.parse` の答えの控え（2026-11-26 判断）。読めなかった文字列も「読めない」と控える。
/// 増えすぎたら一度に空にする（時刻の文字列は投稿・メッセージごとに違うので、長く使うと際限なく増える）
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
