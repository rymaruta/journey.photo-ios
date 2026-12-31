import Foundation

/// 退会した人の、この端末に残っている控えを消す。
///
/// 🔴 **退会しても端末に本人の控えが残っていた。** 控えは人ごとの鍵に分けて
/// あるので次の人には見えないが、消えるべきもの（いいね・保存・行きたい場所・
/// ブロック・参加したアルバム・見たストーリー・すれちがいの帳・最近の曲・最近の検索・ストーリーと写真の投稿の書きかけ
/// とその画像・登録の確認の控え・通知の設定・サーバーの AI への同意・投稿の「撮影地の位置を付ける」・前の投稿で選んだ公開範囲・ホームの札から開いた一冊の印・電波なしで使える旅・スタンプ帳の道の駅の段・送れなかったメッセージ・送れていない旅行プランの直し・自分のフィルム）が端末に残り続けていた。
/// 審査 5.1.1(v) の「アカウントの削除」は、端末に残した本人のデータも含む。
///
/// **鍵の形は各控えが持つ**（ここで綴りを写すと、片方だけ変えたときに
/// 消し損ねる）。ここは呼ぶ順番を1か所にまとめるだけ。
/// 人ごとの鍵を持つ型がここに無ければ `Tools/check-config.py` が落ちる。
@MainActor
enum AccountLocalData {

    /// - Parameters:
    ///   - userId: 退会した人
    ///   - username: Cognito のユーザー名（登録のときの UUID）。登録の確認の
    ///     控え（鍵はメールのハッシュ `jp_pending_<指紋>`。中身のユーザー名で探す）を探すのに使う。取れなければ nil
    ///   - defaults: 試験で差し替える
    ///   - draftDirectory: ストーリー・写真の投稿の書きかけの画像の置き場（試験で差し替える）
    ///   - offlineTripsRoot: 電波なしで使える旅の置き場（試験で差し替える）
    ///   - passRoot: すれちがいの帳の置き場（試験で差し替える）
    ///   - feedbackRoot: 意見箱の送れていない下書きの置き場（試験で差し替える）
    ///   - dmOutboxRoot: 送れなかったメッセージの置き場（試験で差し替える）
    ///   - michiStampsRoot: 道の駅のスタンプの台帳の置き場（試験で差し替える）
    ///   - ownFilmsRoot: 自分のフィルムの置き場（試験で差し替える）
    ///   - bodyStore: 読んだ観光スポットの本文の置き場（試験で差し替える）
    static func remove(userId: String, username: String?,
                       defaults: UserDefaults = .standard,
                       draftDirectory: URL? = nil,
                       offlineTripsRoot: URL? = nil,
                       passRoot: URL? = nil,
                       feedbackRoot: URL? = nil,
                       dmOutboxRoot: URL? = nil,
                       michiStampsRoot: URL? = nil,
                       ownFilmsRoot: URL? = nil,
                       bodyStore: SpotBodyStore = SpotBodyStore()) {
        guard !userId.isEmpty else { return }
        // 🔴 **すれちがいの電波を先に止める**（2026-10-16）。止めないと、消した後も前の乗車券を出し続け、
        // 手元に持っている帳が次の保存で書き戻される
        if PassStore.shared.userId == userId {
            PassStore.shared.use(userId: nil)
            PassCoordinator.shared.refresh()
        }
        FavoritesStore(defaults: defaults).removeData(for: userId)
        SavedPhotosStore(defaults: defaults).removeData(for: userId)
        ModerationStore(defaults: defaults).removeData(for: userId)
        WishlistStore(defaults: defaults).removeData(for: userId)
        SiteMenuDotMemory(defaults: defaults).removeData(for: userId)
        // AI で作った旅行プランの「まだ見ていない」印（札 #621）
        TripAIUnseen.removeData(for: userId, defaults: defaults)
        // 旅行プランの一覧の「AI で作る」のカードの枚数と残りの回数の控え（2026-12-27）
        TripAIEntryMemory(defaults: defaults).removeData(for: userId)
        JoinedAlbumsStore(defaults: defaults).removeData(for: userId)
        SeenStoriesStore(defaults: defaults).removeData(for: userId)
        // ホームのストーリーの列に、前回だれかいたか（2026-12-29）
        StoryRowMemory(defaults: defaults).removeData(for: userId)
        RecentSongsStore(defaults: defaults).removeData(for: userId)
        // 探すの「最近の検索」（2026-11-14）
        RecentSearchesStore(defaults: defaults).removeData(for: userId)
        // スタンプ帳の道の駅の段の台帳と切り出した絵（札 #829・端末だけに置いている）
        MichiStampStore.removeData(for: userId, root: michiStampsRoot, defaults: defaults)
        // 探すの「場所から探す」が覚えたもの（県を開いた回数・最近見た観光スポット・並び・2026-12-02 札 #797）
        PrefectureViewLog(defaults: defaults).removeData(for: userId)
        RecentSpotsStore(defaults: defaults).removeData(for: userId)
        SpotListSortStore(defaults: defaults).removeData(for: userId)
        // 探すの「AI に頼む」の答えの控え（2026-11-20・札 #652）
        AskHistoryStore(defaults: defaults).removeAll(userId: userId)
        // サーバーの AI への同意（札 #826・2026-12-04。人ごとの鍵）
        AIServerConsent.removeData(for: userId, defaults: defaults)
        // 写真を AI に見せる同意と、答えの控え、上限の休み（2026-12-26）
        PhotoPlaceConsent.removeData(for: userId, defaults: defaults)
        PhotoPlaceAI.removeData(for: userId, defaults: defaults)
        // 投稿の撮影地の候補に出す「最近使った撮影地」（2026-11-16・A11）
        RecentSearchesStore.places(defaults: defaults).removeData(for: userId)
        StoryDraftStore(defaults: defaults, directory: draftDirectory).removeData(for: userId)
        StoryDraftStore(defaults: defaults, directory: draftDirectory, slot: .auto).removeData(for: userId)
        // 下書きを複数持つ形（2026-10-29・#400）: ストーリーと投稿の下書きを全部。**ログアウトでは消さない**
        // （人ごとの鍵で残り、同じ人が入り直すと戻る）——消すのは退会のときだけ
        StoryDraftStore.removeAllEntries(for: userId, defaults: defaults, directory: draftDirectory)
        UploadDraftStore(defaults: defaults, directory: draftDirectory).removeAllEntries(for: userId)
        DraftViewPreference(defaults: defaults).removeData(for: userId)
        // 写真の投稿の下書きとその画像（2026-10-11）
        UploadDraftStore(defaults: defaults, directory: draftDirectory).removeData(for: userId)
        // 自動で残した書きかけ・送信の控え（別の枠・2026-10-16）
        UploadDraftStore(defaults: defaults, directory: draftDirectory, slot: .auto).removeData(for: userId)
        // 送信の控え（投稿ごと・`send:<userId>:<ID>`）を全部。画像の頭も
        UploadDraftStore(defaults: defaults, directory: draftDirectory).removeAllJournals(for: userId)
        // 投稿の「撮影地の位置を付ける」の選んだ値（2026-10-18）
        UploadLocationPreference(defaults: defaults).removeData(for: userId)
        // 前の投稿で選んだ公開範囲（2026-12-30）
        UploadAudiencePreference(defaults: defaults).removeData(for: userId)
        // ストーリーの「24時間後も自分用に残す」の選んだ値（2026-11-11）
        StoryArchivePreference(defaults: defaults).removeData(for: userId)
        // 旅のストーリーをまとめる提案で、断った・まとめた束（2026-12-22・板 43h）
        StoryTripHighlightStore(defaults: defaults).removeData(for: userId)
        // グループの「同じ日に撮ったあなたの写真」の札を閉じた日（2026-12-22）
        GroupPhotoShareStore(defaults: defaults).removeData(for: userId)
        OpenedTripBooks(defaults: defaults).removeData(for: userId)
        // 旅の一冊に付けた名前（2026-12-28）
        TripBookNames(defaults: defaults).removeData(for: userId)
        // ホームの上の札に出さない旅・消すのを待っている旅行プラン（2026-11-12）
        HomeHiddenTrips(defaults: defaults).removeData(for: userId)
        TripPlanRemovalQueue.removeData(for: userId, defaults: defaults)
        // 旅行プランを作る途中の書きかけ（2026-12-22）
        TripCreateDraftStore(defaults: defaults).removeData(for: userId)
        // まだ送れていない旅行プランの直し（2026-12-22）
        TripPlanUnsentStore(defaults: defaults).removeData(for: userId)
        FollowingSeenStore(defaults: defaults).removeData(for: userId)
        // 行った県マップの記録（県ごとの行った日・外した候補・祝いを見せた周・2026-11-08・札 #503）
        VisitedPrefectureStore(defaults: defaults).removeData(for: userId)
        PushCenter.removeLocalData(for: userId, defaults: defaults)
        // 電波なしで使える旅（作例・地図の画像とメモ）
        OfflineTripStore.removeData(for: userId, root: offlineTripsRoot, defaults: defaults)
        // すれちがいの帳と設定（受け取ったカード・乗車券・ひとこと）
        PassStore.removeData(for: userId, root: passRoot, defaults: defaults)
        // 意見箱の送れていない下書き（2026-11-11 札 #546）
        FeedbackOutbox(root: feedbackRoot).removeData(for: userId)
        // 送れなかったメッセージ（1対1とグループ・2026-12-22）
        DMOutboxStore(root: dmOutboxRoot).removeData(for: userId)
        // 旅のトランク（2026-10-17）: 入口を出すかの覚え・古び方の区切りの知らせを出した印
        TrunkAvailability.removeData(for: userId, defaults: defaults)
        // 回す箱の正面の絵の端末の置き場（2026-11-11・貼ったラベルの地名が描かれている）
        TrunkSpinDiskCache.removeAll()
        // 読んだ観光スポットの本文（2026-12-26・公開の文だが、何を開いた端末かが分かる）
        bodyStore.removeAll()
        // 写真の編集の「自分のフィルム」（2026-12-29）
        OwnFilmStore.removeData(for: userId, root: ownFilmsRoot)
        TrunkTicketSyncRule.removeData(for: userId, defaults: defaults)
        // はじめての硬貨をもらった印（2026-10-18）
        TrunkWelcome.removeData(for: userId, defaults: defaults)
        // かけらを硬貨に替えた知らせを出した印（2026-11-29・札 #763）
        TrunkFragmentsNotice.removeData(for: userId, defaults: defaults)
        // アイコン・カバーのお礼の控えと「この1枚をカバーに」の覚え（#304・2026-10-18）
        ProfileReward.removeData(for: userId, defaults: defaults)
        CoverOfferStore.removeData(for: userId, defaults: defaults)
        // 初期ユーザー章の全画面を出した回数・終えた印（人ごと・2026-11-07）
        defaults.removeObject(forKey: FoundingGiftGate.shownKey(userId))
        defaults.removeObject(forKey: FoundingGiftGate.doneKey(userId))
        // 前に見たメダルの段（`MedalEarnedCenter`）
        defaults.removeObject(forKey: MedalEarnedCenter.key(userId))
        defaults.removeObject(forKey: MedalEarnedCenter.shownKey(userId))
        defaults.removeObject(forKey: TrunkAgingNotice.key(userId))
        defaults.removeObject(forKey: TrunkWrinkles.key(userId))
        // 写真で作るキャンピングカー（とおまわり号）の、端末に残った控え（2026-11-23 に機能を消した・札 #709）
        LeftoverCamperData.removeData(for: userId, defaults: defaults)
        // はじめてのいいね・コメントを祝った印（2026-11-08）
        FirstReaction.removeData(for: userId, defaults: defaults)
        // 友達の行きたい場所の札の印と、「行きたい場所に行けました」を知らせた鍵（2026-11-23・札 #710）
        FriendWishMemory(defaults: defaults).removeAll(for: userId)
        WishVisitMemory(defaults: defaults).removeAll(for: userId)
        // 写真の無い観光スポットへの誘いで、押した・出さないを選んだ観光スポット（2026-11-29・`FirstPhotoInvite`）
        FirstPhotoInviteMemory(defaults: defaults).removeAll(for: userId)
        // ホームの見方、発見フィードで見た写真と出さない写真（2026-12-16・頁31）
        DiscoverFeedMemory(defaults: defaults).removeAll(for: userId)
        // ホームの札と輪の控え（現像室の進み具合・1年前の輪を見た日と出した日・留守の間のまとめ・行きたい場所の近く・2026-12-22）
        DevelopProgressStore(defaults: defaults).removeData(for: userId)
        YearAgoRingStore(defaults: defaults).removeData(for: userId)
        AwayDigestMemory(defaults: defaults).removeData(for: userId)
        NearbyWish.removeData(for: userId, defaults: defaults)
        // 運営の画面の確認と操作の記録（2026-12-22）
        AdminDeviceStore.removeData(for: userId, defaults: defaults)
        // 共有のために書いた旅の一冊の画像（表紙の写真を含む）
        TripBookCard.removeAll()
        if let username, !username.isEmpty {
            PendingVerificationStore(defaults: defaults).forget(username: username)
        }
    }
}

/// とおまわり号（写真で作るキャンピングカー）の、端末に残った控えの鍵（2026-11-23 判断・札 #709）。
///
/// 機能は消した（戻すには枝 `archive/camper`（1d8dbfc251b0）から）が、前の版で使った人の端末には
/// 飾り・「届いた」の印・部屋の家具の配置が残っている。退会のときに消すため、**鍵の名前だけ**をここに残す
/// （前の `CamperStore`・`CamperRoomStore`・`CamperRoomSeenStore`・`CamperServerState` の鍵と同じ綴り）
enum LeftoverCamperData {

    /// 部屋の種類（前の `CamperRoomKind` の rawValue）
    nonisolated static let rooms = ["car", "sideRear", "sideFront", "porch", "locker", "loft", "bunk", "trailer"]

    /// その人の鍵（飾り・「届いた」を見せた印・届いた部品の受け箱・部屋ごとの家具の配置・新しい家具を見た印）
    nonisolated static func keys(for userId: String) -> [String] {
        ["camper.loadout.\(userId)", "camper.seen.\(userId)", "camper.inbox.\(userId)", "camper.room.seen.\(userId)"]
            + rooms.map { "camper.room.\(userId).\($0)" }
    }

    static func removeData(for userId: String, defaults: UserDefaults = .standard) {
        for key in keys(for: userId) { defaults.removeObject(forKey: key) }
    }

    /// 人ごとではない、端末全体の鍵（前の `CamperRoomCoach.key` の手引きを見た印と、
    /// `CamperRoomPanelSplit` の編集の板の高さの割合）。退会では消えないので、起動のときに1回だけ消す
    nonisolated static let deviceKeys = ["camper.room.coach.v1", "camper.room.editPanelFraction"]

    /// 端末全体の鍵を消し終えた印（2回目からは何もしない）
    nonisolated static let deviceKeysClearedKey = "leftover.camper.deviceKeysCleared.v1"

    /// 起動のときに呼ぶ。**1回だけ**、端末全体の鍵（`deviceKeys`）だけを消す（人ごとの鍵は退会のときに消す）
    static func removeDeviceDataOnce(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: deviceKeysClearedKey) else { return }
        for key in deviceKeys { defaults.removeObject(forKey: key) }
        defaults.set(true, forKey: deviceKeysClearedKey)
    }
}

/// お知らせの、返していないコメントをまとめて返す画面が残した控え（返した、返さないと決めたコメントの id）。
/// 画面は 2026-12-30 に消した。前の版で使った人の端末に残っているので、起動のときに1回だけ、全員の分を消す
enum LeftoverCommentReplies {

    /// 前の鍵は `comments.settled.<userId>`
    nonisolated static let keyPrefix = "comments.settled."
    /// 消し終えた印（2回目からは何もしない）
    nonisolated static let clearedKey = "leftover.commentReplies.cleared.v1"

    static func removeOnce(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: clearedKey) else { return }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
            defaults.removeObject(forKey: key)
        }
        defaults.set(true, forKey: clearedKey)
    }
}
