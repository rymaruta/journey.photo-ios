import Foundation
import Combine

/// ホームの札に積む画面（「新しくなったこと」の行き先・札 #519）
enum HomeScreenRequest: Equatable, Sendable {
    case passBook, visitedMap
    /// 旅行プランの一覧（「新しくなったこと」1.1.99 の「AI で旅行プラン」・札 #621）
    case tripPlans
    /// 観光スポットの頁（見頃のお知らせを押した・`SeasonReminder.destination`・2026-11-15 札 #618）
    case officialSpot(slug: String)
    /// 旅の知らせを押した（`TripReminder`・2026-12-30）。`back` は帰った次の日の知らせ（旅の日の写真の見直しまで開く）
    case trip(planId: String, back: Bool)
    /// サイトのリンクから開いた写真・人・QR・観光スポット（`SiteLink`・札 #545 の第2段・2026-12-16）
    case siteLink(SiteLink)
}

/// 下の札を外から切り替える道（見出しの「探す」→ 探す、メニュー → 各札）。
///
/// **押した回数で伝える。** 真偽値にすると、マイページから別の札へ移って
/// もう一度押したときに「変わっていない」と見なされて効かない
/// （`NotificationRouter` / `MissionRouter` と同じ理由）。
@MainActor
final class TabRouter: ObservableObject {

    static let shared = TabRouter()

    @Published private(set) var myPageRequests = 0

    func openMyPage() { myPageRequests += 1 }

    /// マイページで開く所（見頃のお知らせから「行きたい場所」など・2026-11-15 札 #618）
    enum MyPagePlace: Equatable {
        case tab(ProfileTab)
        /// 「保存」の画面（`SavedScreen`）
        case saved(SavedTab)
    }

    /// マイページが受け取ったら消す
    private(set) var pendingMyPage: MyPagePlace?

    /// マイページへ移り、そこを開く
    func openMyPage(_ place: MyPagePlace) {
        pendingMyPage = place
        openMyPage()
    }

    func takePendingMyPage() -> MyPagePlace? {
        defer { pendingMyPage = nil }
        return pendingMyPage
    }

    /// マイページの上に積んだ画面から「保存」か「日常」を指されたか。根に戻してから開く（`RootView`）
    func needsMyPageRoot(myPageSelected: Bool) -> Bool {
        switch pendingMyPage {
        case .saved?, .tab(.daily)?: return myPageSelected && !myPageRootOnScreen
        case .tab?, nil: return false
        }
    }

    /// 見頃のお知らせを押した（`AppDelegate`）。1か所ならホームにその頁を積み、何か所かなら「行きたい場所」
    func openSeasonReminder(_ destination: SeasonReminder.Destination) {
        switch destination {
        case .spot(let slug): openOnHome(.officialSpot(slug: slug))
        case .wishlist: openMyPage(.saved(.places))
        }
    }

    /// 旅の前の晩か、帰った次の日の知らせを押した
    func openTripReminder(_ destination: TripReminder.Destination) {
        switch destination {
        case .eve(let planId): openOnHome(.trip(planId: planId, back: false))
        case .back(let planId): openOnHome(.trip(planId: planId, back: true))
        case .list: openOnHome(.tripPlans)
        }
    }

    /// 見出しの「探す」（どのタブにも・2026-10-21）とメニューの「撮影地マップ」から
    @Published private(set) var searchRequests = 0
    @Published private(set) var mapRequests = 0
    /// 見出しの「メニュー（≡）」（板 01d）。**シートは `RootView` が出す**
    @Published private(set) var menuRequests = 0

    func openSearch() { searchRequests += 1 }
    /// 「新しくなったこと」の項目から（2026-10-04）。押した回数で伝える（上と同じ理由）
    @Published private(set) var homeRequests = 0
    func openHome() { homeRequests += 1 }

    /// ホームに積まれているかもしれない画面から、写真の並びまで戻る（フォロー中0人の「写真を見に行く」・2026-12-26）。
    /// ふつうの `openHome` は札を替えるだけなので、ホームに積まれた画面で押すと何も起きなかった
    func openHomeRoot() {
        wantsHomeRoot = true
        openHome()
    }
    private var wantsHomeRoot = false

    /// `homeRequests` を受けた回に、ホームの積み重ねを根まで戻すか。**`openHomeRoot` で来て、ホームが前にあり、上に何も
    /// 重なっていないときだけ**（別の札やシートから来た回、ふつうの `openHome` の回は、ホームの位置を残す）
    func takeHomeRootReset(homeSelected: Bool, covered: Bool) -> Bool {
        defer { wantsHomeRoot = false }
        return wantsHomeRoot && homeSelected && !covered
    }
    /// **ホームの札に替えて、その画面を積む**（「新しくなったこと」の項目から・2026-11-10 札 #519）。
    /// 札を替えてメニューのシートを下ろすのは `homeRequests` と同じ道（`RootView`）。積むのはホーム
    /// （`GalleryView`）が、シートが閉じきってから受け取る（`takePendingHomeScreen`）。回数で伝えるのは上と同じ理由
    @Published private(set) var homeScreenRequests = 0
    /// 積む画面。ホームが受け取ったら消す
    private(set) var pendingHomeScreen: HomeScreenRequest?

    func openOnHome(_ screen: HomeScreenRequest) {
        pendingHomeScreen = screen
        homeScreenRequests += 1
        openHome()
    }

    func takePendingHomeScreen() -> HomeScreenRequest? {
        defer { pendingHomeScreen = nil }
        return pendingHomeScreen
    }

    /// 探すの0件の出口から来たときの検索語。地図が一度だけ受け取る
    /// （`takePendingMapQuery`）。渡さないと地図が空の絞りで開き、打ち直すことになる
    private(set) var pendingMapQuery: String?

    /// - Parameter query: nil＝地図の絞りに触れない（メニュー・注目スポットから）。
    ///   空の語＝**地図の前の語を消す**（タグで探した0件から。タグの語は地図で当たらないが、
    ///   前に地図で打った語が残ると、探していたものと関係ない絞りで開く）。
    ///   語なしで呼ばれた回は、待っていた語も捨てる（古い語で絞った地図を出さない）
    func openMap(query: String? = nil) {
        pendingMapQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingMapPlace = nil
        mapRequests += 1
    }

    /// 地図を、場所のバッジが数える所だけに絞って開く（「近くの城を地図で見る」・2026-12-22）。
    /// 渡し方は語と同じ（根が出ているときに1度だけ受け取る）
    private(set) var pendingMapPlace: BadgePlace?

    func openMap(place: BadgePlace) {
        pendingMapQuery = nil
        pendingMapPlace = place
        mapRequests += 1
    }

    func takePendingMapPlace(rootOnScreen: Bool) -> BadgePlace? {
        guard rootOnScreen else { return nil }
        defer { pendingMapPlace = nil }
        return pendingMapPlace
    }

    /// 地図に渡す絞り込み（語か場所）を預かっているか
    var hasPendingMapFilter: Bool { pendingMapQuery != nil || pendingMapPlace != nil }

    /// 地図が受け取る。受け取ったら消す（戻ってくるたびに絞り直さない）。
    ///
    /// 🔴 **地図の根（`mapRootOnScreen`）が出ていない間は渡さず残す。** 詳細を積んだまま
    /// 絞り直すと、語が見えないうえ、押した元の `NavigationLink` が消えて詳細が黙って閉じる。
    /// 根に戻った `onAppear` で受け取る
    func takePendingMapQuery(rootOnScreen: Bool) -> String? {
        guard rootOnScreen else { return nil }
        defer { pendingMapQuery = nil }
        return pendingMapQuery
    }
    func openMenu() { menuRequests += 1 }

    /// メニューが手持ちのラベルを見たことにした回数（見出しの ≡ の点を読み直す合図・`SiteMenuDot`・2026-12-11）
    @Published private(set) var menuSeenRevision = 0
    func noteMenuSeen() { menuSeenRevision += 1 }

    /// 見出しの吹き出し（メッセージの受信箱・2026-11-10 札 #505）。**シートは `RootView` が出す**
    @Published private(set) var messagesRequests = 0
    func openMessages() { messagesRequests += 1 }

    /// 「AI に頼む」の画面（札 #675・2026-11-21 判断）。上の帯の「✦ AI に頼む」と、探すの結果の上の1行から開く。
    /// **全画面は `RootView` が出す**（どのタブからでも同じ画面）。`text` は欄に入れる字（送るのは送信のボタン）
    @Published private(set) var askRequests = 0
    private(set) var pendingAskText: String?
    func openAsk(text: String? = nil) {
        pendingAskText = text
        askRequests += 1
    }
    /// 開くときに字を受け取る（受け取ったら消す）
    func takePendingAskText() -> String? {
        defer { pendingAskText = nil }
        return pendingAskText
    }

    /// **地図の札の積み重ねを根まで戻すか**（2026-10-21・確かめ役の指摘）。
    /// 地図の札の中で詳細を積んだ所（人のページ → トランク）から「京都を地図で見る」を押すと、
    /// 語は根に戻るまで預かるだけ（`takePendingMapQuery`）で、地図の札はもう選ばれているので何も起きなかった。
    /// **語を持って地図へ送る回で、地図の札が前に出ていて根が隠れているときだけ**戻す
    /// （語なしの回・根が出ている回・別の札から来た回は今までどおり）
    nonisolated static func resetsMapStack(hasQuery: Bool, mapSelected: Bool, rootOnScreen: Bool) -> Bool {
        hasQuery && mapSelected && !rootOnScreen
    }

    /// **ログアウトや人の切り替えで、札（ホーム、探す、地図、マイページ）の積み重ねを根から作り直すか**（2026-12-28）。
    /// 公開範囲を絞った写真を人の替わり目に読み直すのは札の根だけで、上に画面を積んでいる間は止まっている。
    /// 積んだ2段目、3段目には、根へ戻るまで前の人あての写真が残っていた。
    /// - 根が見えている回は作り直さない（根が自分で読み直す）
    /// - ログインしていない人のログインと、起動のときのログインの確認（`owner` が nil）も作り直さない。
    ///   絞った写真はまだ無く、見ていた場所を失うだけになる
    /// - **期限切れ**では作り直さない。本人が抜けたのではなく、積んだ画面で書いている途中の投稿ごと閉じてしまう。
    ///   同じ人が入り直せばそのまま、別の人が入ったらそのとき作り直す（`stackOwner`）
    ///
    /// - Parameter owner: いま積んである画面を開いた人（`stackOwner`）
    nonisolated static func resetsStack(owner: String?, to userId: String?, byExpiry: Bool, rootOnScreen: Bool) -> Bool {
        guard let owner, owner != userId, !rootOnScreen else { return false }
        return userId != nil || !byExpiry
    }

    /// 人が替わったあとの、積んである画面の持ち主。期限切れの間は前の人のまま覚えておく
    nonisolated static func stackOwner(_ owner: String?, to userId: String?, byExpiry: Bool) -> String? {
        userId ?? (byExpiry ? owner : nil)
    }

    /// **空の画面の「次の一手」から、投稿の流れを開く**（2026-10-16 判断・行き止まりの直し）。
    /// マイページの投稿0枚 →「写真を投稿」、旅の記録0件 →「旅の写真からまとめて」。
    /// 開くのは下の「投稿」と同じ道（`RootView.choosePost`）——投稿の画面を写して作らない。
    /// 回数で伝えるのは上と同じ理由
    @Published private(set) var postRequests = 0
    /// 開く投稿の種類。`RootView` が受け取ったら消す（`takePendingPost`）
    private(set) var pendingPost: PostEntry?

    func openPost(_ kind: PostEntry) {
        pendingPost = kind
        postRequests += 1
    }

    /// カバーを選ぶシートの「写真を投稿する」。`reachable`（`tabMovesReachable`）が偽なら nil＝ボタンを出さない
    /// （メニューの中の編集では、移るとメニューごと閉じて、保存していない編集が確認なしで消える）
    func postAction(reachable: Bool, closing: @escaping () -> Void) -> (() -> Void)? {
        guard reachable else { return nil }
        return { [self] in
            closing()
            openPost(.photo)
        }
    }

    func takePendingPost() -> PostEntry? {
        defer { pendingPost = nil }
        return pendingPost
    }

    /// 投稿の画面を開く前に、出ている画面が閉じきるのを待つ（最大およそ3秒・`RootView`）。空いたら true。
    /// `closing` は確かめるたびに先に呼ぶ（受信箱とお知らせのシートを閉じる。上に別の画面が重なっていて閉じられなかった回も、
    /// それが閉じたら次の回で閉じる）
    static func waitUntilFree(tries: Int = 20, closing: @MainActor () -> Void = {}, isFree: @MainActor () -> Bool,
                              sleep: @MainActor () async -> Void = { try? await Task.sleep(nanoseconds: 150_000_000) }) async -> Bool {
        for _ in 0..<tries {
            closing()
            if isFree() { return true }
            await sleep()
            if Task.isCancelled { return false }
        }
        return isFree()
    }

    /// **下書きの一覧から下書きを開く**（2026-10-29・#400「下書きを複数持つ」）。開くのは下の「投稿」と同じ
    /// 投稿・ストーリーの画面（`RootView`）——写して作らない。回数で伝えるのは上と同じ理由
    @Published private(set) var draftRequests = 0
    /// 開く下書き。`RootView` が受け取ったら消す（`takePendingDraft`）
    private(set) var pendingDraft: DraftLibrary.Entry?

    func openDraft(_ entry: DraftLibrary.Entry) {
        pendingDraft = entry
        draftRequests += 1
    }

    func takePendingDraft() -> DraftLibrary.Entry? {
        defer { pendingDraft = nil }
        return pendingDraft
    }

    /// **ホームを開いたまま、下の「ホーム」をもう一度押した回数。**
    /// ホームのフィードはこれを見て一番上まで戻る（Instagram・X と同じ動き。
    /// owner の依頼・2026-09-25）。回数で伝えるのは上と同じ理由——
    /// 真偽値だと2回目以降に「変わっていない」と見なされて効かない
    @Published private(set) var homeTopRequests = 0

    /// **地図を開いたまま、下の「マップ」をもう一度押した回数。**
    /// 地図はこれを見て現在地へ戻る（ホームの一番上へ戻るのと同じ考え。
    /// owner の依頼・2026-09-27）。回数で伝えるのは上と同じ理由
    @Published private(set) var mapLocateRequests = 0

    /// 地図の一番上の画面（`PhotoMapView`）が出ているか。地図が
    /// `onAppear` / `onDisappear` で書く。
    ///
    /// 🔴 **押した瞬間にここで見る。** 詳細を積んだまま「マップ」を押すと、
    /// iOS は一番上まで戻す——その戻りで地図の `onAppear` が先に走るか、
    /// 合図を受ける `onChange` が先かは SwiftUI 次第で、地図の側で見ると
    /// 1回押しただけで「戻る」と「現在地へ」が両方起きうる。
    /// 押した時点ではまだ戻っていないので、ここで見れば順序に左右されない
    var mapRootOnScreen = false

    /// **探すを開いたまま、下の「探す」をもう一度押した回数。** 探すはこれを見て結果を頭へ戻し、
    /// 探す口に字を打てるようにする（キーボードが出る）。
    ///
    /// 2026-11-14 判断（点検「画面と手ざわり」・直したほうがよい）: 打ちたい時の一押しを、上から 205pt の
    /// 探す口（持ち替え）から、下の札（913pt・親指の楽な帯）へ。知らない人には今と何も変わらない（入口も設定も増やさない）
    @Published private(set) var searchFocusRequests = 0

    /// 探すの一番上の画面（`SearchView`）が前に出ているか。探すが前面の確定（`applyFrontModeration`）と
    /// `onDisappear` で書く。**詳細を積んだまま押した1回目は iOS が根へ戻すだけ**で、字を打つのは次の1回
    /// （`mapRootOnScreen` と同じく、押した瞬間に見る）
    var searchRootOnScreen = false

    /// ホームとマイページの一番上の画面が前に出ているか（`searchRootOnScreen` と同じ所で書く・`resetsStack`）
    var homeRootOnScreen = false
    var myPageRootOnScreen = false

    /// **下の「投稿」から出した写真・ストーリーの画面を閉じた回数。**
    ///
    /// 投稿の入口は下の札の「投稿」1つ（整理案 05c でマイページの
    /// 「投稿する」を外した）。そのシートは `RootView` にあり、マイページや
    /// ストーリーの行からは閉じたことが見えない——投稿しても、マイページの
    /// 格子とストーリーの行が引き下げるまで古いままだった。
    /// 回数で伝えるのは上と同じ理由
    @Published private(set) var postSheetsClosed = 0

    func postSheetClosed() {
        lastPosted = posting
        // 公開の一覧（探す・地図・ホームのおすすめ）にも先に重ねる（`PostedPhotos.Ledger`・2026-10-16）
        PostedPhotos.Ledger.shared.note(posting)
        posting = []
        postSheetsClosed += 1
    }

    /// 開いている投稿画面で保存が通った写真（保存の応答の行・`UploadViewModel.onSaved`）
    private var posting: [Photo] = []
    /// **直前に閉じた投稿画面**で上がった写真。マイページ・ホームが `postSheetsClosed` を受けたときに
    /// 読み直しを待たずに先に並べる（`PostedPhotos`・2026-10-03）。次に閉じたときに入れ替わる
    private(set) var lastPosted: [Photo] = []

    func notePosted(_ photo: Photo) { posting.append(photo) }

    /// 端末の写真の一冊の「この旅の写真を投稿する」（`DeviceTripBookView`・2026-10-16）。
    /// **「旅の写真から」の流れを、その旅を開いた形で出す**（`RootView`・既存の投稿の流れ）。回数で伝えるのは上と同じ理由
    @Published private(set) var tripImportRequests = 0
    /// 開く旅。流れが受け取ったら消す（`takePendingImportTrip`）
    private(set) var pendingImportTrip: LibraryTrip?

    func openTripImport(_ trip: LibraryTrip) {
        pendingImportTrip = trip
        tripImportRequests += 1
    }

    func takePendingImportTrip() -> LibraryTrip? {
        defer { pendingImportTrip = nil }
        return pendingImportTrip
    }

    /// ①現像の「題・公開範囲を変える」（2026-11-12 札 #543）。**整えた写真を今の投稿の画面に並べて開く**
    /// （`RootView` の投稿のシート・旅の写真から来たときと同じ道）。回数で伝えるのは上と同じ理由
    @Published private(set) var developUploadRequests = 0
    /// 並べる写真と、公開で始めるか、行き先の観光スポット。投稿の画面が受け取ったら消す（`takePendingDevelopUpload`）
    private(set) var pendingDevelopUpload: DevelopUploadRequest?

    /// 整えた写真を投稿の画面で開く頼み
    struct DevelopUploadRequest {
        var photos: [ImagePreparer.Prepared] = []
        var published = DevelopTrips.startsPublic
        /// 旅の見直しの「1枚ずつ直す」（写真は投稿の画面が読む・撮影地とひとことも一緒に渡る・2026-12-28）
        var tripPlan: TripPostPlan? = nil
        /// 行き先の観光スポット（写真の無い観光スポットへの誘い・2026-11-29 `FirstPhotoInvite`）。無ければふつうの投稿
        var spot: UploadSpotTarget? = nil
        /// 開いた投稿の画面で言うこと（「2枚は読み込めませんでした」）。無ければ何も出さない
        var notice: String? = nil
    }

    func openDevelopUpload(_ photos: [ImagePreparer.Prepared], published: Bool, spot: UploadSpotTarget? = nil,
                           notice: String? = nil) {
        pendingDevelopUpload = DevelopUploadRequest(photos: photos, published: published, spot: spot, notice: notice)
        developUploadRequests += 1
    }

    /// 旅の見直しで決めたことを持ったまま、投稿の画面を開く
    func openTripUpload(_ plan: TripPostPlan) {
        pendingDevelopUpload = DevelopUploadRequest(published: plan.published, tripPlan: plan)
        developUploadRequests += 1
    }

    /// 頼みを投稿の画面で開く。**出ているシートを閉じ、閉じきるのを待ってから**（2026-12-30。メニューの中の旅行プランで
    /// 「1枚ずつ直す」を押すと、シートの下で旗だけが立ち、投稿の画面が出なかった）。
    /// 待ちきれなければ `waiting` で1度だけ知らせ、**頼みを持ったまま**、画面が閉じられるのを待って開く（こちらから閉じられない
    /// 画面、マップの行きたい場所のシートなど。前は知らせが消えると、選んだ写真とひとことも消えた）。取り消したら開かない
    static func deliver(_ request: DevelopUploadRequest, tries: Int = 20, closing: @MainActor () -> Void,
                        isFree: @MainActor () -> Bool,
                        sleep: @MainActor () async -> Void = { try? await Task.sleep(nanoseconds: 150_000_000) },
                        present: @MainActor (DevelopUploadRequest) -> Void,
                        waiting: @MainActor () -> Void) async {
        var told = false
        while !(await waitUntilFree(tries: tries, closing: closing, isFree: isFree, sleep: sleep)) {
            guard !Task.isCancelled else { return }
            if !told { waiting() }
            told = true
        }
        present(request)
    }

    func takePendingDevelopUpload() -> DevelopUploadRequest? {
        defer { pendingDevelopUpload = nil }
        return pendingDevelopUpload
    }

    /// **メニュー（≡）のシートを閉じた回数。** メニューから旅行プランを開いて
    /// 変えても、シートの下のホームは画面から消えた扱いにならないので、
    /// ホームの上段の札が古いプランのまま残った。回数で伝えるのは上と同じ理由
    @Published private(set) var menuSheetsClosed = 0

    func menuSheetClosed() { menuSheetsClosed += 1 }

    /// もう一度押したときに合図を出す札
    enum Reselectable {
        case home, map, search
    }

    /// 下の札が押された。**選ばれている札をもう一度押したときだけ**
    /// 合図を出す（別の札から来たときは何もしない＝開き直しで勝手に
    /// 上へ飛ばない・現在地へ引き戻さない・キーボードを出さない）。受け取るのはホームと地図と探す
    func tabTapped(_ tab: Reselectable?, alreadySelected: Bool) {
        // 人が下の札を押した＝探すの出口の続きではない。残っていた語が
        // あとで（詳細から根へ戻ったときなど）勝手に当たらないよう捨てる。
        // `openMap` の移動は札を押さない（RootView が selection を直に書く）ので、ここを通らない。
        // 🔴 **ただし詳細を積んだ地図で「マップ」を押し直した回は捨てない。** iOS が根まで戻し、
        // 待っていた語はその `onAppear` で受け取る（捨てると何も届かない）
        let returnsToMapRoot = alreadySelected && tab == .map && !mapRootOnScreen
        if !returnsToMapRoot { pendingMapQuery = nil }
        guard alreadySelected, let tab else { return }
        switch tab {
        case .home: homeTopRequests += 1
        case .map:
            // 詳細を開いていた回は「地図へ戻る」だけ（iOS がやる）。現在地へは次の1回で
            guard mapRootOnScreen else { return }
            mapLocateRequests += 1
        case .search:
            // 詳細を開いていた回は「探すへ戻る」だけ（iOS がやる）。字を打つのは次の1回
            guard searchRootOnScreen else { return }
            searchFocusRequests += 1
        }
    }
}

/// 人が替わったときに作り直す札の控え（2026-12-28）。
///
/// 🔴 **前に出ていない札の積み重ねは、その場で作り直さない。** 「探す」はこれでも直らなかった（作り直したあとの画面を
/// UI テストが読めない・Mac の回 52274765250 と 52306523456）ので、探すとマップはまだ頼まない（`RootView`）。
/// 前からある2か所（`takeHomeRootReset`、`resetsMapStack`）と同じく、札が前にあるときだけ作り直す
struct StackResets<Tab: Hashable> {
    private(set) var waiting: Set<Tab> = []

    /// 作り直しを頼む。いま前に出ていれば true（その場で作り直す）、出ていなければ控える
    mutating func ask(_ tab: Tab, selected: Tab) -> Bool {
        guard tab != selected else { return true }
        waiting.insert(tab)
        return false
    }

    /// 札が前に出た。控えてあれば true（1回だけ）
    mutating func arrive(at tab: Tab) -> Bool {
        waiting.remove(tab) != nil
    }
}
