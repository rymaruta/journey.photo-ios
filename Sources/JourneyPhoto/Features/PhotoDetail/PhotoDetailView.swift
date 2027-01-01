import SwiftUI
import CoreLocation
#if os(iOS)
import UIKit
#endif

struct PhotoDetailView: View {

    let photo: Photo
    /// 公開の一覧から開いたか。**個別ページが在るかの判断に使う**
    /// ——投稿直後の写真はまだページが無い（`PhotoLink`）
    var fromPublicFeed: Bool = true
    /// 同じ一覧に並んでいた写真。大きく見るときに左右へ送るのに使う
    var context: [Photo] = []
    /// 開いたら送るコメント（コメントへの返信の知らせから・札 #541）。最初の1枚でだけ、読み終えたら1回だけ
    var focusCommentId: String?
    /// 投稿の前のプレビュー（札 #409・`PostPreviewSheet`）。**この画面と同じ部品で、投稿したあとの見え方だけを描く**
    /// （写真・題・枚数・公開範囲とカテゴリの札・説明・作者・いいね等の列・撮影情報・タグ・曲）。まだサーバーに無い写真なので、
    /// コメント・近くの写真・撮影スポットの読み込みと、入力欄・「…」・下へ引いて戻る指は付けない。読むのは作者の名前だけ
    var postPreview: Bool = false
    /// 会話から開いた写真の、会話の相手（2026-12-11・札 #875 の 2）。作者がこの人なら「メッセージ」は来た会話へ戻す
    /// （同じ会話を2枚積まない・人の頁の `fromConversation` と同じ考え）
    var fromConversationPeer: String? = nil

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var favorites: FavoritesStore
    /// サーバーが答えたいいねの数。**ここで読んだ・押した数をホームにも出す**
    @EnvironmentObject private var likeCounts: LikeCountStore
    @EnvironmentObject private var savedPhotos: SavedPhotosStore
    @EnvironmentObject private var hidden: ModerationStore
    /// 大きく見る画面の中の知らせ（いいねが届かなかった）。**全画面の上では、
    /// この画面の赤字（`actionError`・`model.errorMessage`）が見えない**
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss
    /// 積まれた画面か（下へ引いて戻るのは、戻る先があるときだけ・札 #592）
    @Environment(\.isPresented) private var isPresented
    /// 「視差効果を減らす」: 下へ引いている間に写真を縮めない・戻すばねを弾ませない（札 #592）
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 写真の格子から開いたときの、広がる動きの元（`PhotoZoomLink`・`PhotoZoom`）。格子の外から開いた詳細では nil
    @Environment(\.photoZoomSpace) private var zoomSpace
    /// 大きな字（AX）では撮影地と観光スポットを1行にまとめない（`PhotoTrip.joinsPlaceAndSpot`・2026-11-23 判断）
    @Environment(\.dynamicTypeSize) private var placeTypeSize
    /// 写真を下へ引いている量（札 #592・`PhotoDetailPull`）の入れ物。**画面が出たときに1回だけ作る**
    /// （`@State` の初期値だと、格子のマスが行き先を作るたびに箱が割り当てられる・`PhotoDetailPullHolder`）。
    /// 入れ物は何も知らせないので、引いている間もこの画面の `body` は描き直さない（見張るのは `DetailPullFollow` だけ）
    @StateObject private var pullHolder = PhotoDetailPullHolder()
    /// 知らせから来たコメントを入力欄より上に留める箱（`ArrivalCommentPin`）と、留めるコメントの id
    @StateObject private var arrivalPin = ArrivalCommentPin()
    @State private var arrivalPinId: String?
    private var pull: PhotoDetailPullDrag { pullHolder.drag }
    @StateObject private var model: PhotoDetailViewModel
    /// 保存（しおり）を送っている最中の写真。**写真ごとに持つ**（2026-10-09）——1つの印だと、
    /// 束の隣へ送った後の保存が、前の1枚の送信中は黙って無視されていた（いいねと同じ直し方・
    /// `PhotoDetailViewModel` の送信中の印）
    @State private var savingBookmarks: Set<String> = []
    @State private var showReport = false
    /// コメントの欄に焦点があるか（「返信」を押したら欄へ・札 #541 の ②）
    @FocusState private var commentFieldFocused: Bool
    /// 通報シートを開いたときに、持ち主をもうブロックしていたか（閉じたときの後始末を分ける）
    @State private var ownerBlockedWhenReporting = false
    /// コメント通報シートを開いた時点で、その作者が既にブロック済みか（閉じたあとの後始末用）
    @State private var commentAuthorBlockedWhenReporting = false
    /// コメント通報の作者（`onDismiss` 時点では `commentReporting` が nil になっている）
    @State private var commentReportAuthorId: String?
    @State private var showDeleteConfirm = false
    /// 「この人をブロック」の確認（`blockConfirmation(presenting:)`）。**押した時点の相手を控える**
    /// ——確認を出している間に写真を送って持ち主が替わっても、押した人をブロックする
    @State private var ownerPendingBlock: String?
    @State private var showEdit = false
    /// 過去の投稿を SNS に載せる（owner 2026-10-02「すでに投稿済みのでも共有できると嬉しい」）
    @State private var signatureBundle: SignatureBundle?
    private struct SignatureBundle: Identifiable {
        let id = UUID()
        let photoData: Data
        let credit: SignatureShareCardRenderer.Credit
        let text: String
        let avatarURL: URL?
        /// ストーリーの側（旅をストーリーに・第9章・1.1.83）。押した時点の写真で作る
        let story: TravelStory.Source
    }
    @State private var preparingThreads = false
    /// **アプリ内の「送る」シート**（札 #541）。「共有」の行き先（iPhone の共有シートは中の「ほかのアプリ」）
    @State private var showSendSheet = false
    /// 写真を紹介するストーリーの札（描き終えたら作る画面を開く・札 #541 の ①）
    @State private var storySeed: StoryShareSeed?
    /// 札を描いている最中（二度押しで2回開かない）
    @State private var preparingStory = false
    /// 送るシートの「送る相手」の顔（フォロー中・札 #541 の ③）。開くたびに読まない（この画面で1回だけ）
    @State private var sendFaces: [FollowUser] = []
    @State private var sendFacesLoaded = false
    @State private var sendFacesLoading = false
    /// 知らせから来たコメントへ送り終えたか・いま印を付けているコメント（2秒だけ地を明るく）
    @State private var commentFocusDone = false
    /// 写真を DM で送っている相手（二度押しで2通送らない）
    @State private var sendingPhotoTo: String?
    /// 送れなかった1通の鍵（押し直しで二重に届けない・`SendKeys`）
    @State private var sendKeys = SendKeys()
    @State private var showViewer = false
    /// つまんで地図へ（離した所が `PinchToMap.openScale` 以下）。行き先は「地図で見る ›」と同じ地図
    @State private var pinchOpensMap = false
    /// コメントの本文で押した「@名前」の人（札 #901・`commentText` のリンクを `openURL` で受ける）
    @State private var mentionedPerson: PageBox<AppPage>?
    @State private var actionError: String?
    /// 編集して保存したあとの姿。**`photo` は `let` で書き換えられない**
    /// ——編集シートを閉じても題も説明も古いままだった（保存はできていた
    /// ので、戻って入り直すまで「保存されていない」ように見えた）
    /// 写真ごとに持つ（束の別の1枚に、前の1枚の編集後の姿を出さない）
    @State private var edits: [String: Photo] = [:]
    /// 旅と日常を入れ替えている最中
    @State private var moving = false
    /// 編集の画面で保存できた写真（まとめて直した投稿では何枚も）。閉じたら引き直す（`reloadPhoto`）
    @State private var editedIds: Set<String> = []
    /// 自分の、まとめて出した投稿の写真（下書きも入る・この写真を含む・投稿の順）。**自分の一覧から**引く
    /// ——開いた並びには一部しか居ないことがある。読めるまで nil（`loadPost`・2026-12-21）
    @State private var ownPost: [Photo]?
    /// 開いた並びに居なかった、同じ投稿のほかの写真（2026-12-21・`PhotoGroups.missingMates`）。
    /// お知らせ・保存・検索・リンクから1枚だけ開いても、投稿の全部を左右に送れる
    @State private var foundMates: [Photo] = []
    /// 大きく見る画面を開いている間に読み終えた分。**閉じてから足す**——大きく見る画面は今の位置を番号で
    /// 持つので、開いたまま前に足すと、見ている写真が替わる
    @State private var waitingMates: [Photo] = []
    /// 1枚の写真を、左右に送れる束へ替えるあいだ上に残しておくか（読み直しの一瞬の黒を見せない）
    @State private var coversHero = false
    /// `coversHero` を下ろすまで（束の中の同じ写真が控えから描き終わるくらい）
    nonisolated private static let heroCoverSeconds: TimeInterval = 0.6
    /// 途中で止まった「N 枚とも削除」。残りだけを続けられる
    @State private var stoppedDeletion: StoppedDeletion?
    @State private var showStoppedDeletion = false
    private struct StoppedDeletion {
        let ids: [String]
        let total: Int
        let reason: String
    }
    /// **いま上に出ている1枚。** 束を左右に送ると替わる。
    ///
    /// 🔴 以前は開いた1枚（`photo`）のままで、2枚目へ送っても題・いいね・
    /// 削除・通報は1枚目が対象だった（「2/3枚」と出ているのに）
    @State private var current: Photo
    /// 「この近くで撮られた写真」（板 02）。座標の無い写真では空のまま。
    /// 中身と「どの1枚・どの撮影地のものか」・裏にいる間に読み直しを持ち越した印をまとめて持つ
    /// （`NearbyShelf`。答えを入れるのは画面に出ている間だけ）
    @State private var nearbyShelf = NearbyShelf(blank: [])
    /// 裏にいる間に持ち越した読み直しを、出直したときに走らせる（近くの写真の `.task` の鍵に入れる）
    @State private var nearbyReloads = 0
    /// 「〇〇さんの写真」（案1・`AuthorMorePhotos`）。近くの写真と同じく、答えを入れるのは画面に出ている間だけ
    @State private var authorShelf = OnScreenShelf<AuthorMorePhotos.Shelf>(blank: .empty)
    @State private var authorReloads = 0
    private var nearby: [Photo] { nearbyShelf.photos }
    /// 「この場所のスポット」の行き先。**台帳にも写真にも辿り着けたときだけ入る**。
    /// 近くの写真と同じく、答えを入れるのは画面に出ている間だけ（`SpotLeadShelf`）
    @State private var spotShelf = SpotLeadShelf(blank: nil)
    @State private var spotReloads = 0
    private var spotLead: PhotoDetailSpotLead? { spotShelf.value }
    /// 写真に紐づいた台帳の撮影スポット（`Photo.spotId`・2026-10-14）と、その頁に渡す索引。
    /// `spotId` の無い写真・索引が読めない・見つからないときは nil（スポットの行も「いつ」も出さない）
    /// **どの `spotId` で読んだかを持つ**（`PhotoTrip.Loaded`）。写真を送った直後は前の写真の分が
    /// 残っているので、今の写真の `spotId` と同じときだけ使う（`PhotoTrip.stage`）
    @State private var tripLoaded: PhotoTrip.Loaded?
    /// 「いつ行くといいか」の月ごとの数と、数えたときの鍵（`visitMonthsKey`）。鍵が今と違えば使わない
    @State private var visitMonths: (key: String, summary: VisitMonths.Summary?)?
    /// 「いつ」の1行と、求めたときのスポット（描くたびに日の出と日の入りを計算しない）
    @State private var whenLine: (spotId: String, line: String?)?
    /// 🔴 **自動の結びの表を読み終えるまでは「読み込み中」**（2026-10-31 #425）。読む前に撮影地の
    /// 「行き先」を出すと、読み終えて撮影スポットに替わったとき、先に押した「行きたい」が別の鍵に入る。
    /// 本人が選んだ `spotId` を持つ写真は表に左右されないので待たない
    private var tripStage: PhotoTrip.Stage {
        photoLinks == nil && SpotAutoLink.explicitSpotId(shown) == nil
            ? .loading : PhotoTrip.stage(photoSpotId: linkedSpotId, loaded: tripLoaded)
    }
    /// 写真の撮影スポット: **本人が選んだ `spotId` → 無ければ自動の結びの表**（外した写真は結ばない・
    /// `SpotPhotoLinks`）。本人が「外す」「元に戻す」を送っている間は、送った向きで先に見せる
    private var linkedSpotId: String? {
        SpotAutoNotice.chipSpotId(photo: shown, links: photoLinks, pendingOff: spotAutoPending[shown.id],
                                  candidate: photoLinks?.candidate(for: shown, rule: spotAutoRules[shown.id] ?? nil))
    }
    /// 「この近くの撮影スポット」の鍵。結ばれた写真・表を読み終える前は出さない
    private var nearbySpotKey: String? {
        photoLinks == nil ? nil : PhotoTrip.nearbySpotKey(photo: shown, linkedSpotId: linkedSpotId)
    }
    /// 「この近くの撮影スポット」（`spotId` の無い写真・2026-10-16）。`spotId` の欄には
    /// `PhotoTrip.nearbySpotKey`（写真と座標）を入れて、今の写真の鍵と同じときだけ使う
    @State private var nearbySpotLoaded: PhotoTrip.Loaded?
    private var nearbySpotStage: PhotoTrip.Stage {
        PhotoTrip.stage(photoSpotId: nearbySpotKey, loaded: nearbySpotLoaded)
    }
    /// 自動の結びの表（`spot-photo-links.json`・2026-10-31 #425）。**読み終えるまで nil**
    @State private var photoLinks: SpotPhotoLinks?
    /// 外した写真で、表に先が無いときに決まりで求め直した先（写真 id → 撮影スポット id。求めた結果の nil も覚える）
    @State private var spotAutoRules: [String: String?] = [:]
    /// 「外す」の札に出す撮影スポットの名前（撮影スポット id → 名前）
    @State private var spotAutoNames: [String: String] = [:]
    /// 送っている向き（写真 id → 外す true／戻す false）。失敗したら消して元の表示に戻す
    @State private var spotAutoPending: [String: Bool] = [:]
    /// 送れなかった知らせ（写真 id → 文）。札の中のボタンのすぐ上に出す
    @State private var spotAutoFailures: [String: String] = [:]
    /// 「この写真を見て撮影」の元の写真（`GET /user/inspired/{id}`・2026-10-14）。**どの写真の、どの元の写真で
    /// 読んだかを持つ**（`InspiredBy.Loaded`）——写真を送った直後に前の写真の行を出さない（`tripLoaded` と同じ考え）
    @State private var inspiredLoaded: InspiredBy.Loaded?
    /// この写真を作った元のストーリー（2026-11-11 判断・`StoryPhotoLink`）。本人の写真だけ探す。
    /// `known` は元があると分かっている（`keptFrom`・`fromStory`・見つかった）。`story` はまだ在れば
    @State private var sourceStory: (photoId: String, known: Bool, story: Story?)?
    @State private var openedSourceStory: Story?
    /// 元の写真を開くときに引き当てる公開一覧（読んだときのもの・`InspiredBy.photoToOpen`）
    @State private var inspiredFeed: [Photo]?
    /// 元の写真の ID。画面写真の試験だけ、どの写真にも見本の元の写真が付いているものとする
    /// （`PreviewSession.showsInspiredSample`・Debug のみ。口を呼ばない・`loadInspired`）
    private var inspiredId: String? {
        PreviewSession.showsInspiredSample ? InspiredBy.previewSourceId : shown.inspiredBy
    }
    private var inspiredStage: InspiredBy.Stage {
        InspiredBy.stage(photoId: shown.id, inspiredBy: inspiredId, userId: auth.userId,
                         loaded: inspiredLoaded)
    }
    private var tripSpot: OfficialSpot? { tripStage.loaded?.spot }
    /// フォローしているか。**分からない間は nil**——ボタンを出さない
    /// （取れなかった回に「フォロー」と出すと、フォロー中の人に二重に送る）
    @State private var isFollowing: Bool?
    /// フォロー一覧を**取りに行って失敗した**。このときはボタンを「フォロー」の姿で
    /// 出し、押されたら先に取り直してから判断する（`toggleFollow`）。
    /// 失敗を nil のまま放置すると、ボタンが二度と出なかった
    @State private var followLookupFailed = false
    /// フォローできなかったわけ。**押したボタンのある作者の行のすぐ下に出す**（2026-12-27 判断、札 #1099。
    /// 前は写真の下の操作の段に出て、離れていて気づきにくかった）
    @State private var followError: String?
    /// いまの `isFollowing` を**どの鍵（持ち主・自分・ブロック）で取ったか**。
    /// 同じ鍵で取り直す回（大きく見る画面を閉じた後など）は、分かっている値を残す
    /// （`PhotoDetailRules.followStart`）
    @State private var followKnownFor: String?
    /// 大きく見る画面を閉じた時刻。**閉じた直後に走り直す `.task` だけ**読み直しを省く
    /// （`PhotoDetailRules.rereadPlan`）。写真の主・近くの写真・タブから戻った回は今までどおり読む
    @State private var viewerClosedAt: Date?
    /// 成功の知らせ（ブロックしました など）。**失敗の赤字（`actionError`）と分ける**
    @State private var actionNotice: String?
    /// ⋯ の「プロフィールの先頭にピン留め」で変えたあとの一覧（サーバーが返したもの・`ProfilePinMenu`）。
    /// 変えるまでは nil（写真の主のプロフィール `model.owner` の一覧を見る）
    @State private var pinnedAfterChange: [String]?
    /// ピン留めを送っている間（二度押しで重ねて送らない）
    @State private var pinning = false
    /// 削除を確かめているコメント（押してすぐ消さない）
    @State private var commentPendingDelete: PhotoComment?
    /// 人のコメントの「…」から通報する1件・ブロックを確かめている1件（2026-10-11）
    @State private var commentReporting: PhotoComment?
    @State private var commentPendingBlock: PhotoComment?
    /// 未ログインで押したいいね・保存の「ログインする」の確認と、ログイン画面（`SignInPrompt`）
    @State private var signInAsk: SignInRequest?
    @State private var signInOpen: SignInRequest?
    /// ログインできたら済ませる続き（いいね・保存・フォロー・2026-11-16 判断 A4・`SignInFollowUp`）
    @State private var afterSignIn: SignInFollowUp?
    /// いいね・保存の状態を**誰の分として**読み終えたか（続きを読み終える前に送らない・`SignInFollowUp.step`）
    @State private var reactionsReadyFor: String?
    /// 写真を2回たたいたときの白いハート（2026-11-16 判断 A1）。出した回の番号（消すのは自分が出した分だけ）
    @State private var heartBurst = 0
    /// 下のハートでいいねを付けた回数（震え・弾み・粒の合図・`LikePop`）
    @State private var likePops = 0
    @State private var isFollowWorking = false
    /// 大きく見る画面から、**この画面の1枚**のいいねを送っている間の向き（`ViewerLike`）。
    /// 隣の写真と同じく先に灯す——この画面の1枚は答えが来るまで値が替わらない
    @State private var viewerPendingLikes: [String: Bool] = [:]
    @State private var showUnfollowConfirm = false
    /// 自分の写真の「いいねしてくれた人」のシート（案5・`PhotoLikersSheet`）
    @State private var showLikers = false
    /// この画面が出ているか・裏にいる間にブロック／通報があったか（`hidden.revision`）
    @State private var isOnScreen = false
    @State private var needsRefilter = false
    /// 戻るスワイプ途中の `onAppear` で絞らない印（`FrontConfirm`）
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?
    /// コメントから落とす「見せない」の写し。**画面に出ている間だけ取り直す**
    /// ——コメントした人のページでブロックすると、描くたびに絞っていた元の行
    /// （`NavigationLink`）が消え、そのページが閉じていた
    @State private var dropped = ModerationSnapshot()

    /// 画面に描く1枚。編集していれば新しい方。
    ///
    /// 🔴 **別の画面（前に開いた詳細）で編集した分も引く**（`PhotoEditLedger`）。
    /// `edits` はこの画面の `@State` で、ホーム・探す・地図から開き直すと
    /// 古い一覧の行（編集前）が出ていた
    private var shown: Photo {
        edits[current.id] ?? environment.gallery.edits.edited(over: current) ?? current
    }
    /// 束の写真の編集後の姿。**この画面で直した分と、別の画面で直した分**（`PhotoEditLedger`）。
    /// この画面で直した分が新しい
    private var knownEdits: [String: Photo] {
        environment.gallery.edits.pending(in: siblings).merging(edits) { _, here in here }
    }
    /// コメント・いいねを受け付けるか（非公開の写真は受け付けない・`PhotoDetailRules.acceptsReactions`）
    private var acceptsReactions: Bool { PhotoDetailRules.acceptsReactions(published: shown.published) }

    init(photo: Photo, fromPublicFeed: Bool = true, context: [Photo] = [], focusCommentId: String? = nil,
         postPreview: Bool = false, fromConversationPeer: String? = nil) {
        self.photo = photo
        self.fromPublicFeed = fromPublicFeed
        self.context = context
        self.focusCommentId = focusCommentId
        self.postPreview = postPreview
        self.fromConversationPeer = fromConversationPeer
        _current = State(initialValue: photo)
        // `AppEnvironment` は init で受け取れない（EnvironmentObject は body 以降）
        _model = StateObject(wrappedValue: PhotoDetailViewModel(
            photoId: photo.id,
            social: SocialService(api: .app()),
            initialLikes: photo.likes
        ))
    }

    /// 大きく見るときに送れる並び。**渡されていなければこの1枚だけ**
    /// ——「送れるはずなのに送れない」より、送りが出ない方がまし。
    var siblings: [Photo] { PhotoGroups.adding(foundMates, of: photo, to: opened) }
    /// 開いたときの並び
    private var opened: [Photo] { context.isEmpty ? [photo] : context }
    /// まとめて出した投稿なのに、開いた並びに兄弟が居ない（一覧から足す）
    private var lacksMates: Bool {
        !postPreview && PhotoGroups.isGrouped(photo) && PhotoGroups.siblings(of: photo, in: opened).count == 1
    }

    /// 自分の、まとめて出した投稿の写真（消した写真を除く）。1枚だけの投稿・人の写真・読めていない間は空
    private var post: [Photo] { (ownPost ?? []).filter { !hidden.deletedPhotoIds.contains($0.id) } }

    private var ownerId: String? { current.userId ?? current.uploadedBy }
    private var isMine: Bool { PhotoOwnership.isMine(photo: current, me: auth.userId) }

    /// コメントの節の目印。吹き出しを押したらここまで送る
    private static let commentsAnchor = "photo.comments"
    /// コメントの顔（v2 の板の 32pt）と本文の行送り（line-height 1.6 を本文 15pt で）
    nonisolated static let commentAvatarSize: CGFloat = 32
    /// 返信の顔（案の模型 2-B: 24）
    nonisolated static let replyAvatarSize: CGFloat = 24
    nonisolated static let commentLineSpacing: CGFloat = 8
    /// いいね・コメントの間、保存・共有の間（v2 の板の gap 14 を、押せる 44 の余白 6 ずつの外で 4 の倍数に）
    nonisolated static let actionSpacing: CGFloat = 8
    /// 写真の下の段の上の余白。2026-12-11（札 #875）: 段の頭がいいねの段（当たり 44 の中に印）になったので、
    /// 案の模型どおり写真から 8（以前は題が頭で 20）
    nonisolated static let detailsTop: CGFloat = JPSpace.xs
    /// 作者のアイコン（v2 の板 PhotoDetail の 40pt）
    nonisolated static let authorAvatarSize: CGFloat = 40
    /// 説明の行の間に足す量（v2 の板の line-height 1.8 を本文 15pt で）
    nonisolated static let paragraphLineSpacing: CGFloat = 12
    /// 写真の高さ（v2 の板 PhotoDetail の 520pt）
    nonisolated static let heroHeight: CGFloat = 520
    /// コメントの「削除」の当たりを字の上下にはみ出させる幅（44pt − 12pt の字の高さ ≒ 28 の半分）
    private static let commentDeleteTapSlack: CGFloat = 14
    /// コメントした人の名前（`.caption` の太字・約 16pt）の当たりを上へはみ出させる幅。
    /// **下は本文との間（2pt）まで**——下へ広げると本文の1行目にかぶる。
    /// 上はひとつ前のコメントとの間（12 ＋ 2 ＋ 2）と、その本文の下の方にかかるが、
    /// 本文は押せないので奪うものは無い
    private static let commentNameTapSlackTop: CGFloat = 26
    private static let commentNameTapSlackBottom: CGFloat = 2
    /// カテゴリの札（`.caption` ＋ 上下 4 ≒ 24pt）の当たりを札の上下にはみ出させる幅
    /// （44 − 24 の半分）。上下の段との間は 16 あるので、隣の当たりに届かない
    private static let chipTapSlack: CGFloat = 10

    // **段ごとに割ってある。** 一本の長い `ScrollView { … }` にすると、Swift の
    // 型検査が現実的な時間で終わらなくなることがある
    // （"unable to type-check this expression in reasonable time"）。
    var body: some View {
        Group {
            if postPreview {
                previewBody.viewTypeBoundary()
            } else {
                screenBody.viewTypeBoundary()
            }
        }
        // 中から開く画面には元を渡さない（無いマスへ縮ませない・見張りを付けない）。
        // 2026-12-02 Mac の回 2113 で確かめた: 積む次の詳細（近くの写真など `NavigationLink` の行き先）は、これが無くても
        // 元を受け継がない（行き先はナビゲーションの根の環境を受け継ぐ。だから `PhotoZoomLink` は行き先へ手で渡す）。
        // これが効くのは**ここから出すシート・全画面**（作者の輪 → ストーリー → 「写真を見る」のシートの詳細など）。
        // 守る試験は `testDetailPullInStorySheet`（シートの詳細が `zoom=0`）
        .environment(\.photoZoomSpace, nil)
        // 写真の格子のマスから広がって開き、閉じるときは今見ている写真のマスへ縮む（2026-12-02 owner・`PhotoZoom`）。
        // 2026-12-02 判断（確かめ役）: 詳細を開いたまま「視差効果を減らす」を切り替えると、移りを付ける・外すで
        // 中身の型が替わり、詳細の中身が作り直される（送りの位置・打ちかけのコメントが戻る）。設定を切り替えるのは
        // 設定の App へ出たときだけで、めったに無いので受け入れる。開いた時の値で固定すると、閉じる移りが設定とずれる
        .photoZoomTransition(zoomReturnPhotoId, in: zoomSpace, enabled: zoomOn)
    }

    /// 広がる動きを使うか（iOS 18・格子から開いた・動きを減らす設定でない・プレビューでない・`PhotoZoom.isOn`）
    private var zoomOn: Bool {
        PhotoZoom.isOn(canZoom: Self.canZoom, hasSource: zoomSpace != nil,
                       reduceMotion: reduceMotion, postPreview: postPreview)
    }

    /// 拡大の移り（`navigationTransition(.zoom)`）が使える OS か。**OS の版を見るのはここだけ**（`PhotoZoom.isOn`）。
    /// iOS 17 では偽なので、見張り（`DetailPullCatcher.zoomSource`）も付かず、祖先のパンを止めない
    private static var canZoom: Bool {
        if #available(iOS 18.0, *) { return true }
        return false
    }

    /// 閉じるときに縮んで戻るマスの写真（束を送ったら今の1枚のマス・無ければ開いたマス・`PhotoZoom.returnPhotoId`）
    private var zoomReturnPhotoId: String {
        PhotoZoom.returnPhotoId(opened: photo.id, current: current.id, sourceIds: zoomSpace?.sourceIds ?? [])
    }

    /// 投稿の前のプレビューの中身（`postPreview`・札 #409）。並びと部品は下の `screenBody` と同じ
    /// （写真 `imageButton` → 題 `heading` → 札 `chips` → 説明 → 作者 → 操作の列 → 撮影情報・タグ・曲）。
    /// 写真から地図・大きく見る画面へは行かない（押す指はシートの側で止めている・`PostPreviewSheet`）
    private var previewBody: some View {
        let hero = heroLineup
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    imageButton(hero).viewTypeBoundary()
                    VStack(alignment: .leading, spacing: 16) {
                        socialBar(proxy, hero: hero).viewTypeBoundary()
                        Group {
                            heading(hero).viewTypeBoundary()
                            chips
                            paragraphs
                            authorRow
                        }
                        Group {
                            if let exif = shown.exif {
                                ExifRow(exif: exif)
                            }
                            if let tags = shown.tags, !tags.isEmpty {
                                TagRow(tags: tags)
                            }
                            if let song = shown.song {
                                SongRow(song: song)
                            }
                        }
                    }
                    .viewTypeBoundary()
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, Self.detailsTop)
                }
                .padding(.bottom, 32)
            }
            .ignoresSafeArea(edges: .top)
        }
        // 作者の名前と @ユーザー名（自分のプロフィール）。ほかの読み込みはしない
        .task(id: ownerId ?? "") { await model.loadOwner(ownerId, profiles: environment.profiles) }
    }

    // **画面は段に分け、段の頭を型の境目（`viewTypeBoundary`）で切る**（2026-12-25・TestFlight 1.6.8 の実機で落ちた件）。
    // 落ちた記録は、撮影地の行（`placeRow`）の型を名前から組み立てる再帰でメインスレッドのスタックを使い切っていた。
    // 修飾子や部品を足すときは、近い段に入れて `ScreenTypeStackTests` の上限（24）を守る

    /// いちばん外の段: 確かめ・通報・ログインの入口
    private var screenBody: some View {
        screenDestinations
        .viewTypeBoundary()
        .alert(DeleteConfirmationText.photoTitle, isPresented: $showDeleteConfirm) {
            deleteButtons
        } message: {
            Text(deleteConfirmMessage)
        }
        .task(id: "storySource|\(shown.id)|\(isMine)|\(shown.sourceStoryId ?? "")") { await loadSourceStory() }
        .fullScreenCover(item: $openedSourceStory) { story in
            StoryViewerView(stories: [story], startIndex: 0, viewerId: auth.userId,
                            onPhotoDeleted: { photoId in
                                // 「写真も一緒に消す」でこの写真が消えた: ストーリーを閉じ、もう無い写真の詳細も閉じる
                                openedSourceStory = nil
                                if PhotoDetailRules.closesAfterDelete(photoId: photoId, currentId: current.id) { dismiss() }
                            })
        }
        .blockConfirmation(presenting: $ownerPendingBlock) { owner in
            Task { await block(owner) }
        }
        // コメントの削除は確かめてから（押し間違いで他人の書き込みを消さない）
        .deleteConfirmation(presenting: $commentPendingDelete, text: { .comment(by: $0.name) }) { comment in
            Task { clearNotices(); await model.deleteComment(comment) }
        }
        // **コメントの通報**（2026-10-11）。サーバーにコメントの口は無いので、写真の通報に
        // 誰のどのコメントかを書いて送る（`ReportSheet` の `comment`）
        // **「ブロックもする」を選んだ回は写真通報と同じ後始末**（前の失敗の赤字・
        // 写真の主をブロックしたときのフォロー札）。シートは閉じるだけだった
        .sheet(item: $commentReporting, onDismiss: {
            guard let authorId = commentReportAuthorId, !commentAuthorBlockedWhenReporting,
                  hidden.blockedUserIds.contains(authorId) else { return }
            clearNotices()
            if authorId == ownerId {
                isFollowing = nil
                followLookupFailed = false
            }
        }) { comment in
            ReportSheet(photoId: current.id, ownerId: ownerId, comment: .init(comment))
        }
        // コメントを書いた人のブロック。**確認はほかの4か所と同じ部品**（2026-10-11）。
        // `presenting:` で押した時点の1件を受け取る（削除の確認と同じ理由）
        .blockConfirmation(presenting: $commentPendingBlock) { comment in
            Task { await block(comment.uid) }
        }
        // 未ログインで押したいいね・保存から「ログインする」（`SignInPrompt`）
        // 2026-11-16 判断（A4）: ログインできたら、押したいいね・保存・フォローを最後まで済ませる
        .signInPrompt(ask: $signInAsk, open: $signInOpen, onSignedIn: { afterSignIn = $0 })
    }

    /// 写真と説明と入力欄（いちばん内側の段）
    @ViewBuilder
    private var screenContent: some View {
        // UI テストのときだけ: body の評価を数える（`PerfRecorder`・札 #435 / #429。無効なら何もしない）
        let _ = PerfRecorder.shared.bodyHit(.photoDetail)
        // 2026-10-28 判断: **上の束は描くたびに1回だけ作る**（`HeroLineup`）。写真・点・題の下の1行が
        // それぞれ作り直していて、1回の描き直しで束の絞り込みと並べ替えが5回走っていた
        let hero = heroLineup
        GeometryReader { geo in
            ZStack(alignment: .top) {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            // 上で写真を下に引くと、写真が指に付いて縮み、離すと前の画面へ（札 #592・`PhotoDetailPull`）。
                            // 下へ動く写真が説明の上に重なるよう前に出す
                            DetailPullFollow(drag: pull, part: .photo, reduceMotion: reduceMotion,
                                             content: imageButton(hero).background { pullCatcher }.viewTypeBoundary())
                                .zIndex(1)
                            // **v2（2026-10-14・板 PhotoDetail）: 題は写真の下の黒地に置く**。
                            // 2026-12-23 判断（札 #1055）: 撮影地、観光スポット、ページの点も下へ移し、写真の上には何も重ねない
                            DetailPullFollow(drag: pull, part: .rest, reduceMotion: reduceMotion,
                                             content: details(proxy, hero: hero).viewTypeBoundary().padding(.top, Self.detailsTop))
                        }
                        .padding(.bottom, 32)
                    }
                    // **写真を画面の上端から敷く**（板 02）。戻る・「…」は上のバーに
                    // 残したまま、バーの地を消して写真の上に浮かせる
                    .ignoresSafeArea(edges: .top)
                    // 返信の知らせから来たら、読み終えたコメントの位置へ1回だけ送る（札 #541）
                    .onChange(of: model.comments.map(\.id)) { _, ids in focusComment(ids, proxy: proxy) }
                    .onAppear { focusComment(model.comments.map(\.id), proxy: proxy) }
                }
                // **時計とバーの裏に黒のぼかし**（人のページ・マイページと同じ
                // `TopBarScrim`。流れずに上端に留まる）。バーの地を消しているので、
                // 敷かないと明るい写真の上で白い戻る「‹」・時計が沈み、下へ送ると
                // 本文が戻る・「…」・時計の真下を流れて重なる
                TopBarScrim(topInset: geo.safeAreaInsets.top)
            }
        }
        // **入力欄は画面の下に貼る**（モック6）。コメント欄が本文の
        // 途中にあると、長い説明の写真では入力欄まで辿り着く前に
        // 書く気が失せる。`safeAreaInset` はスクロールの底の余白も
        // 足してくれるので、最後のコメントが入力欄の下に隠れない
        .safeAreaInset(edge: .bottom) {
            DetailPullFollow(drag: pull, part: .rest, reduceMotion: reduceMotion, content: composer.viewTypeBoundary())
                // 帯の上端（「〇〇さんに返信中」の行を含む）。知らせから来たコメントをこれより上に留める（`ArrivalCommentPin`）
                .onGeometryChange(for: Double.self, of: { Double($0.frame(in: .global).minY) }) { [arrivalPin] top in
                    arrivalPin.composerTop = top
                }
        }
    }

    /// バーと、写真ごとの読み込みの段
    private var screenLoads: some View {
        screenContent
        .viewTypeBoundary()
        .navigationBarTitleDisplayMode(.inline)
        // **上のバーの地を消す**（板 02: 戻る・「…」は写真の上のガラスの丸）。
        //
        // 自前の丸ボタンに差し替えて上のバーごと隠す手もあるが、それをすると
        // **左端から払って戻る操作が効かなくなる**（SwiftUI の既知の挙動）。
        // 戻るは標準のボタンのまま——iOS 26 ではそれ自体がガラスの丸で出る
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menu.viewTypeBoundary() } }
        // **送った先の1枚でも読み直す**（鍵に今の1枚を入れる）
        //
        // 🔴 **大きく見る画面を閉じた直後の1回だけ、中身が今の1枚のものなら読み直さない**
        // （`PhotoDetailRules.rereadPlan`）。閉じるたびに走り直し、コメントと近くの写真を
        // 読み直していた。省く回は控えからハートも入れない（確かめた♥を控えの白で上書きしない）。
        // 写真の主・近くの写真・タブから戻った回は今までどおり読む。明示の読み直し
        // （「もう一度」の `reloadComments`）はここを通らない
        //
        // ⚠️ 確かめていない: 閉じたときに iOS 17／26 で本当に下の画面の onDisappear／onAppear
        // （＝`.task` の取り消しと走り直し）が起きるか、閉じた印（`showViewer` が false に
        // なった時刻）が走り直しより先に立つかは、Xcode の無いこの環境では見ていない。
        // 起きなければ・印が後なら、今までどおり読み直すだけで害は無い
        .task(id: PhotoDetailRules.reloadKey(userId: auth.userId, photoId: current.id, published: shown.published)) {
            model.setUser(auth.userId)
            // 写真・人が替わったら、前の読みで続き（いいね・保存）を決めない。読み終えたら下で今の人を入れる
            reactionsReadyFor = nil
            let plan = PhotoDetailRules.rereadPlan(current.id, contentFor: model.commentsPhotoId,
                                                   viewerClosedAt: viewerClosedAt, now: Date())
            if plan.syncFromStores { showStoredLike() }
            guard plan.read else {
                reactionsReadyFor = auth.userId
                await runAfterSignIn()
                return
            }
            // 前の1枚の「ブロックしました」・保存の失敗を持ち越さない
            actionNotice = nil
            actionError = nil
            followError = nil
            await model.load(gate: likeCounts)
            guard !Task.isCancelled else { return }
            // ログインしたあとの続き（いいね・保存）は、今の人のハートを読み終えてから（外す向きに化けさせない）
            reactionsReadyFor = auth.userId
            await runAfterSignIn()
        }
        // 🔴 **ホームで押した答えが、開いた後に届いたら入れ直す。** ♥を押した直後
        // （答えの前）に開くと、`.task` の時点の数とハートのまま固まっていた。
        // 読み込みはその写真を送っている間の読みを書かない（`PhotoDetailViewModel.load`）
        // 数の無い答えでも時刻は変わる（`LikeCountStore.lastAnswer`）
        .onChange(of: likeCounts.lastAnswer(for: current.id)) { _, _ in showStoredLike() }
        .onChange(of: favorites.contains(current.id)) { _, _ in showStoredLike() }
        // 撮影地の名前が裏にいる間に変わっても、行き先を入れるのは出直してから（`SpotLeadShelf`）
        .task(id: "\(shown.location ?? "")#\(spotReloads)") {
            guard PhotoDetailRules.rereadPlan(shown.location ?? "", contentFor: spotShelf.contentFor,
                                              viewerClosedAt: viewerClosedAt, now: Date()).read else { return }
            await loadSpotLead()
        }
        // 台帳の撮影スポット（`spotId` のある写真だけ）。既に読んでいる索引の口で引く（控えがあれば通信しない）
        .task(id: linkedSpotId ?? "") { await loadTripSpot() }
        // 「この写真を見て撮影」の元の写真（付いている写真・ログイン中だけ。口は認証が要る）
        .task(id: InspiredBy.loadKey(photoId: shown.id, inspiredBy: inspiredId, userId: auth.userId)) {
            await loadInspired()
        }
        // 🔴 H-3: **撮影地も鍵に入れる**（`PhotoDetailRules.nearbyKey`）。写真の id だけだと、
        // 撮影地を直して保存しても近くの写真が前の場所のまま残った（画面を出れば直った）。
        // 答えを入れるのは画面に出ている間だけ（`loadNearby`・`NearbyShelf`）。
        // `nearbyReloads` は裏にいる間に持ち越した読み直しを、出直したときに走らせる
        .task(id: "\(PhotoDetailRules.nearbyKey(photoId: shown.id, coords: shown.coords))#\(nearbyReloads)") {
            let key = PhotoDetailRules.nearbyKey(photoId: shown.id, coords: shown.coords)
            guard PhotoDetailRules.rereadPlan(key, contentFor: nearbyShelf.contentFor,
                                              viewerClosedAt: viewerClosedAt, now: Date()).read else { return }
            await loadNearby()
        }
        // 「〇〇さんの写真」（案1）。写真・持ち主・自分かどうかが替わったら拾い直す（通信は一覧の控えだけ）
        .task(id: "\(authorMoreKey)#\(authorReloads)") {
            guard PhotoDetailRules.rereadPlan(authorMoreKey, contentFor: authorShelf.contentFor,
                                              viewerClosedAt: viewerClosedAt, now: Date()).read else { return }
            await loadAuthorMore()
        }
    }

    /// 出入りと、フォローの状態の段
    private var screenLifecycle: some View {
        screenLoads
        .viewTypeBoundary()
        // 閉じた印。閉じ始め（束ねた値が false になったとき）に立てる——下の画面が出直すのは
        // 閉じる動きの終わりなので、走り直しより先に立つ（確かめていない・上の注記）
        .onChange(of: showViewer) { _, isPresented in
            if !isPresented { viewerClosedAt = Date() }
        }
        // **ブロック・通報で絞り直す**（`hidden.revision`）。この画面で
        // その場でブロック／通報しても、近くの写真とスポットの行き先が
        // 古い一覧のまま残っていた。
        //
        // **通信はしない。** 手元の並びから落とすだけ——ブロック・通報は
        // 減らす向きにしか効かない。以前は鍵に `revision` を入れていて、
        // 押すたびに公開一覧を2本（通報＋ブロックで4本）取り直していた
        //
        // 🔴 **画面に出ている間だけ絞る。** 近くの写真から開いた先でブロックすると、
        // 裏にいるこの画面の `nearby` からその1枚が消え、押した元の
        // `NavigationLink` ごと開いている詳細が閉じていた（「ブロックしました」も
        // 見えない）。裏にいる間は印だけ付けて、戻ってきたときに絞る
        .onChange(of: hidden.revision) { _, _ in
            // どこからブロックしても（コメントのメニュー・通報・人のページ）、その人への「返信中」を外す
            model.stopReplying(toBlocked: hidden.blockedUserIds)
            if isOnScreen {
                dropped = hidden.snapshot
                refilterHidden()
            } else {
                needsRefilter = true
            }
        }
        .onAppear {
            switch front.appear() {
            case .first:
                landDetailFront()
            case .returning:
                // スワイプ途中で絞ると、コメントした人・近くの写真の詳細が閉じる
                frontSettle?.cancel()
                frontSettle = Task {
                    try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                    guard !Task.isCancelled, front.confirm() else { return }
                    landDetailFront()
                }
            }
        }
        .onDisappear {
            frontSettle?.cancel()
            frontSettle = nil
            pullReset()
            front.disappear()
            isOnScreen = false
        }
        // **ブロック中かどうかも鍵に入れる。** 解除して戻ったとき、ブロックで「分からない」に
        // 倒したフォローの状態を取り直す（入れないと、開き直すまでボタンが戻らない）
        .task(id: "\(ownerId ?? "")|\(auth.userId ?? "")|\(ownerId.map(hidden.blockedUserIds.contains) ?? false)") {
            await model.loadOwner(ownerId, profiles: environment.profiles)
            // **フォローしているかは、その人を見に行かずに知りたい。**
            // 自分のフォロー一覧から引く（相手のページを開かずに済む）
            followLookupFailed = false
            // 人が替わった・入り直した回は、答えが来るまで「分からない」。
            // 🔴 **同じ鍵で取り直す回は、分かっている値を残す**（`PhotoDetailRules.followStart`）。
            // 大きく見る画面を閉じるたびに nil にしていて、ボタンが一瞬消えていた。
            // ログアウト中・自分の写真では覚えた鍵も捨てる（入り直した直後に前の値を出さない）
            let start = PhotoDetailRules.followStart(
                me: auth.userId, owner: ownerId,
                blocked: ownerId.map(hidden.blockedUserIds.contains) ?? false,
                known: isFollowing, knownFor: followKnownFor)
            isFollowing = start.isFollowing
            followKnownFor = start.knownFor
            guard let followKey = start.fetchKey, let ownerId else { return }
            // **取れなかった回は書かない。** 圏外で「フォロー」に戻すと、
            // フォロー中の人を押して二重に送る（`FollowListView` と同じ扱い）
            let ids = try? await environment.social.myFollowingIds()
            guard !Task.isCancelled else { return }
            guard let ids else {
                // 押されたら取り直す（`toggleFollow`）。ボタンが出る経路を残す
                // （分かっている値を残した回は、その値のボタンが出ている）
                followLookupFailed = isFollowing == nil
                return
            }
            isFollowing = ids.contains(ownerId)
            followKnownFor = followKey
        }
    }

    /// シートと全画面の段
    private var screenSheets: some View {
        screenLifecycle
        .viewTypeBoundary()
        // **通報シートで「ブロックもする」を選んだ回は、`block()` と同じ後始末をする。**
        // シートは閉じるだけで、前の失敗の赤字と、ブロックした相手のフォローの状態が残っていた
        // **このシートでブロックした回だけ**（開く前からブロックしていた回に、閉じるたびに
        // 「ブロックしました」やいいねの失敗を消さない）
        .sheet(isPresented: $showReport, onDismiss: {
            guard let ownerId, !ownerBlockedWhenReporting,
                  hidden.blockedUserIds.contains(ownerId) else { return }
            clearNotices()
            isFollowing = nil
            followLookupFailed = false
        }) {
            // 通報する写真を上に小さく出す（v2 の板 Report・取り違えを防ぐ）
            ReportSheet(photoId: current.id, ownerId: ownerId, subject: reportSubject)
        }
        // 「送る」シート（札 #541・案の模型 1-C）。③ の担当が送る相手（顔の列）の段を足す（`SendSheet` の注記）
        .sheet(isPresented: $showSendSheet) {
            // 送れなかった知らせをシートの上に出す（アプリの知らせはシートの裏に隠れる・受信箱と同じ形）
            sendSheet.overlay(alignment: .bottom) { ToastOverlay().padding(.bottom, JPSpace.l) }
        }
        // 写真を紹介するストーリーを作る画面。**端末の画面いっぱい**（シートだと上に下の画面が透ける・#406）
        .fullScreenCover(item: $storySeed) { seed in
            NavigationStack { StoryComposerView(sharing: seed) }
        }
        // 「SNS に載せる」の画面。上で「投稿 | ストーリー」を切り替える（2026-11-12 秘書室の判断・`SocialShareSheet`）
        .sheet(item: $signatureBundle) { bundle in
            SocialShareSheet(photoData: bundle.photoData,
                             credit: bundle.credit,
                             shareText: bundle.text,
                             avatarURL: bundle.avatarURL,
                             leadURL: bundle.story.lead,
                             filmURLs: bundle.story.film,
                             facts: bundle.story.facts)
        }
        // **閉じたら引き直す。** 保存はできているのに画面が古いままだと、
        // 保存できていないように見える
        .sheet(isPresented: $showEdit, onDismiss: { Task { await reloadPhoto() } }) {
            NavigationStack { EditPhotoView(photo: shown, post: ownPost == nil ? nil : post, onSaved: { editedIds.formUnion($0) }) }
        }
    }

    /// 行き先と、大きく見る画面の段
    private var screenDestinations: some View {
        screenSheets
        .viewTypeBoundary()
        // つまむと地図（2026-11-12 札 #543）。行き先は「地図で見る ›」と同じ（この写真と近くの写真の地図）
        .navigationDestination(isPresented: $pinchOpensMap) {
            NearbyMapScreen(opened: shown, nearby: nearby, openedFromPublicFeed: fromPublicFeed)
        }
        .boxedDestination(item: $mentionedPerson)
        .fullScreenCover(isPresented: $showViewer) {
            // **ブロック・通報した写真を落とした並びで開く**（`PhotoDetailRules.viewerLineup`）。
            // 編集して保存した写真は新しい姿で（題・撮影地が古いまま出ていた）
            let lineup = PhotoDetailRules.viewerLineup(siblings, current: shown,
                                                       hiding: dropped, edits: knownEdits)
            PhotoViewerView(
                photos: lineup.photos,
                index: lineup.index,
                // **写真ごとに答える。** この画面の1枚は画面が持つ値、
                // 隣の写真は端末の控え（ホームのハートと同じ出どころ）
                // 送っている間は送った向きを先に出す（`ViewerLike`）
                isLiked: { shown in
                    ViewerLike.isLiked(shown.id, currentId: current.id, currentLiked: model.liked,
                                       pending: viewerPendingLikes, stored: favorites.contains(shown.id))
                },
                isSignedIn: auth.userId != nil,
                signInResolving: auth.isResolving,
                // 非公開の写真にはハートを出さない（押すと灯ってから黙って消え、断りは画面の裏に出ていた）
                acceptsLike: { PhotoDetailRules.acceptsReactions(published: $0.published) },
                onDoubleTapLike: { shown in Task { await likeFromViewer(shown) } },
                onToggleLike: { shown in Task { await toggleLikeFromViewer(shown) } },
                shareURL: { shown in shareURL(for: shown) }
            )
        }
    }

    /// 削除の確認で「N 枚とも」を選べるか（2026-12-21）。まとめて出した自分の投稿だけ。ストーリーから作った写真は、
    /// 元のストーリーを一緒に消すかを選ぶ今の形のまま
    private var offersWholePost: Bool { post.count > 1 && sourceStory == nil }

    /// 削除の確認のボタン。**`screenBody` の鎖の中に書かない**（型検査が時間内に終わらなくなる）
    @ViewBuilder
    private var deleteButtons: some View {
        if offersWholePost {
            Button(PostBatch.deleteOnlyThis, role: .destructive) { Task { await deletePhoto() } }
            Button(PostBatch.deleteAll(post.count), role: .destructive) { Task { await deletePost() } }
        } else if sourceStory?.photoId == shown.id, sourceStory?.story != nil {
            // 2026-11-11 判断: 元のストーリーがあれば2つの選び方（既定の選び方は無し）。
            // 危険の色はストーリーも消える側だけ（確認の部品は系統のまま）
            Button(StoryPhotoLink.deleteWithStory, role: .destructive) { Task { await deletePhoto(withStory: true) } }
            Button(StoryPhotoLink.deletePhotoOnly) { Task { await deletePhoto(withStory: false) } }
        } else {
            // 元があると分かっていてもう無い回は「写真だけ」（古い動きで残りを巻き込まない）
            Button(DeleteConfirmationText.confirm, role: .destructive) {
                Task { await deletePhoto(withStory: sourceStory?.known == true ? false : nil) }
            }
        }
        Button(Labels.Common.cancel, role: .cancel) {}
    }

    private var deleteConfirmMessage: String {
        if offersWholePost { return PostBatch.deletePostMessage(post) }
        if sourceStory?.photoId == shown.id, sourceStory?.story != nil { return StoryPhotoLink.photoDeleteMessage }
        return PostBatch.deleteMessage
    }

    /// 写真を下に引いて前の画面へ戻る（2026-11-13 owner 決定・札 #592）。判定と量は `PhotoDetailPull`、
    /// 指の受け方（縦の送りに UIKit のパンを足す理由）は `DetailPullCatcher` の注記。
    ///
    /// **引かせないとき**: 戻る先が無い（積まれていない）・コメントを打っている最中（下へ払う指はキーボードを
    /// しまいたい指で、書きかけを残したまま画面を閉じない）・戻ると決めて閉じている最中。
    /// 大きく見る画面（写真だけ表示・つまんで拡大）は全画面で上に重なるので、その指はここへ来ない
    private var pullCatcher: some View {
        DetailPullCatcher(
            isEnabled: isPresented && !commentFieldFocused,
            shouldBegin: { [pull] dx, dy, atTop in
                !pull.closing && PhotoDetailPull.starts(dx: dx, dy: dy, atTop: atTop)
            },
            onChange: { [pull] dx, dy in
                pull.translation = CGSize(width: dx, height: dy)
            },
            onEnd: { dy, velocityY in
                // 写真は引いた所に残したまま閉じる・届かなければ戻す（`PhotoDetailPullDrag.release`）
                if pull.release(dy: dy, velocityY: velocityY, reduceMotion: reduceMotion) { dismiss() }
            },
            onCancel: { pullReset() },
            // 2026-12-02 判断: 格子から広がって開いた詳細では、拡大の移りの「下へ引いて閉じる」を止め、この指だけにする
            // （写真の上の指だけ・止めて離した指では閉じない・打っている間は閉じない、を保つ）。閉じると移りがマスへ縮める
            zoomSource: zoomOn ? zoomReturnPhotoId : nil
        )
    }

    /// 引いた写真を元の位置へ戻す。**「視差効果を減らす」なら弾ませない**（人のストーリーの戻し方 `StoryReelView` と同じ値）
    private func pullReset() {
        pull.reset(reduceMotion: reduceMotion)
    }

    /// 押すと大きく見る（隣の写真へも送れる）。
    ///
    /// **幅いっぱい・高さ 520pt で切り抜く。** 2026-12-23 判断（札 #1055）: 写真を主役にするため、字も点も裾の暗がりも
    /// 重ねない（撮影地と観光スポットは題の下、点は操作の段）。
    /// 切り抜く中心は持ち主が選んだ位置（`gridAlignment`）。写真の全体は
    /// 押して大きく見る画面（板 14）で見られる。
    ///
    /// **同じ投稿が2枚以上なら、ここで左右に送れる**（モック6-1）。
    /// 何枚目かは、操作の段の点（`pageDots`）と題の右の「1/3枚」が言う。
    /// 束は `groupId` が作る——行は1枚ずつのままなので、個別ページは変わらない
    @ViewBuilder
    private func imageButton(_ hero: HeroLineup) -> some View {
        let group = hero.photos
        ZStack {
            if group.count > 1 {
                TabView(selection: heroPage) {
                    ForEach(Array(group.enumerated()), id: \.element.id) { index, item in
                        // 編集して保存した1枚は新しい姿で（切り抜きの中心など）
                        heroImage(edits[item.id] ?? item).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            // **上の `if` の else にしない**: 束があとから出たとき（`landMates`）も同じ部品のまま残し、
            // 写真を読み直させない。残している間の指は下の束へ通す
            if group.count <= 1 || coversHero {
                heroImage(shown)
                    .allowsHitTesting(group.count <= 1)
            }
        }
        // 2回たたいたときの白いハート（2026-11-16 判断 A1・案の模型: 写真の中央に 80pt の白）。
        // 写真の上なので白だけ。押す指は受けない
        .overlay {
            if heartBurst > 0 {
                Image(systemName: "heart.fill")
                    .font(.system(size: Self.burstHeartSize))
                    .foregroundStyle(Color.white)
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4).combined(with: .opacity))
                    .id(heartBurst)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.heroHeight)
        .clipped()
    }

    /// 2回たたいたときのハートの大きさ（案の模型 A1 の 80pt）
    nonisolated static let burstHeartSize: CGFloat = 80

    /// 写真を2回たたいた（2026-11-16 判断 A1）。**付けるだけで外さない**——いいね済みならハートだけ
    /// （`DoubleTapLike` の決まり・大きく見る画面と同じ）。ログインしていなければ登録の側でログインの画面を開き、
    /// ログインできたらいいねまで済ませる（A4・`SignInFollowUp`）
    private func doubleTapLike(_ item: Photo) async {
        // 束を払っている途中で、叩いた写真がもう今の1枚でなければ何もしない（隣の写真に付けない）
        guard item.id == current.id else { return }
        // いいねの状態が**今の1枚の分**でなければ（まだ読んでいない）、何もしない。ハートも出さない
        // ——何も送らないのに付いたように見せない（確かめ役の指摘・2026-11-16）
        let liked = PhotoDetailRules.likedForDoubleTap(modelPhotoId: model.photoId, currentId: current.id,
                                                       liked: model.liked)
        if auth.userId != nil, liked == nil { return }
        let action = DoubleTapLike.action(isZoomed: false, alreadyLiked: liked ?? false,
                                          signedIn: auth.userId != nil, acceptsLike: acceptsReactions,
                                          signInResolving: auth.isResolving)
        switch action {
        case .like:
            showHeartBurst()
            // 下のハートと同じ道（端末の控えとホームの数にも渡す）
            _ = await toggleLikeHere()
        case .burstOnly:
            showHeartBurst()
        case .askToSignIn:
            // ハートは出さない（何も送っていないのに付いたように見える・`DoubleTapLike` の注記）
            signInOpen = SignInPrompt.direct(signUpReason: SignInPrompt.likeSignUp, followUp: .like(photoId: current.id),
                                             userId: auth.userId, isResolving: auth.isResolving)
        case .resetZoom, .ignore:
            break
        }
    }

    /// 白いハートを一瞬（約0.7秒）。続けて叩かれたとき、あとから出たハートまで一緒に消さない
    private func showHeartBurst() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6)) { heartBurst += 1 }
        let shown = heartBurst
        Task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            if heartBurst == shown {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { heartBurst = 0 }
            }
        }
    }

    /// ログインできたあと、押した操作の続きを済ませる（2026-11-16 判断 A4）。
    /// 読み終わる前は待ち、もう済んでいれば忘れる（`SignInFollowUp.step`）
    private func runAfterSignIn() async {
        guard let followUp = afterSignIn else { return }
        let step = SignInFollowUp.step(followUp, me: auth.userId, currentPhotoId: current.id,
                                       reactionsReadyFor: model.photoId == current.id ? reactionsReadyFor : nil,
                                       liked: model.liked, saved: savedPhotos.contains(current.id),
                                       ownerId: ownerId, isFollowing: isFollowing,
                                       followLookupFailed: followLookupFailed)
        switch step {
        case .wait:
            return
        case .drop:
            afterSignIn = nil
        case .run:
            afterSignIn = nil
            switch followUp {
            case .like:
                showHeartBurst()
                _ = await toggleLikeHere()
            case .save:
                await toggleSave()
            case .follow(let userId):
                await toggleFollow(userId, follow: true)
            }
        }
    }

    /// 撮影地、観光スポット、この近くの観光スポットの行（2026-12-23 判断、札 #1055: 写真の裾から題の下へ移した）。
    /// 行が1つも無い写真でも、下の読み込みはここで走る
    private var placeRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            placeRow.viewTypeBoundary()
            spotGuideRow.viewTypeBoundary()
            nearbySpotRow.viewTypeBoundary()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 自動の結びの表（2026-10-31 #425）。撮影スポットの行・「行き先」・この近くの撮影スポット・本人の「外す」が読む。
        // 索引と同じ口で控えがあれば通信しない。`body` の鎖に足さない（下の注記と同じ理由）
        .task(id: "links|\(shown.id)|\(isMine)") { await loadPhotoLinks() }
        // この近くの撮影スポット（`spotId` の無い写真で座標のあるときだけ）。同じ索引の口（控えがあれば通信しない）。
        // **`body` ではなくここに付ける**: `body` の修飾の鎖に足すと、Xcode の型検査が時間内に終わらず
        // ビルドが落ちた（2026-10-17・PR #262 の Mac の検証）。題のかたまりは写真があるあいだ常に描かれる
        .task(id: nearbySpotKey ?? "") { await loadNearbySpot() }
        // まとめて出した投稿の写真（2026-12-21）
        .task(id: postKey) { await loadPost() }
        .background { DailyMoveWatcher { landMove() } }
        .onChange(of: showViewer) { _, isPresented in
            if !isPresented { landWaitingMates() }
        }
        // 途中で止まった「N 枚とも削除」。終わった分は消えたまま、残りだけを続ける
        .alert(stoppedDeletion.map { PostBatch.deleteStoppedTitle(done: $0.total - $0.ids.count, total: $0.total) } ?? "",
               isPresented: $showStoppedDeletion, presenting: stoppedDeletion) { stop in
            Button(PostBatch.deleteRest, role: .destructive) { Task { await deletePhotos(stop.ids, total: stop.total) } }
            Button(Labels.Common.close, role: .cancel) {}
        } message: { stop in
            Text(PostBatch.deleteStoppedMessage(done: stop.total - stop.ids.count, reason: stop.reason))
        }
    }

    /// 投稿の写真を読む鍵（束ねた印・自分の写真か・人）
    private var postKey: String { "\(PhotoGroups.groupKey(of: photo))|\(isMine)|\(auth.userId ?? "")" }

    /// まとめて出した投稿の写真を引く（2026-12-21）。
    /// - 自分の写真: 自分の一覧から（編集の「すべてに反映」と「N 枚とも削除」にも使う）
    /// - 人の写真: 開いた並びに兄弟が居ないときだけ、公開の一覧から（控えが効く・`loadNearby` と同じ読み方）
    private func loadPost() async {
        guard !postPreview, PhotoGroups.isGrouped(photo) else { return }
        let mine = isMine
        let lacks = lacksMates && foundMates.isEmpty && waitingMates.isEmpty
        guard mine ? ownPost == nil : lacks else { return }
        let all: [Photo]?
        if mine {
            all = try? await environment.photos.allMyPhotos()
        } else {
            all = try? await environment.gallery.fetchPhotos()
        }
        guard !Task.isCancelled, let all else { return }
        if mine { ownPost = PhotoGroups.siblings(of: photo, in: all) }
        // ブロック・通報・消した写真は、ほかの並びと同じく落とす
        if lacks { landMates(PhotoGroups.missingMates(of: photo, in: hidden.visible(all))) }
    }

    private func landMates(_ mates: [Photo]) {
        guard !mates.isEmpty else { return }
        guard !showViewer else {
            waitingMates = mates
            return
        }
        coversHero = true
        foundMates = mates
        Task {
            try? await Task.sleep(nanoseconds: UInt64(Self.heroCoverSeconds * 1_000_000_000))
            coversHero = false
        }
    }

    /// 大きく見る画面を閉じ終えてから足す（閉じる動きの間は、まだ上に見えている）
    private func landWaitingMates() {
        guard !waitingMates.isEmpty else { return }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(Self.heroCoverSeconds * 1_000_000_000))
            // 待っている間にまた開いていたら、次に閉じたときに足す
            guard !showViewer else { return }
            let mates = waitingMates
            waitingMates = []
            landMates(mates)
        }
    }

    /// 近くの写真・「〇〇さんの写真」から除く並び。**あとから上に足す兄弟も入れる**（同じ写真を二度並べない）
    private func lineup(with all: [Photo]) -> [Photo] {
        guard lacksMates else { return siblings }
        return PhotoGroups.adding(PhotoGroups.missingMates(of: photo, in: all), of: photo, to: siblings)
    }

    /// 束のページの点（v2 の板: 6pt・今の1枚は白、ほかは白 40%）。**1枚だけなら出さない**。
    /// 何枚目かは題の右（「1/3枚」）が言うので、読み上げには出さない
    @ViewBuilder
    private func pageDots(_ hero: HeroLineup) -> some View {
        let group = hero.photos
        if group.count > 1 {
            let page = hero.index
            HStack(spacing: 6) {
                ForEach(group.indices, id: \.self) { index in
                    Circle()
                        .fill(Color.white.opacity(index == page ? 1 : Self.inactiveDotOpacity))
                        .frame(width: 6, height: 6)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// 操作の段のうち、点を挟む左右の組の作り方（`socialBar`）。点を段の中央に置くため、左右に同じ幅を渡す。
    /// 字が大きくて同じ幅では足りないときは、点が寄るだけで重ならない
    private func barSide<Content: View>(_ alignment: Alignment, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: Self.actionSpacing) { content() }
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: alignment)
    }

    /// 今でないページの点の白の濃さ（v2 の板 PhotoDetail の 40%）
    nonisolated static let inactiveDotOpacity = 0.4

    private func heroImage(_ item: Photo) -> some View {
        // つまむと地図（2026-11-12 札 #543）。つまむ値は**この部品の中だけ**で持つ（2026-11-12 確かめ役:
        // 画面の `@GestureState` に置くと、指が動くたびに写真の詳細の全体が描き直されていた）
        PinchToMapHero(item: item, height: Self.heroHeight,
                       onOpen: { showViewer = true },
                       // 2026-11-16 判断（A1）: 写真を2回たたいてもいいね（大きく見る画面の中と同じ決まり・`DoubleTapLike`）
                       onDoubleTap: { Task { await doubleTapLike(item) } },
                       onOpenMap: { pinchOpensMap = true }) {
            // **縮めて読む部品（`DownsampledRemoteImage`）には替えない**（2026-10-31 判断・札 #429 アプリ 2）。
            // 枠（画面の幅 × 520pt・3倍の画面）を覆うには長い辺 1,792〜2,048px が要り、元の画像（1,920px）と
            // ほぼ同じで縮まない。替えた回（Mac run 793）は開いた時のメモリの山が 156.9→159.0MB と減らず、
            // 閉じた後のメモリが 132.4→154.9MB に増えた（縮めた絵の控えに残る）ので、元に戻した
            // 読み終えるまでは、一覧で見えていた小さい写真を見せる（2026-12-27）
            RemoteImage(url: item.detailImageURL, alignment: item.gridAlignment, smallPhoto: item.smallPhoto)
        }
    }

    /// 上の束と、いま見ている位置（`PhotoDetailRules.heroGroup` の返り値）
    private typealias HeroLineup = (photos: [Photo], index: Int)

    /// 同じ投稿の束（1枚だけならこの1枚）。**大きく見る画面と同じく、ブロック・通報した
    /// 写真を落とす**（`PhotoDetailRules.heroGroup`・今の1枚は残す）
    private var heroLineup: HeroLineup {
        PhotoDetailRules.heroGroup(siblings, current: shown, hiding: dropped, edits: knownEdits)
    }

    /// 同じ投稿の中で、いま見ている1枚（モック6-1 の送り）。
    ///
    /// 🔴 **束の何枚目かは `current` から引く。** 別に番号を持つと、束から写真が
    /// 落ちたとき（ブロック・通報）に番号だけ古い並びのまま残り、上に出る写真と
    /// 題・いいね・削除の対象が食い違う。送ったら `current` をその1枚にする
    ///
    /// **読み書きはその時点の束で**（描いたときの束を閉じ込めない）。送った直後、描き直しの前に
    /// `TabView` が読み直しても古い位置を返さない。束が2枚以上のときだけ `TabView` が読む
    private var heroPage: Binding<Int> {
        Binding(
            get: { heroLineup.index },
            set: { page in
                let group = heroLineup.photos
                guard group.indices.contains(page) else { return }
                current = group[page]
            }
        )
    }

    /// 題の右の「1/3枚」。日時は表示せず、複数枚のときだけ枚数を表示する。
    private func headline(_ hero: HeroLineup) -> String? {
        // 写真詳細では撮影日付・時刻を表示しない。複数枚の場合のみ枚数を残す。
        PhotoMetaLine.groupPosition(hero.index + 1, of: hero.photos.count)
    }

    /// **板 02 の順。** 実装にだけある要素（公開範囲の印・カテゴリ・説明・曲・
    /// コメント一覧）は消さずに、読む流れの近いところへ差し込む。
    ///
    /// 2026-12-11 判断（owner が「使いづらい画面の案」の 2・5 と「決まったのに、まだ直っていないもの」を選んだ・札 #875）:
    /// いいね・コメント・保存・共有の段を**写真のすぐ下**へ（12-02 の決定。11-18 の取りやめを改めた）、
    /// 新しいコメント2件を**説明のすぐ下**へ（`CommentPreview`）、作者の行に「メッセージ」（`AuthorMessageButton`）
    ///
    ///     いいね・コメント ／ ページの点 ／ 保存・共有   ← 写真のすぐ下（点は複数枚の場合のみ）
    ///     見た人の数（自分の写真だけ）
    ///     題（明朝） ／ 1/3枚（複数枚の場合のみ）
    ///     撮影地 ／ 観光スポット
    ///     ［公開範囲の印・カテゴリ］ 説明     ← 題の近く
    ///     新しいコメント2件 ／ すべて見る
    ///     作者 ＋ フォロー ＋ メッセージ
    ///     撮影情報（開け閉め）
    ///     #タグ
    ///     曲
    ///     この近くで撮られた写真 ／ 地図で見る
    ///     コメント（N）                      ← 下
    private func details(_ proxy: ScrollViewProxy, hero: HeroLineup) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            socialBar(proxy, hero: hero).viewTypeBoundary()
            // **`Group` で束ねる。** `VStack` の中身は10個までで、
            // 印を足したところで溢れた（`extra argument in call`）
            Group {
                heading(hero).viewTypeBoundary()
                // 自動の結びの「外す」（撮った本人だけ・案の板 PhotoIOS: 題と日時のすぐ下）
                spotAutoNotice
                chips
                paragraphs
                commentPreview(proxy)
                authorRow
                authorMoreSection
                inspiredRow
                inspiredProbe
                storySourceRow
            }
            tripSection
            PhotoDetailExtras(photo: shown)   // 札 #710 の案9・10（行きたい場所の1行・色の名前）
            Group {
                if let exif = shown.exif {
                    ExifRow(exif: exif)
                }
                if let tags = shown.tags, !tags.isEmpty {
                    TagRow(tags: tags)
                }
                if let song = shown.song {
                    SongRow(song: song)
                }
            }
            nearbySection
            commentsBlock.viewTypeBoundary()
                .id(Self.commentsAnchor)
            // 2026-11-14 判断（owner「使ってみてどう？がコメント欄開いた時にもでてくるから紛らわしい」）:
            // 意見箱の「使ってみてどう？」は写真の詳細に置かない。コメントの塊のすぐ下に出て、コメントの入力・返信と紛れる。
            // 意見を送る入口は設定の「意見を送る」の行（`settings.feedback`・札 #546）に残す（`FeedbackTests`）
        }
        .viewTypeBoundary()
        // v2 の板: 画面の端は 16（`JPSpace.gutter`・以前は 20）
        .padding(.horizontal, JPSpace.gutter)
        // フォローの続き（2026-11-16 A4）は、ログインした人のフォローの状態が分かってから（`SignInFollowUp.step`）。
        // **`screenBody` の鎖に足さない**: 足すと Xcode の型検査が時間内に終わらずビルドが落ちた（2026-11-16 Mac run 1418）
        .onChange(of: isFollowing) { _, _ in Task { await runAfterSignIn() } }
        .onChange(of: followLookupFailed) { _, _ in Task { await runAfterSignIn() } }
        .recordsPhotoView(current)
    }

    /// 題のかたまり: 題と右端の「1/3枚」 → 撮影地と観光スポットの行。**写真の下の黒地**なので影は付けない。
    /// 題は切り詰めず折り返す。大きな文字と、題の無い写真では「1/3枚」を下の行に置く
    private func heading(_ hero: HeroLineup) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            if shown.displayTitle.isEmpty || placeTypeSize.isAccessibilitySize {
                titleText
                groupPosition(hero)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: JPSpace.s) {
                    titleText.frame(maxWidth: .infinity, alignment: .leading)
                    groupPosition(hero).fixedSize()
                }
            }
            placeRows.viewTypeBoundary()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var titleText: some View {
        if !shown.displayTitle.isEmpty {
            // **題は写真の次に来る主役。** 明朝 26pt（v2 の板・Title 1。文字サイズの設定で伸びる）
            Text(shown.displayTitle)
                .font(JPFont.screenTitle)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
        } else if let standIn = PhotoTitle.standIn(shown) {
            // 題の無い写真は、撮影地と撮った時間帯を題の代わりに（`PhotoTitle.standIn`）
            VStack(alignment: .leading, spacing: 2) {
                Text(standIn.place)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                if let when = standIn.when {
                    Text(when)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("photo.standIn")
        }
    }

    /// 「1/3枚」（v2 の板: 13px・等幅の数字・text-3）
    @ViewBuilder
    private func groupPosition(_ hero: HeroLineup) -> some View {
        let text = headline(hero)
        // 兄弟をあとから足す写真では、見えない字で場所を先に取る（「1/3枚」が出ても題が折り返し直さない・2026-12-21）
        if let shownText = text ?? (lacksMates ? PhotoMetaLine.groupPosition(1, of: 2) : nil) {
            Text(shownText)
                .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text3)
                .opacity(text == nil ? 0 : 1)
                .accessibilityHidden(text == nil)
        }
    }

    /// 「フォロワーのみ」「親しい友達」の印。
    ///
    /// **出さないと、絞ったつもりが伝わらない。** 投稿した本人が
    /// 「ちゃんと絞れているか」を確かめられる場所がここしか無い。
    /// 知らない値のときは `RestrictedFeed.badge` がぼかす（広げない）。
    @ViewBuilder
    private var audienceBadge: some View {
        if let text = RestrictedFeed.badge(shown) {
            Label(text, systemImage: "lock")
                .font(.caption.weight(.semibold))
                .foregroundStyle(WebTheme.muted2)
                .webChip(prominent: true)
        }
    }

    /// 公開範囲の印とカテゴリ（板には無い・実装にだけある要素）。
    /// 題の下に小さく1列で。どちらも無ければ何も描かない
    @ViewBuilder
    private var chips: some View {
        let category = shown.category.map { Labels.Category.name($0) } ?? ""
        if RestrictedFeed.badge(shown) != nil || !category.isEmpty {
            HStack(spacing: 8) {
                audienceBadge
                if !category.isEmpty {
                    NavigationLink {
                        TagPhotosView(kind: .category(shown.category ?? ""))
                    } label: {
                        // 札の見た目はそのまま、当たりだけ 44pt（札の外に広げて負の余白で詰める）
                        Text(category)
                            .font(.caption)
                            .foregroundStyle(WebTheme.muted2)
                            .webChip(prominent: true)
                            // 外へ広げてから同じだけ詰める——並びの高さは札のまま。
                            // 文字を大きくして札が伸びても、詰めすぎて上下に重ならない
                            .padding(.vertical, Self.chipTapSlack)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                            .padding(.vertical, -Self.chipTapSlack)
                    }
                    .buttonStyle(.plain)
                }
            }
            .viewTypeBoundary()
        }
    }

    /// 題の下の「📍 撮影地 撮影地の詳細 ›」（板 02）。右に「行きたい」（`PhotoPlaceWish`・2026-12-30）。
    ///
    /// **行き先は2通り。** 撮影地が `DerivedSpot.openable`（2枚以上）なら
    /// 撮影スポットの詳細（`SpotDetailView`）、そうでなければその撮影地の
    /// 写真の一覧（`TagPhotosView`）。以前は別々の2行だった。
    ///
    /// 「撮影スポットの詳細」の添え書きは**スポットへ行けるときだけ**。
    /// 行の文字は写真の撮影地——台帳の名前と綴りが違っても、ここには
    /// 持ち主が書いた地名を出す（行き先の見出しが台帳の名前を出す）
    @ViewBuilder
    private var placeRow: some View {
        if let location = shown.location?.trimmingCharacters(in: .whitespaces), !location.isEmpty {
            // 撮影地と観光スポットが同じ名前なら、観光スポットの行をこの行の右に寄せて1行にする
            // （2026-11-23 判断・`PhotoTrip.placeSharesSpotName`）。行き先はどちらも残す（撮影地の頁と観光スポットの頁）
            let joined = joinedGuide
            HStack(spacing: JPSpace.m) {
                if let lead = spotLead {
                    NavigationLink {
                        SpotDetailView(spot: lead.spot, photos: lead.photos)
                    } label: {
                        placeLabel(location, spotSuffix: joined == nil, spokenAsPlace: joined != nil).viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    // 実機の絵の道しるべ（`ScreenshotTests`）。**位置で探させない**
                    // ——今日それで「写真の詳細」としてログイン画面を撮っていた
                    .accessibilityIdentifier("photo.spotLink")
                } else {
                    NavigationLink {
                        // 下書き・限定写真は公開の一覧に載らないので、この写真自身も並べる（空の一覧にしない）
                        TagPhotosView(kind: .location(location), opened: shown)
                    } label: {
                        placeLabel(location, spotSuffix: false, spokenAsPlace: joined != nil).viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("photo.placeLink")
                }
                if let joined {
                    spotGuideLink(joined.loaded, joined.spot, nameShown: true).viewTypeBoundary()
                        .fixedSize()
                        .layoutPriority(1)
                }
            }
            .viewTypeBoundary()
            .placeWish(wishSlots(joined: joined != nil).place)
        }
    }

    /// 場所の行の右の「行きたい」。投稿の前のプレビューには置かない（まだ無い写真）
    private func wishSlots(joined: Bool) -> (place: PhotoTrip.WishSlot, spot: PhotoTrip.WishSlot) {
        postPreview ? (.none, .none) : PhotoTrip.wishSlots(photo: shown, stage: tripStage, joined: joined)
    }

    /// 撮影地の行に寄せる観光スポット（撮影地と同じ名前のときだけ）。寄せたら下の `spotGuideRow` は出さない
    private var joinedGuide: (loaded: PhotoTrip.Loaded, spot: OfficialSpot)? {
        guard let loaded = tripStage.loaded, let spot = loaded.spot,
              PhotoTrip.joinsPlaceAndSpot(location: shown.location, spotName: spot.name,
                                          accessibilitySize: placeTypeSize.isAccessibilitySize) else { return nil }
        return (loaded, spot)
    }

    /// 「撮影スポット · [名前] ›」（板 02 の `hasSpotGuide` の行・2026-10-14）。**`spotId` で台帳の行が
    /// 引けたときだけ**出し、台帳の撮影スポットの頁（`OfficialSpotView`）へ行く。
    ///
    /// 見た目は撮影地の行と同じ（`placeLinkLabel`）
    @ViewBuilder
    private var spotGuideRow: some View {
        if let loaded = tripStage.loaded, let spot = loaded.spot, joinedGuide == nil {
            spotGuideLink(loaded, spot, nameShown: false).viewTypeBoundary()
                .placeWish(wishSlots(joined: false).spot)
        }
    }

    /// 観光スポットの頁へ行くリンク。`nameShown`（撮影地の行に同じ名前がもう出ている）なら名前を添えない
    private func spotGuideLink(_ loaded: PhotoTrip.Loaded, _ spot: OfficialSpot, nameShown: Bool) -> some View {
        NavigationLink {
            // 写真は公開写真の全部（撮影地に1枚しか無い写真でも渡す）。ブロック・通報は渡す時点で絞る
            OfficialSpotView(spot: spot, spots: loaded.index, photos: hidden.visible(loaded.photos ?? []),
                             photosKnown: loaded.photos != nil)
        } label: {
            // 呼び名は「観光スポット」（2026-11-12 owner）。撮影地の行と見分けられるよう、
            // 名前が違うときだけ台帳の名前を添える（同じ名前なら撮影地の行の右に寄せて添えない）
            placeLinkLabel(symbol: nameShown ? nil : "book.closed", chevron: true) {
                Text(L("観光スポット", "Photo spot")).foregroundStyle(WebTheme.text2)
                    + (nameShown ? Text("") : placeName(PhotoMetaLine.separator + spot.name))
            }
            .viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("観光スポット: \(spot.name)", "Photo spot: \(spot.name)"))
        .accessibilityIdentifier("photo.spotGuide")
    }

    /// 「この近くの撮影スポット · [名前] ›」（2026-10-16・行き止まりの直し）。
    ///
    /// 🔴 `spotId` の無い写真（10/14 より前の写真・地名を手で打った写真）からは、台帳の撮影スポットの頁へ
    /// 行けなかった。写真の座標（約1kmに丸めたもの）から `PhotoTrip.nearbySpotMaxKm`（2km）以内で
    /// いちばん近い台帳の行を出す。`spotId` のある写真は上の「撮影スポット」の行が出るので出さない。
    /// 見た目は上の行と同じ（`placeLinkLabel`）
    @ViewBuilder
    private var nearbySpotRow: some View {
        if let loaded = nearbySpotStage.loaded, let spot = loaded.spot {
            NavigationLink {
                OfficialSpotView(spot: spot, spots: loaded.index, photos: hidden.visible(loaded.photos ?? []),
                                 photosKnown: loaded.photos != nil)
            } label: {
                placeLinkLabel(symbol: "mappin.and.ellipse", chevron: true) {
                    Text(PhotoTrip.nearbySpotTitle).foregroundStyle(WebTheme.text2)
                        + placeName(PhotoMetaLine.separator + spot.name)
                }
                .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PhotoTrip.nearbySpotTitle + ": " + spot.name)
            .accessibilityIdentifier("photo.nearbySpot")
        }
    }

    /// **「この写真を見て撮影」の見本の行が出ない理由を数で見る**（札 #531・2026-11-14・見本の鍵のときだけ・Debug のみ）。
    /// Mac の run 1308 で `testCapturesInspiredBy` の写真の詳細に `photo.inspiredBy` が 10 秒出なかった。段階（読みに行く前・
    /// 読んでいる・読み終えた）・見本の元の写真・開く1枚が引けたか・隠す写真か・公開一覧の数を、見えない要素の値に出す
    @ViewBuilder
    private var inspiredProbe: some View {
        #if DEBUG
        if PreviewSession.showsInspiredSample {
            let stage = inspiredStage
            let source = stage.source
            let target = source.flatMap { InspiredBy.photoToOpen($0, feed: inspiredFeed) }
            let stageName: String = {
                switch stage {
                case .none: return "none"
                case .loading: return "loading"
                case .ready(let s): return s == nil ? "ready-nil" : "ready"
                }
            }()
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("photo.inspiredProbe")
                .accessibilityValue("stage=\(stageName) source=\(source?.id ?? "-") target=\(target != nil) "
                                    + "visible=\(target.map { !hidden.visible([$0.photo]).isEmpty } ?? false) "
                                    + "feed=\(inspiredFeed?.count ?? -1) user=\(auth.userId != nil) photo=\(shown.id)")
        }
        #endif
    }

    /// 「この写真を見て撮影 · [元の写真の小さな画像] [題・作者] ›」（2026-10-14・`InspiredBy`）。
    ///
    /// **この写真の分を読み終えて、元の写真が今も見られるときだけ**出す（null・404・失敗・読み込み中は何も出さない）。
    /// 作者の行の下の黒地なので、合図の字（「この写真を見て撮影」）は真鍮、題・作者は白、
    /// 矢印は白 50%（板 02 の旅の行と同じ形）。当たりは 44pt。押すと元の写真の詳細へ
    @ViewBuilder
    private var inspiredRow: some View {
        if let source = inspiredStage.source,
           let target = InspiredBy.photoToOpen(source, feed: inspiredFeed),
           !hidden.visible([target.photo]).isEmpty {
            NavigationLink {
                PhotoDetailView(photo: target.photo, fromPublicFeed: target.fromPublicFeed)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "camera.viewfinder")
                        .font(.footnote)
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityHidden(true)
                    Text(L("この写真を見て撮影", "Inspired by"))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .lineLimit(1)
                        .layoutPriority(1)
                    RemoteImage(url: source.thumbURL)
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.2), lineWidth: 1))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        let title = source.displayTitle
                        if !title.isEmpty {
                            Text(title)
                                .font(.footnote)
                                .foregroundStyle(WebTheme.foreground)
                                .lineLimit(1)
                        }
                        if let author = source.authorName {
                            Text(author)
                                .font(.caption)
                                .foregroundStyle(WebTheme.faint)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Text("›")
                        .font(.footnote)
                        .foregroundStyle(Color.white.opacity(0.5))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
                .viewTypeBoundary()
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(InspiredBy.spokenLabel(source))
            .accessibilityHint(L("元の写真を開きます", "Opens the original photo"))
            // 2026-11-14 判断（札 #531・Mac run 1322）: 子を束ねた（`children: .ignore`）ことで、押すと開く行が
            // 読み上げの木で「ボタン」でなくなっていた（型 other・UI テストの `app.buttons` で引けない）。
            // VoiceOver でも押せる行と分かるよう、ボタンの印を付け直す（探すの機材の札と同じ形）
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("photo.inspiredBy")
        }
    }

    /// 「ストーリーから作った写真 ›」（2026-11-11 判断・`StoryPhotoLink`）。黒地なので真鍮。
    /// 元のストーリーがまだあれば押すと開く・無ければ文字だけ。当たりは 44pt
    @ViewBuilder
    private var storySourceRow: some View {
        if let link = sourceStory, link.photoId == shown.id, link.known {
            if let story = link.story {
                Button { openedSourceStory = story } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "circle.dashed").font(.footnote).accessibilityHidden(true)
                        Text(StoryPhotoLink.madeFromStory).font(.footnote.weight(.semibold))
                        Text("›").font(.footnote).accessibilityHidden(true)
                    }
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
                    .viewTypeBoundary()
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("元のストーリーを開きます", "Opens the original story"))
                .accessibilityIdentifier("photo.storySource")
            } else {
                Text(StoryPhotoLink.madeFromStory)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .accessibilityIdentifier("photo.storySource")
            }
        }
    }

    /// 元のストーリーを探す。**本人の写真で、元のストーリーの id を持つときだけ**（`keptFrom`・`fromStory`・
    /// 本人の一覧から開いた写真）。開くたびに一覧2つを読まない（確かめ役の指摘・2026-11-11）。
    /// 写真ごとに1回（`.task(id:)` の鍵が写真の id）
    private func loadSourceStory() async {
        let photo = shown
        // 画面写真の試験だけ: どの写真も「ストーリーから作った写真」にする（Debug のみ・口を呼ばない）
        if let sample = PreviewSession.keptStorySample(photoId: photo.id, src: photo.src) {
            sourceStory = (photo.id, true, sample)
            return
        }
        guard isMine, auth.userId != nil, photo.sourceStoryId != nil else { sourceStory = nil; return }
        async let live = try? environment.stories.list()
        async let shelf = try? environment.highlights.archive()
        let mine = ((await live) ?? []).filter { $0.userId == auth.userId } + ((await shelf) ?? [])
        let story = StoryPhotoLink.source(of: photo.id, sourceStoryId: photo.sourceStoryId, in: mine)
        guard photo.id == shown.id else { return }
        sourceStory = (photo.id, story != nil || photo.sourceStoryId != nil, story)
    }

    /// 「行き先」の段（旅行プランに入れる・経路・いつ・`PhotoTripSection`）。行き先の分からない写真では出さない
    @ViewBuilder
    private var tripSection: some View {
        if let destination = PhotoTrip.sectionDestination(photo: shown, stage: tripStage) {
            // 「いつ」の1行は、月ごとの数を数えている間は出さない（数え終えると札に替わり、下の中身が押し下がるため）
            let counting = visitMonthsKey != nil && visitMonths?.key != visitMonthsKey
            PhotoTripSection(destination: destination,
                             when: counting || whenLine?.spotId != tripSpot?.spotId ? nil : whenLine?.line,
                             months: visitMonths?.key == visitMonthsKey ? visitMonths?.summary : nil)
                // **写真ごとに作り直す。** 送った先の写真に、前の写真で選んだ月や開きかけの画面を持ち越さない
                .id(shown.id)
                // 月ごとの数は、スポット・写真の一覧・結びの表・ブロックが替わったときだけ数え直す（描くたびに数えない）
                .task(id: visitMonthsKey) { await countVisitMonths() }
                // 「いつ」（次のゴールデンアワー）は日の出と日の入りを4日ぶん求めるので、スポットが替わったときだけ求める
                .task(id: tripSpot?.spotId) {
                    guard let spot = tripSpot else { whenLine = nil; return }
                    whenLine = (spot.spotId, PhotoTrip.whenLine(spot: spot, now: Date()))
                }
        }
    }

    /// 「いつ行くといいか」の数え直しの鍵（`VisitMonths`・2026-12-14 板 頁23 案1）。台帳のスポットで、
    /// 写真の一覧と結びの表を読み終えたときだけ
    private var visitMonthsKey: String? {
        guard let spot = tripSpot, let photos = tripStage.loaded?.photos, photoLinks != nil else { return nil }
        return "\(spot.spotId)|\(photos.count)|\(hidden.revision)"
    }

    /// みんなの写真（このスポットに結ばれた公開の写真）を撮った月ごとに数える。足りなければ nil（札を出さない）。
    /// 公開の写真を全部なめるので、主スレッドの外で数える（2026-12-14・札 #899 の軽量化と同じ形）
    private func countVisitMonths() async {
        guard let key = visitMonthsKey, let spot = tripSpot, let photos = tripStage.loaded?.photos,
              let links = photoLinks else { return }
        guard let (y, m, d) = TakenDay.ymd(TripPlanText.ymd(pickedIn: .current, Date())) else { return }
        let spotId = spot.spotId
        let snapshot = hidden.snapshot
        let summary = await OffMain.run {
            VisitMonths.summary(of: snapshot.visible(SpotPhotoLinks.photos(photos, linkedTo: spotId, links: links)),
                                today: (y, m, d))
        }
        guard !Task.isCancelled else { return }
        visitMonths = (key, summary)
    }

    /// 撮影地のリンクの字。
    /// `spokenAsPlace`: 観光スポットの行と1行にまとめたとき。「撮影地の詳細」の添え書きが無くなるので、
    /// 読み上げで「撮影地: 金閣寺」と言う（隣の「観光スポット: 金閣寺」と聞き分けられるように・2026-11-23 判断）
    private func placeLabel(_ location: String, spotSuffix: Bool, spokenAsPlace: Bool = false) -> some View {
        // 観光スポットを右に寄せた行では、右の「›」と紛れるので、こちらには付けない
        placeLinkLabel(symbol: "mappin", chevron: !spokenAsPlace) {
            // 画面に出す形（郵便番号・国を落とす・`LocationMatch.display`）。行き先は元の文字で引く。
            // 題の代わりに撮影地をもう出している写真では、同じ名前をくり返さない
            (PhotoTitle.standIn(shown) == nil ? placeName(LocationMatch.display(location))
                                              : placeName(L("この撮影地の写真", "Photos from here")))
                .accessibilityLabel(PhotoTrip.placeSpokenName(LocationMatch.display(location), joined: spokenAsPlace))
                .lineLimit(nameLines)
            if spotSuffix {
                Text(Labels.Common.placeDetails)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
            }
        }
        .viewTypeBoundary()
        // 1行にまとめたときは、残りの幅を取って「観光スポット ›」を右端へ寄せる
        .frame(maxWidth: spokenAsPlace ? .infinity : nil, alignment: .leading)
    }

    private func placeName(_ name: String) -> Text {
        Text(name).fontWeight(.medium).foregroundStyle(WebTheme.foreground)
    }

    /// 題の下の行（撮影地、観光スポット、この近くの観光スポット）の見た目（2026-12-23 判断、札 #1055・案の画面の写真の詳細）:
    /// 印 16、字 13、名前は白、添え書きは text-2。黒地に移ったので、写真の上で要った下線と影は外した。
    /// 当たりは 44、並びの上では 36 に詰める
    private func placeLinkLabel<Words: View>(symbol: String?, chevron: Bool,
                                             @ViewBuilder words: () -> Words) -> some View {
        HStack(spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .jpSystemFont(16, relativeTo: .footnote)
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityHidden(true)
            }
            words().lineLimit(nameLines)
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
        }
        .font(JPFont.footnote)
        .frame(minHeight: WebTheme.minTapTarget, alignment: .leading)
        .contentShape(Rectangle())
        .padding(.vertical, -JPSpace.xxs)
    }

    /// 説明（v2 の板 PhotoDetail: 本文 15・行送り 1.8・黒地の灰 `text2`）。段落の間は 12
    private var paragraphs: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            ForEach(Array(shown.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(JPFont.body)
                    // 行送り 1.8（15pt の字に 12pt を足す≒ 1.8em）
                    .lineSpacing(Self.paragraphLineSpacing)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 作者の行（`PhotoAuthorRow`・2026-12-11 札 #875 の 2 で `AuthorMessageButton.swift` へ分けた）。
    /// フォローのボタンは状態（ログインの続き・外す確認）を持つのでこの画面に残し、行へ渡す
    @ViewBuilder
    private var authorRow: some View {
        if let ownerId {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                PhotoAuthorRow(
                    ownerId: ownerId, owner: model.owner, photoDisplayName: shown.displayName,
                    me: auth.userId,
                    showsFollow: PhotoDetailRules.showsFollow(isMine: isMine, signedIn: auth.userId != nil,
                                                              signInResolving: auth.isResolving,
                                                              isFollowing: isFollowing, lookupFailed: followLookupFailed,
                                                              ownerBlocked: hidden.blockedUserIds.contains(ownerId)),
                    showsMessage: AuthorMessage.shows(postPreview: postPreview, viewerId: auth.userId, ownerId: ownerId,
                                                      isMine: isMine, isFollowing: isFollowing,
                                                      blocked: hidden.blockedUserIds),
                    draft: AuthorMessage.draft(photoId: shown.id, ownerId: ownerId, title: shown.displayTitle,
                                               location: shown.location, imageURL: shown.gridImageURL,
                                               canQuote: canSendPhoto),
                    backToConversation: messageBack(ownerId)) {
                    // 取れなかった回も「フォロー」で出す（押されたら取り直してから送る）
                    followButton(ownerId, following: isFollowing ?? false).viewTypeBoundary()
                }
                .viewTypeBoundary()
                if let followError {
                    JPFailureLine(message: followError, identifier: "photo.followError").viewTypeBoundary()
                }
            }
        }
    }

    /// 会話から開いた写真で、作者がその会話の相手なら「メッセージ」で来た会話へ戻る（`DMStart.messageAction`）。それ以外は nil
    private func messageBack(_ ownerId: String) -> (() -> Void)? {
        guard DMStart.messageAction(fromConversation: AuthorMessage.isConversationPeer(fromConversationPeer, ownerId: ownerId))
                == .backToConversation else { return nil }
        return { dismiss() }
    }

    /// 撮影地の行数。大きな文字では2行まで（`LargeTextLayout`）
    private var nameLines: Int { LargeTextLayout.nameLines(isAccessibilitySize: placeTypeSize.isAccessibilitySize) }

    private func followButton(_ userId: String, following isFollowing: Bool) -> some View {
        Button {
            // ログインしていなければ登録の側で開き、ログインできたらフォローまで済ませる（2026-11-16 判断 A4）
            if auth.userId == nil {
                signInOpen = SignInPrompt.direct(signUpReason: SignInPrompt.followSignUp, followUp: .follow(userId: userId),
                                                 userId: auth.userId, isResolving: auth.isResolving)
                return
            }
            // 外すときだけ確認を挟む（`unfollowConfirmation`）
            if isFollowing { showUnfollowConfirm = true } else { Task { await toggleFollow(userId, follow: true) } }
        } label: {
            // 人の頁と同じ形・同じ言葉（`FollowPill`・2026-12-11 owner の答え）。外すときは確認が出るので下向きの印
            FollowPill(title: isFollowing ? L("フォロー中", "Following") : L("フォローする", "Follow"),
                       isFollowing: isFollowing, confirmsUnfollow: true)
        }
        .buttonStyle(.plain)
        .disabled(isFollowWorking)
        .opacity(isFollowWorking ? 0.6 : 1)  // 人のページと同じ薄さ
        // UI テストが押す所（ログインしていなくても出る・2026-11-16 A4）
        .accessibilityIdentifier("photo.follow")
        .unfollowConfirmation(isPresented: $showUnfollowConfirm) {
            // **向きは押した時点で決める**（人のページと同じ）。確認が出ている間に取り直しが
            // 走って姿が変わっても、「外す」を選んだのに follow を送らない
            Task { await toggleFollow(userId, follow: false) }
        }
    }

    /// 通報のシートの上に出す、この写真の札（題・小さい画像・「名前 · @ユーザー名」）
    private var reportSubject: ReportSheet.Subject {
        let name = AuthorName.shown(profile: model.owner, photoDisplayName: shown.displayName)
        let handle = model.owner?.username.flatMap { $0.isEmpty ? nil : "@\($0)" }
        let byline = [name, handle ?? ""].filter { !$0.isEmpty }.joined(separator: PhotoMetaLine.separator)
        return ReportSheet.Subject(title: shown.displayTitle, imageURL: shown.gridImageURL,
                                   byline: byline.isEmpty ? nil : byline)
    }

    /// 知らせを消す。**操作を押した時点で両方消す**＝画面には最後に起きた操作の知らせだけが出る。
    /// 片方だけ消すと、消えずに残るもう片方が新しい知らせを隠すか、成功の直後に古い失敗が出てくる
    private func clearNotices() {
        actionError = nil
        followError = nil
        model.errorMessage = nil
        model.commentErrors = [:]
        // 成功の知らせ（ブロックしました）も同じ扱い——古いものを新しい失敗の後に残さない
        actionNotice = nil
    }

    /// **返ってきた状態を使う。** 自分で反転すると、失敗した回に
    /// 画面だけフォロー中になる
    /// - Parameter follow: 押したボタンの向き（フォローしたいか）
    private func toggleFollow(_ userId: String, follow wantsFollow: Bool) async {
        guard !isFollowWorking else { return }
        isFollowWorking = true
        defer { isFollowWorking = false }
        // 前の回の知らせを残さない（押し直して通ったのに赤字が残る）
        clearNotices()
        // **分からないままフォローを送らない。** 一覧が取れなかった回は、ここで取り直して
        // から決める——既にフォロー中なら送らずに姿だけ直す（二重に送らない）。
        // 外す方は取り直さない（外すのは何度送っても同じ）
        if isFollowing == nil && wantsFollow {
            guard followLookupFailed else { return }
            let ids: Set<String>
            do {
                ids = Set(try await environment.social.myFollowingIds())
            } catch is CancellationError {
                return
            } catch {
                // 待つ間に別の人の写真へ送っていたら、今の人に前の人の失敗を出さない
                guard ownerId == userId else { return }
                followError = L("フォローの状態を確かめられませんでした", "Couldn't check follow status")
                return
            }
            // **待つ間に別の人の写真へ送ったら書かない**（前の人の状態が次の人のボタンに出る）
            guard ownerId == userId else { return }
            followLookupFailed = false
            if ids.contains(userId) {
                isFollowing = true
                return
            }
            isFollowing = false
        }
        // **失敗は黙らない**（圏外で押して何も起きないと、押せていないのか分からない）。
        // 知らせは押したボタンの下（`followError`）に出す
        do {
            let result = wantsFollow
                ? try await environment.social.follow(userId: userId)
                : try await environment.social.unfollow(userId: userId)
            // 待つ間に別の人の写真へ送ったら書かない
            guard ownerId == userId else { return }
            isFollowing = result.following
        } catch is CancellationError {
            return
        } catch {
            // 待つ間に別の人の写真へ送っていたら、今の人に前の人の失敗を出さない
            guard ownerId == userId else { return }
            followError = FollowFailure.message(error, wanted: wantsFollow)
        }
    }

    // MARK: - 操作

    /// 過去の投稿を SNS に載せる。写真の本体を読み、投稿したときと同じ文を作って共有の画面へ。
    /// 渡すのは共有カード（`SignatureShareCardRenderer` が画素から描き直した画像）
    private func prepareThreads() async {
        // **押した時点の写真を掴んでおく。** 読み込み（最大15秒）の間に束を送ると `shown` が
        // 替わり、1枚目の画像に2枚目の題とリンクが付いた（87525da9 のレビュー）
        let target = shown
        // 人の写真の画像（共有カード）は書き出さない（2026-11-12・#577・`PhotoDetailRules.showsSocialCard`）
        guard !preparingThreads, let url = target.detailImageURL,
              PhotoDetailRules.showsSocialCard(ownerId: PhotoOwnership.ownerId(of: target), me: auth.userId,
                                               shareable: CollectionScreen.isShareable(target)) else { return }
        // 日常は一覧に無いので、8文字の短いリンクでは開けない。長い方にする
        let link = (target.isDaily ? nil : PhotoLink.shortURL(photoId: target.id)) ?? shareURL(for: current)
        preparingThreads = true
        // 読んでいる間を見せる（メニューが閉じて数秒何も起きないと、押し直しを誘う）
        actionNotice = L("写真を読み込んでいます…", "Loading the photo…")
        defer { preparingThreads = false }
        actionError = nil
        // 🔴 **画素だけに書き出し直してから渡す。** `src` は原本で、Web から上げた原本は GPS 入りのまま
        // （`photo-gallery/app/user/upload/page.tsx`）。共有カードに描き直して渡す（原本のまま渡さない）
        guard let raw = await TripBookCardRenderer.coverData(url) else {
            actionNotice = nil
            actionError = L("写真を読み込めませんでした。通信を確かめてください",
                            "Couldn't load the photo. Check your connection.")
            return
        }
        // 読めたが画像として書き出せない（壊れた画像・ホテルの Wi-Fi のログイン画面が HTML を返した等）
        let credit = SignatureShareCardRenderer.Credit(
            name: AuthorName.shown(profile: model.owner, photoDisplayName: target.displayName),
            username: model.owner?.username,
            // SNSカードには検索用の生住所を渡さず、表示向けに短縮した地名だけを渡す。
            location: LocationMatch.shareCardDisplay(target.location),
            // SNS用の地図とピンは約50km単位に丸めた概略位置を使う。
            // 原座標やEXIFのGPSは共有画像へ渡さない。
            coords: SignatureShareCardRenderer.approximateShareCoordinate(target.coords),
            camera: target.exif?.camera,
            lens: target.exif?.lens,
            exposure: target.exif?.exposure,
            aperture: target.exif?.aperture,
            iso: target.exif?.iso,
            verified: model.owner?.showsVerifiedMark ?? false,
            proStyle: model.owner?.shownProMark,
            early: model.owner?.showsEarlyMark ?? false,
            badge: model.owner?.shownBadge,
            // 撮影地は「大きい単位／（小さい単位）」の2行（2026-11-04 owner）
            place: LocationMatch.shareCardPlace(target.location),
            // 日付を描く型（写真の色・雑誌）の撮った日。分からなければ日付を出さない
            takenDay: TripBook.hasTakenDay(target) ? TripBook.day(of: target) : nil,
            // 雑誌の型の題と Vol. の番号を数える写真（2026-11-18）
            title: target.shareTitle,
            photoId: target.id)
        actionNotice = nil
        signatureBundle = SignatureBundle(
            photoData: raw,
            credit: credit,
            text: ThreadsShare.text(title: target.displayTitle,
                                    description: target.paragraphs.joined(separator: "\n"),
                                    location: LocationMatch.shareCardDisplay(target.location),
                                    url: link),
            avatarURL: model.owner?.avatarURL(cacheBust: UUID().uuidString),
            story: TravelStory.Source(lead: url,
                                     film: TravelStory.filmPicks(target: target, group: heroLineup.photos)
                                        .compactMap(\.detailImageURL),
                                     facts: TravelStory.facts(of: target, name: AuthorName.shown(
                                        profile: model.owner, photoDisplayName: target.displayName))))
    }

    /// 知らせから来たコメントへ送り、**そのコメントへの返信を書ける状態で開く**（`PhotoDetailRules.commentToFocus`・
    /// `replyTargetOnArrival`）。2026-11-18 判断（案 B4、owner 採用）: 前は送ったあと2秒だけ地を白くしていたが、
    /// 光らせるのはやめ、「〇〇さんに返信中 ×」を付けてキーボードを出す（「返信」を押したときと同じ仕組み）。
    /// 返せないコメント（ログアウト中・受け付けない写真・退会した人）は送るだけ。
    /// 送る位置は画面の上から 3 割（`arrivalAnchor`）。返信の欄を開いたときは、そのあとキーボードと入力欄の帯より上に
    /// 留める（`ArrivalCommentPin`・実際の位置で比べる。数は UI テスト `testCommentNoticeOpensReply` が確かめる）
    private func focusComment(_ loadedIds: [String], proxy: ScrollViewProxy) {
        let shown = dropped.comments(model.comments)
        guard let decision = PhotoDetailRules.commentToFocus(focusCommentId, done: commentFocusDone,
                                                       showingFirstPhoto: current.id == photo.id,
                                                       loaded: shown.map(\.id),
                                                       finishedLoading: !loadedIds.isEmpty || model.commentsUnavailable)
        else { return }
        commentFocusDone = true
        guard let id = decision else { return }
        withAnimation { proxy.scrollTo(PhotoDetailRules.commentAnchor(id), anchor: PhotoDetailRules.arrivalAnchor) }
        // 事実取りの印（`PreviewSession.arrivalScrollOnly`・UI テストだけ）: 送るだけで止める
        if PreviewSession.arrivalScrollOnly { return }
        if let target = PhotoDetailRules.replyTargetOnArrival(id, comments: shown, viewerId: auth.userId,
                                                              acceptsComments: acceptsReactions) {
            // 別の人への返信を書きかけていたら、その相手のまま（書いた文を違う人へ送らない・2026-12-21）
            if model.replyingTo == nil { model.replyingTo = target }
            commentFieldFocused = true
            arrivalPinId = id
            arrivalPin.start()
        }
    }

    /// 送るシート。**送る相手の段は DM の担当の部品をそのまま使う**（`DMPeopleFacesRow`・`DMPhotoSend`・枝
    /// `claude/dm-redesign`。シートの側で写しを作らない）。顔が無い（フォローしていない・読めない・送れない写真）なら段ごと出さない
    @ViewBuilder
    private var sendSheet: some View {
        let actions = SendSheetLayout.photoActions(url: shareURL(for: current), canShareToStory: canShareToStory,
                                                   story: { Task { await prepareStory() } })
        switch SendSheetLayout.peopleRow(loaded: sendFacesLoaded, people: sendFaces, canSend: canSendPhoto) {
        case .none:
            SendSheet(actions: actions)
        case .placeholder:
            SendSheet(actions: actions, people: { SendSheetFacesPlaceholder() })
        case .faces(let faces):
            SendSheet(actions: actions, people: { sendFacesRow(faces) })
        }
    }

    /// 送る相手の段（DM の担当の顔の列そのもの）
    private func sendFacesRow(_ faces: [FollowUser]) -> some View {
        DMPeopleFacesRow(people: faces) { user in
            Task { await sendPhoto(to: user) }
        }
        .disabled(sendingPhotoTo != nil)
    }

    /// 送るシートを**すぐ開き**、送る相手の顔はそのあと読む（読んでいる間は段の場所を取っておく・
    /// `SendSheetLayout.peopleRow`）。読むのはこの画面で1回だけ。読めなければ段を出さない
    private func openSendSheet() async {
        showSendSheet = true
        guard !sendFacesLoaded, !sendFacesLoading, canSendPhoto, let me = auth.userId else { return }
        sendFacesLoading = true
        defer { sendFacesLoading = false }
        let fetched = try? await environment.social.following(userId: me)
        guard auth.userId == me else { return }
        // 読めなかった回は「読んだ」にしない。次にシートを開いたとき読み直す（2026-12-12: 一度失敗すると
        // この画面の間ずっと顔の段が出なかった）
        guard let fetched else { return }
        sendFaces = DMStart.candidates(fetched.users, me: me, blocked: hidden.blockedUserIds)
        sendFacesLoaded = true
    }

    /// 顔を押したら、その人へ写真を DM で1通送る（札 #541 の ③・`DMPhotoSend`）。送れたらシートを閉じて知らせる。
    /// 承認前の相手などで断られたらサーバーの言葉（`DMText.refusal`）を出す
    private func sendPhoto(to user: FollowUser) async {
        guard sendingPhotoTo == nil else { return }
        let photoId = current.id
        sendingPhotoTo = user.id
        defer { sendingPhotoTo = nil }
        do {
            let key = sendKeys.key(for: .direct(itemId: photoId, peerId: user.id))
            try await DMPhotoSend.send(service: environment.dm, me: auth.userId, peerId: user.id, photoId: photoId,
                                       clientId: key)
            sendKeys.sent(.direct(itemId: photoId, peerId: user.id))
            showSendSheet = false
            toasts.show(SendSheetLayout.sentLabel(user.displayName))
        } catch {
            toasts.show((error as? LocalizedError)?.errorDescription
                        ?? L("送れませんでした", "Couldn't send"), kind: .failure)
        }
    }

    /// DM で写真を送れるか（札 #541 の ③）。**ログイン中で、全体に公開した写真**。人の写真でも送れる
    /// （DM の札は持ち主の写真へ人を連れて行くだけ・画像のファイルは渡さない）
    private var canSendPhoto: Bool {
        auth.userId != nil && acceptsReactions && CollectionScreen.isShareable(shown)
    }

    /// 「ストーリーに載せる」を出すか（札 #541 の ①）。**自分の、全体に公開した写真だけ**
    /// （2026-11-12 判断・#577・`SendSheetLayout.canShareToStory`。サーバーも人の写真は 403 で断る）
    private var canShareToStory: Bool {
        SendSheetLayout.canShareToStory(ownerId: PhotoOwnership.ownerId(of: shown), me: auth.userId,
                                        canSendPhoto: canSendPhoto)
    }

    /// 写真を札にしたストーリーの絵を作り、作る画面を開く（札 #541 の ①）。
    /// 写真の本体と持ち主の顔を読み、`SharedPhotoStoryCard` が 1080×1920 に描く（位置・EXIF は持たない）
    private func prepareStory() async {
        // **押した時点の写真を掴む**（読み込みの間に束を送っても、押した1枚を紹介する・`prepareThreads` と同じ）
        let target = shown
        // 人の写真の絵は作らない（2026-11-12・#577。ボタンは出さないが、押した後に束を送った回も断る）
        guard !preparingStory, let url = target.detailImageURL,
              SendSheetLayout.canShareToStory(ownerId: PhotoOwnership.ownerId(of: target), me: auth.userId,
                                              canSendPhoto: canSendPhoto) else { return }
        // 送るシートが閉じきる前に作る画面を重ねない（iOS が取りこぼす）。読み込みと並べて待つ
        let started = Date()
        preparingStory = true
        defer { preparingStory = false }
        actionError = nil
        actionNotice = L("写真を読み込んでいます…", "Loading the photo…")
        // 顔は持ち主のものを読む（持ち主を読み終えていなければ写真の持ち主の id から）
        let avatarURL = model.owner?.avatarURL(cacheBust: nil)
            ?? target.userId.flatMap { UserProfile.profileAssetURL(userId: $0, suffix: nil, cacheBust: nil) }
        async let photoData = TripBookCardRenderer.coverData(url)
        async let avatarData: Data? = Self.optionalData(avatarURL)
        guard let raw = await photoData else {
            actionNotice = nil
            actionError = L("写真を読み込めませんでした。通信を確かめてください",
                            "Couldn't load the photo. Check your connection.")
            return
        }
        let face = await avatarData
        let handle = SharedPhotoStoryCard.handleLine(
            username: model.owner?.username,
            displayName: AuthorName.shown(profile: model.owner, photoDisplayName: target.displayName))
        let title = SharedPhotoStoryCard.titleLine(title: target.shareTitle,
                                                   location: LocationMatch.shareCardDisplay(target.location))
        let card = await Task.detached(priority: .userInitiated) {
            SharedPhotoStoryCard.render(photo: raw, avatar: face, handle: handle, title: title)
        }.value
        actionNotice = nil
        guard let card else {
            actionError = L("写真を読み込めませんでした", "Couldn't load the photo")
            return
        }
        let wait = SendSheetLayout.closeDelay - Date().timeIntervalSince(started)
        if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        storySeed = StoryShareSeed(photoId: target.id, cardData: card)
    }

    /// URL があれば読む（無ければ nil・`async let` で並べて読むため）
    private static func optionalData(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        return await TripBookCardRenderer.coverData(url)
    }

    private var menu: some View {
        Menu {
            // **共有するのは画像ではなくページ。** 生の画像を送ると、
            // 受け取った人に題も説明も撮影地も出ない。
            // モック6 の SNS 別ボタン（Instagram・X・LINE…）は作らない
            // ——各社の URL スキームを `LSApplicationQueriesSchemes` に
            // 登録し、入っていないアプリの分を隠す仕掛けが要る。標準の
            // 共有シートなら入っているアプリだけが並ぶ
            // 2026-11-11（札 #541）: メニューの「共有」も同じ「送る」シートへ（行き先を割らない）
            if shareURL(for: current) != nil {
                Button { Task { await openSendSheet() } } label: { Label(Labels.Common.share, systemImage: "square.and.arrow.up") }
            }
            if isMine {
                // **Menu の中に NavigationLink を置かない。** メニューの中身は
                // ナビゲーションの外側に出るので押しても進まない。シートで出す
                Button { showEdit = true } label: {
                    Label(L("編集", "Edit"), systemImage: "pencil")
                }
                // 撮影の試験が「写真を編集」へ入る目印（`ScreenshotTests`）
                .accessibilityIdentifier("photo.edit")
                // 旅と日常の入れ替え（2026-12-31 owner・`DailyMove`）。口の無いサーバーでは出さない
                if DailyAvailability.shared.isAvailable {
                    Button { Task { await moveKind() } } label: {
                        Label(DailyMove.menuTitle(toDaily: !shown.isDaily), systemImage: DailyMove.menuSymbol)
                    }
                    .disabled(moving)
                    .accessibilityIdentifier("photo.move")
                }
                // 2026-11-12（説明なしで分かる 項目9）: マイページの写真の長押しだけだったピン留めを ⋯ にも置く。
                // 今の一覧が分かるまで（写真の主のプロフィールを読む前）は出さない——留まっているかを取り違えない
                if let pinnedIds = myPinnedIds {
                    let pinned = pinnedIds.contains(current.id)
                    Button { Task { await setPinnedHere(!pinned) } } label: {
                        Label(ProfilePinMenu.title(pinned: pinned),
                              systemImage: pinned ? "pin.slash" : "pin")
                    }
                    .disabled(pinning)
                    .accessibilityIdentifier("photo.pin")
                }
                // **自分の、全体に公開した写真だけ**（`ThreadsShare`・絞った写真を外の SNS に流さない。
                // 人の写真の画像を自分の SNS に載せる口も作らない・`PhotoDetailRules.showsSocialCard`）
                // カードは旅の題と撮影地で組むので、日常の写真では出さない
                if !shown.isDaily, PhotoDetailRules.showsSocialCard(ownerId: ownerId, me: auth.userId,
                                                    shareable: CollectionScreen.isShareable(shown)) {
                    Button { Task { await prepareThreads() } } label: {
                        Label(ShareCardWording.title, systemImage: "square.and.arrow.up.on.square")
                    }
                    .disabled(preparingThreads)
                    // 旅をストーリーに（第9章）は**この1行の中**（開いた画面の「投稿 | ストーリー」・
                    // 2026-11-12 秘書室の判断。⋯ の行を増やさない）
                    .accessibilityIdentifier("photo.socialShare")
                }
                Button(role: .destructive) { showDeleteConfirm = true } label: {
                    Label(Labels.Common.delete, systemImage: "trash")
                }
                // 消している間はもう一度押させない（`deletePhoto` も先頭で断る）
                .disabled(model.deletingPhotoIds.contains(current.id))
            } else {
                // **通報とブロックは1タップで届くところに置く**（審査で見られる）
                Button {
                    ownerBlockedWhenReporting = ownerId.map(hidden.blockedUserIds.contains) ?? false
                    showReport = true
                } label: {
                    Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol)
                }
                if let ownerId {
                    // **押したらまず確かめる**（ほかの3か所と同じ部品・2026-10-11）。
                    // ここだけ確認が無く、メニューの押し間違い1回でブロックされていた
                    Button(role: .destructive) {
                        ownerPendingBlock = ownerId
                    } label: {
                        Label(L("この人をブロック", "Block this person"), systemImage: "hand.raised")
                    }
                }
            }
        } label: {
            // 板 02: 写真の上のガラスの丸（44pt）に点3つ。**iOS 26 はバーの
            // ボタンを自分でガラスにする**ので、丸を重ねるのはそれより前だけ
            menuIcon
                .accessibilityLabel(L("この写真の操作", "More actions"))
        }
        .accessibilityIdentifier("photo.menu")
    }

    /// 自分のプロフィールのピン留めの一覧。**写真の主のプロフィールが自分のものとして読めたときだけ**
    /// （読む前・別の人のプロフィールなら nil＝⋯ に行を出さない）
    private var myPinnedIds: [String]? {
        if let pinnedAfterChange { return pinnedAfterChange }
        guard let owner = model.owner, let me = auth.userId, owner.userId == me else { return nil }
        return owner.pinnedPhotoIds ?? []
    }

    /// ⋯ から旅と日常を入れ替える。まとめて出した投稿は全部の写真（読めていなければ、読んでから）
    private func moveKind() async {
        guard !moving, isMine else { return }
        moving = true
        defer { moving = false }
        let item = shown
        var targets = [item]
        if PhotoGroups.isGrouped(item) {
            if ownPost == nil { await loadPost() }
            guard let ownPost else {
                toasts.show(DailyMove.failed(left: 1, total: 1, toDaily: !item.isDaily), kind: .failure)
                return
            }
            targets = ownPost
        }
        await DailyMove.shared.run(targets, toDaily: !item.isDaily, ledger: environment.gallery.edits, toasts: toasts,
                                   send: environment.photos.sendPatch)
        // 旅に戻した写真の題と撮影地は、サーバーだけが持っている
        if item.isDaily {
            editedIds.formUnion(targets.map(\.id))
            await reloadPhoto()
        }
    }

    /// 移した姿（「元に戻す」も）をこの画面に出す
    private func landMove() {
        edits[current.id] = shown
        edits = edits.mapValues { DailyMove.shared.applied(to: [$0])[0] }
        ownPost = ownPost.map { DailyMove.shared.applied(to: $0) }
    }

    /// ⋯ からピン留めを変える（マイページの長押しと同じ口 `ProfileService.setPinned`）。
    /// **画面を先に動かさない**——3枚の上限はサーバーが持つ（`MyPageViewModel.setPinned` と同じ考え）。
    /// 変えたらマイページへ知らせる（`AuthStore.noteProfileChanged` → `reloadProfile` が並びを直す）
    private func setPinnedHere(_ pin: Bool) async {
        guard !pinning, auth.userId != nil else { return }
        pinning = true
        defer { pinning = false }
        let photoId = current.id
        do {
            pinnedAfterChange = try await environment.profiles.setPinned(photoId: photoId, pinned: pin)
            actionError = nil
            actionNotice = ProfilePinMenu.done(pinned: pin)
            auth.noteProfileChanged()
        } catch {
            // 上限（409）はサーバーの「ピン留めは3枚までです」をそのまま出す
            actionNotice = nil
            actionError = (error as? LocalizedError)?.errorDescription
                ?? L("ピン留めを変えられませんでした", "Couldn't change the pin")
        }
    }

    @ViewBuilder
    private var menuIcon: some View {
        let dots = Image(systemName: "ellipsis")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Color.white)
            .frame(width: 44, height: 44)
        if #available(iOS 26, *) {
            dots
        } else {
            dots.jpGlass(in: Circle())
        }
    }

    /// 大きく見る画面でのダブルタップ。**いま見ている写真に**付ける。
    ///
    /// この画面の1枚なら下のハートと同じ道（数と状態を画面にも出す）。
    /// 隣の写真なら、その写真に直接送る——**解除はしない**ので `like` だけ
    private func likeFromViewer(_ shown: Photo) async {
        if shown.id == current.id {
            // 🔴 **ダブルタップは付けるだけ。** いいね済みの1枚で下のハートと同じ
            // 入れ替えを通すと、ダブルタップで外れていた（隣の写真は `like` だけ）。
            // `model.liked` が今の1枚のものになってから見る（払った直後は前の1枚）
            guard model.photoId == current.id, !model.liked else { return }
            // 下のハートと同じく、端末の控えとホームの数にも渡す
            await toggleLikeHereFromViewer()
            return
        }
        // **送っている印は画面をまたいで1つ**（`LikeCountStore.beginSending`）。
        // ダブルタップの直後にハートを押す・ホームで送っている写真をここで叩くと、
        // 2本目が1本目の答えの前に逆向きを送り、画面とサーバーが食い違う
        guard likeCounts.beginSending(shown.id) else { return }
        defer { likeCounts.endSending(shown.id) }
        // 先に灯す（押した手応えを待たせない）。届かなければ**押す前に**戻す
        // ——元からいいね済みの写真を「外した」扱いにしない
        let wasLiked = favorites.contains(shown.id)
        // 答えは押した人の控えにだけ書く（待っている間に人が替わったら書かない）
        let owner = favorites.owner
        favorites.set(shown.id, favorite: true)
        do {
            let result = try await environment.social.like(photoId: shown.id)
            favorites.set(shown.id, favorite: result.liked, for: owner)
            // 押した回の答えだけを渡す（`LikeCountStore` の注記）
            likeCounts.recordAnswer(shown.id, count: result.likes)
        } catch {
            favorites.set(shown.id, favorite: LiveLikes.likedAfterFailedDoubleTap(wasLiked: wasLiked),
                          for: owner)
            // 黙って消さない（先に灯したハートが戻るだけでは、届かなかったと分からない）
            toasts.show(ViewerLike.failureNotice(error), kind: .failure)
        }
    }

    /// 大きく見る画面の下のハート（板 14）。**付け外しの両方**。
    ///
    /// この画面の1枚なら下のハートと同じ道。隣の写真は、先に灯して／消して
    /// から送り、届かなければ元に戻す（ダブルタップと同じ控え方）
    private func toggleLikeFromViewer(_ shown: Photo) async {
        if shown.id == current.id {
            await toggleLikeHereFromViewer()
            return
        }
        guard likeCounts.beginSending(shown.id) else { return }
        defer { likeCounts.endSending(shown.id) }
        let wasLiked = favorites.contains(shown.id)
        let owner = favorites.owner
        favorites.set(shown.id, favorite: !wasLiked)
        do {
            let result = wasLiked
                ? try await environment.social.unlike(photoId: shown.id)
                : try await environment.social.like(photoId: shown.id)
            favorites.set(shown.id, favorite: result.liked, for: owner)
            likeCounts.recordAnswer(shown.id, count: result.likes)
        } catch {
            favorites.set(shown.id, favorite: wasLiked, for: owner)
            toasts.show(ViewerLike.failureNotice(error), kind: .failure)
        }
    }

    /// 大きく見る画面から、**この画面の1枚**のいいねを入れ替える（ダブルタップ・下のハート）。
    ///
    /// 🔴 以前は `toggleLikeHere` をそのまま呼んでいて、下のハートが答えまで白いまま、
    /// 失敗の文は裏の詳細画面にしか出なかった。隣の写真と同じく**先に灯して**
    /// （`viewerPendingLikes`）、届かなければ戻し、全画面の中に知らせを出す
    private func toggleLikeHereFromViewer() async {
        let id = current.id
        // 送っている間は何もしない（`toggleLikeHere` と同じ門。先に灯さない）。
        // 払った直後で `model` がまだ前の1枚なら、先に灯さない（送られないので）
        guard !likeCounts.isSending(id), model.photoId == id else { return }
        viewerPendingLikes[id] = !model.liked
        // 答えが来たら（来なくても）外す。届いた回は画面の値が答えになっている
        defer { viewerPendingLikes[id] = nil }
        let answer = await toggleLikeHere()
        if answer == nil, let message = model.errorMessage {
            toasts.show(message, kind: .failure)
        }
    }

    /// 今の1枚の数とハートを、ホームと同じ出どころ（`LikeCountStore`・`FavoritesStore`）から入れる。
    /// **数はホームのカードと同じ出どころ**（`LiveLikes.base`）。一覧の数
    /// （`current.likes`）のままだと、ホームで押した直後に開くと古い数が出た。
    /// 開いたとき（`.task`）と、開いた後に答えが届いたとき（`onChange`）に使う
    private func showStoredLike() {
        let stored = likeCounts.entry(for: current.id)
        model.show(photoId: current.id,
                   initialLikes: LiveLikes.base(for: current, stored: stored),
                   liked: favorites.contains(current.id),
                   // 数の無い答えの時刻も渡す（ハートだけ書き換わった答えを、確かめた古い♥に負けさせない）
                   answeredAt: likeCounts.lastAnswer(for: current.id))
    }

    /// 共有するページ。**個別ページが在る写真だけ**（`PhotoLink`）。
    /// 隣の写真も同じ一覧から来ているので、同じ判断で足りる
    private func shareURL(for item: Photo) -> URL? {
        let latest = item.id == current.id ? shown : item
        // 🔴 **公開範囲を絞った写真は配らない（共有を出さない）。** 一覧には
        // `/feed/restricted` の写真も混ざる（`published: true`）が、`photos.json` に
        // 載らず個別ページが建たない。Web は絞った写真を読まないので、ホームの
        // `?photo=` に振り替えても「見つかりませんでした」になる——受け取った人
        // （フォロワー本人も）が開けない。自分のページから開いた自分の写真も同じ
        // 非公開の写真も同じ（Web が読む一覧に載らない）
        guard CollectionScreen.isShareable(latest) else { return nil }
        return PhotoLink.url(photoId: item.id,
                             // 日常は公開の一覧に無いが、ページは開ける（Web が開いたときに読む）
                             isPublished: (fromPublicFeed || latest.isDaily) && latest.published != false)
    }

    /// **押した回の**答えを、ホームのカードと検索の格子にも渡す。
    /// 渡さないと、詳細で押して戻ったときに数が押す前のままになる
    /// （ホームは戻っても一覧を読み直さない）。
    ///
    /// 開いたときに読んだ数は渡さない（`LikeCountStore` の注記）。
    /// 答えが無かった回（失敗・数を返さない答え）も渡さない

    /// 上に出ている1枚のいいね。端末の控えとホームの数にも渡す。
    ///
    /// **押した1枚を先に覚える。** 送っている間に束の隣へ送ると、答えは
    /// 前の1枚のもの——今の1枚の控えに書かない
    /// - Returns: サーバーの答え。送らなかった・届かなかった回は nil
    @discardableResult
    private func toggleLikeHere() async -> PhotoDetailViewModel.LikeAnswer? {
        // 送っている間は押しても何もしないので、知らせも消さない
        // （別の画面で同じ写真を送っている間も同じ・`LikeCountStore.sending`）
        guard !likeCounts.isSending(current.id) else { return nil }
        clearNotices()
        guard acceptsReactions else {
            model.errorMessage = PhotoDetailRules.notice(PhotoDetailRules.privateLikeNotice, for: shown)
            return nil
        }
        // 🔴 **未ログインは「ログインする」を出す**（2026-10-11）。以前は赤字だけで、
        // ログインする手段がその場に無かった（`SignInPrompt`）。確認中は黙る
        guard auth.userId != nil else {
            // 2026-11-16 判断（A4）: 確かめを挟まずに登録の側で開き、ログインできたらいいねまで済ませる
            signInOpen = SignInPrompt.direct(signUpReason: SignInPrompt.likeSignUp, followUp: .like(photoId: current.id),
                                             userId: auth.userId, isResolving: auth.isResolving)
            return nil
        }
        // **届かなかった回は控えに書かない**（押す前のハートのまま）。
        // 答えは**押した1枚に**書く——送っている間に束の隣へ送っても
        let owner = favorites.owner
        // 付けるときだけ、押した瞬間に手応えを返す（答えを待たない・取り消しでは出さない・案1）。
        // `model.liked` が今の1枚の分のときだけ（払った直後は前の1枚の値）
        if model.photoId == current.id, !model.liked { likePops += 1 }
        // **いま出ている1枚を渡す。** 払った直後は `model` がまだ前の1枚を持っている
        let answer = await model.toggleLike(gate: likeCounts, shownId: current.id)
        guard let answer else { return nil }
        favorites.set(answer.photoId, favorite: answer.liked, for: owner)
        // 押した回の答えだけを渡す（`LikeCountStore` の注記）
        likeCounts.recordAnswer(answer.photoId, count: answer.likes)
        return answer
    }

    /// 段の左: いいね・コメント（読む操作）
    @ViewBuilder
    private func readActions(_ proxy: ScrollViewProxy) -> some View {
        // 自分の写真でいいねがあれば、数は別のボタン（押すと「いいねしてくれた人」・案5・`PhotoLikers`）
        let opensLikers = !postPreview && PhotoLikers.opens(isMine: isMine, likes: model.likes)
        HStack(spacing: 0) {
        Button {
            // 端末側のハートも合わせる（圏外でも一覧が出る）
            Task { await toggleLikeHere() }
        } label: {
            // **いちばん押されるボタンがいちばん小さかった。**
            // 既定の字のままで 20pt ほどしか無く、指では狙いにくい
            // **分からない数は出さない**（読み込み前・圏外に「0」と描かない。
            // `actionLabel` は数が nil なら印だけ）
            actionLabel(systemImage: model.liked ? "heart.fill" : "heart",
                        count: opensLikers ? nil : model.likes, pops: likePops)
        }
        .buttonStyle(.plain)
        // 読み上げは「いいね、N」（印の名前と数字を連ねない）
        .accessibilityLabel(L("いいね", "Like"))
        .accessibilityValue(opensLikers ? "" : model.likes.map { "\($0)" } ?? "")
        .accessibilityAddTraits(model.liked ? .isSelected : [])
        // UI テストが名指しで押す（`CriticalFlowTests`・2026-10-22）
        .accessibilityIdentifier("photo.like")
        if opensLikers, let likes = model.likes {
            // 数だけのボタン（板 40j）。ハートのすぐ右（ハートの右の余白 6 のあと、字の間がほぼ同じ 5 に見える）。
            // 当たりは右へだけ広げ、ハートの当たりに重ねない
            Button {
                showLikers = true
            } label: {
                Text("\(likes)")
                    .font(JPFont.body.monospacedDigit())
                    .foregroundStyle(Color.white)
                    .padding(.trailing, 6)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, -1)
            .accessibilityLabel(PhotoLikers.buttonLabel(likes))
            .accessibilityIdentifier("photo.likers")
        }
        }

        // 吹き出しを押すと下のコメントへ送る。**数は取れたときだけ**
        // ——読み込み前・圏外に「0」を出すと「まだ無い」と読まれる。
        // 2026-10-07 判断: 数は見出しと同じ `visibleCommentCount`（ブロックした人の分を引く）。
        // サーバーの総数のままだと、見出しの「コメント（N）」と食い違った
        Button {
            withAnimation { proxy.scrollTo(Self.commentsAnchor, anchor: .top) }
        } label: {
            actionLabel(systemImage: "bubble.right", count: visibleCommentCount)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CommentsHeading.label(commentCount: visibleCommentCount))
    }

    /// 段の右: 保存・共有（手元に残す操作）
    @ViewBuilder
    private var keepActions: some View {
        // **保存**。いいねとは別の入れ物（`saves#<uid>`）。
        //
        // 🔴 以前はいいねの控え（`FavoritesStore`）を共用していたので、
        // 保存を押すとハートが灯り、マイページの「いいねした写真」に
        // **保存しただけの写真が並んで**いた。
        Button {
            Task { await toggleSave() }
        } label: {
            actionLabel(systemImage: savedPhotos.contains(current.id) ? "bookmark.fill" : "bookmark")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("保存", "Save"))
        .accessibilityAddTraits(savedPhotos.contains(current.id) ? .isSelected : [])
        .accessibilityIdentifier("photo.save")

        // **シェア**（配るのは画像ではなくページ）。個別ページが無い写真では
        // 出さない——そのときは3つが両端揃えで並ぶ。
        // 2026-11-11（札 #541）: 行き先はアプリの「送る」シート（ストーリーに載せる・リンクをコピー・
        // ほかのアプリ）。印の場所と形は今のまま。外のアプリへは中の「ほかのアプリ」から
        if shareURL(for: current) != nil {
            Button {
                Task { await openSendSheet() }
            } label: {
                actionLabel(systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Labels.Common.share)
            .accessibilityIdentifier("photo.share")
        }
    }

    private func socialBar(_ proxy: ScrollViewProxy, hero: HeroLineup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // v2 の板 PhotoDetail: 左に いいね・コメント、右に 保存・共有。数は本文 15 の等幅の数字の白。
            // 外に -6 は、各ボタンの横の余白 6pt ぶん（印の端を本文の端に揃える）
            // 大きな文字（アクセシビリティの大きさ）で1行に収まらないときは、
            // 「いいね・コメント」と「保存・共有」の2段に積む（案8・板 P120LargeText。印を切らない）
            // 同じ投稿が2枚以上なら、段の中央にページの点（2026-12-23 判断、札 #1055: 写真の上から移した）。
            // 収まらなければ点を上の行に分ける
            ViewThatFits(in: .horizontal) {
                if hero.photos.count > 1 {
                    HStack(spacing: Self.actionSpacing) {
                        barSide(.leading) { readActions(proxy) }.viewTypeBoundary()
                        pageDots(hero)
                        barSide(.trailing) { keepActions }.viewTypeBoundary()
                    }
                }
                VStack(spacing: 0) {
                    pageDots(hero)
                    HStack(spacing: Self.actionSpacing) {
                        readActions(proxy)
                        // v2: 保存・共有は右に寄せる（読む操作と手元に残す操作を分ける）
                        Spacer(minLength: 0)
                        keepActions
                    }
                    .viewTypeBoundary()
                }
                VStack(alignment: .leading, spacing: 4) {
                    pageDots(hero).frame(maxWidth: .infinity)
                    HStack(spacing: Self.actionSpacing) { readActions(proxy) }.viewTypeBoundary()
                    HStack(spacing: Self.actionSpacing) { keepActions }.viewTypeBoundary()
                }
            }
            .padding(.horizontal, -6)
            // 「いいねしてくれた人」（案5）。**`screenBody` の鎖に足さない**（型検査が時間内に終わらなくなる）
            .sheet(isPresented: $showLikers) { PhotoLikersSheet(photoId: current.id) }
            // 見た人の数は持ち主だけに（2027-01-01 owner）
            if isMine, !postPreview { PhotoViewCountLine(photoId: current.id) }
            // 2026-12-11（札 #875）: 段が写真のすぐ下に来たので、段の下の区切り線は引かない（案の模型どおり。
            // 写真と題の間に段があり、線で切ると題が段から離れて見える）。区切りは下のコメント2件の上の線
            // **いま押した操作の知らせを先に出す。** 前に出た `model.errorMessage`
            // （いいね・コメントの失敗）は消えないので、先に見るとフォローの失敗が隠れる
            if let message = actionError ?? model.errorMessage {
                Text(message).font(.footnote).foregroundStyle(WebTheme.danger)
            } else if let actionNotice {
                Text(actionNotice).font(.footnote).foregroundStyle(WebTheme.muted)
            }
        }
    }

    /// 4つの操作の中身（v2 の板: 24px の白い細い線の印＝SF の `.title2`（約 22pt）の light・
    /// 数は本文 15px の等幅の数字の白・押せる大きさ 44×44 以上）。
    /// **いいねのハートは白のまま**（CLAUDE.md の owner の決まり・写真の上のハートと色を割らない）。
    /// 数は**取れたときだけ**（読み込み前・圏外に「0」を出すと「まだ無い」と読まれる）
    private func actionLabel(systemImage: String, count: Int? = nil, pops: Int = 0) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
                // 文字サイズの設定で伸びる。**線は細め（light）**——既定の太さの白い線は黒地で
                // 鈍く重く見え、安っぽく見えた（2026-10-02 の owner）。写真が主役の画面なので印は控えめに
                .font(.title2.weight(.light))
                // いいねを付けたときだけ、震えて弾み、真鍮の粒が散る（案1・`LikePop`）。ほかの印は `pops` が 0 のまま
                .likePop(pops)
            // **0 は出さない**（「0」が並ぶと空っぽの画面に見える）。分からない数（nil）も出さない
            if let count, count > 0 {
                // **等幅の書体をやめて本文と同じ書体に**（等幅の「0」はコードの字に見えた）。
                // 桁がそろうように数字だけ等幅にする
                Text("\(count)")
                    .font(JPFont.body.monospacedDigit())
            }
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 6)
        .webTappable()
    }

    /// 「この近くで撮られた写真」（板 02）。**座標の無い写真、近くに1枚も
    /// 無い写真では節ごと出さない**——「0枚」の見出しを置かない。
    ///
    /// 拾うのは読み込み済みの公開写真だけ（`NearbyPhotos.around`・通信しない）。
    /// 「地図で見る」はこの写真と近くの写真だけの地図（`MyPhotosMap`）
    @ViewBuilder
    private var nearbySection: some View {
        if !nearby.isEmpty {
            // v2 の板 PhotoDetail: 明朝の見出し（下限の 18）と右の「地図で見る ›」、4列・すき間 2 の格子（外の角 12）
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    Text(L("この近くで撮られた写真", "Taken nearby"))
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    NavigationLink {
                        NearbyMapScreen(opened: shown, nearby: nearby, openedFromPublicFeed: fromPublicFeed)
                    } label: {
                        Text(L("地図で見る ›", "View on map ›"))
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                            .frame(minHeight: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                DetailPhotoGrid(photos: nearby, context: nearby, identifier: "photo.nearby")
            }
        } else if PinchToMap.showsMapLink(hasPlace: shown.coords != nil, nearbyCount: nearby.count) {
            // 近くの写真が無くても、撮影地があれば「地図で見る ›」は出す（つまむと地図の、指を使わない道・
            // 見つけ口。2026-11-12 確かめ役）。見出しの「この近くで撮られた写真」は0枚なので置かない
            HStack {
                Spacer()
                NavigationLink {
                    NearbyMapScreen(opened: shown, nearby: nearby, openedFromPublicFeed: fromPublicFeed)
                } label: {
                    Text(L("地図で見る ›", "View on map ›"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("photo.mapLink")
            }
        }
    }

    /// 画面の下に貼る入力欄（v2 の板 PhotoDetail: 丸い欄 44 と白い丸の送信 44）。**ログイン中だけ**。
    /// v2 で欄の左の自分のアイコンを外した（誰が書くかは自分なので言わなくてよい・欄を広く取る）
    @ViewBuilder
    private var composer: some View {
        if auth.userId != nil, acceptsReactions {
          VStack(alignment: .leading, spacing: JPSpace.xs) {
            // **送れなかったら欄のすぐ上に出す**（2026-10-21 判断）。前は操作の段（欄から遠い上の方）に
            // 出ていて、欄だけ見ている人には黙って失敗したように見えた。書いた文は欄に残っている
            if let failure = model.commentPostError {
                JPFailureLine(message: failure).viewTypeBoundary()
            }
            // **「〇〇さんに返信中」と ×**（札 #541 の ②・案の模型 2-B: 12 の灰・× の当たり 44）。
            // 下の帯は写真の上を流れるので、不透明の text-3 ではなく白 60%（`faint`・板の「写真の上は透過の白」）
            if let target = model.replyingTo {
                HStack(spacing: JPSpace.xs) {
                    Text(CommentThreads.replyingLabel(target))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.faint)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        model.replyingTo = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.faint)
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                            .padding(.vertical, -8)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("返信をやめる", "Cancel reply"))
                    .accessibilityIdentifier("photo.commentReplyCancel")
                }
                .accessibilityIdentifier("photo.commentReplying")
                .viewTypeBoundary()
            }
            // 欄と送信は別の部品（`CommentInputRow`）。1文字ごとに描き直すのはそこだけ（2026-12-13）
            CommentInputRow(
                draft: model.comment,
                focus: $commentFieldFocused,
                isBusy: model.isPosting || model.isReloadingComments,
                onSend: { Task { clearNotices(); await model.postComment() } },
                // `@` で人を呼ぶ（札 #901）
                mentionCandidates: { model.mentionCandidates(query: $0) },
                onPickMention: { model.pickMention($0) },
                onMentionStart: { Task { await model.loadMentionFollowing() } },
                // 欄が空のときの「ひとことの候補」（案6）。自分の写真と返信中には出さない
                isMine: isMine, replying: model.replyingTo != nil
            )
          }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(Color.black.opacity(0.55))
            .background(.ultraThinMaterial)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }
        }
    }

    /// 説明のすぐ下の新しいコメント2件（2026-12-11・札 #875 の 5・`CommentPreview`）。行と「すべて見る」は下の欄へ送る
    private func commentPreview(_ proxy: ScrollViewProxy) -> some View {
        CommentPreviewBlock(
            stage: CommentPreview.stage(acceptsComments: acceptsReactions && !postPreview,
                                        loadedForShown: model.commentsPhotoId == current.id,
                                        unavailable: model.commentsUnavailable,
                                        visible: dropped.comments(model.comments), visibleCount: visibleCommentCount),
            signedIn: auth.userId != nil,
            onOpen: { id in
                withAnimation {
                    if let id {
                        proxy.scrollTo(PhotoDetailRules.commentAnchor(id), anchor: PhotoDetailRules.arrivalAnchor)
                    } else {
                        proxy.scrollTo(Self.commentsAnchor, anchor: .top)
                    }
                }
            },
            onWrite: { commentFieldFocused = true })
    }

    /// 見出しに出すコメントの数。サーバーの総数から、**読めた一覧のうち
    /// ブロックした人の分**を引く（`CommentsHeading.visibleCount`）
    private var visibleCommentCount: Int? {
        CommentsHeading.visibleCount(total: model.commentCount, loaded: model.comments.count,
                                     shown: dropped.comments(model.comments).count)
    }

    /// コメントの節（板には無いが、読んで書く場所なので下に残す）。
    /// 見出しは以前の札と同じ言い方（数は取れたときだけ）
    private var commentsBlock: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            // v2 の板: 「コメント」15 の太字に、数は等幅の数字の text-3（数は合図ではないので灰）。
            // 読み上げは「コメント（N）」のまま
            HStack(spacing: 6) {
                Text(L("コメント", "Comments"))
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.foreground)
                if let count = visibleCommentCount {
                    Text("\(count)")
                        .font(JPFont.body.monospacedDigit())
                        .foregroundStyle(WebTheme.text3)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CommentsHeading.label(commentCount: visibleCommentCount))
            .accessibilityAddTraits(.isHeader)
            if acceptsReactions {
                commentSection.viewTypeBoundary()
                // **コメントの欄（下の帯）はログイン中だけ**なので、未ログインには入口を1行で出す
                // （2026-10-11・何も無いと書けるのかどうかも分からない）
                if SignInPrompt.showsCommentLine(userId: auth.userId, isResolving: auth.isResolving,
                                                 acceptsReactions: acceptsReactions) {
                    commentSignInLine
                }
            } else {
                Text(PhotoDetailRules.notice(PhotoDetailRules.privateCommentNotice, for: shown))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, JPSpace.s)
            }
        }
        .padding(.top, JPSpace.s)
    }

    @ViewBuilder
    private var commentSection: some View {
        // **空かどうかは絞った後の一覧で決める。** すべてブロックした人のコメントだと、
        // 下が空白のまま「まだありません」も出なかった
        let visible = dropped.comments(model.comments)
        if visible.isEmpty {
            // **空の理由を分ける。** 引けなかった回に「まだありません」と
            // 出すと、書いてあるコメントが消えたように見える
            if model.commentsUnavailable {
                // 2026-11-12 判断（第2章「画面の状態とそろえ」）: 節の失敗は**状態の帯**（印・見出し・右に「もう一度」）。
                // 字と系統の枠のボタンだけで、ほかの画面の失敗と形が違った。
                // 詳細には引き下げが無いので、読み直す手段をここに置く。
                // 投稿している間も押せない（`reloadComments` は黙って断る）
                JPStateBand(kind: .partial, title: L("コメントを読み込めませんでした", "Couldn't load comments"),
                            isBusy: model.isReloadingComments || model.isPosting,
                            actionIdentifier: "photoDetail.comments.retry") {
                    Task { await model.reloadComments() }
                }
                .padding(.vertical, 12)
            } else if visibleCommentCount == 0 {
                // v2 の板: 12 の text-3 の1行
                Text(L("まだコメントはありません", "No comments yet"))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, JPSpace.xs)
            } else {
                // 2026-11-12 判断（第2章）: 回る輪ではなく**コメントの形の灰**（顔 32・2 行の字。0.3 秒より早ければ出さない）
                JPLoadingState(kind: .comments)
                    .padding(.vertical, JPSpace.xs)
            }
        }
        VStack(alignment: .leading, spacing: 0) {
            // ブロックした人のコメントは出さない。見出しの数も落とした分を引く
            // （`visibleCommentCount`）。**写しで落とす**（`dropped`）
            //
            // v2 の板 PhotoDetail: 行の上に白 8% の線・上下 12・左に 32 の顔・名前 13 の太字と時刻 12 の text-3・
            // 本文 15 の text-2
            //
            // 返信（札 #541 の ②）は相手のコメントのすぐ下に1段下げ、顔を 24 に（`CommentThreads`・案の模型）
            ForEach(CommentThreads.thread(visible)) { entry in
                let comment = entry.comment
                commentRow(entry)
                .viewTypeBoundary()
                .id(PhotoDetailRules.commentAnchor(comment.id))
                // 知らせから来たコメントだけ、入力欄より上に留める目印を裏に置く（`ArrivalCommentPin`）
                .background {
                    if arrivalPinId == comment.id { ArrivalPinAnchor(pin: arrivalPin) }
                }
                .overlay(alignment: .top) {
                    // 返信の上には線を引かない（相手と1つの会話に見せる）
                    if !entry.isReply {
                        Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                    }
                }
            }
        }
    }

    /// コメントの1行（返信は1段下げて顔を小さく）
    private func commentRow(_ entry: CommentThreads.Entry) -> some View {
        let comment = entry.comment
        return HStack(alignment: .top, spacing: entry.isReply ? JPSpace.xs + 2 : JPSpace.s) {
            commentAvatar(comment, size: entry.isReply ? Self.replyAvatarSize : Self.commentAvatarSize)
            VStack(alignment: .leading, spacing: 2) {
                commentHead(comment).viewTypeBoundary()
                // 本文 15 の text-2（返信は頭に相手の名前を真鍮で・`commentText`）
                commentText(comment)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                    .lineSpacing(Self.commentLineSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // リンクの色は tint で決まることがあるので、真鍮をここでも指す（`DMBubble` と同じ）
                    .tint(WebTheme.accent)
                    // 本文で呼んだ人の名前を押した（札 #901）。受けるのは本文の中のリンクだけ
                    .environment(\.openURL, OpenURLAction { url in
                        guard let uid = CommentMentions.uid(from: url) else { return .discarded }
                        mentionedPerson = .opening(.person(uid), over: mentionedPerson)
                        return .handled
                    })
                commentFoot(comment)
                // いいね、削除の失敗は、押したコメントの下に出す（2026-12-27 判断、札 #1099）
                if let failure = model.commentErrors[comment.id] {
                    JPFailureLine(message: failure, identifier: "photo.commentError").viewTypeBoundary()
                        .padding(.top, JPSpace.xs)
                }
            }
            commentLike(comment)
        }
        .padding(.vertical, entry.isReply ? JPSpace.xs : JPSpace.s)
        // 返信は顔 32 と間 12 のぶん下げる（相手の本文の頭に揃える）
        .padding(.leading, entry.isReply ? Self.commentAvatarSize + JPSpace.s : 0)
    }

    /// コメントの名前・時刻・「削除」・「…」の行
    private func commentHead(_ comment: PhotoComment) -> some View {
        HStack(spacing: 6) {
            // **退会した人にはプロフィールへの導線を出さない**
            if comment.isFromDeletedUser {
                Text(comment.name).font(.footnote.weight(.semibold)).foregroundStyle(WebTheme.text3)
            } else {
                NavigationLink {
                    UserProfileView(userId: comment.uid)
                } label: {
                    // 当たりだけ 44pt（行の高さは字のまま・「削除」と同じ形）
                    Text(comment.name).font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .padding(.top, Self.commentNameTapSlackTop)
                        .padding(.bottom, Self.commentNameTapSlackBottom)
                        .frame(minWidth: 44, alignment: .leading)
                        .contentShape(Rectangle())
                        .padding(.top, -Self.commentNameTapSlackTop)
                        .padding(.bottom, -Self.commentNameTapSlackBottom)
                }
                .buttonStyle(.plain)
            }
            if let age = RelativeTime.ago(comment.t) {
                Text(age)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
            }
            Spacer()
            // **写真の持ち主も消せる。** サーバーは持ち主にも
            // 許している（`comments.ts` の `ownerId !== uid`）のに、
            // アプリは自分が書いたぶんしか出していなかった
            // ——UGC のアプリは「不快な書き込みを持ち主が取り除ける」
            // ことを審査（1.2）で見られる
            if comment.uid == auth.userId || isMine {
                // **押してすぐ消さない**（確かめてから）。読み上げには誰のコメントかを入れる
                // 押せる広さは 44pt（字は本文の最小 12pt）。広げるのはラベルの内側で
                // （ボタンの外に frame を付けても当たりは広がらない）。
                // **行の高さは字のまま**——当たりだけ上下にはみ出させる
                // （44pt の枠で並べると、コメントの行が間延びした）
                Button { commentPendingDelete = comment } label: {
                    Text(Labels.Common.delete)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .padding(.vertical, -Self.commentDeleteTapSlack)
                }
                    .font(.caption)
                    // 読み直している間・消している途中は押せない（`deleteComment` は黙って断る）
                    .disabled(model.isReloadingComments || model.isDeletingComment(comment.id))
                    .accessibilityLabel(L("\(comment.name)さんのコメントを削除",
                                          "Delete comment by \(comment.name)"))
            }
            // **人のコメントには「…」（通報・ブロック）**（2026-10-11）。以前は削除しか無く、
            // コメントを通報する手段も、書いた人をその場でブロックする手段も無かった
            let actions = PhotoDetailRules.commentActions(commentUid: comment.uid, viewerId: auth.userId,
                                                          isMine: isMine,
                                                          deletedUser: comment.isFromDeletedUser)
            if actions.report || actions.block {
                commentMenu(comment, report: actions.report, block: actions.block)
            }
        }
    }

    /// コメントの下の「返信」と「投稿した人がいいね」。どちらも無ければ何も描かない
    @ViewBuilder
    private func commentFoot(_ comment: PhotoComment) -> some View {
        // 「返信」（12・灰・当たり 44・案の模型）。行の高さは字のまま、当たりだけはみ出させる。
        // 写真を投稿した人がいいねしたら、その横に小さく「投稿した人がいいね」（札 #895・案の模型）
        let canReply = CommentThreads.canReply(to: comment, viewerId: auth.userId, acceptsComments: acceptsReactions)
        if canReply || comment.likedByOwner {
            HStack(spacing: 14) {
                if canReply {
                    Button {
                        model.replyingTo = comment
                        commentFieldFocused = true
                    } label: {
                        Text(L("返信", "Reply"))
                            .font(JPFont.caption.weight(.semibold))
                            .foregroundStyle(WebTheme.text3)
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                            .padding(.vertical, -Self.commentDeleteTapSlack)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("\(comment.name)さんに返信", "Reply to \(comment.name)"))
                    .accessibilityIdentifier("photo.commentReply")
                }
                if comment.likedByOwner {
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill").font(.system(size: 10))
                        Text(L("投稿した人がいいね", "Liked by the poster"))
                    }
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("photo.commentOwnerLiked")
                }
            }
        }
    }

    /// コメントのいいね（2026-12-13・札 #895・案の模型）。行の右に、白いハートと数を縦に並べる（当たり 44）。
    /// ハートは白（いいねの色。真鍮は未読や件数の合図）。ログインしていなければ押せないので、数が1以上のときだけ数を出す
    @ViewBuilder
    private func commentLike(_ comment: PhotoComment) -> some View {
        let count = comment.likeCount > 0 ? Text(verbatim: "\(comment.likeCount)") : nil
        if auth.userId != nil {
            Button {
                Task { await model.toggleCommentLike(comment) }
            } label: {
                VStack(spacing: 0) {
                    Image(systemName: comment.likedByMe ? "heart.fill" : "heart")
                        .font(.system(size: 15))
                        .foregroundStyle(comment.likedByMe ? WebTheme.foreground : WebTheme.text3)
                    if let count {
                        count.font(JPFont.mono(12)).foregroundStyle(WebTheme.text3)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, -JPSpace.xs)
            .disabled(model.likingCommentIds.contains(comment.id))
            .accessibilityLabel(comment.likedByMe
                ? L("\(comment.name)さんのコメントのいいねを取り消す", "Unlike comment by \(comment.name)")
                : L("\(comment.name)さんのコメントにいいね", "Like comment by \(comment.name)"))
            .accessibilityValue(L("いいね\(comment.likeCount)件", comment.likeCount == 1 ? "1 like" : "\(comment.likeCount) likes"))
            .accessibilityAddTraits(comment.likedByMe ? .isSelected : [])
            .accessibilityIdentifier("photo.commentLike")
            .viewTypeBoundary()
        } else if let count {
            VStack(spacing: 0) {
                Image(systemName: "heart").font(.system(size: 15))
                count.font(JPFont.mono(12))
            }
            .foregroundStyle(WebTheme.text3)
            .frame(width: 44)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("いいね\(comment.likeCount)件", comment.likeCount == 1 ? "1 like" : "\(comment.likeCount) likes"))
        }
    }

    /// コメントの本文。**返信は頭に相手の名前（「@けんじ」）を真鍮で**（札 #541 の ②・黒地の上の合図・案の模型 2-B）。
    /// 退会した相手は灰（伏せた名前）
    /// 名前の色は内側で決める（外の `.foregroundStyle(text2)` より内側の指定が勝つ）
    ///
    /// **本文の中で呼んだ人（「@そら」）も真鍮で、押すとその人のプロフィール**（札 #901）。
    /// 1つの文の中で一部だけ押せるようにするため、リンクの文字にして `openURL` で受ける（`mentionedPerson`）
    private func commentText(_ comment: PhotoComment) -> Text {
        var body = AttributedString()
        for segment in CommentMentions.segments(comment.text, mentions: comment.mentions) {
            var part = AttributedString(segment.text)
            if let uid = segment.uid, let url = CommentMentions.link(uid) {
                part.link = url
                #if os(iOS)
                // 真鍮（黒地の上の合図）。鍵をはっきり書く（`DMBubble.linked` と同じ・Linux の AttributedString には SwiftUI の欄が無い）
                part[AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = WebTheme.accent
                #endif
            }
            body += part
        }
        guard let mention = CommentThreads.mention(comment) else { return Text(body) }
        return Text(mention + " ")
            .foregroundStyle(comment.replyTo?.deleted == true ? WebTheme.text3 : WebTheme.accent)
            + Text(body)
    }

    /// コメントした人の顔（v2 の板: 32pt の丸）。退会した人は人の形の印だけ（プロフィールを引かない）
    @ViewBuilder
    private func commentAvatar(_ comment: PhotoComment, size: CGFloat = PhotoDetailView.commentAvatarSize) -> some View {
        // 退会した人は URL を渡さない（顔写真の無い人と同じ人の影・`FaceImage`）
        FaceImage(url: comment.isFromDeletedUser ? nil
                  : UserProfile.profileAssetURL(userId: comment.uid, suffix: nil, cacheBust: nil),
                  name: comment.isFromDeletedUser ? nil : comment.name)
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    /// 人のコメントの「…」。メニューは系統の部品のまま（ブロックは `role: .destructive`）。
    /// 印は削除の文字と同じ大きさ・色で、当たりだけ 44pt（行の高さは字のまま）
    private func commentMenu(_ comment: PhotoComment, report: Bool, block: Bool) -> some View {
        Menu {
            if report {
                Button {
                    commentReportAuthorId = comment.uid
                    commentAuthorBlockedWhenReporting = hidden.blockedUserIds.contains(comment.uid)
                    commentReporting = comment
                } label: {
                    Label(Labels.Common.report, systemImage: Labels.Common.reportSymbol)
                }
            }
            if block {
                Button(role: .destructive) { commentPendingBlock = comment } label: {
                    Label(L("この人をブロック", "Block this person"), systemImage: "hand.raised")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.caption)
                .foregroundStyle(WebTheme.muted2)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .padding(.vertical, -Self.commentDeleteTapSlack)
        }
        .accessibilityLabel(L("\(comment.name)さんのコメントの操作", "More actions for comment by \(comment.name)"))
    }

    /// 未ログインの人に、コメントの欄の代わりに出す1行（2026-10-11）。
    /// 「新規登録」「ログイン」は黒地の上のリンクなので真鍮（owner の好み・`CLAUDE.md`）。
    /// 2026-11-15（札 #630）: 「新規登録」を先に足した。押したら今のログイン画面を登録の側で開く（押す回数 1回）
    private var commentSignInLine: some View {
        HStack(spacing: 8) {
            Text(SignInPrompt.commentLine)
                .font(.footnote)
                .foregroundStyle(WebTheme.muted2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            commentSignInLink(SignInPrompt.signUpLabel, entry: .signUp, identifier: "photoDetail.comment.signUp")
            commentSignInLink(SignInPrompt.loginLabel, entry: .signIn, identifier: "photoDetail.comment.signIn")
        }
    }

    private func commentSignInLink(_ title: String, entry: SignInEntry, identifier: String) -> some View {
        Button {
            // 登録の側は登録の一言（「登録すると、コメントできます」）
            signInOpen = SignInRequest(reason: entry == .signUp ? SignInPrompt.commentSignUp : SignInPrompt.comment, entry: entry)
        } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.accent)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }

    /// 元の写真の要約を読む（`InspiredBy`）。**読んだ写真・元の写真を覚え**、送った先の写真では使わない。
    /// 失敗（500・圏外）は覚えない——何も出さないまま、次に開いたときに読み直す
    private func loadInspired() async {
        let photoId = shown.id
        // 🔴 **読んだ人も覚える**——ログアウトして別の人で入ると、ブロックの関係が違う。前の人の
        // 読み取りを使い回さない（`InspiredBy.Loaded.userId`）
        guard let userId = auth.userId, !userId.isEmpty,
              let sourceId = InspiredBy.normalizedId(inspiredId) else { return }
        if let loaded = inspiredLoaded, loaded.userId == userId, loaded.photoId == photoId,
           loaded.sourceId == sourceId { return }
        let stillHere = {
            !Task.isCancelled && auth.userId == userId && shown.id == photoId
                && InspiredBy.normalizedId(inspiredId) == sourceId
        }
        // 投げた（500・圏外）と nil（null・404）を分ける: nil は「出すものが無い」として覚える
        let source: InspiredBy.Source?
        if PreviewSession.showsInspiredSample {
            // 画面写真の試験だけ: 口を呼ばず、公開一覧の別の1枚を要約にする（本番に口がまだ無い間も撮れるように）
            let feed = try? await environment.gallery.fetchPhotos()
            source = InspiredBy.previewSample(feed: feed, excluding: photoId).map(InspiredBy.previewSource)
        } else {
            do {
                source = try await environment.photos.inspiredSource(photoId: photoId)
            } catch {
                return
            }
        }
        guard stillHere() else { return }
        if let source {
            // 開く1枚は公開一覧の行を使う（説明・撮影情報まで揃う）。控えがあれば通信しない
            let feed = try? await environment.gallery.fetchPhotos()
            guard stillHere() else { return }
            if let feed { inspiredFeed = feed }
        }
        inspiredLoaded = InspiredBy.Loaded(userId: userId, photoId: photoId, sourceId: sourceId, source: source)
    }

    /// 写真に紐づいた台帳の撮影スポットを引く（`PhotoTrip.spot`）。`spotId` の無い写真は読みに行かない。
    /// 取り消された回は書かない（後の回が入れた行き先を消さない）
    private func loadTripSpot() async {
        guard let id = PhotoTrip.normalizedSpotId(linkedSpotId) else { return }
        let stillHere = { !Task.isCancelled && PhotoTrip.normalizedSpotId(linkedSpotId) == id }
        // 既にこの `spotId` で索引を読んであれば、索引は読み直さない（大きく見る画面を閉じた・戻ってきた）
        if tripLoaded?.spotId != id {
            // 🔴 **読めなかった（nil）回は覚えない**——覚えると同じ画面で読み直さない。
            // 入れなければ段は「読み込み中」のまま（行きたいを出さない）で、次の `.task` で読み直す
            guard let read = await PhotoTrip.load(spotId: id, from: environment.spots), stillHere() else { return }
            // **索引を読んだ時点で段を出す**（写真の一覧の取り直しを待たない）。写真は後から足す
            tripLoaded = read
        }
        guard let loaded = tripLoaded, loaded.spotId == id, loaded.photos == nil else { return }
        // スポットの頁の「この撮影スポットの写真」に渡す公開写真（控えがあれば通信しない）。
        // 取れるまでは `photosKnown: false`（「まだありません」を言わない）
        guard let photos = try? await environment.gallery.fetchPhotos(), stillHere(),
              tripLoaded?.spotId == id else { return }
        tripLoaded = loaded.withPhotos(photos)
    }

    /// この近くの撮影スポットを引く（`PhotoTrip.nearbySpot`・2026-10-16）。`loadTripSpot` と同じ読み方で、
    /// 鍵は `PhotoTrip.nearbySpotKey`。読めなかった回は覚えない（次の `.task` で読み直す）
    private func loadNearbySpot() async {
        // 投稿の前のプレビューでは読まない（まだサーバーに無い写真・`postPreview`）
        guard !postPreview, let key = nearbySpotKey else { return }
        let stillHere = { !Task.isCancelled && nearbySpotKey == key }
        if nearbySpotLoaded?.spotId != key {
            guard let rows = await environment.spots.fetchIndexRows(), stillHere() else { return }
            nearbySpotLoaded = PhotoTrip.Loaded(spotId: key, spot: PhotoTrip.nearbySpot(to: shown.coords, in: rows),
                                                index: rows, photos: nil)
        }
        guard let loaded = nearbySpotLoaded, loaded.spotId == key, loaded.spot != nil, loaded.photos == nil else { return }
        guard let photos = try? await environment.gallery.fetchPhotos(), stillHere(),
              nearbySpotLoaded?.spotId == key else { return }
        nearbySpotLoaded = loaded.withPhotos(photos)
    }

    // MARK: - 自動の結び（2026-10-31 判断・journey.photo-ios#425）

    /// 本人の「外す」の札の中身（撮った本人・`spotId` の無い公開の写真で、結ぶ先があるときだけ）
    private var spotAutoState: SpotAutoNotice.State? {
        SpotAutoNotice.state(photo: shown, isMine: isMine, links: photoLinks,
                             rule: spotAutoRules[shown.id] ?? nil, pendingOff: spotAutoPending[shown.id])
    }

    /// 「撮影スポット「◯◯」に結びました」「違う場所なので外す」（Web の `SpotAutoNotice.tsx`）。名前が引けるまで出さない
    @ViewBuilder
    private var spotAutoNotice: some View {
        if let state = spotAutoState, let name = spotAutoNames[state.spotId] {
            SpotAutoNoticeCard(spotName: name, off: state.off,
                               saving: spotAutoPending[shown.id] != nil,
                               failure: spotAutoFailures[shown.id]) {
                toggleSpotAuto(state)
            }
        }
    }

    /// 表を読む。本人の写真では、外した写真の先（表に無い）を決まりで求め直し、札に出す名前を引く
    private func loadPhotoLinks() async {
        // 投稿の前のプレビューでは読まない（`postPreview`）
        guard !postPreview else { return }
        let photo = shown
        let links = await environment.spots.fetchPhotoLinks()
        guard !Task.isCancelled, shown.id == photo.id else { return }
        photoLinks = links
        guard isMine else { return }
        if links.needsRule(for: photo), spotAutoRules[photo.id] == nil {
            // 外した写真は表に載らない。投稿画面と同じ索引・同じ決まりで求め直す（本人の写真で、外したときだけ）
            guard let index = await environment.spots.fetchMatchIndex(), !Task.isCancelled else { return }
            let rule = SpotMatcher(index: index).match(photo)
            spotAutoRules[photo.id] = .some(rule)
            if let rule, let name = index.name(of: rule) { spotAutoNames[rule] = name }
        }
        guard let spotId = links.candidate(for: photo, rule: spotAutoRules[photo.id] ?? nil),
              spotAutoNames[spotId] == nil else { return }
        if let rows = await environment.spots.fetchIndexRows(), let spot = PhotoTrip.spot(id: spotId, in: rows) {
            spotAutoNames[spotId] = spot.name
        } else if let index = await environment.spots.fetchMatchIndex(), let name = index.name(of: spotId) {
            spotAutoNames[spotId] = name
        }
    }

    /// 外す・元に戻す（`PUT /photos/{id}` の `spotAuto`）。**先に見せて、失敗したら元の表示に戻し、札の中で知らせる**。
    /// 通ったら、この端末ではサイトの作り直しを待たずに表へ重ねる（撮影スポットの頁・地図の数もそろう）
    private func toggleSpotAuto(_ state: SpotAutoNotice.State) {
        let photoId = shown.id
        guard spotAutoPending[photoId] == nil else { return }
        let nextOff = !state.off
        spotAutoFailures[photoId] = nil
        spotAutoPending[photoId] = nextOff
        Task {
            do {
                try await environment.photos.setSpotAuto(photoId: photoId, off: nextOff)
                await environment.spots.noteSpotAuto(
                    photoId: photoId, nextOff ? .off(spotId: state.spotId) : .on(spotId: state.spotId))
                photoLinks = await environment.spots.fetchPhotoLinks()
                // 開いたままの撮影スポットの頁・地図の数にも知らせて読み直させる（`SpotLinkRevision`）
                SpotLinkRevision.shared.bump()
                spotAutoPending[photoId] = nil
                toasts.show(SpotAutoNoticeText.saved(nowOff: nextOff))
            } catch {
                spotAutoPending[photoId] = nil
                spotAutoFailures[photoId] = (error as? LocalizedError)?.errorDescription ?? SpotAutoNoticeText.failed
            }
        }
    }

    /// 「この場所のスポット」の行き先＝この写真の撮影地を**撮影地の集まり**
    /// （`DerivedSpot.openable`・2枚以上）として引く。撮影地が書かれて
    /// いない写真には、この行を出さない。
    ///
    /// ⚠️ 台帳の撮影スポット（Web の `content/spots.json`・アプリは
    /// `OfficialSpot` として別に読む）は**ここでは引かない**。紐付けは
    /// `Photo.spotId` だけで、別に引く（`loadTripSpot`・「撮影スポット」の行と
    /// 「行き先」の段・2026-10-14）。
    private func loadSpotLead() async {
        // 途中で消さずに、答えが出てから入れ替える（絞り直しで行がちらつかない）
        let location = shown.location ?? ""
        let label = location.trimmingCharacters(in: .whitespaces)
        // **読みに行く前に「中身が入っている」を外す**（抜けた回に読み済みと扱わない）
        spotShelf.beginLoad()
        guard !label.isEmpty else {
            spotShelf.land(nil, for: location, onScreen: isOnScreen)
            return
        }
        let fetched = try? await environment.gallery.fetchPhotos()
        // **取り消された回は何も書かない。** `try?` が取り消しを nil に
        // 変えるので、書くと後の回が入れた行き先を消しうる。裏にいれば印だけ立てる
        guard !Task.isCancelled else {
            spotShelf.cancelled(onScreen: isOnScreen)
            return
        }
        guard let fetched else {
            spotShelf.fail(onScreen: isOnScreen)
            return
        }
        // 見せない写真を落としてから数える（`ModerationStore.visible`）。
        // `blockAndHide` は一覧の側（`setHidden`）より先に `revision` を
        // 進めるので、一覧から取った直後でもここで落とす
        spotShelf.land(PhotoDetailSpotLead.make(label, in: hidden.visible(fetched)),
                       for: location, onScreen: isOnScreen)
    }

    /// 前面が確定したときだけ、写しと持ち越した読み直しを入れる
    private func landDetailFront() {
        isOnScreen = true
        dropped = hidden.snapshot
        if needsRefilter {
            needsRefilter = false
            refilterHidden()
        }
        // 裏にいる間に撮影地が変わって持ち越した近くの写真の読み直し（`NearbyShelf.appear`）
        if nearbyShelf.appear() { nearbyReloads += 1 }
        if authorShelf.appear() { authorReloads += 1 }
        if spotShelf.appear() { spotReloads += 1 }
    }

    /// ブロック・通報のあと、**手元の並びだけ**を絞り直す（通信しない）。
    /// スポットの行き先は落としたあとで**数え直す**——2枚を割れば行を消す
    private func refilterHidden() {
        nearbyShelf.refilter(to: hidden.visible(nearby))
        authorShelf.refilter(to: authorShelf.value.keeping(hidden.visible(authorShelf.value.photos)))
        if let lead = spotLead {
            let label = (shown.location ?? "").trimmingCharacters(in: .whitespaces)
            spotShelf.refilter(to: PhotoDetailSpotLead.make(label, in: hidden.visible(lead.photos)))
        }
    }

    /// 近くの写真を、読み込み済みの公開写真から拾う（通信は一覧の控えだけ）。
    ///
    /// 見せない写真（ブロック・通報）は落とす。上の束（`heroLineup`）と同じ
    /// 並び（`siblings`）を渡し、**上に出ている写真だけ**を除く
    ///
    /// 🔴 **答えを入れるのは画面に出ている間だけ**（`NearbyShelf.land`）。裏にいる間は印だけ立て、
    /// 出直したとき（`onAppear`）に読み直す
    private func loadNearby() async {
        let key = PhotoDetailRules.nearbyKey(photoId: shown.id, coords: shown.coords)
        // **読みに行く前に「中身が入っている」を外す**（抜けた回に読み済みと扱わない）
        nearbyShelf.beginLoad()
        guard shown.coords != nil else {
            nearbyShelf.land([], for: key, onScreen: isOnScreen)
            return
        }
        let fetched = try? await environment.gallery.fetchPhotos()
        // 取り消された回は中身を触らない。裏にいれば印だけ立てる（出直しで読み直す）
        guard !Task.isCancelled else {
            nearbyShelf.cancelled(onScreen: isOnScreen)
            return
        }
        guard let fetched else {
            nearbyShelf.fail(onScreen: isOnScreen)
            return
        }
        let visible = hidden.visible(fetched)
        nearbyShelf.land(NearbyPhotos.around(shown, in: visible, context: lineup(with: visible)),
                         for: key, onScreen: isOnScreen)
    }

    /// 「〇〇さんの写真」の鍵（写真・持ち主・自分の写真か）
    private var authorMoreKey: String { "\(shown.id)#\(ownerId ?? "")#\(isMine)" }

    /// 「〇〇さんの写真」を、読み込み済みの公開写真から拾う（`AuthorMorePhotos.shelf`・`loadNearby` と同じ読み方）
    private func loadAuthorMore() async {
        let key = authorMoreKey
        authorShelf.beginLoad()
        guard !postPreview, !isMine, ownerId != nil else {
            authorShelf.land(.empty, for: key, onScreen: isOnScreen)
            return
        }
        let fetched = try? await environment.gallery.fetchPhotos()
        guard !Task.isCancelled else {
            authorShelf.cancelled(onScreen: isOnScreen)
            return
        }
        guard let fetched else {
            authorShelf.fail(onScreen: isOnScreen)
            return
        }
        let visible = hidden.visible(fetched)
        authorShelf.land(AuthorMorePhotos.shelf(for: shown, in: visible, context: lineup(with: visible), isMine: isMine),
                         for: key, onScreen: isOnScreen)
    }

    /// 作者の行のすぐ下の「〇〇さんの写真」（案1・`AuthorMorePhotosSection`）。ブロックした人の写真は出さない
    @ViewBuilder
    private var authorMoreSection: some View {
        if let ownerId, !hidden.blockedUserIds.contains(ownerId) {
            AuthorMorePhotosSection(ownerId: ownerId,
                                    name: AuthorName.shown(profile: model.owner, photoDisplayName: shown.displayName),
                                    shelf: authorShelf.value)
        }
    }

    private func block(_ userId: String) async {
        clearNotices()
        // 押した1枚と人。🔴 **隣の写真や、次の人の画面に書かない**（2026-10-17）。
        // 答えが返る前に束を送ると、「ブロックしました」とフォローの消しが、
        // いま見ている別の人の写真に乗っていた
        let photoId = current.id
        let sender = auth.userId
        do {
            // 押したあと実際に消す（公開一覧は静的なので端末で落とす）
            try await hidden.blockAndHide(userId, environment: environment)
            guard PhotoDetailRules.appliesHere(photoId: photoId, currentId: current.id,
                                               sender: sender, viewer: auth.userId) else { return }
            // **成功は赤字で出さない**（失敗の欄 `actionError` は空けたまま）。
            // ブロックするとフォローも外れるので、ボタンも外した姿にする
            actionNotice = BlockConfirmationText.done
            // **ブロックした相手にフォローボタンを出さない**（false だと「フォロー」が出る）
            if userId == ownerId {
                isFollowing = nil
                followLookupFailed = false
            }
        } catch {
            guard PhotoDetailRules.appliesHere(photoId: photoId, currentId: current.id,
                                               sender: sender, viewer: auth.userId) else { return }
            actionError = (error as? LocalizedError)?.errorDescription ?? BlockConfirmationText.failed
        }
    }

    /// 編集の帰りに、自分の一覧から1枚だけ引き直す。
    ///
    /// **引けなくても画面は壊さない**（圏外なら古いまま出す方がまし）。
    /// 保存を入れ替える。**サーバーが本体**で、控えは送れたときだけ合わせる
    private func toggleSave() async {
        // **送っている間は受けない**（いいねの送信中の印と同じ）。連打で save と
        // unsave が並んで飛ぶと、着く順や失敗の巻き戻しで画面とサーバーが食い違う。
        // 受けないのは**同じ写真**だけ（束の隣の1枚は、前の1枚の送信中でも保存できる）
        let id = current.id
        guard !savingBookmarks.contains(id) else { return }
        clearNotices()
        // **未ログインは送らずに「ログインする」を出す**（いいねと同じ扱い・`SignInPrompt`）。
        // 以前は赤字だけで、ログインする手段がその場に無かった（2026-10-11）
        guard auth.userId != nil else {
            // 2026-11-16 判断（A4）: 確かめを挟まずに登録の側で開き、ログインできたら保存まで済ませる
            signInOpen = SignInPrompt.direct(signUpReason: SignInPrompt.saveSignUp, followUp: .save(photoId: id),
                                             userId: auth.userId, isResolving: auth.isResolving)
            return
        }
        savingBookmarks.insert(id)
        defer { savingBookmarks.remove(id) }
        let wasSaved = savedPhotos.contains(id)
        // 戻すのは押した人の控えだけ（待っている間に人が替わったら書かない）
        let owner = savedPhotos.owner
        savedPhotos.set(id, saved: !wasSaved)
        do {
            if wasSaved {
                try await environment.saves.unsave(photoId: id)
            } else {
                try await environment.saves.save(photoId: id)
            }
        } catch is CancellationError {
            savedPhotos.set(id, saved: wasSaved, for: owner)
        } catch {
            savedPhotos.set(id, saved: wasSaved, for: owner)
            // 待っている間に束の隣へ送っていたら、今の1枚に前の1枚の失敗を出さない
            guard id == current.id else { return }
            // **黙らない**（いいね・フォローと同じ）。404 で保存が残っている回は
            // `SaveService.save` が成功として返すのでここには来ない。残る 404 は
            // 下書き（公開していない写真）——サーバーの「見つかりません」では分からない
            if !wasSaved, SocialService.isNotFound(error) {
                actionError = L("公開中の写真だけ保存できます", "Only published photos can be saved")
            } else {
                actionError = (error as? LocalizedError)?.errorDescription
                    ?? L("保存できませんでした", "Couldn't save")
            }
        }
    }

    private func reloadPhoto() async {
        guard isMine else { return }
        // 今の1枚と、まとめて直した同じ投稿の写真
        let ids = editedIds.union([current.id])
        editedIds = []
        // 送ったときの人と控えの回（`PhotoEditLedger.mark`）を**待つ前に**取る
        let sender = auth.userId
        let mark = environment.gallery.edits.mark
        guard let read = try? await environment.photos.allMyPhotos() else { return }
        // 🔴 **待っている間に人が替わったら書かない。** 答えがログアウト（`clear`）の後に
        // 戻ると、前の人の行を控えに書き戻し、次の人の一覧に重ねていた
        guard auth.userId == sender else { return }
        // 旅と日常を入れ替えたばかりの写真は、一覧が遅れて前の方で返ることがある
        let mine = DailyMove.shared.applied(to: read)
        for fresh in mine where ids.contains(fresh.id) {
            edits[fresh.id] = fresh
            // **ほかの画面にも渡す**（`PhotoEditLedger`）。公開一覧に重ね、別の画面から
            // 開き直した詳細もこの姿で出す。捨てられた後の答えは書かない（`since`）
            environment.gallery.edits.record(fresh, since: mark)
        }
        // 続けて直す・消すときの元も新しくする
        if PhotoGroups.isGrouped(photo) { ownPost = PhotoGroups.siblings(of: photo, in: mine) }
    }

    /// まとめて出した投稿の写真を全部消す。いま見ている1枚は最後（`PostBatch.deletionOrder`）
    private func deletePost() async {
        let ids = PostBatch.deletionOrder(current: current.id, in: post)
        await deletePhotos(ids, total: ids.count)
    }

    private func deletePhotos(_ ids: [String], total: Int) async {
        guard model.deletingPhotoIds.isDisjoint(with: ids) else { return }
        clearNotices()
        // 何枚も順に消すので、終わるまで少しかかる。押したことが分かるように言う
        actionNotice = PostBatch.deleting
        // 送る**前に**取る（待っている間に人が替わっていたら印を付けない）
        let owner = hidden.owner
        let sender = auth.userId
        guard let outcome = await model.deletePhotos(ids, photos: environment.photos) else { return }
        actionNotice = nil
        // 公開一覧からも落とす（`deletePhoto` と同じ理由）
        await hidden.hideDeleted(outcome.done, for: owner, environment: environment)
        guard let error = outcome.error else {
            // 全部消えた。どの1枚を見ていても、もう無い写真の画面に留まらせない
            dismiss()
            return
        }
        // 途中で横へ送って、消えた1枚を見ていたら、残っている写真へ移す
        if outcome.done.contains(current.id), let next = post.first { current = next }
        guard auth.userId == sender else { return }
        let reason = (error as? LocalizedError)?.errorDescription ?? L("もう一度お試しください", "Please try again")
        if outcome.left.count == total {
            actionError = reason
        } else {
            stoppedDeletion = StoppedDeletion(ids: outcome.left, total: total, reason: reason)
            showStoppedDeletion = true
        }
    }

    private func deletePhoto(withStory: Bool? = nil) async {
        let photoId = current.id
        // 二度押しは先頭で断る——下で知らせを消す前に（`postComment` と同じ順・`PhotoDetailViewModel.deletePhoto`）
        guard !model.deletingPhotoIds.contains(photoId) else { return }
        clearNotices()
        // 送る**前に**取る（待っている間に人が替わっていたら印を付けない）
        let owner = hidden.owner
        let sender = auth.userId
        switch await model.deletePhoto(photoId, photos: environment.photos, withStory: withStory) {
        case .refused:
            return
        case .deleted:
            // 🔴 **公開一覧からも落とす。** 一覧は建て直しまで古い静的 JSON で、
            // 控えも残るので、消した写真がホーム・探す・地図に出続け、押すと
            // いいね・保存・コメントが 404 になっていた（`ModerationStore.goneMarks`）
            await hidden.hideGone(photoId, for: owner, environment: environment, deleted: true)
            // **消した写真の画面に留まらせない。** 残ると、もう無いものを
            // 編集したり、もう一度削除を押したりできてしまう。
            // 🔴 **隣へ送ったあとは閉じない**（2026-10-17）。
            // 閉じると、いま見ている別の写真まで一緒に閉じていた。失敗の文も隣に出さない。
            // 2026-10-18 判断: **閉じるかは「消した1枚をまだ見ているか」だけで決める。**
            // 人が替わっても消した1枚を見ていれば、もう無い写真の画面に残さない（`closesAfterDelete`）
            guard PhotoDetailRules.closesAfterDelete(photoId: photoId, currentId: current.id) else { return }
            dismiss()
        case .failed(let error):
            guard PhotoDetailRules.appliesHere(photoId: photoId, currentId: current.id,
                                               sender: sender, viewer: auth.userId) else { return }
            actionError = (error as? LocalizedError)?.errorDescription ?? L("削除できませんでした", "Couldn't delete")
        }
    }

    /// 型の境目で切った段と部品の、具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る。値も `body` も作らない）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoDetailView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("previewBody", D.type { (v: V) in v.previewBody }),
            ("screenBody", D.type { (v: V) in v.screenBody }),
            ("screenDestinations", D.type { (v: V) in v.screenDestinations }),
            ("screenSheets", D.type { (v: V) in v.screenSheets }),
            ("screenLifecycle", D.type { (v: V) in v.screenLifecycle }),
            ("screenLoads", D.type { (v: V) in v.screenLoads }),
            ("screenContent", D.type { (v: V) in v.screenContent }),
            ("imageButton", D.type { (v: V, h: HeroLineup) in v.imageButton(h) }),
            ("details", D.type { (v: V, p: ScrollViewProxy, h: HeroLineup) in v.details(p, hero: h) }),
            ("composer", D.type { (v: V) in v.composer }),
            ("socialBar", D.type { (v: V, p: ScrollViewProxy, h: HeroLineup) in v.socialBar(p, hero: h) }),
            ("readActions", D.type { (v: V, p: ScrollViewProxy) in v.readActions(p) }),
            ("keepActions", D.type { (v: V) in v.keepActions }),
            ("heading", D.type { (v: V, h: HeroLineup) in v.heading(h) }),
            ("placeRows", D.type { (v: V) in v.placeRows }),
            ("placeRow", D.type { (v: V) in v.placeRow }),
            ("placeLabel", D.type { (v: V, s: String) in v.placeLabel(s, spotSuffix: true) }),
            ("spotGuideRow", D.type { (v: V) in v.spotGuideRow }),
            ("spotGuideLink", D.type { (v: V, l: PhotoTrip.Loaded, s: OfficialSpot) in v.spotGuideLink(l, s, nameShown: true) }),
            ("nearbySpotRow", D.type { (v: V) in v.nearbySpotRow }),
            ("placeLinkLabel", D.type { (v: V) in v.placeLinkLabel(symbol: nil, chevron: false) { Text("") } }),
            ("barSide", D.type { (v: V) in v.barSide(.leading) { EmptyView() } }),
            ("chips", D.type { (v: V) in v.chips }),
            ("paragraphs", D.type { (v: V) in v.paragraphs }),
            ("authorRow", D.type { (v: V) in v.authorRow }),
            ("followButton", D.type { (v: V, s: String) in v.followButton(s, following: true) }),
            ("inspiredRow", D.type { (v: V) in v.inspiredRow }),
            ("storySourceRow", D.type { (v: V) in v.storySourceRow }),
            ("tripSection", D.type { (v: V) in v.tripSection }),
            ("nearbySection", D.type { (v: V) in v.nearbySection }),
            ("commentsBlock", D.type { (v: V) in v.commentsBlock }),
            ("commentSection", D.type { (v: V) in v.commentSection }),
            ("commentRow", D.type { (v: V, e: CommentThreads.Entry) in v.commentRow(e) }),
            ("commentHead", D.type { (v: V, c: PhotoComment) in v.commentHead(c) }),
            ("commentFoot", D.type { (v: V, c: PhotoComment) in v.commentFoot(c) }),
            ("commentLike", D.type { (v: V, c: PhotoComment) in v.commentLike(c) }),
            ("menu", D.type { (v: V) in v.menu }),
        ]
    }
}

/// 「地図で見る」の行き先: この写真と近くの写真だけの地図。
///
/// 地図の部品は `MyPhotosMap`
private struct NearbyMapScreen: View {
    let opened: Photo
    let nearby: [Photo]
    /// **開いた1枚にだけ**引き継ぐ（`NearbyPhotos.fromPublicFeed`）。
    /// 既定の `true` に戻ると、個別ページの無い自分の写真（マイページから
    /// 開いた下書きなど）に共有が出る。逆に全ピンへ渡すと、近くの他人の
    /// 公開写真まで共有がトップ（`/?photo=`）に落ちる
    let openedFromPublicFeed: Bool

    var body: some View {
        ScrollView {
            MyPhotosMap(photos: [opened] + nearby, fromPublicFeed: { photo in
                NearbyPhotos.fromPublicFeed(photo, openedId: opened.id,
                                            openedFromPublicFeed: openedFromPublicFeed)
            })
                .padding(.vertical, 16)
        }
        .webScreen()
        .navigationTitle(L("この近くで撮られた写真", "Taken nearby"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct TagRow: View {
    let tags: [String]
    var body: some View {
        // 横に流さず折り返す。タグは59種あり、長い並びは画面外に出る
        FlowLayout(spacing: 6) {
            ForEach(TagInput.uniqueChips(tags), id: \.self) { tag in
                NavigationLink {
                    TagPhotosView(kind: .tag(tag))
                } label: {
                    // Web: `bg-white/5 ring-1 ring-white/10 text-xs text-white/50`
                    // 板 02: 「#夕焼け」。**頭の「#」は描くときだけ**——保存する値には
                    // 付けない（`TagPhotosView` にも素の値を渡す）。打った人が既に
                    // 「#」「＃」を付けていた行は畳んでから1つ付ける（`TagInput.chipText`）
                    //
                    // 札は v2 の板どおり横 12・高さ 32・地 白 7%・縁 白 8%・字 13 の白
                    Text(TagInput.chipText(tag))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text)
                        .padding(.horizontal, JPSpace.s)
                        .frame(minHeight: 32)
                        .background(WebTheme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                        // 見た目は 32pt、押せる高さは 44pt（上下 6pt ずつ広げ、並びは詰めたまま）。
                        // 行の間（6pt）より広げるので、上下の行の押せる範囲が少し重なる
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .padding(.vertical, -6)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 撮影情報（v2 の板 PhotoDetail・2026-10-14）。
///
///     📷 撮影情報            24mm · f/8 · 1/125s · ISO 100  ⌄     ← 閉じていても要約を1行
///     ┌ 焦点距離 │ 絞り │ シャッター │ ISO ┐                     ← 開くと4つの升（細い数字 20）
///     │ 24mm     │ f/8  │ 1/125s     │ 100 │
///     ├ カメラ                      機種 › ┤                     ← 機材は行（機種は機材の頁へ）
///     └ レンズ                      レンズ ┘
///
/// **畳んでおく**（指示書 7-3「一般ユーザーにとって情報が多すぎないよう、折りたたみ可能に」）。
/// v2 では閉じていても撮影設定の要約を出す——開かずに「どう撮ったか」が分かる。
/// 写真の下の黒地なので、灰は不透明の `text3`、印は白（黒地の上でも合図ではないので真鍮にしない）
private struct ExifRow: View {
    let exif: Photo.Exif

    /// 開いた状態は画面を離れるまで覚える
    @State private var expanded = false
    /// 文字の大きさ（アクセシビリティの大きさでは升を2列ずつに積む・`PhotoMetaLine.settingsRows`）
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 機種名。**`CameraName.deduped` を通す**——保存済みの値にはメーカー名が二重に残っている行がある
    var camera: String? { CameraName.deduped(exif.camera) }
    private var lens: String? {
        let lens = exif.lens?.trimmingCharacters(in: .whitespaces) ?? ""
        return lens.isEmpty ? nil : lens
    }
    private var cells: [(label: String, value: String)] { PhotoMetaLine.settingsCells(exif) }

    var body: some View {
        if !cells.isEmpty || camera != nil || lens != nil {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "camera")
                            .font(.body.weight(.light))
                            .foregroundStyle(WebTheme.foreground)
                            .accessibilityHidden(true)
                        Text(L("撮影情報", "Shot with"))
                            .font(JPFont.bodyEmphasis)
                            .foregroundStyle(WebTheme.foreground)
                            .layoutPriority(1)
                        // 閉じていても撮影設定の要約（v2）。長ければ縮めずに末尾を省く（升で全部見られる）
                        Text(PhotoMetaLine.settingsLine(exif) ?? "")
                            .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text3)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expanded ? L("撮影情報を閉じる", "Hide camera info")
                                             : L("撮影情報を開く", "Show camera info"))
                .accessibilityValue(PhotoMetaLine.settingsLine(exif) ?? "")
                .accessibilityIdentifier("detail.exif.toggle")

                if expanded {
                    VStack(spacing: 0) {
                        if !cells.isEmpty {
                            settingsGrid
                        }
                        if let camera {
                            if !cells.isEmpty { JPCardDivider() }
                            NavigationLink {
                                TagPhotosView(kind: .camera(camera))
                            } label: {
                                gearRow(L("カメラ", "Camera"), camera, chevron: true)
                            }
                            .buttonStyle(.plain)
                        }
                        if let lens {
                            if !cells.isEmpty || camera != nil { JPCardDivider() }
                            gearRow(L("レンズ", "Lens"), lens, chevron: false)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
                        .strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 4つの升（v2 の板: 名前 12 の text-3・値は細い数字 20）。ふだんは1段に4列（1列 約85pt。縮小は
    /// `WebTheme.minimumScale` までで、12pt を割らない）。
    ///
    /// 2026-11-14 判断（追加の点検 4）: 前は文字の大きさの上限（xxxLarge）を置いて4列に押し込めていた。上限を外し、
    /// **アクセシビリティの大きさでは2列ずつの段に積む**（`PhotoMetaLine.settingsRows`）。名前は折り返してよい
    private var settingsGrid: some View {
        let accessibility = typeSize.isAccessibilitySize
        let rows = PhotoMetaLine.settingsRows(count: cells.count, accessibilitySize: accessibility)
        let columns = PhotoMetaLine.settingsColumns(count: cells.count, accessibilitySize: accessibility)
        return VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                if rowIndex > 0 {
                    Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                }
                HStack(spacing: 0) {
                    ForEach(Array(row.enumerated()), id: \.offset) { index, cellIndex in
                        if index > 0 {
                            Rectangle().fill(WebTheme.hairline).frame(width: JPStroke.hairline)
                        }
                        settingsCell(cells[cellIndex])
                    }
                    // 欠けた段（升が奇数）も、上の段と同じ幅に割る
                    ForEach(Array(row.count..<columns), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("detail.exif.grid")
    }

    private func settingsCell(_ cell: (label: String, value: String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(cell.label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(cell.value)
                .font(JPFont.number(JPTypeScale.figureMedium, weight: JPFont.figureWeight, relativeTo: .title3))
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
                .minimumScaleFactor(WebTheme.minimumScale(forTextSize: CGFloat(JPTypeScale.figureMedium)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, JPSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("detail.exif.cell")
    }

    /// 機材の行（v2 の板: 高さ 48・左に名前 12 の text-3・右に値 14）。機種だけ「›」で機材の頁へ
    private func gearRow(_ label: String, _ value: String, chevron: Bool) -> some View {
        HStack(spacing: JPSpace.s) {
            Text(label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
            Spacer(minLength: JPSpace.xs)
            Text(value + (chevron ? " ›" : ""))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.foreground)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: JPHeight.field)
        .contentShape(Rectangle())
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    /// 行と行の間。nil なら `spacing` と同じ。
    /// 2026-10-17: 投稿・編集のタグとカテゴリの札は、当たり 44 の箱を隙間なく積むので 0（`FormChip`）
    var lineSpacing: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = Self.measure(subviews, width: proposal.width ?? .infinity)
        let placed = Self.arrange(sizes, width: proposal.width ?? .infinity,
                                  spacing: spacing, lineSpacing: lineSpacing ?? spacing)
        return CGSize(width: proposal.width ?? placed.size.width, height: placed.size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = Self.measure(subviews, width: bounds.width)
        let placed = Self.arrange(sizes, width: bounds.width,
                                  spacing: spacing, lineSpacing: lineSpacing ?? spacing)
        for (index, subview) in subviews.enumerated() {
            let origin = placed.origins[index]
            subview.place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                          proposal: ProposedViewSize(sizes[index]))
        }
    }

    /// 札の大きさ。1行に収まらない札（AI の答えの下の長い頼みなど）は、行の幅で折り返した大きさにする
    /// （2026-12-15 判断、札 #938。それまでは行からはみ出していた。収まる札は今までどおり）
    static func measure(_ subviews: Subviews, width: CGFloat) -> [CGSize] {
        subviews.map { subview in
            let ideal = subview.sizeThatFits(.unspecified)
            guard width.isFinite, ideal.width > width else { return ideal }
            return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
    }

    /// 並べる位置（左上を 0 とする）と、全体の大きさ（幅は最も右の端まで）。画面を建てずに試せる形
    static func arrange(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat,
                        lineSpacing: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for size in sizes {
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (origins, CGSize(width: widest, height: y + rowHeight))
    }
}

/// 詳細画面の判断のうち、画面を建てずに確かめられるもの
enum PhotoDetailRules {

    /// コメントの行の目印（知らせから来たコメントへ送る）
    static func commentAnchor(_ id: String) -> String { "photo.comment.\(id)" }

    /// 知らせから来たコメントへ送るか（札 #541）。
    ///
    /// - 返り値 nil: まだ決めない（読み終えていない・送り終えた・送る先が無い）
    /// - `.some(nil)`: もう送らない（読み終えたが、そのコメントは消えた・ブロックで隠した）
    /// - `.some(id)`: そのコメントへ送る
    ///
    /// 送るのは**最初に開いた1枚を見ている間だけ**（束を送った先の写真では送らない）
    static func commentToFocus(_ target: String?, done: Bool, showingFirstPhoto: Bool,
                               loaded: [String], finishedLoading: Bool) -> String?? {
        guard let target, !done, showingFirstPhoto, finishedLoading else { return nil }
        return .some(loaded.contains(target) ? target : nil)
    }

    /// 知らせから来たコメントへ送る位置（画面の上から 3 割・2026-11-18 案 B4）。着いたらキーボードが出て、
    /// 見える高さが下から縮むので上寄りに置く（`testCommentNoticeOpensReply` が位置を数で確かめる）
    static let arrivalAnchor = UnitPoint(x: 0.5, y: 0.3)

    /// 知らせから来たコメントに着いたとき、返信の欄を開く相手（2026-11-18・案 B4、owner 採用）。
    /// 「返信」が出るコメント（`CommentThreads.canReply`）だけ。見つからない・返せないコメントは nil（送るだけ）
    static func replyTargetOnArrival(_ id: String, comments: [PhotoComment], viewerId: String?,
                                     acceptsComments: Bool) -> PhotoComment? {
        guard let comment = comments.first(where: { $0.id == id }),
              CommentThreads.canReply(to: comment, viewerId: viewerId, acceptsComments: acceptsComments)
        else { return nil }
        return comment
    }

    /// コメント・いいねを受け付ける写真か。**非公開の写真（`published == false`）は受け付けない**
    /// ——サーバーが断る（`comments.ts` の getComments・postComment、`likes.ts` の条件
    /// `published = :pub`）。出したままだと、非公開の写真を開くたびに「コメントを読み込めません
    /// でした」が直らず、送ると「写真が見つかりません」になっていた
    static func acceptsReactions(published: Bool?) -> Bool { published != false }

    /// 非公開の写真でいいねを押したとき・コメントの欄の代わりに出す文。「下書き」は書きかけの投稿の呼び名なので使わない
    static var privateLikeNotice: String {
        L("非公開の写真にはいいねできません。公開すると付けられます", "Private photos can't be liked. Publish the photo first.")
    }
    static var privateCommentNotice: String {
        L("非公開の写真にはコメントできません。公開すると受け付けます", "Private photos can't receive comments. Publish the photo first.")
    }

    /// 運営が非公開にした写真では「公開すると」と言わず、その理由を出す
    static func notice(_ text: String, for photo: Photo) -> String {
        photo.isHiddenByAdmin ? APIError.hiddenByAdminText() : text
    }

    /// コメントの行の「…」に何を出すか（2026-10-11）。
    ///
    /// - 出すのは**ログイン中に、人のコメント**へだけ（自分のコメント・退会した人には出さない）
    /// - **通報は人の写真のときだけ。** コメントの通報は写真の通報の口に載せるので、
    ///   自分の写真では送れない（`report.ts` が 400「自分の投稿は通報できません」）。
    ///   自分の写真のコメントは持ち主が消せる（「削除」が出ている）
    /// - ブロックは自分の写真でも出す
    static func commentActions(commentUid: String, viewerId: String?, isMine: Bool,
                               deletedUser: Bool) -> (report: Bool, block: Bool) {
        guard let viewerId, commentUid != viewerId, !deletedUser else { return (false, false) }
        return (!isMine, true)
    }

    /// コメント・いいねを読み直す鍵。**受け付けるかどうかも入れる**——編集で非公開の写真を
    /// 公開しても、人と写真が同じなので読み直さず、開いたときの「コメントを読み込めません
    /// でした」と空のいいねの数が残っていた
    static func reloadKey(userId: String?, photoId: String, published: Bool?) -> String {
        "\(userId ?? "")|\(photoId)|\(acceptsReactions(published: published))"
    }

    /// 近くの写真を拾い直す鍵。**撮影地も入れる**——写真の id だけだと、撮影地を直して・
    /// 消して保存しても、近くの写真が前の場所のまま残っていた（H-3）
    static func nearbyKey(photoId: String, coords: Photo.Coords?) -> String {
        guard let coords else { return "\(photoId)|" }
        return "\(photoId)|\(coords.lat),\(coords.lng)"
    }

    /// `.task` が走り直したときに読みに行くか（`ReloadPlan`）。
    ///
    /// **読まずに済ますのは、大きく見る画面を閉じた直後（`viewerReturnWindow` 以内）で、
    /// しかも中身が今の1枚（撮影地）のものとして入っているときだけ。** それ以外は今までどおり読む
    /// ——写真の主・近くの写真・タブから戻った回、別の1枚へ送った回、前の読みが取り消し・
    /// 失敗で抜けて中身が無い回（`contentFor` が nil か別の1枚）。
    ///
    /// 2026-10-03 判断: 「閉じた直後」は時刻の窓で見る（閉じたときに立てた印を消し忘れても、
    /// 後の別の戻りで読み直しを省かない）。省いた回は、閉じている間に他の人が付けたコメントや
    /// いいねは入らない（入れるのは次に出直したとき・「もう一度」）。
    /// 大きく見る画面の中の♥はこの画面の模型を通るので、数とハートは既に新しい
    static func rereadPlan(_ key: String, contentFor: String?, viewerClosedAt: Date?,
                           now: Date) -> ReloadPlan {
        guard let viewerClosedAt, contentFor == key else { return .reread }
        let elapsed = now.timeIntervalSince(viewerClosedAt)
        return elapsed >= 0 && elapsed < viewerReturnWindow ? .keep : .reread
    }

    /// 大きく見る画面を閉じてから、下の画面が出直すまでに見込む長さ（閉じる動き ≒ 0.5 秒＋余裕）
    static let viewerReturnWindow: TimeInterval = 2

    /// 走り直した `.task` の扱い。
    /// **読まない回は、端末の控えからハートも入れない**——サーバーで確かめた♥を控えの白で
    /// 上書きし、読み直しも走らないので白い♥のまま固まっていた
    struct ReloadPlan: Equatable {
        /// 読みに行く（いいね・コメント／近くの写真／スポットの行き先）
        let read: Bool
        /// 端末の控え（`LikeCountStore`・`FavoritesStore`）から数とハートを入れる
        let syncFromStores: Bool
        static let reread = ReloadPlan(read: true, syncFromStores: true)
        static let keep = ReloadPlan(read: false, syncFromStores: false)
    }

    /// フォローの状態を取り直し始めるときの値（`FollowStart`）。
    ///
    /// - 🔴 **同じ鍵（持ち主・自分・ブロック）で取った値なら残す。** 大きく見る画面を閉じるたびに
    ///   nil（分からない）にしていて、フォローのボタンが一瞬消えていた
    /// - 人が替わった・入り直した・ブロックが変わった回は「分からない」に戻す（前の人の状態で
    ///   ボタンを出さない）
    /// - 🔴 **ログアウト中・自分の写真は取りに行かず、覚えた鍵も捨てる。** 残すと、ログアウトで
    ///   false にした値を、同じ人で入り直した直後に「分かっている値」として出していた
    ///   （フォロー中の人に「フォロー」が出て、押すと二重に送る）
    static func followStart(me: String?, owner: String?, blocked: Bool,
                            known: Bool?, knownFor: String?) -> FollowStart {
        guard let me, let owner, me != owner else {
            return FollowStart(isFollowing: false, knownFor: nil, fetchKey: nil)
        }
        let key = "\(me)|\(owner)|\(blocked)"
        return FollowStart(isFollowing: knownFor == key ? known : nil, knownFor: knownFor, fetchKey: key)
    }

    struct FollowStart: Equatable {
        /// 取り直している間に出す値
        let isFollowing: Bool?
        /// 覚えておく鍵（取れたときに `fetchKey` で書き換える）
        let knownFor: String?
        /// 取りに行く鍵。nil なら取りに行かない
        let fetchKey: String?
    }

    /// 持ち主の横にフォローのボタンを出すか。
    ///
    /// 取れなかった回（`lookupFailed`）も出す（押されたら取り直してから送る）。
    /// 🔴 **ブロックした相手には出さない。** 通報シートから「ブロックもする」を選んだ回は
    /// `block()` を通らないので、前に取ったフォローの状態が残り、ブロックした相手に
    /// フォロー・フォロー解除を送れていた
    /// ⋯ の「SNS に載せる」（共有カードの画像を書き出して、ほかのアプリへ画像のファイルを渡す）を出すか。
    /// **自分の、全体に公開した写真だけ**（2026-11-12 判断・#577・owner の原則「基本的にその人のもの」）。
    /// 人の写真の画像を手にできる道は作らない。持ち主へ連れて行くリンクの共有は送るシートに残す
    static func showsSocialCard(ownerId: String?, me: String?, shareable: Bool) -> Bool {
        shareable && PhotoOwnership.isMine(ownerId: ownerId, me: me)
    }

    ///
    /// **2026-11-16 判断（使い勝手の見直し A4）: ログインしていない人にも「フォロー」を出す。** 以前はボタン自体が無く、
    /// 気に入った人をその場でフォローする道が無かった。押したら登録の側でログインの画面を開き、ログインできたら
    /// そのままフォローする（`SignInFollowUp`）。起動直後のログインの確認中（`signInResolving`）は出さない
    /// ——ログイン済みの人に一瞬「フォロー」が出て、押すとログインの画面が開く
    /// 2回たたいたときに使う「いいね済みか」。**いいねの状態が今の1枚の分のときだけ**値を返す（2026-11-16 A1）。
    /// 束を払った直後など、まだ前の写真の値のときは nil（何も送らず、ハートも出さない）
    static func likedForDoubleTap(modelPhotoId: String?, currentId: String, liked: Bool) -> Bool? {
        modelPhotoId == currentId ? liked : nil
    }

    static func showsFollow(isMine: Bool, signedIn: Bool, signInResolving: Bool = false, isFollowing: Bool?,
                            lookupFailed: Bool, ownerBlocked: Bool) -> Bool {
        guard !isMine, !ownerBlocked else { return false }
        guard signedIn else { return !signInResolving }
        return isFollowing != nil || lookupFailed
    }

    /// ブロック・削除の答えを、いまの画面に書くか。
    ///
    /// **押した1枚を、押した人が、まだ見ているときだけ。** 束を隣へ送ったあとや、
    /// ログアウトしたあとに書くと、別の写真が閉じたり、次の人に前の人の失敗が出る
    static func appliesHere(photoId: String, currentId: String, sender: String?, viewer: String?) -> Bool {
        photoId == currentId && sender != nil && sender == viewer
    }

    /// 削除が成功したあと、画面を閉じるか。**消した1枚をまだ見ているときだけ**（人は問わない）。
    ///
    /// 隣へ送ったあとに閉じると、いま見ている別の写真まで閉じる。逆に人が替わっても
    /// 消した1枚を見ているなら閉じる——残すと、もう無い写真を編集・削除できてしまう
    static func closesAfterDelete(photoId: String, currentId: String) -> Bool {
        photoId == currentId
    }

    /// 詳細の上で左右に送る束と、いま見ている位置。**大きく見る画面（`viewerLineup`）と
    /// 同じ絞り方**——ブロック・通報した写真を落とし、今の1枚は残す。
    /// 落としていなかったので、通報した写真が上の送りにだけ残っていた
    static func heroGroup(_ siblings: [Photo], current: Photo, hiding: ModerationSnapshot,
                          edits: [String: Photo] = [:]) -> (photos: [Photo], index: Int) {
        let photos = PhotoGroups.siblings(of: current,
                                          in: viewerLineup(siblings, current: current,
                                                           hiding: hiding, edits: edits).photos)
        return (photos, photos.firstIndex(where: { $0.id == current.id }) ?? 0)
    }

    /// 大きく見る画面に渡す並びと、開く位置。
    ///
    /// 🔴 **ブロック・通報した写真を落とす**（`ModerationSnapshot.visible`）。
    /// 以前は素の並び（`siblings`）を渡していて、この画面でブロックしたあとも
    /// 大きく見る画面で左右に送るとその人の写真が出てきた。
    ///
    /// **押した1枚（`current`）は残す。** 詳細の上にはその1枚が出ていて、
    /// 押して開いた先が別の写真になる・何も出ない方がおかしい。落とすと
    /// 位置が引けず、並びが空になる回もある。位置は必ず並びの中に収める
    ///
    /// 🔴 **編集して保存した姿（`edits`）はここで差し替える**（詳細の上の束も通る1か所）。
    /// 上の束だけ素の並びで絞っていたので、束の1枚を非公開にして隣へ送ると、
    /// 消した印（`gone`）と古い `published` で上の送りからだけその1枚が消えていた
    static func viewerLineup(_ siblings: [Photo], current: Photo, hiding: ModerationSnapshot,
                             edits: [String: Photo] = [:]) -> (photos: [Photo], index: Int) {
        let siblings = siblings.map { edits[$0.id] ?? $0 }
        let kept = Set(hiding.visible(siblings).map(\.id))
        // 束の写真は詳細の上（`PhotoGroups.siblings`）と同じ選んだ順に。渡された順のままだと
        // 上では右へ送る写真が、大きく見る画面では左にあった
        let photos = PhotoGroups.inPostOrderWithinGroups(siblings)
            // 消した下書きは `visible` では落ちない（非公開にしただけの写真を残すため）ので、ここで落とす
            .filter { $0.id == current.id || (kept.contains($0.id) && !hiding.deleted.contains($0.id)) }
        guard !photos.isEmpty else { return ([current], 0) }
        return (photos, photos.firstIndex(where: { $0.id == current.id }) ?? 0)
    }
}

/// 写真詳細で、**裏にいる間に差し替えると開いた先の画面が閉じる**中身（近くの写真の並び・
/// スポットの行き先）と、その出どころ。
///
/// 🔴 H-3（2026-10-07 判断）: 撮影地を直すと鍵（`PhotoDetailRules.nearbyKey`・撮影地の名前）が
/// 変わって拾い直すが、**答えを入れるのは画面に出ている間だけ。** 裏にいる間に差し替えると、
/// そこから開いた詳細が、押した元の `NavigationLink` ごと消えて閉じた
/// （前回の直し f0b0751 の回帰）。裏にいる間は印（`isStale`）だけ立て、出直したとき
/// （`appear`）に読み直す——同じ画面の `needsRefilter` と同じ形。
///
/// 空のときも裏では入れない（スポットの行き先は空→有りで行が別の `NavigationLink` に替わり、
/// 撮影地の一覧が閉じる）。開いた直後の1回目が `onAppear` より先に着いても、印が立って
/// 直後の `onAppear` で読み直すので、出ないままにはならない
struct OnScreenShelf<Value> {
    /// 画面に出している中身
    private(set) var value: Value
    /// 中身がどの鍵のものか。入れたときだけ入り、読みに行く前に nil に戻す
    private(set) var contentFor: String?
    /// 裏にいる間に答えを入れずに持ち越した（出直したら読み直す）
    private(set) var isStale = false
    /// 読めなかったときに画面に出す中身（空の並び・行き先なし）
    private let blank: Value

    init(blank: Value) {
        self.value = blank
        self.blank = blank
    }

    /// 読みに行く前。**出どころだけ外し、中身は触らない**（裏にいても行を消さない）
    mutating func beginLoad() { contentFor = nil }

    /// 読み終えた答え。画面に出ていない（`onScreen` が false）なら入れずに印だけ立てる
    mutating func land(_ found: Value, for key: String, onScreen: Bool) {
        guard onScreen else {
            isStale = true
            return
        }
        value = found
        contentFor = key
        isStale = false
    }

    /// 読めなかった。画面に出ていれば今までどおり空にする。裏にいる間は消さずに持ち越す
    mutating func fail(onScreen: Bool) {
        if onScreen {
            value = blank
        } else {
            isStale = true
        }
    }

    /// 読んでいる途中で取り消された（`Task.isCancelled`）。中身は触らない。
    /// 🔴 **裏にいれば印を立てる**——撮影地を直した直後、読んでいる途中に近くの写真を押して
    /// 取り消されると、出どころは外れたまま印が無く、戻ったときに `.task` が走り直さなければ
    /// 古い場所のまま残った
    mutating func cancelled(onScreen: Bool) {
        if !onScreen { isStale = true }
    }

    /// 出直したとき。持ち越した読み直しがあれば印を下ろして true
    mutating func appear() -> Bool {
        defer { isStale = false }
        return isStale
    }

    /// ブロック・通報で絞り直す（`refilterHidden`。画面に出ている間だけ呼ばれる）
    mutating func refilter(to kept: Value) { value = kept }
}

/// 「この近くで撮られた写真」の並び
typealias NearbyShelf = OnScreenShelf<[Photo]>

extension OnScreenShelf where Value == [Photo] {
    init() { self.init(blank: []) }
    var photos: [Photo] { value }
}

/// 「この場所のスポット」の行き先（`PhotoDetailSpotLead`。辿り着けないときは nil）
typealias SpotLeadShelf = OnScreenShelf<PhotoDetailSpotLead?>

extension OnScreenShelf where Value == PhotoDetailSpotLead? {
    init() { self.init(blank: nil) }
}

/// スポット詳細に渡すもの一式。**撮影地から導いた地点**と、
/// 突き合わせる公開写真（近くの地点もここから出す）
struct PhotoDetailSpotLead {
    let spot: DerivedSpot.Place
    let photos: [Photo]

    /// **1枚しか無い地点には出さない**（`DerivedSpot.openable`）。
    /// この写真の個別ページと中身が同じになる
    static func make(_ label: String, in photos: [Photo]) -> PhotoDetailSpotLead? {
        DerivedSpot.openable(label, in: photos).map { PhotoDetailSpotLead(spot: $0, photos: photos) }
    }
}
