import Foundation

/// 単体テストが読むリポジトリのファイル（アプリのソース・`project.yml`・UI テストなど）。**テストの1回の流れで1回だけ読む。**
///
/// 2026-12-02 判断（札 #811）: ソースを全部読む見張り（中黒 `NoMiddleDotSweepTests`・場所の呼び名 `PlaceTermWordingTests`・
/// 理由の要る API `ReviewPrivacyTests`・シートの閉じる `SheetClosePlacementTests`・画像を整える所 `PrepareOffMainTests`）が、
/// 試験ごとに約 840 のファイルを読み直していた。Mac の単体テストで、この5組が合わせて約 31 秒（run 2120）。
/// 読んだ中身は試験の間で変わらないので、ここで1回読んで使い回す。何を見るかは各試験のまま
///
/// 2026-12-10 判断（札 #816）: 1つのファイルを読む口（`text`・`code`）もここに置く。それまでは試験のファイルごとに
/// `source(_:)` などの読み込みを写していて（約 140 か所）、道の起点（リポジトリの根か `Sources/JourneyPhoto` か）と
/// 注記を落とすかどうかが、ファイルごとに割れていた。道はいつもリポジトリの根から書く
enum AppSources {

    struct File: Sendable {
        /// `Sources/JourneyPhoto` からの道（例 `Features/Common/SheetCloseButton.swift`）
        let path: String
        let url: URL
        let text: String
        var name: String { url.lastPathComponent }
    }

    /// リポジトリの根（`project.yml` のある所）
    static let repoRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// アプリのソースの根（`Sources/JourneyPhoto`）
    static let root: URL = repoRoot.appendingPathComponent("Sources/JourneyPhoto")

    /// 1つのファイルの中身。道はリポジトリの根から（例 `Sources/JourneyPhoto/App/RootView.swift`・`project.yml`）。
    /// 同じファイルは1回だけ読む
    static func text(_ path: String) throws -> String {
        try cache.value(for: path) { try String(contentsOf: repoRoot.appendingPathComponent(path), encoding: .utf8) }
    }

    /// `text(_:)` から、注記だけの行（空白のあと `//` で始まる行。`///` も）を落としたもの。
    /// 注記に書いた名前や言葉で、見張りが通ったり落ちたりしないようにする
    static func code(_ path: String) throws -> String {
        try cache.value(for: "code:" + path) { droppingCommentLines(try text(path)) }
    }

    /// 文字でないファイル・JSON（例 `Sources/JourneyPhoto/Resources/WhatsNew.json`）。道はリポジトリの根から
    static func data(_ path: String) throws -> Data {
        try Data(contentsOf: repoRoot.appendingPathComponent(path))
    }

    /// 探す画面（`Features/Search/SearchView` で始まるファイル）の中身を1つにつないだもの。
    /// 2026-12-24（札 #1059）: `SearchView` を拡張のファイルに分けたので、複数の所にまたがる配線の試験が使う
    static func searchViewSources() throws -> String {
        try swiftFiles().filter { $0.path.hasPrefix("Features/Search/SearchView") }.map(\.text).joined(separator: "\n")
    }

    /// 注記だけの行を落とす（行の途中の注記は残る）
    static func droppingCommentLines(_ text: String) -> String {
        text.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// 全部の `.swift`（道の順）。読めないファイルがあれば、使う試験ごとに同じ失敗で落ちる
    static func swiftFiles() throws -> [File] { try loaded.get() }

    private static let loaded: Result<[File], any Error> = Result(catching: {
        let urls = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL } ?? [])
            .filter { $0.pathExtension == "swift" }
        return try urls.map { url in
            File(path: url.path.replacingOccurrences(of: root.path + "/", with: ""), url: url,
                 text: try String(contentsOf: url, encoding: .utf8))
        }.sorted { $0.path < $1.path }
    })

    private static let cache = Cache()

    /// 読んだ中身の置き場。試験は並んで走ることがあるので、鍵で守る
    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var texts: [String: String] = [:]

        func value(for key: String, read: () throws -> String) throws -> String {
            lock.lock()
            if let hit = texts[key] { lock.unlock(); return hit }
            lock.unlock()
            let text = try read()
            lock.lock()
            texts[key] = text
            lock.unlock()
            return text
        }
    }
}
