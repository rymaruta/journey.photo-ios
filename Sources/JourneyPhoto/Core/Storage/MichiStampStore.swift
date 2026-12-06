import Foundation
import Combine

/// 道の駅の段の台帳を、**本人の端末だけ**に置く係（札 #829・2026-12-06 判断）。
///
/// 置き場: Application Support の `michi-stamps/<人の id の16進>/`。中に台帳（`ledger.json`）と、
/// 切り出したスタンプの絵（`s-<駅>-<時刻>.jpg`）と撮った写真の縮めたもの（`p-<駅>-<時刻>.jpg`）。
/// - サーバーには送らない・共有の道も作らない（CLAUDE.md「他人の写真は、その人のもの」の逆で、これは本人の物を本人だけに）
/// - 人ごとに分けて置く。ログアウトでは消さない（同じ人が入り直すと戻る）。退会で消す（`AccountLocalData`）
/// - 書けなかったら投げる（画面は失敗の知らせと「もう一度」を出す）。台帳は書けた分だけ変える
@MainActor
final class MichiStampStore: ObservableObject {

    static let shared = MichiStampStore()

    @Published private(set) var ledger = MichiStampLedger()
    /// 台帳を読めなかった（壊れていた）。読めないまま上書きしない
    @Published private(set) var readFailed = false
    private(set) var userId: String?

    /// 見本の台帳（画面写真の試験だけ）。絵は持たない（枠は見本の印で描く）
    private(set) var isSample = false

    private let root: URL
    private let fileManager: FileManager
    private let defaults: UserDefaults
    /// 投稿のあとに「今回は押さない」を選んだ駅（もう聞かない・人ごと・端末だけ）
    @Published private(set) var skipped: Set<String> = []

    static let ledgerName = "ledger.json"
    /// 切り出した絵の一辺と、撮った写真の長い辺（画素）
    nonisolated static let stampPixels: CGFloat = 640
    nonisolated static let photoPixels: CGFloat = 1600

    init(root: URL? = nil, fileManager: FileManager = .default, defaults: UserDefaults = .standard) {
        self.fileManager = fileManager
        self.defaults = defaults
        self.root = root ?? Self.defaultRoot(fileManager)
    }

    static func defaultRoot(_ fileManager: FileManager = .default) -> URL {
        (fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory).appendingPathComponent("michi-stamps", isDirectory: true)
    }

    private static func directory(root: URL, userId: String) -> URL {
        root.appendingPathComponent(OfflineTripStore.hex(userId), isDirectory: true)
    }

    private var directory: URL? { userId.map { Self.directory(root: root, userId: $0) } }

    /// 退会した人の台帳と絵を消す（`AccountLocalData`）
    static func removeData(for userId: String, root: URL? = nil, fileManager: FileManager = .default,
                           defaults: UserDefaults = .standard) {
        guard !userId.isEmpty else { return }
        defaults.removeObject(forKey: skippedKey(userId))
        try? fileManager.removeItem(at: directory(root: root ?? defaultRoot(fileManager), userId: userId))
        if shared.userId == userId { shared.use(userId: nil) }
    }

    // MARK: - 人の切り替え

    /// ログインしている人の台帳に切り替える（同じ人なら何もしない）
    func use(userId: String?) {
        let id = userId.flatMap { $0.isEmpty ? nil : $0 }
        guard id != self.userId || isSample else { return }
        self.userId = id
        isSample = false
        reload()
    }

    /// 端末から読み直す
    func reload() {
        readFailed = false
        skipped = userId.map { Set(defaults.stringArray(forKey: Self.skippedKey($0)) ?? []) } ?? []
        guard let directory else {
            ledger = MichiStampLedger()
            return
        }
        let url = directory.appendingPathComponent(Self.ledgerName)
        guard let data = try? Data(contentsOf: url) else {
            ledger = MichiStampLedger()
            return
        }
        if let decoded = try? JSONDecoder.michi.decode(MichiStampLedger.self, from: data) {
            ledger = decoded
        } else {
            ledger = MichiStampLedger()
            readFailed = true
        }
    }

    /// 画面写真の試験の見本を入れる（端末には書かない）
    func useSample(_ sample: MichiStampLedger, userId: String?) {
        self.userId = userId
        isSample = true
        readFailed = false
        ledger = sample
    }

    // MARK: - もう聞かない駅

    static func skippedKey(_ userId: String) -> String { "michi.skipped.\(OfflineTripStore.hex(userId))" }

    /// 「今回は押さない」を選んだ駅を覚える（投稿のあとにもう聞かない。頁から撮れば押せる）
    func skip(_ stationIds: [String]) {
        guard let userId, !isSample, !stationIds.isEmpty else { return }
        skipped.formUnion(stationIds)
        defaults.set(skipped.sorted(), forKey: Self.skippedKey(userId))
    }

    // MARK: - 絵

    func stampURL(_ record: MichiStampRecord) -> URL? { fileURL(record.stampFile) }
    func photoURL(_ record: MichiStampRecord) -> URL? { fileURL(record.photoFile) }

    /// 置き場の中のファイルだけ（`/` や `..` を含む名前は出さない）
    private func fileURL(_ name: String?) -> URL? {
        guard let name, !name.isEmpty, !name.contains("/"), !name.contains(".."), let directory else { return nil }
        return directory.appendingPathComponent(name)
    }

    // MARK: - 押す・直す・外す

    /// 押すもの
    struct Pressing: Sendable {
        let stationId: String
        let day: String?
        let photoId: String?
        /// 切り出した絵（JPEG）。無ければ写真のまま
        let stamp: Data?
        /// 撮った写真（縮めた JPEG）
        let photo: Data?
    }

    enum StoreError: Error { case signedOut, unreadableLedger }

    /// 押す。もう押してある駅は飛ばす（前の記録を残す）。押した駅の id を返す
    @discardableResult
    func press(_ items: [Pressing], now: Date = Date()) throws -> [String] {
        guard !isSample else { return pressSample(items, now: now) }
        guard let directory else { throw StoreError.signedOut }
        guard !readFailed else { throw StoreError.unreadableLedger }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var next = ledger
        var written: [String] = []
        var pressed: [String] = []
        do {
            for item in items where !next.has(item.stationId) {
                let stamp = try write(item.stamp, prefix: "s", stationId: item.stationId, now: now, into: directory)
                if let stamp { written.append(stamp) }
                let photo = try write(item.photo, prefix: "p", stationId: item.stationId, now: now, into: directory)
                if let photo { written.append(photo) }
                next.press(MichiStampRecord(stationId: item.stationId, day: item.day, pressedAt: now, photoId: item.photoId,
                                            stampFile: stamp, photoFile: photo))
                pressed.append(item.stationId)
            }
            guard !pressed.isEmpty else { return [] }
            try save(next, in: directory)
        } catch {
            // 台帳を書けなかった: 書いた絵を消して元のまま（半端な絵を残さない）
            for name in written { try? fileManager.removeItem(at: directory.appendingPathComponent(name)) }
            throw error
        }
        ledger = next
        return pressed
    }

    private func pressSample(_ items: [Pressing], now: Date) -> [String] {
        var pressed: [String] = []
        for item in items where ledger.press(MichiStampRecord(stationId: item.stationId, day: item.day, pressedAt: now,
                                                             photoId: item.photoId, stampFile: nil, photoFile: nil)) {
            pressed.append(item.stationId)
        }
        return pressed
    }

    /// 写真を替える（絵と写真を新しいものに。古いファイルは消す）
    func replaceImages(_ stationId: String, stamp: Data?, photo: Data?, now: Date = Date()) throws {
        guard !isSample else { return }
        guard let directory else { throw StoreError.signedOut }
        guard let index = ledger.records.firstIndex(where: { $0.stationId == stationId }) else { return }
        let old = ledger.records[index]
        var next = ledger
        let newStamp = try write(stamp, prefix: "s", stationId: stationId, now: now, into: directory)
        let newPhoto: String?
        do {
            newPhoto = try write(photo, prefix: "p", stationId: stationId, now: now, into: directory)
        } catch {
            if let newStamp { try? fileManager.removeItem(at: directory.appendingPathComponent(newStamp)) }
            throw error
        }
        next.records[index].stampFile = newStamp
        next.records[index].photoFile = newPhoto
        do {
            try save(next, in: directory)
        } catch {
            for name in [newStamp, newPhoto].compactMap({ $0 }) {
                try? fileManager.removeItem(at: directory.appendingPathComponent(name))
            }
            throw error
        }
        ledger = next
        removeFiles(of: old)
    }

    /// 駅を直す。先の駅がもう押してあれば直さず false
    @discardableResult
    func move(_ stationId: String, to target: String) throws -> Bool {
        var next = ledger
        guard next.move(stationId, to: target) else { return false }
        if !isSample {
            guard let directory else { throw StoreError.signedOut }
            try save(next, in: directory)
        }
        ledger = next
        return true
    }

    /// 外す（記録と絵を消す）
    func remove(_ stationId: String) throws {
        var next = ledger
        guard let removed = next.remove(stationId) else { return }
        if !isSample {
            guard let directory else { throw StoreError.signedOut }
            try save(next, in: directory)
        }
        ledger = next
        removeFiles(of: removed)
    }

    private func removeFiles(of record: MichiStampRecord) {
        for url in [stampURL(record), photoURL(record)].compactMap({ $0 }) { try? fileManager.removeItem(at: url) }
    }

    private func write(_ data: Data?, prefix: String, stationId: String, now: Date, into directory: URL) throws -> String? {
        guard let data, !data.isEmpty else { return nil }
        let safe = stationId.filter { $0.isLetter || $0.isNumber }
        let name = "\(prefix)-\(safe)-\(Int(now.timeIntervalSince1970 * 1000)).jpg"
        try data.write(to: directory.appendingPathComponent(name), options: PhotoEditSources.fileProtection)
        return name
    }

    private func save(_ ledger: MichiStampLedger, in directory: URL) throws {
        let data = try JSONEncoder.michi.encode(ledger)
        try data.write(to: directory.appendingPathComponent(Self.ledgerName), options: PhotoEditSources.fileProtection)
    }
}

private extension JSONEncoder {
    static var michi: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

private extension JSONDecoder {
    static var michi: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
