import Foundation
import Combine

/// 「自分のフィルム」を端末に残す係（2026-12-29）。置き場は Application Support の `own-films.json`。
///
/// - 端末ごとに1つ（人ごとに分けない）。サーバーには送らない。退会で消す（`AccountLocalData`・付けた名前は本人の物）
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

    private let url: URL
    private var loaded = false

    init(url: URL? = nil) {
        self.url = url ?? Self.defaultURL()
        load()
    }

    static func defaultURL() -> URL {
        (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("own-films.json")
    }

    /// 端末から読む（編集画面を開くたびに呼んでよい。読めていれば何もしない）
    func load() {
        guard !loaded else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            loaded = true
            return
        }
        guard let data = try? Data(contentsOf: url) else { return }
        list = (try? JSONDecoder().decode(OwnPhotoFilms.self, from: data)) ?? OwnPhotoFilms()
        loaded = true
    }

    /// 今の色を残す
    func add(_ look: PhotoLook) -> SaveOutcome {
        load()
        var next = list
        guard let film = next.add(look) else { return .full }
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

    /// 全部消す（退会）
    static func removeAll(url: URL? = nil) {
        let target = url ?? defaultURL()
        try? FileManager.default.removeItem(at: target)
        if shared.url == target { shared.list = OwnPhotoFilms() }
    }

    private func write(_ next: OwnPhotoFilms) -> Bool {
        guard loaded else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: url, options: .atomic)
        } catch {
            DevLog.print("[own-films] 書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
            return false
        }
        list = next
        return true
    }
}
