import CryptoKit
import Foundation

/// 撮影地を探す部品（写真を特徴にするモデルと、観光スポットの特徴の表）の目録。サイトの `app/data/photo-match/manifest.json`。
/// 形と配り方は photo-gallery の `docs/photo-match-data.md`
struct PlacePartsManifest: Codable, Equatable, Sendable {

    struct File: Codable, Equatable, Sendable {
        let path: String
        let bytes: Int
        let sha256: String
    }

    struct Model: Codable, Equatable, Sendable {
        let path: String
        let files: [File]
    }

    let format: Int
    let version: String
    let table: File
    let model: Model

    static let name = "manifest.json"
    /// 使ってよい計算の版。🔴 札の線（`PlaceMatchRules`）はこの版で測った値なので、版だけを替えない
    static let supportedVersion = "tinyclip39-w8-d256-1"
    /// 全部でこれより大きければ、目録が壊れていると見る
    static let largest = 100_000_000

    /// 落とす物の全部（目録のある場所からの道）
    var files: [File] {
        [table] + model.files.map { File(path: "\(model.path)/\($0.path)", bytes: $0.bytes, sha256: $0.sha256) }
    }
    var bytes: Int { files.reduce(0) { $0 + $1.bytes } }

    /// 知っている形で、置き場の外を指していないか
    var isUsable: Bool {
        guard format == 1, version == Self.supportedVersion, Self.isPlain(model.path), model.path.hasSuffix(".mlmodelc"),
              Self.isPlain(table.path), table.path != Self.name, (1...50).contains(model.files.count),
              ([table] + model.files).allSatisfy({ (1...Self.largest).contains($0.bytes) }), bytes <= Self.largest,
              Set(files.map(\.path)).count == files.count else { return false }
        return model.files.allSatisfy { $0.path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { Self.isPlain(String($0)) } }
    }

    private static func isPlain(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }
}

/// 撮影地を探す部品の、端末の置き場（2026-12-27）。どれも重いので、画面の外で呼ぶ。
///
/// - 届いた分は `incoming` に書き足し（途中で切れても、続きから落とせる）、最後まで届いたら大きさと SHA-256 を確かめる。全部そろってから本来の名前へ移し、**最後に目録を書く**。
///   使うのは目録に載っている物だけなので、途中で終わっても、前の物がそのまま使える
/// - 名前には中身の指紋が入っている。前の版の物は、新しい目録を書いてから消す
/// - iCloud の控えには入れない（いつでも落とし直せる）
struct PlacePartsStore: Sendable {

    enum Failure: Error { case broken }

    let root: URL
    private var incoming: URL { root.appendingPathComponent("incoming", isDirectory: true) }
    private var manifestURL: URL { root.appendingPathComponent(PlacePartsManifest.name) }

    static let standard = PlacePartsStore(
        root: (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("place-parts", isDirectory: true))

    /// 使える物の目録（書いてある物が、書いてある大きさで在る）
    func installed() -> PlacePartsManifest? {
        guard let data = try? Data(contentsOf: manifestURL), let manifest = try? JSONDecoder().decode(PlacePartsManifest.self, from: data),
              manifest.isUsable, manifest.files.allSatisfy({ Self.size(of: root.appendingPathComponent($0.path)) == $0.bytes }) else { return nil }
        return manifest
    }

    /// まだ端末に無い物。`incoming` に残っている物は、中身を確かめてから数に入れる
    func missing(_ manifest: PlacePartsManifest) -> [PlacePartsManifest.File] {
        let ready = installed()?.files ?? []
        return manifest.files.filter { !ready.contains($0) && !Self.matches(incoming.appendingPathComponent($0.path), $0) }
    }

    /// 途中まで届いた分の大きさ（次はその続きから落とす）
    func received(_ file: PlacePartsManifest.File) -> Int {
        guard let size = Self.size(of: part(of: file)), size <= file.bytes else { return 0 }
        return size
    }

    /// 届いた分を、`offset` から後ろに書き足す
    func append(_ data: Data, to file: PlacePartsManifest.File, at offset: Int) throws {
        let place = part(of: file)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        OfflineTripStore.excludeFromBackup(root)
        if offset == 0 { return try data.write(to: place) }
        let handle = try FileHandle(forWritingTo: place)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(offset))
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// 最後まで届いた1つを確かめる。中身が違えば捨てて投げる
    func finish(_ file: PlacePartsManifest.File) throws {
        let place = part(of: file), done = incoming.appendingPathComponent(file.path)
        guard Self.matches(place, file) else {
            try? FileManager.default.removeItem(at: place)
            throw Failure.broken
        }
        try? FileManager.default.removeItem(at: done)
        try FileManager.default.moveItem(at: place, to: done)
    }

    private func part(of file: PlacePartsManifest.File) -> URL { incoming.appendingPathComponent(file.path + ".part") }

    /// 前の目録の、途中まで届いた物を捨てる
    func dropStale(_ manifest: PlacePartsManifest) {
        let keep = [manifest.table.path, manifest.table.path + ".part", manifest.model.path]
        for old in (try? FileManager.default.contentsOfDirectory(atPath: incoming.path)) ?? [] where !keep.contains(old) {
            try? FileManager.default.removeItem(at: incoming.appendingPathComponent(old))
        }
    }

    /// 全部そろっていれば入れ替える。そろっていなければ投げて、前の物のまま
    func install(_ manifest: PlacePartsManifest) throws {
        guard manifest.isUsable, missing(manifest).isEmpty else { throw Failure.broken }
        let ready = installed(), files = FileManager.default
        for name in [manifest.table.path, manifest.model.path] where name != ready?.table.path && name != ready?.model.path {
            // 前に途中で終わった回の残り。目録に載っていないので、使われていない
            try? files.removeItem(at: root.appendingPathComponent(name))
            try files.moveItem(at: incoming.appendingPathComponent(name), to: root.appendingPathComponent(name))
        }
        try JSONEncoder().encode(manifest).write(to: manifestURL, options: .atomic)
        let keep = [PlacePartsManifest.name, manifest.table.path, manifest.model.path]
        for old in (try? files.contentsOfDirectory(atPath: root.path)) ?? [] where !keep.contains(old) {
            try? files.removeItem(at: root.appendingPathComponent(old))
        }
    }

    /// 全部の中身が目録どおりか（大きさだけでなく SHA-256 まで）
    func isIntact(_ manifest: PlacePartsManifest) -> Bool {
        manifest.files.allSatisfy { Self.matches(root.appendingPathComponent($0.path), $0) }
    }

    func removeAll() { try? FileManager.default.removeItem(at: root) }

    /// 見比べる係を作る。読めない、形が合わない、モデルが動かないときは nil
    func matcher(_ manifest: PlacePartsManifest) -> PlaceMatcher? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(manifest.table.path)), let table = PlaceFeatureTable(data),
              let model = try? PhotoFeatureModel(root.appendingPathComponent(manifest.model.path, isDirectory: true),
                                                 version: manifest.version, outputs: table.inputs) else { return nil }
        return PlaceMatcher(extractor: model, table: table)
    }

    private static func size(of url: URL) -> Int? { try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize }

    private static func matches(_ url: URL, _ file: PlacePartsManifest.File) -> Bool {
        guard size(of: url) == file.bytes, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == file.sha256
    }
}
