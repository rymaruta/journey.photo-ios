import SwiftUI

/// グループの「写真」の「同じ日に撮ったあなたの写真」の札（`GroupPhotoShare`）を、いつ出してよいかと、
/// 「選んで足す」から投稿の画面までを受け持つ。会話の画面が持つ（`GroupAlbumModel.share`）ので、
/// 「会話」と「写真」を替えても、出している札と、読み込んでいる写真を失わない。
///
/// **見ている格子を動かさない**のがここの役目:
/// - 格子を初めて出す前に答えが出れば、札と格子を一緒に出す。待つのは `grace` まで（待つのは、写真を許可していて
///   仲間の写真に撮影日があるときだけ。自分の写真はグループの写真と同時に読み始めているので、ふつうは待たない）
/// - 間に合わなかった答えは控えておき、次に「写真」を開いたときか、引っぱって読み直したときに出す
/// - もう出している札は、答えが変わったときだけその場で替える
@MainActor
final class GroupPhotoShareModel: ObservableObject {

    /// 選んだ写真の支度（`failed` は1枚も読めなかった）
    enum Step: Equatable { case ready, loading, failed }

    /// 開く投稿の画面。写真が空なら、ふつうの「写真を足す」
    struct Upload: Identifiable {
        let id = UUID()
        var photos: [ImagePreparer.Prepared] = []
        /// 開いたときに言うこと（読めなかった枚数）
        var notice: String?
    }

    typealias OwnPhotos = @Sendable () async -> [Photo]?
    typealias Prepare = @Sendable ([String], LibraryTrip) async -> (photos: [ImagePreparer.Prepared], failed: Int)

    /// 出している札
    @Published private(set) var offer: GroupPhotoShare.Offer?
    /// 格子を出してよい（札を出すかどうかが決まった・待つ上限が過ぎた）
    @Published private(set) var isSettled = false
    @Published private(set) var step: Step = .ready
    @Published var upload: Upload?

    /// 間に合わなかった札（次に開いたときに出す）
    private var waiting: GroupPhotoShare.Offer?
    /// 引っぱって読み直している。次の答えは、格子を見ている途中でも出してよい
    private var insertsNext = false
    /// 答えを出し終えた読み込みの番号（`GroupAlbumModel.loads`）。同じ中身で決め直さない
    private var landed = 0
    private var ownPhotos: Task<[Photo]?, Never>?
    /// ここから投稿した写真（自分の写真の一覧の読み直しが追いつく前でも、載せた写真として外す）
    private var justPosted: [Photo] = []
    private var chosen: (ids: [String], trip: LibraryTrip)?
    private var preparing: Task<Void, Never>?

    private let store: GroupPhotoShareStore
    private let grace: Duration
    private let library: @MainActor () -> GroupPhotoShare.Library?
    private let prepare: Prepare
    /// 投稿の途中にある端末の写真。試験でだけ差し替える
    var held: @MainActor (_ me: String?) -> Set<String> = { TripDraftShelf.shared.allHeldShotIds(for: $0) }

    init(store: GroupPhotoShareStore = GroupPhotoShareStore(), grace: Duration = .seconds(1),
         library: @escaping @MainActor () -> GroupPhotoShare.Library? = GroupPhotoShareModel.readLibrary,
         prepare: @escaping Prepare = { await DevelopPhotos.prepare(ids: $0, trip: $1) }) {
        self.store = store
        self.grace = grace
        self.library = library
        self.prepare = prepare
    }

    deinit {
        ownPhotos?.cancel()
        preparing?.cancel()
    }

    /// この iPhone の写真の要約。**もう許可されていて、読み終えているときだけ**（ここで許可を尋ねない）。
    /// 一部の写真だけの許可なら、許した写真から探す。画面写真の試験では見本の旅
    static func readLibrary() -> GroupPhotoShare.Library? {
        if let sample = DevelopPreview.trips().first { return GroupPhotoShare.Library(shots: sample.shots) }
        let shelf = DeviceTripShelfStore.shared
        guard PhotoLibrary.canRead(shelf.status), shelf.hasCompleted else { return nil }
        return GroupPhotoShare.Library(shots: shelf.shots, trips: shelf.trips, zones: shelf.zones, home: shelf.home)
    }

    /// 一部の写真だけを許可している（札に一言を添える）
    static var isLimited: Bool { DeviceTripShelfStore.shared.status == .limited || PreviewSession.developLimited }

    // MARK: - 札を決める

    /// 「写真」を開いた。前に間に合わなかった札を、格子と一緒に出す
    func opened() {
        if let waiting {
            offer = waiting
            self.waiting = nil
        }
        if step == .failed { reset() }
    }

    /// 自分の写真を、グループの写真と同時に読み始める（札を決めるまでの待ちを短くする）
    func readOwnPhotos(_ read: @escaping OwnPhotos) {
        guard ownPhotos == nil, library() != nil else { return }
        ownPhotos = Task { await read() }
    }

    /// 引っぱって読み直す
    func pulled() { insertsNext = true }

    /// 画面を離れた
    func left() {
        ownPhotos?.cancel()
        ownPhotos = nil
        insertsNext = false
    }

    /// グループの写真を読み終えるたびに、札を決め直す。
    /// - `load`: 何回目の読み込みか（同じ回は1度だけ）
    func refresh(load: Int, groupId: String, photos: [Photo], me: String?, now: Date = Date(),
                 read: @escaping OwnPhotos) async {
        guard load != landed else { return }
        guard GroupPhotoShare.days(photos, me: me, now: now) != nil, var library = library() else {
            return land(nil, load: load)
        }
        library.held = held(me)
        let timer = isSettled ? nil : Task { [grace] in
            guard (try? await Task.sleep(for: grace)) != nil else { return }
            isSettled = true
        }
        defer { timer?.cancel() }

        let reading = ownPhotos ?? Task { await read() }
        ownPhotos = reading
        let own = await reading.value
        guard !Task.isCancelled else { return }
        ownPhotos = nil
        guard let own else {
            // 載せた写真が分からないと「まだ載せていない」と言えない。出している札はそのまま
            return land(offer, load: load)
        }
        let posted = own + justPosted + PhotoOwnership.mine(photos, me: me)
        let closed = store.closed(groupId: groupId, userId: me)
        let found = await OffMain.run { [library] in
            GroupPhotoShare.offer(groupId: groupId, photos: photos, me: me, library: library, posted: posted,
                                  closed: closed, now: now)
        }
        guard !Task.isCancelled else { return }
        land(found, load: load)
    }

    private func land(_ next: GroupPhotoShare.Offer?, load: Int) {
        landed = load
        defer { insertsNext = false }
        // 選んだ写真を読んでいる間、読めなかった間は、押した札を替えない
        guard step == .ready else { return }
        if !isSettled || insertsNext || offer != nil || next == nil {
            if offer != next { offer = next }
            waiting = nil
            if !isSettled { isSettled = true }
        } else {
            waiting = next
        }
    }

    /// ×。このまとまりは、もう出さない
    func close(groupId: String, me: String?) {
        guard let offer else { return }
        store.close(offer.days, groupId: groupId, userId: me)
        self.offer = nil
        waiting = nil
        reset()
    }

    // MARK: - 足す

    /// ふつうの「写真を足す」
    func add() { upload = Upload() }

    /// 見直しで選んだ写真を読み、投稿の画面に並べて開く。1枚も読めなければ、選んだ写真を覚えたまま札に「もう一度試す」を出す
    func open(_ ids: [String], of trip: LibraryTrip) {
        chosen = (ids, trip)
        step = .loading
        preparing?.cancel()
        preparing = Task { [weak self, prepare] in
            let loaded = await prepare(ids, trip)
            guard !Task.isCancelled, let self else { return }
            guard !loaded.photos.isEmpty else {
                self.step = .failed
                return
            }
            self.reset()
            self.upload = Upload(photos: loaded.photos, notice: DevelopPhotos.missingNotice(loaded.failed))
        }
    }

    func retry() {
        if let chosen { open(chosen.ids, of: chosen.trip) }
    }

    /// 投稿の画面が全部を送り終えた
    func posted(_ saved: [Photo]) { justPosted += saved }

    private func reset() {
        preparing?.cancel()
        preparing = nil
        chosen = nil
        step = .ready
    }
}
