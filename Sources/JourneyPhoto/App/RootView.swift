import SwiftUI
#if canImport(StoreKit)
import StoreKit
#endif

struct RootView: View {

    let configurationError: String?

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var consent: LegalConsent
    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts
    /// ブロックした人（見出しの吹き出しの点に、ブロックした相手の未読を数えない）
    @EnvironmentObject private var hidden: ModerationStore
    /// メッセージの受信箱の控え（見出しの吹き出しの点・2026-11-10 札 #505）
    @EnvironmentObject private var messages: DMInboxStore
    /// メッセージの受信箱（見出しの吹き出し・通知から）
    @State private var showMessages = false
    /// 「サインインの方法」のシート（知らせから・札 #601）
    @State private var showSigninMethods = false
    @State private var signinMethodsWait: Task<Void, Never>?
    /// 「AI に頼む」の画面（札 #675）と、開くときに欄に入れる字
    @State private var showAsk = false
    /// メニューの中（Pro の頁）から AI に頼むを押した。メニューが閉じ切ってから開く（閉じる途中に出すと、出ないことがある）
    @State private var opensAskAfterMenu = false
    @State private var askPrefill: String?
    /// AI に頼むの会話（札 #678・2026-11-21 判断）。画面を閉じても手放さない（開き直すと続きが出る）。人が替わったら空にする。
    /// 2026-12-04 判断（札 #837）: `@StateObject` にしない（持つだけで、変わるたびの知らせを受けない）。`@StateObject` だと、
    /// 会話が1つ変わるたびに（開いたときの `reset`・`resume`、答えの段の進み）アプリの根（この `body`）を丸ごと描き直し、
    /// AI に頼むを開いた直後にメインの流れが 1.3〜3.1 秒止まっていた。描き直すのは会話を見ている `AskScreen` だけでよい
    @State private var askEngine = AskEngine()
    /// 通知から開く会話（受信箱が受け取って積む）
    @State private var messagesTarget: String?
    /// メッセージの通知を押したあと、ほかの画面が閉じるのを待つ仕事
    @State private var messagesWait: Task<Void, Never>?
    /// 投稿のシートの「構図を重ねて撮る」（作例なし・2026-10-17 から全員無料）を開く流れ（`ComposeGuideLauncher`）
    @StateObject private var composeLauncher = ComposeGuideLauncher()
    /// 構図を重ねて撮った1枚（撮る画面の「投稿」）。撮る画面を閉じきってから投稿画面に入れる
    @State private var pendingCapture: CameraCapture?
    /// 投稿のシートで「構図を重ねて撮る」を押した。**シートが閉じきってから**撮る画面（全画面）を開く
    /// （閉じている途中に全画面を重ねると出ないことがある・2026-10-10 確かめ役の指摘）
    @State private var openCompositionAfterPostSheet = false
    /// 投稿のシートの「カメラで撮る」（2026-10-16）。撮った1枚は `pendingCapture` に入れ、
    /// **カメラが閉じきってから**投稿画面を開く（構図を重ねて撮ったあとと同じ道・`postCapturedPhotoIfAny`）
    @State private var showPostCamera = false
    /// 投稿のシートの「下書き n ›」から開く下書きの一覧（2026-11-12 判断・案「投稿まわりのデザイン」01）。
    /// 1件を選ぶと一覧を閉じ、閉じきってから続きを開く（`TabRouter.openDraft` → `openDraftWhenFree`）
    @State private var showPostDrafts = false
    /// 旅の写真からまとめての「1枚ずつ投稿する」（旅が見つからなかった回・2026-11-12）。流れが閉じきってから投稿の画面を開く
    @State private var postSinglyAfterTripImport = false
    @State private var selection: Tab = .home
    /// 地図の札の積み重ねの番号。上げると地図の札が根から作り直される（詳細を積んだ所から語を持って地図へ送るとき）
    @State private var mapStackId = 0
    /// 探すの札の積み重ねの番号（人が替わったときに替える・`TabRouter.resetsStack`）
    @State private var searchStackId = 0
    /// マイページの積み重ねの番号（同じ・`TabRouter.resetsStack`）
    @State private var myPageStackId = 0
    /// 札に積んである画面を開いた人（`TabRouter.stackOwner`）
    @State private var stackOwner: String?
    /// ホームの積み重ねを根まで戻すときに替える（`TabRouter.takeHomeRootReset`・`resetsStack`）
    @State private var homeStackId = 0
    /// 人が替わったあと、前に出たときに作り直す札（`StackResets`）
    @State private var stackResets = StackResets<Tab>()
    @State private var unread = 0
    /// 留守の間に届いたもの（`AwayDigest`・頁32 下の案5）。ホームの上に1回だけ出す札
    @State private var awayDigest: AwayDigest?
    @Environment(\.scenePhase) private var scenePhase
    /// 投稿の「＋」から開くもの（写真の一覧・案 B1・2026-11-18）
    @State private var showPostChoice = false
    /// 投稿の入口の状態（いまの切り替え・選んだ入口）。開くたびに作り直す
    @State private var createFlow = CreateFlow()
    /// 投稿の選択。入口が閉じきった後に次の画面を開く
    @State private var pendingPostChoice: PostEntry?
    @State private var showPhotoUpload = false
    /// 「送れなかった投稿があります」（送っている途中でアプリが終了した・起動のあと一度だけ・2026-10-16）
    @State private var interruptedUpload: UploadDraftRules.InterruptedNotice?
    /// 送れなかった投稿を確かめた人（人ごとに起動のあと一度だけ）
    @State private var checkedInterruptedFor: String?
    /// 起動のときの知らせで「続きから」を押した控え（投稿の画面で尋ね直さずに戻す・閉じたら下ろす）
    @State private var resumeJournalId: String?
    /// 今日のテーマから来たときのタグ（投稿画面に最初から入れておく）
    @State private var pendingThemeTag: String?
    @ObservedObject private var missions = MissionRouter.shared
    @ObservedObject private var tabRouter = TabRouter.shared
    /// AI で作った旅行プランの知らせと、帯から開く日程（札 #621）
    @ObservedObject private var tripAIJobs = TripAIJobs.shared
    /// App Store の評価をお願いする頃合い（`ReviewPromptStore`・2026-10-07）
    @ObservedObject private var reviewPrompt = ReviewPromptStore.shared
    /// 通知の説明を出す頃合い（`PushPrimerStore`・2026-10-11）
    @ObservedObject private var pushPrimer = PushPrimerStore.shared
    @EnvironmentObject private var push: PushCenter
    @State private var showPushPrimer = false
    /// 通知の説明を出した場面（見出しと項目が変わる・2026-11-15 札 #618）
    @State private var pushPrimerMoment: PushPrimerMoment = .firstPost
    /// 初めてのフォロー・コメント・メッセージのあと、ほかの画面が閉じるのを待っている（1本だけ）
    @State private var reachOutPrimerWait: Task<Void, Never>?
    /// 旅のトランク: 投稿のお礼に届いたラベル（`TrunkArrivals`・2026-10-17）。出している束
    @ObservedObject private var trunkArrivals = TrunkArrivals.shared
    @State private var trunkBatch: TrunkArrivals.Batch?
    /// 評価のお願いが決めている最中（届いた画面はこれが終わるまで待つ・`PostModalGate`）
    @State private var reviewDeciding = false
    /// 旅のトランクの「はじめての硬貨」（`TrunkWelcome`・2026-10-18）。出している案内
    @ObservedObject private var trunkWelcome = TrunkWelcome.shared
    @ObservedObject private var trunkAvailability = TrunkAvailability.shared
    @State private var trunkWelcomeGrant: TrunkWelcome.Grant?
    /// 案内の全画面が実際に出たか（`TrunkWelcomeView` の `onAppear` が立てる）
    @State private var welcomeAppeared = false
    /// 案内を出す頃合いを待っている仕事（1本だけ・人が替わったら止める）
    @State private var welcomeOffer: Task<Void, Never>?
    /// 画面写真の見本の案内を出したか（起動のあと1回だけ）
    @State private var previewWelcomeDelivered = false
    /// 起動のときの案内（新しくなったこと → 初期ユーザー章）を決め終えるまで true。
    /// はじめての硬貨の案内はこれが終わってから出す（`PostModalGate.welcomeMayShow`）
    @State private var launchNoticesDeciding = true
    // #304（2026-10-18）: 「この1枚をカバーに」とアイコン・カバーのお礼
    @ObservedObject private var coverOffers = CoverOfferStore.shared
    /// 投稿のあとの知らせの「カードにする」で開くカード（1.1.83・`PostedCardHabit`）
    @ObservedObject private var postedCardOffer = PostedCardOffer.shared
    /// 裏で送っている投稿（案 B2）。知らせの「直す」・輪の「投稿の画面で直す」を**どのタブにいても**ここで受けて開く
    /// （2026-11-18 確かめ役の指摘: ホームの輪だけが受けていて、ほかのタブで「直す」を押しても開かなかった）
    @ObservedObject private var postUploads = PostUploadCenter.shared
    /// 送れなかった投稿を開き直す画面
    @State private var editingPost: EditingPost?
    /// 「直す」で投稿の画面を開くのを、ほかの画面が閉じるまで待つ（1本だけ・札 #692）
    @State private var editPostWait: Task<Void, Never>?
    @ObservedObject private var profileReward = ProfileReward.shared
    /// 出している差し出し（板 51・51b）
    @State private var coverOffer: CoverOfferStore.Offer?
    /// 出しているお礼（板 53）
    @State private var rewardGrant: ProfileReward.Grant?
    /// この起動ではじめての硬貨の案内を出したか（起動のときにまとめたお礼は、その起動では続けて出さない）
    @State private var welcomeShownThisLaunch = false
    /// 差し出し・お礼を出す頃合いを待っている仕事（それぞれ1本だけ）
    @State private var coverOfferWait: Task<Void, Never>?
    @State private var rewardWait: Task<Void, Never>?
    /// 画面写真の見本を出したか（起動のあと1回だけ）
    @State private var previewProfileExtrasDelivered = false
    #if canImport(StoreKit)
    @Environment(\.requestReview) private var requestReview
    #endif
    @State private var showStoryComposer = false
    /// ストーリーの作る画面をカメラから始めるか（アイコン長押し・札 #500）
    @State private var storyStartsWithCamera = false
    /// 下書きの一覧から開く下書き（投稿・ストーリー・2026-10-29・#400）。画面を閉じたら忘れる
    @State private var openPostDraftId: String?
    @State private var openStoryDraftId: String?
    /// ログインしていない人が通知を押したときの知らせの「新規登録」「ログイン」から開くログイン画面（札 #630）
    @State private var notificationsSignIn: SignInRequest?
    /// 下書きを開くのを待っている（待っている間は次の依頼を受けない・二重に開かない）
    @State private var openingDraft = false
    /// 待っている間に来た次の依頼（最後の1つ）。前のが終わったら開く（黙って捨てない・2回目の見直し）
    @State private var queuedDraft: DraftLibrary.Entry?
    /// 「旅の写真からまとめて」（全画面）
    @State private var showTripImport = false
    /// 旅の写真から選んだ本体。**流れが閉じきってから**投稿画面を開き、そこへ渡す
    @State private var pendingTripPhotos: [ImagePreparer.Prepared] = []
    /// `pendingTripPhotos` を「旅の写真から」で選んだ旅（ほかの道から来た写真では nil）
    @State private var pendingImportedTrip: LibraryTrip?
    /// ①現像の表紙で公開を選んでから「題を変える」で来た（2026-11-12 札 #543）。**既定は非公開**のまま
    /// （`DevelopTrips.uploadStartsPrivate`）。投稿の画面を閉じたら下ろす
    @State private var pendingTripPublic = false
    /// 並べた写真の行き先の観光スポット（写真の無い観光スポットへの誘い・2026-11-29 `FirstPhotoInvite`）。閉じたら忘れる
    @State private var pendingTripSpot: UploadSpotTarget?
    /// 投稿の画面を開くのを待っている頼み（旅ごと・`openDevelopUpload`）。人が替わったら取り消す
    @State private var developUploadWaits: [String: Task<Void, Never>] = [:]
    /// 並べた写真のうち、読めなかった枚数の一言（`DevelopPhotos.missingNotice`）。閉じたら忘れる
    @State private var pendingTripNotice: String?
    /// 旅の見直しの「1枚ずつ直す」から来た旅（撮影地とひとことも一緒・`TripPostPlan`）。閉じたら忘れる
    @State private var pendingTripPlan: TripPostPlan?
    /// 端末の写真の一冊から「この旅の写真を投稿する」で来たときに開く旅（`TabRouter.openTripImport`）。
    /// 流れを閉じたら忘れる
    @State private var importTrip: LibraryTrip?
    /// お知らせ（タブから外してヘッダーへ移した）
    @State private var showNotifications = false
    /// 見出しの「メニュー（≡）」（板 01d）
    @State private var showMenu = false
    /// 通知を押して開いたか（`AppDelegate` から届く）
    @StateObject private var router = NotificationRouter.shared
    /// 通知を押したあと、ほかのシートが閉じるのを待っている間の仕事
    @State private var activityWait: Task<Void, Never>?
    /// お知らせ、メッセージ、AI の画面を出す印の守り（出ないまま残さない）
    @State private var sheetGate = PresentationGate()
    /// ベルの数え直しの世代。**最後に始めた取得だけを画面に出す**
    /// （既読にする前の遅い応答が、あとから古い数で上書きしないように）
    @State private var unreadGeneration = 0
    /// いまの `unread` が誰の数か。失敗の回に「いまの数を残す」のは、
    /// それが**同じ人の数**のときだけ——人が替わった直後の取得が捨てられ、
    /// 次の取得が失敗すると、前の人の数が残っていた
    @State private var unreadOwner: String?
    /// 「新しくなったこと」を出すか（起動した時点で決める・`WhatsNewGate`）。ホームの印も同じ門を見る（札 #628）
    @ObservedObject private var whatsNew = WhatsNewGate.shared
    /// 起動で割り込む画面は1つまで（札 #628・`LaunchNoticeSlot`）
    @State private var launchSlot = LaunchNoticeSlot()
    /// 初めての投稿のあとの「投稿しました」1枚（札 #628・`PostedSummaryCenter`）
    @ObservedObject private var postedSummary = PostedSummaryCenter.shared
    /// 見本の「投稿しました」を出したか（起動のあと1回だけ）
    @State private var previewPostedSummaryDelivered = false
    @State private var showWhatsNew = false
    /// 出した版。`markSeen` で門の側は空になるので、シートにはこちらを渡す
    @State private var whatsNewReleases: [WhatsNew.Release] = []
    /// 初期ユーザー章を贈る全画面（板 65・`FoundingGiftGate`）。出すときの相手の名前
    @State private var foundingGiftName: String?

    enum Tab: Hashable {
        // **提案の並び**（owner の絵・2026-09-21）:
        // ホーム / 探す / 投稿 / 旅 / マイページ。
        // 通知はタブを1つ使わずヘッダーへ移した（絵と同じ）
        case home, search, post, map, mypage

        /// もう一度押したときに合図を出す札（`TabRouter.tabTapped`）
        var reselectable: TabRouter.Reselectable? {
            switch self {
            case .home: return .home
            case .map: return .map
            // もう一度押すと頭へ戻して探す口に字を打てるようにする（2026-11-14 判断・`TabRouter.searchFocusRequests`）
            case .search: return .search
            case .post, .mypage: return nil
            }
        }
    }

    var body: some View {
        let _ = PerfTimeline.shared.count("body.root")   // 評価の回数（UI テストのときだけ・札 #594 の下調べ）
        let _ = PerfChangeLog.note(Self.self)   // なぜ評価し直したか（UI テストのときだけ・札 #594 の下調べ）
        Group {
            if ShareCardGalleryPreview.isRequested {
                // UI テストのときだけ: 共有カードの書き出し画像を全部の型 × 比で出す（`-JPPreviewShareCards YES`・2026-11-14）
                ShareCardGalleryPreview()
            } else if KoyomiGalleryPreview.isRequested {
                // UI テストのときだけ: 暦（差し色）の書き出し画像を写真の形ごとに出す（`-JPPreviewKoyomi YES`・2026-11-18）
                KoyomiGalleryPreview()
            } else if PhotoColorGalleryPreview.isRequested {
                // UI テストのときだけ: 写真の色の書き出し画像を写真の形 × 置き場で出す（`-JPPreviewPhotoColor YES`・2026-11-18）
                PhotoColorGalleryPreview()
            } else if MagazineGalleryPreview.isRequested {
                // UI テストのときだけ: 雑誌の書き出し画像を写真の形 × 置き場で出す（`-JPPreviewMagazine YES`・2026-11-18）
                MagazineGalleryPreview()
            } else if SpotRouteFixture.current != nil, let spot = SpotRouteFixture.spot {
                // UI テストのときだけ: 観光スポットの地図の画面から、見本の値の経路の画面へ進む（`-JPSpotRouteFixture car`・2026-12-23）
                NavigationStack { OfficialSpotMapView(spot: spot) }
            } else if consent.needsConsent {
                // **使う前に規約へ同意させる**（審査要件 1.2 / UGC）
                LegalGateView()
                    .perfMark("legal.gate.appear")   // 起動直後の停止の切り分け（UI テストのときだけ・2026-11-07 札 #435 / #429）
            } else {
                tabsWithFoundingGift
                    .perfMark("root.tabs.appear")
            }
        }
        // **Web と同じ「固定ダーク」にする。** `app/globals.css` が
        // `color-scheme: dark` で明暗の切り替えを持たない＝端末が
        // ライトでも黒地。ここで端末に従うと、ライトの人だけ別アプリに見える
        .preferredColorScheme(.dark)
        // サイトのリンク（写真・人・QR・観光スポット）でアプリが開いた → ホームに積んで開く（札 #545 の第2段・2026-12-16）。
        // 規約の同意の画面が出ている間も受け取る（`TabRouter` が持ち越し、ホームが出たところで開く）ので、札の外の一番上に付ける
        .modifier(SiteLinkOpener())
        // 押せるものは白（Web の `--accent-bg` は白92%）。既定の橙は
        // Web のどこにも出てこない色だった
        .tint(WebTheme.foreground)
        .background(WebTheme.background)
        // UI テストのときだけ: 起動直後の動きの記録を見えない要素 `perf.probe` に出す（`-JPPreviewPerfProbe YES`）
        .overlay(alignment: .bottomLeading) {
            if PerfRecorder.shared.isEnabled { PerfProbeOverlay() }
        }
        // UI テストのときだけ: 旅のトランクの重さの数を見えない要素 `trunk.perf` に出す（`-JPPreviewTrunkPerf YES`・2026-11-11）
        .overlay(alignment: .bottomTrailing) {
            if TrunkPerfMeter.shared.enabled { TrunkPerfProbe() }
        }
        // UI テストのときだけ: 写真の詳細の「下に引いて戻る」の値（`-JPPreviewPullProbe YES`・札 #592）。閉じた後も読めるよう根に置く
        .overlay(alignment: .topTrailing) {
            if PreviewSession.pullProbe { DetailPullProbeView() }
        }
        // UI テストのときだけ: 旅の本棚の押す道と組んだ背の数（`-JPPreviewPullProbe YES`・Mac run 2230/2231）。
        // 一冊の頁へ移った後も読めるよう根に置く（棚の中に置くと、棚と一緒に画面の木から消えた）
        .overlay(alignment: .topLeading) {
            if PreviewSession.pullProbe { ShelfProbeView() }
        }
        // ホームの写真を手に取って運ぶ（2026-11-12 札 #543）。見出しと下の札の上に重ね、画面の座標で描く
        .overlay { PhotoLiftOverlay(center: PhotoLiftCenter.shared).ignoresSafeArea() }
        .overlay(alignment: .top) {
            if configurationError != nil {
                // 中身（英語の技術の文）は出さない（2026-12-23 判断・札 #1055）
                Text(L("ログインの準備ができませんでした。", "Couldn't get sign-in ready."))
                    .font(.footnote)
                    .padding(8)
                    .background(.thinMaterial)
            }
        }
    }

    /// 未読の数だけを取りに行く。
    ///
    /// **開いたことにはしない。** 既読にするのは `NotificationsView` が
    /// 一覧を読めたときだけ——ここで既読にすると、バッジを見ただけで消える。
    ///
    /// 🔴 **最後に出た1本の答えだけを、出したときと同じ人のときだけ書く。** ログイン・
    /// 前面に戻る・お知らせを閉じる、の3か所から同時に走るので、古い数が後から着いて
    /// 上書きしていた。ログアウトした後に前の人の数が出ることもあった
    ///
    /// - Parameter keepOnFailure: 引けなかった回に**いまの数を残す**。
    ///   圏外で戻っただけでベルの印が消えていた。人が替わった回（前の人の数を残さない）は
    ///   `unreadOwner` で 0 に倒す。お知らせを閉じた回も残す——既読にできた回は
    ///   `readMarks` で先に 0 になっており、既読化に失敗した回はアイコンの数も残るので、
    ///   ここで 0 に倒すとベルだけ 0 に割れる
    ///
    /// - Parameter announce: 開いた・前面に戻った回だけ true。まだ出していない未読があれば「留守の間に」の札を出す（`AwayDigest`）
    private func refreshUnread(keepOnFailure: Bool = false, announce: Bool = false) async {
        guard auth.userId != nil else {
            unread = 0
            unreadOwner = nil
            awayDigest = nil
            return
        }
        let owner = auth.userId
        unreadGeneration += 1
        let generation = unreadGeneration
        // ベルの未読（メッセージの受信箱に入ったストーリーの返信は数えない・`Page.bellUnread`）
        let page = try? await environment.notifications.fetch()
        let fetched = page?.bellUnread
        // **返ってくる間に人が替わっていた・もっと新しい取得が始まっていたら捨てる**
        // （失敗の回も。古い1本の失敗で、新しい1本の数を 0 に倒さない）
        guard !Task.isCancelled, auth.userId == owner, generation == unreadGeneration else { return }
        if let fetched {
            unread = fetched
            unreadOwner = owner
            if announce, let page, let owner { announceAway(page, owner: owner) }
        } else if !keepOnFailure || unreadOwner != owner {
            unread = 0
            unreadOwner = owner
        }
    }

    /// 通知を押した分を受け取って、お知らせを出す。
    ///
    /// 🔴 **ほかのシートが出ている間は、お知らせのシートは出ない**
    /// （SwiftUI は1つずつ——黙って無視される）。閉じてよいのは投稿の2択
    /// だけ（何も抱えていない）。メニューの奥には親しい友達・パスワード変更の
    /// 書きかけがあり、投稿・ストーリー・写真の中のシートも同じなので、
    /// **勝手に閉じずに**閉じられるのを待ってから出す。
    ///
    /// **開くのは `activityWaitLimit` までに閉じられた回だけ。** それより
    /// 遅いと、何分も後に突然お知らせが出てタブが動き、壊れて見える。
    /// その回は、閉じられたときに「ベルから見られる」と知らせる
    /// （シートが出ている間に知らせても、シートの裏に出て見えない）
    private func takeActivityRequest() {
        guard router.takePendingActivity() else { return }
        if showNotifications {
            // 本当に出ている: お知らせの画面が数を見て読み直す。
            // ただしログインしていない（中はログイン画面）なら、押した通知が誰宛てか
            // 分からないので行き先は捨てる（ログインした直後に別の人の画面を積まない）
            if ModalProbe.isPresenting() {
                // ログインの確認中（冷えた起動）は、確認が終わってから決める——確認中に捨てると
                // 正しい押し方の行き先まで落ち、決めずに抜けると未ログインのときに残った
                // 待ちは1本だけ（`activityWait`・押すたびに前の分を止める。裏へ回った・人が替わった
                // ときの `cancelActivityWait` でも止まる）
                activityWait?.cancel()
                activityWait = Task { @MainActor in
                    while !Task.isCancelled && auth.isResolving {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                    }
                    if !Task.isCancelled && auth.userId == nil { router.dropPendingTarget() }
                }
                return
            }
            // **出ていないのに true のまま**（出せなかった回）。残すと、この先
            // 押してもベルを押しても true → true で何も起きなくなる
            showNotifications = false
        }
        showPostChoice = false
        activityWait?.cancel()
        activityWait = Task { @MainActor in
            let started = Date()
            // **冷えた起動ではまずログインの確認を待つ。** 確認中は `userId` が
            // nil なので、ここで持ち主を決めると確認が終わった瞬間に
            // 「人が替わった」と見なして押した分を捨てていた
            while !Task.isCancelled && auth.isResolving {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            let owner = auth.userId
            // 閉じる動きが終わるのを待ってから確かめる。
            // 待っている間に（ベルなどから）お知らせが開いたら、そこで終える
            repeat {
                try? await Task.sleep(nanoseconds: 300_000_000)
            } while !Task.isCancelled && !showNotifications && ModalProbe.isPresenting()
            // **待っている間に人が替わっていたら開かない**（前の人の通知で
            // 次の人のお知らせを開かない）。ログインしていない人には開かない
            // （起動の確認で期限切れと分かった回など）
            guard !Task.isCancelled else { return }
            // **ログインしていない回は黙らない。** 圏外で起動して「分からない」扱いの
            // 人にも通知は届き続けるので、押しても何も起きないと壊れて見える
            let waited = Date().timeIntervalSince(started)
            guard let owner else {
                // 開かない回は、押した通知の行き先も捨てる（後でベルから開いた回に積まない）
                router.dropPendingTarget()
                // **待った後の今で確かめる。** 押したときのログイン画面でログインして
                // 閉じた回に「ログインしてください」と出ていた。何分も後にも言わない
                if auth.userId == nil {
                    if waited <= Self.activityHintLimit {
                        // 2026-11-15（札 #630）: 知らせだけでは先へ進めなかった。「新規登録」（登録の側）と
                        // 「ログイン」を添える（押す回数 1回）
                        toasts.show(SignInPrompt.notifications, kind: .info,
                                    actionTitle: SignInPrompt.signUpLabel,
                                    action: { notificationsSignIn = SignInRequest(reason: SignInPrompt.notificationsSignUp, entry: .signUp) },
                                    secondaryTitle: SignInPrompt.loginLabel,
                                    secondaryAction: { notificationsSignIn = SignInRequest(reason: SignInPrompt.notifications) })
                    }
                } else {
                    // 待っている間にログインした: 押した通知が誰あてか分からないので
                    // 開かないが、黙りもしない（押しても何も起きないと壊れて見える）
                    // 待っている間にベルから開いていれば、それで済んでいる
                    if waited <= Self.activityHintLimit, !showNotifications {
                        toasts.show(L("新しいお知らせは、右上のベルから見られます",
                                      "New activity is waiting behind the bell"))
                    }
                    await refreshUnread(keepOnFailure: true)
                }
                return
            }
            guard auth.userId == owner else {
                router.dropPendingTarget()
                return
            }
            // 待っている間に（ベルなどから）開いた: それで済んでいる。
            // **ここで「出せずに残った」と見なして戻さない**——開いた直後の
            // 描画が済む前だと、押したばかりのベルを取り消してしまう
            // （true のまま残った回は、次に押したときの入口で戻す）
            guard !showNotifications else { return }
            guard waited <= Self.activityWaitLimit else {
                router.dropPendingTarget()
                // あまりに後（何分も経ってから）の知らせは、何のことか分からない
                if waited <= Self.activityHintLimit {
                    toasts.show(L("新しいお知らせは、右上のベルから見られます",
                                  "New activity is waiting behind the bell"))
                }
                await refreshUnread(keepOnFailure: true)
                return
            }
            // 通知はタブではなくなったので、ホームのヘッダーから開く
            select(.home, at: "takeActivityRequest")
            showNotifications = true
        }
    }

    private func openNotificationsFromBell() { openHeaderSheet($showNotifications) }

    /// ベル・吹き出しを押した。出ないまま残った印は戻してから開く（`PresentationGate`）。待つ間に人が替わったら開かない
    private func openHeaderSheet(_ shown: Binding<Bool>) {
        let owner = auth.userId
        sheetGate.open(shown, stillWanted: { auth.userId == owner })
    }

    /// 押した知らせ・リンクの行き先が、開いているお知らせやメッセージの下に隠れないように閉じる（2026-12-21）。
    /// **その上に編集などの画面が出ている間は閉じない**（書きかけごと消える・`ModalProbe.isStacked`）
    private func closeHeaderSheetsIfAlone() {
        guard !ModalProbe.isStacked() else { return }
        showNotifications = false
        showMessages = false
    }

    /// 留守の間に届いたものを出す（ホームを見ているときだけ・同じ未読で2回出さない・`AwayDigest`）。
    /// ホーム以外のタブにいる回は出さず、覚えもしない（次にホームで開いたときに出る）
    private func announceAway(_ page: NotificationService.Page, owner: String) {
        guard AwayDigestGate.enabled, selection == .home, !showNotifications, !ModalProbe.isPresenting(),
              let digest = AwayDigest.make(items: page.items, unread: page.unread, blocked: hidden.blockedUserIds),
              AwayDigestMemory().isNew(digest, for: owner) else { return }
        AwayDigestMemory().markShown(digest, for: owner)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) { awayDigest = digest }
    }

    private func closeAwayDigest() {
        withAnimation(.easeOut(duration: 0.24)) { awayDigest = nil }
    }

    /// 通知を押したあと、ほかのシートが閉じられるのを待つ長さ
    private static let activityWaitLimit: TimeInterval = 5
    /// それを過ぎて閉じられたときに「ベルから見られる」と知らせる長さ
    private static let activityHintLimit: TimeInterval = 60

    /// 待ちをやめる（人が替わった・裏へ回った・画面が消えた）。
    /// **前の人の通知で、次の人のお知らせを開かない**
    private func cancelActivityWait() {
        activityWait?.cancel()
        activityWait = nil
        sheetGate.cancel()
        // 押した通知の行き先も捨てる（後でベルから開いた回に勝手に積まない・次の人に出さない）
        router.dropPendingTarget()
    }

    /// 評価のお願いに、初期ユーザー章を贈る全画面（板 65）を足したもの（2026-10-09）。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithFoundingGift: some View {
        tabsWithProfileExtras
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .fullScreenCover(isPresented: Binding(get: { foundingGiftName != nil },
                                                  set: { if !$0 { foundingGiftName = nil } })) {
                FoundingGiftView(name: foundingGiftName ?? "") {
                    if let userId = auth.userId { FoundingGiftGate().noteAccepted(userId: userId) }
                    // マイページはこの合図でプロフィールを読み直す
                    auth.noteProfileChanged()
                }
            }
            // 新しい段のメダル（いちばん後ろ。投稿のあとの案内・お礼がどれも済んでから）
            .modifier(MedalEarnedPresenter(mayShow: { PostModalGate.rewardMayShow(postModalSnapshot()) }))
    }

    /// 贈り物を決めて、起動のときの案内を決め終える（はじめての硬貨の案内はこのあと・`PostModalGate.welcomeMayShow`）
    private func decideFoundingGift() async {
        await presentFoundingGiftIfNeeded()
        launchNoticesDeciding = false
    }

    /// 初期ユーザー章を持っていて、まだ飾っていない人に贈り物の画面を出す（`FoundingGiftGate`）。
    /// 自分のプロフィールを読んで決める。読めない・ほかの画面が出ている回は出さない（数えないので次の起動で出る）
    private func presentFoundingGiftIfNeeded() async {
        guard foundingGiftName == nil, let userId = auth.userId else { return }
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard !Task.isCancelled, let profile = try? await environment.profiles.myProfile(),
              auth.userId == userId else { return }
        let gate = FoundingGiftGate()
        // 起動で割り込む画面は1つまで（札 #628）。ほかが先に出た起動では出さず、数えない（次の起動で出る）
        guard gate.shouldPresent(userId: userId, profile: profile), !ModalProbe.isPresenting(),
              !showWhatsNew, launchSlot.claim(.foundingGift) else { return }
        gate.noteShown(userId: userId)
        foundingGiftName = FoundingGiftGate.name(profile)
    }

    /// 評価のお願いに、通知の説明（`PushPrimerView`）を足したもの（2026-10-11）。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithPushPrimer: some View {
        tabsWithReviewPrompt
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: pushPrimer.requests) { _, _ in offerPushPrimerWhenIdle() }
            .onChange(of: pushPrimer.reachOutRequests) { _, _ in offerReachOutPrimerWhenIdle() }
            // 画面写真の試験だけ: 起動のときに1回出す（`PreviewSession.opensPushPrimer`・Debug のみ）
            .task { await offerPreviewPushPrimer() }
            .sheet(isPresented: $showPushPrimer) { PushPrimerView(moment: pushPrimerMoment) }
            // 通知を押したがログインしていない回の知らせから開く、今のログイン画面（札 #630）
            .sheet(item: $notificationsSignIn) { request in
                SignInSheet(reason: request.reason, entry: request.entry)
            }
    }

    /// 届いた画面に、旅のトランクの「はじめての硬貨」の案内（2026-10-18 owner 承認）を足したもの。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithTrunkWelcome: some View {
        tabsWithTrunkArrival
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            // 開いたとき（人が替わったときも）に一度だけ呼ぶ。入口の口が後から読めたら、そのときにも確かめる
            .task(id: auth.userId) { await claimTrunkWelcome() }
            .onChange(of: trunkAvailability.isAvailable) { _, available in
                if available { Task { await claimTrunkWelcome() } }
            }
            .onChange(of: trunkWelcome.requests) { _, _ in offerTrunkWelcomeWhenIdle() }
            // 待っていたものが終わったら、待ちきれずに残った案内を出し直す（起動の案内・届いた画面・通知の説明・評価・
            // 投稿やメニューのシートを閉じた・前面に戻った）
            .onChange(of: welcomeWaitKey) { _, _ in
                if trunkWelcome.hasPending { offerTrunkWelcomeWhenIdle() }
            }
            .fullScreenCover(item: $trunkWelcomeGrant, onDismiss: {
                // 案内の間に入った届いた束は、閉じてから出す（`PostModalGate.trunkMayShow`）
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
                welcomeAppeared = false
            }) { grant in
                // 実際に出たときだけ控えを消す（`TrunkWelcome.noteShown`）。出たことは待ちの仕事も見る
                TrunkWelcomeView(grant: grant) {
                    welcomeAppeared = true
                    trunkWelcome.noteShown(userId: auth.userId)
                    welcomeShownThisLaunch = true
                }
            }
            // 人が替わった（ログアウトを含む）: 前の人の案内を下ろす
            .onChange(of: auth.userId) { _, userId in
                welcomeOffer?.cancel()
                welcomeOffer = nil
                // 出しかけの案内も下ろす（立ったまま残ると、次の人の届いた画面と評価のお願いが止まる）
                trunkWelcomeGrant = nil
                trunkWelcome.noteUser(userId)
            }
    }

    /// はじめての硬貨の案内に、「この1枚をカバーに」（板 51・51b）とアイコン・カバーのお礼（板 53）を足したもの（#304）。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithProfileExtras: some View {
        tabsWithTrunkWelcome
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: coverOffers.postRequests) { _, _ in decideFirstPostOffer() }
            .onChange(of: coverOffers.requests) { _, _ in offerCoverWhenIdle() }
            .onChange(of: profileReward.requests) { _, _ in offerRewardWhenIdle() }
            // 編集を閉じた・ほかの画面が閉じた・前面に戻った: 待ちきれずに残ったものを出し直す
            .onChange(of: profileReward.editorOpen) { _, open in if !open, profileReward.hasPending { offerRewardWhenIdle() } }
            .onChange(of: welcomeWaitKey) { _, _ in
                if profileReward.hasPending { offerRewardWhenIdle() }
                if coverOffers.hasPending { offerCoverWhenIdle() }
            }
            .onChange(of: trunkWelcomeGrant == nil) { _, closed in
                if closed, profileReward.hasPending { offerRewardWhenIdle() }
                if closed, coverOffers.hasPending { offerCoverWhenIdle() }
            }
            .task(id: auth.userId) { await claimProfileExtras() }
            .sheet(item: $postedCardOffer.presented) { card in
                PostedShareCardSheet(card: card)
            }
            // 初めての投稿のあとの「投稿しました」1枚（札 #628）。行の「見る」「カードを共有」は閉じきってから開く
            .sheet(item: $postedSummary.presented, onDismiss: {
                switch postedSummary.takeFollowUp() {
                case .shareCard(let card)?: postedCardOffer.present(card, currentUserId: auth.userId)
                case .labels(let batch)?: trunkBatch = batch
                case nil: break
                }
                if profileReward.hasPending { offerRewardWhenIdle() }
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }) { summary in
                PostedSummarySheet(summary: summary)
            }
            // 画面写真の試験だけ: 見本の「投稿しました」を起動のときに1回（`-JPPreviewPostedSummary`・Debug のみ）
            .task { await offerPreviewPostedSummary() }
            // 知らせの「直す」（アルバムが消えた回）・輪の「投稿の画面で直す」: 投稿の画面で開き直す
            .onChange(of: postUploads.editRequest) { _, id in
                guard let id else { return }
                postUploads.clearEditRequest()
                // 2026-11-22 判断（札 #692）: ほかの画面が出ている間は、送る係から外さずに待ち、閉じてから外して開く。
                // 前はすぐ外してからシートを出していた。ほかの画面が出ているとシートは出せず、投稿は係からも画面からも消えた
                // （ホームの輪も消え、次に投稿の画面を開くと「送れなかった投稿があります」と聞かれた）。待つ間、投稿は輪に残る
                editPostWait?.cancel()
                editPostWait = Task { @MainActor in
                    let started = Date()
                    while !Task.isCancelled && (ModalProbe.isPresenting() || ModalProbe.isTransitioning()) {
                        try? await Task.sleep(nanoseconds: 300_000_000)
                    }
                    // 長く待ったら開かない（閉じたずっと後に突然出さない・お知らせと同じ `activityWaitLimit`）。投稿は輪に残る
                    guard !Task.isCancelled, Date().timeIntervalSince(started) <= Self.activityWaitLimit else { return }
                    if let model = postUploads.takeForEditing(id) { editingPost = EditingPost(model: model) }
                }
            }
            .sheet(item: $editingPost, onDismiss: { TripPostCenter.shared.openWaiting() }) { editing in
                NavigationStack {
                    UploadView(resuming: editing.model, onSaved: { TabRouter.shared.notePosted($0) })
                }
            }
            .sheet(item: $coverOffer, onDismiss: {
                // 閉じたら、待っていたお礼・届いた画面を出し直す
                if profileReward.hasPending { offerRewardWhenIdle() }
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }) { offer in
                CoverOfferView(offer: offer) { coverOffers.noteShown(offer, userId: auth.userId) }
            }
            .fullScreenCover(item: $rewardGrant, onDismiss: {
                if coverOffers.hasPending { offerCoverWhenIdle() }
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }) { grant in
                TrunkWelcomeView(grant: TrunkWelcome.Grant(added: grant.added, coins: grant.coins),
                                 copy: .reward(grant)) {
                    profileReward.noteShown(userId: auth.userId)
                }
            }
            .onChange(of: auth.userId) { _, userId in
                coverOfferWait?.cancel()
                coverOfferWait = nil
                rewardWait?.cancel()
                rewardWait = nil
                coverOffer = nil
                rewardGrant = nil
                profileReward.noteUser(userId)
                coverOffers.noteUser(userId)
                postedSummary.userChanged(to: userId)
                // 別の人が入ったら、前の人の打ちかけの文（返信・メッセージ・コメント）を捨てる
                TypingDrafts.userChanged(to: userId)
            }
    }

    /// 起動のとき（人が替わったときも）: お礼の控えを戻し、設定済みの人に1回だけお礼を頼み、いいねが集まった1枚を確かめる。
    /// 画面写真の見本（`-JPPreviewCoverOffer`・`-JPPreviewCoinReward`）ではサーバーを呼ばずに出す
    private func claimProfileExtras() async {
        if PreviewSession.coverOffer != nil || PreviewSession.coinReward != nil {
            guard !previewProfileExtrasDelivered else { return }
            previewProfileExtrasDelivered = true
            profileReward.noteUser(auth.userId)
            if let grant = PreviewSession.coinReward { profileReward.deliverPreview(grant) }
            if let kind = PreviewSession.coverOffer { await deliverPreviewCoverOffer(kind) }
            return
        }
        profileReward.restore(userId: auth.userId)
        guard let userId = auth.userId else { return }
        // はじめての硬貨（`claimTrunkWelcome`・2 秒待つ）より後に呼ぶ
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        guard !Task.isCancelled, auth.userId == userId else { return }
        if !trunkAvailability.isAvailable, !trunkAvailability.checkedThisLaunch.contains(userId) {
            await trunkAvailability.refresh(userId: userId, service: environment.trunk)
        }
        guard !Task.isCancelled, auth.userId == userId else { return }
        let trunk = environment.trunk
        await profileReward.claimExisting(userId: userId, available: trunkAvailability.isAvailable) { try await trunk.reward($0) }
        guard !Task.isCancelled, auth.userId == userId, !coverOffers.isNever(userId), !coverOffers.hasPending,
              let photos = await ProfileImageFromPhoto.myPhotos(environment: environment),
              let photo = CoverOfferRules.likedCandidate(photos, asked: coverOffers.asked(userId),
                                                         currentCover: coverOffers.currentCover(userId)) else { return }
        // カバーが分からない（圏外）ときは「入れ替わります」に倒す（硬貨を約束しない）
        let hasCover = await ProfileImageFromPhoto.exists(userId: userId, kind: .cover) ?? true
        let showsCoins = hasCover ? false : await coverCoinsStillOpen()
        guard !Task.isCancelled, auth.userId == userId else { return }
        coverOffers.offerLiked(.init(kind: .liked(photo.likes ?? CoverOfferRules.likedThreshold), photoId: photo.id,
                                     imageURL: photo.detailImageURL, title: photo.displayTitle, hasCover: hasCover,
                                     showsCoins: showsCoins),
                               userId: userId)
    }

    /// 差し出しの「硬貨 3 枚」の行を出すか: 旅のトランクが使えて、**カバーのお礼の印がまだ無い**（`rewarded == false`）とき。
    /// カバーが無い人にだけ聞く（無いので配られることは無く、印の有無を読むだけになる）。分からなければ出さない（約束しない）
    private func coverCoinsStillOpen() async -> Bool {
        guard trunkAvailability.isAvailable, let answer = try? await environment.trunk.reward(.cover) else { return false }
        return answer.rewarded == false
    }

    /// 見本の差し出し（見本の利用者の公開写真の1枚目）
    private func deliverPreviewCoverOffer(_ kind: PreviewSession.CoverOfferPreview) async {
        guard let photo = await ProfileImageFromPhoto.myPhotos(environment: environment)?.first else { return }
        let offerKind: CoverOfferStore.Offer.Kind = kind == .first ? .firstPost : .liked(max(CoverOfferRules.likedThreshold, photo.likes ?? 0))
        let hasCover = kind == .liked
        coverOffers.deliverPreview(.init(kind: offerKind, photoId: photo.id, imageURL: photo.detailImageURL,
                                         title: photo.displayTitle, hasCover: hasCover, showsCoins: !hasCover))
    }

    /// 初めての投稿が上がった（`CoverOfferStore.notePosted`）: 投稿の画面が閉じてから、初めての投稿か・カバーが無いかを確かめる。
    /// 通知の説明はこれが決め終わるまで待つ（`PostModalGate.pushPrimerWaitIsOver`）
    private func decideFirstPostOffer() {
        Task { @MainActor in
            guard let userId = auth.userId, coverOffers.isDeciding else {
                coverOffers.finishFirstPost(userId: auth.userId, offer: nil, checked: false)
                return
            }
            let posted = coverOffers.postedIds
            // 投稿の画面が閉じきるまで待つ（最長で約30秒）
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if !ModalProbe.isPresenting() { break }
            }
            guard auth.userId == userId, !Task.isCancelled else {
                coverOffers.finishFirstPost(userId: userId, offer: nil, checked: false)
                return
            }
            guard let mine = await ProfileImageFromPhoto.myPhotos(environment: environment) else {
                coverOffers.finishFirstPost(userId: userId, offer: nil, checked: false)
                return
            }
            guard CoverOfferRules.isFirstPost(myPhotos: mine, posted: posted) else {
                // 2枚目からは初めてではない（以後この合図では確かめない）
                coverOffers.finishFirstPost(userId: userId, offer: nil, checked: true)
                return
            }
            // 2026-11-22 判断（札 #628）: 初めての投稿のあとは「投稿しました」の1枚にまとめる。カバーの差し出しは
            // 別のシートにせず、その行「この写真をカバーに　する」に。通知の説明も行「オンにする」に（`PostedSummarySheet`）
            let (cover, checked) = await firstPostCoverOffer(userId: userId, mine: mine, posted: posted)
            guard auth.userId == userId, !Task.isCancelled else {
                coverOffers.finishFirstPost(userId: userId, offer: nil, checked: false)
                return
            }
            await push.refreshAuthorization()
            let summary = PostedSummaryCenter.Summary(
                ownerId: userId, card: postedCardOffer.pendingCard(for: userId), cover: cover,
                offersPush: PushPrimer.shouldOffer(signedIn: true, permission: push.permission,
                                                   alreadyOffered: pushPrimer.alreadyOffered),
                labels: nil)
            // 2026-11-22 確かめ役の指摘（札 #628）: ほかの画面が出ている間に出すと SwiftUI に黙って無視され、`presented` が
            // 残って評価・届いた画面・硬貨の待ちが全部止まった。ほかの画面が閉じるまで待ち（最長約30秒）、出す直前に見直す。
            // 出せなければ出さず、知らせ「投稿しました　カードにする」も残す（カードはそこから開ける）
            let ready = await PostModalGate.wait(tries: 30, snapshot: postModalSnapshot,
                                                 until: PostedSummaryCenter.mayPresent,
                                                 sleep: { try? await Task.sleep(nanoseconds: 1_000_000_000) })
            // 出したら、同じ投稿の知らせ（「投稿しました　カードにする」）だけ下ろす。別の投稿の失敗の知らせは残す
            if ready, auth.userId == userId, !Task.isCancelled, !ModalProbe.isPresenting(), postedSummary.present(summary) {
                // 文ではなく印で下ろす（1行目が「行きたい場所に行けました」などに替わっても下りる・2026-11-23）
                toasts.dismiss(tagged: .posted)
            }
            // 「決めている途中」は出してから下ろす（下ろした瞬間に届いたラベルが、1枚に入らず知らせになるのを防ぐ）
            coverOffers.finishFirstPost(userId: userId, offer: nil, checked: checked)
        }
    }

    /// 見本の「投稿しました」（通知・カバー・ラベル1枚の行。カードの絵は無し）。起動のあと1回だけ
    private func offerPreviewPostedSummary() async {
        guard PreviewSession.opensPostedSummary, !previewPostedSummaryDelivered, let userId = auth.userId else { return }
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            if !ModalProbe.isPresenting() { break }
        }
        guard !ModalProbe.isPresenting(), !previewPostedSummaryDelivered else { return }
        previewPostedSummaryDelivered = true
        postedSummary.present(.init(
            ownerId: userId, card: nil,
            cover: .init(kind: .firstPost, photoId: "preview", imageURL: nil, title: "哲学の道の朝", hasCover: false,
                         showsCoins: false),
            offersPush: true,
            labels: TrunkArrivals.Batch(arrivals: [.init(label: TrunkSample.arrived, photoTitle: "哲学の道の朝")], coins: 1)))
    }

    /// 初めての投稿の「この写真をカバーに」の行に出す中身（カバーが無い人だけ）。`checked` は「初めて」の印を立てるか
    /// （カバーの有無が分からない圏外の回は立てない）
    private func firstPostCoverOffer(userId: String, mine: [Photo],
                                     posted: Set<String>) async -> (CoverOfferStore.Offer?, Bool) {
        // カバーを持っている人には出さない。分からない（圏外）回は決めずに見送る
        guard let hasCover = await ProfileImageFromPhoto.exists(userId: userId, kind: .cover) else { return (nil, false) }
        let lead = tabRouter.lastPosted.first { posted.contains($0.id) } ?? mine.first { posted.contains($0.id) }
        guard !hasCover, let lead, CoverCandidates.isCandidate(lead), auth.userId == userId else { return (nil, true) }
        let showsCoins = await coverCoinsStillOpen()
        return (.init(kind: .firstPost, photoId: lead.id, imageURL: lead.detailImageURL, title: lead.displayTitle,
                      hasCover: false, showsCoins: showsCoins), true)
    }

    /// **ほかの画面が閉じてから**差し出しを出す。初めての投稿のは投稿の画面が閉じたらすぐ（通知の説明より前）、
    /// いいねのはいちばん後ろ（`PostModalGate.likedOfferMayShow`）
    private func offerCoverWhenIdle() {
        guard coverOfferWait == nil else { return }
        coverOfferWait = Task { @MainActor in
            let first = coverOffers.pending?.kind == .firstPost
            // いいねの集まった1枚は起動の1枠を使う（札 #628）。ほかが先に出た起動では出さない（聞いた写真に入れないので次の起動で出る）
            if !first, !launchSlot.mayShow(.likedCover) {
                coverOfferWait = nil
                _ = coverOffers.consume()
                return
            }
            let ready = await PostModalGate.wait(tries: first ? 30 : 600, snapshot: postModalSnapshot,
                                                 until: { first ? !$0.modalPresenting && !$0.extrasShowing
                                                                : PostModalGate.likedOfferMayShow($0) && !profileReward.hasPending },
                                                 sleep: { try? await Task.sleep(nanoseconds: 1_000_000_000) })
            if Task.isCancelled { return }
            coverOfferWait = nil
            guard ready, coverOffer == nil, let offer = coverOffers.consume() else {
                // 初めての投稿のは待ちきれなければ捨てる（通知の説明を止めたままにしない）
                if first { _ = coverOffers.consume() }
                return
            }
            if case .liked = offer.kind, !launchSlot.claim(.likedCover) { return }
            coverOffer = offer
        }
    }

    /// **ほかの画面が閉じてから**お礼を出す（編集を閉じてから・はじめての硬貨の案内のあと・`PostModalGate.rewardMayShow`）
    private func offerRewardWhenIdle() {
        guard rewardWait == nil else { return }
        rewardWait = Task { @MainActor in
            let ready = await PostModalGate.wait(tries: 600, snapshot: postModalSnapshot,
                                                 until: { PostModalGate.rewardMayShow($0)
                                                     && profileReward.mayShowNow(welcomeShownThisLaunch: welcomeShownThisLaunch) },
                                                 sleep: { try? await Task.sleep(nanoseconds: 1_000_000_000) })
            if Task.isCancelled { return }
            rewardWait = nil
            guard ready, rewardGrant == nil, let grant = profileReward.consume() else { return }
            // 画面写真の見本（`-JPPreviewCoinReward`）は全画面をそのまま出す（板 53 の絵を撮る）
            if PreviewSession.coinReward != nil {
                rewardGrant = grant
                return
            }
            // 2026-11-22 判断（札 #628）: お礼は全画面で割り込まず、知らせ「硬貨 3 枚が届きました　見る」に。
            // 硬貨はもう手持ちにある（サーバーが配った後）ので、知らせを出した時点で控えを消す。「見る」で今までの全画面を開く
            profileReward.noteShown(userId: auth.userId)
            let owner = auth.userId
            toasts.show(ProfileRewardText.notice(grant), kind: .success, actionTitle: ProfileRewardText.noticeAction) {
                guard auth.userId == owner, rewardGrant == nil else { return }
                rewardGrant = grant
            }
        }
    }

    /// はじめての硬貨の案内が待っているもの（どれかが変わったら出せるか見直す）。
    /// 2026-10-18 の見直し: 写真の全画面やシートを開いたまま待ちが切れても、閉じた・前面に戻ったときに出し直す
    /// （投稿のシート `postSheetsClosed`・メニュー `menuSheetsClosed`・`scenePhase == .active`）
    private var welcomeWaitKey: [Int] {
        [launchNoticesDeciding, showWhatsNew, foundingGiftName != nil, trunkBatch != nil, showPushPrimer, reviewDeciding,
         scenePhase == .active, showNotifications, showMenu].map { $0 ? 1 : 0 }
            + [tabRouter.postSheetsClosed, tabRouter.menuSheetsClosed]
    }

    /// はじめての硬貨を呼ぶ（`TrunkWelcome.claim`: ログイン済み・トランクが使える・印が無い・この起動でまだ）。
    /// 画面写真の見本（`-JPPreviewTrunkWelcome`）ではサーバーを呼ばずに案内だけ出す
    private func claimTrunkWelcome() async {
        if let added = PreviewSession.trunkWelcomeAdded {
            guard !previewWelcomeDelivered else { return }
            previewWelcomeDelivered = true
            trunkWelcome.noteUser(auth.userId)
            trunkWelcome.deliverPreview(.init(added: added, coins: 2 + added))
            return
        }
        // まだ出していない案内の控えがあれば、サーバーを呼ばずに出す待ちへ戻す（待ちが切れた・終わった・落ちた回）
        if trunkWelcome.restore(userId: auth.userId) { return }
        guard let userId = auth.userId, !trunkWelcome.isDone(userId) else { return }
        // マイページの札（`TrunkAvailability.refresh` → `TrunkEntryStore.read`）が先に読めるよう、少し待つ。
        // 口の有無はその1回の読み込みを使い、**この起動でまだ誰も確かめていないときだけ**こちらから確かめる
        // （同じ人の読み込みが走っていれば `TrunkEntryStore.read` が相乗りさせる）。口が後から読めたら
        // `onChange(of: trunkAvailability.isAvailable)` でもう一度ここへ来る
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        guard !Task.isCancelled, auth.userId == userId else { return }
        if !trunkAvailability.isAvailable, !trunkAvailability.checkedThisLaunch.contains(userId) {
            await trunkAvailability.refresh(userId: userId, service: environment.trunk)
        }
        guard !Task.isCancelled, auth.userId == userId else { return }
        let service = environment.trunk
        await trunkWelcome.claim(userId: userId, available: trunkAvailability.isAvailable) { try await service.welcome() }
    }

    /// **ほかの画面が閉じてから**はじめての硬貨の案内を出す（いちばん後ろ・`PostModalGate.welcomeMayShow`）。
    /// 待つのは1本だけ・最長で約10分（2026-10-18 の見直し: 写真の全画面のように閉じた合図の無い画面を開いたままでも、
    /// 閉じたあとに出せるように長く待つ）。待ちきれなければ案内は残し（端末にも控えてある）、シートを閉じた・前面に
    /// 戻った・次の起動のときに出し直す（硬貨はもう手持ちに在る）
    private func offerTrunkWelcomeWhenIdle() {
        // 起動で割り込む画面は1つまで（札 #628）。ほかが先に出た起動では出さない——案内は端末の控えに残り、次の起動で出る
        guard welcomeOffer == nil, launchSlot.mayShow(.trunkWelcome) else { return }
        welcomeOffer = Task { @MainActor in
            let ready = await PostModalGate.wait(tries: 600, snapshot: postModalSnapshot,
                                                 until: PostModalGate.welcomeMayShow,
                                                 sleep: { try? await Task.sleep(nanoseconds: 1_000_000_000) })
            // 取り消された仕事は、あとから始まった仕事の席を空けない（人が替わったときに止めて空けてある）
            if Task.isCancelled { return }
            welcomeOffer = nil
            guard ready, trunkWelcomeGrant == nil, launchSlot.claim(.trunkWelcome),
                  let grant = trunkWelcome.consume() else { return }
            let owner = auth.userId
            welcomeAppeared = false
            trunkWelcomeGrant = grant
            // 出たか確かめる（同じ瞬間に別のシートが出始めると、全画面は黙って出ない）。秒数では決めない——
            // 何かが出ている間（自分の全画面が出かけている間も）は待ち、何も出ていない状態が続いたら「出なかった」と
            // して出している扱いを下ろし、待ちへ戻す（届いた画面と評価のお願いを止めたままにしない・`WelcomePresentationWatch`）
            var watch = WelcomePresentationWatch()
            while !Task.isCancelled, trunkWelcomeGrant == grant, auth.userId == owner {
                switch watch.check(appeared: welcomeAppeared, modalPresenting: ModalProbe.isPresenting(),
                                   sceneActive: scenePhase == .active, now: Date()) {
                case .shown:
                    return
                case .waiting:
                    try? await Task.sleep(nanoseconds: UInt64(watch.pollInterval * 1_000_000_000))
                case .giveBack:
                    trunkWelcomeGrant = nil
                    trunkWelcome.requeue(grant, userId: owner)
                    offerTrunkWelcomeWhenIdle()
                    return
                }
            }
        }
    }

    /// 通知の説明に、旅のトランクの「ラベルが届きました」（モック LabelArrived・2026-10-17）を足したもの。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithTrunkArrival: some View {
        tabsWithPushPrimer
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: trunkArrivals.requests) { _, _ in offerTrunkArrivalWhenIdle() }
            // 一部だけ上がった回は投稿の画面が開いたまま。閉じたら出し直す（待ちきれずに残った束も）
            .onChange(of: tabRouter.postSheetsClosed) { _, _ in
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }
            // 画面写真の試験だけ: 起動のときに1回出す（`PreviewSession.opensTrunkArrived`・Debug のみ）
            .task { await offerPreviewTrunkArrival() }
            .fullScreenCover(item: $trunkBatch, onDismiss: {
                // 届いた画面で貼った: 閉じ切ってから全体の知らせを1つだけ（届いた画面の上には出さない）
                // 「取り消す」を添える（2026-11-12 判断: 押せばすぐ貼り、取り消しで手持ちへ戻す）
                let notice = trunkArrivals.stuckNotice
                let undo = trunkArrivals.consumeArrivalUndo()
                if trunkArrivals.consumeStuckFromArrival() {
                    toasts.show(notice, undo: undo.map { ToastCenter.Undo(title: TrunkText.undoTitle, run: $0) })
                }
                // 閉じている間に次の束が入っていれば出す
                if trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }) { batch in LabelArrivedView(batch: batch) }
            // 待っていた画面が閉じたら、待ちきれずに残った束を出し直す（通知の説明・評価の判断）
            .onChange(of: showPushPrimer) { _, showing in
                if !showing, trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }
            .onChange(of: reviewDeciding) { _, deciding in
                if !deciding, trunkArrivals.hasPending { offerTrunkArrivalWhenIdle() }
            }
            // 人が替わった（ログアウトを含む）: 前の人に届いた束と一言を捨てる
            .onChange(of: auth.userId) { _, userId in trunkArrivals.noteUser(userId) }
            .task { trunkArrivals.noteUser(auth.userId) }
    }

    /// **ほかの画面が閉じてから**届いた画面を出す（投稿の画面・Threads への共有の画面が閉じきるまで待つ。
    /// 最長で約30秒。待ちきれなければ出さない——ラベルは手持ちに届いているので、トランクを開けば在る）。
    /// 手持ちがいっぱいで届かなかった回は、手持ちへ案内する一言（`TrunkText.fullNotice`）
    ///
    /// 2026-11-22 判断（札 #628）: **届いた画面（全画面）を自分からは出さない。** 初めての投稿の「投稿しました」が開いていれば
    /// その行「ラベルが届きました　見る」に、閉じていれば知らせ「ラベルが届きました　見る」に（`PostedSummaryCenter.labelArrival`）。
    /// 「見る」で今までの届いた画面を開く。ラベルは手持ちに届いているので、見なくてもトランクを開けば在る
    private func offerTrunkArrivalWhenIdle() {
        Task { @MainActor in
            // 初めての投稿を決めている間は待つ（決まったら「投稿しました」の行に入れる）。それ以外は今までの順
            let ready = await PostModalGate.wait(tries: 30, snapshot: postModalSnapshot,
                                                 until: { PostModalGate.trunkMayShow($0)
                                                     || (postedSummary.presented != nil && !$0.coverOfferBusy) },
                                                 sleep: { try? await Task.sleep(nanoseconds: 1_000_000_000) })
            guard ready else { return }
            switch PostedSummaryCenter.labelArrival(summaryOpen: postedSummary.presented != nil) {
            case .summaryRow:
                if let batch = trunkArrivals.consume() {
                    postedSummary.addLabels(batch)
                } else if let notice = trunkArrivals.consumeNotice() {
                    toasts.show(notice.text, kind: .info)
                }
            case .notice:
                if let batch = trunkArrivals.consume() {
                    await showLabelNotice(batch)
                } else if let notice = trunkArrivals.consumeNotice() {
                    toasts.show(notice.text, kind: .info)
                }
            }
        }
    }

    /// 知らせ「ラベルが届きました　見る」。投稿の知らせ（「投稿しました　カードにする」）を上書きしないよう、
    /// 出ている知らせが消えるまで少し待つ（最長 8 秒、VoiceOver の間は 23 秒・`ToastCenter.longestWait`。過ぎたら出す）。
    /// 待っている間に人が替わったら出さない（前の人のラベルを次の人に見せない）
    private func showLabelNotice(_ batch: TrunkArrivals.Batch) async {
        let owner = auth.userId
        let steps = Int(ToastCenter.longestWait(voiceOver: ToastVoice.system.isRunning()) / 0.5)
        for _ in 0..<steps where toasts.current != nil {
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        guard auth.userId == owner else { return }
        toasts.show(PostedSummaryText.labelsRow(batch.arrivals.count), kind: .success,
                    actionTitle: PostedSummaryText.labelsAction) {
            guard auth.userId == owner, trunkBatch == nil else { return }
            trunkBatch = batch
        }
    }

    /// いま出ているものの様子（`PostModalGate` に渡す）
    private func postModalSnapshot() -> PostModalSnapshot {
        PostModalSnapshot(modalPresenting: ModalProbe.isPresenting(), pushPrimerDeciding: pushPrimer.isDeciding,
                          pushPrimerShowing: showPushPrimer, reviewDeciding: reviewDeciding,
                          trunkPending: trunkArrivals.blocksReview(), trunkShowing: trunkBatch != nil,
                          launchNoticesDeciding: launchNoticesDeciding || showWhatsNew || foundingGiftName != nil,
                          welcomeShowing: trunkWelcomeGrant != nil,
                          sceneActive: scenePhase == .active,
                          coverOfferBusy: coverOffers.isDeciding || coverOffer?.kind == .firstPost
                              || coverOffers.pending?.kind == .firstPost,
                          // 枠が取られて次の起動へ回した案内は、待たせない（お礼の知らせを止めない・札 #628）
                          welcomePending: trunkWelcome.hasPending && launchSlot.mayShow(.trunkWelcome),
                          // 「投稿しました」も出ている間は、評価・届いた画面・案内を待たせる（札 #628）
                          extrasShowing: rewardGrant != nil || coverOffer != nil || postedSummary.presented != nil
                              || MedalEarnedCenter.shared.presented != nil)
    }

    /// 起動から1回だけ（閉じると下の画面が現れ直して `.task` が走り直す・`TrunkArrivals.claimPreviewOffer`）
    private func offerPreviewTrunkArrival() async {
        guard PreviewSession.opensTrunkArrived, !trunkArrivals.previewOffered else { return }
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            if !ModalProbe.isPresenting() { break }
        }
        guard !ModalProbe.isPresenting(), trunkArrivals.claimPreviewOffer() else { return }
        // `-JPPreviewTrunkArrived 3` なら手持ちの見本を足して3枚（「まとめて貼る」の画面写真・2026-11-12）
        let more = TrunkSample.pocket.prefix(max(0, PreviewSession.trunkArrivedCount - 1))
            .map { TrunkArrivals.Arrival(label: $0, photoTitle: "") }
        trunkBatch = TrunkArrivals.Batch(arrivals: [.init(label: TrunkSample.arrived, photoTitle: "哲学の道の朝")] + more, coins: 1,
                                         stamp: PreviewSession.trunkArrivedStamp)
    }

    /// **ほかの画面が閉じてから**通知の説明を出す（初めての投稿が上がった・`PushPrimerStore.notePosted`）。
    /// 投稿の画面が閉じきり、Threads への共有の画面が続くならそれも閉じるまで待つ（最長で約30秒。
    /// 待ちきれなければ出さず、覚えもしない——次の投稿でもう一度確かめる）。
    /// 出す直前に許可を読み直す（`PushPrimer.shouldOffer`: まだ聞いていない人にだけ）
    private func offerPushPrimerWhenIdle() {
        Task { @MainActor in
            // 出した・出さなかったのどちらでも、評価のお願いの待ちを解く（`PushPrimerStore.isDeciding`）
            defer { pushPrimer.finishDeciding() }
            // 初めての投稿の「この1枚をカバーに」（#304）が決め終わり、閉じるまで待つ（差し出しが先・板 51）
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if PostModalGate.pushPrimerWaitIsOver(postModalSnapshot()) { break }
            }
            // 2026-11-22 判断（札 #628）: **投稿のあとは通知の説明の画面を出さない。** 初めての投稿の「投稿しました」の行
            // 「いいねや返事が来たら知らせる　オンにする」（`PostedSummarySheet`）に置いた。待つのは、評価のお願いを
            // 「投稿しました」が決まるまで待たせるため（`isDeciding`・上の `defer`）
        }
    }

    /// 初めてのフォロー・コメント・メッセージが送れた（`PushPrimerStore.noteReachedOut`・2026-11-15 札 #618）。
    ///
    /// 2026-11-15 判断: **会話・コメントの画面（シート）の上には割り込まない。** 送った直後に続けて書く人の
    /// 手を止めないよう、ほかの画面が閉じきり、投稿のあとの案内も出ていないときに出す。閉じるまで待つのは
    /// 最長10分（`PostModalGate.reachOutWaitLimit`）。待ちきれなければ出さず、覚えもしない——次に送ったときに
    /// もう一度確かめる。出すのは今と同じく端末で1回だけ（`consume`）、許可をまだ聞いていない人にだけ
    private func offerReachOutPrimerWhenIdle() {
        guard reachOutPrimerWait == nil, !pushPrimer.alreadyOffered else { return }
        reachOutPrimerWait = Task { @MainActor in
            defer { reachOutPrimerWait = nil }
            // 押したボタンの動き（フォロー中への切り替え・送った吹き出し）を見せてから
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            let started = Date()
            while !Task.isCancelled {
                if PostModalGate.reachOutPrimerMayShow(postModalSnapshot()), !ModalProbe.isTransitioning() { break }
                guard Date().timeIntervalSince(started) < PostModalGate.reachOutWaitLimit else { return }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard !Task.isCancelled, !showPushPrimer else { return }
            await push.refreshAuthorization()
            guard PostModalGate.reachOutPrimerMayShow(postModalSnapshot()),
                  pushPrimer.consume(signedIn: auth.userId != nil, permission: push.permission) else { return }
            pushPrimerMoment = .reachOut
            showPushPrimer = true
        }
    }

    private func offerPreviewPushPrimer() async {
        guard PreviewSession.opensPushPrimer else { return }
        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            if !ModalProbe.isPresenting() { break }
        }
        guard !ModalProbe.isPresenting() else { return }
        pushPrimerMoment = PreviewSession.pushPrimerMoment
        showPushPrimer = true
    }

    /// 「新しくなったこと」に、評価のお願いを足したもの（2026-10-07）。
    /// **修飾子の列を伸ばさない**ために分けてある（`tabsWithWhatsNew` と同じ理由・run 343）
    private var tabsWithReviewPrompt: some View {
        tabsWithAsk
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: reviewPrompt.requests) { _, _ in askForReviewWhenIdle() }
            // 道の駅のスタンプ（札 #829）: 投稿した写真に写っていたら、ほかの画面が閉じてから1回だけ聞く。台帳をその人のものに替える
            .modifier(MichiStampPromptHost(mayShow: { PostModalGate.trunkMayShow(postModalSnapshot()) }))
    }

    /// 「AI に頼む」の画面（札 #675・2026-11-21 判断）。上の帯の「✦ AI に頼む」、探すの結果の上の1行から全画面で開く。
    /// **修飾子の列を伸ばさない**ために分けてある（run 343 と同じ理由）
    private var tabsWithAsk: some View {
        tabsWithSigninMethods
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: tabRouter.askRequests) { _, _ in
                // 字は覗くだけ。受け取って消すのは AI の画面（回 1658: 全画面の中身が古い askPrefill（nil）で作られ、字が欄に入らなかった）
                askPrefill = tabRouter.pendingAskText
                #if DEBUG
                // UI テストの事実取り（`-JPPreviewPullProbe`）: 開く頼みを受けた時刻を印にする（札 #837・2026-12-04）
                if PreviewSession.pullProbe { DetailPullProbe.shared.mark("askTap", reset: true) }
                #endif
                switch AskOpening.next(menuShown: showMenu, pending: opensAskAfterMenu, presenting: ModalProbe.isPresenting()) {
                case .waiting:
                    break
                case .closeMenuFirst:
                    opensAskAfterMenu = true
                    showMenu = false
                case .open:
                    opensAskAfterMenu = false
                    showMenu = false
                    showAsk = true
                }
            }
            // 開いたはずなのに出ていない回は戻す（お知らせ・メッセージと同じ守り）
            .onChange(of: showAsk) { _, _ in sheetGate.resetIfNotShown($showAsk) }
            .fullScreenCover(isPresented: $showAsk) {
                let _ = DetailPullProbe.stamp("cover")
                AskScreen(engine: askEngine, prefill: askPrefill, onClose: { showAsk = false })
                    // 下へ引いている間、引いた所から下の画面（探す・ホーム）が見える（2026-11-25 確かめ役の指摘: 後ろが黒かった）。
                    // 地は AI の画面が自分で塗る（`AskScreen.body`）
                    .presentationBackground(Color.clear)
            }
            .onChange(of: auth.userId) { _, _ in askEngine.reset() }
    }

    /// 「サインインの方法」（札 #601・2026-11-23 owner）。「Apple でサインインできます」などの知らせを押したら、
    /// 設定の同じ画面をシートで開く。**修飾子の列を伸ばさない**ために分けてある（run 343 と同じ理由）
    private var tabsWithSigninMethods: some View {
        tabsWithMessages
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .onChange(of: router.signinMethodsRequests) { _, _ in takeSigninMethodsRequest() }
            .onAppear { takeSigninMethodsRequest() }
            .onChange(of: auth.userId) { _, _ in showSigninMethods = false }
            .sheet(isPresented: $showSigninMethods) {
                NavigationStack {
                    SigninMethodsView()
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                SheetCloseButton(action: { showSigninMethods = false })
                                    .accessibilityIdentifier("signinMethods.close")
                            }
                        }
                }
            }
    }

    /// 知らせを受け取る。ログインしていなければ開かない（前の人あての知らせを次の人で開かない）。
    /// ほかの画面が上に出ていれば閉じられるのを待つ（お知らせ・メッセージと同じ待ち方・`activityWaitLimit`）
    private func takeSigninMethodsRequest() {
        guard router.takeSigninMethods() else { return }
        signinMethodsWait?.cancel()
        signinMethodsWait = Task { @MainActor in
            let started = Date()
            while !Task.isCancelled && auth.isResolving {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            let owner = auth.userId
            while !Task.isCancelled && ModalProbe.isPresenting()
                    && Date().timeIntervalSince(started) <= Self.activityWaitLimit {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            guard !Task.isCancelled, let owner, auth.userId == owner, !ModalProbe.isPresenting() else { return }
            showSigninMethods = true
        }
    }

    /// メッセージの受信箱（2026-11-10 札 #505）。**修飾子の列を伸ばさない**ために分けてある（run 343 と同じ理由）
    private var tabsWithMessages: some View {
        tabsWithWhatsNew
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            // 見出しの吹き出し → 受信箱
            .onChange(of: tabRouter.messagesRequests) { _, _ in
                showMenu = false
                openHeaderSheet($showMessages)
            }
            // 開いたはずなのに出ていない回は戻す（お知らせと同じ守り）
            .onChange(of: showMessages) { _, shown in
                // 出せなかった回の行き先は残さない（後で吹き出しから開いた回に勝手に積まない）
                if !shown { messagesTarget = nil }
                sheetGate.resetIfNotShown($showMessages)
            }
            // メッセージの通知を押した → 受信箱を出して、その会話を積む
            .onChange(of: router.conversationRequests) { _, _ in takeConversationRequest() }
            .onAppear { takeConversationRequest() }
            // 吹き出しの点の数え直し（ログイン・前面に戻る・開いている間に通知が届いた）
            .task(id: auth.userId) { await refreshMessages() }
            .task(id: router.arrivals) {
                guard router.arrivals > 0 else { return }
                await refreshMessages()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await refreshMessages() } }
                if phase == .background { messagesWait?.cancel() }
            }
            // アイコンの数字を受信箱の控えに合わせる（読んだ・読み直した・承認した・消した）
            .onChange(of: messages.inbox) { _, _ in syncBadgeWithMessages() }
            // お知らせの未読が読めた・変わったときも合わせる（受信箱が先に読めた回にお知らせの分を落とさない）
            .onChange(of: unread) { _, _ in syncBadgeWithMessages() }
            .onChange(of: unreadOwner) { _, _ in syncBadgeWithMessages() }
            .sheet(isPresented: $showMessages, onDismiss: {
                messagesTarget = nil
                Task { await refreshMessages() }
            }) {
                NavigationStack {
                    DMInboxView(openConversation: $messagesTarget)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                SheetCloseButton(action: { showMessages = false })
                                    .accessibilityIdentifier("messages.close")
                            }
                        }
                }
                .sheetToasts()
            }
    }

    /// 見出しの吹き出しの点（受信箱に未読の会話。リクエストとブロックした相手は数えない）
    private var messagesUnread: Bool { messages.hasUnread(hiding: hidden.blockedUserIds) }

    /// アイコンの数字＝お知らせの未読＋メッセージの未読会話（サーバーの `sendToDevices` と同じ・`AppBadge`）。
    /// **今の人の読めた控えのときだけ**置く（読み込み中・人が替わった直後に 0 で上書きしない）
    private func syncBadgeWithMessages() {
        guard let count = AppBadge.syncValue(
            me: auth.userId, bellOwner: unreadOwner, bellUnread: unread,
            messagesOwner: messages.owner, messagesLoaded: messages.phase == .loaded,
            messagesUnread: messages.inbox.unreadConversations(hiding: hidden.blockedUserIds)) else { return }
        Task { await push.setBadge(count) }
    }

    private func refreshMessages() async {
        // グループ（未読の点・入口を出すか・2026-11-20 札 #582。口が無いサーバーでは何も変わらない）と、
        // 旅行プランの会話の未読（2026-12-25）も点に出す
        await messages.refreshAll(dm: environment.dm, trips: environment.tripShare, groups: environment.groups,
                                  owner: auth.userId)
    }

    /// メッセージの通知を受け取る。受信箱が出ていればそこへ積み、ほかの画面が出ていれば閉じられるのを待つ
    /// （お知らせと同じ待ち方・`activityWaitLimit`。勝手に閉じない——書きかけを抱えた画面がある）。
    ///
    /// 2026-12-21 判断: **お知らせだけはこちらで閉じる**（書きかけを抱えない。前は待つだけで、お知らせを見ている間に
    /// 押しても何も起きなかった）。待ちきれなかった回とログインが切れていた回は、いいねなどの知らせと同じ形の一言を出す
    private func takeConversationRequest() {
        guard let id = router.takePendingConversation() else { return }
        messagesWait?.cancel()
        if showMessages, !ModalProbe.isPresenting() {
            // 出ていないのに true のまま（出せなかった回）。戻してから開く
            showMessages = false
        }
        // **今の人の会話でなければ開かない**（ログアウト・切り替えの前に届いた前の人の通知を、次の人で開かない）。
        // 会話の上に編集などの画面が出ている間は、下の待ちで閉じられるのを待つ（会話を替えると書きかけごと消える）
        if showMessages, !ModalProbe.isStacked() {
            guard DMOpenRules.opensInInbox(conversationId: id, currentUser: auth.userId) else { return }
            messagesTarget = id
            return
        }
        if !showMessages { closeHeaderSheetsIfAlone() }
        messagesWait = Task { @MainActor in
            while !Task.isCancelled && auth.isResolving {
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
            let owner = auth.userId
            // 数えるのは、ほかの画面が閉じるのを待った長さだけ（冷えた起動のログインの確認は含めない）
            let started = Date()
            // 受信箱が出ていれば、その上の画面だけを待つ
            repeat {
                try? await Task.sleep(nanoseconds: 300_000_000)
            } while !Task.isCancelled && (showMessages ? ModalProbe.isStacked() : ModalProbe.isPresenting())
            guard !Task.isCancelled else { return }
            switch DMOpenRules.afterWaiting(conversationId: id, ownerWhenTapped: owner, currentUser: auth.userId,
                                            waited: Date().timeIntervalSince(started),
                                            openLimit: Self.activityWaitLimit, hintLimit: Self.activityHintLimit) {
            case .open:
                if !showMessages { select(.home, at: "takeConversationRequest") }
                messagesTarget = id
                showMessages = true
            case .hint:
                // 受信箱が出ていれば、一覧に出ている
                if !showMessages {
                    toasts.show(L("新しいメッセージは、右上の吹き出しから見られます",
                                  "Your new message is waiting in the chat bubble at the top right"))
                }
            case .signIn:
                toasts.show(SignUpBenefit.message.signInReason, kind: .info,
                            actionTitle: SignInPrompt.signUpLabel,
                            action: { notificationsSignIn = SignInRequest(reason: SignUpBenefit.message.signUpReason, entry: .signUp) },
                            secondaryTitle: SignInPrompt.loginLabel,
                            secondaryAction: { notificationsSignIn = SignInRequest(reason: SignUpBenefit.message.signInReason) })
            case .nothing:
                break
            }
        }
    }

    /// **ほかの画面が閉じてから**評価をお願いする。投稿は全部上がると画面を閉じ、
    /// Threads への共有の画面が続くこともあるので、出ているものが無くなるまで待つ
    /// （最長で約45秒。待ちきれなければ頼まず、次のうれしい瞬間に回す）
    private func askForReviewWhenIdle() {
        Task { @MainActor in
            // 通知の説明と1つの判断にする（2026-10-11 判断・`PushPrimerStore.letsReviewAsk`）。
            // 同じ投稿のあとに両方の合図が来る。説明が決め終わるまで待ち、説明を出した回は頼まない
            let offeredAtStart = pushPrimer.alreadyOffered
            // 届いた画面はこの判断が終わるまで待つ（評価の窓と全画面を重ねない・`PostModalGate`）
            reviewDeciding = true
            defer { reviewDeciding = false }
            // 「投稿しました」の見送りの印は、この待ちの間に出たときだけ効き、待ちが終われば下ろす（札 #628）
            postedSummary.beginReviewWait()
            defer { postedSummary.endReviewWait() }
            _ = await PostModalGate.wait(tries: 30, snapshot: postModalSnapshot,
                                         until: PostModalGate.reviewWaitIsOver,
                                         sleep: { try? await Task.sleep(nanoseconds: 1_500_000_000) })
            // 届いた画面が出ている・出すものが残っている間は頼まない（次のうれしい瞬間に回す）
            guard PostModalGate.reviewMayAsk(postModalSnapshot()),
                  pushPrimer.letsReviewAsk(offeredAtStart: offeredAtStart),
                  // 「投稿しました」を出した投稿では頼まない（投稿のあとで割り込むのは1つまで・札 #628）。数えた分は残す
                  !postedSummary.takeReviewSkip(),
                  reviewPrompt.consume() else { return }
            #if canImport(StoreKit)
            requestReview()
            #endif
        }
    }

    /// 下の札に「新しくなったこと」を足したもの（2026-10-04）。
    /// **`tabs` の修飾子の列に足さない**——長すぎて Xcode の型検査が時間切れになった（run 343）
    private var tabsWithWhatsNew: some View {
        tabs
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
        .onChange(of: selection) { _, now in
            if stackResets.arrive(at: now) { rebuildStack(now) }
        }
        // 「新しくなったこと」の項目 → ホームの札へ
        .onChange(of: tabRouter.homeRequests) { _, _ in
            // シートを閉じる前に見る（シートの中から来た回はホームの位置を残す）
            if tabRouter.takeHomeRootReset(homeSelected: selection == .home, covered: ModalProbe.isPresenting()) {
                homeStackId += 1
            }
            showMenu = false
            // 見頃のお知らせやサイトのリンクは、お知らせを閉じてからホームに積む（下で開いて見えなかった・2026-12-21）
            closeHeaderSheetsIfAlone()
            select(.home, at: "homeRequests")
        }
        // **札へ移るときはメニューのシートも下ろす**（2026-10-04 判断: メニュー → 設定 →
        // 「新しくなったこと」から札へ移ると、メニューのシートが上に残って移った先が見えない。
        // メニュー自身の行は先に閉じている）。札を切り替えるのは `tabs` の側
        .onChange(of: tabRouter.myPageRequests) { _, _ in
            showMenu = false
            closeHeaderSheetsIfAlone()
        }
        .onChange(of: tabRouter.searchRequests) { _, _ in
            showMenu = false
            closeHeaderSheetsIfAlone()
        }
        // お知らせのシートも下ろす（2026-10-21: お知らせ → 光と天気の知らせの空の「撮影スポットを探す」から
        // 地図へ移ると、シートが上に残って地図が見えない）
        // 受信箱も同じ（2026-12-25: 受信箱から進んだ人のトランクで「〇〇を地図で見る」を押しても、下で開いて見えなかった）
        .onChange(of: tabRouter.mapRequests) { _, _ in
            showMenu = false
            showNotifications = false
            closeHeaderSheetsIfAlone()
        }
        // **更新して初めて開いたときに1回だけ**「新しくなったこと」を出す（`WhatsNewGate`）。
        // 規約の画面の後（このタブが出てから）。描き終わるのを少し待つ——出てきた瞬間に
        // シートを出すと黙って無視されることがある。通知を押して起動した回など、ほかのシートが
        // 先に出ていたら出さない（覚えないので、次の起動で出る）
        //
        // 2026-11-22 判断（札 #628）: **シートは大きく変わる版（`WhatsNew.json` の `announce`）だけ。** ふつうの版は
        // ホームの印（`WhatsNewHomeBadge`）だけにし、押した人だけ読む。シートも起動の1枠を取る（`LaunchNoticeSlot`）
        .task {
            // 「新しくなったこと」をシートで出さない回は、そのまま初期ユーザー章の贈り物を確かめる
            guard whatsNew.presentation == .sheet else {
                await decideFoundingGift()
                return
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled, whatsNew.presentation == .sheet, !ModalProbe.isPresenting(),
                  launchSlot.claim(.whatsNew) else {
                // 出さなかった回も、起動の案内は決め終わり（はじめての硬貨の案内を待たせない）
                launchNoticesDeciding = false
                return
            }
            whatsNewReleases = whatsNew.pending
            whatsNew.markSeen()
            showWhatsNew = true
        }
        // 「新しくなったこと」を閉じたら、続けて贈り物を確かめる（重ねて出さない）
        .sheet(isPresented: $showWhatsNew, onDismiss: { Task { await decideFoundingGift() } }) {
            WhatsNewView(releases: whatsNewReleases)
        }
    }

    /// 札と、その上の修飾子（2026-10-10 判断: 1つの式に修飾子が長く連なって、本物の Swift が
    /// 「型の検査が時間内に終わらない」で落ちた（Mac run・49997bc9）。投稿まわりとシートを段に分け、
    /// 1つの式を短くした。`tabsBase` → `tabsWithPostChoice` → `tabsWithPostSheets` → `tabs`）
    private var tabs: some View {
        tabsWithPostSheets
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            .task(id: auth.userId) { await offerInterruptedUpload() }
            .alert(L("送れなかった投稿があります", "Posts didn\u{2019}t finish sending"),
                   isPresented: Binding(get: { interruptedUpload != nil },
                                        set: { if !$0 { interruptedUpload = nil } }),
                   presenting: interruptedUpload) { notice in
                if let id = notice.resumeId {
                    // 古い順に1件だけ戻す。残りは次に投稿の画面を開いたとき・次の起動で
                    Button(L("続きから", "Continue")) {
                        settleInterruptedUpload(notice, cleaning: false)
                        resumeJournalId = id
                        showPhotoUpload = true
                    }
                }
                if !notice.cleanupIds.isEmpty {
                    Button(UploadDraftRules.cleanupButtonTitle(count: notice.cleanupIds.count), role: .destructive) {
                        settleInterruptedUpload(notice, cleaning: true)
                    }
                }
                Button(notice.resumeId == nil ? Labels.Common.close : L("あとで", "Later"), role: .cancel) {
                    settleInterruptedUpload(notice, cleaning: false)
                }
            } message: { notice in
                Text(notice.message)
            }
            .sheet(isPresented: $showMenu, onDismiss: {
                tabRouter.menuSheetClosed()
                if opensAskAfterMenu {
                    opensAskAfterMenu = false
                    showAsk = true
                }
            }) {
                NavigationStack { SiteMenuView() }
                    .sheetToasts(bottom: ToastPlacement.base)
            }
            // お知らせを閉じたら数え直す（タブではなくシートになったので）
            .sheet(isPresented: $showNotifications, onDismiss: { Task { await refreshUnread(keepOnFailure: true) } }) {
                notificationsSheet
            }
    }

    /// お知らせのシートの中身
    private var notificationsSheet: some View {
        NavigationStack {
            NotificationsView()
                // **閉じる口を画面に置く。** タブからシートへ移したとき
                // 閉じるボタンを足しておらず、下へ払う以外に閉じる手段が
                // 無かった——owner は「✕が見えない、閉じられない」と
                // 受け取った（2026-09-25）。置き場所はほかのシート
                // （写真の編集・曲の選択）と同じ `cancellationAction`
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton(action: { showNotifications = false })
                            .accessibilityIdentifier("notifications.close")
                    }
                }
        }
        .sheetToasts()
    }

    /// 投稿の画面（旅の写真・投稿・ストーリー）
    private var tabsWithPostSheets: some View {
        tabsWithPostChoice
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            // **閉じきってから投稿画面を開く**（onDismiss）。閉じている途中に次を出すと出ないことがある
            .fullScreenCover(isPresented: $showTripImport, onDismiss: {
                importTrip = nil
                pendingTripPhotos = TripImportHandoff.photosForUpload(opener: .tripFlow, pending: pendingTripPhotos)
                if !pendingTripPhotos.isEmpty {
                    showPhotoUpload = true
                } else if postSinglyAfterTripImport {
                    // 旅が見つからなかった回の「1枚ずつ投稿する」（2026-11-12）。ふつうの投稿の画面（写真なし）
                    showPhotoUpload = true
                }
                postSinglyAfterTripImport = false
            }) {
                // **開いている間だけ受ける**（閉じたあとに届いた読み込みの結果で控えを汚さない）。
                // 端末の一冊から来たら、その旅を開いた形で出し、棚が読んだ要約を使う（読み直さない）
                LibraryTripFlowView(opening: importTrip,
                                    preloaded: importTrip == nil ? nil : DeviceTripShelfStore.shared.preloadedShots,
                                    onPostSingly: { postSinglyAfterTripImport = true }) { photos, trip in
                    pendingTripPhotos = TripImportHandoff.received(photos, flowOpen: showTripImport)
                    pendingImportedTrip = trip
                }
            }
            // 端末の写真の一冊の「この旅の写真を投稿する」（2026-10-16）。ほかの投稿の画面が出ていたら開かない
            .onChange(of: tabRouter.tripImportRequests) { _, _ in
                let trip = tabRouter.takePendingImportTrip()
                guard PostRequestGate.opens(busy: postScreensShown) else { return }
                importTrip = trip
                pendingTripPhotos = []
                showTripImport = true
            }
            // ①現像の「題・公開範囲を変える」（2026-11-12 札 #543）。現像の画面が閉じきってから届く。
            // メニューなどのシートの中から来たら、閉じきってから開く。開けなければ「もう一度」（写真とひとことを失わない）
            .onChange(of: tabRouter.developUploadRequests) { _, _ in
                if let request = tabRouter.takePendingDevelopUpload() { openDevelopUpload(request) }
            }
            // 端末の写真の一冊を後ろで読む（許されていれば・起動とログインのたび）。読むのは前回より新しい写真だけ
            .task(id: auth.userId) {
                // ログインの有無を店に知らせる（ログインしていない間は前面に戻っても読まない）
                DeviceTripShelfStore.shared.setSignedIn(auth.userId != nil)
                if auth.userId != nil { DeviceTripShelfStore.shared.startIfAllowed() }
                // 写真アプリの共有（拡張）から来た写真で投稿の画面を開く（`ShareInboxOpener`・板の頁12 案9）。
                // 起動とログインのたびと、前面に戻るたび（下の scenePhase）。拡張が入るまで（札 #868）置き場が無く、何もしない
                ShareInboxOpener.openIfAny()
            }
            // **閉じたら知らせる**（`TabRouter.postSheetsClosed`）。マイページの
            // 格子とストーリーの行はこれを見て読み直す
            .sheet(isPresented: $showPhotoUpload, onDismiss: {
                tabRouter.postSheetClosed()
                TripPostCenter.shared.openWaiting()
            }) {
                uploadSheet
            }
            // 2026-10-30 判断 #406: ストーリーを作る画面は**端末の画面いっぱい**（`fullScreenCover`）で出す。
            // 大きいカードのシートで出すと、上の隙間（時計の帯〜✕ の上）に下の画面（開いた元の画面の
            // カバー写真など）が透けた（TestFlight 1.1.45・owner「ストーリー作成枠の外の背景が写ってる？」）。
            // 板 StoryComposer も閲覧画面と同じく全画面（写真は上の端から）。閉じるのは ✕ と
            // 「保存せずに閉じる」の確認だけ（書きかけがある間は、下へ払う口も元から `unsavedCloseGuard` で止めていた）。
            // ⚠️ 入口は2つ（ここと `StoriesRow`）。片方だけシートに戻さない（`StoryComposerPresentationTests`）
            .fullScreenCover(isPresented: $showStoryComposer, onDismiss: {
                openStoryDraftId = nil
                storyStartsWithCamera = false
                tabRouter.postSheetClosed()
            }) {
                NavigationStack { StoryComposerView(openDraft: openStoryDraftId, startsWithCamera: storyStartsWithCamera) }
            }
            // 旅を投稿したら、上げ終わりを待たずにその一冊を開く（2026-12-28・`TripPostCenter`）
            .modifier(TripPostedPresenter(closeSheets: { closeSheetsForPost() }, isFree: { postScreensAreFree() }))
            // 端末の検索で押した自分の旅・写真を開く。ログアウトしたら載せた物を消す（案8・`OwnSpotlightOpener`）
            .modifier(OwnSpotlightOpener(userId: auth.userId))
            // アイコン長押しの「ストーリーを撮る」（札 #500）。ログイン済みで、ほかの画面が出ていないときだけ開く
            .modifier(StoryShortcutOpener(
                signedIn: auth.userId != nil,
                anotherScreenShown: { !PostRequestGate.opens(busy: postScreensShown) || ModalProbe.isPresenting() },
                open: {
                    storyStartsWithCamera = CameraPicker.isAvailable
                    showStoryComposer = true
                }))
    }

    /// 🔴 **送っている途中でアプリが終了した投稿を知らせる**（2026-10-16）。以前はまだ送れていない写真が
    /// 知らせも無く消えた。控え（`UploadDraftStore.Slot.auto` の `sending`）が残っていたら、起動のあと一度だけ。
    /// ほかの画面（規約・新しくなったこと）が出ていたら出さない——投稿の画面を開いたときにも尋ねる
    private func offerInterruptedUpload() async {
        guard let userId = auth.userId, checkedInterruptedFor != userId else { return }
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard !Task.isCancelled, auth.userId == userId, !showPhotoUpload, !ModalProbe.isPresenting() else { return }
        checkedInterruptedFor = userId
        // 送信の控え（`journey-photo-upload-draft:send:<userId>:<ID>`）を古い順に数える
        // 裏の係が送っている・持っている投稿の控えは数えない（2026-11-18 案 B2）
        let held = PostUploadCenter.shared.heldJournalIds
        interruptedUpload = UploadDraftRules.interruptedNotice(
            UploadDraftStore().journals(for: userId).filter { !held.contains($0.id) })
    }

    /// 知らせに答えた。戻せない控え（届いたか分からない写真だけ）は片づけ、「古いものを片づける」なら
    /// 勧めた控えも消す（`UploadDraftRules.journalsToClean`）
    private func settleInterruptedUpload(_ notice: UploadDraftRules.InterruptedNotice, cleaning: Bool) {
        guard let userId = auth.userId else { return }
        let store = UploadDraftStore()
        for id in notice.unsureOnlyIds + (cleaning ? notice.cleanupIds : []) {
            store.sibling(.send(id)).clear(for: userId)
        }
    }

    /// 投稿画面。旅の写真から来たときは、その写真を並べて**非公開で**始める。
    /// 写真の無い観光スポットへの誘いから来たとき（`pendingTripSpot`・2026-11-29）は、その観光スポットを行き先にして公開で始め、
    /// その観光スポットの写真が上がったら、もう誘わない（`FirstPhotoInviteModel.notePosted`）
    private var uploadSheet: some View {
        // 送るのは画面を閉じたあと（裏の係）なので、行き先と人は**開いたときの値**を持たせる
        let inviteSpot = pendingTripSpot
        let userId = auth.userId
        return NavigationStack {
            UploadView(initialTag: pendingThemeTag, spot: pendingTripSpot, initialPhotos: pendingTripPhotos,
                       startPrivate: DevelopTrips.uploadStartsPrivate(hasTripPhotos: !pendingTripPhotos.isEmpty,
                                                                   chosePublic: pendingTripPublic),
                       openingNotice: pendingTripNotice,
                       initialCapture: pendingCapture,
                       resumeJournal: resumeJournalId,
                       openDraft: openPostDraftId,
                       openTrip: pendingTripPlan,
                       importedTrip: pendingTripPhotos.isEmpty ? nil : pendingImportedTrip,
                       // 上がった写真をマイページ・ホームに先に並べる（`TabRouter.lastPosted`）
                       onSaved: { photo in
                           tabRouter.notePosted(photo)
                           FirstPhotoInviteModel.shared.notePosted(photo, spot: inviteSpot, userId: userId)
                       })
        }
    }

    /// 投稿の選択（下の「投稿」）と、構図を重ねて撮る（作例なし）
    private var tabsWithPostChoice: some View {
        tabsBase
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
            // 今日のテーマの「参加する」から来たときのタグ。
            // **投稿画面を閉じたら忘れる**（次の投稿に引きずらない）
            .onChange(of: showPhotoUpload) { _, shown in
                if !shown {
                    pendingThemeTag = nil
                    // 旅の写真も同じ（次の投稿に同じ写真が並ばない）
                    pendingTripPhotos = []
                    pendingTripPublic = false
                    pendingTripSpot = nil
                    pendingTripNotice = nil
                    pendingTripPlan = nil
                    pendingImportedTrip = nil
                    // 構図を重ねて撮った1枚も同じ
                    pendingCapture = nil
                    // 送れなかった投稿の「続きから」も1回だけ
                    resumeJournalId = nil
                    // 下書きの一覧から開いた下書きも1回だけ（#400）
                    openPostDraftId = nil
                }
            }
            // 2026-11-18 判断（案 B1・owner 採用）: 下の「投稿」は**すぐ写真の一覧**（前の選ぶシート #187 はやめた）。
            // 一覧・欄・作る画面を1つの画面いっぱいの覆いで出す（下の「投稿 | ストーリー」で入れ替える）
            .fullScreenCover(isPresented: $showPostChoice, onDismiss: createFlowDismissed) {
                CreateFlowView(flow: createFlow)
            }
            // 構図を重ねて撮る（作例なし）。「投稿」で撮った1枚を受け、**閉じきってから**投稿画面を開く
            .composeGuidePresenter(composeLauncher, spotName: nil,
                                   onPost: { capture in pendingCapture = capture },
                                   onDismiss: postCapturedPhotoIfAny)
            // 投稿のシートの「下書き n ›」（2026-11-12）。開くのはマイページの一覧と同じ道（`TabRouter.openDraft`）。
            // 一覧を閉じてから頼む——`openDraftWhenFree` は一覧（`postScreensShown`）が閉じきるのを待って開く
            // 0件の「写真を選ぶ」は、一覧が閉じきってから投稿の画面を開く（投稿のシートと同じ `postChoiceDismissed`）
            .sheet(isPresented: $showPostDrafts, onDismiss: {
                tabRouter.postSheetClosed()
                postChoiceDismissed()
            }) {
                NavigationStack {
                    DraftsView(presentation: .sheet,
                               onOpen: { entry in
                                   showPostDrafts = false
                                   tabRouter.openDraft(entry)
                               },
                               onChoosePhotos: {
                                   pendingPostChoice = .photo
                                   showPostDrafts = false
                               })
                }
            }
            // 「カメラで撮る」。投稿画面の帯の「追加」→「写真を撮る」と同じカメラ（`CameraPicker`）
            .fullScreenCover(isPresented: $showPostCamera, onDismiss: postCapturedPhotoIfAny) {
                CameraPicker { capture in pendingCapture = capture }
                    .ignoresSafeArea()
            }
            // 空の画面の「次の一手」（`TabRouter.openPost`）。**ほかの投稿の画面が出ていたら開かない**
            // （端末の旅の一冊の「この旅の写真を投稿する」と同じ `postScreensShown` を見る）
            .onChange(of: tabRouter.postRequests) { _, _ in
                guard let kind = tabRouter.takePendingPost(),
                      PostRequestGate.opens(busy: postScreensShown) else { return }
                // 会話の「＋」の「写真を投稿する」など、受信箱やお知らせの中から来た回は、そのシートを閉じてから開く
                // （2026-12-25。前はシートの上に出せず、何も起きないまま旗だけ残った）。メニューや、閉じている途中の全画面も同じ
                guard !showMessages, !showNotifications, !ModalProbe.isPresenting() else {
                    choosePostAfterHeaderSheets(kind)
                    return
                }
                choosePost(kind)
            }
            // 下書きの一覧から下書きを開く（`TabRouter.openDraft`・2026-10-29・#400）。作る画面から別の種類の
            // 下書きを選んだ回は、その画面が閉じきるのを待ってから開く（重ねると iOS が遷移を取りこぼす）
            .onChange(of: tabRouter.draftRequests) { _, _ in
                guard let entry = tabRouter.takePendingDraft() else { return }
                guard !openingDraft else {
                    queuedDraft = entry
                    return
                }
                openingDraft = true
                Task {
                    var next: DraftLibrary.Entry? = entry
                    while let current = next {
                        await openDraftWhenFree(current)
                        next = queuedDraft
                        queuedDraft = nil
                    }
                    openingDraft = false
                }
            }
    }

    /// **投稿の画面が出ているか**の旗の並び。空の画面の一手と端末の旅の一冊は、どれか1つでも出ていたら
    /// 開かない（重なる）。2026-10-16 判断: 2か所で別々に書いていたら、#260 側に「カメラで撮る」が抜けた。
    /// 1か所にまとめ、⚠️ 投稿の画面を足したらここに足す
    private var postScreensShown: [Bool] {
        [showTripImport, showPhotoUpload, showStoryComposer, showPostChoice, showPostCamera, showPostDrafts]
    }

    /// 投稿の画面を開けるか。投稿の画面の旗は空の画面の一手と同じ並び（`postScreensShown`）を見る。加えて、ほかのシート
    /// （ストーリーの輪から開いた作る画面・受信箱など）が閉じきっているか
    private func postScreensAreFree() -> Bool {
        PostRequestGate.opens(busy: postScreensShown) && !ModalProbe.isPresenting()
    }

    /// 登録した人の続き（`SignUpNextStep`）を開けるか。ログインの画面が閉じきっていて、ほかの画面（投稿、お知らせ、受信箱、
    /// 起動の案内、はじめての硬貨）も出ていない・出かけていないとき。同じ瞬間に2つ出すと、片方が黙って出ない
    private func signUpNextMayOpen() -> Bool {
        postScreensAreFree() && !ModalProbe.isTransitioning() && !showNotifications && !showMessages && !showMenu
            && !showWhatsNew && foundingGiftName == nil && trunkWelcomeGrant == nil
    }

    /// 受信箱とお知らせのシートを閉じ、閉じきってから投稿の画面を開く
    private func choosePostAfterHeaderSheets(_ kind: PostEntry) {
        Task { @MainActor in
            guard await TabRouter.waitUntilFree(closing: { closeSheetsForPost() }, isFree: { postScreensAreFree() }) else {
                toasts.show(L("投稿の画面を開けませんでした。もう一度お試しください",
                              "Couldn\u{2019}t open the post screen. Please try again."), kind: .failure)
                return
            }
            choosePost(kind)
        }
    }

    /// 整えた写真か、旅の見直しで決めたことを、投稿の画面で開く（`TabRouter.deliver`）。同じ旅の頼みは、あとの方だけを残す
    private func openDevelopUpload(_ request: TabRouter.DevelopUploadRequest) {
        let key = request.tripPlan?.trip.id ?? UUID().uuidString
        developUploadWaits[key]?.cancel()
        developUploadWaits[key] = Task { @MainActor in
            await TabRouter.deliver(request, closing: { closeSheetsForPost() }, isFree: { postScreensAreFree() }, present: { request in
                pendingTripPhotos = request.photos
                pendingImportedTrip = nil
                pendingTripPublic = request.published
                pendingTripSpot = request.spot
                pendingTripNotice = request.notice
                pendingTripPlan = request.tripPlan
                showPhotoUpload = true
            }, waiting: {
                toasts.show(L("いま開いている画面を閉じると、投稿の画面が開きます",
                              "The post screen will open once you close the current screen."), kind: .info)
            })
        }
    }

    /// 投稿の画面の前に、見出しから開いたシートを閉じる（上に別の画面が重なっている間は閉じない）
    private func closeSheetsForPost() {
        closeHeaderSheetsIfAlone()
        if !ModalProbe.isStacked() { showMenu = false }
    }

    /// 下書きを開く。ほかの投稿の画面・シートが出ている間は少し待つ（最大およそ3秒・出ないままなら開かない——
    /// 一覧に残っているので、もう一度押せる）
    private func openDraftWhenFree(_ entry: DraftLibrary.Entry) async {
        guard await TabRouter.waitUntilFree(isFree: { postScreensAreFree() }) else {
            // 開けなかったことを黙らない（下書きは一覧に残っているので、もう一度押せる）
            toasts.show(L("下書きを開けませんでした。もう一度お試しください", "Couldn\u{2019}t open the draft. Please try again."),
                        kind: .failure)
            return
        }
        switch entry.kind {
        case .post:
            pendingTripPhotos = []
            pendingCapture = nil
            openPostDraftId = entry.id
            showPhotoUpload = true
        case .story:
            openStoryDraftId = entry.id
            showStoryComposer = true
        }
    }

    /// 投稿の入口（写真の一覧）が閉じきった。写真・ストーリーを出した回はマイページ・ホームに知らせ
    /// （`postSheetClosed`）、一覧の上・中の入口（旅の写真から・構図・下書き）が押されていれば、それを開く
    private func createFlowDismissed() {
        if createFlow.used { tabRouter.postSheetClosed() }
        TripPostCenter.shared.openWaiting()
        if let entry = createFlow.takeChosen() { pendingPostChoice = entry }
        postChoiceDismissed()
    }

    /// 投稿の入口を開く（下の「投稿」・空の画面の一手）。開くたびに状態を作り直す
    private func openCreateFlow(_ mode: CreateFlowRules.Mode) {
        createFlow = CreateFlow(mode: mode)
        showPostChoice = true
    }

    /// 入口・下書きの一覧が閉じきってから、次の画面を開く。
    /// 先に次の sheet / fullScreenCover を立てると、iOS が遷移を取りこぼすことがある。
    private func postChoiceDismissed() {
        if let kind = pendingPostChoice {
            pendingPostChoice = nil
            choosePost(kind)
        }
        openCompositionIfRequested()
    }

    /// 投稿の選択で選ばれたもの
    private func choosePost(_ kind: PostEntry) {
        switch kind {
        case .photo:
            // 2026-11-18（案 B1）: 写真を投稿は**写真の一覧から**（前は投稿の画面が 0.9 秒待って OS の写真選びを開いた）
            pendingTripPhotos = []
            openCreateFlow(.post)
        case .story: openCreateFlow(.story)
        case .trip:
            pendingTripPhotos = []
            showTripImport = true
        case .composition:
            // シートが閉じきってから開く（`openCompositionIfRequested`）
            openCompositionAfterPostSheet = true
        case .camera:
            pendingCapture = nil
            showPostCamera = true
        case .drafts:
            showPostDrafts = true
        }
    }

    /// 投稿のシートが閉じきった。「構図を重ねて撮る」が押されていれば、作例なしで開く
    /// （2026-10-17 判断: 全員無料。Pro の確かめもサーバーへの問い合わせもしない・`ComposeGuideLauncher`）
    private func openCompositionIfRequested() {
        guard openCompositionAfterPostSheet else { return }
        openCompositionAfterPostSheet = false
        composeLauncher.open(make: { ComposeGuide.Launch(sample: nil, samples: []) })
    }

    /// 構図を重ねて撮る画面が閉じきった。「投稿」で撮った1枚があれば投稿画面を開く
    private func postCapturedPhotoIfAny() {
        guard pendingCapture != nil else { return }
        pendingTripPhotos = TripImportHandoff.photosForUpload(opener: .photo, pending: pendingTripPhotos)
        showPhotoUpload = true
    }

    /// 下のタブ（`selection`）を書く。**書き込みは全部ここを通す**（2026-11-04・札 #435）。
    /// UI テストのときだけ、どこで・何から何へ・起動から何 ms かを `PerfRecorder` に残す。動作は `selection = tab` と同じ
    private func select(_ tab: Tab, at site: String) {
        PerfRecorder.shared.recordSelection(site: site, from: selection, to: tab)
        selection = tab
    }

    /// 札の積み重ねを根から作り直す。**前に出ていない札は、前に出たときに**（`StackResets`）
    private func resetStack(_ tab: Tab) {
        if stackResets.ask(tab, selected: selection) { rebuildStack(tab) }
    }

    private func rebuildStack(_ tab: Tab) {
        switch tab {
        case .home: homeStackId += 1
        case .search: searchStackId += 1
        case .map: mapStackId += 1
        case .mypage: myPageStackId += 1
        case .post: break
        }
    }

    /// 下の札（`TabView` と5つの札の中身）。上の修飾子（`tabsBase`）とは型の境目で切る（1.1.99 の起動で落ちた件）
    private var tabBar: some View {
        // **同じ札をもう一度押したことを拾う。** `$selection` のままだと
        // 値が変わらないので何も届かない。本物の TabView は選ばれている札を
        // 押しても setter を呼ぶので、そこで比べる
        // 起動直後の停止の切り分け: タブの各画面が出た時刻（`.perfMark`・UI テストのときだけ・2026-11-07 札 #435 / #429）
        TabView(selection: Binding(
            get: { selection },
            set: { tapped in
                tabRouter.tabTapped(tapped.reselectable, alreadySelected: tapped == selection)
                select(tapped, at: "tabs.set")
            }
        )) {
            NavigationStack {
                GalleryView(unread: unread, onOpenNotifications: { openNotificationsFromBell() },
                            messagesUnread: messagesUnread)
                    // 親が描き直されただけでは描き直さない（未読の数が変わったときだけ・`GalleryView+Equatable`・札 #594）
                    .equatable()
                    .perfMark("tab.home.appear")
            }
            .id(homeStackId)
            .tint(WebTheme.foreground)
            .tabItem { Label(L("ホーム", "Home"), systemImage: "house") }
            .tag(Tab.home)

            NavigationStack {
                SearchView(unread: unread, onOpenNotifications: { openNotificationsFromBell() },
                           messagesUnread: messagesUnread)
                    // 親が描き直されただけでは描き直さない（ホームと同じ・`SearchView+Equatable`・札 #594 2026-11-24）
                    .equatable()
                    .perfMark("tab.search.appear")
            }
            .id(searchStackId)
            .tint(WebTheme.foreground)
            .tabItem { Label(Labels.Navigation.searchTab, systemImage: "magnifyingglass") }
            .tag(Tab.search)

            // **中央は投稿。** 押すと写真／ストーリーの2択が出る。
            // **画面は持たない**——`onChange` でシートを出し、元のタブへ戻す
            Color.clear
                .tabItem { Label(L("投稿", "Post"), systemImage: "plus.app") }
                .tag(Tab.post)

            // **4つ目は地図**（指示書 4-1 の並び）。旅の一冊は
            // マイページから開く——撮った本人の記録なので持ち場が合う
            NavigationStack {
                PhotoMapView(unread: unread,
                             onOpenNotifications: { openNotificationsFromBell() },
                             messagesUnread: messagesUnread,
                             onPost: { openCreateFlow(.post) })
                    // 親が描き直されただけでは描き直さない（ホームと同じ・`PhotoMapView+Equatable`・札 #594 2026-11-24）
                    .equatable()
                    .perfMark("tab.map.appear")
            }
            // 積み重ねを根まで戻すときだけ替わる（`TabRouter.resetsMapStack`・`resetsStack`）
            .id(mapStackId)
            .tint(WebTheme.foreground)
            .tabItem { Label(Labels.Navigation.mapTab, systemImage: "map") }
            .tag(Tab.map)

            NavigationStack {
                MyPageView()
                    .perfMark("tab.mypage.appear")
            }
            .id(myPageStackId)
            .tint(WebTheme.foreground)
            .tabItem { Label(Labels.Navigation.mypage, systemImage: "person") }
            .tag(Tab.mypage)
        }
    }

    /// 下の札（`tabBar`）と、その上の修飾子の前半（札の色・未読の数え直し・お知らせの行き先）。
    /// 1.1.99 の起動で落ちた件で `tabsBase` から分けた（1つの型の入れ子を浅くする）
    private var tabsUnread: some View {
        tabBar
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
        // **選んでいるタブは真鍮**（owner「デザインの箇所は白より真鍮色が好き」（2026-09-29））。
        // 中身には各タブの `.tint(WebTheme.foreground)`（白）で配り直す——真鍮を中身の
        // 既定の押せる色にまで広げない（`.borderedProminent` の白地の注記と同じ理由）。
        // 🔴 **札の色はここの tint だけでは決まらない**——SwiftUI は選んでいるタブの中身の
        // tint（白）を札に使うことがある（2026-10-02 の調査）。選択色はタブバーそのものに
        // 書いてある（`TabBarStyle.apply`・起動時）。ここの tint は残す（同じ色の念押し）
        .tint(WebTheme.accent)
        .task(id: auth.userId) { await refreshUnread(announce: true) }
        // **人が替わったら待ちをやめる。** `.task(id:)` の中で取り消すと、
        // 出てきた瞬間（`onAppear` で待ちを作った直後）にも走って、
        // 冷えた起動で押した分を自分で消してしまう。`onChange` は初回に走らない
        // （ログインの確認が終わった nil → ID は「替わった」ではない）
        .onChange(of: auth.userId) { previous, userId in
            if previous != nil {
                cancelActivityWait()
                // 前の人が選んだ写真で、投稿の画面を開かない
                developUploadWaits.values.forEach { $0.cancel() }
                developUploadWaits = [:]
            }
            // ホームとマイページに積んだ画面へ、前の人あての写真を残さない。
            // 🔴 探すとマップはまだ閉じない: 探すを作り直すと、次に開いた画面を UI テストが読めなくなる
            // （Mac の回で2回とも同じ・2026-12-28）。わけが分かるまで、前の版と同じ動きのままにする
            let owner = previous ?? stackOwner, byExpiry = auth.signedOutByExpiry
            func resets(rootOnScreen: Bool) -> Bool {
                TabRouter.resetsStack(owner: owner, to: userId, byExpiry: byExpiry, rootOnScreen: rootOnScreen)
            }
            if resets(rootOnScreen: tabRouter.myPageRootOnScreen) { resetStack(.mypage) }
            if resets(rootOnScreen: tabRouter.homeRootOnScreen) {
                Task {
                    // ホームは作り直すとすぐ一覧を読むので、前の人の口が外れてから
                    if userId == nil { await environment.gallery.previousRestrictedLoaderGone() }
                    // 待つ間に根へ戻っていれば、見えている根は作り直さない（根が自分で読み直す）
                    if !tabRouter.homeRootOnScreen { resetStack(.home) }
                }
            }
            stackOwner = TabRouter.stackOwner(owner, to: userId, byExpiry: byExpiry)
            awayDigest = nil
            // ホームの「登録するとできること」の札から入った人は、押した札の画面へ進む
            SignUpNextStep.shared.userChanged(from: previous, to: userId, current: { auth.userId },
                                              isFree: { signUpNextMayOpen() },
                                              open: { SignUpNextStep.open($0, router: tabRouter, toasts: toasts) })
        }
        // **前面に戻ったら数え直す。** 裏にいる間に届いた通知の分が、
        // お知らせを開くかログインし直すまでベルに出ていなかった
        .onChange(of: scenePhase) { _, phase in
            // 端末の写真の一冊は前面にいる間だけ読む（`DeviceTripShelfStore.setActive`・2026-10-16）
            DeviceTripShelfStore.shared.setActive(phase == .active)
            if phase == .active { ShareInboxOpener.openIfAny() }
            // 設定で写真への保存を許可して戻ったら、待っている物を保存する（`PhotoSaveCenter`）
            if phase == .active { Task { await PhotoSaveCenter.shared.returned() } }
            if phase == .active { Task { await refreshUnread(keepOnFailure: true, announce: true) } }
            if phase == .background { cancelActivityWait() }
        }
        .onDisappear { cancelActivityWait() }
        // 開いたはずなのに出ていない回は戻す
        .onChange(of: showNotifications) { _, _ in sheetGate.resetIfNotShown($showNotifications) }
        // **押した通知の行き先。** 数で見るのは、2回続けて押したときに
        // 「変わっていない」と見なされて2回目が効かなくなるため
        .onChange(of: router.openActivityRequests) { _, _ in
            takeActivityRequest()
        }
        // **画面が出てきたときにも取りに行く。** 冷えた状態から押した回・
        // 規約の同意画面が出ていた回は、数が変わった瞬間にここが居なかった
        .onAppear { takeActivityRequest() }
        // お知らせを既読にできた（またはサーバーの未読がもう 0 だった）: 閉じたときの数え直しが落ちても 0 にする
        .onChange(of: router.readMarks) { _, _ in
            guard router.readOwner != nil, router.readOwner == auth.userId else { return }
            unreadGeneration += 1
            unread = 0
            unreadOwner = auth.userId
            // 既読のあとに届いた分は数え直す（0 のままにしない）。
            // 落ちても 0 は残る
            Task { await refreshUnread() }
        }
        // **開いている間に届いた通知もベルに出す**（`AppDelegate.willPresent`）
        // `.task(id:)` にするのは、続けて届いたときに前の取得を取り消すため
        // （遅れて返った古い数で上書きしない）
        .task(id: router.arrivals) {
            guard router.arrivals > 0 else { return }
            await refreshUnread(keepOnFailure: true)
        }
    }

    /// 下の札（`tabsUnread`）と、その上の修飾子の後半（投稿の入口・ミニプレイヤー・知らせ・札へ移る合図）
    private var tabsBase: some View {
        tabsUnread
            .viewTypeBoundary()   // 型の境目（1.1.99 の起動で落ちた件・`viewTypeBoundary`）
        // **中央の「投稿」はタブではなく入口。** 選ばれたら2択を出して、
        // タブは元へ戻す（空の画面を見せない）
        .onChange(of: selection) { previous, tab in
            PerfRecorder.shared.recordSelection(site: "onChange", from: previous, to: tab)
            if tab == .post {
                select(previous == .post ? .home : previous, at: "post.revert")
                openCreateFlow(.post)
            }
        }
        // **どの画面からでも投稿できるようにする。** Web も同じ理由で
        // 全ページに「＋」を置いている（`app/components/PostFab.tsx`——
        // owner の「どこに投稿する機能があるか分かりづらい」から）。
        // アプリは入口がマイページの中だけで、同じ分かりにくさがあった。
        // **投稿・ストーリーの画面はシートで全面に出る**ので、
        // Web のような「出さないページ」の判定は要らない
        // 鳴っている間だけ、どの画面にも出る（Web の `MiniPlayer`）。
        // 置き場所は再生器が自分で決める（指で動かせる・タブバーの上は `MiniPlayerPlacement.bottomReserved`）
        // UI テストだけ: 再生器の後ろに白・模様・黒の見本の地を敷く（透け方の確かめ・`MiniPlayerBackdrop`）
        .overlay { MiniPlayerBackdrop() }
        .overlay(alignment: .bottom) {
            MiniPlayerBar()
        }
        // 短い知らせ（Web の `Toast`）。ミニプレイヤーより上に出す
        .overlay(alignment: .bottom) {
            // 画面の下に押せる物を並べた画面（地図の札）が出ている間は、その上に出す（`ToastPlacement`）。
            // 知らせを見張るのはこの部品だけ（RootView は知らせのたびに描き直さない・2026-12-13）
            ToastOverlayHost()
        }
        // AI で作った旅行プランの知らせ（札 #621・アプリの上の帯。通知の許可は求めない）。押すとその日程が開く
        .overlay(alignment: .top) {
            // 上の札（戻るのガラスの丸・題）をふさがないよう、その下に出す
            TripAIBannerView().padding(.top, TripAIBannerLayout.belowNavigationBar)
                .animation(.easeOut(duration: 0.24), value: tripAIJobs.banner)
        }
        // 留守の間に届いたもの（頁32 下の案5）。ホームの見出しと「一覧 | フィード」の下に出す。ほかのタブへ移ったら消す
        .overlay(alignment: .top) {
            if let digest = awayDigest, selection == .home {
                AwayDigestBanner(digest: digest,
                                 open: { closeAwayDigest(); openNotificationsFromBell() },
                                 close: { closeAwayDigest() })
                    .padding(.top, AwayDigestGate.topPadding)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: selection) { _, tab in if tab != .home { awayDigest = nil } }
        .sheet(isPresented: Binding(get: { tripAIJobs.openPlanId != nil },
                                    set: { if !$0 { tripAIJobs.openPlanId = nil } })) {
            if let planId = tripAIJobs.openPlanId {
                NavigationStack { TripAIOpenView(planId: planId) }
                    .sheetToasts(tabMoves: false)
            }
        }
        // メニューの「マイページ」が押されたら、マイページの札へ移る
        .onChange(of: tabRouter.myPageRequests) { _, _ in
            if tabRouter.savedNeedsMyPageRoot(myPageSelected: selection == .mypage) { resetStack(.mypage) }
            select(.mypage, at: "myPageRequests")
        }
        // 冷えた起動で見頃のお知らせを押した回（画面が出る前の合図は届かない）。札を指されていればマイページへ
        .onAppear {
            if tabRouter.pendingMyPage != nil { select(.mypage, at: "myPageRequests") }
        }
        // 見出しの「探す」→ 探すの札へ（探すの札の上で押したら、探す口に字を打てるようにする・`SearchView`）
        .onChange(of: tabRouter.searchRequests) { _, _ in
            select(.search, at: "searchRequests")
        }
        // メニューの「撮影地マップ」→ マップの札へ
        .onChange(of: tabRouter.mapRequests) { _, _ in
            // 地図の札の中で詳細を積んだ所から語を持って来た回は、積み重ねを根まで戻す
            // （根の `onAppear` が預けた語を受け取る・`TabRouter.resetsMapStack`）
            if TabRouter.resetsMapStack(hasQuery: tabRouter.hasPendingMapFilter,
                                        mapSelected: selection == .map,
                                        rootOnScreen: tabRouter.mapRootOnScreen) {
                mapStackId += 1
            }
            select(.map, at: "mapRequests")
        }
        .onChange(of: tabRouter.menuRequests) { _, _ in
            showMenu = true
        }
        // 「参加する」が押されたら、投稿画面をそのタグで開く
        .onChange(of: missions.requests) { _, _ in
            pendingThemeTag = missions.tag
            // 旅の写真の控えは渡さない（`TripImportHandoff`）
            pendingTripPhotos = TripImportHandoff.photosForUpload(opener: .theme, pending: pendingTripPhotos)
            showPhotoUpload = true
        }
    }
}

extension RootView {
    /// **起動の画面の、修飾子の段ごとの具体的な型**（1.1.99 の起動で落ちた件・`RootViewTypeStackTests`）。
    /// 段の関数は呼ばない（環境の物を読まない）。型だけから取る。名前から型を組み立て直すときの
    /// スタックの量と、型の名前の入れ子の深さを、テストが段ごとに測る
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [
            ("body", RootView.Body.self),
            ("tabsWithFoundingGift", D.type { (v: RootView) in v.tabsWithFoundingGift }),
            ("tabsWithProfileExtras", D.type { (v: RootView) in v.tabsWithProfileExtras }),
            ("tabsWithTrunkWelcome", D.type { (v: RootView) in v.tabsWithTrunkWelcome }),
            ("tabsWithTrunkArrival", D.type { (v: RootView) in v.tabsWithTrunkArrival }),
            ("tabsWithPushPrimer", D.type { (v: RootView) in v.tabsWithPushPrimer }),
            ("tabsWithReviewPrompt", D.type { (v: RootView) in v.tabsWithReviewPrompt }),
            ("tabsWithAsk", D.type { (v: RootView) in v.tabsWithAsk }),
            ("tabsWithSigninMethods", D.type { (v: RootView) in v.tabsWithSigninMethods }),
            ("tabsWithMessages", D.type { (v: RootView) in v.tabsWithMessages }),
            ("tabsWithWhatsNew", D.type { (v: RootView) in v.tabsWithWhatsNew }),
            ("tabs", D.type { (v: RootView) in v.tabs }),
            ("tabsWithPostSheets", D.type { (v: RootView) in v.tabsWithPostSheets }),
            ("tabsWithPostChoice", D.type { (v: RootView) in v.tabsWithPostChoice }),
            ("tabsBase", D.type { (v: RootView) in v.tabsBase }),
            ("tabsUnread", D.type { (v: RootView) in v.tabsUnread }),
            ("tabBar", D.type { (v: RootView) in v.tabBar }),
        ]
    }
}
