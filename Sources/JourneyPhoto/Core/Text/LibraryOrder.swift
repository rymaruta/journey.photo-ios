import Foundation

/// **投稿とストーリーの写真の一覧の並び順**（2026-12-24 owner「投稿するときは画像保存した順とか日付順とかに並び替えできるとわかりやすい」）。
///
/// 前は撮った日の新しい順だけで、LINE などで受け取って保存した写真が、撮られた日まで戻らないと見つからなかった。
/// はじめは「保存した順」（iPhone の写真アプリの「最近の項目」と同じ並び）。選んだ並びは端末に残し、投稿とストーリーで同じものを使う
enum LibraryOrder: String, CaseIterable, Identifiable, Sendable {
    /// この iPhone に入った順（新しいものが先）
    case saved
    /// 撮った日の順（新しいものが先）
    case taken

    var id: String { rawValue }

    var title: String {
        switch self {
        case .saved: return L("保存した順", "Recently added")
        case .taken: return L("撮った日順", "Date taken")
        }
    }

    /// メニューの読み上げ（いまの並びまで言う）
    var spoken: String { L("並び順、\(title)", "Sort by \(title)") }

    static let defaultsKey = "library.order"

    /// 前に選んだ並び。無い、または知らない値なら「保存した順」
    static func load(_ defaults: UserDefaults = .standard) -> LibraryOrder {
        defaults.string(forKey: defaultsKey).flatMap(LibraryOrder.init(rawValue:)) ?? .saved
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }

    /// 取り出した結果の何番目を、どの順に並べるか（新しいものから `limit` 件）。
    /// 「撮った日順」は新しい順に取り出すので頭から、「保存した順」は**古い順に返ってくる**ので後ろから読む
    func positions(count: Int, limit: Int) -> [Int] {
        let taking = max(0, min(count, limit))
        switch self {
        case .taken: return Array(0..<taking)
        case .saved: return (0..<taking).map { count - 1 - $0 }
        }
    }

    /// 日時の新しい順に並べたときの番号。**日時の読めないものが1つでもあれば並べ替えない**（元の並びのまま。
    /// 読めた分だけ動かすと、読めないものの前後が入れ替わる）。同じ日時は元の並びを保つ
    static func newestFirst(_ dates: [Date?]) -> [Int] {
        let known = dates.compactMap { $0 }
        guard known.count == dates.count else { return Array(dates.indices) }
        return known.indices.sorted { known[$0] == known[$1] ? $0 < $1 : known[$0] > known[$1] }
    }
}
