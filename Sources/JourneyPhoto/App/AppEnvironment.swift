import Foundation
// `ObservableObject` と `@Published` は Combine のもの。SwiftUI を読む
// ファイルは再輸出で使えるが、ここは読んでいないので明示する
import Combine

/// サービス一式の置き場。画面は `@EnvironmentObject` でここから取る。
///
/// シングルトンを各所に散らかさない（テストで差し替えられなくなる）。
@MainActor
final class AppEnvironment: ObservableObject {

    let api: APIClient
    let gallery: PublicGalleryService
    let photos: PhotoService
    let profiles: ProfileService
    let uploads: UploadService
    let social: SocialService
    /// 写真の保存（ブックマーク）。**いいねとは別の入れ物**
    let saves: SaveService
    /// 「行きたい場所」（`/user/spots`・本人だけ）。**写真の保存とは別の入れ物**
    let savedSpots: SavedSpotService
    /// 旅の一冊の「その日のことば」（`/user/day-words`・本人だけ・デザインの頁24 案4）
    let dayWords: DayWordsService
    /// Web のトップの大きな写真の設定（管理者だけ・2026-12-16）
    let siteHero: SiteHeroService
    /// 管理画面の写真の口（管理者だけ・管理 API・2026-12-18）
    let adminPhotos: AdminPhotoService
    /// 管理画面の「意見箱」と「通報」の口（管理者だけ・読むだけ・ユーザー API の `GET /user/admin/feedback` と `/reports`・2026-12-18）
    let adminInbox: AdminInboxService
    /// 管理画面の「AI の使用量」の口（管理者だけ・読むだけ・ユーザー API の `GET /user/admin/ai-usage`・2026-12-18）
    let adminAiUsage: AdminAiUsageService
    /// 管理画面の「AI の回数と金額」の口（管理者だけ・ユーザー API の `GET/PUT /user/admin/ai-config`・2026-12-21）
    let adminAiConfig: AdminAiConfigService
    let notifications: NotificationService
    let moderation: ModerationService
    let account: AccountService
    /// 「Apple でサインイン」（`/auth/apple`・札 #601）
    let appleSignIn: AppleSignInService
    /// 「Google でログイン」（`/auth/google`・札 #715）
    let googleSignIn: GoogleSignInService
    /// 「サインインの方法」（`/user/signin-methods`・札 #601・2026-11-23 owner）
    let signinMethods: SigninMethodsService
    let albums: AlbumService
    let stories: StoryService
    /// ストーリーハイライト（アーカイブを束ねた輪）
    let highlights: HighlightService
    let search: UserSearchService
    let discovery: DiscoveryService
    /// 撮影スポットの索引（静的サイトの `app/data/spots.json`）。
    /// 写真の一覧と同じく API ではない
    let spots: OfficialSpotService
    /// 今日の一問（静的サイトの `app/data/quiz/<日付>.json`）。Web の `/q` と同じファイル
    let quiz: DailyQuizService
    /// 旅行プラン（`/user/trips`・本人だけ）
    let trips: TripPlanService
    /// AI で旅行プランを作る（`POST /user/trip-ai`・札 #621）
    let tripAI: TripAIService
    /// AI に頼む（探すの欄・`POST /user/trip-ai` の `reserve` と `ask`・札 #652）
    let ask: AskService
    /// 公開写真のページ（`GET /feed`・認証なし）。ホームの「新着」が読む（2026-10-03）
    let publicFeed: PublicFeedService
    /// 日常の写真（`/feed/daily`、`/user/daily/{id}`・2026-12-31）
    let daily: DailyService
    /// Pro の購入をサーバーへ渡す口（`POST /user/purchases`・第2段階）
    let purchases: PurchaseService
    /// 旅のトランク（`/user/trunk`・本人だけ・2026-10-17）
    let trunk: TrunkService
    /// メッセージ（`/dm`・1対1・文字だけ・2026-11-10 札 #505）
    let dm: DMService
    /// 写真の「一緒に行った人」（2026-12-21・最高の案 21h）
    let companions: CompanionService
    /// グループの DM（`/groups`・2026-11-20 札 #582）。本番に口が出るまでは一覧が読めず、入口は出ない
    let groups: GroupService
    /// 旅行プランを仲間と使う口（`/trip-share`・2026-11-12 札 #553）
    let tripShare: TripShareService
    /// みんなの「行きたい」（2026-11-11・撮影スポットを払うの②）
    let spotWants: SpotWantsService
    /// 意見箱（`/user/feedback`・`/feedback`・2026-11-11 札 #546）
    let feedback: FeedbackService

    /// - Parameter gallery: 公開一覧の出どころ。**テストで差し替えるため**に
    ///   開けてある（既定のままだと本物のサイトを叩きにいくので、
    ///   画面の頭を動かすテストが書けなかった）。
    /// - Parameter spots: 撮影スポットの索引の出どころ。同じ理由で開けてある
    /// - Parameter trips: 旅行プランの口。同じ理由で開けてある（一覧の状態の試験）
    /// - Parameter api: API の口。同じ理由で開けてある（人のページの読み込みの試験）
    /// UI テストの見本の通信（`-JPPreviewLocalBackend`・Debug のみ・2026-10-22）のときだけ、鍵と URLSession を
    /// 端末の中の答え手（`PreviewBackend`）に向ける。ふだんは `PreviewBackend` が nil を返し、今までどおり
    init(tokenProvider: TokenProviding = PreviewBackend.tokenProvider ?? CognitoTokenProvider(),
         gallery: PublicGalleryService = PublicGalleryService(liveURL: AppConfig.livePhotosURL),
         spots: OfficialSpotService = OfficialSpotService(),
         quiz: DailyQuizService = DailyQuizService(),
         trips: TripPlanService? = nil,
         api: APIClient? = nil) {
        // 起動直後の停止の切り分け（UI テストのときだけ・`PerfRecorder.event`・2026-11-07 札 #435 / #429）
        defer { PerfRecorder.shared.event("AppEnvironment.init") }   // 作り終えた時刻（始めは1つ前の出来事から読む）
        let api = api ?? APIClient.app(tokenProvider: tokenProvider)
        self.api = api
        self.gallery = gallery
        self.spots = spots
        self.quiz = quiz
        self.photos = PhotoService(api: api)
        self.profiles = ProfileService(api: api)
        // 見本の通信では本体も端末の中の答え手へ（`UploadService.app`・ふだんは背景の転送）
        self.uploads = UploadService.app(api: api)
        self.social = SocialService(api: api, followChanged: { await gallery.expireRestricted() })
        self.saves = SaveService(api: api)
        self.savedSpots = SavedSpotService(api: api)
        self.dayWords = DayWordsService(api: api)
        self.siteHero = SiteHeroService(api: api)
        // 管理 API は別の根（`JPApiBaseURL`）。キーの無いテストの回は、渡された口をそのまま使う
        self.adminPhotos = AdminPhotoService(api: AppConfig.adminAPIBaseURL.map { APIClient.app(baseURL: $0, tokenProvider: tokenProvider) } ?? api)
        self.adminInbox = AdminInboxService(api: api)
        self.adminAiUsage = AdminAiUsageService(api: api)
        self.adminAiConfig = AdminAiConfigService(api: api)
        self.spotWants = SpotWantsService(api: api)
        self.notifications = NotificationService(api: api)
        self.moderation = ModerationService(api: api)
        self.account = AccountService(api: api)
        self.appleSignIn = AppleSignInService(api: api)
        self.googleSignIn = GoogleSignInService(api: api)
        self.signinMethods = SigninMethodsService(api: api)
        self.albums = AlbumService(api: api)
        self.stories = StoryService(api: api)
        self.highlights = HighlightService(api: api)
        self.search = UserSearchService(api: api)
        self.discovery = DiscoveryService(api: api)
        self.trips = trips ?? TripPlanService(api: api)
        self.tripAI = TripAIService(api: api)
        self.ask = AskService(api: api)
        self.publicFeed = PublicFeedService(api: api)
        self.daily = DailyService(api: api)
        self.purchases = PurchaseService(api: api)
        self.trunk = TrunkService(api: api)
        self.dm = DMService(api: api)
        self.companions = CompanionService(api: api)
        self.groups = GroupService(api: api)
        self.tripShare = TripShareService(api: api)
        self.feedback = FeedbackService(api: api)
    }
}
