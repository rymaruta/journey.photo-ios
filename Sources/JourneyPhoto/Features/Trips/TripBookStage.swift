import SwiftUI
import UIKit

/// 本の表紙の絵と、背の写真の測った値の控え（札 #714・2026-12-08 写真集の背）。
///
/// **開く動きの間に絵を読まない。** 背表紙が画面に出たときに、表紙（長い辺 `pixels`）と見開きの小さな写真2枚を読んでおき、
/// 背の写真の明るさと主役の位置を1回だけ測る（`SpineToneMeter`・控えは `tones`）。押した瞬間には控えに在る絵だけを使う。
/// 投稿した旅は格子と同じ控え（`DownsampledRemoteImage.memory`）、端末の旅は最近の数冊だけをここに持つ
@MainActor
enum BookCoverCache {
    /// 表紙の長い辺の画素（`TripBookMotion.coverPixels`）
    static var pixels: Int { TripBookMotion.coverPixels }
    /// 端末の旅の表紙と小さな写真を持つ数（古いものから捨てる）
    static let deviceLimit = 24

    private static var device: [String: UIImage] = [:]
    private static var deviceOrder: [String] = []
    /// 背の写真の明るさと主役の位置（表紙ごとに1回だけ測る）
    static let tones = TripBookshelf.ToneMemo()
    /// 測っている最中の表紙（同じ表紙を2回測らない）
    private static var measuring: [String: Task<TripBookshelf.SpineTone?, Never>] = [:]

    /// 背の写真（表紙の絵と測った値）。どちらかが無ければ nil（背は撮った月の色の無地）
    struct Art: Equatable {
        let image: UIImage
        let tone: TripBookshelf.SpineTone

        /// 同じ表紙は同じ値を測るので、測った値と絵の大きさで見分ける（画素は比べない）
        static func == (a: Art, b: Art) -> Bool { a.tone == b.tone && a.image.size == b.image.size }
    }

    /// 控えに在る表紙（取りに行かない）
    static func image(for book: TripBookshelf.Book) -> UIImage? {
        switch book.source {
        case .posted(let trip):
            return image(posted: trip)
        case .device(let trip):
            return trip.cover.flatMap { device[$0.id] }
        }
    }

    /// 投稿した旅の表紙（一冊の頁が広がっている間に描く・`TripBookCoverPhoto`）
    static func image(posted trip: TripBook.Trip) -> UIImage? {
        trip.cover?.gridImageURL.flatMap { DownsampledRemoteImage.cached($0, pixels: pixels) }
    }

    /// 控えに在る背の写真（測らない・取りに行かない）
    static func art(for book: TripBookshelf.Book) -> Art? {
        guard let key = toneKey(book), let tone = tones.tone(for: key), let image = image(for: book) else { return nil }
        return Art(image: image, tone: tone)
    }

    /// 見開きの右の頁の小さな写真（表紙のほかの2枚。控えに在るものだけ）
    static func pageThumbs(for book: TripBookshelf.Book) -> [UIImage?] {
        switch book.source {
        case .posted(let trip):
            return pagePhotos(trip).map { $0.pinImageURL.flatMap { DownsampledRemoteImage.cached($0, pixels: TripBookMotion.thumbPixels) } }
        case .device(let trip):
            return pageShots(trip).map { device[$0] }
        }
    }

    /// 背表紙が画面に出たとき: 表紙と小さな写真を読み、背の写真を1回だけ測る。測った値は控えから返す（2回目は測らない）
    static func loadArt(_ book: TripBookshelf.Book) async -> Art? {
        await prefetch(book)
        guard let image = image(for: book), let key = toneKey(book) else { return nil }
        if let tone = tones.tone(for: key) { return Art(image: image, tone: tone) }
        let job: Task<TripBookshelf.SpineTone?, Never>
        if let running = measuring[key] {
            job = running
        } else {
            guard let cg = image.cgImage else { return nil }
            let input = SpineToneMeter.Input(image: cg, focusX: postedFocusX(book))
            job = Task { await OffMain.run { SpineToneMeter.measure(input) } }
            measuring[key] = job
        }
        let measured = await job.value
        measuring[key] = nil
        guard let tone = tones.tone(for: key, measure: { measured }) else { return nil }
        return Art(image: image, tone: tone)
    }

    /// 表紙と見開きの小さな写真を読んでおく（背表紙が画面に出たとき）
    static func prefetch(_ book: TripBookshelf.Book) async {
        switch book.source {
        case .posted(let trip):
            if image(posted: trip) == nil, let url = trip.cover?.gridImageURL {
                _ = await DownsampledRemoteImage.preload(url, pixels: pixels)
            }
            for photo in pagePhotos(trip) {
                guard let url = photo.pinImageURL else { continue }
                _ = await DownsampledRemoteImage.preload(url, pixels: TripBookMotion.thumbPixels)
            }
        case .device(let trip):
            if let id = trip.cover?.id, device[id] == nil {
                // 縦横どちらの写真でも短い辺が `pixels` の 2/3 になる（`LibraryThumbnails` は覆う大きさで返す）
                await keepDevice(id, pixels: CGFloat(pixels) * 2 / 3)
            }
            for id in pageShots(trip) where device[id] == nil {
                await keepDevice(id, pixels: CGFloat(TripBookMotion.thumbPixels))
            }
        }
    }

    private static func keepDevice(_ id: String, pixels: CGFloat) async {
        guard let image = await LibraryThumbnails.shared.image(for: id, pixels: pixels) else { return }
        device[id] = image
        deviceOrder.removeAll { $0 == id }
        deviceOrder.append(id)
        while deviceOrder.count > deviceLimit * 3 { device[deviceOrder.removeFirst()] = nil }
    }

    /// 測った値の鍵（投稿した旅は表紙の URL、端末の旅は写真の id）。表紙が無ければ nil
    private static func toneKey(_ book: TripBookshelf.Book) -> String? {
        switch book.source {
        case .posted(let trip): return trip.cover?.gridImageURL?.absoluteString
        case .device(let trip): return trip.cover.map { "device-\($0.id)" }
        }
    }

    /// 投稿した写真の主役の横の位置（持ち主が選んだ寄せ先・今の `gridAlignment` と同じ）。端末の写真は nil（Vision で探す）
    private static func postedFocusX(_ book: TripBookshelf.Book) -> Double? {
        guard case .posted(let trip) = book.source, let cover = trip.cover else { return nil }
        return TripBookshelf.focusX(cover.gridCrop)
    }

    private static func pagePhotos(_ trip: TripBook.Trip) -> [Photo] {
        Array(trip.photos.filter { $0.id != trip.cover?.id }.prefix(2))
    }

    private static func pageShots(_ trip: LibraryTrip) -> [String] {
        Array(trip.shots.map(\.id).filter { $0 != trip.cover?.id }.prefix(2))
    }
}

/// 棚の上で開いている一冊（背の所 → 表紙が手前に大きく → 最初の見開き）
struct BookStageState: Equatable {
    enum Phase: Equatable { case shelved, cover, spread }

    let book: TripBookshelf.Book
    /// 押した瞬間に控えに在った表紙と、見開きの小さな写真（無ければ撮った月の色の無地）
    let art: BookCoverCache.Art?
    let thumbs: [UIImage?]
    /// 背表紙の枠と、見開きの真ん中（棚の座標）。見えている所（暗くする所・棚の座標）
    let from: CGRect
    let center: CGPoint
    let visible: CGRect
    var phase: Phase = .shelved

    static func == (a: BookStageState, b: BookStageState) -> Bool {
        a.book.id == b.book.id && a.phase == b.phase && a.from == b.from && a.center == b.center && a.visible == b.visible
    }
}

/// 引き出している一冊の印（2026-11-24 判断・owner「本を開く・閉じる動きが重い」）。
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

    /// 動いている間（開く・閉じる）。この間は背表紙を押しても何もしない
    var isBusy: Bool { task != nil }

    /// 見えている所（棚の座標）
    private func visibleRect() -> CGRect {
        let height = visibleHeight > 0 ? visibleHeight : 760
        return CGRect(x: 0, y: -shelfInScroll.minY, width: shelfWidth, height: height)
    }

    /// 見開きの真ん中（棚の座標）。見えている所の中央より少し上（`TripBookMotion.stageCenterRatio`）
    func stageCenter() -> CGPoint {
        let visible = visibleHeight > 0 ? Double(visibleHeight) : 760
        let y = TripBookMotion.stageCenterY(visibleHeight: visible, shelfTopInScroll: Double(shelfInScroll.minY))
        return CGPoint(x: shelfWidth / 2, y: CGFloat(y))
    }

    /// 背表紙を離した。表紙が手前に大きくなり、最初の見開きに替わってから `push` で一冊の頁へ移る。
    /// `holds` が真なら見開きで止める（UI テストの見本だけ・`PreviewSession.holdsShelfSpread`）
    func open(_ book: TripBookshelf.Book, holds: Bool = false, push: @escaping () -> Void) {
        guard task == nil, stage == nil else { return }
        let from = spineFrames[book.id] ?? CGRect(x: shelfWidth / 2 - 22, y: 0, width: 44, height: 200)
        stage = BookStageState(book: book, art: BookCoverCache.art(for: book), thumbs: BookCoverCache.pageThumbs(for: book),
                               from: from, center: stageCenter(), visible: visibleRect())
        hider.hide(book.id)
        task = Task { [weak self] in
            // 背の所で1度描いてから動かす
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard let self else { return }
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: TripBookMotion.coverGrowDuration)) {
                self.stage?.phase = .cover
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.spreadAt))
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: TripBookMotion.spreadDuration)) {
                self.stage?.phase = .spread
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.openTotal - TripBookMotion.spreadAt))
            guard !holds else { self.task = nil; return }
            push()
            // 頁が広がり切るまでは押しを受けない（`TripBookOpening` も頁の側で止める）
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.settleDuration))
            self.task = nil
        }
    }

    /// 一冊の頁が閉じた（「戻る」・下へ引いた）。見開きが表紙に替わり、表紙が背の所へ小さくなる。帰り着いたら `arrived`
    func close(arrived: @escaping () -> Void) {
        task?.cancel()
        guard stage != nil else { task = nil; hider.hide(nil); arrived(); return }
        task = Task { [weak self] in
            guard let self else { return }
            withAnimation(.easeOut(duration: TripBookMotion.spreadBackDuration)) {
                self.stage?.phase = .cover
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.spreadBackDuration))
            withAnimation(.timingCurve(0.4, 0, 0.6, 1, duration: TripBookMotion.coverShrinkDuration)) {
                self.stage?.phase = .shelved
            }
            try? await Task.sleep(nanoseconds: Self.ns(TripBookMotion.coverShrinkDuration))
            self.stage = nil
            self.hider.hide(nil)
            self.task = nil
            arrived()
        }
    }

    /// 棚を離れた（タブを替えた等）。本を出したままにしない
    func reset() {
        task?.cancel()
        task = nil
        stage = nil
        hider.hide(nil)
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

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let stage = model.stage {
                let phase = stage.phase
                // 見えている所を暗くする（透明度だけ）。動いている間は棚を押せない
                Color.black
                    .opacity(phase == .shelved ? 0 : TripBookMotion.dim)
                    .frame(width: stage.visible.width, height: stage.visible.height)
                    .offset(x: stage.visible.minX, y: stage.visible.minY)
                    .contentShape(Rectangle())
                    .onTapGesture { if !model.isBusy { onDismiss() } }
                    .accessibilityHidden(true)
                let size = CGSize(width: TripBookMotion.spreadWidth, height: TripBookMotion.coverHeight)
                BookSpread(book: stage.book, art: stage.art, thumbs: stage.thumbs)
                    // 一冊の頁はここから広がり、閉じるとここへ縮む（iOS 18・`TripBookOpening`）
                    .bookZoomSource(id: stage.book.id, in: namespace)
                    .scaleEffect(phase == .spread ? 1 : TripBookMotion.spreadFromScale)
                    .opacity(phase == .spread ? 1 : 0)
                    .offset(x: stage.center.x - size.width / 2, y: stage.center.y - size.height / 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                BookCoverFace(book: stage.book, image: stage.art?.image, focusX: stage.art?.tone.focusX)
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
    var focusX: Double? = nil

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            BookPhoto(image: image, focusX: focusX, cloth: book.cloth, size: Self.size)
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
    let art: BookCoverCache.Art?
    let thumbs: [UIImage?]

    private static let paper = ProMarkColors.color(0xF3F1EC)
    private static let ink = ProMarkColors.color(0x1B1B1B)
    private static let note = ProMarkColors.color(0x6A6A6A)
    private static let thumbBlank = ProMarkColors.color(0xE2DED5)

    var body: some View {
        let page = CGSize(width: TripBookMotion.coverWidth, height: TripBookMotion.coverHeight)
        HStack(spacing: 0) {
            BookPhoto(image: art?.image, focusX: art?.tone.focusX, cloth: book.cloth, size: page)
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
        .drawingGroup()
        .shadow(color: Color.black.opacity(0.75), radius: 14, y: 14)
    }
}

/// 表紙と見開きの写真。主役（`focusX`）を真ん中に寄せて覆う。絵が無ければ撮った月の色の無地
struct BookPhoto: View {
    let image: UIImage?
    let focusX: Double?
    let cloth: UInt32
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
                                                             focusX: focusX ?? 0.5)),
                        y: (size.height - drawn.height) / 2)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
        } else {
            SpinePlain(cloth: cloth)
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
    let cloth: UInt32

    var body: some View {
        ProMarkColors.color(TripBookshelf.clothLook(cloth))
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
/// 大きな写真は開き切ってから読み、出たら上に重ねる（読めなければ控えの表紙のまま）。控えに無ければ今までどおりすぐ読む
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
                    .aspectRatio(contentMode: .fill)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: cover.gridAlignment)
                if loadsDetail {
                    RemoteImage(url: cover.detailImageURL, alignment: cover.gridAlignment, onSettled: { ok in
                        withAnimation(.easeOut(duration: 0.15)) { detailShown = ok }
                    })
                    .opacity(detailShown ? 1 : 0)
                }
            }
            .task {
                guard !loadsDetail else { return }
                try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.settleDuration * 1_000_000_000))
                loadsDetail = true
            }
        } else {
            RemoteImage(url: cover.detailImageURL, alignment: cover.gridAlignment)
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
