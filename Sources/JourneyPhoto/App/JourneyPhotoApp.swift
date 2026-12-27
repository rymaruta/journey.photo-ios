import SwiftUI
import UIKit
import UserNotifications
// Linux では URLCache が別モジュールに居る（iOS では何も起きない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// **`@main` は Xcode のビルドだけ。** SPM（Linux での型検査）では
// ライブラリとして読むので、付いたままだとテスト実行子の `main` と衝突する。
// `SWIFT_PACKAGE` は SwiftPM が自動で定義し、Xcode は定義しない
#if !SWIFT_PACKAGE
@main
#endif
struct JourneyPhotoApp: App {

    @StateObject private var auth = AuthStore()
    @StateObject private var environment = AppEnvironment()
    @StateObject private var consent = LegalConsent()
    @StateObject private var favorites = FavoritesStore()
    /// サーバーが答えたいいねの数。**詳細で押した数をホームにも出す**
    @StateObject private var likeCounts = LikeCountStore()
    /// 保存（ブックマーク）の控え。**いいねとは別の入れ物**
    @StateObject private var savedPhotos = SavedPhotosStore()
    @StateObject private var hidden = ModerationStore()
    @StateObject private var joinedAlbums = JoinedAlbumsStore()
    /// 「行きたい」スポットの控え。**ログイン中はサーバーが本体**（`/user/spots`・`WishlistSync`）
    @StateObject private var wishlist = WishlistStore()
    /// ストーリーの書きかけ。**この端末にだけ残る**（サーバーに口が無い）
    @StateObject private var storyDrafts = StoryDraftStore()
    /// 見たストーリー（輪の色）。**サーバーに口が無いので端末に覚える**
    @StateObject private var seenStories = SeenStoriesStore()
    @StateObject private var push = PushCenter()
    /// 短い知らせ（Web の `useToast`）。**1つだけ出す**
    @StateObject private var toasts = ToastCenter()
    /// Pro（定期購入）の StoreKit の窓口。**起動直後から取引を聞く**（`StoreService.start`）
    @StateObject private var store = StoreService()
    /// 電波なしで使える旅（Pro・板 72）。**保存は画面ではなくここが持つ**（画面を移っても続く）
    @StateObject private var offlineTrips = OfflineTripStore()
    /// 電波があるか（`NWPathMonitor`）。圏外の旅の画面の出し分けに使う
    @StateObject private var connectivity = Connectivity()
    /// メッセージの受信箱の控え（札 #505・2026-11-10）。ホームの吹き出しの点と受信箱が同じ1つを見る
    @StateObject private var messages = DMInboxStore()
    /// **APNs のトークンは `UIApplicationDelegate` にしか返ってこない。**
    /// SwiftUI だけでは受け取れないので、この1本だけ UIKit を繋ぐ
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var configurationError: String? = nil
    @Environment(\.scenePhase) private var scenePhase
    /// 裏に入ったか（前面に戻ったときの通知の宛先の合わせ直しを、裏から戻った回だけにする）
    @State private var wentToBackground = false
    /// 端末の控え（ブロック・保存・いいね・行きたい場所）をサーバーに合わせる係。最後に合わせた時刻を持つ
    @State private var accountSync = AccountListSync()

    init() {
        // 起動の区間の始め（最初の画面で終える・`PerfSignpost`・2026-10-31 札 #429）
        PerfSignpost.beginLaunch()
        // UI テストのときだけ: 起動直後の動きの記録の0ms をここに合わせ、メインスレッドの停止の見張りを始める
        // （`PerfRecorder`・札 #435 / #429。無効のときは何もしない）
        PerfRecorder.shared.markLaunch()
        PerfStallWatcher.shared.start()
        // 起動の各段の時刻（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429。測るだけ）
        PerfRecorder.shared.event("app.init.start")
        // App Store の画面写真の見本（`-JPStoreDemo YES`・Debug のみ・札 #604）。どの通信より先に答え手を入れる
        #if DEBUG
        StoreDemo.install()
        // UI テストだけ: 前の試験の「フォロー中をどこまで見たか」を空にする（`-JPPreviewForgetFollowingSeen`・2026-11-28）
        PreviewSession.forgetFollowingSeenIfAsked()
        #endif
        JourneyPhotoApp.configureImageCache()
        PerfRecorder.shared.event("app.init.imageCache")
        // 選んでいるタブを真鍮に（`TabBarStyle`。TabView の tint だけでは中身の白に負ける）
        TabBarStyle.apply()
        PerfRecorder.shared.event("app.init.tabBarStyle")
        // 消したとおまわり号の、端末全体の控えを1回だけ消す（2026-11-23・札 #709。2回目からは鍵を1つ読むだけ）
        LeftoverCamperData.removeDeviceDataOnce()
        defer { PerfRecorder.shared.event("app.init.end") }
        do {
            try AuthGateway.configure()
            PerfRecorder.shared.event("app.init.authGateway")
        } catch {
            // ここで落とさない。ログインが要らない画面（公開ギャラリー）は
            // 出せるので、**アプリを起動できなくする方が損**
            _configurationError = State(initialValue: String(describing: error))
        }
    }

    /// 一度見た写真は圏外でも出したい。
    ///
    /// `AsyncImage` は `URLSession.shared`（＝`URLCache.shared`）を使うので、
    /// ここを広げるだけで効く。**Web 側の Service Worker が画像を別の
    /// 入れ物に 80件だけ控えているのと同じ役目**（`public/sw.js`）。
    /// 端末側は容量で押し出してくれるので、件数ではなく容量で切る。
    ///
    /// 撮影スポットの縮小版（`SpotImage.smallURL`・1枚 数十KB）もここに入る——一覧を
    /// 開き直しても読み直さない。**使い回せるかはサーバーの `Cache-Control` 次第**
    /// （2026-10-08 に見た `/images/spots/*.jpg` は `public, max-age=3600` と `ETag`・`Last-Modified`。
    /// 1時間は通信なしで出し、過ぎたら条件付きの取得で 304 なら本体を読み直さない）
    private static func configureImageCache() {
        // Linux の corelibs は `diskPath` が必須。iOS では省略できる
        #if canImport(Darwin)
        URLCache.shared = URLCache(
            memoryCapacity: imageCacheMemoryBytes,
            diskCapacity: imageCacheDiskBytes
        )
        #else
        URLCache.shared = URLCache(
            memoryCapacity: imageCacheMemoryBytes,
            diskCapacity: imageCacheDiskBytes,
            diskPath: nil
        )
        #endif
    }

    /// 画像の控えの容量（メモリ 32MB・ディスク 256MB）。既定（メモリ 512KB 前後・ディスク 10MB 前後）
    /// では、地図の一覧の丸い写真が数十枚で押し出される
    static let imageCacheMemoryBytes = 32 * 1024 * 1024
    static let imageCacheDiskBytes = 256 * 1024 * 1024

    /// 「見せない」を公開一覧の側へ渡す。
    ///
    /// 出すところ（`PublicGalleryService`）で落とすので、ギャラリー・検索・
    /// 地図・近くの写真・お気に入りの**全部に一度に効く**。
    private func applyModeration() async {
        await environment.gallery.setHidden(hidden.snapshot)
    }

    /// 写真の本体を送り終えたのに、アプリが消されて誰も save しなかった鍵を片付ける
    /// （`BackgroundTransfer` の注記）。**ログインしているその人の鍵だけ**——片付けは本人の鍵しか
    /// 消せない（`upload.ts` の `discardUpload`）。保存済みの写真が使っている鍵はサーバーが消さない（409）。
    /// 確かめられなかった鍵（圏外・401・503）は控えに残り、次に裏から戻ったときに送り直す
    private func discardOrphanTransfers() {
        guard let userId = auth.userId else { return }
        let uploads = environment.uploads
        Task {
            await BackgroundTransfer.shared.discardOrphans(owner: userId) { key in
                await uploads.discardOrphan(key: key)
            }
        }
    }

    /// 公開範囲を絞った写真の取り口を、公開一覧へ渡す。
    ///
    /// **ログアウトしたら外す。** 外さないと、次にこの端末を使う人の画面に
    /// 前の人あての「フォロワーのみ」が出る（控えも `setRestrictedLoader`
    /// が捨てる）。未ログインでは口そのものが 401 なので、入れない。
    private func applyRestrictedFeed() async {
        guard auth.userId != nil else {
            await environment.gallery.setRestrictedLoader(nil)
            return
        }
        let photos = environment.photos
        await environment.gallery.setRestrictedLoader { try await photos.restrictedFeed() }
    }

    /// 端末に控えを持つ一覧（ブロック・保存・いいね・行きたい場所）
    private var accountStores: AccountListSync.Stores {
        AccountListSync.Stores(hidden: hidden, saved: savedPhotos, favorites: favorites, wishlist: wishlist)
    }

    /// 端末の控えをサーバーに合わせる。**起動・ログインの直後と、裏から戻ったときの両方がここを通る**
    /// （順番と書き方は `AccountListSync.run`）。
    ///
    /// - Parameter marks: 最初の await の前に取った印（`AccountListSync.marks`）
    private func syncAccountLists(owner: String, marks: AccountListSync.Marks,
                                  beforeWishes: () async -> Bool = { true }) async {
        let auth = auth
        let wishlist = wishlist
        let services = environment
        await accountSync.run(
            owner: owner, marks: marks, stores: accountStores,
            server: AccountListSync.Server(
                blocks: { try await services.moderation.blocks().blockedIds },
                saves: { try await services.saves.mySaves() },
                likes: { try await services.social.myLikedPhotoIds() },
                wishes: { mark in
                    await WishlistSync.sync(owner: owner, since: mark, store: wishlist, service: services.savedSpots,
                                            isCurrent: { auth.userId == owner })
                }),
            isCurrent: { auth.userId == owner },
            blocksApplied: { await applyModeration() },
            beforeWishes: beforeWishes)
    }

    /// いいね・保存の一覧を合わせ終えたので、ログインの前に押したいいね・保存を済ませる（`SignInReactions`）
    private func finishSignInReactions(for owner: String) {
        guard !Task.isCancelled, auth.userId == owner else { return }
        let auth = auth
        let services = environment
        let favorites = favorites
        let savedPhotos = savedPhotos
        let likeCounts = likeCounts
        let toasts = toasts
        SignInReactions.shared.listsRead(for: owner) { followUp, me in
            guard auth.userId == me else { return }
            await SignInReactions.perform(followUp, me: me, favorites: favorites, savedPhotos: savedPhotos,
                                          likeCounts: likeCounts, toasts: toasts,
                                          like: { try await services.social.like(photoId: $0) },
                                          save: { try await services.saves.save(photoId: $0) })
        }
    }

    var body: some Scene {
        WindowGroup {
            // 最初の画面を組み始めた時刻（`@StateObject` の中身はここで初めて作られる）
            let _ = PerfRecorder.shared.event("app.body")
            RootView(configurationError: configurationError)
                // 起動の区間の終わり（1回だけ・見た目は変えない・`PerfSignpost`）
                .onAppear { PerfSignpost.endLaunch() }
                .environmentObject(auth)
                .environmentObject(environment)
                .environmentObject(consent)
                .environmentObject(favorites)
                .environmentObject(likeCounts)
                .environmentObject(savedPhotos)
                .environmentObject(hidden)
                .environmentObject(joinedAlbums)
                .environmentObject(wishlist)
                .environmentObject(storyDrafts)
                .environmentObject(seenStories)
                .environmentObject(push)
                .environmentObject(toasts)
                // 知らせを出すだけの画面は見張らない口で受ける（`ToastSender`・2026-12-13）
                .environment(\.toastCenter, toasts)
                .environmentObject(store)
                .environmentObject(offlineTrips)
                .environmentObject(connectivity)
                .environmentObject(messages)
                // すれちがい（2026-10-16）。電波は画面の無い起動でもカードを受け取るので、
                // `AppDelegate` の起動から居る1つ（`PassStore.shared`）を配る
                .environmentObject(PassStore.shared)
                .task { connectivity.start() }
                // 設定で写真への保存を許可してアプリが終わった回の続きと、人が替わったときの後始末（`PhotoSaveCenter`）
                .task(id: auth.state) {
                    guard !auth.isResolving, !auth.isSignedOutUncertain else { return }
                    switch await PhotoSaveCenter.shared.use(userId: auth.userId) {
                    case .saved(let text)?: toasts.show(text)
                    case .failed(let text)?: toasts.show(text, kind: .failure)
                    case nil: break
                    }
                }
                // 前の起動が残した一時ファイル（動画・編集の元）を片づける。起動の山が過ぎてから、画面の処理の外で1回
                .task {
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                    guard !Task.isCancelled else { return }
                    await Task.detached(priority: .background) { _ = TempFileSweep.run() }.value
                }
                // 意見箱: 電波が戻ったら、圏外で残した下書きを送る（2026-11-11 札 #546）。ログインの確認中は待つ
                .onChange(of: connectivity.isOffline) { _, offline in
                    // 下書きの写真の撮影地も、圏外で AI に頼めなかった続きを探す（2026-12-26）
                    if !offline {
                        PhotoPlaceAI.shared.backOnline()
                        DraftPlaceFinder.shared.lookAgain()
                    }
                    guard !offline, !auth.isResolving, !auth.isSignedOutUncertain else { return }
                    FeedbackOutboxRunner.flush(environment: environment, userId: auth.userId)
                    // 送れていない旅行プランの直しも送る（2026-12-22）
                    TripPlanUnsentCenter.shared.sendWaiting(trips: environment.trips, toasts: toasts)
                }
                // すれちがいの設定が変わったら、旅のトランクに入れた乗車券を揃える（本人がオンにしたときだけ置き、
                // 外れたら外す・断られたら一言・`TrunkTicketSync`）。設定の画面に頼らず、変えた所の後ろで必ず走る
                .task {
                    let trunk = environment.trunk
                    let toasts = toasts
                    PassStore.shared.onSettingsChanged = { userId, settings in
                        Task { @MainActor in
                            let refusal = await TrunkTicketSync.shared.sync(userId: userId, settings: settings, service: trunk)
                            // 設定の行が出ている間は、行に訳を出すので帯は出さない
                            if let refusal, TrunkTicketSync.shared.shouldToast { toasts.show(refusal, kind: .failure) }
                        }
                    }
                }
                .task { await auth.restore() }
                // **取引は起動直後から聞く**（Apple の決まり。更新・別の端末での購入・返金が届く）。
                // サーバーへ渡し終えたら、マイページ・設定がプロフィールを読み直す
                .task {
                    let auth = auth
                    let purchases = environment.purchases
                    store.configure(currentUserId: { auth.userId },
                                    submit: { await purchases.submit(signedTransaction: $0) },
                                    heldBadgeKeys: { Set((MyProfileCache.shared.profile(for: auth.userId)?.earnedBadges.byKey ?? [:]).keys) },
                                    onDelivered: { auth.noteProfileChanged() })
                    store.start()
                }
                // 🔴 **退会の途中で止まったアカウント**（自分のプロフィールが 410）。サーバーの
                // データは消えているので、使い続ける道は無い——残り（サーバーの退会の
                // やり直し・Cognito の削除・端末の控え）を済ませる一択にする
                // （`AuthStore.finishPendingDeletion`）
                .alert(L("退会の手続きが途中です", "Account deletion is unfinished"),
                       isPresented: Binding(
                           get: { auth.deletionPending && !auth.isFinishingDeletion },
                           set: { _ in })) {
                    Button(L("完了する", "Finish")) {
                        let account = environment.account
                        auth.startFinishingDeletion(
                            deleteServerData: { try await account.deleteAccount() },
                            releaseDevice: { await push.signingOut(accountDeleted: true) })
                    }
                } message: {
                    Text(auth.deletionFailure
                         ?? L("退会の手続きが途中です。完了します", "Your account deletion didn't finish. We'll complete it now."))
                }
                // **前面に戻るたびに通知の宛先を合わせ直す。** 圏外で「受け取らない」を
                // 押して外せなかった回は、ログイン状態が変わるまでやり直されず、
                // 止めたはずの通知が届き続けた（預け損ねも同じ）。確認中・ID が取れ
                // なかっただけのログアウトでは触らない（下の `.task(id: auth.state)` と同じ）
                // **裏から戻ったときだけ**（通知センター・許可のダイアログから戻る
                // inactive → active では走らせない）。裏から戻るときも background →
                // inactive → active と進み、active の直前は inactive なので、`old` ではなく
                // 裏に入ったことを覚えておく。見張りを通ったときの人で呼ぶ
                .onChange(of: scenePhase) { _, phase in
                    // すれちがい: 前面／背面で「いま交換してよいか」を決め直す（「開いている間」は背面で止める）
                    if phase == .active { PassCoordinator.shared.setForeground(true) }
                    if phase == .background { PassCoordinator.shared.setForeground(false) }
                    if phase == .background { wentToBackground = true }
                    // 前に居るまま終わったときの足跡（札 #596・`ExitTrail`）。背面での終わりは数えない
                    if phase == .background { ExitTrail.enteredBackground() }
                    // 下書きの写真の撮影地を探す係: 裏では短い猶予の間だけ続ける（2026-12-26）
                    if phase == .background { DraftPlaceFinder.shared.enteredBackground() }
                    if phase == .active, wentToBackground {
                        DraftPlaceFinder.shared.becameActive()
                        PlacePartsCenter.shared.wake()
                    }
                    if phase == .active { ExitTrail.mark("app.active") }
                    guard phase == .active, wentToBackground else { return }
                    wentToBackground = false
                    guard !auth.isResolving, !auth.isSignedOutUncertain else { return }
                    let userId = auth.userId
                    Task {
                        await push.use(userId: userId)
                        // 前の同期から30分以上なら、ブロック・保存・いいね・行きたい場所を取り直す（`AccountListSync`）。
                        // 待っている間に押した分も残すよう、印は取りに行く直前に取る
                        guard let userId, auth.userId == userId, accountSync.returned(owner: userId) else { return }
                        let recent = Date().addingTimeInterval(-AccountListSync.recentEdits)
                        await syncAccountLists(owner: userId,
                                               marks: AccountListSync.marks(of: accountStores, keepingSince: recent))
                    }
                    discardOrphanTransfers()
                    // 意見箱の送れていない下書きを送り直す（2026-11-11 札 #546・`FeedbackOutbox`）
                    FeedbackOutboxRunner.flush(environment: environment, userId: userId)
                    // 送れていない旅行プランの直しも送る（2026-12-22）
                    TripPlanUnsentCenter.shared.sendWaiting(trips: environment.trips, toasts: toasts)
                    // **渡し損ねた購入も、裏から戻るたびに送り直す**（2026-10-09 判断）。買った時に圏外・
                    // サーバーの不調だった回は、案内に「アプリを開いたときに自動でやり直します」と出すが、
                    // 送り直すのはログインした時（人が決まるたびに走る下の task）と、起動し直した時に
                    // `Transaction.updates` が届け直す分だけだった——アプリを閉じずに裏から戻しても
                    // Pro にならず、支払ったのに使えないままだった
                    if userId != nil, PreviewSession.userId == nil {
                        Task { await store.deliverUnfinished() }
                    }
                }
                // **ログイン状態が変わるたびに読み直す。** `.task` のままだと
                // 起動時に1回しか走らず、あとからログインした人には
                // **未ログインのときの鍵で読んだ控え**が見えたままになる
                // （同じ端末を別の人が使うと、その人のハートとブロックが
                //  こちらに出る——`FavoritesStore` が warn している事故そのもの）
                // 🔴 **投稿した本人でなくなったら、裏で送っている残りを捨てる**
                // （別の人のアカウントで前の人のストーリーを出さない）。
                // **ログインの確認が終わるまでは照らさない**——送り終えていない並びは
                // 端末から戻るので、起動直後の「まだ分からない（nil）」で捨てると、
                // 強制終了から戻した投稿が毎回消える。ログアウト（確認中→未ログイン）
                // は `userId` が nil のまま変わらないので、`state` で見る
                .task(id: auth.state) {
                    let stories = environment.stories
                    let auth = auth
                    let drafts = storyDrafts
                    // 写真の投稿を裏で送る係の知らせの口（「投稿しました　カードにする」「送れませんでした　もう一度」・案 B2）
                    PostUploadCenter.shared.configure(toasts: toasts, currentUserId: { auth.userId })
                    // 投稿の知らせを場所で言い替える（札 #710 の案1・7）。行きたい場所の控えと観光スポットの索引を読む
                    let wishes = wishlist
                    let spotService = environment.spots
                    // 要らない回は読まず、読むときも短い上限まで（`PostedPlaceNotice.resolve`・2026-11-23 確かめ役の指摘）
                    PostUploadCenter.shared.placeNotice = { posted, spot, postedToSpot, ownerId, known in
                        await PostedPlaceNotice.resolve(posted: posted, wishKeys: wishes.spotIds, spot: spot,
                                                        postedToSpot: postedToSpot, ownerId: ownerId, known: known,
                                                        memory: WishVisitMemory(),
                                                        fetch: { [spotService] in await spotService.fetchIndexRows() })
                    }
                    // 投稿の知らせに、その県の自分の写真の列を足す（頁32 下の案8）。今ある口を読むだけ（`PostedShelf.resolve`）
                    let photoService = environment.photos
                    PostUploadCenter.shared.postedShelf = { posted, known in
                        await PostedShelf.resolve(posted: posted, known: known,
                                                  mine: { [photoService] in try? await photoService.myPhotos() },
                                                  index: { [spotService] in await spotService.fetchIndexRows() })
                    }
                    // 端末の中で撮影地が分からなかった写真を AI に見せる口（許した人だけ・`PhotoPlaceConsent`）。UI テストからは送らない
                    if PreviewSession.userId == nil {
                        let photoPlace = PhotoPlaceService(api: environment.api)
                        PhotoPlaceAI.shared.send = { try await photoPlace.find($0, for: $1) }
                    } else if PreviewSession.asksPhotoPlace {
                        PhotoPlaceAI.shared.send = { _, _ in try await PreviewPlaceCandidates.reply() }
                    }
                    // 撮影地を探す部品を裏で落とす係（許した人だけ、Wi-Fi のときだけ・2026-12-27）。UI テストでは落とさない、動かさない
                    if PreviewSession.userId == nil {
                        PlaceMatcher.load = { await PlacePartsCenter.shared.currentMatcher() }
                        PlacePartsCenter.shared.start(.init(base: AppConfig.siteBaseURL.appendingPathComponent("app/data/photo-match"),
                                                            isUnmetered: { [connectivity] in connectivity.isUnmetered },
                                                            onReady: { DraftPlaceFinder.shared.lookAgain() }))
                        PhotoPlaceConsent.shared.onDecline = { PlacePartsCenter.shared.disallowed() }
                        connectivity.onUnmeteredChange = { PlacePartsCenter.shared.wake() }
                        PlacePartsCenter.shared.wake()
                    }
                    // 下書きの写真の撮影地を裏で探す係（2026-12-26）。UI テストでは、見本を出す回だけ動かす
                    if PreviewSession.userId == nil || PreviewSession.showsPlaceCandidates {
                        DraftPlaceFinder.shared.makeSearch = { [spotService] in
                            PreviewPlaceCandidates.search(spots: spotService) ?? PlaceCandidateSearch(spots: spotService, qos: .background)
                        }
                        PhotoPlaceConsent.shared.onAccept = {
                            DraftPlaceFinder.shared.lookAgain()
                            PlacePartsCenter.shared.allowed()
                        }
                        DraftPlaceOffer.shared.isOffline = { [connectivity] in connectivity.isOffline }
                        DraftPlaceOffer.shared.isToastShown = { [toasts] in toasts.current != nil }
                        DraftPlaceFinder.shared.userChanged(to: auth.userId)
                    }
                    // ストーリーを裏で送る係。様子（送っています・載せました・送れませんでした）は知らせで出す（板 P41 案3）
                    StoryUploadCenter.shared.configure(
                        toasts: toasts,
                        currentUserId: { auth.userId },
                        send: { job, record in
                            guard let ownerId = auth.userId else { throw APIError.notAuthenticated }
                            try await stories.post(job, ownerId: ownerId, record: record)
                        },
                        discardUpload: { key in await stories.discardUpload(key: key) },
                        // 起動し直して送り終えたら、その投稿の元の下書きを片づける
                        // （送っている間に保存し直した別の下書きは消さない）
                        clearDraft: { stamp in
                            if drafts.draft?.savedAt == stamp { drafts.clear() }
                            // 下書きは何件にもなる（2026-10-29・#400）: 同じ印（保存した時刻）の下書きを片づける
                            if let userId = auth.userId { DraftLibrary.shared.clearStory(stamp: stamp, for: userId) }
                        })
                    // 起動時に本人の ID が取れなかっただけのログアウト（`isSignedOutUncertain`）
                    // でも捨てない——通知の宛先と同じ扱い。捨てると、圏外で起動した
                    // だけで強制終了から戻した送信待ちが消え、「もう一度送る」も出ない
                    guard !auth.isResolving, !auth.isSignedOutUncertain else { return }
                    // **期限切れのログアウトでも捨てない**（同じ人が入り直せば送り直せる）。
                    // 別の人が入ったときは、その人の ID で `userChanged` が捨てる
                    // **ここで終わらない**——下の意見箱の下書きは、期限切れのまま開き直した回にも送る
                    if auth.userId != nil || !auth.signedOutByExpiry {
                        StoryUploadCenter.shared.userChanged(to: auth.userId)
                        // 写真の投稿も同じ（裏で送る係・2026-11-18 案 B2）。別の人が入ったら持っている投稿を手放す
                        PostUploadCenter.shared.userChanged(to: auth.userId)
                    }
                    discardOrphanTransfers()
                    // 意見箱: 起動し直した直後（ログインの確かめが済んだ時）にも、送れていない下書きを1回送る
                    // （2026-11-11 確かめ役の指摘。前面に戻る・電波が戻るだけだと、閉じて開き直した回に送らない）
                    FeedbackOutboxRunner.flush(environment: environment, userId: auth.userId)
                    // 送れていない旅行プランの直しも送る（2026-12-22）
                    TripPlanUnsentCenter.shared.sendWaiting(trips: environment.trips, toasts: toasts)
                }
                // 電波なしで使える旅の置き場を人に合わせる。**圏外で起動して本人の ID が取れなかった回は、
                // 前に使っていた人の置き場を出す**（圏外で使うための機能なので、圏外の起動で消えては困る）。
                // 期限切れのログアウトも同じ人が入り直すことが多いので切り替えない
                .task(id: auth.state) {
                    let probe = PerfRecorder.shared.beginTask("offlineTrips")
                    defer { PerfRecorder.shared.endTask(probe) }
                    guard !auth.isResolving else { return }
                    if auth.isSignedOutUncertain {
                        offlineTrips.useLastUser()
                        return
                    }
                    if auth.userId == nil, auth.signedOutByExpiry { return }
                    offlineTrips.use(userId: auth.userId)
                }
                // すれちがいの帳と設定も人に合わせる。圏外で ID が取れなかった回だけ前の人のまま
                // （起動の `PassCoordinator.launch` が読んだ人）。人が替われば電波を決め直す（前の人の乗車券を出さない）
                .task(id: auth.state) {
                    let probe = PerfRecorder.shared.beginTask("pass")
                    defer { PerfRecorder.shared.endTask(probe) }
                    guard !auth.isResolving, !auth.isSignedOutUncertain else { return }
                    #if DEBUG
                    // 前の起動（UI テスト）が入れた見本の帳は、見本なしの起動で消す（`PassStore.discardPreviewSeed`）
                    PassStore.shared.discardPreviewSeed(seeding: PreviewSession.passSample)
                    #endif
                    // 期限切れのログアウトでも電波は止める（帳は端末に残り、入り直せば読み戻す）
                    PassStore.shared.use(userId: auth.userId)
                    // 起動したときの前面は `onChange(of: scenePhase)` に来ないので、ここで渡す
                    PassCoordinator.shared.setForeground(scenePhase == .active)
                    // 見本のカード（絵の撮影・Debug のみ）
                    if PreviewSession.passSample, auth.userId != nil {
                        let all = (try? await environment.gallery.fetchPhotos()) ?? []
                        let picked = all.filter { PassExchange.isPublicCard($0) && ($0.userId ?? $0.uploadedBy) != auth.userId }
                            .prefix(7)
                        PassStore.shared.seedPreview(photos: Array(picked))
                    }
                }
                // **`userId` ではなく状態で見る。** 起動直後の確認中（unknown）も
                // ログアウト（signedOut）も `userId` は nil で、確認が
                // 「ログインしていない」に決まったときに走り直さない
                .task(id: auth.state) {
                    // 🔴 **限定写真の口は、`hidden.use` より先に差し替える。**
                    // `hidden.use` が数を進めると検索・ホーム・地図が公開一覧を
                    // 読み直す。差し替えが後だと、その読み直しが**前の人の口と控え**
                    // で行われ（ログアウト後は取れずに前の人の控えを返す）、
                    // 前の人あての「フォロワーのみ」が残ったままになる
                    // **前の人が編集した写真の控え（`PhotoEditLedger`）も、ここで捨てる**
                    // ——`setRestrictedLoader` の中で、口の差し替えと同じ手番で捨てる。
                    // 差し替えの後に捨てていた頃は、その間に始まった読み直しが
                    // `merged` まで進むと、前の人の編集後の姿が次の人の一覧に重なった
                    // 前の人が残したいいね・保存の続きを、次に入る人へ渡さない
                    if auth.state == .signedOut { SignInReactions.shared.signedOut() }
                    // 起動後の同期の区間（`PerfSignpost.launchSync*`・2026-11-04 札 #435 / #429）。**測るだけで動作は変えない**。
                    // `launchSync` は頭からブロック・保存・いいねの同期の終わりまで（待ちを含む。ブロックは 2026-12-22 から。2026-11-07 から、端末登録・行きたい場所・購入の送り直しは `LaunchDeferral` の待ちの後ろなので含めない）、`launchSyncStores` はその中の待たない部分
                    // （メインスレッドを占める時間）。UI テストのときだけ、始めと終わりを記録にも残す（`PerfRecorder`）
                    let probe = PerfRecorder.shared.beginTask("auth.state.sync")
                    defer { PerfRecorder.shared.endTask(probe) }
                    let launchSync = PerfSignpost.begin(.launchSync)
                    await applyRestrictedFeed()
                    let launchStores = PerfSignpost.begin(.launchSyncStores)
                    // **アカウントごとの控えは、ログイン状態が決まってから。**
                    // 先に読むと未ログインぶんが見える
                    favorites.use(userId: auth.userId)
                    savedPhotos.use(userId: auth.userId)
                    hidden.use(userId: auth.userId)
                    joinedAlbums.use(userId: auth.userId)
                    wishlist.use(userId: auth.userId)
                    // 下書きの、どの記録からも指されない画像の掃除は**起動で1回だけ**、ログインの確認が終わってから
                    // （2026-12-13 軽量化・札 #899）。この task は確認中と確認後の2回走り、どちらも全員ぶんの記録を
                    // 読み直していた。掃除は人を問わない（全員ぶんの記録で指されている画像を残す）ので1回で同じになる
                    let sweeps = LaunchDraftSweep.take(resolving: auth.isResolving)
                    storyDrafts.use(userId: auth.userId, sweeping: sweeps)
                    // 写真の投稿の下書きの、どの記録からも指されない画像を片づける（`StoryDraftStore` の
                    // `use` と同じ頃合い・2026-10-11）。下書き自体は投稿の画面が開いたときに人ごとに読む
                    if sweeps {
                        PerfSignpost.measure(.launchSyncSweepOrphans) { UploadDraftStore().sweepOrphans() }
                    }
                    // 前の版の「1件だけ」の下書きを新しい形（何件でも・#400）に移し、期限の過ぎたストーリーの
                    // 下書きを消す（ログインの状態が決まってから・人ごと）
                    if let userId = auth.userId {
                        PerfSignpost.measure(.launchSyncDraftPrepare) { DraftLibrary.shared.prepare(for: userId) }
                        // 画面写真の試験だけ: 下書きの一覧の見本を並べる（`PreviewDraftsSample`・Debug のみ）
                        PreviewDraftsSample.seedIfNeeded(for: userId)
                    }
                    seenStories.use(userId: auth.userId)
                    PerfSignpost.end(launchStores)
                    // **通知の宛先も、人が変わったら預け直す**
                    // （外さないと、次にこの端末を使う人へ前の人あての
                    //  通知が届く）
                    AppDelegate.push = push
                    // **同期の印は最初の await の前に取る**（`LocalEdits`）。この後の
                    // 待ちの間に押したいいね・保存・ブロックを、同期の一覧で消さない
                    let marks = AccountListSync.marks(of: accountStores)
                    // **確認中は通知の宛先に触らない。** まだ誰か分からないのに
                    // 「前の人の宛先が残っている」と見なして端末ごと外していた
                    // 起動時に本人の ID が取れなかっただけのログアウトも同じ
                    // （`AuthStore.isSignedOutUncertain`）。**宛先は人が替わる所なので遅らせない**
                    if !auth.isResolving && !auth.isSignedOutUncertain {
                        await push.use(userId: auth.userId)
                    }
                    await applyModeration()
                    guard let owner = auth.userId else {
                        PerfSignpost.end(launchSync)
                        return
                    }
                    // ブロック・保存・いいねは**遅らせない**(2026-11-07): 新しい端末・入れ直した直後は端末の控えが空で、
                    // ブロックした相手が見える窓になる(審査 1.2)。その窓を広げない
                    //
                    // 🔴 **行きたい場所と購入の送り直しは、最初の画面が出たあとへ少し遅らせる**
                    // （2026-11-07 判断・`LaunchDeferral`）。本番の Lambda は同時実行の上限が 10 で、
                    // 起動直後にホーム・未読通知・プロフィールの読み込みとこの同期が重なると 503 になっていた。
                    // 印（`marks`）は上で取り済みなので、待つ間に押した分は消えない。
                    // 起動して最初の「ログイン中の回」だけ待つ（ログアウトの回は上で終わり、1回も使わない）。
                    // 待っている間に状態が変わって取り消されたら、新しい回が引き継ぐのでここで終わる
                    var goesOn = false
                    await syncAccountLists(owner: owner, marks: marks, beforeWishes: {
                        PerfSignpost.end(launchSync)
                        finishSignInReactions(for: owner)
                        goesOn = await LaunchDeferral.shared.waitOnce(skip: PreviewSession.userId != nil)
                        return goesOn
                    })
                    guard goesOn, !Task.isCancelled else { return }
                    // **渡し損ねた購入を送り直す**（買った時に圏外・ログインが切れていた分）。
                    // 鍵を持たない絵の撮影（`PreviewSession`）では送らない
                    if PreviewSession.userId == nil {
                        await store.deliverUnfinished()
                    }
                }
        }
    }
}
