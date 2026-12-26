import Foundation

/// **会話の「＋」から、自分の写真、行きたい場所、旅行プランを送る**（2026-12-11・札 #875 の 1・
/// Artifact「使いづらい画面の案」の 1「メッセージの会話」・owner 決定）。
///
/// 押す回数（自分の写真を1枚送る）: 今 7 回（会話を閉じる → マイページ → 写真 → 共有 → 相手 → メッセージ → 会話）
/// → 2 回（＋ → 写真）。押せばすぐ送る（選んでから「送る」にすると1回増える。誤って送ったら、
/// 今ある長押しの「送信を取り消す」で戻せる）。
///
/// 🔴 2026-12-11 判断: **サーバーの口は足さない。** 送る道は今あるものを使い回す
/// （旅行プランの札だけは 2026-12-25 に、1通の項目へ `tripPlanId` を足した・札 #877）:
/// - 自分の写真 … 写真の引用（`DMService.send(photoId:)`・サーバーの `dmPhotoQuote`）。画像は渡らない
/// - 行きたい場所 … 観光スポットの頁のリンクだけの文（`DMSpotShare`）。会話では札（`DMSpotCard`）になる
/// - 旅行プラン … 相手を仲間に入れる共有（`TripShareService.share(planId:with:)`）と、それを知らせる1通
///   （2026-12-25 札 #877 から、押すとプランを開ける札・`DMService.send(tripPlanId:)`・サーバーの `dmTripPlanQuote`）
///
/// 送れるのは**自分の物だけ**（CLAUDE.md「他人の写真は、その人のもの」）。写真は自分の、全体に公開した写真
/// （`CollectionScreen.isShareable`）、旅行プランは自分が作ったプランだけ（共有は持ち主しかできない）。
/// 端末の写真を新しく送る口は作らない。
///
/// **承認前の会話（自分が始めて、相手がまだ話していない）では ＋ を押せない。** ＋ から送るのは自分の写真や場所で、
/// サーバーは承認前にリンクと、相手自身のもの以外の写真を断る（`dm.ts` の `requestUrl`・`requestPhoto`・札 #883）。
/// 欄の上の案内が「送れるのは3通まで」と言っている
enum DMAttach {

    /// トレイの3つの札（模型の順）
    enum Tab: String, CaseIterable, Identifiable {
        case photo, wish, plan

        var id: String { rawValue }

        var title: String {
            switch self {
            case .photo: return L("自分の写真", "My photos")
            case .wish: return L("行きたい場所", "Want to go")
            case .plan: return L("旅行プラン", "Trip plans")
            }
        }
    }

    /// 札ごとの読み込み。**読めなかったときに空と言い切らない**（CLAUDE.md「よく出る指摘」）
    enum Load<Item: Equatable>: Equatable {
        case loading
        case loaded([Item])
        case failed

        /// 前に読めた分（圏外でも出す）。まだ読めていなければ nil
        var items: [Item]? {
            if case .loaded(let items) = self { return items }
            return nil
        }
    }

    /// ＋ を押せるか。送れる会話で、承認前（自分が始めた・まだ会話が無い）ではないとき。
    /// 受け取ったリクエストは返信が承認になるので送れる（サーバーも写真とリンクを通す）
    static func canAttach(canSend: Bool, isNew: Bool, remaining: Int?) -> Bool {
        canSend && !isNew && remaining == nil
    }

    // MARK: 自分の写真

    /// 並べる写真。**自分の写真（`PhotoOwnership`）のうち、全体に公開したものだけ**。読み込み口が自分の写真の口でも、
    /// ここでもう一度持ち主を確かめる（CLAUDE.md「他人の写真は、その人のもの」・持ち主の分からない写真は落とす）。
    /// 公開を絞った写真と下書きは相手が開けないので出さない。並びは受け取った順（新しい順）
    static func photos(_ fetched: [Photo], me: String?) -> [Photo] {
        PhotoOwnership.mine(fetched, me: me).filter(CollectionScreen.isShareable)
    }

    /// 送れる写真が無いときの訳。自分の写真が1枚も無い（投稿を勧める）か、全体に公開した写真が無いか
    enum PhotoEmpty: Equatable { case noPosts, noPublic }

    static func photoEmpty(_ fetched: [Photo], me: String?) -> PhotoEmpty {
        PhotoOwnership.mine(fetched, me: me).isEmpty ? .noPosts : .noPublic
    }

    /// 送った直後に会話へ出す写真の札（サーバーの答えを待たずに出す。答えが来たら置き換わる）
    static func photoQuote(_ photo: Photo, me: String?) -> DMPhotoQuote {
        let title = photo.displayTitle
        let location = photo.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        return DMPhotoQuote(id: photo.id, state: "live", src: photo.gridImageURL?.absoluteString,
                            title: title.isEmpty ? nil : title,
                            location: location?.isEmpty == false ? location : nil, ownerId: me)
    }

    // MARK: 行きたい場所

    /// 行きたい場所の1行（観光スポットだけ）
    struct Spot: Equatable, Identifiable {
        let slug: String
        let name: String
        let region: String?
        let image: SpotImage?
        /// 送る頁のリンク（公開の観光スポットだけ・`SpotScreen.pageURL`）
        let pageURL: URL

        var id: String { slug }
    }

    /// 送れる行きたい場所。**公開の観光スポットだけ**（頁の無い下書き・索引に無い鍵・撮影地は送れない
    /// ——会話の札は観光スポットの頁のリンクから作る）。並びはマイページの一覧と同じ（`OfficialWishlist.rows`）
    static func spots(keys: Set<String>, index: [OfficialSpot], siteBase: URL) -> [Spot] {
        OfficialWishlist.rows(keys: keys, index: index).compactMap { row in
            guard let spot = row.spot,
                  let url = SpotScreen.pageURL(slug: spot.slug, isDraft: spot.isDraft, siteBase: siteBase) else { return nil }
            return Spot(slug: spot.slug, name: spot.name, region: spot.regionLabel, image: spot.photo, pageURL: url)
        }
    }

    // MARK: 旅行プラン

    /// 送れる旅行プラン。**自分が作ったものだけ**（共有はサーバーが持ち主にしか許さない）
    static func plans(_ plans: [TripPlan], me: String?) -> [TripPlan] {
        guard let me else { return [] }
        return plans.filter { $0.share == nil || $0.share?.isOwner(me) == true }
    }

    /// プランの題（無題は「無題のプラン」）
    static func planTitle(_ plan: TripPlan) -> String {
        plan.displayTitle
    }

    /// プランを共有したあとに会話へ送る1通の `text`。**古いアプリと Web 向けの文**（札を知らないアプリはこの文を吹き出しに出す）。
    /// 2026-12-25（札 #877）: 新しいアプリは `tripPlanId` つきで送り、受け取る側は札（`DMTripPlanCard`）を端末の言葉で組んで出す
    static func planMessage(_ plan: TripPlan) -> String {
        L("旅行プラン「\(planTitle(plan))」を共有しました", "I shared the trip \u{201C}\(planTitle(plan))\u{201D} with you")
    }

    /// 送った直後に会話へ出す旅行プランの札（サーバーの答えを待たずに出す。答えが来たら置き換わる）。題・期間・か所の数だけ
    static func planQuote(_ plan: TripPlan) -> DMTripPlanQuote {
        DMTripPlanQuote(id: plan.planId, state: "live", title: planTitle(plan),
                        start: plan.startDate, end: plan.endDate, places: plan.itemCount)
    }

    /// 旅行プランの札の上の1行（押す前に何が起きるか）。確かめのダイアログは出さない
    static func planShareNote(peerName: String) -> String {
        L("共有すると、\(peerName)さんもこのプランを見て編集できます",
          "Once shared, \(peerName) can also view and edit the plan.")
    }

    /// 旅行プランを共有できないときの1行（承認前のリクエストなど）。共有できるなら nil。
    /// 門は今の入口（作ったプランの「[名前] と共有する」・`DMConversationView.tripSharePeer`）と同じ
    static func planShareLock(canShare: Bool) -> String? {
        canShare ? nil : L("承認すると共有できます", "You can share once you accept.")
    }

    /// 旅行プランを共有できる会話か。**今の入口（作ったプランの「[名前] と共有する」）と同じ門**:
    /// 受け取った承認前のリクエストではなく、相手がいて、まだ会話が無いのではなく、退会しておらず、承認済み（`inbox`）で、
    /// 自分が始めた承認前（残りの通数がある）でもない（サーバーの `tripShare.ts` の `canShareDirectly`）。
    /// 会話の画面の `tripSharePeer` も、トレイの札も、送る処理もここだけを呼ぶ
    static func canSharePlan(incomingRequest: Bool, hasPeer: Bool, isNew: Bool, deletedPeer: Bool,
                             state: DMEntryState?, remaining: Int?) -> Bool {
        !incomingRequest && hasPeer && !isNew && !deletedPeer && state == .inbox && remaining == nil
    }

    /// トレイから次の1通を送り始められるか（「＋」を押せる会話で、圏外でなく、送っている最中でない）。
    /// 旅行プランの共有を待つ間も止まる: 共有の前に知らせの1通を控えに入れる（送っている最中になる）ので。
    /// トレイの `enabled` も、送り始める処理の門も、ここだけを呼ぶ
    static func canBegin(canAttach: Bool, offline: Bool, sending: Bool) -> Bool {
        canAttach && !offline && !sending
    }

    /// 「＋」から送った1通が断られた・送れなかったときの欄の上の文。**断りの種類ごとの文を先に出す**
    /// （`requestTripPlan`・`tripPlanNotFound` なども `DMText.refusal` の文）。旅行プランの共有は通ったのに知らせの1通が
    /// 送れなかったら、その文に共有できたことを添える（黙って断りだけにすると、共有も失敗したと思わせる）
    static func refusalText(_ error: Error, planShared: Bool) -> String {
        let base = DMSpotShare.failureText(error)
        return planShared ? base + "\u{2002}" + planSharedSuffix : base
    }

    static var planSharedSuffix: String { L("プランは共有しました。", "The plan was shared.") }

    // MARK: 言葉

    static var plusLabel: String { L("写真や場所を送る", "Send photos or places") }
    /// ＋ を押せないときの読み上げ（承認前）
    static var lockedHint: String {
        L("承認されると、写真や行きたい場所を送れます", "Once they accept, you can send photos and places.")
    }
    static var sendLabel: String { L("送る", "Send") }
    static var shareLabel: String { L("共有", "Share") }
    /// 写真の札の上の1行（押す前に何が起きるか・押せばすぐ送る）
    static var photoHint: String { L("押すとすぐ送ります", "Tap a photo to send it right away.") }
    static var noPublicPhotosTitle: String { L("全体に公開した写真がありません", "No public photos") }
    static var noPublicPhotosMessage: String {
        L("全体に公開した写真を、ここから送れます", "Photos shared with everyone can be sent from here.")
    }
    static var emptyPhotosTitle: String { L("まだ投稿がありません", "No posts yet") }
    static var emptyPhotosMessage: String { L("投稿した写真を、ここから送れます", "Photos you post can be sent from here.") }
    static var emptyWishTitle: String { L("行きたい場所はまだありません", "No places saved yet") }
    static var emptyWishMessage: String {
        L("観光スポットで「行きたい」を押すと、ここから送れます", "Tap \u{201C}Want to go\u{201D} on a spot to send it from here.")
    }
    static var emptyPlanTitle: String { L("旅行プランはまだありません", "No trip plans yet") }
    static var emptyPlanMessage: String {
        L("自分で作った旅行プランを、ここから送れます", "Trip plans you make can be sent from here.")
    }
    /// 旅行プランが0件のとき「旅行プランを作る」を出すか。共有できない会話では、作っても送れないので出さない
    static func offersMakePlan(lock: String?) -> Bool { lock == nil }
    static var failedTitle: String { L("読み込めませんでした", "Couldn't load") }
    static var failedMessage: String { L("通信が途切れたようです", "The connection seems to have dropped.") }
}
