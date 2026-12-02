import Foundation

/// 単体テストが洗うアプリのソース（`Sources/JourneyPhoto` の下の `.swift` 全部）。**テストの1回の流れで1回だけ読む。**
///
/// 2026-12-02 判断（札 #811）: ソースを全部読む見張り（中黒 `NoMiddleDotSweepTests`・場所の呼び名 `PlaceTermWordingTests`・
/// 理由の要る API `ReviewPrivacyTests`・シートの閉じる `SheetClosePlacementTests`・画像を整える所 `PrepareOffMainTests`）が、
/// 試験ごとに約 840 のファイルを読み直していた。Mac の単体テストで、この5組の遅い試験が合わせて約 40 秒（run 2120）。
/// 読んだ中身は試験の間で変わらないので、ここで1回読んで使い回す。何を見るかは各試験のまま
enum AppSources {

    struct File: Sendable {
        /// `Sources/JourneyPhoto` からの道（例 `Features/Common/SheetCloseButton.swift`）
        let path: String
        let url: URL
        let text: String
        var name: String { url.lastPathComponent }
    }

    static let root: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/JourneyPhoto")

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
}
