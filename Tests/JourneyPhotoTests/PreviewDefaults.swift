import Foundation

/// 画面写真の見本の鍵（UI テストが `-JPPreview… YES` の起動の引数で渡す名前）を置いて試し、終わったら前の値に戻す。
///
/// 2026-12-10 判断（札 #816）: 見本の鍵は、ソースに `static let …Key = "JPPreview…"` と書いてあるかを字で照らしていた。
/// 字の照らしは、名前を変えても中身の読み方を壊しても気づけない。鍵の名前で値を置き、`PreviewSession` が
/// その値を読むか（動き）で確かめる。値は起動の引数と同じく字で置く（`"YES"`・`"7"`）
enum PreviewDefaults {

    static func with<T>(_ values: [String: String], _ body: () throws -> T) rethrows -> T {
        let defaults = UserDefaults.standard
        let old = values.keys.map { ($0, defaults.object(forKey: $0)) }
        for (key, value) in values { defaults.set(value, forKey: key) }
        defer {
            for (key, value) in old {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        return try body()
    }
}
