import SwiftUI
import UIKit

// 「旅のいま」の「いま」の札（2026-12-22・最高の案「着いたら、いま居る所の案内になる」）。
// 何を出すかの決まりは `TripNowGuide`、どの札を出すかは `TripNow.card`。

// MARK: - 読む

/// 「いま」の札の中身を読む。**次の場所の分も先に読んでおく**——「着いた」を押したらすぐ中身が出て、
/// 着いた所で電波が無くても、見どころは手元にある（`OfficialSpotService.fetchBody` の控え）
@MainActor
final class TripNowGuideModel: ObservableObject {

    /// 読む場所
    struct Target: Equatable {
        let key: String
        let spot: OfficialSpot?
        let place: DerivedSpot.Place?
        /// 端末に保存した旅の作例
        var saved: [SavedFile] = []
    }

    struct SavedFile: Equatable, Sendable {
        let sample: OfflineTripManifest.Sample
        let url: URL
    }

    /// 写真の一覧と、そのうちここで撮られた写真
    private struct Photos: Sendable {
        let every: [Photo]
        let here: [Photo]
    }

    /// 写真の一覧を待つ長さ（秒）。過ぎたら写真の段を出さない（後から入れて、下のカメラのボタンを押し下げない）
    nonisolated static let photoWait = 3.0

    @Published private(set) var guides: [String: TripNowGuide] = [:]
    /// 「もう一度」を押した回数（読み直しの合図）
    @Published private(set) var round = 0
    /// 控えを飛ばして取り直す場所
    private var refreshing: Set<String> = []

    /// いま分かっている中身。まだ読んでいなければ、台帳の行だけ
    func guide(_ target: Target) -> TripNowGuide {
        guides[target.key] ?? TripNowGuide(spot: target.spot, place: target.place)
    }

    func retry(_ key: String) {
        guides[key]?.body = nil
        refreshing.insert(key)
        round += 1
    }

    /// 並びの順に読む（いま居る所が先、次の場所があと）
    func load(_ targets: [Target], offline: Bool, spots: OfficialSpotService,
              gallery: PublicGalleryService, dropped: ModerationSnapshot) async {
        for target in targets {
            await load(target, offline: offline, spots: spots, gallery: gallery, dropped: dropped)
            guard !Task.isCancelled else { return }
        }
    }

    private func load(_ target: Target, offline: Bool, spots: OfficialSpotService,
                      gallery: PublicGalleryService, dropped: ModerationSnapshot) async {
        var guide = guides[target.key] ?? TripNowGuide()
        // 詳細を重ね終えた行は、索引だけの行に戻さない
        if guide.spot?.spotId != target.spot?.spotId || guide.spot?.isIndexOnly != false { guide.spot = target.spot }
        guide.place = target.place
        // 前に読めなかった本文は読み直す。圏外のまま開き直した回は「もう一度」を消さない
        if !offline, guide.body == .failed { guide.body = nil }
        if guide.saved.count != target.saved.count {
            let files = target.saved
            guide.saved = await OffMain.run { Self.samples(files) }
            guard !Task.isCancelled else { return }
        }
        guides[target.key] = guide

        guard let spot = guide.spot else {
            await loadPlace(target.key, guide, gallery: gallery, dropped: dropped)
            return
        }
        let photosCall = Task { await Self.photos(spotId: spot.spotId, spots: spots, gallery: gallery, dropped: dropped) }
        defer { photosCall.cancel() }
        if spot.isIndexOnly {
            let detailed = await spots.withDetails([spot], for: [spot]).first
            guard !Task.isCancelled else { return }
            if let detailed { guide.spot = detailed }
        }
        guide.detailSettled = true
        guides[target.key] = guide

        // 本文は公開済みの観光スポットにしか無い
        var body = SpotBodyFetch.missing
        if !spot.isDraft {
            body = await spots.fetchBody(slug: spot.slug, refresh: refreshing.contains(target.key))
            guard !Task.isCancelled else { return }
        }
        // 本文と写真はそろえて出す（写真が後から入って、カメラのボタンを押し下げない）
        let photos = await photosCall.value
        guard !Task.isCancelled else { return }
        refreshing.remove(target.key)
        guide.body = body
        if let photos {
            guide.photos = photos.here
            guide.everyPhoto = photos.every
        }
        guides[target.key] = guide
    }

    /// 撮影地。写真は渡された行が持っている（公開写真の全部は、開いた先のページの「近くの写真」のため）
    private func loadPlace(_ key: String, _ known: TripNowGuide, gallery: PublicGalleryService, dropped: ModerationSnapshot) async {
        guard let place = known.place else { return }
        var guide = known
        guide.photos = await OffMain.run { GallerySort.popular.apply(dropped.visible(place.photos)) }
        guard !Task.isCancelled else { return }
        guide.detailSettled = true
        guides[key] = guide
        let every = try? await gallery.fetchPhotos()
        guard !Task.isCancelled, let every else { return }
        guide.everyPhoto = await OffMain.run { dropped.visible(every) }
        guard !Task.isCancelled else { return }
        guides[key] = guide
    }

    /// 観光スポットの写真。待ちすぎ・読めなかったら nil
    private static func photos(spotId: String, spots: OfficialSpotService, gallery: PublicGalleryService,
                               dropped: ModerationSnapshot) async -> Photos? {
        await AsyncTimeout.firstWithin(seconds: photoWait) { () async -> Photos? in
            async let linksCall = spots.fetchPhotoLinks()
            guard let all = try? await gallery.fetchPhotos() else { return nil }
            let links = await linksCall
            return await OffMain.run {
                let visible = dropped.visible(all)
                return Photos(every: visible, here: TripNowGuide.linked(visible, spotId: spotId, links: links))
            }
        }
    }

    /// 端末に保存した画像を作例の形にする（大きさは画像から。読めない1枚は除く）
    nonisolated private static func samples(_ files: [SavedFile]) -> [SpotSample] {
        files.compactMap { file in
            guard let size = (try? Data(contentsOf: file.url)).flatMap(UIImage.init(data:))?.size,
                  size.width > 0, size.height > 0 else { return nil }
            return SpotSample.saved(file.sample, file: file.url, width: Double(size.width), height: Double(size.height))
        }
    }
}

/// 画面が出ている間だけ読む（離れたら取り消す）
struct TripNowGuideLoader: ViewModifier {
    @ObservedObject var model: TripNowGuideModel
    let targets: [TripNowGuideModel.Target]
    let offline: Bool

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore

    private struct Key: Equatable {
        let targets: [TripNowGuideModel.Target]
        let offline: Bool
        let round: Int
    }

    func body(content: Content) -> some View {
        content.task(id: Key(targets: targets, offline: offline, round: model.round)) {
            await model.load(targets, offline: offline, spots: environment.spots, gallery: environment.gallery,
                             dropped: hidden.snapshot)
        }
    }
}

// MARK: - 撮る

/// 「ここの写真を重ねて撮る」から投稿まで（流れは観光スポットのページと同じ・`OfficialSpotView.samplesSection`）。
/// 行き先は**開いたときの場所**を持つ（撮っている間に札が替わっても、別の場所の投稿にしない）
@MainActor
final class TripNowCamera: ObservableObject {
    let launcher = ComposeGuideLauncher()
    @Published fileprivate(set) var name: String?
    @Published fileprivate(set) var lightPlace: ComposeLight.Place?
    @Published fileprivate var showUpload = false
    fileprivate var target: UploadSpotTarget?
    /// 「投稿する」を押した1枚
    fileprivate var pending: CameraCapture?

    func open(_ stop: TripNow.Stop, guide: TripNowGuide, samples: [SpotSample]) {
        name = stop.name
        lightPlace = stop.coords.flatMap {
            ComposeLight.place(lat: $0.lat, lng: $0.lng, timeZone: guide.spot?.timeZone ?? guide.body?.body?.timeZone,
                               country: guide.spot?.region?.country)
        }
        target = TripNowGuide.spotId(key: stop.key).map { UploadSpotTarget(spotId: $0, name: stop.name, coords: stop.coords) }
        launcher.open(make: { ComposeGuide.Launch(sample: nil, samples: samples) })
    }
}

struct TripNowCameraPresenter: ViewModifier {
    @ObservedObject var camera: TripNowCamera

    func body(content: Content) -> some View {
        content
            .composeGuidePresenter(camera.launcher, spotName: camera.name, lightPlace: camera.lightPlace,
                                   onPost: { capture in camera.pending = capture },
                                   onDismiss: { if SpotComposePost.opensUpload(camera.pending) { camera.showUpload = true } })
            .sheet(isPresented: $camera.showUpload, onDismiss: {
                // 撮った1枚は次の投稿に持ち越さない
                camera.pending = nil
                TabRouter.shared.postSheetClosed()
            }) {
                NavigationStack {
                    UploadView(spot: camera.target, initialCapture: camera.pending,
                               onSaved: { TabRouter.shared.notePosted($0) })
                }
            }
    }
}

// MARK: - めくる

/// 札をめくる向き（横に回して消し、反対から回して出す）
struct TripNowFlip: ViewModifier {
    let degrees: Double

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(degrees), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .opacity(degrees == 0 ? 1 : 0)
    }

    /// 札の替わり方。動きを減らす設定では濃さだけで静かに替える
    @MainActor
    static func transition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: TripNowFlip(degrees: -80), identity: TripNowFlip(degrees: 0))
                .animation(.easeOut(duration: 0.24).delay(0.16)),
            removal: .modifier(active: TripNowFlip(degrees: 80), identity: TripNowFlip(degrees: 0))
                .animation(.easeIn(duration: 0.16)))
    }
}

// MARK: - 札

/// いま居る所の案内（模型 Trv4New、Mr3New）: 写真と名前、見どころ、ここで撮られた写真、見どころを聞く、カメラ
struct TripNowHereCard: View {
    let stop: TripNow.Stop
    let kind: TripNowGuide.Kind
    let guide: TripNowGuide
    /// 「近くの観光スポット」を引く索引（開いた先のページへ渡す）
    let index: [OfficialSpot]
    /// 端末に保存した旅の、この場所（台帳の行が無いときの行き先）
    let manifest: OfflineTripManifest?
    let ymd: String
    let offline: Bool
    let retry: () -> Void
    let shoot: ([SpotSample]) -> Void

    /// 写真の高さ（模型の 190）
    nonisolated static let heroHeight: CGFloat = 190
    /// 「見どころを聞く」の画面の印（下の帯は `TripNowView`）
    nonisolated static let talkScreen = "tripNow"
    /// 写真3枚の縦横比（模型の 106×84）
    nonisolated static let stripAspect: CGFloat = 1.26

    var body: some View {
        let hero = guide.hero(kind, offline: offline)
        VStack(alignment: .leading, spacing: 0) {
            placeLink(hero)
            credit(hero)
            VStack(alignment: .leading, spacing: JPSpace.s) {
                tips
                strip
                SpotTalkButton(owner: SpotTalkReader.Owner(screen: Self.talkScreen, place: stop.key), source: guide.talk(kind),
                               loading: guide.tips(kind, offline: offline) == .loading, look: .pill)
                cameraButton(onPhoto: hero != .none)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.top, JPSpace.s)
            .padding(.bottom, JPSpace.m)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .jpCardFace()
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripNow.here")
    }

    // MARK: 写真と名前

    private var savedStop: (day: OfflineTripManifest.Day, stop: OfflineTripManifest.Stop)? {
        manifest?.stop(key: stop.key, ymd: ymd)
    }

    /// 写真か名前を押すと、その場所のページ。開ける先が無い間は押せない札のまま
    @ViewBuilder
    private func placeLink(_ hero: TripNowGuide.Hero) -> some View {
        if guide.spot != nil || guide.place != nil || savedStop != nil {
            NavigationLink { destination } label: { face(hero, opens: true) }
                .buttonStyle(.plain)
                .accessibilityLabel(TripNow.spokenHere(stop.name))
                .accessibilityHint(kind == .spot ? L("観光スポットのページを開きます", "Opens the spot page")
                                                 : L("撮影地のページを開きます", "Opens the place page"))
                .accessibilityIdentifier("tripNow.here.open")
        } else {
            face(hero, opens: false)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(TripNow.spokenHere(stop.name))
        }
    }

    @ViewBuilder
    private var destination: some View {
        if let spot = guide.spot {
            OfficialSpotView(spot: spot, spots: index, photos: guide.everyPhoto ?? [], photosKnown: guide.everyPhoto != nil)
        } else if let place = guide.place {
            SpotDetailView(spot: place, photos: guide.everyPhoto ?? place.photos)
        } else if let manifest, let savedStop {
            OfflineSpotView(manifest: manifest, stop: savedStop.stop, day: savedStop.day)
        }
    }

    /// 写真の上は白、写真が無い黒地の上は真鍮の眉
    @ViewBuilder
    private func face(_ hero: TripNowGuide.Hero, opens: Bool) -> some View {
        let onPhoto = hero != .none
        HStack(alignment: .bottom, spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                if onPhoto {
                    Text(TripNow.hereLabel)
                        .font(JPFont.caption.weight(.semibold))
                } else {
                    Text(eyebrow: TripNow.hereLabel)
                        .jpEyebrow()
                        .foregroundStyle(WebTheme.accent)
                }
                Text(stop.name)
                    .font(JPFont.cardTitle)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(WebTheme.foreground)
        .shadow(color: Color.black.opacity(onPhoto ? 0.6 : 0), radius: 7, x: 0, y: 2)
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.m)
        .padding(.bottom, onPhoto ? JPSpace.s : 0)
        .frame(maxWidth: .infinity, minHeight: onPhoto ? Self.heroHeight : WebTheme.minTapTarget, alignment: .bottomLeading)
        .background { if onPhoto { heroImage(hero) } }
        .clipped()
        .contentShape(Rectangle())
    }

    private func heroImage(_ hero: TripNowGuide.Hero) -> some View {
        ZStack {
            WebTheme.surface4
            switch hero {
            case .ledger(let photo): RemoteImage(url: photo.url)
            case .sample(let sample):
                if sample.src.isFileURL { OfflineStoredImage(url: sample.src) } else { RemoteImage(url: sample.src) }
            case .photo(let photo):
                DownsampledRemoteImage(url: photo.detailImageURL, contentMode: .fill,
                                       aspectRatio: photo.aspectRatio.map { CGFloat($0) }, alignment: photo.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
            case .pending, .none: Color.clear
            }
            // 名前を写真から切り離す（模型: 40% の位置から黒 75% へ）
            LinearGradient(stops: [.init(color: .black.opacity(0), location: 0.4), .init(color: .black.opacity(0.75), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    /// 出典。**写真と必ず一緒に出す**（CC BY・CC BY-SA の条件）
    @ViewBuilder
    private func credit(_ hero: TripNowGuide.Hero) -> some View {
        switch hero {
        case .ledger(let photo): creditLine(photo.compactCredit, spoken: photo.credit, links: photo.creditLinks)
        case .sample(let sample): creditLine(sample.credit, spoken: sample.credit, links: sample.creditLinks)
        case .photo(let photo):
            if let name = photo.displayName?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                let line = L("写真: \(name)", "Photo: \(name)")
                creditLine(line, spoken: line, links: [])
            }
        case .pending, .none: EmptyView()
        }
    }

    private func creditLine(_ text: String, spoken: String, links: [CreditLink]) -> some View {
        CreditLinksMenu(links: links, accessibilityLabel: spoken, alignment: .leading) {
            Text(text)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, JPSpace.m)
        // 押せる出典は当たりが 44 あるので、字だけの出典にだけ上の間を足す
        .padding(.top, links.isEmpty ? JPSpace.xs : 0)
    }

    // MARK: 見どころ

    @ViewBuilder
    private var tips: some View {
        switch guide.tips(kind, offline: offline) {
        case .loading: tipsBone
        case .lines(let lines):
            VStack(alignment: .leading, spacing: Self.tipGap) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        case .failed:
            JPStateBand(kind: .partial, title: L("見どころを読み込めませんでした", "Couldn't load the highlights"),
                        actionIdentifier: "tripNow.here.retry", action: retry)
        case .none: EmptyView()
        }
    }

    nonisolated static let tipGap: CGFloat = 6

    /// 見どころと同じ行数、同じ高さの灰（字の大きさの設定に合わせて伸びる）
    private var tipsBone: some View {
        VStack(alignment: .leading, spacing: Self.tipGap) {
            ForEach(0..<TripNowGuide.tipLimit, id: \.self) { _ in
                Text(verbatim: " ")
                    .font(JPFont.body)
                    .frame(maxWidth: .infinity)
                    .overlay { RoundedRectangle(cornerRadius: JPRadius.xs).fill(WebTheme.surface4).padding(.vertical, 3) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    // MARK: ここで撮られた写真

    @ViewBuilder
    private var strip: some View {
        let photos = guide.strip(kind, offline: offline)
        if !photos.isEmpty {
            HStack(spacing: Self.tipGap) {
                ForEach(photos) { photo in
                    NavigationLink {
                        PhotoDetailView(photo: photo, context: guide.photos)
                    } label: {
                        PhotoFrame(photo: photo, aspect: Self.stripAspect, corner: JPRadius.s)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PhotoSpoken.label(photo))
                    .accessibilityIdentifier("tripNow.here.photo")
                }
                // 3枚に満たないときも、1枚の大きさは変えない
                ForEach(photos.count..<max(photos.count, TripNowGuide.stripLimit), id: \.self) { _ in
                    Color.clear.aspectRatio(Self.stripAspect, contentMode: .fit)
                }
            }
        }
    }

    // MARK: カメラ

    /// 写真のある札の主ボタンは白、写真の無い札は真鍮（`JPPillStyle.main`）
    @ViewBuilder
    private func cameraButton(onPhoto: Bool) -> some View {
        let camera = guide.camera(kind, offline: offline)
        switch camera {
        case .none: EmptyView()
        case .loading:
            Capsule().fill(WebTheme.surface4)
                .frame(height: JPHeight.primaryButton)
                .accessibilityHidden(true)
        case .overlay, .composition:
            Button { shoot(camera.samples) } label: {
                Label(camera.title, systemImage: "camera.viewfinder")
                    .jpPillButton(.main(onPhoto: onPhoto))
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("カメラを開きます", "Opens the camera"))
            .accessibilityIdentifier("tripNow.here.camera")
        }
    }
}
