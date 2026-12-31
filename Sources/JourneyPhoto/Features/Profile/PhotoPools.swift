import Foundation

/// 保存した写真・いいねした写真を引き当てる先（`LikedPhotos.resolve`）。**公開一覧と自分の写真**。
/// 2つの画面（`FavoritesView`・マイページの「保存」）で同じ先を使う。マイページは自分の写真を
/// `MyPageViewModel.photos` で既に持っているので、公開一覧だけをここの外で読む
@MainActor
enum PhotoPools {

    struct Loaded {
        /// 公開一覧。取れなければ nil
        var feed: [Photo]?
        /// 自分の写真（非公開も、日常も含む）。未ログイン・取れなければ nil
        var mine: [Photo]?
    }

    /// 自分の写真は**鍵が要る**ので、ログイン中だけ聞く。
    static func load(_ environment: AppEnvironment, signedIn: Bool, force: Bool = false) async -> Loaded {
        async let feedTask = environment.gallery.fetchPhotos(force: force)
        var mine: [Photo]?
        if signedIn {
            mine = try? await environment.photos.allMyPhotos()
        }
        let feed = try? await feedTask
        return Loaded(feed: feed, mine: mine)
    }
}
