import Foundation
import Combine

/// 「自分のフィルム」を端末に残す係（2026-12-29）。置き場は Application Support の `own-films/<人の id の16進>.json`。
///
/// - 人ごとに分けて置く。サーバーには送らない。ログアウトでは消さない（同じ人が入り直すと戻る）。
///   退会でその人の分だけ消す（`AccountLocalData`）
/// - 書けなかったら画面の並びも変えない（残したつもりで、次に開くと消えているのを防ぐ）
/// - **在るのに読めないとき**（端末のロックを一度も解いていないなど）は、上書きせずに失敗を返す。
///   中身が壊れていて読めないときは空から始める
@MainActor
final class OwnFilmStore: ObservableObject {

    static let shared = OwnFilmStore()

    enum SaveOutcome: Equatable {
        case saved(OwnPhotoFilm)
        /// もう `OwnPhotoFilms.limit` 個ある
        case full
        /// 端末に書けなかった
        case failed
    }

    @Published private(set) var list = OwnPhotoFilms()
    var films: [OwnPhotoFilm] { list.films }

    private(set) var userId: String?
    private let root: URL
    private var loaded = false

    init(root: URL? = nil) {
        self.root = root ?? Self.defaultRoot()
    }

    static func defaultRoot() -> URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("own-films", isDirectory: true)
    }

    private static func fileURL(root: URL, userId: String) -> URL {
        root.appendingPathComponent(OfflineTripStore.hex(userId) + ".json")
    }

    private var url: URL? { userId.map { Self.fileURL(root: root, userId: $0) } }

    /// ログインしている人のフィルムに切り替える（同じ人なら何もしない）
    func use(userId: String?) {
        let id = userId.flatMap { $0.isEmpty ? nil : $0 }
        guard id != self.userId else { return }
        self.userId = id
        list = OwnPhotoFilms()
        loaded = false
        load()
    }

    /// 端末から読む（編集画面を開くたびに呼んでよい。読めていれば何もしない）
    func load() {
        guard !loaded, let url else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            loaded = true
            return
        }
        guard let data = try? Data(contentsOf: url) else { return }
        list = (try? JSONDecoder().decode(OwnPhotoFilms.self, from: data)) ?? OwnPhotoFilms()
        loaded = true
    }

    /// 今の色を残す。`dials` は動かしていたつまみ（`OwnPhotoFilm.dials`）
    func add(_ look: PhotoLook, dials: PhotoRecipe? = nil) -> SaveOutcome {
        load()
        var next = list
        guard let film = next.add(look, dials: dials) else { return .full }
        return write(next) ? .saved(film) : .failed
    }

    /// 名前を変える。書けなければ false
    @discardableResult
    func rename(_ id: String, to name: String) -> Bool {
        var next = list
        next.rename(id, to: name)
        return next == list || write(next)
    }

    /// 消す。書けなければ false。使っている下書きの色は変わらない（レシピが見た目を持つ）
    @discardableResult
    func remove(_ id: String) -> Bool {
        var next = list
        next.remove(id)
        return next == list || write(next)
    }

    /// 退会した人の分を消す（`AccountLocalData`）
    static func removeData(for userId: String, root: URL? = nil) {
        guard !userId.isEmpty else { return }
        try? FileManager.default.removeItem(at: fileURL(root: root ?? defaultRoot(), userId: userId))
        if shared.userId == userId { shared.use(userId: nil) }
    }

    private func write(_ next: OwnPhotoFilms) -> Bool {
        guard loaded, let url else { return false }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: url, options: .atomic)
        } catch {
            DevLog.print("[own-films] 書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
            return false
        }
        list = next
        return true
    }
}
