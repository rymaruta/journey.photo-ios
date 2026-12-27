import SwiftUI
import MapKit

/// 台帳の撮影スポット（モック13）。
///
/// `SpotDetailView` が**撮影地の集まり**（写真から導く・モック5）を出すのに
/// 対して、こちらは Web の台帳 `content/spots.json` から落ちてきた索引の
/// 1件（`OfficialSpot`）を出す。写真との紐付けは `Photo.spotId` だけで、
/// 今日その写真は0枚——**全節が写真に依存する `SpotDetailView` を広げずに**
/// 別の画面にした。
///
/// 🔴 **下書きを「公式」と名乗らない。** 小見出しと帯で最初にそう言う
/// （`SpotScreen.eyebrow` / `reviewNotice`）。
///
/// **本文（2026-09-27）**: 公開済みの場所だけ、Web が配る本文
/// （`/app/data/spots/<slug>.json`・`SpotBody`）を取りに行き、「この場所の魅力」
/// 「撮影ガイド」の節と、確かめた印の1行（人の確認か、AI 照合の出典）を出す。
/// 印の無い本文は読まない。取れない間（まだ本番に無い・圏外）は節を出さないだけ。
/// アクセス・駐車場・注意点は出さない（確認者つきの出典が要る項目）。
///
/// 並び（板 13・2026-09-27 owner「写真が主役」）: 地図 → 小見出し → 名前 →
/// 地域と枚数 → 帯 → 行動3つ → 概要 → **写真がある場所はこの場所の写真** →
/// 本文の節 → **写真が0枚の場所は「まだありません」** → 近くの撮影スポット → 印の1行。
///
/// **作例（2026-10-03）**: 本文の `samples`（Wikimedia Commons の写真・`SpotSample`）を
/// 「この場所の魅力」と「撮影ガイド」の間に出す（Web の `SpotGuideClient` と同じ位置）。
struct OfficialSpotView: View {

    let spot: OfficialSpot
    /// 「近くの撮影スポット」を引く索引。呼び出し側が持っている一覧をそのまま渡す
    let spots: [OfficialSpot]
    /// 「この場所の写真」を引く公開写真。`spotId` で紐づいたものだけ数える
    let photos: [Photo]
    /// `photos` が公開写真の全部か。**false なら「この場所の写真（0）まだありません」を言わない**
    /// ——写真の一覧を持たない画面（ストーリーの撮影地から開いたとき）が空を渡すと、
    /// 紐づいた写真があっても「まだありません」と事実と違うことを言っていた。
    /// 既定値は置かない（渡し忘れた入口が、読み込みの途中で「まだありません」と言っていた・2026-12-27）
    let photosKnown: Bool
    /// 旅行プランの日程から開いたときの、その旅の日。「おすすめの時間」の節をこの日で始める（`SpotLight.startOffset`）
    var planDay: SpotLight.PlanDay? = nil

    @EnvironmentObject private var wishlist: WishlistStore
    @ToastSender private var toasts
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    /// 受信箱（送る前に送れない相手を見分ける・`DMSpotShare.unreachablePeers`）
    @EnvironmentObject private var messages: DMInboxStore
    /// 「送る」シート（1.1.83・資料「SNS をもっと SNS に」⑤）。送る相手の顔はシートを開いてから読む
    @State private var showSendSheet = false
    @State private var sendFaces: [FollowUser] = []
    @State private var sendFacesLoaded = false
    @State private var sendFacesLoading = false
    @State private var sendingTo: String?
    /// 送れなかった1通の鍵（`DMPhotoSend.Keys`）
    @State private var sendKeys = DMPhotoSend.Keys()
    /// 下の札へ移れる所か（ストーリーの上では移れない）。知らせの「見る」を付けるかを決める
    @Environment(\.tabMovesReachable) private var tabMovesReachable
    /// 渡された写真は開いた時点の写しなので、ブロック／通報をここで反映する。
    /// **見ている最中には絞らない**（`FavoritesView` の `photos` の注記）——
    /// 押した元の `NavigationLink` が消えると、開いている詳細がその場で閉じ、
    /// 通報の「受け付けました」も見えない。戻ってきたとき（`onAppear`）に絞る
    @EnvironmentObject private var hidden: ModerationStore
    @State private var dropped = ModerationSnapshot()
    /// 戻るスワイプ途中の `onAppear` で写真の格子を消さない印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?

    @State private var camera: MapCameraPosition = .automatic
    /// 本文を取りに行った結果（公開済みの場所だけ取りに行く）。nil は読んでいる最中。
    /// 2026-12-21 判断: 読む間は本文の節の高さの骨組み、読めなかった回は「もう一度」の帯を出す
    /// （本文が後から入って下が跳ね、読めないと黙って消えていた）。無い（404）回は今までどおり何も出さない
    @State private var bodyFetch: SpotBodyFetch?
    /// 「前に読み込んだ内容です」を出した場所。断りが消えても行の高さは残す（読んでいる文を動かさない）
    @State private var previousNoteSlug: String?
    /// 「もう一度」を押した回数（本文を取る `.task` を走り直させる）
    @State private var bodyRetry = 0
    /// 取れた本文。無い・読めない・読んでいる最中は nil
    private var spotBody: SpotBody? { bodyFetch?.body }
    /// 「旅行プランに入れる」のシート（2026-11-10 札 #521）
    @State private var tripAdd: TripAddTarget?
    /// 詳細を重ねた行（分けた置き場の索引だけの行で開いたとき・2026-10-07）。取れなければ nil のまま
    @State private var detailed: OfficialSpot?
    /// 詳細を待つのをやめた行（`SpotScreen.hero`）。行が替わったら効かないように、行の印で持つ
    @State private var detailGaveUp: String?
    /// 読み込めなかった作例（出典のページで覚える）。その1枚を出典ごと隠す
    @State private var brokenSamples: Set<URL> = []
    /// 「作例を重ねて撮る」の撮る画面（2026-10-17 から全員無料。Pro もログインも確かめない）
    /// （流れは投稿のシートの入口と同じ部品・`ComposeGuideLauncher`・2026-10-10）
    @StateObject private var composeLauncher = ComposeGuideLauncher()
    /// 「このスポットの写真を投稿」から開く投稿画面
    @State private var showUpload = false
    /// 「作例を重ねて撮る」で撮って「投稿」を押した1枚。撮る画面を閉じきったら投稿画面に入れて開く
    @State private var pendingCapture: CameraCapture?
    /// この画面から投稿した（写真の一覧は開いた時点の写しなので、すぐには並ばない）
    @State private var postedHere = false
    /// 投稿の画面を開いたとき、写真が0枚と読めていたか（札 #710 の案7・投稿のあとの「最初の1枚になりました」）
    @State private var firstAtOpen = false
    /// 「光の時刻」で自分で送った日（今日から何日ずらしたか・その土地の暦）。送る前は nil
    @State private var pickedLightOffset: Int?
    /// 「光の時刻」で見ている日。送る前は、旅行プランの日程から開いたならその旅の日、それ以外は今日
    private var lightOffset: Int {
        pickedLightOffset ?? SpotLight.startOffset(for: planDay, country: shown.region?.country,
                                                   timeZone: shown.timeZone ?? spotBody?.timeZone, now: StoreDemo.lightNow(Date()))
    }
    /// 「経路」から開く画面
    @State private var route: SpotRouteRequest?
    /// 今いる場所（頁40 案2「着く頃の光」）。**許可を尋ねない**——もう許されている人だけ km 級で1回取る（`locateIfAllowed`）
    @StateObject private var location = CurrentLocation()
    /// 今いる場所からの車の所要時間（秒）。取れなければ nil で、「経路」の下の字も帯の下の行も出さない（`SpotArrival`）
    @State private var driveSeconds: Int?
    /// 聞き終えた（取れた・取れなかった）。聞いている間だけ骨組みを出す（`drivePending`）
    @State private var driveSettled = false
    /// 文字サイズ。アクセシビリティの大きさでは「光の時刻」の行を縦に積む
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 写真・概要・下書きの日付を出す行。**索引だけの行で開いたら、詳細を重ねたもの**（`SpotDetailNeeds`）
    private var shown: OfficialSpot { detailed?.spotId == spot.spotId ? detailed! : spot }

    /// 自動の結びの表（`spot-photo-links.json`・2026-10-31 #425）。読み終えるまで空（`spotId` だけ）
    @State private var photoLinks = SpotPhotoLinks.empty
    /// 上の表が届いたか。届くまで枚数と「最初の1枚」を言わない（`SpotPhotosStage`・2026-12-27 札 #1099）
    @State private var linksState = SpotPhotosStage.Links.waiting
    /// 表の「もう一度」を押した回数
    @State private var linksRetry = 0
    /// 「もう一度」の答えを待っている（帯のボタンを止める。骨組みには戻さない）
    @State private var linksRetrying = false
    /// 置き場所を決める時（`SpotPhotosStage.settleSeconds`）を過ぎたか
    @State private var photosSettled = false
    /// 写真の段の置き場所。一度決めたら、この画面を開いている間は動かさない
    @State private var photosPlace: SpotPhotosStage.Place?
    /// みんなの「行きたい」（今月の数が10以上のときだけ・2026-11-11 撮影スポットを払うの②）
    @State private var wantEntry: SpotWants.Entry?
    /// 写真の詳細で外した・戻したときに上がる（開いたままのこの頁も読み直す）
    @ObservedObject private var linkRevision = SpotLinkRevision.shared

    /// この撮影スポットの写真: **本人が選んだ `spotId`、無ければ自動の結び**（外した写真は入れない・
    /// `SpotPhotoLinks`・Web の `photosLinkedTo`）。撮影地の文字列そのものでは当てない
    private var linked: [Photo] { linkedPhotos.photos }

    /// 自動で結んだ写真を含むか（節の見出しの下に断る・Web の `autoNote`）
    private var linkedHasAuto: Bool { linkedPhotos.hasAuto }

    /// 表が読めるまでの、並びそうな写真（場所を先に取るためだけに使う・`SpotPhotoLinks.expected`）
    private var expectedPhotos: LinkedPhotos {
        guard linksState != .read else { return LinkedPhotos([]) }
        let key = LinkedKey(photos: photos, spotId: spot.spotId, links: photoLinks, dropped: dropped)
        return expectedMemo.value(for: key) {
            LinkedPhotos(dropped.visible(SpotPhotoLinks.expected(photos, for: spot)))
        }
    }

    /// 写真の段の状態と置き場所
    private var photosStage: SpotPhotosStage {
        SpotPhotosStage(photosKnown: photosKnown, links: linksState, shown: linked.count,
                        expected: expectedPhotos.photos.count, pinned: photosPlace)
    }

    /// 写真の段の、決めておく置き場所（`SpotPhotosStage.pin`）
    private var pinnedPhotosPlace: SpotPhotosStage.Place? {
        SpotPhotosStage.pin(photosPlace, current: photosStage.place, hasList: photosKnown && !photos.isEmpty,
                            links: linksState, settled: photosSettled)
    }

    /// 高さだけを取っておく写真。表を待つ間と、読めなかったあとに枠を残す回だけ
    private var reservedPhotos: LinkedPhotos {
        photosStage.phase == .waiting || keepsPhotoFrame ? expectedPhotos : LinkedPhotos([])
    }

    /// 「撮影に向く時間帯」の札で、高さだけ取っておく棒。写真の一覧が遅れて届いた回（写真の段が本文の下に決まった回）は、
    /// もう読んでいる本文を途中で下げないように取らない
    private var expectedShotHours: SpotShotHours.Hours? {
        photosStage.place == .aboveBody ? SpotShotHours.hours(reservedPhotos.photos) : nil
    }

    private var nearby: [(spot: OfficialSpot, km: Double)] {
        let key = NearbyKey(spot: spot, spots: spots)
        return nearbyMemo.value(for: key) { OfficialSpotIndex.nearby(spot, in: spots) }
    }

    /// 2026-12-14 軽量化・札 #899: この観光スポットの写真と、近くの観光スポットは、入力が変わったときだけ作り直す。
    /// 前は描き直すたびに、写真の結びを十数回、近くの観光スポット（索引の全部との距離と並べ替え）を毎回作っていた。
    /// 格子のマスごとの前後の写真でも作り直していた。初めて描くときにその場で作るので、中身は前と同じ
    @State private var linkedMemo = DerivedMemo<LinkedKey, LinkedPhotos>()
    @State private var expectedMemo = DerivedMemo<LinkedKey, LinkedPhotos>()
    @State private var nearbyMemo = DerivedMemo<NearbyKey, [(spot: OfficialSpot, km: Double)]>()

    struct LinkedKey: Equatable {
        let photos: [Photo]
        let spotId: String
        let links: SpotPhotoLinks
        let dropped: ModerationSnapshot
    }

    struct NearbyKey: Equatable {
        let spot: OfficialSpot
        let spots: [OfficialSpot]
    }

    /// この観光スポットの写真と、自動で結んだ写真を含むか
    struct LinkedPhotos {
        let photos: [Photo]
        let hasAuto: Bool

        init(_ photos: [Photo]) {
            self.photos = photos
            hasAuto = photos.contains { SpotAutoLink.explicitSpotId($0) == nil }
        }
    }

    /// 上の `linked` の中身（落とした人の写真は除く）。入力が同じなら前の答えを返す
    private var linkedPhotos: LinkedPhotos {
        let key = LinkedKey(photos: photos, spotId: spot.spotId, links: photoLinks, dropped: dropped)
        return linkedMemo.value(for: key) {
            LinkedPhotos(dropped.visible(SpotPhotoLinks.photos(photos, linkedTo: spot.spotId, links: photoLinks)))
        }
    }

    /// 「行きたい」の鍵。**撮影地の鍵と混ぜない**（`SavedSpotKey`）
    private var wishKey: String { SavedSpotKey.official(spot.slug) }

    /// 配る文に入れる地図のリンク。**座標があるときだけ**（`SpotScreen`）。
    /// 頁の「地図で見る」はアプリの中の地図（`OfficialSpotMapView`）で、このリンクは開かない
    private var mapURL: URL? { SpotScreen.mapURL(name: spot.name, coords: spot.coords) }

    /// 配る文。**公開済みのスポットはサイトのページ（`/spots/<slug>`）も入れる**
    /// （Web の本番に `app/spots/[slug]` がある）。下書きはページが無いので入れない
    private var shareText: String {
        SpotScreen.shareText(name: spot.name, region: spot.regionLabel, mapURL: mapURL,
                             pageURL: SpotScreen.pageURL(slug: spot.slug, isDraft: spot.isDraft,
                                                         siteBase: AppConfig.siteBaseURL))
    }

    /// 「見どころを聞く」の持ち主（2026-12-22）。場所ごとに分ける（近くの観光スポットのページを重ねて開ける）
    private var talkOwner: SpotTalkReader.Owner { SpotTalkReader.Owner(screen: "spot.\(spot.slug)", place: spot.slug) }

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（札 #1068。写真の詳細と同じ形）。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    var body: some View {
        page
            .viewTypeBoundary()
            .safeAreaInset(edge: .bottom, spacing: 0) { SpotTalkBand(screen: talkOwner.screen) }
            .modifier(SpotTalkScreen())
    }

    /// 頁の中身（いちばん内側の段）
    private var pageScroll: some View {
        ScrollView {
            // v2（2026-10-14）: 間は 20 で一つにそろえる（板 SpotDetail は頭の段 12・節の間 32。
            // 下書きの帯・説明の帯が節の間に挟まるので、一つの値にした）
            VStack(alignment: .leading, spacing: JPSpace.l) {
                // 写真があれば写真を主役に（板 SpotDetail の 460pt・題は写真の下端に白で）。
                // 無ければ地図と、その下の黒地に題（板 SpotLanding C・眉は真鍮）
                switch SpotScreen.hero(shown, detailGaveUp: detailGaveUp == spot.spotId) {
                case .photo:
                    if let photo = shown.photo { heroPhoto(photo).viewTypeBoundary() }
                case .waiting:
                    heroWaiting.viewTypeBoundary()
                case .map:
                    heroMap.viewTypeBoundary()
                    header(onPhoto: false).viewTypeBoundary()
                }
                if let notice = SpotScreen.reviewNotice(review: spot.isDraft, draftedAt: shown.draftedAt) {
                    draftNotice(notice).viewTypeBoundary()
                }
                actions.viewTypeBoundary()
                // 撮影に向く時間帯（案6・板 15g）: 今日の日の出・夕焼け・日の入りと、写真が多く撮られた時間の棒
                // 2026-12-16（頁29 案1）: 帯を作れる日は、3つの時刻の代わりに1日の光の帯
                SpotGoldenCard(light: goldenLight, hours: shotHours, expectedHours: expectedShotHours,
                               hoursUnread: photosStage.phase == .unread,
                               band: dayBand, travelSeconds: driveSeconds, travelPending: drivePending)
                // 「この観光スポットから、次の一枚へ（見つける → 行く → 撮る → 残す）」の説明の帯は消した
                // （2026-11-23 判断: CLAUDE.md「見れば分かる・説明文に頼らない」。押せない説明の行で、各段は
                // この頁の本物の操作——経路・作例を重ねて撮る・投稿する——が担う。板 SpotDetail にも無い）
                summary
                // **写真が主役。** 写真がある場所は本文より先に出す（表を待つ間は、並びそうな写真があれば場所を取る）
                if photosStage.place == .aboveBody { spotPhotos.viewTypeBoundary() }
                // 光の時刻（計算値・写真が無くても出せる）→ 本文の節。ひとつの並びの上限を越えないようまとめる
                Group {
                    lightSection.viewTypeBoundary()
                    bodySections
                }
                // 写真が0枚の場所は、本文の後に「まだありません」（1画面目を空にしない）
                // 下の3つはまとめる（ひとつの並びに置ける数の上限を越えないように）
                Group {
                    if photosStage.place == .belowBody { spotPhotos.viewTypeBoundary() }
                    nearbySpots.viewTypeBoundary()
                    countrySpots.viewTypeBoundary()
                    checkLine
                }
            }
            .padding(.bottom, 32)
        }
    }

    /// 出入りと読み込みの段
    private var pageLoads: some View {
        pageScroll
        .viewTypeBoundary()
        .onAppear {
            switch front.appear() {
            case .first:
                landOfficialFront()
            case .returning:
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landOfficialFront()
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            front.disappear()
        }
        // 下書き→公開に差し替わったら取り直す（slug だけだと走り直さない）
        .task(id: "\(spot.slug)|\(spot.isDraft)") {
            // 探すの「最近見た観光スポット」に覚える（端末の中だけ・下書きは覚えない・札 #797）
            if !spot.isDraft { RecentSpotsStore().remember(spot.slug, userId: auth.userId) }
            brokenSamples = []
        }
        // 本文。「もう一度」で走り直す（そのときは控えを飛ばして取り直す）
        .task(id: "body|\(spot.slug)|\(spot.isDraft)|\(bodyRetry)") {
            // 下書きは取りに行かない（本文は公開済みの場所にしか無い）
            guard !spot.isDraft else {
                bodyFetch = .missing
                return
            }
            let fetched = await environment.spots.fetchBody(slug: spot.slug, refresh: bodyRetry > 0)
            guard !Task.isCancelled else { return }
            if fetched.showsPreviousNote { previousNoteSlug = spot.slug }
            bodyFetch = fetched
            // 前の本文を先に出した回は、続けている通信の答えに替えて断りを消す。下げた頁なら前の本文も下げる
            guard case .previous = fetched, let latest = await environment.spots.finishedBody(slug: spot.slug),
                  !Task.isCancelled else { return }
            bodyFetch = latest
        }
        // 自動の結びの表（2026-10-31 #425）。索引と同じ口で控えがあれば通信しない。
        // 写真の詳細で外した・戻したら（`SpotLinkRevision`）読み直し、端末に重ねた分をすぐ映す
        .task(id: "wants|\(spot.slug)") {
            // 下書きには出さない（公開した撮影スポットだけを数える）
            guard !spot.isDraft else { wantEntry = nil; return }
            wantEntry = await environment.spotWants.file()?.entry(slug: spot.slug)
        }
        // 着く頃の光（頁40 案2）: 頁を開いたら、許可がある人だけ位置を1回取り、取れたら車の所要時間を1回聞く。
        // 頁を離れたら取り消す（`.task` が止める）。スポットや位置が変わったときだけ聞き直す
        .task(id: driveTaskKey) { await loadDriveTime() }
        .task(id: "links|\(spot.spotId)|\(linkRevision.value)|\(linksRetry)") {
            let links = await environment.spots.readPhotoLinks(retry: linksRetry > 0)
            guard !Task.isCancelled else { return }
            let next = linksState.next(answer: links.isKnown, waited: 0)
            // 読み直せなかった回は、前に読めた表に、この端末で外した・戻した分だけを重ねる
            photoLinks = !links.isKnown && next == .read ? photoLinks.with(links.table.overrides) : links.table
            linksState = next
            linksRetrying = false
        }
        // 骨組みが見え始める時に、置き場所を決める
        .task(id: "photosSettle|\(spot.spotId)") {
            try? await Task.sleep(for: .seconds(SpotPhotosStage.settleSeconds))
            guard !Task.isCancelled else { return }
            photosSettled = true
        }
        // 上の `.task` は始めた時の `photos` を持ち続けるので、決めるのは描き直した値で行う（遅れて届いた一覧を見落とさない）
        .onChange(of: pinnedPhotosPlace) { _, place in photosPlace = place }
        // 上限を過ぎたら待つのをやめる（届けば写真に替わる）。「もう一度」のボタンも同じ長さで押せるように戻す
        .task(id: "linksWait|\(spot.spotId)|\(linksRetry)") {
            try? await Task.sleep(for: .seconds(SpotPhotosStage.waitSeconds))
            guard !Task.isCancelled else { return }
            linksState = linksState.next(answer: nil, waited: SpotPhotosStage.waitSeconds)
            linksRetrying = false
        }
        // 索引だけの行で開いたら、その区分の詳細（写真・概要）を重ねる（分けた置き場・2026-10-07）
        .task(id: "\(spot.spotId)|\(spot.isIndexOnly)") {
            guard spot.isIndexOnly else { return }
            let merged = await environment.spots.withDetails([spot], for: [spot]).first
            guard !Task.isCancelled else { return }
            guard let merged, !merged.isIndexOnly else {
                detailGaveUp = spot.spotId
                return
            }
            detailed = merged
        }
        // 写真の住所を待つ上限。届いた後に過ぎても、写真があれば写真のまま（`SpotScreen.hero`）
        .task(id: "heroWait|\(spot.spotId)|\(spot.isIndexOnly)") {
            guard spot.isIndexOnly else { return }
            try? await Task.sleep(for: .seconds(SpotScreen.heroWaitSeconds))
            guard !Task.isCancelled else { return }
            detailGaveUp = spot.spotId
        }
    }

    /// 見出しのバーとシートの段
    private var page: some View {
        pageLoads
        .viewTypeBoundary()
        // 作例の並びと始める番号は開いた時点のもの（`ComposeGuide.Launch` の注記）。
        // 撮った1枚は「投稿」でこのスポットの投稿へ進める（2026-10-14・写真から次の旅へ）。
        // 撮る画面を**閉じきってから**投稿画面を開く（`RootView` の作例なしの入口と同じ順）。
        // 作例の節ではなく頁に付ける: 撮っている間に本文が替わり作例の節が無くなっても、撮る画面を閉じない（2026-12-26）
        .composeGuidePresenter(composeLauncher, spotName: spot.name, lightPlace: composeLightPlace,
                               onPost: { capture in pendingCapture = capture },
                               onDismiss: { if SpotComposePost.opensUpload(pendingCapture) { showUpload = true } })
        .webScreen()
        .navigationTitle(spot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // 1.1.83（資料⑤・2026-11-12）: 頁のある撮影スポットは、写真と同じ「送る」シートへ（DM の顔＋リンク＋ほかのアプリ）。
                // 頁の無い下書きは今までどおり iPhone の共有シートだけ（開けないリンクを DM に送らない）
                Group {
                    if spotPageURL != nil {
                        Button { Task { await openSendSheet() } } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: shareText) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .webToolbarIcon()
                // 絵だけのボタン。名前を明示する（OS 任せにすると版によって読まれ方が揺れる）
                .accessibilityLabel(Labels.Common.share)
                // シェアは頁にこの1つだけ（2026-10-11・`SpotScreen.officialActions`）
                .accessibilityIdentifier("spot.official.share")
            }
        }
        .accessibilityIdentifier("spot.official")
        .sheet(isPresented: $showSendSheet) {
            // 送れなかった知らせをシートの上に出す（写真の詳細の「送る」と同じ形）
            sendSheet.overlay(alignment: .bottom) { ToastOverlay().padding(.bottom, JPSpace.l) }
        }
        // 閉じたら、経路の画面で分かった車の時間（と、そこで許した位置）を札に映す
        .spotRoute($route) { Task { await loadDriveTime() } }
    }

    // MARK: - 送る（1.1.83・資料「SNS をもっと SNS に」⑤「一緒に行こう」）

    /// 撮影スポットのサイトの頁（公開済みだけ）。DM で送るのはこのリンク（`DMSpotShare`）
    private var spotPageURL: URL? {
        SpotScreen.pageURL(slug: spot.slug, isDraft: spot.isDraft, siteBase: AppConfig.siteBaseURL)
    }

    /// 送るシート。顔の列は写真の詳細と同じ部品（`DMPeopleFacesRow`）。ログインしていなければ顔の段は出さない
    @ViewBuilder
    private var sendSheet: some View {
        if let pageURL = spotPageURL {
            let actions = SendSheetLayout.spotActions(pageURL: pageURL, shareText: shareText)
            switch SendSheetLayout.peopleRow(loaded: sendFacesLoaded, people: sendFaces, canSend: auth.userId != nil) {
            case .none:
                SendSheet(actions: actions)
            case .placeholder:
                SendSheet(actions: actions, people: { SendSheetFacesPlaceholder() })
            case .faces(let faces):
                SendSheet(actions: actions, people: {
                    DMPeopleFacesRow(people: faces,
                                     dimmed: DMSpotShare.unreachablePeers(faces, inbox: messages.inbox,
                                                                          inboxLoaded: messages.phase == .loaded)) { user in
                        Task { await sendSpot(to: user, pageURL: pageURL) }
                    }
                    .disabled(sendingTo != nil)
                })
            }
        }
    }

    /// シートをすぐ開き、送る相手（フォローしている人）はそのあと読む（写真の詳細の `openSendSheet` と同じ）
    private func openSendSheet() async {
        showSendSheet = true
        guard !sendFacesLoaded, !sendFacesLoading, let me = auth.userId else { return }
        // 受信箱をまだ読んでいなければ一緒に読む（送れない相手を薄くするため。読めなければ薄くしない）
        if messages.phase != .loaded {
            Task { await messages.refresh(service: environment.dm, owner: me) }
        }
        sendFacesLoading = true
        defer { sendFacesLoading = false }
        let fetched = try? await environment.social.following(userId: me)
        guard auth.userId == me else { return }
        if let fetched {
            sendFaces = DMStart.candidates(fetched.users, me: me, blocked: hidden.blockedUserIds)
        }
        sendFacesLoaded = true
    }

    /// 顔を押したら、その人へ撮影スポットを1通（`DMSpotShare`）。送れたらシートを閉じて知らせる。
    /// 承認前の相手などで断られたらサーバーの言葉を出す
    private func sendSpot(to user: FollowUser, pageURL: URL) async {
        guard sendingTo == nil else { return }
        // 送る前に送れないと分かる相手（会話が無い・承認待ち）には送らず、理由を言う
        if DMSpotShare.unreachablePeers([user], inbox: messages.inbox, inboxLoaded: messages.phase == .loaded)
            .contains(user.id) {
            toasts.show(DMSpotShare.refusedBeforeAccept, kind: .info)
            return
        }
        sendingTo = user.id
        defer { sendingTo = nil }
        do {
            // 押し直しは同じ鍵で（答えだけ落ちて届いていた回に、同じ場所が2通届かない）
            let key = sendKeys.key(itemId: pageURL.absoluteString, peerId: user.id)
            try await DMSpotShare.send(service: environment.dm, me: auth.userId, peerId: user.id, pageURL: pageURL,
                                       clientId: key)
            sendKeys.sent(itemId: pageURL.absoluteString, peerId: user.id)
            showSendSheet = false
            toasts.show(SendSheetLayout.sentLabel(user.displayName))
        } catch {
            toasts.show(DMSpotShare.failureText(error), kind: .failure)
        }
    }

    /// 前面が確定したときだけ、写真の格子の写しを取る
    private func landOfficialFront() {
        dropped = hidden.snapshot
    }

    // MARK: - 代表写真（Wikimedia Commons・2026-09-26）

    /// 横いっぱいの写真（v2 の板 SpotDetail の 460pt）と、その下に出典の1行。
    /// 写真の下端は黒へ溶かし、題（眉・明朝 32・地域と枚数）を白で載せる（写真の上は白だけ・CLAUDE.md）。
    /// **出典は写真と必ず一緒に**（CC BY・CC BY-SA の条件）。押すと Commons のページへ
    private func heroPhoto(_ photo: SpotImage) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            Color.clear
                .frame(height: Self.heroHeight)
                .overlay(RemoteImage(url: photo.url))
                .clipped()
                // `Color.clear` は読み上げの対象にならないので、1つの画像としてまとめて名前を付ける
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(L("\(spot.name) の写真", "Photo of \(spot.name)"))
                // 下端を黒へ溶かす（板: 下 220pt・黒 4% の位置から透明へ）。題の字を写真から切り離す
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [Color.black.opacity(0), Color.black],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.heroFadeHeight)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .bottomLeading) {
                    header(onPhoto: true)
                        .viewTypeBoundary()
                        .padding(.bottom, JPSpace.m)
                }
            // 当たりは1行全体で 44pt 以上（2026-10-03・`CreditLink` の注記）。見た目は `SpotImageCredit` のまま
            CreditLinksMenu(links: photo.creditLinks, accessibilityLabel: photo.credit, alignment: .topTrailing) {
                SpotImageCredit(photo: photo)
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.horizontal, JPSpace.m)
            .accessibilityIdentifier("spot.official.photoCredit")
        }
    }

    /// 写真の住所を待つ間の面。写真のときと同じ高さ・同じ題の位置（届いたときに並びが跳ねない）。下の余白は出典の行の分
    private var heroWaiting: some View {
        WebTheme.surface
            .frame(height: Self.heroHeight)
            .accessibilityHidden(true)
            .overlay(alignment: .bottomLeading) {
                header(onPhoto: true)
                    .viewTypeBoundary()
                    .padding(.bottom, JPSpace.m)
            }
            .padding(.bottom, 6 + 44)
    }

    /// 頭の写真の高さ（板 SpotDetail 460）・下端の溶かしの高さ（板 220）
    nonisolated static let heroHeight: CGFloat = 460
    nonisolated static let heroFadeHeight: CGFloat = 220

    // MARK: - 地図（写真が無いスポットは、代表画像の位置に地図を置く）

    /// **押せない地図**（`SpotDetailView.map` と同じ形）。動かしたい人は「地図で見る」（アプリの中の地図）へ
    @ViewBuilder
    private var heroMap: some View {
        if let coords = spot.coords {
            let center = CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
            Map(position: $camera) {
                Annotation(spot.name, coordinate: center) {
                    // **地図のピンは真鍮**（owner の好み・CLAUDE.md）。地図のタブと同じ印（v2 の板 SpotLanding C）
                    SpotMapMarker(photoURL: nil)
                }
            }
            .onAppear {
                camera = .region(MKCoordinateRegion(
                    center: center,
                    // **約1km に丸めた座標**なので、これ以上寄せても精度は増えない
                    span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)))
            }
            .frame(height: 232)
            .allowsHitTesting(false)
            .accessibilityLabel(L("\(spot.name) の地図", "Map of \(spot.name)"))
        }
    }

    // MARK: - 頭

    /// 頭（眉・名前・地域と枚数）。**v2（2026-10-14・板 SpotDetail / SpotLanding）**:
    /// - 写真の上（`onPhoto`）: 眉は白 88%・名前は明朝 32 の白・地域と枚数は白 82%。影で写真から切り離す
    /// - 地図の下の黒地: 眉は真鍮（下書きは灰）・名前は明朝 32・地域と枚数は text-2
    private func header(onPhoto: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // 小見出し（モックの "PHOTO SPOT"）。**下書きなら「下書き・未確認」**
            // 眉ラベルの部品に揃える。真鍮は黒地の上だけ（写真の上は白・下書きの札は色で目立たせない）
            Text(eyebrow: SpotScreen.eyebrow(review: spot.isDraft))
                .jpEyebrow()
                .foregroundStyle(onPhoto ? Color.white.opacity(0.88) : (spot.isDraft ? WebTheme.muted : WebTheme.accent))
            Text(spot.name)
                .font(JPFont.photoTitle)
                .foregroundStyle(WebTheme.foreground)
            // 「[都道府県] · [市区町村] · N枚の写真」。N は数えた値。表を待つ間と読めなかった回は、枚数も誘いも言わない
            let subtitle = SpotScreen.subtitle(region: spot.regionLabel, photoCount: photosStage.count(linked.count))
            // 地域も枚数も無い（ストーリーから開いた地域の無いスポット）なら行を置かない。
            // 枚数を待っているだけなら行の高さは取る（届いたときに題が動かない）
            if !subtitle.isEmpty || photosStage.phase == .waiting {
                Text(subtitle.isEmpty ? " " : subtitle)
                    .accessibilityHidden(subtitle.isEmpty)
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(onPhoto ? WebTheme.muted : WebTheme.text2)
            }
            // 「今月の行きたい 1,284 · 全国1位」（題の下・数が10以上のときだけ。無いときは行を置かない）
            if let wantEntry {
                Text(SpotWants.line(wantEntry))
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(onPhoto ? WebTheme.muted : WebTheme.text2)
                    .accessibilityIdentifier("spot.official.wants")
            }
        }
        // 写真の上だけ字の影（`jpPhotoTextShadow` と同じ 0 2 14 / 60%）。黒地の上は影なし
        .shadow(color: Color.black.opacity(onPhoto ? 0.6 : 0), radius: 7, x: 0, y: 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, JPSpace.m)
    }

    /// 下書きの帯。文は `SpotScreen.reviewNotice` が日付ごと組み立てる
    /// （生の `draftedAt` を `Text` に渡さない）
    private func draftNotice(_ text: String) -> some View {
        // v2 の札（`JPCard`・surface-1 と白 8% の縁）に入れる
        JPCard {
            HStack(alignment: .top, spacing: JPSpace.xs) {
                Image(systemName: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text3)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(JPSpace.s)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, JPSpace.m)
        .accessibilityIdentifier("spot.official.draftNotice")
    }

    // MARK: - 行動（行きたい・地図で見る・経路）

    /// 「行きたい」を押した知らせ（2026-12-02 札 #797・案A）。入れたら「見る」で行きたい場所の一覧（マイページの札）、
    /// 外したら「元に戻す」で入れ直す。確かめのダイアログは出さない（取り消せるので）
    private func showWishNotice(_ outcome: WishlistSync.Outcome) {
        guard let notice = WishlistSync.notice(for: outcome) else { return }
        switch WishlistSync.noticeAction(for: outcome) {
        case .view:
            toasts.showWished(notice.text, kind: notice.kind, tabMoves: tabMovesReachable)
        case .undo:
            // 取り消しは知らせの「取り消す」の部品（`ToastCenter.Undo`）を使い回す。戻せなければ部品が失敗の一言を出す
            let key = wishKey, store = wishlist, service = environment.savedSpots
            toasts.show(notice.text, kind: notice.kind, undo: ToastCenter.Undo(title: L("元に戻す", "Undo")) { [toasts] in
                let back = await WishlistSync.set(key, wanted: true, store: store, service: service)
                guard WishlistSync.noticeAction(for: back) == .view else { return false }
                toasts.show(WishlistSync.restoredNotice)
                return true
            })
        case nil:
            toasts.show(notice.text, kind: notice.kind)
        }
    }

    /// 札の行（`SpotScreen.officialActions`）。**シェアは右上の1つだけ**（判断は `officialActions` の注記）
    private var actions: some View {
        // v2 の板 SpotDetail: 同じ幅の札を 8 のすき間で並べる（札は `SpotDetailParts.actionLabel`）
        VStack(spacing: JPSpace.xs) {
            // 名前が入らない字の大きさでは縦に積む（`ActionTilesLayout`・写真の詳細「次の旅へ」と同じ）
            ActionTilesLayout() {
                ForEach(SpotScreen.officialActions(hasCoords: spot.coords != nil), id: \.self) { action in
                    actionButton(action).viewTypeBoundary()
                }
            }
            // UI テストのときだけ: 名前が札に入るかを値で出す（`ActionRowFitProbe`）
            .background {
                ActionRowFitProbe(identifier: "spot.official.fit",
                                  titles: SpotScreen.officialActions(hasCoords: spot.coords != nil).map(Self.actionTitle))
            }
            // 字は縮めない（`scale: 1`）。大きな文字で半分に入らなくなったら縦に積む
            let mapActions = SpotScreen.officialMapActions(hasCoords: spot.coords != nil)
            if !mapActions.isEmpty {
                ActionTilesLayout(scale: 1) {
                    ForEach(mapActions, id: \.self) { action in
                        actionButton(action).viewTypeBoundary()
                    }
                }
            }
        }
        .padding(.horizontal, JPSpace.m)
        .tripAddSheet($tripAdd)
    }

    /// 札の名前（`actionButton` の札と同じ字・字が入るかを測る `ActionRowFitProbe` に渡す）
    private static func actionTitle(_ action: SpotScreen.OfficialAction) -> String {
        switch action {
        case .wish: return L("行きたい", "Want to go")
        case .trip: return L("旅行プランに入れる", "Add to trip")
        case .map: return L("地図で見る", "View on map")
        case .look: return SpotLook.entryTitle
        case .directions: return L("経路", "Directions")
        }
    }

    @ViewBuilder
    private func actionButton(_ action: SpotScreen.OfficialAction) -> some View {
        switch action {
        case .wish:
            let wanted = wishlist.contains(wishKey)
            Button {
                // ログイン中はサーバーへ送る。失敗したら戻して知らせる（`WishlistSync`）
                Task {
                    let outcome = await WishlistSync.toggle(wishKey, store: wishlist, service: environment.savedSpots)
                    showWishNotice(outcome)
                    // みんなの「行きたい」に数える（2026-11-11・撮影スポットを払うの②）。入れたときだけ・その場で送る
                    if SpotWants.counts(outcome), !spot.isDraft {
                        SpotWantSender.want(spot.slug, service: environment.spotWants)
                        SpotWantSender.flush(service: environment.spotWants)
                    }
                }
            } label: {
                // 行きたい＝旗（2026-11-14 判断・#593。いいねのハートと紛れないよう旗にそろえる。保存済みは塗り・まだは線）
                SpotDetailParts.actionLabel(icon: wanted ? "flag.fill" : "flag",
                                            title: L("行きたい", "Want to go"), filled: wanted, fillsHeight: true)
                    .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            // 読み上げでも、もう入れてあるかが分かるように（見た目は旗の塗りだけで分けている）
            .accessibilityAddTraits(wanted ? .isSelected : [])
            .accessibilityIdentifier("spot.official.wish")
        case .trip:
            // 旅行プランに入れる（出発が近いプランを先に選んで開く・入れた場所は「行きたい」にも入る）
            Button {
                tripAdd = TripAddTarget(place: TripDraft.place(spot: shown), wishKey: wishKey)
            } label: {
                SpotDetailParts.actionLabel(icon: "calendar.badge.plus", title: L("旅行プランに入れる", "Add to trip"),
                                            filled: false, fillsHeight: true)
                    .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("spot.official.trip")
        case .map:
            // アプリの中の地図（マイページ・探すの「地図で見る」と同じくアプリの中・2026-10-11）。札の行の下の段の左
            NavigationLink {
                OfficialSpotMapView(spot: shown)
            } label: {
                SpotDetailParts.mapRowLabel(title: L("地図で見る", "View on map"), chevron: false)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("spot.official.map")
        case .look:
            // 空から見た立体の地図で、まわりを確かめる（全画面・2026-12-22）
            if let coords = spot.coords {
                SpotLookEntry(spot: shown, coords: coords)
            }
        case .directions:
            // 今いる場所からの時間と道すじ（`SpotRouteView`）。Apple のマップへはそこから出る
            Button {
                route = SpotRouteRequest(spot: shown, timeZone: spotBody?.timeZone)
            } label: {
                // 名前の下に車の所要時間（頁40 案2・取れたときだけ）
                SpotDetailParts.actionLabel(icon: "arrow.triangle.turn.up.right.diamond",
                                            title: L("経路", "Directions"),
                                            filled: false,
                                            note: SpotArrival.driveText(driveSeconds), notePending: drivePending,
                                            fillsHeight: true)
                    .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityValue(SpotArrival.driveSpoken(driveSeconds) ?? "")
            .accessibilityLabel(L("\(spot.name)への経路", "Directions to \(spot.name)"))
            .accessibilityHint(SpotRoute.entryHint)
            .accessibilityIdentifier("spot.official.directions")
        }
    }

    // MARK: - 着く頃の光（頁40 案2・2026-12-19）

    /// 取れた位置（km 級）。まだ・取れない・許可が無いときは nil
    private var locatedOrigin: Photo.Coords? {
        guard case let .located(lat, lng) = location.state else { return nil }
        return Photo.Coords(lat: lat, lng: lng)
    }

    /// 車の所要時間を待っている間か（位置を取っている、取れて聞いている）。許可の無い人・取れなかった人は false
    private var drivePending: Bool {
        guard spot.coords != nil, driveSeconds == nil, !driveSettled else { return false }
        switch location.state {
        case .locating, .located: return true
        default: return false
        }
    }

    private var driveTaskKey: String {
        let origin = locatedOrigin.map { "\($0.lat),\($0.lng)" } ?? "-"
        return "drive|\(spot.slug)|\(origin)"
    }

    /// 位置がまだなら（許可がある人だけ）取りにいく。取れていれば車の所要時間を聞く。
    /// 取れない・返らない・時間切れは nil のまま（行ごと出さない）
    private func loadDriveTime() async {
        driveSettled = false
        guard let coords = spot.coords else {
            driveSeconds = nil
            return
        }
        guard let origin = locatedOrigin else {
            driveSeconds = nil
            location.locateIfAllowed()
            return
        }
        let seconds = await SpotDirections.driveSeconds(slug: spot.slug, name: spot.name, coords: coords, from: origin)
        guard !Task.isCancelled else { return }
        driveSeconds = seconds
        driveSettled = true
    }

    // MARK: - 概要（書かれたものだけ）

    @ViewBuilder
    private var summary: some View {
        if let text = shown.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            Text(text)
                .font(JPFont.body)
                .lineSpacing(Self.bodyLineSpacing)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.m)
        }
    }

    /// 本文の行間（板 SpotDetail の `.body` 15 / 行の高さ 1.8 に寄せる）
    nonisolated static let bodyLineSpacing: CGFloat = 8

    // MARK: - 本文（この場所の魅力・撮影ガイド）

    /// 本文を読んでいる間の骨組みの高さ（本文の節1つ分——見出しと数行の説明——に寄せる。
    /// 読み終えたときに下の節が大きく跳ねないように）
    nonisolated static let bodySkeletonHeight: CGFloat = 200

    @ViewBuilder
    private var bodySections: some View {
        switch bodyFetch {
        case nil:
            JPLoadingState(kind: .rows)
                .padding(.horizontal, JPSpace.m)
                .frame(minHeight: Self.bodySkeletonHeight, alignment: .top)
        case .failed:
            JPStateBand(kind: .partial, title: L("撮影ガイドを読み込めませんでした", "Couldn't load the shooting guide"),
                        action: {
                            bodyFetch = nil
                            bodyRetry += 1
                        })
                .padding(.horizontal, JPSpace.m)
        case .loaded, .previous, .missing:
            loadedBodySections
        }
    }

    @ViewBuilder
    private var loadedBodySections: some View {
        if previousNoteSlug == spot.slug, spotBody != nil {
            SpotBodyPreviousNote(shown: bodyFetch?.showsPreviousNote == true)
        }
        if let body = spotBody, body.hasContent {
            if body.description != nil || !body.highlights.isEmpty {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    SpotDetailParts.sectionHeader(L("この観光スポットの魅力", "What makes it special"),
                                                  eyebrow: SpotScreen.sectionEyebrow(.about).text,
                                                  spoken: SpotScreen.sectionEyebrow(.about).spoken) {
                        SpotTalkButton(owner: talkOwner, source: body, look: .heading)
                    }
                    if let text = body.description {
                        Text(text)
                            .font(JPFont.body)
                            .lineSpacing(Self.bodyLineSpacing)
                            .foregroundStyle(WebTheme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, JPSpace.m)
                    }
                    if !body.highlights.isEmpty {
                        highlightList(body.highlights).viewTypeBoundary()
                    }
                }
                .viewTypeBoundary()
            }
        }
        // 作例は本文の節が無くても出す（本文が作例だけの場所もある）
        samplesSection.viewTypeBoundary()
        // 行く前に（公式の頁で確かめた時間、料金、行き方）。本文の節が無くても出す
        if let visit = spotBody?.visit { SpotVisitSection(visit: visit, isAbroad: shown.isAbroad) }
        if let body = spotBody, body.hasContent {
            let seasons = SpotBodyText.orderedSeasons(body.seasonalGuide,
                                                      current: SpotBodyText.currentSeason(now: Date()))
            // 朝・夕の文は「光の時刻」の節を出すときだけそちらに並べ、ここは残り（日中・夜）。出さなければ全部
            let times = SpotLight.guideTimes(body.timeOfDayGuide, lightShown: lightSheet != nil)
            if !seasons.isEmpty || !times.isEmpty || !body.compositionTips.isEmpty {
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    SpotDetailParts.sectionHeader(L("撮影ガイド", "Shooting guide"),
                                                  eyebrow: SpotScreen.sectionEyebrow(.guide).text,
                                                  spoken: SpotScreen.sectionEyebrow(.guide).spoken)
                    if !seasons.isEmpty {
                        seasonGroup(seasons).viewTypeBoundary()
                    }
                    if !times.isEmpty {
                        guideGroup(L("時間帯", "By time of day"),
                                   rows: times.map { (SpotBodyText.timeLabel($0.time) ?? "", $0.text) })
                            .viewTypeBoundary()
                    }
                    if !body.compositionTips.isEmpty {
                        // 箇条と「構図一覧を見る ›」の間は 4pt（札 #519）
                        VStack(alignment: .leading, spacing: JPSpace.xxs) {
                            VStack(alignment: .leading, spacing: JPSpace.xs) {
                                guideLabel(L("構図のヒント", "Composition"))
                                ForEach(Array(body.compositionTips.enumerated()), id: \.offset) { _, tip in
                                    // 行頭は見どころと同じ「—」（2026-12-21 判断: 中黒で区切らない決まりにそろえた）
                                    bullet(tip)
                                }
                            }
                            .viewTypeBoundary()
                            if SpotCompositionLink.shows(tips: body.compositionTips) {
                                compositionCatalogLink.viewTypeBoundary()
                            }
                        }
                    }
                }
            }
        }
        // **公式サイトは本文の有無に関わらず出す**（Web と同じ）
        if let site = spotBody?.officialWebsite {
                Link(destination: site) {
                    HStack(spacing: 6) {
                        Text(L("公式サイト", "Official site"))
                            .font(JPFont.bodyEmphasis)
                            .underline()
                        // 外へ出る印（v2 の板 SpotLanding「公式サイト · … ↗」）
                        Image(systemName: "arrow.up.right")
                            .font(.footnote)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    // 外へ出るリンクは真鍮（黒地の上・規約や出典のリンクと同じ。2026-10-02 owner）
                    .foregroundStyle(WebTheme.accent)
                }
                .padding(.horizontal, 16)
                .viewTypeBoundary()
        }
    }

    // MARK: - 作例（Wikimedia Commons・2026-10-03）

    /// 出す作例（読み込めなかった1枚は除く）。全部読めなければ節ごと隠す
    private var shownSamples: [SpotSample] {
        (spotBody?.samples ?? []).filter { !brokenSamples.contains($0.sourceUrl) }
    }

    /// 横に送る帯。1枚ごとに写真のすぐ下へ「題 / 写真: 作者 / ライセンス / Wikimedia Commons」。
    ///
    /// 2026-10-03 判断: 板（SpotDetail）の「この場所の写真」は 3列の格子だが、あれは**切り抜く**
    /// 正方形の格子。作例は切り抜かない（CC BY-SA の写真を改変と受け取られる余地を作らない・
    /// docs/spot-samples-commons.md）うえに1枚ごとに4つの項目の出典が付くので、格子では
    /// 文字が写真より長くなる。高さをそろえ、幅を写真の縦横比に合わせた横送りの帯にした。
    /// 見出し・注記・出典の文字は板の節（見出し 12・text-3）に、リンクは真鍮（黒地の上・
    /// 出典のリンクは真鍮＝CLAUDE.md の owner の好み）に合わせる
    @ViewBuilder
    private var samplesSection: some View {
        let samples = shownSamples
        if !samples.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                SpotDetailParts.sectionHeader(SpotSampleText.heading(samples),
                                              eyebrow: SpotScreen.sectionEyebrow(.examples).text,
                                              spoken: SpotScreen.sectionEyebrow(.examples).spoken)
                Text(SpotSampleText.note(samples))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(samples) { sample in
                            sampleCard(sample).viewTypeBoundary()
                        }
                    }
                    .padding(.horizontal, 16)
                }
                if ComposeGuide.showsEntry(sampleCount: samples.count) {
                    composeEntry.viewTypeBoundary()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("spot.official.samples")
        }
    }

    // MARK: - 作例を重ねて撮る（2026-10-09・2026-10-17 から全員無料）

    /// 作例の帯の下の入口。黒地の上の行（地は surface・白の字）。カメラの記号だけ真鍮
    /// （黒地の上の合図・CLAUDE.md）。**作例が1枚も無いスポットでは出さない**（呼ぶ側）
    private var composeEntry: some View {
        // 入口のボタンは今までどおり1枚目から
        // v2 の板 SpotDetail: 角 14・白 7% の行に、真鍮の印 → 15 の太字の名前と 12 の text-3 の一言 → ›
        // 2026-10-17 判断（owner）: 全員無料にしたので、板にある真鍮の縁の「PRO」の札は外した
        Button { openComposeGuide(from: nil) } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("写真を重ねて撮る", "Shoot with a photo overlay"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                    // 2026-12-07 判断（札 #844）: 「作例」は中の言葉なので「写真」。説明は Web の札と同じ文（journey.photo-web #860）
                    Text(L("写真を重ねて、同じ構図で撮れます", "Overlay a photo on your camera and shoot the same composition"))
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.faint)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, JPSpace.s)
            .frame(maxWidth: .infinity, minHeight: JPHeight.tallRow)
            .background(WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.m)
        .accessibilityHint(L("カメラの映像に写真を半透明で重ねて撮ります",
                             "Shoot with a photo overlaid on the camera view."))
        .accessibilityIdentifier("spot.official.composeGuide")
    }

    /// 撮る画面を開く（誰でも・`ComposeGuideLauncher`）。`sample` は始める作例の出典のページ
    /// （作例の帯で押した1枚・入口のボタンは nil＝1枚目）。作例の並びは開く時点で読む
    private func openComposeGuide(from sample: URL?) {
        composeLauncher.open(make: { ComposeGuide.Launch(sample: sample, samples: shownSamples) })
    }

    /// 作例の1枚: 写真（縦横比のまま・切り抜かない）と、その下の出典の1行。
    ///
    /// 2026-10-10 判断: **写真を押すと、その作例から「作例を重ねて撮る」を開く**（owner の報告
    /// 「作例の1枚目しか重ねられない」・TestFlight 1.0.84）。写真には押す動きが無かったので奪うものは無い。
    /// 出典の1行は別の当たりのまま
    private func sampleCard(_ sample: SpotSample) -> some View {
        let size = SpotSampleText.frame(aspectRatio: sample.aspectRatio)
        return VStack(alignment: .leading, spacing: 6) {
            Button { openComposeGuide(from: sample.sourceUrl) } label: {
                RemoteImage(url: sample.src, contentMode: .fit, onSettled: { loaded in
                    // 読めなかった1枚（Commons で消えた・差し替わった）は出典ごと隠す
                    if !loaded { brokenSamples.insert(sample.sourceUrl) }
                })
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits([.isImage, .isButton])
            .accessibilityLabel(sample.accessibilityLabel)
            .accessibilityHint(L("この写真を重ねて撮ります",
                                 "Shoot with this photo overlaid on the camera view."))
            .accessibilityIdentifier("spot.official.sampleCard")
            sampleCreditLink(sample, width: size.width)
        }
    }

    /// 作例の出典の1行（見た目は `linkedCredit` のまま）。当たりは1行全体で高さ 44pt 以上・幅は写真と同じ
    /// （`CreditLink` の注記）。行き先が1つ（パブリックドメイン・CC0）ならそのまま開き、2つならメニューで選ぶ
    private func sampleCreditLink(_ sample: SpotSample, width: Double) -> some View {
        CreditLinksMenu(links: sample.creditLinks, accessibilityLabel: sample.credit) {
            Text(sample.linkedCredit)
                .tint(WebTheme.accent)
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(width: width, alignment: .leading)
        }
        .accessibilityIdentifier("spot.official.sampleCredit")
    }

    // MARK: - 光の時刻（日の出・日の入り・ゴールデンアワー・ブルーアワー・2026-10-03）

    /// 節の中身（端末で計算する・`SpotLight.sheet`）。座標が無い・時刻帯が引けない国・段が作れない日は nil
    private var lightSheet: SpotLight.Sheet? {
        // 詳細を重ねた行で読む（時刻帯は詳細にだけ載る・分けた置き場・2026-10-07）
        guard let coords = shown.coords else { return nil }
        // 時刻帯は索引の行 → 本文 → 国の表の順（2026-10-07 判断・どれも同じ台帳の値）
        return SpotLight.sheet(country: shown.region?.country, timeZone: shown.timeZone ?? spotBody?.timeZone,
                               lat: coords.lat, lng: coords.lng,
                               offset: lightOffset, now: StoreDemo.lightNow(Date()))
    }

    /// 構図を重ねて撮るカメラの「光の残り時間」の札の場所（頁40 案3。光の時刻の節と同じ座標と時刻帯）
    private var composeLightPlace: ComposeLight.Place? {
        guard let coords = shown.coords else { return nil }
        return ComposeLight.place(lat: coords.lat, lng: coords.lng, timeZone: shown.timeZone ?? spotBody?.timeZone,
                                  country: shown.region?.country)
    }

    /// 写真が多く撮られた時間（10枚に満たなければ nil）
    private var shotHours: SpotShotHours.Hours? { SpotShotHours.hours(linked) }

    /// 「撮影に向く時間帯」の札の1日の光の帯（頁29 案1。光の時刻の節と同じ座標と時刻帯）
    private var dayBand: SpotDayBand? {
        guard let coords = shown.coords else { return nil }
        return SpotDayBand.make(country: shown.region?.country, timeZone: shown.timeZone ?? spotBody?.timeZone,
                                lat: coords.lat, lng: coords.lng, now: StoreDemo.lightNow(Date()), hours: shotHours)
    }

    /// 「撮影に向く時間帯」の札の今日の光（光の時刻の節と同じ座標と時刻帯で引く）
    private var goldenLight: SpotShotHours.Light? {
        guard let coords = shown.coords else { return nil }
        return SpotShotHours.light(country: shown.region?.country, timeZone: shown.timeZone ?? spotBody?.timeZone,
                                   lat: coords.lat, lng: coords.lng, now: StoreDemo.lightNow(Date()))
    }

    /// 日付は前後に送れる。黒地の札の上なので、合図（今日に戻す・眉）は真鍮、時刻は白の等幅数字
    @ViewBuilder
    private var lightSection: some View {
        if let sheet = lightSheet {
            let guides = SpotLight.guides(spotBody?.timeOfDayGuide ?? [])
            VStack(alignment: .leading, spacing: JPSpace.s) {
                SpotDetailParts.sectionHeader(L("おすすめの時間", "Light"),
                                              eyebrow: SpotScreen.sectionEyebrow(.light).text,
                                              spoken: SpotScreen.sectionEyebrow(.light).spoken)
                lightDateBar(SpotLight.dateLabel(sheet.ymd, offset: lightOffset, todayYMD: sheet.todayYMD),
                             note: SpotLight.planDayNote(planDay, showing: sheet.ymd))
                    .viewTypeBoundary()
                // v2 の札（`JPCard`・surface-1 と白 8% の縁）。朝と夕の間は札の中の線
                JPCard {
                    ForEach(Array(sheet.blocks.enumerated()), id: \.offset) { index, block in
                        if index > 0 { JPCardDivider() }
                        lightBlock(block, guides: block.isMorning ? guides.morning : guides.evening)
                            .viewTypeBoundary()
                    }
                }
                .padding(.horizontal, JPSpace.m)
                Text(SpotLight.note(sheet.timeZone))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("spot.official.light")
        }
    }

    /// 日付を送る帯: ‹ 10月3日（土）· 今日 ›。矢印・「今日」は当たり 44pt（label の内側で取る）。
    /// 日付は**切らない**（年付きでも折り返す）。アクセシビリティの大きさでは日付を上の行に出し、
    /// 矢印と「今日」をその下に並べる。`note`: 旅の日を見ているときの「旅の2日目」（日付の横に小さく。入らなければ折り返す）
    @ViewBuilder
    private func lightDateBar(_ label: String, note: String?) -> some View {
        let date = lightDateText(label, note: note)
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            .accessibilityIdentifier("spot.official.light.date")
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                date.padding(.horizontal, 10)
                HStack(spacing: 4) {
                    lightStepButton(-1)
                    lightStepButton(1)
                    Spacer(minLength: 8)
                    lightTodayButton
                }
            }
            .padding(.horizontal, 6)
        } else {
            HStack(spacing: 4) {
                lightStepButton(-1)
                date
                lightStepButton(1)
                Spacer(minLength: 8)
                lightTodayButton
            }
            .padding(.horizontal, 6)
        }
    }

    private func lightDateText(_ label: String, note: String?) -> Text {
        let date: Text = Text(label)
            .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.foreground)
        guard let note else { return date }
        return date + Text("\u{2002}\(note)").font(JPFont.caption).foregroundStyle(WebTheme.text3)
    }

    /// 前の日（-1）・次の日（+1）の矢印。当たりは 44pt
    private func lightStepButton(_ step: Int) -> some View {
        let atEdge = step < 0 ? lightOffset <= -SpotLight.maxOffset : lightOffset >= SpotLight.maxOffset
        return Button {
            pickedLightOffset = min(max(lightOffset + step, -SpotLight.maxOffset), SpotLight.maxOffset)
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(WebTheme.foreground)
        .disabled(atEdge)
        .accessibilityLabel(step < 0 ? L("前の日", "Previous day") : L("次の日", "Next day"))
        .accessibilityIdentifier(step < 0 ? "spot.official.light.prev" : "spot.official.light.next")
    }

    /// 今日でないときだけ「今日」に戻す文字ボタン（ヘッダーの文字アクションと同じ扱い＝黒地の上の手がかり＝真鍮）。
    /// 当たり 44pt は label の内側（frame＋contentShape）で取る——Button の外に付けた frame は当たりにならない
    @ViewBuilder
    private var lightTodayButton: some View {
        if lightOffset != 0 {
            Button {
                pickedLightOffset = 0
            } label: {
                Text(L("今日", "Today"))
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(WebTheme.accent)
            .accessibilityLabel(L("今日に戻す", "Back to today"))
            .accessibilityIdentifier("spot.official.light.today")
        }
    }

    /// 朝・夕の段: 眉（真鍮）→ 時刻の行 → 台帳の時間帯の文
    private func lightBlock(_ block: SpotLight.Block, guides: [SpotBody.TimeOfDay]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow: block.title)
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
                lightRow(row)
            }
            ForEach(Array(guides.enumerated()), id: \.offset) { _, guide in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(SpotBodyText.timeLabel(guide.time) ?? "")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(WebTheme.surface, in: Capsule())
                        .foregroundStyle(WebTheme.foreground)
                    Text(guide.text)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 1行（札・方角・時刻）。アクセシビリティの大きさでは縦に積む（横に並べると時刻が切れる・折れる）
    @ViewBuilder
    private func lightRow(_ row: SpotLight.Row) -> some View {
        let label = Text(row.label).font(JPFont.body).foregroundStyle(WebTheme.text2)
        let detail = row.detail.map {
            Text($0).font(JPFont.mono(13, relativeTo: .footnote)).foregroundStyle(WebTheme.text3)
        }
        let value = Text(row.value)
            .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.foreground)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                label
                value.fixedSize(horizontal: false, vertical: true)
                if let detail { detail }
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                label
                Spacer(minLength: 8)
                if let detail { detail }
                value.multilineTextAlignment(.trailing)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 札（季節・時間帯）と一文の行を並べる小さな段
    private func guideGroup(_ title: String, rows: [(label: String, text: String)]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            guideLabel(title)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.label)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(WebTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                        .foregroundStyle(WebTheme.foreground)
                    Text(row.text)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
    }

    /// 「構図のヒント」の下の「構図一覧を見る ›」（札 #519）。**「公式サイト」のリンクと同じ形**
    /// （15 の 600・真鍮・下線・当たり 44）。外へは出ないので印は「›」。押すと構図一覧を積み、左上の矢印で戻る。
    /// 設定の構図一覧の行は残す（ヒントの無い撮影スポットもあり、ここだけにすると探せない）
    private var compositionCatalogLink: some View {
        NavigationLink { CompositionCatalogView() } label: {
            Text(SpotCompositionLink.title)
                .font(JPFont.bodyEmphasis)
                .underline()
                .frame(minHeight: WebTheme.minTapTarget)
                .foregroundStyle(WebTheme.accent)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.m)
        .accessibilityLabel(SpotCompositionLink.spokenLabel)
        .accessibilityIdentifier(SpotCompositionLink.identifier)
    }

    private func guideLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption)
            .foregroundStyle(WebTheme.text3)
    }

    /// 見どころ（**v2 の板 SpotDetail**: 真鍮の等幅番号「01」・15 の本文・行の上に白 8% の線、最後の行は下にも）。
    /// v1 は「—」の行頭。黒地の上なので番号は真鍮（合図・CLAUDE.md）
    private func highlightList(_ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(Self.highlightNumber(index))
                        .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.accent)
                        .frame(minWidth: 18, alignment: .leading)
                        .accessibilityHidden(true)
                    Text(line)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, JPSpace.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) { JPCardDivider() }
                .overlay(alignment: .bottom) { if index == lines.count - 1 { JPCardDivider() } }
            }
        }
        .padding(.horizontal, JPSpace.m)
    }

    /// 見どころの番号（「01」「02」…）。2 桁にそろえる（板）
    nonisolated static func highlightNumber(_ index: Int) -> String {
        String(format: "%02d", index + 1)
    }

    /// 季節ごとの景色（**v2 の板 SpotDetail「THIS SEASON」**）: 今の季節は札（surface-1・角 16）に
    /// 明朝の季節名と真鍮の「NOW」の札を添え、ほかの季節はその下に線で区切って並べる。
    /// 板はほかの季節を閉じた行にしているが、ここは開いたまま（押さないと読めない文を作らない・2026-10-14 判断）
    private func seasonGroup(_ seasons: [SpotBody.Seasonal]) -> some View {
        let current = SpotBodyText.currentSeason(now: Date())
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            guideLabel(L("季節ごとの景色", "By season"))
            ForEach(Array(seasons.enumerated()), id: \.offset) { _, season in
                let label = SpotBodyText.seasonLabel(season.season) ?? ""
                if Self.isCurrentSeason(season.season, current: current) {
                    JPCard {
                        VStack(alignment: .leading, spacing: JPSpace.xs) {
                            HStack(spacing: JPSpace.xs) {
                                Text(label)
                                    .font(JPFont.rowTitle)
                                    .foregroundStyle(WebTheme.foreground)
                                // 今の季節の札（真鍮の塗りに墨・字でも「いま」と言う）
                                Text(eyebrow: L("いま", "NOW"))
                                    .font(JPFont.eyebrow)
                                    .foregroundStyle(WebTheme.accentText)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(WebTheme.accent, in: RoundedRectangle(cornerRadius: 4))
                                    .accessibilityLabel(L("いまの季節", "This season"))
                            }
                            Text(season.text)
                                .font(JPFont.body)
                                .lineSpacing(Self.bodyLineSpacing)
                                .foregroundStyle(WebTheme.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(JPSpace.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    VStack(alignment: .leading, spacing: JPSpace.xxs) {
                        Text(label)
                            .font(JPFont.rowTitle)
                            .foregroundStyle(WebTheme.foreground)
                        Text(season.text)
                            .font(JPFont.body)
                            .foregroundStyle(WebTheme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, JPSpace.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .bottom) { JPCardDivider() }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, JPSpace.m)
    }

    /// 今の季節の行か（「NOW」の札を付ける）
    nonisolated static func isCurrentSeason(_ season: String, current: String) -> Bool {
        season == current
    }

    /// 箇条の行頭の印（構図のヒント）。2026-12-21 判断: 中黒「・」をやめ「—」にそろえた
    nonisolated static let bulletMark = "—"

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(Self.bulletMark).foregroundStyle(WebTheme.text3).accessibilityHidden(true)
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, JPSpace.m)
    }

    /// 確かめた印の1行（Web と同じ出し分け）。**本文が取れたら必ず出す**
    /// ——公式サイトのリンクや概要だけの場所でも、出典の無い事実を画面に置かない
    /// （Web も公開済みなら印の行を必ず出す）
    @ViewBuilder
    private var checkLine: some View {
        if let body = spotBody {
            // 出典の題は押せる（Web と同じ）。押すと出典のページ
            // リンクは真鍮（owner「デザインの箇所は白より真鍮色が好き」（2026-09-29））
            // v2 の板 SpotDetail の足元: 12 の text-3・出典のリンクは真鍮
            Text(SpotBodyText.linkedCheckLine(body.check))
                .tint(WebTheme.accent)
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("spot.official.check")
        }
    }

    // MARK: - この場所の写真・近くの撮影スポット

    /// 「このスポットの写真を投稿」の形（デザインシステム「黒塗りの真鍮」と CLAUDE.md）:
    /// - 写真がもう並んでいる・この画面から投稿した → 枠線（主役は写真。二度押しを誘わない）
    /// - 写真の無い画面（代表写真も無く、上は地図）→ 真鍮の塗り（写真の無い画面の主ボタン）
    /// - 代表写真がある → 白（写真のある画面の主ボタン）
    nonisolated static func postButtonStyle(hasCover: Bool, hasLinked: Bool, postedHere: Bool) -> JPPillStyle {
        if hasLinked || postedHere { return .outline }
        // 主ボタンの色は共通の決まりで（写真のある画面は白・無い画面は真鍮）
        return .main(onPhoto: hasCover)
    }

    @ViewBuilder
    private var spotPhotos: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            // 写真が0枚の回は下の破線の札が見出しを持つ（同じことを二度言わない）
            if photosStage.phase != .noList && !showsEmptyPhotosCard && !holdsEmptyCard {
                // 数の書き方は撮影地の頁とそろえる（2026-12-21 判断:「この観光スポットの写真 12枚」）。
                // 表を待つ間と読めなかった回は、数を付けない
                SpotDetailParts.sectionHeader(photosStage.count(linked.count).map {
                    L("この観光スポットの写真 \($0)枚", "Photos here: \($0)")
                } ?? L("この観光スポットの写真", "Photos here"))
            }
            if linkedHasAuto || reservedPhotos.hasAuto {
                // 自動で結んだ写真を含むときだけ（案の板 SpotIOS・Web の `spot-auto-note`）。黒地の注記は text-3
                Text(SpotAutoLink.spotPageNote)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, JPSpace.m)
                    // 表を待つ間は行の高さだけ取る（届いたときに写真が下がらない）
                    .opacity(linkedHasAuto ? 1 : 0)
                    .accessibilityHidden(!linkedHasAuto)
                    .accessibilityIdentifier("spot.official.autoNote")
            }
            if postedHere {
                // 一覧は開いた時点の写しなので、上げた写真はすぐには並ばない。
                // 「まだありません」のままだと、上がっていないと思ってもう一度上げてしまう
                Text(L("投稿しました。この一覧に並ぶまで少し時間がかかります。",
                       "Posted. It may take a little while to appear here."))
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                    .padding(.horizontal, JPSpace.m)
            }
            if showsEmptyPhotosCard {
                emptyPhotosCard.viewTypeBoundary()
            } else if holdsEmptyCard {
                // 札の高さは文字の大きさで変わるので、同じ札を見せずに置いて場所を取る
                emptyPhotosCard
                    .viewTypeBoundary()
                    .hidden()
                    .accessibilityHidden(true)
                    .overlay {
                        RoundedRectangle(cornerRadius: JPRadius.l)
                            .fill(WebTheme.surface)
                            .padding(.horizontal, JPSpace.m)
                            .revealsLate()
                            .accessibilityHidden(true)
                    }
            } else {
                linkedGrid.viewTypeBoundary()
                if photosStage.phase == .unread && !keepsPhotoFrame {
                    photosRetryBand().viewTypeBoundary()
                }
                postButton
                    .viewTypeBoundary()
                    .padding(.horizontal, JPSpace.m)
            }
        }
        // 閉じたら「投稿を閉じた」を出す（`RootView` の投稿と同じ）。メニューのシートから
        // 来た回はホームの `onAppear` が走らず、自分の写真（今日のテーマの参加済みなど）が古いまま残った
        .sheet(isPresented: $showUpload, onDismiss: {
            // 撮った1枚は次の投稿に持ち越さない
            pendingCapture = nil
            TabRouter.shared.postSheetClosed()
        }) {
            NavigationStack { UploadView(spot: UploadSpotTarget(spot).announcing(firstAtOpen),
                                         onPosted: { count in
                // **この一覧に並ぶ投稿があったときだけ**（外した・遠い写真・下書き・範囲を
                // 絞った投稿では並ばないので言わない）
                if count > 0 { postedHere = true }
            }, initialCapture: pendingCapture,
            // 上がった写真をマイページ・ホームに先に並べる（`RootView` の投稿と同じ・`TabRouter.lastPosted`）
            onSaved: { TabRouter.shared.notePosted($0) }) }
        }
    }

    /// 写真の格子。表を待っていて、まだ並びそうな写真があるときは、同じ高さの骨組み
    @ViewBuilder
    private var linkedGrid: some View {
        if holdsPhotoGrid {
            PhotoGridBones(photos: reservedPhotos.photos)
        } else if keepsPhotoFrame {
            keptPhotoFrame.viewTypeBoundary()
        } else {
            photoGrid(linked)
        }
    }

    @ViewBuilder
    private func photoGrid(_ photos: [Photo]) -> some View {
        if !photos.isEmpty {
            PhotoGrid(photos: photos) { photo in
                PhotoDetailView(photo: photo, context: linked)
            }
        }
    }

    /// 表を読めなかったときの、骨組みと同じ高さの枠（本文を動かさない・`SpotPhotosStage.keepsFrame`）。
    /// 今ある写真を上から並べ、空いた所に帯を出す。見込んだ写真が全部並んでいて空きが無ければ、帯は写真の上端に重ねる
    @ViewBuilder
    private var keptPhotoFrame: some View {
        if linked.count >= reservedPhotos.photos.count {
            // 上端に重ねる（題と撮影地は写真の左下にあるので隠さない）
            ZStack(alignment: .top) {
                photoGrid(linked).viewTypeBoundary()
                photosRetryBand(skin: .glass)
                    .viewTypeBoundary()
                    .padding(.top, JPSpace.xs)
            }
        } else {
            let fitted = EditorialLayout.leading(linked, leavingLastRowOf: reservedPhotos.photos)
            ZStack(alignment: fitted.isEmpty ? .center : .top) {
                PhotoGridBones(photos: reservedPhotos.photos)
                    .viewTypeBoundary()
                    .hidden()
                    .accessibilityHidden(true)
                VStack(spacing: JPSpace.s) {
                    photoGrid(fitted).viewTypeBoundary()
                    photosRetryBand().viewTypeBoundary()
                }
            }
            .background {
                RoundedRectangle(cornerRadius: PhotoTile.corner)
                    .fill(WebTheme.surface)
                    .padding(.horizontal, PhotoGridBones.gap)
            }
        }
    }

    /// 写真を読み込めなかった帯。「もう一度」の答えを待つ間は、帯のままボタンだけを止める
    private func photosRetryBand(skin: JPStateBand.Skin = .card) -> some View {
        JPStateBand(kind: .partial,
                    title: linked.isEmpty ? L("写真を読み込めませんでした", "Couldn't load photos")
                                          : L("写真の一部を読み込めませんでした", "Couldn't load some photos"),
                    skin: skin,
                    isBusy: linksRetrying,
                    actionIdentifier: "spot.official.photosRetry",
                    action: {
                        linksRetrying = true
                        linksRetry += 1
                    })
            .padding(.horizontal, JPSpace.m)
    }

    /// 写真0枚の札
    private var emptyPhotosCard: some View {
        // **空を隠さない。** 紐づいた写真が無いことをそのまま言う。
        // v2 の板 SpotDetail の「写真0枚」: 破線の札に明朝 18 の見出し・13 の text-2・投稿のボタン
        // 2026-11-23（札 #710 の案7）: お願いする言い方に。見出し「まだ写真がありません」、本文「あなたの1枚が、
        // この場所の最初の写真になります」、ボタン「最初の1枚を投稿する」。破線は真鍮（黒地の上の合図）
        VStack(spacing: JPSpace.xs) {
            // 0 は数として出さない（2026-10-21・「（0）」と出ていた）。下の文とボタンが最初の1枚へ誘う
            Text(FirstPhoto.emptyTitle)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(FirstPhoto.emptyMessage)
                .font(.footnote)
                .lineSpacing(4)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            postButton
                .viewTypeBoundary()
                .padding(.top, JPSpace.xs)
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.vertical, JPSpace.xl)
        .frame(maxWidth: .infinity)
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l)
            .strokeBorder(WebTheme.accent.opacity(Self.emptyDashOpacity),
                          style: StrokeStyle(lineWidth: Self.emptyDashWidth, dash: [4, 4])))
        .padding(.horizontal, JPSpace.m)
    }

    /// 写真0枚の破線の札を出すか（表まで読めていて、紐づいた写真が無く、この画面から投稿していない）
    private var showsEmptyPhotosCard: Bool {
        photosStage.showsEmptyCard(shown: linked.count, postedHere: postedHere)
    }

    /// 写真の格子の場所を取って待っているか
    private var holdsPhotoGrid: Bool {
        photosStage.showsBones(shown: linked.count, expected: expectedPhotos.photos.count)
    }

    /// 読めなかったあとも、骨組みと同じ高さの枠を残しているか
    private var keepsPhotoFrame: Bool { photosStage.keepsFrame(expected: expectedPhotos.photos.count) }

    /// 上の札の場所だけを取るか（表を待っていて、並びそうな写真が無い）
    private var holdsEmptyCard: Bool { photosStage.holdsEmptyCard(postedHere: postedHere) }

    /// 「投稿」のボタンの字。**0枚のときは「最初の1枚を投稿」**（`SpotScreen.firstPhotoInvite` と同じ向き・2026-10-21）
    nonisolated static func postLabel(hasLinked: Bool) -> String {
        hasLinked ? L("この観光スポットの写真を投稿", "Post a photo of this spot")
                  : FirstPhoto.postLabel
    }

    /// 写真0枚の札の破線（札 #710 の案7の模型: 真鍮 60%・1.5）。黒地の上なので真鍮
    nonisolated static let emptyDashOpacity = 0.6
    nonisolated static let emptyDashWidth: CGFloat = 1.5

    /// 「この撮影スポットの写真を投稿」。
    /// owner「スポットの詳細からこのスポットの写真を上げたい」（2026-09-29）。
    /// 撮影地を入れた投稿画面を開き、保存で `spotId` を付ける
    private var postButton: some View {
        Button {
            // 「最初の1枚」と言ってよいかは、押した時点で0枚と読めていたかで決める（`FirstPhoto.announces`）
            firstAtOpen = FirstPhoto.announces(photosKnown: photosStage.phase == .ready, count: linked.count) && !postedHere
            SpotTalkReader.shared.stop()
            showUpload = true
        } label: {
            // 0枚と分かるまで「最初の1枚」と言わない。写真の場所を取って待つ間は、並んだあとと同じ形（届いたときに替わらない）
            Label(Self.postLabel(hasLinked: !photosStage.invitesFirst(shown: linked.count)), systemImage: "camera")
                .jpPillButton(Self.postButtonStyle(hasCover: shown.photo != nil,
                                                   hasLinked: !linked.isEmpty || holdsPhotoGrid || keepsPhotoFrame,
                                                   postedHere: postedHere))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("spot.official.post")
    }

    @ViewBuilder
    private var nearbySpots: some View {
        let near = nearby
        if !near.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                SpotDetailParts.sectionHeader(L("近くの観光スポット", "Nearby spots"))
                // v2 の板 SpotDetail: 札に入れず、行の上に白 8% の線（最後の行は下にも）
                VStack(spacing: 0) {
                    ForEach(Array(near.enumerated()), id: \.element.spot.id) { index, item in
                        NavigationLink {
                            OfficialSpotView(spot: item.spot, spots: spots, photos: photos, photosKnown: photosKnown)
                        } label: {
                            nearbyRow(item.spot, km: item.km).viewTypeBoundary()
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .top) { JPCardDivider() }
                        .overlay(alignment: .bottom) { if index == near.count - 1 { JPCardDivider() } }
                    }
                }
                .padding(.horizontal, JPSpace.m)
            }
        }
    }

    /// 海外の観光スポットの、その国の一覧への行（2026-12-23）。頁に国の名前が出ていなかったので、国旗と一緒にここで言う
    @ViewBuilder
    private var countrySpots: some View {
        if let country = shown.countryAbroad {
            NavigationLink {
                PlaceSpotListView(kind: .country(country), spots: spots, photos: photos, photosKnown: photosKnown)
            } label: {
                HStack(spacing: JPSpace.s) {
                    CountryFlagImage(country: country, width: 28)
                    Text(L("\(country)の観光スポット", "Spots in \(country)"))
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: JPSpace.xs)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Self.nearbyRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .overlay(alignment: .top) { JPCardDivider() }
            .overlay(alignment: .bottom) { JPCardDivider() }
            .padding(.horizontal, JPSpace.m)
            .accessibilityIdentifier("spot.official.country")
        }
    }

    /// 近くの1行（**v2 の板 SpotDetail**: 明朝の名前 → 13 の text-3 の等幅の距離・高さ 56）。
    /// 板の行に無い右の矢印は残す（行き先がある行の合図）。v1 の左の印（mappin）は外した
    private func nearbyRow(_ other: OfficialSpot, km: Double) -> some View {
        HStack(spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(other.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                if other.isDraft {
                    Text(L("下書き", "Draft"))
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                }
            }
            Spacer(minLength: JPSpace.xs)
            // **距離は計算したもの。** 言い方は「近くの写真」と同じ関数（`NearbyPhotos.label`）
            Text(NearbyPhotos.label(km: km))
                .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text3)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
        }
        .frame(minHeight: Self.nearbyRowHeight)
        .contentShape(Rectangle())
    }

    /// 近くの撮影スポットの行の高さ（板 56）
    nonisolated static let nearbyRowHeight: CGFloat = 56
}

extension OfficialSpotView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る・`PhotoDetailView.typeSegments` と同じ形）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = OfficialSpotView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page }),
            ("pageLoads", D.type { (v: V) in v.pageLoads }),
            ("pageScroll", D.type { (v: V) in v.pageScroll }),
            ("sendSheet", D.type { (v: V) in v.sendSheet }),
            ("heroPhoto", D.type { (v: V, p: SpotImage) in v.heroPhoto(p) }),
            ("heroWaiting", D.type { (v: V) in v.heroWaiting }),
            ("heroMap", D.type { (v: V) in v.heroMap }),
            ("header", D.type { (v: V, b: Bool) in v.header(onPhoto: b) }),
            ("draftNotice", D.type { (v: V, s: String) in v.draftNotice(s) }),
            ("actions", D.type { (v: V) in v.actions }),
            ("actionButton", D.type { (v: V, a: SpotScreen.OfficialAction) in v.actionButton(a) }),
            ("summary", D.type { (v: V) in v.summary }),
            ("bodySections", D.type { (v: V) in v.bodySections }),
            ("samplesSection", D.type { (v: V) in v.samplesSection }),
            ("composeEntry", D.type { (v: V) in v.composeEntry }),
            ("sampleCard", D.type { (v: V, s: SpotSample) in v.sampleCard(s) }),
            ("lightSection", D.type { (v: V) in v.lightSection }),
            ("lightDateBar", D.type { (v: V, s: String) in v.lightDateBar(s, note: nil) }),
            ("lightBlock", D.type { (v: V, b: SpotLight.Block) in v.lightBlock(b, guides: []) }),
            ("guideGroup", D.type { (v: V, s: String) in v.guideGroup(s, rows: []) }),
            ("compositionCatalogLink", D.type { (v: V) in v.compositionCatalogLink }),
            ("highlightList", D.type { (v: V, l: [String]) in v.highlightList(l) }),
            ("seasonGroup", D.type { (v: V, s: [SpotBody.Seasonal]) in v.seasonGroup(s) }),
            ("checkLine", D.type { (v: V) in v.checkLine }),
            ("spotPhotos", D.type { (v: V) in v.spotPhotos }),
            ("linkedGrid", D.type { (v: V) in v.linkedGrid }),
            ("photoGrid", D.type { (v: V, p: [Photo]) in v.photoGrid(p) }),
            ("keptPhotoFrame", D.type { (v: V) in v.keptPhotoFrame }),
            ("photosRetryBand", D.type { (v: V) in v.photosRetryBand() }),
            ("emptyPhotosCard", D.type { (v: V) in v.emptyPhotosCard }),
            ("postButton", D.type { (v: V) in v.postButton }),
            ("nearbySpots", D.type { (v: V) in v.nearbySpots }),
            ("nearbyRow", D.type { (v: V, s: OfficialSpot) in v.nearbyRow(s, km: 0) }),
            ("countrySpots", D.type { (v: V) in v.countrySpots }),
        ]
    }
}

/// スポットの写真の出典の1行「写真: 作者 / ライセンス」。**1本の文字のまま**
/// （折り返し・行数・揃えは呼ぶ側の指定どおり）、部分にリンクを付ける
/// （`SpotImage.linkedCredit`: 作者 → 出典のページ・ライセンス → 文面）。
/// リンクは真鍮（owner「デザインの箇所は白より真鍮色が好き」（2026-09-29））。写真の下の黒地の行
/// 出典の1行を1つの当たり（高さ・幅 44pt 以上）にして、`links` を開く（2026-10-03・`CreditLink` の注記）。
/// 行き先が1つならそのまま開き、2つ以上ならメニューで選ぶ。0件なら押せない1行のまま。
/// `label` の見た目は変えない。文中のリンクは押させない（1行全体の当たりと取り合う）——色は文中のリンクのまま
struct CreditLinksMenu<Label: View>: View {
    let links: [CreditLink]
    /// 読み上げの名前（出典の1行の文字）
    let accessibilityLabel: String
    /// 当たりを広げたとき、字を置く位置
    var alignment: Alignment = .topLeading
    @ViewBuilder let label: () -> Label

    var body: some View {
        if links.count == 1, let only = links.first {
            Link(destination: only.url) { tapArea }
                .accessibilityLabel(accessibilityLabel)
                .accessibilityHint(only.label)
        } else if links.count > 1 {
            Menu {
                ForEach(links) { link in
                    Link(link.label, destination: link.url)
                }
            } label: {
                tapArea
            }
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(L("開くページを選べます", "Choose a page to open"))
        } else {
            label()
        }
    }

    private var tapArea: some View {
        label()
            .allowsHitTesting(false)
            .frame(minWidth: CreditLink.tapHeight, minHeight: CreditLink.tapHeight, alignment: alignment)
            .contentShape(Rectangle())
    }
}

struct SpotImageCredit: View {
    let photo: SpotImage

    var body: some View {
        Text(photo.linkedCredit)
            .tint(WebTheme.accent)
    }
}

/// 撮影スポットの「作例を重ねて撮る」から投稿へ進むか（2026-10-14）。
/// 撮る画面を閉じたとき、「投稿」で撮った1枚を受け取っていれば投稿画面を開く。
/// 閉じるボタンで閉じた回（受け取っていない）は開かない
enum SpotComposePost {
    static func opensUpload(_ capture: CameraCapture?) -> Bool { capture != nil }
}

/// 撮影スポットの頁の「構図一覧を見る ›」（札 #519・提案「旅の道具の置き場」第5版の仕様 4）。
/// 出すのは構図のヒントがある撮影スポットだけ（ヒントの下に置くので、ヒントが無ければ置き場が無い）
enum SpotCompositionLink {
    static func shows(tips: [String]) -> Bool { !tips.isEmpty }
    /// 字の後ろの「›」は外へ出ない印（公式サイトの「↗」と分ける）
    static var title: String { L("構図一覧を見る ›", "See composition guide ›") }
    /// 読み上げでは「›」を読ませない
    static var spokenLabel: String { L("構図一覧を見る", "See composition guide") }
    static let identifier = "spot.compositionCatalog"
}
