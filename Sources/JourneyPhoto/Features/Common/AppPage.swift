import SwiftUI

/// あちこちの画面から積む、状態と自分の行き先を持つ画面（人の頁、写真の詳細、会話など）。
///
/// どれも、画面の値を作るたびに中の状態の参照が新しくなる。直に積むと、起動して間もない間に描き直しの輪が止まらず、
/// 主スレッドが返らなくなる形になる（`PageBox`）。リンクや知らせから開いた直後がちょうどその時間に当たるので、箱で積む
enum AppPage: BoxedPage {
    /// 人の頁。`peerId` は開いた会話の相手（同じ人なら「メッセージ」で元の会話へ戻る）
    case person(String, peerId: String? = nil)
    /// 写真の詳細。`context` は同じ一覧に並んでいた写真（大きく見るときに左右へ送る。無ければその1枚だけ）
    case photo(LinkedPhoto, peerId: String? = nil, context: [Photo] = [])
    case spot(RequestedSpot)
    /// 1対1の会話。`startingWith` はまだ会話が無くても開くための相手、`accepted` はリクエストを承認した直後
    case conversation(String, startingWith: DMPeerSeed? = nil, accepted: Bool = false)
    /// バッジの棚。プロフィールは開いた頁が読み終えていたもの
    case badges(BadgeShelfView.Mode, UserProfile?)
    case tripPlans
    /// 旅の知らせから開いた旅
    case trip(TripPageTarget)
    /// すれちがい帳
    case passBook
    /// 行った県の地図
    case visitedMap

    /// サイトのリンクを引き当てた先。`peerId` は、1対1の会話の本文から開いたときの相手
    init(_ target: SiteLinkTarget, peerId: String? = nil) {
        switch target {
        case .spot(let spot): self = .spot(spot)
        case .photo(let photo): self = .photo(photo, peerId: peerId)
        case .person(let userId): self = .person(userId, peerId: peerId)
        }
    }

    private var trip: TripPageTarget? {
        if case .trip(let target) = self { return target }
        return nil
    }

    /// - Parameter input: 観光スポットの頁に渡す写真（開いたあとに届いた分も。ホームだけが渡し、ほかは頁が自分で読む）
    func page(_ input: SpotPageInput) -> some View {
        switch self {
        case .person(let userId, let peerId):
            UserProfileView(userId: userId, fromConversation: userId == peerId)
        case .photo(let opened, let peerId, let context):
            PhotoDetailView(photo: opened.photo, fromPublicFeed: opened.fromPublicFeed, context: context, fromConversationPeer: peerId)
        case .spot(let opened):
            OfficialSpotView(spot: opened.spot, spots: opened.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .conversation(let id, let peer, let accepted):
            DMConversationView(conversationId: id, startingWith: peer, openedAfterAccept: accepted)
        case .badges(let mode, let profile):
            BadgeShelfView(mode: mode, preloaded: profile)
        case .tripPlans, .trip:
            TripPlansPage(trip: trip)
        case .passBook:
            PassBookView()
        case .visitedMap:
            VisitedMapScreen()
        }
    }
}

/// 旅の知らせから開く旅
struct TripPageTarget: Equatable {
    let planId: String
    /// 帰った次の日の知らせ
    let back: Bool
}

/// 旅行プランの一覧か、旅の知らせから開いた旅。前の晩の知らせは日程（旅の日になっていたら「旅のいま」）、
/// 帰った次の日の知らせは帰着済みのプランと、旅の日の写真の見直し
struct TripPlansPage: View {
    let trip: TripPageTarget?

    var body: some View {
        if let trip {
            if trip.back {
                TripPlanOpenView(planId: trip.planId, opensReview: true)
            } else {
                TripNowOpenView(planId: trip.planId)
            }
        } else {
            TripPlansView()
        }
    }
}

extension PageBox where Target == AppPage {
    /// 押した所の箱（写真の一覧を持たない画面から）
    static func opening(_ target: AppPage, over current: PageBox?) -> PageBox {
        opening(target, over: current, with: .none)
    }
}

extension View {
    /// 写真の一覧を持たない画面が `AppPage` を積む
    func boxedDestination(item: Binding<PageBox<AppPage>?>) -> some View {
        boxedDestination(item: item, input: .none)
    }
}

/// 開いたあとに替わる中身が無い画面の `Input`
struct NoPageInput: Equatable {}
