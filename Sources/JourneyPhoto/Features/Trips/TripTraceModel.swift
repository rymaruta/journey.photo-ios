import SwiftUI
import UIKit

/// 「たどった場所」の線を指でなぞる段取り（2026-12-22・決まりは `TripRouteTrace`、絵は `TripRouteTraceViews`）。
///
/// 指は日めくりと同じ1本の UIKit のパンで受ける（`TripDayFlipPanHost`）。線の帯の上で横に動かし始めた指だけがこちらへ来る。
/// **一冊の `body` はこれを見張らない**。指が動くたびに替わる玉の位置（`TripTraceBall`）は線の絵だけが、
/// 写真が替わる知らせは窓と読み上げだけが見張る
@MainActor
final class TripTraceModel: ObservableObject {

    /// 窓に出す1枚の絵
    struct Picture {
        let id: String
        let image: UIImage
        /// 切り抜きで残す側（前の1枚を下に敷く間も、その写真の側で切る）
        let alignment: Alignment
    }

    @Published private(set) var trace: TripRouteTrace?
    /// いまの写真（`trace.frames` の番号）
    @Published private(set) var index = 0
    /// 指が線の上に居る間
    @Published private(set) var isDragging = false
    /// この画面で一度なぞった（一言を消す）
    @Published private(set) var isTraced = false
    /// 小さい版の絵と、溶け替えの間だけ下に敷く前の絵
    @Published private(set) var picture: Picture?
    private(set) var previousPicture: Picture?
    /// 大きい版の絵が出た写真の id（小さい版を下げてよい）
    @Published private(set) var detailShown: String?

    let ball = TripTraceBall()
    /// 一言の場所を取るか。**開いたときに決めて、この画面では変えない**（なぞった拍子に下の行を動かさない）
    let showsHint: Bool
    /// 指を受ける帯（`TripTraceBand`）
    weak var band: UIView?

    private let films = TripTraceFilms()
    private let defaults: UserDefaults

    /// 一度なぞったかの覚え（端末に1つ）
    static let tracedKey = "trips.route.traced"

    init(trace: TripRouteTrace?, defaults: UserDefaults = .standard) {
        self.trace = trace
        self.defaults = defaults
        showsHint = !defaults.bool(forKey: Self.tracedKey)
    }

    var frame: TripRouteTrace.Frame? {
        guard let trace, trace.frames.indices.contains(index) else { return nil }
        return trace.frames[index]
    }

    /// 小さい版の絵を出すか。離して大きい版が出たら下げる
    var showsPicture: Bool {
        picture != nil && (isDragging || detailShown != frame?.photo.id)
    }

    // MARK: - 一冊が替わった、画面に出た、離れた

    /// 一冊の写真が替わった（消した写真を落とした）。見ていた写真が残っていればその写真のまま、無ければ同じあたりの写真へ
    func use(_ next: TripRouteTrace?) {
        guard next != trace else { return }
        let shown = frame?.photo.id
        trace = next
        guard let next else { return }
        index = next.frames.firstIndex { $0.photo.id == shown } ?? min(index, next.frames.count - 1)
        ball.place(at: next.track.position(ofPhoto: index))
        films.use(next.frames.map(\.photo.gridImageURL), center: index)
        refreshPicture()
    }

    /// 小さい版を読み始める（窓が画面に出てから。本を開く動きが終わるまで待つのは呼ぶ側）
    func loadPictures() {
        guard let trace else { return }
        films.onArrive = { [weak self] in self?.refreshPicture() }
        films.use(trace.frames.map(\.photo.gridImageURL), center: index)
        films.start()
    }

    func stopLoading() { films.stop() }

    /// 大きい版の絵が片付いた（出た、出せなかった）
    func settleDetail(_ id: String, shown: Bool) {
        if shown { detailShown = id }
    }

    // MARK: - なぞる

    /// 指が線の上を動いた（帯の中の横の位置）
    func follow(x: Double, width: Double) {
        guard let track = trace?.track else { return }
        if !isDragging {
            isDragging = true
            detailShown = nil
            markTraced()
            // 圏外で読めなかった絵も、もう一度なぞったら読み直す
            films.retry()
            loadPictures()
            refreshPicture()
            // 指を置いた所へ玉が来るだけなので、通った丸を数えない
            ball.place(at: track.position(x: x, width: width))
        } else {
            ball.move(to: track.position(x: x, width: width), on: track)
        }
        select(track.photo(at: ball.position))
    }

    /// 指を離した。いまの写真で止まり、玉はその写真の場所へ寄る
    func release(reduceMotion: Bool) {
        guard isDragging else { return }
        isDragging = false
        settleBall(reduceMotion: reduceMotion)
        refreshPicture()
    }

    /// 線の1点を押した（なぞらなくても、押した所の写真へ移れる）
    func jump(x: Double, width: Double, reduceMotion: Bool) {
        guard let track = trace?.track else { return }
        markTraced()
        go(to: track.photo(at: track.position(x: x, width: width)), reduceMotion: reduceMotion)
    }

    /// 読み上げの「増やす、減らす」で1枚ずつ
    func step(_ amount: Int, reduceMotion: Bool) {
        go(to: index + amount, reduceMotion: reduceMotion)
    }

    private func go(to next: Int, reduceMotion: Bool) {
        guard let count = trace?.frames.count, count > 0 else { return }
        select(min(count - 1, max(0, next)))
        settleBall(reduceMotion: reduceMotion)
    }

    private func select(_ next: Int) {
        guard next != index else { return }
        index = next
        detailShown = nil
        films.move(to: next)
        refreshPicture()
    }

    private func settleBall(reduceMotion: Bool) {
        guard let track = trace?.track else { return }
        let rest = track.position(ofPhoto: index)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { ball.place(at: rest) }
    }

    private func markTraced() {
        guard !isTraced else { return }
        isTraced = true
        defaults.set(true, forKey: Self.tracedKey)
    }

    /// いまの写真の小さい版を窓に出す。まだ読めていなければ、**なぞっている間だけ**前の絵を残す（灰色を挟まない）。
    /// 止まったときと、読めないと分かったときは前の絵を下げる（別の写真を、この場所の名前の下に残さない）
    private func refreshPicture() {
        guard let photo = frame?.photo else { return }
        guard picture?.id != photo.id else { return }
        let grid = photo.gridImageURL
        if let image = films.image(for: grid)
            ?? photo.detailImageURL.flatMap({ DownsampledRemoteImage.memory.entry(for: $0)?.image }) {
            previousPicture = picture
            picture = Picture(id: photo.id, image: image, alignment: photo.gridAlignment)
        } else if !isDragging || films.hasFailed(grid) {
            previousPicture = nil
            picture = nil
        }
    }
}

/// 線の上の玉の位置と、通った丸の数（軽い手ごたえの合図）。見張るのは線の絵だけ
@MainActor
final class TripTraceBall: ObservableObject {
    @Published private(set) var position: Double = 0
    @Published private(set) var passes = 0

    /// 数えずに置く
    func place(at next: Double) {
        if next != position { position = next }
    }

    func move(to next: Double, on track: TripRouteTrace.Track) {
        if track.passesDot(from: position, to: next) { passes &+= 1 }
        place(at: next)
    }
}

/// なぞる窓の小さい版の絵を、先に読んで持っておく（なぞっている間に取りに行かない）。
///
/// 近い写真から、展開した絵を前後 `radius` 枚だけ持つ（写真の多い旅でメモリを増やし続けない）。それより遠い写真は
/// 中身だけ取って端末の控え（`URLCache`）に置く。取り方と縮め方は一覧と同じ（`GridImageInFlight`、`unkeptImage`）で、
/// 一覧の絵の控えは使うだけで、入れない（一覧の絵を押し出さない）。画面を閉じれば一緒に消える
@MainActor
final class TripTraceFilms {

    /// 縮めて読む長い辺（一覧の小さい版は 512）
    static let pixels = 512
    static let radius = 16
    /// 同時に取りに行く数
    static let lanes = 3

    /// 絵が届いた、読めないと分かった
    var onArrive: (() -> Void)?

    private var urls: [URL?] = []
    private var center = 0
    private var images: [URL: UIImage] = [:]
    /// 中身を端末の控えに置いた（展開していないものも）
    private var fetched: Set<URL> = []
    private var failed: Set<URL> = []
    private var loading: Set<URL> = []
    private var workers: [Task<Void, Never>] = []
    private var running = 0
    private var isActive = false

    func image(for url: URL?) -> UIImage? {
        guard let url else { return nil }
        return images[url] ?? DownsampledRemoteImage.memory.entry(for: url, atLeast: Self.pixels)?.image
    }

    func hasFailed(_ url: URL?) -> Bool {
        guard let url else { return true }
        return failed.contains(url)
    }

    func use(_ urls: [URL?], center: Int) {
        self.urls = urls
        move(to: center)
    }

    func move(to index: Int) {
        center = index
        if images.count > Self.radius * 2 + 1 {
            let near = Set(TripRouteTrace.loadOrder(around: index, count: urls.count, radius: Self.radius).compactMap { urls[$0] })
            images = images.filter { near.contains($0.key) }
        }
        fillLanes()
    }

    func start() {
        isActive = true
        fillLanes()
    }

    func stop() {
        isActive = false
        workers.forEach { $0.cancel() }
        workers = []
    }

    func retry() { failed = [] }

    private enum Job {
        /// 展開して持つ
        case picture(URL)
        /// 中身だけ端末の控えへ
        case fetch(URL)
    }

    private func nextJob() -> Job? {
        guard isActive else { return nil }
        var far: URL?
        for index in TripRouteTrace.loadOrder(around: center, count: urls.count, radius: urls.count) {
            guard let url = urls[index], !loading.contains(url), !failed.contains(url) else { continue }
            if abs(index - center) <= Self.radius {
                if image(for: url) == nil { return .picture(url) }
            } else if far == nil, !fetched.contains(url) {
                far = url
            }
        }
        return far.map(Job.fetch)
    }

    private func fillLanes() {
        guard isActive else { return }
        while running < Self.lanes, let job = nextJob() {
            running += 1
            begin(job)
            workers.append(Task { [weak self] in await self?.work(job) })
        }
        if running == 0 { workers = [] }
    }

    private func begin(_ job: Job) {
        switch job {
        case .picture(let url), .fetch(let url): loading.insert(url)
        }
    }

    private func work(_ first: Job) async {
        var job: Job? = first
        while let current = job {
            switch current {
            case .picture(let url):
                let image = await DownsampledRemoteImage.unkeptImage(url, pixels: Self.pixels)
                loading.remove(url)
                if let image {
                    images[url] = image
                    fetched.insert(url)
                } else {
                    failed.insert(url)
                }
                onArrive?()
            case .fetch(let url):
                // 読めなくても、近くへ来たときに `.picture` で取り直す
                _ = try? await GridImageInFlight.shared.data(for: url)
                loading.remove(url)
                fetched.insert(url)
            }
            job = Task.isCancelled ? nil : nextJob()
            if let job { begin(job) }
        }
        running -= 1
        // 離れて戻った間に終わった分の代わりを走らせる
        fillLanes()
    }
}
