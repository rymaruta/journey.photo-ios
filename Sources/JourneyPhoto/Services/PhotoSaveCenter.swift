import Combine
import Foundation
import Photos

/// 端末の写真へ足す物（自分で撮った写真と動画、自分の写真から作った絵と動画だけ）
enum PhotoSaveItem: Equatable, Sendable {
    case photo(Data)
    /// 許可を待つ間、端末のファイルに置いた写真（`PhotoSaveStash`）
    case photoFile(URL)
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
                    case .photoFile(let url): request.addResource(with: .photo, fileURL: url, options: nil)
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
/// - 待つ物はメモリに持たず、断られた時点で端末のファイルに置く（`PhotoSaveStash`）。**iOS は、設定で許可を変えるとアプリを
///   終わらせることがある**ので、次の起動で許可されていて、同じ人のままなら保存する。1回きり
/// - 消すのは、保存できた、知らせか画面を閉じた、人が替わった、1日たった、のどれか。許可せずに戻っただけでは消さない
/// - 空き容量などの失敗と、端末の制限（ペアレンタルコントロールなど）では、設定を勧めない
/// - 裏で残すだけのカメラ（`automatic`）は、断られたままなら1回だけ知らせる（撮るたびに言わない）
@MainActor
final class PhotoSaveCenter: ObservableObject {

    static let shared = PhotoSaveCenter(writer: PreviewSession.photoSaveWriter ?? .live)

    /// 知らせを出す画面
    enum Place: Equatable {
        case compose, compare, edit, recap, reel, story
        /// 投稿の画面と、道の駅のスタンプのカメラ（`CameraPicker`）
        case camera, stamp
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
        /// 「もう一度」で保存し直す物がある
        var canRetry = false

        static func == (a: Notice, b: Notice) -> Bool { a.id == b.id }
    }

    /// 待っている物。同じ名前は入れ替える（同じ絵を2回押しても1枚）
    private struct Waiting {
        let key: String
        /// 撮った順
        let order: Int
        let items: [PhotoSaveItem]
    }

    static let savedSeconds: UInt64 = 3
    static let toldKey = "photoSave.deniedTold"

    @Published private(set) var notice: Notice?

    private let writer: PhotoSaveWriter
    private let stash: PhotoSaveStash
    private let defaults: UserDefaults
    private var waiting: [Waiting] = []
    private var nextOrder = 0
    /// 手放すたびに進む（書いている間に閉じた物を、あとから足さない）
    private var generation = 0
    /// 端末に書いている最中の数
    private var writing = 0
    private var resuming = false
    /// 起動の続き（`use`）を済ませた
    private var launched = false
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
            let shown = notice(in: [place])?.kind == .denied
            // いま「許可しない」を選んだばかりの人に、裏で残すだけの物で重ねて言わない。知らせが出ている間の2枚目は、一緒に待たせる
            if automatic, !shown, asked || defaults.bool(forKey: Self.toldKey) {
                Self.discard(items)
                return .denied
            }
            if automatic { defaults.set(true, forKey: Self.toldKey) }
            await wait(items, key: key, place: place, kind: .denied, message: Self.willSaveText, quiet: automatic && shown)
            return .denied
        }
        do {
            try await writer.write(items)
            defaults.removeObject(forKey: Self.toldKey)
            Self.discard(items)
            // まだ待っている物があれば（前に撮った1枚など）、知らせを残す
            drop { $0.key == key }
            if waiting.isEmpty { close(place) }
            return .saved
        } catch {
            if automatic { await wait(items, key: key, place: place, kind: .failed, message: nil, quiet: false) }
            return .failed
        }
    }

    /// 前面に戻った。許可されていて、知らせがまだ出ていれば、待っている物を保存する
    func returned() async {
        guard !resuming, let shown = notice, shown.kind == .denied, Self.allows(writer.status()) else { return }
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
        // 途中でアプリが終わっても、次の起動で二重に保存しない
        stash.seal()
        do {
            try await writer.write(items)
        } catch {
            stash.unseal(owner: owner)
            notice = Notice(place: place, kind: .failed, title: Self.title, canRetry: true)
            return
        }
        defaults.removeObject(forKey: Self.toldKey)
        let done = Notice(place: place, kind: .saved, title: Self.savedText(items), keys: Set(kept.map(\.key)))
        // 保存している間に撮った分は残す
        let saved = Set(kept.map(\.order))
        drop { saved.contains($0.order) }
        if !waiting.isEmpty {
            stash.unseal(owner: owner)
            return await saveWaiting(place)
        }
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
                notice = nil
                dropWaiting()
            }
            return nil
        }
        launched = true
        // ログインの確かめより先に待たせた物は、この人の物
        if !waiting.isEmpty { stash.unseal(owner: userId) }
        let left = stash.takeLeft(owner: userId)
        defer { stash.clearLeft() }
        guard !left.isEmpty, Self.allows(writer.status()) else { return nil }
        guard (try? await writer.write(left)) != nil else { return .failed(ComposeGuide.message(for: .failed)) }
        defaults.removeObject(forKey: Self.toldKey)
        return .saved(Self.savedText(left))
    }

    /// その画面が無くなった（`PhotoSaveScreen`）。見くらべる画面は構図のカメラの続き
    fileprivate func left(_ place: Place) {
        close(place)
        if place == .compose { close(.compare) }
    }

    /// 知らせを閉じた、画面を閉じた。待っている物も手放す
    func close(_ place: Place) {
        guard notice?.place == place else { return }
        notice = nil
        dropWaiting()
    }

    // MARK: - 中

    /// 待たせて、知らせを出す。`quiet` は同じ知らせのまま物だけ足す（読み上げを繰り返さない）
    private func wait(_ items: [PhotoSaveItem], key: String, place: Place, kind: Notice.Kind, message: String?, quiet: Bool) async {
        // 前の画面の物は持ち越さない（構図のカメラと、その上の見くらべる画面は続き）
        if let now = notice?.place, now != place, ![now, place].allSatisfy([.compose, .compare].contains) { dropWaiting() }
        nextOrder += 1
        let order = nextOrder, started = generation, stash = stash, owner = owner
        if !quiet { notice = Notice(place: place, kind: kind, title: Self.title, message: message, canRetry: kind == .failed) }
        // 大きい写真と動画なので、書くのは画面の処理の外で
        writing += 1
        let kept = await Task.detached(priority: .userInitiated) { stash.add(items, order: order, owner: owner) }.value
        writing -= 1
        Self.discard(items)
        guard let kept else {
            // 置けない（上限か空き容量）。前の分は残っているので、何枚残せるかを言う
            let count = waiting.reduce(0) { $0 + $1.items.count }
            if started == generation, let shown = notice, shown.place == place {
                notice = Notice(place: place, kind: count == 0 ? .failed : shown.kind, title: Self.title,
                                message: count == 0 ? Self.noRoomText : Self.onlyText(count),
                                canRetry: count > 0 && shown.kind == .failed)
            }
            return
        }
        guard started == generation else { return stash.remove(kept) }
        waiting.append(Waiting(key: key, order: order, items: kept))
        drop { $0.key == key && $0.order != order }
        waiting.sort { $0.order < $1.order }
        // 書いている間に許可して戻っていた
        if notice?.kind == .denied, Self.allows(writer.status()) { await returned() }
    }

    private func drop(where matches: (Waiting) -> Bool) {
        waiting.filter(matches).forEach { stash.remove($0.items) }
        waiting.removeAll(where: matches)
        // 空の入れ物を残さない（書いている最中なら、その分が使う）
        if waiting.isEmpty, writing == 0 { stash.clear() }
    }

    private func dropWaiting() {
        generation += 1
        waiting = []
        stash.clear()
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
    /// 「もう一度」は置けた物が無いと効かないので、出さない（`PhotoSaveNotice`）
    static var noRoomText: String { L("iPhone の空きが足りません", "Not enough free space") }
    static func onlyText(_ count: Int) -> String { L("\(count)件まで残せます", "Room for the first \(count)") }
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

/// その画面が開いている間だけ生きる印。**無くなったら（閉じたら）知らせと待っている物を手放す。**
///
/// `onDisappear` では見ない——カメラや写真の編集を上に重ねただけでも呼ばれ、待っている写真を捨てていた（2026-12-26 確かめ役の指摘）
final class PhotoSaveScreen: ObservableObject {
    private let place: PhotoSaveCenter.Place
    private let center: PhotoSaveCenter

    @MainActor
    init(_ place: PhotoSaveCenter.Place, center: PhotoSaveCenter = .shared) {
        self.place = place
        self.center = center
    }

    deinit {
        let place = place, center = center
        Task { @MainActor in center.left(place) }
    }
}

/// 許可を待つ物を端末に置く所。バックアップには入れない。
///
/// 起動ごとに1つの入れ物を作る。**持ち主のファイル（`owner`）があるものだけが使える**——書きかけと、保存を始めた物
/// （`seal`）は持ち主が無く、次の起動は使わずに消す（二重に保存しない）。1日より古い物も使わずに消す
struct PhotoSaveStash: Sendable {

    static let maxAge: TimeInterval = 24 * 60 * 60
    /// 置ける大きさの上限（写真ならおよそ200枚、ストーリーの動画なら数本）
    static let maxBytes = 600 * 1024 * 1024
    private static let ownerFile = "owner"

    private let root: URL
    private let run: URL
    private let maxBytes: Int

    init(root: URL? = nil, maxBytes: Int = PhotoSaveStash.maxBytes) {
        self.root = root ?? (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory).appendingPathComponent("photo-save", isDirectory: true)
        run = self.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        self.maxBytes = maxBytes
    }

    /// 置いて、置いた先を返す。上限を超える・空きが無いなら nil（この回の分は何も残さない）
    func add(_ items: [PhotoSaveItem], order: Int, owner: String?) -> [PhotoSaveItem]? {
        var made: [PhotoSaveItem] = []
        do {
            try FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
            OfflineTripStore.excludeFromBackup(root)
            guard Self.bytes(in: run) + items.reduce(0, { $0 + Self.bytes($1) }) <= maxBytes else { return nil }
            for (index, item) in items.enumerated() {
                let name = run.appendingPathComponent(String(format: "%06d-%03d", order, index))
                switch item {
                case .photo(let data):
                    let url = name.appendingPathExtension("photo")
                    made.append(.photoFile(url))
                    try data.write(to: url, options: .atomic)
                case .photoFile(let from):
                    let url = name.appendingPathExtension("photo")
                    made.append(.photoFile(url))
                    try FileManager.default.copyItem(at: from, to: url)
                case .video(let from):
                    // 種類が分かるよう、元の拡張子のまま
                    let url = name.appendingPathExtension(from.pathExtension.isEmpty ? "mp4" : from.pathExtension)
                    made.append(.video(url))
                    try FileManager.default.copyItem(at: from, to: url)
                }
            }
            try writeOwner(owner)
            return made
        } catch {
            DevLog.print("[photo-save] 書けませんでした: \((error as NSError).domain) \((error as NSError).code)")
            remove(made)
            return nil
        }
    }

    func remove(_ items: [PhotoSaveItem]) {
        for item in items {
            switch item {
            case .photo: continue
            case .photoFile(let url), .video(let url): try? FileManager.default.removeItem(at: url)
            }
        }
    }

    /// 保存を始める。途中でアプリが終わったら、次の起動は使わずに消す（保存できていたかもしれない）
    func seal() { Self.seal(run) }

    /// 保存できなかった、持ち主が決まった
    func unseal(owner: String?) { try? writeOwner(owner) }

    func clear() { try? FileManager.default.removeItem(at: run) }

    /// 前の起動が残した物を1回だけ取り出す。使い終わったら `clearLeft`。使えない物はここで消す
    func takeLeft(owner: String?, now: Date = Date()) -> [PhotoSaveItem] {
        leftFolders().flatMap { folder -> [PhotoSaveItem] in
            let file = folder.appendingPathComponent(Self.ownerFile)
            guard let data = try? Data(contentsOf: file), String(decoding: data, as: UTF8.self) == owner ?? "",
                  // 動画の写しは元の日付を引き継ぐことがあるので、最後に書いた物の日付で見る
                  let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date,
                  now.timeIntervalSince(written) < Self.maxAge, Self.seal(folder) else {
                try? FileManager.default.removeItem(at: folder)
                return []
            }
            return Self.files(in: folder).map { $0.pathExtension == "photo" ? .photoFile($0) : .video($0) }
        }
    }

    func clearLeft() { leftFolders().forEach { try? FileManager.default.removeItem(at: $0) } }

    // MARK: - 中

    private func writeOwner(_ owner: String?) throws {
        try Data((owner ?? "").utf8).write(to: run.appendingPathComponent(Self.ownerFile), options: .atomic)
    }

    @discardableResult
    private static func seal(_ folder: URL) -> Bool {
        (try? FileManager.default.removeItem(at: folder.appendingPathComponent(ownerFile))) != nil
    }

    private func leftFolders() -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent != run.lastPathComponent }
    }

    private static func files(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent != ownerFile }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func bytes(in folder: URL) -> Int { files(in: folder).reduce(0) { $0 + bytes(at: $1) } }

    private static func bytes(_ item: PhotoSaveItem) -> Int {
        switch item {
        case .photo(let data): return data.count
        case .photoFile(let url), .video(let url): return bytes(at: url)
        }
    }

    private static func bytes(at url: URL) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.intValue ?? 0
    }
}
