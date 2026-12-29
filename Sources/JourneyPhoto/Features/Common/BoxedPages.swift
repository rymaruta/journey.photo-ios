import SwiftUI

// 箱に入れて積む、よく開く画面（2026-12-28・`PageBox`）。
//
// 人のページ、写真の詳細、会話は、状態と自分の行き先（`navigationDestination`）を持つ。直に積むと、起動して間もない間に
// 描き直しの輪が止まらなくなる形（`PageBox` の注記）なので、積む側はここの箱を持つ

/// 開いたあとに替わる中身が無い画面の `Input`
struct NoPageInput: Equatable {}

extension PageBox where Target.Input == NoPageInput {
    convenience init(_ target: Target) { self.init(target: target, input: NoPageInput()) }

    static func opening(_ target: Target, over current: PageBox?) -> PageBox {
        opening(target, over: current, with: NoPageInput())
    }
}

extension View {
    /// 開いたあとに替わる中身が無い画面を、箱で積む
    func boxedDestination<Target: BoxedPage>(item: Binding<PageBox<Target>?>) -> some View where Target.Input == NoPageInput {
        navigationDestination(item: item) { PageHost(box: $0) }
    }
}

/// 人のページ
struct PersonPage: BoxedPage {
    let userId: String
    /// その人との会話から開いた（`UserProfileView.fromConversation`）
    var fromConversation = false

    func page(_ input: NoPageInput) -> some View {
        UserProfileView(userId: userId, fromConversation: fromConversation)
    }
}

/// 会話の写真の札から開く写真の詳細
struct ConversationPhotoPage: BoxedPage {
    let photo: Photo
    let fromPublicFeed: Bool
    /// 1対1の会話の相手（同じ相手の「メッセージ」を押したら来た会話へ戻す・`PhotoDetailView.fromConversationPeer`）
    var peerId: String?

    func page(_ input: NoPageInput) -> some View {
        PhotoDetailView(photo: photo, fromPublicFeed: fromPublicFeed, fromConversationPeer: peerId)
    }
}

/// 1対1の会話
struct ConversationPage: BoxedPage {
    let conversationId: String
    var startingWith: DMPeerSeed?
    var openedAfterAccept = false

    func page(_ input: NoPageInput) -> some View {
        DMConversationView(conversationId: conversationId, startingWith: startingWith, openedAfterAccept: openedAfterAccept)
    }
}

/// サイトのリンクの先（ホームと会話で同じ）
struct SiteLinkPage: BoxedPage {
    let target: SiteLinkTarget
    /// 1対1の会話の本文から開いたとき、その相手（この人の頁と写真から「メッセージ」を押したら、元の会話へ戻る）
    var peerId: String?

    /// 観光スポットの頁に渡す公開写真。会話からは渡せる物が無い（頁が自分で読む）
    struct Input: Equatable {
        var photos: [Photo] = []
        var photosKnown = false
    }

    func page(_ input: Input) -> some View {
        switch target {
        case .spot(let opened):
            OfficialSpotView(spot: opened.spot, spots: opened.spots, photos: input.photos, photosKnown: input.photosKnown)
        case .photo(let opened):
            PhotoDetailView(photo: opened.photo, fromPublicFeed: opened.fromPublicFeed, fromConversationPeer: peerId)
        case .person(let userId):
            UserProfileView(userId: userId, fromConversation: userId == peerId)
        }
    }
}
