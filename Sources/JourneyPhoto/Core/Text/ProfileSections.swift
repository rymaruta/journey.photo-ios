import Foundation

/// マイページ（モック2）の、**出す／出さないの決まり**。
///
/// 🔴 **この画面は実機の絵で確かめられない**（CI の巡回はログインしない）。
/// 見なくても分かるように、判断だけを画面から出す
/// ——`Shims/` の模型では `View` の中を動かせないので、ここに置いたぶんだけが
/// Linux の `swift test` で確かめられる（`SpotScreen` と同じ判断）。
enum ProfileSections {

    /// マイページの「投稿」に何を出すか
    enum Posts: Equatable {
        /// 写真の並び（下書きの札も同じ並びの先頭）
        case grid
        /// 並びと同じ形の骨組み。**はじめの読み込みだけ**
        case bones
        /// まだ写真が無い
        case empty
    }

    /// 一度読めたあとの読み直し（戻ったとき、引き下げ）では、空の知らせを骨組みに替えない。
    /// 読み直しに失敗した回は上の知らせ1枚だけ（「読めなかった」と「まだ無い」を重ねない）
    static func posts(isEmpty: Bool, isLoading: Bool, hasLoaded: Bool, reloadFailed: Bool) -> Posts {
        guard isEmpty else { return .grid }
        if hasLoaded { return reloadFailed ? .grid : .empty }
        return isLoading ? .bones : .grid
    }

    /// ストーリーハイライトの輪を出すか（モック2-5）。
    ///
    /// - **読み終わるまで出さない。** 先に空の行を出すと、読み終わった
    ///   瞬間に入れ替わってちらつく
    /// - **他人のページで0件なら、行ごと消す。** サーバーは「追っていない人」にも
    ///   0件を返す（`canSeeHighlights`）ので、「見られません」と書くと
    ///   **在ることを教える**ことになる
    /// - **自分のページも0件なら出さない**（2026-12-02 owner 案 A・札 #794）。「新規」の丸だけの列が
    ///   写真の格子を押し下げていた。1件目はプロフィールの編集の「ハイライトを作る」から（`HighlightCreateSection`）
    static func showsHighlights(loaded: Bool, count: Int) -> Bool {
        loaded && count > 0
    }

    /// 「行きたい場所」の札に何を出すか（モック2-6）。
    enum WishlistState: Equatable {
        /// 並べる
        case list
        /// まだ1つも入れていない
        case empty
        /// 入れてあるが、引き当て先（公開一覧）をまだ読み終えていない
        case loading
        /// **入れてあるのに引き当て先が取れていない**（「無い」と言わない）
        case couldNotLoad
    }

    /// 失敗の札（「もう一度」つき）が札の中身に出ているか。出ていれば、上の知らせで同じ失敗を重ねて言わない（2026-12-27 判断）
    /// - Parameter saved: 保存のタブが空のときの理由。写真が並んでいれば nil。`wishlist` と同じく、開いているタブの分だけ計算する
    static func failureCardShown(tab: ProfileTab, saved: @autoclosure () -> LikedPhotos.EmptyState?,
                                 wishlist: @autoclosure () -> WishlistState) -> Bool {
        switch tab {
        case .favorites: return saved() == .unresolved
        case .wishlist: return wishlist() == .couldNotLoad
        default: return false
        }
    }

    /// 「行きたい」の撮影地の行を引き当てる写真。**公開一覧と自分の写真を合わせる**。
    ///
    /// 🔴 **自分の写真だけでは足りない。** 「行きたい」を押すスポットの画面は、
    /// 地図・検索・写真の詳細から**他人の写真で**開くのがふつう（地図は公開一覧を
    /// 読む）。以前は `model.photos`（自分の写真）だけから地点を導いていたので、
    /// 他人の写真の撮影地に押した「行きたい」が**一度もマイページに出なかった**。
    ///
    /// 同じ写真が両方に在る（自分の公開写真）ので **ID で1枚に寄せる**——寄せないと
    /// 地点の枚数が倍になる。**自分の写真を先に採る**（非公開も含む、手元でいちばん新しい姿）
    static func wishlistPool(feed: [Photo], mine: [Photo]) -> [Photo] {
        var seen = Set<String>()
        var pool: [Photo] = []
        for photo in mine + feed where seen.insert(photo.id).inserted {
            pool.append(photo)
        }
        return pool
    }

    /// 「行きたい」に入れた撮影地の行（`wishlistPool` から導いた地点のうち、鍵が入っているもの）
    static func wantedPlaces(keys: Set<String>, feed: [Photo], mine: [Photo]) -> [DerivedSpot.Place] {
        wantedPlaces(keys: keys, pool: wishlistPool(feed: feed, mine: mine))
    }

    /// 引き当て先を先に絞った（ブロック・通報を外した）束から導く。
    ///
    /// 鍵（スラッグ）で1行に寄せた地点から引く（`DerivedSpot.allMergedBySlug`・旅行プランと同じ行）
    static func wantedPlaces(keys: Set<String>, pool: [Photo]) -> [DerivedSpot.Place] {
        DerivedSpot.allMergedBySlug(in: pool).filter { keys.contains($0.slug) }
    }

    /// 並べられた行が覚えている鍵より少なく、**引き当て先が取れていない**。
    /// 一部だけ自分の写真で見つかった回に、欠けた行を黙って落とさない（一行添える）
    static func wishlistPartlyMissing(shownCount: Int, savedIdCount: Int, sourceFailed: Bool) -> Bool {
        sourceFailed && shownCount < savedIdCount
    }

    /// - Parameters:
    ///   - wantedCount: 突き合わせて残った件数。**撮影地の行と台帳のスポットの行
    ///     （`OfficialWishlist.rows`）を足したもの**——スポットだけ入れた人を
    ///     「まだ無い」にしない
    ///   - savedIdCount: 控え（`WishlistStore`）が持っている鍵の数
    ///   - loaded: 引き当て先（公開一覧）を読み終えたか
    ///   - sourceFailed: 引き当て先（公開一覧）の最後の読み込みが失敗したか
    ///   - spots: 名前がまだ分からない観光スポットの読み具合（`WishSpotIndex.Listing.phase`。無ければ `.current`）
    ///
    /// 🔴 **「まだ無い」と「取れていない」を分ける。** 入れた覚えがあるのに
    /// 「まだありません」と出ると、消えたように見える。
    ///
    /// 🔴 **「取れていない」は読み込みの失敗で決める。件数の食い違いでは決めない。**
    /// 以前は「導いた地点が0件なら取れていない」と見ていたので、写真を1枚も
    /// 上げていない人（地点0件）は、公開一覧が取れていても「写真の一覧を取れません
    /// でした」と出ていた。逆に自分の写真が1枚でもあれば、公開一覧が取れていなくても
    /// 「まだありません」と言っていた
    static func wishlist(wantedCount: Int, savedIdCount: Int, loaded: Bool, sourceFailed: Bool,
                         spots: WishSpotIndex.Phase = .current) -> WishlistState {
        if spots == .firstRead { return .loading }
        if wantedCount > 0 { return .list }
        guard savedIdCount > 0 else { return .empty }
        // まだ読んでいる観光スポットがあるうちは、失敗と言い切らない
        if spots == .catchingUp { return .loading }
        if sourceFailed || spots == .failed || spots == .retrying { return .couldNotLoad }
        if !loaded { return .loading }
        return .empty
    }
}
