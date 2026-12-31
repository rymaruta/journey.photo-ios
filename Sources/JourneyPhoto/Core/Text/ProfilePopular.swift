import Foundation

/// プロフィールの札「人気」の中身と、札を出すかの決まり（2026-12-31 owner）。マイページと人のページで同じ。
///
/// - 中身: 誰でも見られる公開の写真のうち、いいねの付いたものを多い順に 12枚まで。同じ数なら新しい順
///   （`GallerySort.popular`）。非公開、見せる相手を絞った写真、運営が非公開にした写真は入れない。ピン留めは順に効かせない
/// - 札: 公開の写真が 9枚、いいねの付いた写真が 3枚（格子の1段）に満たなければ出さない。わけは画面に書かない
/// - いいねの数は、読んである一覧の数だけを使う。押しても並びは動かず、一覧を読み直したときに変わる
struct ProfilePopular: Equatable {

    static let limit = 12
    static let minimumPublic = 9
    static let minimumLiked = 3

    /// 札の中身
    let photos: [Photo]
    /// 札を出すだけの写真があるか
    let isEnough: Bool

    init(_ all: [Photo]) {
        let open = all.filter { PassExchange.isPublicCard($0) }
        let liked = open.filter { ($0.likes ?? 0) > 0 }
        photos = Array(GallerySort.popular.apply(liked).prefix(Self.limit))
        isEnough = open.count >= Self.minimumPublic && liked.count >= Self.minimumLiked
    }

    /// 札を並べるか。**開いている間は、いいねが減っても消さない**（見ている札が急に無くならない）。離れたら消える。
    /// 写真が1枚も無くなったら（ブロック、ログアウト、写真の削除）開いていても消し、「投稿」へ戻る（`ProfileTabPager`）
    func showsTab(open tab: ProfileTab) -> Bool {
        isEnough || (tab == .popular && !photos.isEmpty)
    }
}
