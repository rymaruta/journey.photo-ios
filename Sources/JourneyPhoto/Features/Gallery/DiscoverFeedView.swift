import SwiftUI
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// ホームの上の「一覧 | フィード」（デザインの板 頁30の下の段・2026-12-16 owner「切り替えいいね」）。
///
/// 板: 地図とマイページの見た目は変えない。ホームの上に字の切り替えを1つだけ置く。選んでいる方は白の字と
/// 真鍮の下線（タブと同じ）、選んでいない方は text-3。押せる高さは 44
struct HomeSideSwitch: View {
    @Binding var side: DiscoverFeedMemory.Side
    /// 「日常」を出すか（自分とフォロー中の人の日常が1枚でもある間だけ・2026-12-31 owner）
    var showsDaily = false

    var body: some View {
        HStack(spacing: JPSpace.l) {
            // 2026-12-16 owner「一覧が左、フィードは右」。開いたときにどちらを出すかは `DiscoverFeedMemory` のまま
            item(.list, DiscoverFeed.listTab).viewTypeBoundary()
            item(.feed, DiscoverFeed.feedTab).viewTypeBoundary()
            if showsDaily { item(.daily, ProfileTab.daily.label).viewTypeBoundary() }
        }
        .frame(maxWidth: .infinity)
        .frame(height: WebTheme.minTapTarget)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(DiscoverFeed.switchSpoken)
        .accessibilityIdentifier("home.side")
    }

    private func item(_ value: DiscoverFeedMemory.Side, _ title: String) -> some View {
        let chosen = side == value
        return Button {
            side = value
        } label: {
            VStack(spacing: 6) {
                Text(title)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(chosen ? WebTheme.text : WebTheme.text3)
                Capsule()
                    .fill(chosen ? WebTheme.accent : Color.clear)
                    .frame(width: 20, height: 2)
            }
            .padding(.horizontal, JPSpace.xs)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("home.side.\(value.rawValue)")
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeSideSwitch
        typealias D = ViewTypeDepth
        return [
            ("HomeSideSwitch.body", V.Body.self),
            ("HomeSideSwitch.item", D.type { (v: V, s: DiscoverFeedMemory.Side, t: String) in v.item(s, t) }),
        ]
    }
}

/// 発見フィードの右の列（いいね、行きたい、行き先、共有）の大きさ。
///
/// 2026-12-16 owner「いいねとか行きたいのボタンもなんか大きすぎるな」で、印を 26〜28pt から 20pt、
/// 太さを中くらいに下げ、押せる所を 56〜64×56 から 52×44 にした（押せる高さ 44 は保つ）。字は本文系の最小の 12pt
enum DiscoverColumnMetrics {
    static let icon: CGFloat = 20
    static let weight: Font.Weight = .medium
    static let width: CGFloat = 52
    static let height: CGFloat = WebTheme.minTapTarget
    /// ボタンの間
    static let spacing: CGFloat = JPSpace.s
    /// 列（と文字の段）の下の余白
    static let bottom: CGFloat = JPSpace.xl
    /// 横の写真の下端と、列の上端のすき間
    static let photoGap: CGFloat = JPSpace.xs

    /// ボタンが `count` 個のときの、列の高さ
    static func columnHeight(_ count: Int) -> CGFloat {
        CGFloat(count) * height + CGFloat(max(0, count - 1)) * spacing
    }

    /// 横の写真の大きさと、まん中からの縦のずれ（右の列に重ねない）。
    ///
    /// 2026-12-28 判断: 共有を足して列が4つになり、小さい画面（375×667）で写真の右下に重なった。高さの 8% だけ
    /// 上げていたのを、列に届く分はその上まで上げる形にした。上げても入らない正方形に近い写真だけ、切らずに縮める
    /// （まわりは写真をぼかした地）
    /// - Parameters:
    ///   - page: 見えている1枚の大きさ
    ///   - ratio: 写真の縦横比（幅 ÷ 高さ）
    ///   - buttons: 列に出すボタンの数
    static func landscapePhoto(in page: CGSize, ratio: CGFloat, buttons: Int) -> (size: CGSize, offsetY: CGFloat) {
        let full = fullWidthPhoto(in: page, ratio: ratio)
        let room = max(0, page.height - bottom - columnHeight(buttons) - photoGap)
        let height = min(full.height, room)
        let size = height < full.height ? CGSize(width: full.width * height / full.height, height: height) : full
        // 下端が `room` に収まるまで上げる。1枚の上の端からは出さない
        let lift = min(-page.height * 0.08, room - (page.height + height) / 2)
        return (size, max(lift, (height - page.height) / 2))
    }

    /// 横幅いっぱいの写真の大きさ（写真だけを見ているとき）
    static func fullWidthPhoto(in page: CGSize, ratio: CGFloat) -> CGSize {
        CGSize(width: page.width, height: page.width / max(ratio, 0.1))
    }
}

/// **発見フィード**（頁31・2026-12-16）。全画面の写真を縦に1枚ずつめくる。並べ方は `DiscoverFeed`。
///
/// 操作（頁31 c〜f）: 1回押すと写真だけ（もう1回で戻る）、2回押すといいね（付けるだけで外さない）、
/// 長押しでメニュー、左へ払うと観光スポットの頁（無ければ撮影地の頁）。右の列は いいね、行きたい、行き先（スポットか撮影地）、共有。
///
/// 🔴 **他人の写真は保存も書き出しもしない**（CLAUDE.md「他人の写真は、その人のもの」）。共有はリンクだけ。
/// 曲の付いた写真でも音は流さない（めくるたびに音が急に鳴らないように）
struct DiscoverFeedView: View {

    /// 公開の写真（ブロック、報告、消した写真を落とした並び・`GalleryView.visibleAllPhotos`）
    let photos: [Photo]
    /// 「ホーム」をもう一度押した回数。増えたら次の写真へ（頁31 m）
    let nextRequests: Int
    /// 長く離れて戻り、写真を読み直した回数。増えたら、見ている1枚の次からまだ見ていない写真を並べる（`DiscoverFeed.settled`）
    var restarts = 0
    /// 写真が尽きたときの「一覧で見る」
    let onOpenList: () -> Void

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @ToastSender private var toasts
    @Environment(\.tabMovesReachable) private var tabMovesReachable
    @StateObject private var location = CurrentLocation()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var arranged = DiscoverFeed.Arranged(fresh: [], seen: [])
    @State private var arrangedKey: ArrangeKey?
    @State private var current: String?
    @State private var photoOnly = false
    @State private var doubleTaps: [String: Int] = [:]
    @State private var spotRows: [OfficialSpot]?
    @State private var links: SpotPhotoLinks?
    /// 写真ごとの観光スポットと、撮影地の頁が開けるか（写真と台帳が届いたときに1回だけ作る・`DiscoverFeedPlaces`）
    @State private var places = DiscoverFeedPlaces()
    /// `places` を一度でも作ったか（初めの1回は、作り終えるまで骨組みのまま。行き先のボタンが後から出て跳ねない）
    @State private var placesReady = false
    /// 開いている画面の箱（押した時だけ立つ・`PageBox`）
    @State private var opened: PageBox<Opened>?
    @State private var reporting: Photo?
    /// 読み上げの「リンクを共有」で、共有の画面を開く写真（渡すのはページのリンクだけ）
    @State private var sharing: Photo?
    @State private var prefetched = Set<URL>()
    /// UI テストのときだけ: 文字の段の左右の端を測る（`PreviewSession.discoverProbe`。ふだんは何も測らない）
    @StateObject private var probe = DiscoverProbe()

    private static let endID = "discover-end"
    /// 撮った人の名前の行の高さ（見た目 32）と、押せる高さ 44 の差の半分
    nonisolated static let bylineTapSlack: CGFloat = (WebTheme.minTapTarget - 32) / 2
    /// 題の行の上のすき間。名前の行の広げた当たり（下へ `bylineTapSlack`）が終わる所から始める（並びの間 4 を引いた残り）
    nonisolated static let titleTapGap: CGFloat = bylineTapSlack - JPSpace.xxs
    /// 題の行の当たりを、字の下へ広げる分（字の段の下の余白いっぱい。字の高さ 20 と合わせて 44）
    nonisolated static let titleTapSlack: CGFloat = JPSpace.xl
    private var memory: DiscoverFeedMemory { DiscoverFeedMemory() }

    var body: some View {
        GeometryReader { geometry in
            content(geometry.size, bottom: geometry.safeAreaInsets.bottom)
                .viewTypeBoundary()
        }
        .background(WebTheme.background)
        .overlay(alignment: .topLeading) {
            if PreviewSession.discoverProbe {
                DiscoverProbeLabel(probe: probe, current: current,
                                   landscape: all.first { $0.id == current }.map(DiscoverFeed.isLandscape))
            }
        }
        .task(id: arrangeKey) { await arrange() }
        .task { await loadSpots() }
        // 並びか台帳が変わったら作り直す（変わるたびに前の分は止まる）
        .task(id: PlacesKey(arranged: arrangedKey, spotCount: spotRows?.count, hasLinks: links != nil)) {
            await buildPlaces()
        }
        .onChange(of: current) { _, id in pageChanged(id) }
        .onChange(of: nextRequests) { _, _ in goNext() }
        .boxedDestination(item: $opened, input: pageInput)
        .sheet(item: $reporting) { photo in
            ReportSheet(photoId: photo.id, ownerId: DiscoverFeed.owner(of: photo))
        }
        .sheet(item: $sharing) { photo in
            if let url = HomeTileText.shareURL(photo) {
                LinkShareSheet(url: url).ignoresSafeArea()
            }
        }
    }

    // MARK: - 並べる

    private struct ArrangeKey: Equatable {
        let count: Int
        let first: String?
        let last: String?
        let viewer: String?
        let day: String
        let restarts: Int
    }

    private var arrangeKey: ArrangeKey {
        ArrangeKey(count: photos.count, first: photos.first?.id, last: photos.last?.id, viewer: auth.userId,
                   day: DiscoverFeed.dayKey(Date(), calendar: DiscoverFeed.japanCalendar), restarts: restarts)
    }

    /// 並べ直す（写真の一覧、人、日付が変わったときだけ）。重い計算はメインの外で。
    /// 見ていた写真が新しい並びにも在れば、その写真のまま（読み込みの途中で位置を飛ばさない・`DiscoverFeed.settled`）
    private func arrange() async {
        let key = arrangeKey
        guard key != arrangedKey else { return }
        // 位置は尋ねない。許可済みで探している最中なら少しだけ待つ（近さを並びに入れるため）
        location.locateIfAllowed()
        var waited = 0
        while location.state == .locating, waited < 8 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            waited += 1
        }
        guard !Task.isCancelled else { return }
        var near: Photo.Coords?
        if case let .located(lat, lng) = location.state { near = Photo.Coords(lat: lat, lng: lng) }
        let context = DiscoverFeed.Context(now: Date(), viewerId: auth.userId,
                                           seen: Set(memory.seen(for: auth.userId)),
                                           hidden: Set(memory.hidden(for: auth.userId)), near: near)
        let input = photos
        let result = await Task.detached(priority: .userInitiated) {
            DiscoverFeed.arrange(input, context: context)
        }.value
        guard !Task.isCancelled else { return }
        let settled = DiscoverFeed.settled(result, before: arranged, viewing: current,
                                           sameViewer: DiscoverFeed.sameViewer(before: arrangedKey?.viewer, now: key.viewer),
                                           restarted: arrangedKey.map { $0.restarts != key.restarts } ?? false)
        arranged = settled.arranged
        arrangedKey = key
        current = settled.current
    }

    private var all: [Photo] { arranged.fresh + arranged.seen }

    private struct PlacesKey: Equatable {
        let arranged: ArrangeKey?
        let spotCount: Int?
        let hasLinks: Bool
    }

    /// 写真ごとの観光スポットと、開ける撮影地を1回だけ引く（メインの外で）。
    /// 2026-12-21 判断: 1枚めくるたびに観光スポットの全件を頭から探し、撮影地の頁が開けるかを何度も数えていた
    private func buildPlaces() async {
        guard arrangedKey != nil else { return }
        let feed = all
        let input = photos
        let rows = spotRows
        let table = links
        // 並びが替わったら前の分を取り消す（`OffMain`）
        let built = await OffMain.run {
            DiscoverFeedPlaces.make(feed: feed, photos: input, spots: rows, links: table)
        }
        guard !Task.isCancelled else { return }
        places = built
        placesReady = true
    }

    // MARK: - 画面

    /// `size` は切り替えの下からタブバーの上まで（見えている所）。`bottom` はタブバーとホームの線の分
    @ViewBuilder
    private func content(_ size: CGSize, bottom: CGFloat) -> some View {
        if arrangedKey == nil || !placesReady {
            // 並べ終えるまでは骨組み（板 31g。0.3 秒より早ければ見えない）
            loadingPage(size)
        } else if arranged.isEmpty {
            emptyPage(size)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(arranged.fresh) { photo in
                        paged(page(photo, size: size).viewTypeBoundary(), bottom: bottom).id(photo.id)
                    }
                    paged(endPage(size).viewTypeBoundary(), bottom: bottom).id(Self.endID)
                    ForEach(arranged.seen) { photo in
                        paged(page(photo, size: size).viewTypeBoundary(), bottom: bottom).id(photo.id)
                    }
                }
                .scrollTargetLayout()
            }
            // 🔴 めくる幅と1枚の高さを、こちらで決めた同じ値にする（2026-12-16 の 1.5.14 の不具合）。
            // 縦の ScrollView はタブバーの裏まで自分で広がり、めくる幅もその分ずれる（安全域を数えるかは OS 任せ）。
            // だから下の安全域は自分で消して高さを「見えている所 + タブバーの分」に固定し、
            // 1枚も同じ高さにして、写真は上の「見えている所」だけに描く（タブバーの裏は黒の余白）
            .frame(width: size.width, height: size.height + bottom)
            .ignoresSafeArea(.container, edges: .bottom)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $current)
            .accessibilityIdentifier("discover.feed")
        }
    }

    /// めくる1枚: 上の `size` に写真を描き、下にタブバーの分の黒の余白を足す（めくる幅とそろえる）
    private func paged(_ view: some View, bottom: CGFloat) -> some View {
        view
            .padding(.bottom, bottom)
            .background(WebTheme.background)
    }

    private func page(_ photo: Photo, size: CGSize) -> some View {
        let landscape = DiscoverFeed.isLandscape(photo)
        return ZStack(alignment: .bottom) {
            backdrop(photo)
            if landscape {
                landscapeBody(photo, size: size).viewTypeBoundary()
            } else {
                // 🔴 写真は1枚の枠に固定して切る。埋める写真は枠より大きい寸法を返し、ZStack がその大きさになると、
                // 下の文字の段も写真の幅まで広がって左右が画面の外に出る（2026-12-16 の 1.5.15、ひゃんさんの実機）
                portraitImage(photo)
                    .frame(width: size.width, height: size.height)
                    .clipped()
                if !photoOnly {
                    LinearGradient(stops: [
                        .init(color: Color.black.opacity(0), location: 0),
                        .init(color: Color.black.opacity(0.7), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(width: size.width, height: min(size.height * 0.42, 320))
                    .allowsHitTesting(false)
                }
            }
            if !photoOnly {
                HStack(alignment: .bottom, spacing: JPSpace.s) {
                    caption(photo)
                        .viewTypeBoundary()
                        .modifier(DiscoverEdgeProbe(id: photo.id, side: .caption, probe: probe))
                    Spacer(minLength: 0)
                    column(photo)
                        .viewTypeBoundary()
                        .modifier(DiscoverEdgeProbe(id: photo.id, side: .column, probe: probe))
                }
                .padding(.horizontal, JPSpace.m)
                .padding(.bottom, DiscoverColumnMetrics.bottom)
                // 文字の段の幅も1枚の幅に固定する（写真の大きさに引きずられない）
                .frame(width: size.width)
                .viewTypeBoundary()
                .transition(.opacity)
            }
        }
        .viewTypeBoundary()
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { doubleTaps[photo.id, default: 0] += 1 }
        .onTapGesture {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { photoOnly.toggle() }
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let dx = value.translation.width
            let dy = value.translation.height
            guard dx < -70, abs(dx) > abs(dy) * 1.8 else { return }
            openPlace(photo)
        })
        .contextMenu { menu(photo) }
        .viewTypeBoundary()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DiscoverFeed.spoken(photo: photo, place: placeLabel(photo),
                                                region: DiscoverFeed.region(photo, spot: spot(for: photo), place: placeLabel(photo)),
                                                byline: byline(photo)))
        .accessibilityAction(named: DiscoverFeed.like) { doubleTaps[photo.id, default: 0] += 1 }
        .modifier(DiscoverWishAction(key: wishKey(photo)) { toggleWish(photo) })
        .modifier(DiscoverNamedAction(enabled: hasPlace(photo),
                                      label: spot(for: photo) != nil ? DiscoverFeed.menuSpot : DiscoverFeed.menuPlace) { openPlace(photo) })
        // 共有も、右の列のボタンに読み上げでは届かない。`ShareLink` はコードから開けないので、共有の画面を出す
        .modifier(DiscoverNamedAction(enabled: HomeTileText.shareURL(photo) != nil,
                                      label: DiscoverFeed.menuShare) { sharing = photo })
        // 撮った人を見る（長押しのメニューと同じ言葉。頁は1つの要素なので、名前のボタンに読み上げでは届かない）
        .modifier(DiscoverPersonAction(owner: DiscoverFeed.owner(of: photo)) { open(.person($0)) })
        .accessibilityAction(named: DiscoverFeed.menuDetail) { open(.detail(photo.id)) }
        .accessibilityIdentifier("discover.page")
    }

    /// 地の色（板 31g: 写真の主な色。読めないときは黒）
    private func backdrop(_ photo: Photo) -> some View {
        let rgb = DiscoverFeed.rgb(photo.dominantColor)
        return Rectangle()
            .fill(rgb.map { Color(red: $0.red, green: $0.green, blue: $0.blue).opacity(0.55) } ?? WebTheme.background)
            .overlay(Color.black.opacity(0.25))
    }

    /// 縦の写真は画面いっぱい（板 31a）
    private func portraitImage(_ photo: Photo) -> some View {
        // 読めなかったら押して読み直せる（2026-12-21・`allowsManualRetry`）
        DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fill,
                               aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                               alignment: photo.gridAlignment, allowsManualRetry: true)
            .accessibilityHidden(true)
    }

    /// 横の写真は切らない。地はその写真をぼかし、文字は写真の下に置く（板 31b）
    private func landscapeBody(_ photo: Photo, size: CGSize) -> some View {
        let ratio = CGFloat(photo.aspectRatio ?? 1.5)
        let placed = photoOnly ? (size: DiscoverColumnMetrics.fullWidthPhoto(in: size, ratio: ratio), offsetY: 0)
            : DiscoverColumnMetrics.landscapePhoto(in: size, ratio: ratio, buttons: columnCount(photo))
        return ZStack {
            if !reduceMotion {
                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill)
                    .blur(radius: 32)
                    .overlay(Color.black.opacity(0.45))
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .accessibilityHidden(true)
            }
            DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fit,
                                   aspectRatio: ratio, allowsManualRetry: true)
                .frame(width: placed.size.width, height: placed.size.height)
                // 文字の段と右の列の分だけ上へ（写真に重ねない）
                .offset(y: placed.offsetY)
                .accessibilityHidden(true)
        }
        .frame(width: size.width, height: size.height)
    }

    private func caption(_ photo: Photo) -> some View {
        let place = placeLabel(photo)
        return VStack(alignment: .leading, spacing: 4) {
            if !place.isEmpty {
                Text(place)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(Color.white)
                    .lineLimit(2)
            }
            if let region = DiscoverFeed.region(photo, spot: spot(for: photo), place: place) {
                Text(region)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.muted2)
                    .lineLimit(1)
            }
            Button { if let owner = DiscoverFeed.owner(of: photo) { open(.person(owner)) } } label: {
                Text(byline(photo))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(1)
                    // 2026-12-21 判断: 押せる高さは 44（`minTapTarget`）。並びの上の高さは今までの max(32, 字) のまま
                    // （見た目を変えない。上に広げた当たりは場所の名前の行に重なるだけ。下は題の行の当たりの手前で終わる）
                    .frame(minHeight: 32, alignment: .leading)
                    .padding(.vertical, Self.bylineTapSlack)
                    .contentShape(Rectangle())
                    .padding(.vertical, -Self.bylineTapSlack)
            }
            .buttonStyle(.plain)
            titleRow(photo, place: place).viewTypeBoundary()
        }
        .shadow(color: Color.black.opacity(0.4), radius: 4, x: 0, y: 1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 写真の題（無ければ「写真とコメント」）と「›」。押すと写真のページが開く。
    ///
    /// 2026-12-28 判断（1.6.31）: 撮影情報の行と入れ替えた。写真のページへの道が長押しのメニューだけで、画面に手がかりが
    /// 無かった。撮影情報は写真のページで見られる。押せるのは字の幅だけ（余白は今までどおり、押すと写真だけになる）
    private func titleRow(_ photo: Photo, place: String) -> some View {
        Button { open(.detail(photo.id)) } label: {
            HStack(spacing: JPSpace.xxs) {
                Text(DiscoverFeed.titleLine(photo, place: place))
                    .font(JPFont.bodyEmphasis)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(Color.white)
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget - Self.titleTapSlack, alignment: .leading)
            .modifier(DiscoverEdgeProbe(id: photo.id, side: .title, probe: probe))
            .padding(.bottom, Self.titleTapSlack)
            .contentShape(Rectangle())
            .padding(.bottom, -Self.titleTapSlack)
        }
        .buttonStyle(.plain)
        .padding(.top, Self.titleTapGap)
    }

    /// 右の列（板 31a: いいね、行きたい、行き先、共有。間は 12）。
    /// 2026-12-28 判断: 共有を足した（長押しのメニューにしか無かった）。渡すのは写真のページのリンクだけ。
    /// 行き先の無い写真でも上の2つの位置が変わらないよう、いちばん下に置く
    private func column(_ photo: Photo) -> some View {
        VStack(spacing: DiscoverColumnMetrics.spacing) {
            HomeTileLikeButton(photo: photo, doubleTaps: doubleTaps[photo.id] ?? 0, style: .column)
            if let key = wishKey(photo) {
                let wanted = wishlist.contains(key)
                columnButton(icon: wanted ? "flag.fill" : "flag", title: DiscoverFeed.wantToGo,
                             selected: wanted, identifier: "discover.wish") { toggleWish(photo) }
                    .viewTypeBoundary()
            }
            if hasPlace(photo) {
                columnButton(icon: "arrow.right.circle", title: DiscoverFeed.toPlace(isSpot: spot(for: photo) != nil),
                             selected: false, identifier: "discover.place") { openPlace(photo) }
                    .viewTypeBoundary()
            }
            if let url = HomeTileText.shareURL(photo) {
                ShareLink(item: url) {
                    columnLabel(icon: "square.and.arrow.up", title: Labels.Common.share).viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("discover.share")
                .viewTypeBoundary()
            }
        }
    }

    /// 右の列に出すボタンの数（`column` の条件と同じ）。いいねはいつも出る
    private func columnCount(_ photo: Photo) -> Int {
        1 + [wishKey(photo) != nil, hasPlace(photo), HomeTileText.shareURL(photo) != nil].filter { $0 }.count
    }

    private func columnButton(icon: String, title: String, selected: Bool, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) { columnLabel(icon: icon, title: title).viewTypeBoundary() }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier(identifier)
    }

    private func columnLabel(icon: String, title: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: DiscoverColumnMetrics.icon, weight: DiscoverColumnMetrics.weight))
            Text(title)
                .font(JPFont.caption)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Color.white)
        .shadow(color: Color.black.opacity(0.45), radius: 4, x: 0, y: 1)
        .frame(width: DiscoverColumnMetrics.width, height: DiscoverColumnMetrics.height)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func menu(_ photo: Photo) -> some View {
        if let key = wishKey(photo) {
            Button { toggleWish(photo) } label: {
                Label(wishlist.contains(key) ? DiscoverFeed.menuUnwish : DiscoverFeed.menuWish,
                      systemImage: wishlist.contains(key) ? "flag.slash" : "flag")
            }
        }
        if hasPlace(photo) {
            Button { openPlace(photo) } label: {
                Label(spot(for: photo) != nil ? DiscoverFeed.menuSpot : DiscoverFeed.menuPlace,
                      systemImage: "mappin.and.ellipse")
            }
        }
        if let owner = DiscoverFeed.owner(of: photo) {
            Button { open(.person(owner)) } label: {
                Label(DiscoverFeed.menuPerson, systemImage: "person.crop.circle")
            }
        }
        Button { open(.detail(photo.id)) } label: {
            Label(DiscoverFeed.menuDetail, systemImage: "text.bubble")
        }
        if let url = HomeTileText.shareURL(photo) {
            ShareLink(item: url) { Label(DiscoverFeed.menuShare, systemImage: "link") }
        }
        Divider()
        Button { hide(photo) } label: {
            Label(DiscoverFeed.menuHide, systemImage: "eye.slash")
        }
        Button(role: .destructive) { reporting = photo } label: {
            Label(DiscoverFeed.menuReport, systemImage: "exclamationmark.bubble")
        }
    }

    /// 新しい写真が尽きたとき（板 31h）
    private func endPage(_ size: CGSize) -> some View {
        VStack(spacing: JPSpace.m) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(DiscoverFeed.endTitle)
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .multilineTextAlignment(.center)
            Text(arranged.seen.isEmpty ? DiscoverFeed.endNoteNoSeen : DiscoverFeed.endNoteWithSeen)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
            HStack(spacing: JPSpace.s) {
                Button(DiscoverFeed.again) { goTop() }
                    .buttonStyle(DiscoverPillStyle(filled: false))
                    .accessibilityIdentifier("discover.again")
                Button(DiscoverFeed.openList) { onOpenList() }
                    .buttonStyle(DiscoverPillStyle(filled: true))
                    .accessibilityIdentifier("discover.openList")
            }
            .padding(.top, JPSpace.xs)
        }
        .padding(.horizontal, JPSpace.xl)
        .frame(width: size.width, height: size.height)
        .background(WebTheme.background)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("discover.end")
    }

    private func emptyPage(_ size: CGSize) -> some View {
        VStack(spacing: JPSpace.m) {
            Text(DiscoverFeed.emptyTitle)
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
            Button(DiscoverFeed.openList) { onOpenList() }
                .buttonStyle(DiscoverPillStyle(filled: true))
        }
        .frame(width: size.width, height: size.height)
        .accessibilityIdentifier("discover.empty")
    }

    private func loadingPage(_ size: CGSize) -> some View {
        DiscoverFeedBones()
            .frame(width: size.width, height: size.height)
    }

    // MARK: - 行き先

    enum Opened: BoxedPage {
        case spot(slug: String)
        case place(label: String)
        case person(String)
        case detail(String)

        func page(_ input: PageInput) -> some View {
            switch self {
            case .spot(let slug):
                if let spot = input.spots.first(where: { $0.slug == slug }) {
                    OfficialSpotView(spot: spot, spots: input.spots, photos: input.photos, photosKnown: !input.photos.isEmpty)
                }
            case .place(let label):
                if let place = DerivedSpot.place(label, in: input.photos) {
                    SpotDetailView(spot: place, photos: input.photos)
                }
            case .person(let userId):
                UserProfileView(userId: userId)
            case .detail(let photoId):
                if let photo = input.shown.fresh.first(where: { $0.id == photoId })
                    ?? input.shown.seen.first(where: { $0.id == photoId }) {
                    PhotoDetailView(photo: photo, fromPublicFeed: true, context: [photo])
                }
            }
        }
    }

    /// 積んだ画面に渡す中身
    struct PageInput: Equatable {
        var spots: [OfficialSpot]
        var photos: [Photo]
        /// フィードに並べた写真（つなぐと、描き直すたびに1枚ずつ比べることになるので分けて渡す）
        var shown: DiscoverFeed.Arranged
    }

    private var pageInput: PageInput {
        PageInput(spots: spotRows ?? [], photos: photos, shown: arranged)
    }

    private func open(_ page: Opened) {
        opened = .opening(page, over: opened, with: pageInput)
    }

    private func spot(for photo: Photo) -> OfficialSpot? {
        places.spots[photo.id]
    }

    private func destinationOf(_ photo: Photo) -> PhotoTrip.Destination? {
        PhotoTrip.destination(photo: photo, spot: spot(for: photo))
    }

    private func wishKey(_ photo: Photo) -> String? { destinationOf(photo)?.wishKey }

    /// 行き先のボタンを出すか。観光スポットか、頁の建つ撮影地（2枚以上）があるとき
    private func hasPlace(_ photo: Photo) -> Bool {
        places.hasPlace(photo.id)
    }

    private func openPlace(_ photo: Photo) {
        if let spot = spot(for: photo) {
            open(.spot(slug: spot.slug))
        } else if let label = places.openableLabels[photo.id] {
            open(.place(label: label))
        }
    }

    private func placeLabel(_ photo: Photo) -> String {
        spot(for: photo)?.name ?? HomeTileText.place(photo.location)
    }

    private func byline(_ photo: Photo) -> String {
        HomeTileText.byline(author: AuthorName.shown(profile: nil, photoDisplayName: photo.displayName),
                            ago: RelativeTime.ago(photo.createdAt))
    }

    // MARK: - 操作

    private func toggleWish(_ photo: Photo) {
        guard let key = wishKey(photo) else { return }
        Task {
            let outcome = await WishlistSync.toggle(key, store: wishlist, service: environment.savedSpots)
            WishlistSync.tell(outcome, key: key, store: wishlist, service: environment.savedSpots,
                              toasts: toasts, tabMoves: tabMovesReachable)
        }
    }

    /// 表示しない（すぐ外し、知らせの「元に戻す」で同じ所へ戻せる）
    private func hide(_ photo: Photo) {
        let userId = auth.userId
        memory.hide(photo.id, for: userId)
        let before = arranged
        let next = nextId(after: photo.id)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            arranged.fresh.removeAll { $0.id == photo.id }
            arranged.seen.removeAll { $0.id == photo.id }
            if current == photo.id { current = next }
        }
        toasts.show(DiscoverFeed.hiddenNotice, kind: .success, actionTitle: DiscoverFeed.undoHide) {
            memory.unhide(photo.id, for: userId)
            guard auth.userId == userId else { return }
            arranged = before
            current = photo.id
        }
    }

    private func loadSpots() async {
        async let rows = environment.spots.fetchIndexRows()
        async let table = environment.spots.fetchPhotoLinks()
        let (index, photoLinks) = await (rows, table)
        guard !Task.isCancelled else { return }
        spotRows = index
        links = photoLinks
    }

    /// 写真が替わった: 見た印を付け、次の2枚を先に読む（板 31g）
    private func pageChanged(_ id: String?) {
        guard let id, id != Self.endID else { return }
        memory.markSeen([id], for: auth.userId)
        let list = all
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        for ahead in list.dropFirst(index + 1).prefix(DiscoverFeed.prefetchAhead) {
            guard let url = ahead.detailImageURL, prefetched.insert(url).inserted else { continue }
            URLSession.shared.dataTask(with: url).resume()
        }
    }

    private func nextId(after id: String) -> String? {
        let ids = arranged.fresh.map(\.id) + [Self.endID] + arranged.seen.map(\.id)
        guard let index = ids.firstIndex(of: id), index + 1 < ids.count else { return nil }
        return ids[index + 1]
    }

    /// 「ホーム」をもう一度押した: 次の写真へ（頁31 m）
    private func goNext() {
        guard let current, let next = nextId(after: current) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { self.current = next }
    }

    private func goTop() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { current = all.first?.id }
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = DiscoverFeedView
        typealias D = ViewTypeDepth
        return [
            ("DiscoverFeedView.body", V.Body.self),
            ("DiscoverFeedView.content", D.type { (v: V, s: CGSize) in v.content(s, bottom: 0) }),
            ("DiscoverFeedView.page", D.type { (v: V, p: Photo, s: CGSize) in v.page(p, size: s) }),
            ("DiscoverFeedView.landscapeBody", D.type { (v: V, p: Photo, s: CGSize) in v.landscapeBody(p, size: s) }),
            ("DiscoverFeedView.caption", D.type { (v: V, p: Photo) in v.caption(p) }),
            ("DiscoverFeedView.titleRow", D.type { (v: V, p: Photo, t: String) in v.titleRow(p, place: t) }),
            ("DiscoverFeedView.column", D.type { (v: V, p: Photo) in v.column(p) }),
            ("DiscoverFeedView.columnButton", D.type { (v: V, t: String) in v.columnButton(icon: t, title: t, selected: false, identifier: t) {} }),
            ("DiscoverFeedView.columnLabel", D.type { (v: V, t: String) in v.columnLabel(icon: t, title: t) }),
            ("DiscoverFeedView.menu", D.type { (v: V, p: Photo) in v.menu(p) }),
            ("DiscoverFeedView.endPage", D.type { (v: V, s: CGSize) in v.endPage(s) }),
            ("DiscoverFeedView.destination", Opened.Page.self),
        ]
    }
}

/// 発見フィードの写真ごとの行き先（観光スポットと、開ける撮影地）。写真と台帳が届いたときに1回だけ作り、
/// 頁では引くだけにする（2026-12-21 判断: めくるたびに全件を探していた）
struct DiscoverFeedPlaces: Equatable {
    /// 写真 id → 観光スポット（自動の結び → 写真の `spotId` の順。`PhotoTrip.spot` と同じ）
    var spots: [String: OfficialSpot] = [:]
    /// 写真 id → 頁の建つ撮影地の名前（2枚以上・`DerivedSpot.openable`）
    var openableLabels: [String: String] = [:]

    /// 行き先のボタンを出すか
    func hasPlace(_ photoId: String) -> Bool {
        spots[photoId] != nil || openableLabels[photoId] != nil
    }

    /// - Parameters:
    ///   - feed: フィードに並べた写真（引く側）
    ///   - photos: 撮影地の枚数を数える公開の写真の全部
    static func make(feed: [Photo], photos: [Photo], spots: [OfficialSpot]?,
                     links: SpotPhotoLinks?) -> DiscoverFeedPlaces {
        var result = DiscoverFeedPlaces()
        // 台帳は spotId で1回だけ索く（同じ id が2行あれば先の行・`PhotoTrip.spot` と同じ）
        let byId = Dictionary((spots ?? []).map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        // 撮影地の頁が開けるかは、名前ごとに1回だけ数える
        var openable: [String: Bool] = [:]
        for photo in feed {
            if let id = PhotoTrip.normalizedSpotId(links?.spotId(for: photo) ?? photo.spotId), let spot = byId[id] {
                result.spots[photo.id] = spot
            }
            guard let label = photo.location?.trimmingCharacters(in: .whitespaces), !label.isEmpty else { continue }
            let opens: Bool
            if let known = openable[label] {
                opens = known
            } else {
                opens = DerivedSpot.openable(label, in: photos) != nil
                openable[label] = opens
            }
            if opens { result.openableLabels[photo.id] = label }
        }
        return result
    }
}

/// 読み上げの「行きたい」（行き先のある写真だけ）
private struct DiscoverWishAction: ViewModifier {
    let key: String?
    let action: () -> Void

    func body(content: Content) -> some View {
        if key != nil {
            content.accessibilityAction(named: DiscoverFeed.wantToGo, action)
        } else {
            content
        }
    }
}

/// 読み上げの行き先と共有（できる写真だけ。言葉は長押しのメニューと同じ）
private struct DiscoverNamedAction: ViewModifier {
    let enabled: Bool
    let label: String
    let action: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content.accessibilityAction(named: label, action)
        } else {
            content
        }
    }
}

/// 読み上げの「撮った人を見る」（撮った人が分かる写真だけ・2026-12-21）
private struct DiscoverPersonAction: ViewModifier {
    let owner: String?
    let action: (String) -> Void

    func body(content: Content) -> some View {
        if let owner {
            content.accessibilityAction(named: DiscoverFeed.menuPerson) { action(owner) }
        } else {
            content
        }
    }
}

/// 尽きたときのボタン（黒地の上。主は白の塗りに墨、もう一方は白 7% の地）
private struct DiscoverPillStyle: ButtonStyle {
    let filled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(JPFont.bodyEmphasis)
            .foregroundStyle(filled ? WebTheme.accentText : WebTheme.text)
            .padding(.horizontal, JPSpace.l)
            .frame(minHeight: WebTheme.minTapTarget)
            .background(filled ? WebTheme.accentBackground : WebTheme.surface, in: Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// フィードを待つ間の骨組み（写真1枚ぶんの面と、左下の名前と場所）。ホームが写真の一覧を待つ間も同じ物を出す
struct DiscoverFeedBones: View {
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            WebTheme.surface
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 6).fill(WebTheme.surface).frame(width: 180, height: 22)
                RoundedRectangle(cornerRadius: 6).fill(WebTheme.surface).frame(width: 120, height: 14)
            }
            .padding(JPSpace.m)
            .padding(.bottom, JPSpace.xl)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }
}
