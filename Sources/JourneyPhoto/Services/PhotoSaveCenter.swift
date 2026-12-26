import Combine
import Foundation
import Photos

/// 端末の写真へ足す物（自分で撮った写真と動画、自分の写真から作った絵と動画だけ）
enum PhotoSaveItem: Equatable, Sendable {
    case photo(Data)
    case video(URL)
}

/// 端末の写真へ足す口（追加だけの許可）。試験で差し替える
struct PhotoSaveWriter: Sendable {
    var status: @Sendable () -> PHAuthorizationStatus
    /// まだ決まっていないときだけ、iOS の許可の窓が出る
    var request: @Sendable () async -> PHAuthorizationStatus
    /// 渡した順に足す。**全部入るか、1つも入らないか**（1回の変更にまとめる）ので、空き容量が足りずに失敗しても、
    /// 押し直して同じ写真が二重に入らない
    var write: @Sendable ([PhotoSaveItem]) async throws -> Void

    static let live = PhotoSaveWriter(
        status: { PHPhotoLibrary.authorizationStatus(for: .addOnly) },
        request: { await PHPhotoLibrary.requestAuthorization(for: .addOnly) },
        write: { items in
            try await PHPhotoLibrary.shared().performChanges {
                for item in items {
                    let request = PHAssetCreationRequest.forAsset()
                    switch item {
                    case .photo(let data): request.addResource(with: .photo, data: data, options: nil)
                    case .video(let url): request.addResource(with: .video, fileURL: url, options: nil)
                    }
                }
            }
        })
}

/// **写真への保存は全部ここを通す**（2026-12-26 判断）。
///
/// 前は7か所がそれぞれ保存し、許可を断られていると文が数秒出て消えるだけで、設定へ行く口が無かった。撮った写真を裏で残す
/// カメラ（投稿、ストーリー）は、残らなくても何も言わなかった。
///
/// - 断られていたら、閉じるまで消えない知らせ（`PhotoSaveNotice`）に「設定を開く」を1つ。設定で許可して戻ったら、
///   押し直さなくても、残しておいた物を保存する。知らせがまだ出ている間だけ（閉じたら、しないと決めたとみなす）
/// - **iOS は、設定で許可を変えるとアプリを終わらせることがある。** 「設定を開く」を押したときに物を端末へ書き、次の起動で
///   許可されていて、同じ人のままなら保存する（`PhotoSaveStash`）。撮った写真を失わない。1回きりで、保存しなくても消す
/// - 空き容量などの失敗と、端末の制限（ペアレンタルコントロールなど）では、設定を勧めない
/// - 裏で残すだけのカメラ（`automatic`）は、断られたままなら1回だけ知らせる（撮るたびに言わない）
@MainActor
final class PhotoSaveCenter: ObservableObject {

    static let shared = PhotoSaveCenter(writer: PreviewSession.photoSaveWriter ?? .live)

    /// 知らせを出す画面
    enum Place: Equatable {
        case compose, compare, edit, recap, reel, story, camera
    }

    struct Notice: Equatable, Identifiable {
        enum Kind: Equatable {
            /// 許可が無い
            case denied
            /// 端末の制限で足せない（設定を開いても変えられない）
            case restricted
            /// ほかの失敗（裏で残すカメラだけ。押した人への失敗は、画面ごとの文で言う）
            case failed
            /// 設定から戻って保存できた
            case saved
        }

        let id = UUID()
        let place: Place
        let kind: Kind
        let title: String
        var message: String?
        /// 保存できた物の名前（押すボタンの形を「保存しました」に替える）
        var keys: Set<String> = []

        static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
    }

    /// 待っている物。同じ名前は入れ替える（同じ絵を2回押しても1枚）
    private struct Waiting {
        let key: String
        let items: [PhotoSaveItem]
    }

    /// 待つ写真の数の上限（原寸を持ち続けない）
    static let waitingLimit = 10
    static let savedSeconds: UInt64 = 3
    static let toldKey = "photoSave.deniedTold"

    @Published private(set) var notice: Notice?

    private let writer: PhotoSaveWriter
    private let stash: PhotoSaveStash
    private let defaults: UserDefaults
    private var waiting: [Waiting] = []
    private var resuming = false
    /// 起動の続き（`use`）を済ませた
    private var launched = false
    private var starting = false
    /// いまの人（ログインしていなければ nil）
    private var owner: String?

    init(writer: PhotoSaveWriter = .live, stash: PhotoSaveStash = PhotoSaveStash(), defaults: UserDefaults = .standard) {
        self.writer = writer
        self.stash = stash
        self.defaults = defaults
    }

    func notice(in places: [Place]) -> Notice? {
        notice.flatMap { places.contains($0.place) ? $0 : nil }
    }

    /// 保存する
    /// - Parameters:
    ///   - key: 物の名前。撮った1枚ごとに違う名前、押すたびに作り直す絵は同じ名前
    ///   - automatic: 押していないのに裏で残す回（撮った写真を残すカメラ）
    @discardableResult
    func save(_ items: [PhotoSaveItem], key: String = UUID().uuidString, from place: Place,
              automatic: Bool = false) async -> ComposeGuide.SaveOutcome {
        let asked = writer.status() == .notDetermined
        switch await writer.request() {
        case .authorized, .limited:
            break
        case .restricted:
            Self.discard(items)
            if automatic, !defaults.bool(forKey: Self.toldKey) {
                defaults.set(true, forKey: Self.toldKey)
                notice = Notice(place: place, kind: .restricted, title: Self.title, message: Self.restrictedText)
            }
            return .restricted
        default:
            // いま「許可しない」を選んだばかりの人に、裏で残すだけの物で重ねて言わない
            if automatic, asked || defaults.bool(forKey: Self.toldKey) {
                Self.discard(items)
                return .denied
            }
            if automatic { defaults.set(true, forKey: Self.toldKey) }
            keep(Waiting(key: key, items: items), for: place)
            notice = Notice(place: place, kind: .denied, title: Self.title, message: Self.willSaveText)
            return .denied
        }
        do {
            try await writer.write(items)
            defaults.removeObject(forKey: Self.toldKey)
            Self.discard(items)
            // まだ待っている物があれば（前に撮った1枚など）、知らせを残す
            waiting.removeAll { $0.key == key }
            if waiting.isEmpty { close(place) }
            return .saved
        } catch {
            if automatic {
                keep(Waiting(key: key, items: items), for: place)
                notice = Notice(place: place, kind: .failed, title: Self.title)
            }
            return .failed
        }
    }

    /// 「設定を開く」。戻るまでにアプリが終わっても保存できるよう、先に端末へ書いておく
    func openSettings(_ open: @escaping @MainActor () -> Void) async {
        let items = waiting.flatMap(\.items), stash = stash, owner = owner
        await Task.detached(priority: .userInitiated) { stash.write(items, owner: owner) }.value
        open()
    }

    /// 前面に戻った。許可されていて、知らせがまだ出ていれば、待っている物を保存する
    func returned() async {
        // 起動の続きより先に来た回は、置いてある物を消さない
        guard launched, !starting, !resuming else { return }
        stash.clear()
        guard let shown = notice, shown.kind == .denied else { return }
        guard Self.allows(writer.status()) else { return }
        await saveWaiting(shown.place)
    }

    /// 「もう一度」（空き容量などの失敗）
    func retry() async {
        guard !resuming, let shown = notice, shown.kind == .failed else { return }
        await saveWaiting(shown.place)
    }

    private func saveWaiting(_ place: Place) async {
        resuming = true
        defer { resuming = false }
        let kept = waiting
        let items = kept.flatMap(\.items)
        guard !items.isEmpty else { return close(place) }
        do {
            try await writer.write(items)
        } catch {
            notice = Notice(place: place, kind: .failed, title: Self.title)
            return
        }
        defaults.removeObject(forKey: Self.toldKey)
        let done = Notice(place: place, kind: .saved, title: Self.savedText(items), keys: Set(kept.map(\.key)))
        dropWaiting()
        notice = done
        Task {
            try? await Task.sleep(nanoseconds: Self.savedSeconds * 1_000_000_000)
            if notice?.id == done.id { notice = nil }
        }
    }

    /// 起動の続きの結果（知らせの文）
    enum Resumed: Equatable {
        case saved(String)
        case failed(String)
    }

    /// ログインの確かめが済んだ・人が替わった（ログインしていなければ nil）。
    ///
    /// 起動して最初の1回は、設定で許可を変えてアプリが終わった回の続き。**同じ人のままで、許可されているときだけ**保存する。
    /// 2回目からは、人が替わったら、前の人が待たせていた物を手放す
    func use(userId: String?) async -> Resumed? {
        let previous = owner
        owner = userId
        guard !launched else {
            if previous != userId {
                stash.clear()
                notice = nil
                dropWaiting()
            }
            return nil
        }
        launched = true
        starting = true
        // 取り出した時点で、次の起動の対象から外れる（保存の途中でアプリが終わっても、二重に保存しない）
        let left = stash.take()
        defer {
            stash.clear()
            starting = false
        }
        guard let left, left.owner == userId, !left.items.isEmpty, Self.allows(writer.status()) else { return nil }
        guard (try? await writer.write(left.items)) != nil else { return .failed(ComposeGuide.message(for: .failed)) }
        defaults.removeObject(forKey: Self.toldKey)
        return .saved(Self.savedText(left.items))
    }

    /// 知らせを閉じた、画面を閉じた。待っている物も手放す
    func close(_ place: Place) {
        guard notice?.place == place else { return }
        notice = nil
        dropWaiting()
    }

    // MARK: - 中

    private func keep(_ next: Waiting, for place: Place) {
        // 前の画面の物は持ち越さない（構図のカメラと、その上の見くらべる画面は続き）
        if let now = notice?.place, now != place, ![now, place].allSatisfy([.compose, .compare].contains) { dropWaiting() }
        waiting.removeAll { $0.key == next.key }
        waiting.append(next)
        while waiting.count > 1, waiting.reduce(0, { $0 + $1.items.count }) > Self.waitingLimit { Self.discard(waiting.removeFirst().items) }
    }

    private func dropWaiting() {
        waiting.forEach { Self.discard($0.items) }
        waiting = []
    }

    /// 自分で取った写し（`ownCopy`）だけを消す。ほかの画面の動画には触らない
    private static func discard(_ items: [PhotoSaveItem]) {
        for case .video(let url) in items where url.lastPathComponent.hasPrefix(copyPrefix) {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func allows(_ status: PHAuthorizationStatus) -> Bool { status == .authorized || status == .limited }

    // MARK: - 文

    /// 題と説明は、375pt の幅で1行ずつに収まる長さ（横に「設定を開く」が並ぶ）
    static var title: String { ComposeGuide.message(for: .denied) }
    static var willSaveText: String { L("許可して戻ると保存します", "Allow it to save this") }
    static var restrictedText: String { L("この iPhone では制限されています", "It's restricted on this iPhone") }

    static func savedText(_ items: [PhotoSaveItem]) -> String {
        if items.count > 1 { return L("\(items.count)件を写真に保存しました", "Saved \(items.count) items to Photos") }
        if case .video? = items.first { return L("動画を写真に保存しました", "Saved the video to Photos") }
        return L("写真に保存しました", "Saved to Photos")
    }

    /// 録画した動画は、作る画面が受け取ると元のファイルが消えることがあるので、先に写しを取る（同じ入れ物の中の写しは一瞬）
    nonisolated static let copyPrefix = "photo-save-"

    static func ownCopy(of url: URL) -> URL {
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(copyPrefix)\(UUID().uuidString)").appendingPathExtension(url.pathExtension)
        return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? url : copy
    }
}

/// 「設定を開く」から戻るまでにアプリが終わった回のために、保存を待つ物を端末に置く。バックアップには入れない。
///
/// 残さない: 前面に戻った、次の起動で取り出した、人が替わった、のどれでも消す。1日より古い物は使わずに消す
struct PhotoSaveStash: Sendable {

    static let maxAge: TimeInterval = 24 * 60 * 60
    /// 置いた人の ID（ログインしていなければ空）を書くファイル
    private static let ownerFile = "owner"
    private let root: URL
    /// 取り出した物の置き場。**次の起動はここを読まずに消す**
    private var taken: URL { root.deletingLastPathComponent().appendingPathComponent(root.lastPathComponent + "-taken") }

    init(root: URL? = nil) {
        self.root = root ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("photo-save", isDirectory: true)
    }

    func write(_ items: [PhotoSaveItem], owner: String?) {
        clear()
        guard !items.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            OfflineTripStore.excludeFromBackup(root)
            for (index, item) in items.enumerated() {
                let name = String(format: "%03d", index)
                switch item {
                case .photo(let data):
                    try data.write(to: root.appendingPathComponent(name + ".photo"), options: .atomic)
                case .video(let url):
                    // 種類が分かるよう、元の拡張子のまま
                    let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
                    try FileManager.default.copyItem(at: url, to: root.appendingPathComponent(name).appendingPathExtension(ext))
                }
            }
            // 最後に書く（途中で終わった置きかけは、持ち主が無いので使わない）
            try Data((owner ?? "").utf8).write(to: root.appendingPathComponent(Self.ownerFile), options: .atomic)
        } catch {
            // 置けなくても設定は開く（アプリが終わらなければ、手元の物で保存できる）
            DevLog.print("[photo-save] 書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
            clear()
        }
    }

    /// 置いてある物を1回だけ取り出す。使い終わったら `clear`
    func take(now: Date = Date()) -> (owner: String?, items: [PhotoSaveItem])? {
        // 前の起動が取り出したまま終わった物。保存できていたかもしれないので使わない
        try? FileManager.default.removeItem(at: taken)
        let ownerURL = root.appendingPathComponent(Self.ownerFile)
        guard let ownerData = try? Data(contentsOf: ownerURL),
              // 動画の写しは元の日付を引き継ぐことがあるので、最後に書いた物の日付で見る
              let written = (try? FileManager.default.attributesOfItem(atPath: ownerURL.path))?[.modificationDate] as? Date,
              now.timeIntervalSince(written) < Self.maxAge,
              (try? FileManager.default.moveItem(at: root, to: taken)) != nil else {
            clear()
            return nil
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: taken, includingPropertiesForKeys: nil)) ?? []
        let items: [PhotoSaveItem] = files.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { url in
            if url.lastPathComponent == Self.ownerFile { return nil }
            guard url.pathExtension == "photo" else { return .video(url) }
            return (try? Data(contentsOf: url)).map { .photo($0) }
        }
        let owner = String(decoding: ownerData, as: UTF8.self)
        return (owner.isEmpty ? nil : owner, items)
    }

    func clear() {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: taken)
    }
}
