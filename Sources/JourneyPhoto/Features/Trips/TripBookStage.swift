import SwiftUI
import UIKit

/// 写真集の棚の絵の控え（札 #714・2026-12-08 写真集の背・2026-12-09 確かめ役の指摘でメモリと取り消しを直した）。
///
/// - **背には細い絵だけを持つ。** 背が画面に出たら、表紙を読み、主スレッドの外で背の形に切って縮めた細い絵（`spineArtSize`・約 0.4MB）と
///   測った値を作る（`SpineToneMeter`）。控えは上限つき（`TripBookshelf.ShelfMemos`）。背は絵を `@State` に持たない
/// - 背の絵を作る仕事は、同時に `spineLoadTurns` 本まで、新しく出た背から。1本 `spineLoadDeadline` 秒まで。
///   待っている背が画面から消えたら取り消す。端末の写真は iCloud から落とさない（端末に在る分だけ）
/// - **大きな表紙（`TripBookMotion.coverPixels`）は、押さえたとき・ずらしたとき・押したときに読むだけ**（`prepareOpen`・同じ本は束ねる）。
///   格子の控え（`DownsampledRemoteImage.memory`）には入れない（ホームの格子の絵を追い出さない）
/// - **ログアウトで全部を空にする**（`removeAll`・`DownsampledRemoteImage.removeAllMemory` から）。空にする前に始めた仕事は書き込まない
@MainActor
enum BookCoverCache {
    /// 開くときの表紙の長い辺の画素（`TripBookMotion.coverPixels`）
    static var pixels: Int { TripBookMotion.coverPixels }

    typealias SpineArt = TripBookshelf.ShelfMemos<UIImage>.SpineArt

    static let memos = TripBookshelf.ShelfMemos<UIImage>()
    private static let gate = SpineLoadGate(limit: TripBookshelf.spineLoadTurns)
    /// 作っている最中の背の絵と、それを待っている背の数（待つ背がいなくなったら取り消す）
    private static var making: [String: (job: Task<SpineArt?, Never>, waiters: Int)] = [:]
    /// 読んでいる最中の開く表紙（同じ本を2回読まない）
    private static var opening: [String: Task<Void, Never>] = [:]

    /// 全部を空にする（ログアウト・設定の「控えを空にする」）。作りかけの仕事は取り消し、終わっても書き込ませない
    static func removeAll() {
        memos.removeAll()
        for entry in making.values { entry.job.cancel() }
        making = [:]
        for job in opening.values { job.cancel() }
        opening = [:]
    }

    // MARK: 背

    /// 控えに在る背の細い絵（作らない・取りに行かない）
    static func spineArt(for book: TripBookshelf.Book) -> SpineArt? {
        key(book).flatMap { memos.spineArts.value(for: $0) }
    }

    /// 背が画面に出たとき: 表紙を読み、背の細い絵を作る（測った値が控えに在れば測り直さない）。
    /// 呼んだ背が画面から消えて（取り消されて）、ほかに待つ背もいなければ、作る仕事も取り消す
    static func loadSpineArt(_ book: TripBookshelf.Book) async -> SpineArt? {
        guard let key = key(book) else { return nil }
        if let kept = memos.spineArts.value(for: key) { return kept }
        let job: Task<SpineArt?, Never>
        if let running = making[key] {
            job = running.job
            making[key] = (job, running.waiters + 1)
        } else {
            job = makeSpineArt(book, key: key)
            making[key] = (job, 1)
        }
        return await withTaskCancellationHandler {
            let art = await job.value
            leave(key, job: job)
            return art
        } onCancel: {
            Task { @MainActor in leave(key, job: job) }
        }
    }

    /// 待つ背が1つ減った。いなくなったら仕事を取り消す
    private static func leave(_ key: String, job: Task<SpineArt?, Never>) {
        guard let entry = making[key], entry.job == job else { return }
        if entry.waiters <= 1 {
            making[key] = nil
            job.cancel()
        } else {
            making[key] = (job, entry.waiters - 1)
        }
    }

    /// 背の絵を作る仕事（順番待ち・時間の上限つき）。空にした後に終わっても書き込まない
    private static func makeSpineArt(_ book: TripBookshelf.Book, key: String) -> Task<SpineArt?, Never> {
        let started = memos.generation
        let focus = postedFocusX(book)
        return Task {
            let made: SpineArt?? = await gate.run {
                await SpineDeadline.first(within: TripBookMotion.spineLoadDeadline) {
                    guard let source = await sourceImage(book), let cg = source.cgImage, !Task.isCancelled else { return nil }
                    let input = SpineToneMeter.Input(image: cg, focusX: focus, known: memos.tones.value(for: key))
                    guard let output = await OffMain.run({ SpineToneMeter.make(input) }) else { return nil }
                    return SpineArt(image: UIImage(cgImage: output.strip), tone: output.tone)
                }
            }
            guard let art = made ?? nil, !Task.isCancelled, memos.isCurrent(started) else { return nil }
            memos.tones.store(art.tone, for: key)
            memos.spineArts.store(art, for: key)
            return art
        }
    }

    /// 背の絵を作る元の写真（細い絵を作ったら捨てる。控えには入れない）。端末の写真は iCloud から落とさない
    private static func sourceImage(_ book: TripBookshelf.Book) async -> UIImage? {
        let height = CGFloat(TripBookshelf.spineArtSize.height)
        switch book.source {
        case .posted, .plan:
            // 縦の画素が背の絵の高さに届く大きさ（横長 3:2 で長い辺 990）
            return await decoded(book.postedCover?.gridImageURL, pixels: Int(height * 1.5))
        case .device(let trip):
            guard let id = trip.cover?.id else { return nil }
            return await LibraryThumbnails.shared.image(for: id, pixels: height, allowsNetwork: false)
        }
    }

    // MARK: 開く・長押し

    /// 開くときの表紙（控えに在るものだけ）。長押しの表紙も開く表紙もここから取る
    static func image(for book: TripBookshelf.Book) -> UIImage? {
        key(book).flatMap { memos.covers.value(for: $0) }
    }

    /// 投稿した旅の表紙（一冊の頁が広がっている間に描く・`TripBookCoverPhoto`）
    static func image(posted trip: TripBook.Trip) -> UIImage? {
        trip.cover?.gridImageURL.flatMap { memos.covers.value(for: $0.absoluteString) }
    }

    /// 表紙と見開きの寄せ先（測った値が無ければ真ん中）
    static func focusX(for book: TripBookshelf.Book) -> Double {
        TripBookshelf.focusX(tone: key(book).flatMap { memos.tones.value(for: $0) })
    }

    /// 開き始めの表紙: 大きな表紙が在ればそれ、無ければ背の細い絵（主役を真ん中に切ってあるので寄せ先は真ん中）。どちらも無ければ無地
    static func openingFace(for book: TripBookshelf.Book) -> (image: UIImage?, focusX: Double) {
        if let cover = image(for: book) { return (cover, focusX(for: book)) }
        return (spineArt(for: book)?.image, 0.5)
    }

    /// 見開きの右の頁の小さな写真（表紙のほかの2枚。控えに在るものだけ）
    static func pageThumbs(for book: TripBookshelf.Book) -> [UIImage?] {
        thumbKeys(book).map { memos.thumbs.value(for: $0.key) }
    }

    /// 押さえたとき・ずらしたとき・押したとき: 開くときの表紙と見開きの小さな写真を読む（控えに在れば読まない・同じ本は束ねる）。
    /// 読めなくても終わる（待つ側は失敗でも抜ける）
    static func prepareOpen(_ book: TripBookshelf.Book) async {
        let id = book.id
        if let running = opening[id] { return await running.value }
        let started = memos.generation
        let job = Task {
            if let key = key(book), memos.covers.value(for: key) == nil {
                let image: UIImage?
                switch book.source {
                case .posted, .plan:
                    image = await decoded(book.postedCover?.gridImageURL, pixels: pixels)
                case .device(let trip):
                    // 縦横どちらの写真でも短い辺が `pixels` の 2/3 になる（`LibraryThumbnails` は覆う大きさで返す）。開く表紙は iCloud からも落とす
                    if let coverId = trip.cover?.id {
                        image = await LibraryThumbnails.shared.image(for: coverId, pixels: CGFloat(pixels) * 2 / 3)
                    } else {
                        image = nil
                    }
                }
                if let image, memos.isCurrent(started) { memos.covers.store(image, for: key) }
            }
            for thumb in thumbKeys(book) where memos.thumbs.value(for: thumb.key) == nil {
                if let image = await thumb.load(), memos.isCurrent(started) { memos.thumbs.store(image, for: thumb.key) }
            }
        }
        opening[id] = job
        await job.value
        if opening[id] == job { opening[id] = nil }
    }

    // MARK: 鍵と読む口

    /// 控えの鍵（投稿した旅は表紙の URL、端末の旅は写真の id）。表紙が無ければ nil
    private static func key(_ book: TripBookshelf.Book) -> String? {
        switch book.source {
        case .posted, .plan: return book.postedCover?.gridImageURL?.absoluteString
        case .device(let trip): return trip.cover.map { "device-\($0.id)" }
        }
    }

    /// 投稿した写真の主役の横の位置（持ち主が選んだ寄せ先・今の `gridAlignment` と同じ）。端末の写真は nil（Vision の注目点で探す）
    private static func postedFocusX(_ book: TripBookshelf.Book) -> Double? {
        guard let cover = book.postedCover else { return nil }
        return TripBookshelf.focusX(cover.gridCrop)
    }

    /// 見開きの小さな写真の鍵と読む口（表紙のほかの2枚）
    private static func thumbKeys(_ book: TripBookshelf.Book) -> [(key: String, load: () async -> UIImage?)] {
        let side = TripBookMotion.thumbPixels
        switch book.source {
        case .posted(let trip):
            return trip.photos.filter { $0.id != trip.cover?.id }.prefix(2).compactMap { photo in
                guard let url = photo.pinImageURL else { return nil }
                return (url.absoluteString, { await decoded(url, pixels: side) })
            }
        case .device(let trip):
            return trip.shots.map(\.id).filter { $0 != trip.cover?.id }.prefix(2).map { id in
                ("device-\(id)", { await LibraryThumbnails.shared.image(for: id, pixels: CGFloat(side)) })
            }
        case .plan(let plan):
            // 見開きの枠（横 140pt）に合わせて、格子の大きさの写真を縮めて使う
            return plan.frames.compactMap { frame in
                guard let url = frame.photo?.gridImageURL else { return nil }
                return ("plan-\(url.absoluteString)", { await decoded(url, pixels: TripBookMotion.planThumbPixels) })
            }
        }
    }

    /// 縮めて展開した写真。**格子の控え（`DownsampledRemoteImage.memory`）には入れない**（通信と展開の共有だけ使う）
    private static func decoded(_ url: URL?, pixels: Int) async -> UIImage? {
        guard let url else { return nil }
        return await DownsampledRemoteImage.unkeptImage(url, pixels: pixels)
    }
}

/// 時間の上限つきで待つ（背の絵を作る仕事・`TripBookMotion.spineLoadDeadline`）。上限を過ぎたら仕事を取り消して nil を返す。
/// 返すのは早い方の1回だけ（読み込みが返らないままでも、順番待ちの席を空ける）
@MainActor
enum SpineDeadline {
    private final class Once {
        var done = false
    }

    static func first<T: Sendable>(within seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        let job = Task { await work() }
        let once = Once()
        return await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            Task { @MainActor in
                let value = await job.value
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: value)
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !once.done else { return }
                once.done = true
                job.cancel()
                continuation.resume(returning: nil)
            }
        }
    }
}

/// 表紙を読んで背の絵を作る仕事の順番待ち（同時に `limit` 本まで・新しい背から・決まりは `TripBookshelf.Turns`）。
/// 待っている間に背が画面から消えた（仕事が取り消された）ら、順番が来ても作らない
@MainActor
final class SpineLoadGate {
    private let turns: TripBookshelf.Turns
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var next = 0

    init(limit: Int) {
        turns = TripBookshelf.Turns(limit: limit)
    }

    /// 順番が来たら `work` を走らせる。取り消されていれば走らせず nil
    func run<T>(_ work: () async -> T) async -> T? {
        let id = next
        next += 1
        if !turns.ask(id) {
            await withCheckedContinuation { waiting[id] = $0 }
        }
        defer {
            if let following = turns.done() { waiting.removeValue(forKey: following)?.resume() }
        }
        guard !Task.isCancelled else { return nil }
        return await work()
    }
}

/// 棚の上で開いている一冊（背の所 → 表紙が手前に大きく → 最初の見開き）
struct BookStageState: Equatable {
    enum Phase: Equatable { case shelved, cover, spread }

    let book: TripBookshelf.Book
    /// 表紙と寄せ先、見開きの小さな写真。開き始めは控えに在るもの（表紙が無ければ背の細い絵、それも無ければ撮った月の色の無地）で、
    /// 大きな表紙が届いたら替える（`BookStageModel.open`）
    var image: UIImage?
    var focusX: Double
    var thumbs: [UIImage?]
    /// 背表紙の枠と、見開きの真ん中（棚の座標）。見えている所（暗くする所・棚の座標）
    let from: CGRect
    let center: CGPoint
    let visible: CGRect
    var phase: Phase = .shelved

    static func == (a: BookStageState, b: BookStageState) -> Bool {
        a.book.id == b.book.id && a.phase == b.phase && a.from == b.from && a.center == b.center && a.visible == b.visible
    }
}

/// 開いている一冊の背を隠す印（2026-11-24 判断・owner「本を開く・閉じる動きが重い」）。
///
/// **背表紙が見張るのはこれだけ。** 開く・閉じるの1段ずつでは棚の背表紙を作り直さない。
/// これは一冊を出すときと棚に戻し終えたときの2回だけ変わる
@MainActor
final class BookSpineHider: ObservableObject {
    @Published private(set) var hiddenId: String?

    func hide(_ id: String?) {
        if hiddenId != id { hiddenId = id }
    }
}

/// 本を開く・閉じる段取り（2026-12-08 owner 承認・`TripBookMotion`）。
///
/// **棚は見張らない**（棚の `@State` に置くと、動くたびに棚ぜんぶの `body` を作り直す）。見張るのは本の層（`BookStageLayer`）と
/// 背表紙の枠（`BookSpineSlot`・出している一冊の背を隠す）だけ
@MainActor
final class BookStageModel: ObservableObject {

    @Published private(set) var stage: BookStageState?
    /// 背表紙が見張る印（`BookSpineHider`）。`stage` の動きでは背表紙を作り直さない
    let hider = BookSpineHider()

    /// 背表紙の枠（棚の座標）。動くたびに知らせない（測るだけ）
    var spineFrames: [String: CGRect] = [:]
    /// 棚の、縦の送りの見えている所の中の位置と、見えている高さ（見開きを置く所）
    var shelfInScroll: CGRect = .zero
    var visibleHeight: CGFloat = 0
    var shelfWidth: CGFloat = 390

    private var task: Task<Void, Never>?
    /// 仕事の番号（取り消された古い仕事が、新しい仕事の `task` を消さない・2026-12-09 Mac run 2228）
    private var taskNumber = 0

    /// いまの仕事を始める（前の仕事は取り消す）。仕事が終わったら、まだ自分がいまの仕事のときだけ `task` を空ける
    private func run(_ work: @escaping @MainActor (BookStageModel, _ isCurrent: @escaping @MainActor () -> Bool) async -> Void) {
        task?.cancel()
        taskNumber += 1
        let number = taskNumber
        task = Task { [weak self] in
            guard let self else { return }
            let isCurrent: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return self.taskNumber == number && !Task.isCancelled
            }
            await work(self, isCurrent)
            if self.taskNumber == number { self.task = nil }
        }
    }

    /// 段階を事実取りに書く（UI テストだけ）
    private func notePhase(_ name: String) {
        SpineSlideProbe.note { $0.stage = name }
    }

    /// 動いている間（開く・閉じる）。この間は背表紙を押しても何もしない
    var isBusy: Bool { task != nil }

    /// 見えている所（棚の座標）
    private func visibleRect() -> CGRect {
        let height = visibleHeight > 0 ? visibleHeight : 760
        return CGRect(x: 0, y: -shelfInScroll.minY, width: shelfWidth, height: height)
    }

    /// 見開きの真ん中（棚の座標）。見えている所の中央より少し上（`TripBookMotion.stageCenterRatio`）
    /// - Parameter isPlan: 白い本の見開き（上に見出し、下にボタンが付く・`TripPlanShelf.stageCenter`）
    func stageCenter(isPlan: Bool = false) -> CGPoint {
        let visible = visibleHeight > 0 ? Double(visibleHeight) : 760
        if isPlan {
            return CGPoint(x: shelfWidth / 2, y: CGFloat(TripPlanShelf.stageCenter(visibleHeight: visible)) - shelfInScroll.minY)
        }
        let y = TripBookMotion.stageCenterY(visibleHeight: visible, shelfTopInScroll: Double(shelfInScroll.minY))
        return CGPoint(x: shelfWidth / 2, y: CGFloat(y))
    }

    /// 背表紙を離した。**すぐ**表紙が手前に大きくなり、最初の見開きに替わってから `push` で一冊の頁へ移る。
    /// 表紙は控えに在るもので描き始め、大きな表紙と小さな写真が届いたら重ねて替える（読めなくてもそのまま開く）。
    /// `holds` が真なら見開きで止める（旅行プランの白い本と、UI テストの見本 `PreviewSession.holdsShelfSpread`）
    /// `animated` が偽なら動かさずに見開きを出す（白い本を、動きを減らす設定で開いたとき）
    func open(_ book: TripBookshelf.Book, holds: Bool = false, animated: Bool = true, push: @escaping () -> Void) {
        guard task == nil, stage == nil else { return }
        let from = spineFrames[book.id] ?? CGRect(x: shelfWidth / 2 - 22, y: 0, width: 44, height: 200)
        let face = BookCoverCache.openingFace(for: book)
        stage = BookStageState(book: book, image: face.image, focusX: face.focusX, thumbs: BookCoverCache.pageThumbs(for: book),
                               from: from, center: stageCenter(isPlan: book.isPlan), visible: visibleRect())
        hider.hide(book.id)
        // 大きな表紙と小さな写真が届いたら替える（動きは止めない）
        Task { [weak self] in
            await BookCoverCache.prepareOpen(book)
            guard let self, self.stage?.book.id == book.id, let cover = BookCoverCache.image(for: book) else { return }
            withAnimation(.easeOut(duration: 0.15)) {
                self.stage?.image = cover
                self.stage?.focusX = BookCoverCache.focusX(for: book)
                self.stage?.thumbs = BookCoverCache.pageThumbs(for: book)
            }
        }
        notePhase("shelved")
        guard animated else {
            stage?.phase = .spread
            notePhase("spread")
            return
        }
        run { model, isCurrent in
            // 背の所で1度描いてから動かす。取り消された（閉じた・棚を離れた）ら、どの段階でも先へ進まない
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard isCurrent() else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: TripBookMotion.coverGrowDuration)) {
                model.stage?.phase = .cover
            }
            model.notePhase("cover")
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.spreadAt))
            guard isCurrent() else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: TripBookMotion.spreadDuration)) {
                model.stage?.phase = .spread
            }
            model.notePhase("spread")
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.openTotal - TripBookMotion.spreadAt))
            guard isCurrent(), !holds else { return }
            push()
            model.notePhase("pushed")
            // 頁が広がり切るまでは押しを受けない（`TripBookOpening` も頁の側で止める）
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.settleDuration))
        }
    }

    /// 一冊の頁が閉じた（「戻る」・下へ引いた）。見開きが表紙に替わり、表紙が背の所へ小さくなる。帰り着いたら `arrived`
    func close(arrived: @escaping () -> Void) {
        guard stage != nil else {
            task?.cancel()
            task = nil
            taskNumber += 1
            hider.hide(nil)
            notePhase("idle")
            arrived()
            return
        }
        notePhase("closing")
        run { model, isCurrent in
            withAnimation(.easeOut(duration: TripBookMotion.spreadBackDuration)) {
                model.stage?.phase = .cover
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.spreadBackDuration))
            guard isCurrent() else { return }
            withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: TripBookMotion.coverShrinkDuration)) {
                model.stage?.phase = .shelved
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.coverShrinkDuration))
            guard isCurrent() else { return }
            model.stage = nil
            model.hider.hide(nil)
            model.notePhase("idle")
            arrived()
        }
    }

    /// 棚を離れた（タブを替えた等）。本を出したままにしない
    func reset() {
        task?.cancel()
        task = nil
        taskNumber += 1
        stage = nil
        hider.hide(nil)
        notePhase("idle")
    }

    private static func ns(_ seconds: Double) -> UInt64 { UInt64(max(0, seconds) * 1_000_000_000) }
}

/// 棚の上の本の層。開いている一冊だけを描く。動いている間は棚への押しを止める（下の背表紙に届かない）。
/// **動かすのは位置・大きさ・透明度だけ**（表紙と見開きは1枚の絵 `drawingGroup` のまま）
struct BookStageLayer: View {
    @ObservedObject var model: BookStageModel
    let namespace: Namespace.ID
    /// 見開きで止めているときに、暗い所を押して棚へ戻す（UI テストの見本だけ）
    var onDismiss: () -> Void = {}
    /// 白い本の見開きの「旅行プランを開く」
    var onOpenPlan: (TripPlanShelf.Plan) -> Void = { _ in }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let stage = model.stage {
                let phase = stage.phase
                // 見えている所を暗くする（透明度だけ）。動いている間は棚を押せない
                Color.black
                    .opacity(phase == .shelved ? 0 : (stage.book.isPlan ? TripPlanShelf.dim : TripBookMotion.dim))
                    .frame(width: stage.visible.width, height: stage.visible.height)
                    .offset(x: stage.visible.minX, y: stage.visible.minY)
                    .contentShape(Rectangle())
                    .onTapGesture { if !model.isBusy { onDismiss() } }
                    .accessibilityHidden(true)
                if let plan = stage.book.plan {
                    PlanStage(plan: plan, stage: stage, close: { if !model.isBusy { onDismiss() } }, open: { onOpenPlan(plan) })
                } else {
                    let size = CGSize(width: TripBookMotion.spreadWidth, height: TripBookMotion.coverHeight)
                    BookSpread(book: stage.book, image: stage.image, focusX: stage.focusX, thumbs: stage.thumbs)
                        // 一冊の頁はここから広がり、閉じるとここへ縮む（iOS 18・`TripBookOpening`）
                        .bookZoomSource(id: stage.book.id, in: namespace)
                        .scaleEffect(phase == .spread ? 1 : TripBookMotion.spreadFromScale)
                        .opacity(phase == .spread ? 1 : 0)
                        .offset(x: stage.center.x - size.width / 2, y: stage.center.y - size.height / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                BookCoverFace(book: stage.book, image: stage.image, focusX: stage.focusX)
                    .modifier(BookCoverPose(stage: stage))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// 表紙の動き: 背の所（背の高さに縮めた大きさ）→ 見開きの真ん中で手前に大きく → 見開きに替わると消える。
/// 位置・大きさ・透明度だけ
struct BookCoverPose: ViewModifier {
    let stage: BookStageState

    func body(content: Content) -> some View {
        let size = BookCoverFace.size
        let shelved = stage.phase == .shelved
        let center = shelved ? CGPoint(x: stage.from.midX, y: stage.from.midY) : stage.center
        let scale = shelved ? TripBookMotion.shelvedScale(spineHeight: Double(stage.from.height)) : 1
        content
            .scaleEffect(scale)
            .opacity(stage.phase == .spread ? 0 : 1)
            .offset(x: center.x - size.width / 2, y: center.y - size.height / 2)
    }
}

/// 本の表紙（150×200pt）。開くときに手前に大きくなる表紙と、長押しで見る形。
/// **絵は読み終えたものを受け取って描くだけ**（`BookCoverCache`）。無ければ撮った月の色の無地（読み込みの輪は出さない）
struct BookCoverFace: View {
    nonisolated static let size = CGSize(width: TripBookMotion.coverWidth, height: TripBookMotion.coverHeight)

    let book: TripBookshelf.Book
    let image: UIImage?
    /// 寄せ先（測った値が無ければ真ん中・`BookCoverCache.focusX(for:)`）
    var focusX: Double = 0.5

    var body: some View {
        if book.isPlan, image == nil {
            PlanCoverFace(book: book)
        } else {
            photoCover
        }
    }

    private var photoCover: some View {
        ZStack(alignment: .bottomLeading) {
            BookPhoto(image: image, focusX: focusX, monthColor: book.monthColor, size: Self.size)
            LinearGradient(stops: [.init(color: Color.black.opacity(0.6), location: 0),
                                   .init(color: Color.black.opacity(0), location: 0.55)],
                           startPoint: .bottom, endPoint: .top)
            // 背の側（左）の丸み
            LinearGradient(stops: [.init(color: Color.black.opacity(0.35), location: 0),
                                   .init(color: Color.white.opacity(0.12), location: 0.6),
                                   .init(color: Color.black.opacity(0.2), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 6)
                .frame(maxHeight: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                Text(L("\(book.year)年\(book.month)月", "\(book.month)/\(book.year)"))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(Color.white.opacity(0.75))
            }
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.bottom, 12)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 2,
                                          bottomTrailingRadius: 5, topTrailingRadius: 5))
        // 決まった大きさの本の形なので、大きな文字の設定でも字は Large で止める（はみ出さない）
        .dynamicTypeSize(...DynamicTypeSize.large)
        .drawingGroup()
        .shadow(color: Color.black.opacity(0.75), radius: 14, y: 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TripBookshelf.spokenLabel(book))
    }
}

/// 最初の見開き（300×200pt）。左に代表の写真、右の紙の頁に日付、旅の名前（明朝）、枚数、日数、小さな写真2枚。
/// 右の頁の値は一冊の頁の頭（題・期間）と同じ。紙の上なので字は墨に近い灰（白い頁の上の本文）
struct BookSpread: View {
    let book: TripBookshelf.Book
    let image: UIImage?
    let focusX: Double
    let thumbs: [UIImage?]

    private static let paper = ProMarkColors.color(0xF3F1EC)
    private static let ink = ProMarkColors.color(0x1B1B1B)
    private static let note = ProMarkColors.color(0x6A6A6A)
    private static let thumbBlank = ProMarkColors.color(0xE2DED5)

    var body: some View {
        let page = CGSize(width: TripBookMotion.coverWidth, height: TripBookMotion.coverHeight)
        HStack(spacing: 0) {
            BookPhoto(image: image, focusX: focusX, monthColor: book.monthColor, size: page)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: book.period)
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(Self.note)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(book.title)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(Self.ink)
                    .lineLimit(2)
                    .padding(.top, 6)
                    .padding(.bottom, 4)
                Text(L("\(book.photoCount)枚", book.photoCount == 1 ? "1 photo" : "\(book.photoCount) photos"))
                    .font(JPFont.caption)
                    .foregroundStyle(Self.note)
                Text(TripBook.daysLabel(book.days))
                    .font(JPFont.caption)
                    .foregroundStyle(Self.note)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { index in
                        let thumb = thumbs.indices.contains(index) ? thumbs[index] : nil
                        Self.thumbBlank
                            .overlay {
                                if let thumb {
                                    Image(uiImage: thumb).resizable().aspectRatio(contentMode: .fill)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 1))
                    }
                }
                .frame(height: 62)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .frame(width: page.width, height: page.height, alignment: .topLeading)
            .background(Self.paper)
        }
        // 綴じ目の影
        .overlay(alignment: .leading) {
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.22), Color.black.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(width: 16)
                .offset(x: page.width - 8)
        }
        .frame(width: page.width * 2, height: page.height)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        // 決まった大きさの見開きなので、大きな文字の設定でも字は Large で止める（はみ出さない）
        .dynamicTypeSize(...DynamicTypeSize.large)
        .drawingGroup()
        .shadow(color: Color.black.opacity(0.75), radius: 14, y: 14)
    }
}

/// 表紙と見開きの写真。主役（`focusX`）を真ん中に寄せて覆う。絵が無ければ撮った月の色の無地
struct BookPhoto: View {
    let image: UIImage?
    let focusX: Double
    let monthColor: UInt32
    let size: CGSize

    var body: some View {
        if let image {
            let drawn = BookPhoto.drawnSize(image.size, box: size)
            Image(uiImage: image)
                .resizable()
                .frame(width: drawn.width, height: drawn.height)
                .offset(x: CGFloat(TripBookshelf.cropOffset(imageWidth: Double(image.size.width),
                                                             imageHeight: Double(image.size.height),
                                                             boxWidth: Double(size.width), boxHeight: Double(size.height),
                                                             focusX: focusX)),
                        y: (size.height - drawn.height) / 2)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
        } else {
            SpinePlain(monthColor: monthColor)
                .frame(width: size.width, height: size.height)
        }
    }

    /// 枠を覆う大きさ（縦横比を保つ）
    static func drawnSize(_ image: CGSize, box: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0 else { return box }
        let scale = max(box.width / image.width, box.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }
}

/// 写真の無い旅の地（撮った月の色の無地・左上に淡い光）
struct SpinePlain: View {
    let monthColor: UInt32

    var body: some View {
        ProMarkColors.color(TripBookshelf.plainColor(monthColor))
            .overlay {
                EllipticalGradient(colors: [Color.white.opacity(TripBookshelf.plainShine), Color.white.opacity(0)],
                                   center: UnitPoint(x: 0.3, y: 0.15), startRadiusFraction: 0, endRadiusFraction: 0.6)
            }
    }
}

/// 一冊の頁の表紙の写真（2026-11-24 判断・owner「本を開く・閉じる動きが重い」）。
///
/// **頁が広がっている間は、棚で読んでおいた表紙（`BookCoverCache`・展開済み）を描くだけ。** 前は頁が出た瞬間に
/// 画面いっぱいの大きな写真（`detailImageURL`）を読み始め、広がる途中で展開して描いていた。
/// 写真は切らずに全体（枠は `TripBookCover` が写真の形に合わせる）。大きな写真は開き切ってから読み、出たら上に重ねる（読めなければ控えの表紙のまま）。控えに無ければ今までどおりすぐ読む
struct TripBookCoverPhoto: View {
    let cover: Photo
    let quick: UIImage?

    @State private var loadsDetail = false
    @State private var detailShown = false

    var body: some View {
        if let quick {
            ZStack {
                Image(uiImage: quick)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if loadsDetail {
                    RemoteImage(url: cover.detailImageURL, contentMode: .fit, onSettled: { ok in
                        withAnimation(.easeOut(duration: 0.15)) { detailShown = ok }
                    }, letterbox: WebTheme.background)
                    .opacity(detailShown ? 1 : 0)
                }
            }
            .task {
                guard !loadsDetail else { return }
                try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.settleDuration * 1_000_000_000))
                loadsDetail = true
            }
        } else {
            RemoteImage(url: cover.detailImageURL, contentMode: .fit, letterbox: WebTheme.background)
        }
    }
}

/// 一冊の頁の側の開く動き（札 #714・2026-12-08 写真集の棚）。
///
/// - 見開きから画面いっぱいへ広げるのは iOS 18 の拡大の移り変わり（`navigationTransition(.zoom)`）。下へ引いて閉じるのもこれ
/// - 広がり切ったら軽い振動（.soft）を1回。前のはずみ（1.2% の拡大）はやめた（動きは「浮く」と「開く」の2つだけ）
/// - **広がっている間は押しを受けない**（下の頁の写真・ボタンに届かない）。広がり切ったら受ける
/// - 動きを減らす設定ではすぐ開く（拡大も振動も無し）
/// - 一度開いたら、詳しい頁から戻ったときにもう一度振動しない
struct TripBookOpening: ViewModifier {
    let book: TripBookshelf.Book
    let namespace: Namespace.ID
    let animated: Bool

    @State private var started = false
    @State private var settling = true
    @State private var settled = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                if animated && settling {
                    // 広がっている間の押しをここで止める
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {}
                        .accessibilityHidden(true)
                        .ignoresSafeArea()
                }
            }
            .bookZoomTransition(id: book.id, in: namespace, enabled: animated)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: settled)
            .task {
                guard animated, !started else { settling = false; return }
                started = true
                try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.settleDuration * 1_000_000_000))
                settled += 1
                settling = false
            }
    }
}

extension View {
    /// 見開きを拡大の移り変わりの元にする（iOS 18 から。17 は今までどおり横から積む）
    @ViewBuilder
    func bookZoomSource(id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 18.0, *) {
            matchedTransitionSource(id: id, in: namespace)
        } else {
            self
        }
    }

    /// 開いた一冊を見開きから広げる（iOS 18 から・動きを減らす設定では使わない）
    @ViewBuilder
    func bookZoomTransition(id: String, in namespace: Namespace.ID, enabled: Bool) -> some View {
        if #available(iOS 18.0, *), enabled {
            navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            self
        }
    }
}
