import Foundation

/// 画面の試験（UI テスト）で使う見本の指定。起動の引数（`-JPPreviewUserId <id>` など）で渡し、`UserDefaults` から読む。
///
/// 要るのは、CI が資格情報を持たず、ログインしないと描けない画面や、本番に無い状態の絵が撮れないため。トークンは1つも作らない。
/// どの見本も端末の中だけで、サーバーには何も送らない。
///
/// 🔴 Release では何も効かない。指定を読むのは `flag`、`text`、`number` の3つだけにし、`UserDefaults` をここで直に読まない
/// （TestFlight と App Store に出すのは Release）
enum PreviewSession {

    #if DEBUG
    static let isDebugBuild = true
    #else
    static let isDebugBuild = false
    #endif

    /// 起動の引数の入切（`-<key> YES`）
    static func flag(_ key: String, debug: Bool = isDebugBuild) -> Bool {
        debug && UserDefaults.standard.bool(forKey: key)
    }

    /// 起動の引数の字。前後の空白は落とし、空なら nil
    static func text(_ key: String, debug: Bool = isDebugBuild) -> String? {
        guard debug, let raw = UserDefaults.standard.string(forKey: key)?
            .trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        return raw
    }

    /// 起動の引数の数。無いか、数でなければ 0
    static func number(_ key: String, debug: Bool = isDebugBuild) -> Int {
        debug ? UserDefaults.standard.integer(forKey: key) : 0
    }

    // MARK: - 入り方

    static let defaultsKey = "JPPreviewUserId"

    /// 鍵を持たずに入っている利用者 ID。入っていなければ nil
    static var userId: String? {
        #if DEBUG
        // 登録の続きの形は、まだログインしていない人
        if signUpResume != nil { return nil }
        // App Store の見本は、公開の利用者ではない見本の自分で入る
        return text(defaultsKey) ?? (StoreDemo.isOn ? StoreDemo.userId : nil)
        #else
        return nil
        #endif
    }

    private static var isSignedIn: Bool { userId != nil }

    /// 見本の利用者を管理者として扱う（設定に「管理画面」の行が出る）。中身は見本の通信が答える。
    /// 本物の許しは増えない（許すのはいつもサーバー）
    static var admin: Bool { isSignedIn && localBackend && flag("JPPreviewAdmin") }

    /// 管理画面の入口の端末の確認（Face ID、パスコード）を飛ばす。確認の窓が出ると UI テストが止まるため
    static var skipsDeviceAuth: Bool { flag("JPPreviewSkipDeviceAuth") }

    /// ログイン画面の Apple と Google のボタンを、通信せずに「使える」として描く。覚え（`ExternalSignInMemory`）には書かない
    static var forcesExternalSignIn: Bool { flag("JPPreviewExternalSignIn") }

    /// ログイン画面を、登録した直後の確認コードの画面から開く（パスワードを持つ形）。送り先は見本のメール
    static var opensVerificationCode: Bool { flag("JPPreviewVerificationCode") }

    static let resumeSignUpKey = "JPPreviewResumeSignUp"

    #if DEBUG
    /// 確認コード待ちの登録の続きが端末に残っていることにする（開き直した形。パスワードは無く、コードは5分前に送った）
    static var signUpResume: SignUpResume? {
        guard flag(resumeSignUpKey) else { return nil }
        return SignUpResume(email: PreviewBackend.email, username: PreviewBackend.signUpUsername,
                            codeSentAt: Date().addingTimeInterval(-300))
    }
    #endif

    static let forgetFollowingSeenKey = "JPPreviewForgetFollowingSeen"

    /// 起動のときに、見本の利用者の「フォロー中をどこまで見たか」を空にする。前の試験の「見た」が残ると、
    /// 次の試験でフォロー中の新しい写真の段が出ない
    static func forgetFollowingSeenIfAsked(defaults: UserDefaults = .standard) {
        #if DEBUG
        guard defaults.bool(forKey: forgetFollowingSeenKey),
              let userId = defaults.string(forKey: defaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !userId.isEmpty else { return }
        FollowingSeenStore(defaults: defaults).removeData(for: userId)
        #endif
    }

    // MARK: - 見本の通信

    static let localBackendKey = "JPPreviewLocalBackend"

    /// 鍵の要る口を、端末の中の見本の通信（`PreviewBackend`）に答えさせる。いいね、コメント、投稿などの
    /// 「押せて、結果が画面に出る」を確かめるため。読むだけの公開の口は本物を読む
    static var localBackend: Bool {
        #if DEBUG
        // 登録の続きの形は未ログインでも端末の中で答える（見本のコードを本物の認証へ確かめに行かない）
        guard isSignedIn || signUpResume != nil else { return false }
        // App Store の見本は必ず端末の中で答える
        return StoreDemo.isOn || flag(localBackendKey)
        #else
        return false
        #endif
    }

    static let storiesKey = "JPPreviewStories"

    /// 見本の通信でストーリーの一覧を答える
    static var stories: Bool { localBackend && flag(storiesKey) }

    /// 見本のストーリーの1本に、紹介した写真を付ける
    static var sharedStory: Bool { stories && flag("JPPreviewSharedStory") }

    /// 誰もフォローしていないことにする（フォローする、外すは受けたことにする）
    static var followNone: Bool { localBackend && flag("JPPreviewFollowNone") }

    /// ストーリーの見た人とユーザー検索に、顔写真の無い人を3人返す（顔の頭文字を撮る）
    static var faceSamples: Bool { localBackend && flag("JPPreviewFaceSamples") }

    /// この端末で書いたコメントを、お知らせに「写真へのコメント」として返す
    static var commentNotice: Bool { localBackend && flag("JPPreviewCommentNotice") }

    /// 知らせから来たコメントへ送るだけにして、返信の欄とキーボードを出さない（送る処理とキーボードの影響を分けて測る）
    static var arrivalScrollOnly: Bool { localBackend && flag("JPPreviewArrivalScrollOnly") }

    /// メッセージ（`/dm`）を端末の中で答える
    static var dm: Bool { localBackend && flag("JPPreviewDM") }

    /// 見本の会話に、旅行プランの札の通（見られる、見られない）を足す
    static var dmTripCards: Bool { dm && flag("JPPreviewDMTripCards") }

    /// グループの DM（`/groups`）の答えを足す。無いと 503（口の無いサーバーと同じで、入口が出ない）
    static var groups: Bool { dm && flag("JPPreviewGroups") }

    /// 「視差効果を減らす」の設定で開いたことにする（シミュレーターの設定は UI テストから切り替えられない）
    static var reduceMotion: Bool { localBackend && flag("JPPreviewReduceMotion") }

    /// 「サインインの方法」の答え。`linked`（メールと Apple、Apple は解除できる）か `last`（Apple は最後の1つで解除できない）。
    /// 無いと 503（設定の行が出ない）
    static var signinMethods: String? { localBackend ? text("JPPreviewSigninMethods") : nil }

    // MARK: - 見えない要素に出す値（事実取り）

    /// 起動直後の動きの記録（`PerfRecorder`）を取り、`perf.probe` に出す
    static var perfProbe: Bool { flag("JPPreviewPerfProbe") }

    /// ホームの並びの数と続きの目印を `home.feed.probe` に出す
    static var feedProbe: Bool { flag("JPPreviewFeedProbe") }

    /// 探すの「文で探す」の0件の外し方を `search.reading.probe` に出す
    static var searchReadingProbe: Bool { flag("JPSearchReadingProbe") }

    /// 投稿の入口の切り替えの段と「一覧を見ているか」の順を `createflow.probe` に出す
    static var createFlowProbe: Bool { flag("JPCreateFlowProbe") }

    /// 発見フィードの写真の形と、文字の段の左右の端を `discover.probe` に出す
    static var discoverProbe: Bool { flag("JPDiscoverProbe") }

    /// マイページの札の行と中身の横の払いを、どの指の操作が受けたかを `mypage.tabs.probe` に出す（`ProfileTabSwipeLog`）
    static var tabSwipeProbe: Bool { flag("JPPreviewTabSwipeProbe") }

    /// 写真を大きく見る画面の上下の情報を出しているかを `viewer.chrome.probe` に出す（shown / hidden）。
    /// `accessibilityHidden` では UI テストの木から消えないので、要素の有る無しでは見分けられない
    static var viewerProbe: Bool { flag("JPPreviewViewerProbe") }

    /// 全体の再生器を引いた間の、指の位置を受けた回数と `body` を組み直した回数を `mini.player.probe` に出す
    static var miniPlayerProbe: Bool { flag("JPPreviewMiniPlayerProbe") }

    /// 写真の詳細の「下に引いて戻る」で、写真を引いた量と画面の器が下がった量を `detail.pull.probe` に出す
    static var pullProbe: Bool { flag("JPPreviewPullProbe") }

    /// 並びの寸法（字の要る幅と札の幅、当たりの張り出し）を `LayoutProbe` の値に出す
    static var layoutProbe: Bool { flag("JPPreviewLayoutProbe") }

    /// ストーリー作成の札の動き（操作の回数、時刻、位置）を `story.probe` に出す
    static var storyProbe: Bool { flag("JPPreviewStoryProbe") }

    /// 旅のトランクの重さ（1コマの間隔、停止、描いた回数など）を数える（`TrunkPerfMeter`）
    static var trunkPerf: Bool { isSignedIn && flag("JPPreviewTrunkPerf") }

    static let trunkDiagKey = "JPPreviewTrunkDiag"

    /// 旅のトランクの重さを測るときだけの差し替え。`,` で並べる。
    /// `noshadow` 胴の影を外す、`nodg` 胴の `drawingGroup` を外す、`spinaa0` と `spinaa2` 回す箱の輪郭のなめらかさ（なし、2x）、
    /// `spincont` 回す箱を描き続ける、`spinlazy` 回す箱の絵を使い回さない、`spinlink` 止まっている箱の刻みを止めない、
    /// `rastercost` 絵を塗る時間を測る、`boldcheck` 文字を太くする設定が正面に効くかを測る
    static var trunkDiag: Set<String> {
        guard isSignedIn, let raw = text(trunkDiagKey) else { return [] }
        return Set(raw.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }

    // MARK: - ホーム、探す、全体

    /// 電波が無いことにして画面を描く。通信は止めない（読めた写真を「前に見た写真」として出し、上に帯が出る）
    static var forcesOffline: Bool { flag("JPPreviewOffline") }

    /// 開くホームの見方。`-JPHomeSide list` か `feed`。端末には覚えない
    static var homeSide: DiscoverFeedMemory.Side? { text("JPHomeSide").flatMap(DiscoverFeedMemory.Side.init(rawValue:)) }

    /// 公開一覧のいちばん新しい3枚の投稿日、お題のタグ、持ち主を端末の中だけで書き替える（`PreviewSNSLoopSample`）。
    /// 本番には新しい投稿やお題の写真が無い日が多い
    static var snsLoopSample: Bool { flag("JPPreviewSNSLoop") }

    /// 全体の再生器の後ろに見本の地（白、模様、黒）を敷く。どの写真の上でも曲名が読めるかを見る
    static var miniPlayerBackdrop: Bool { flag("JPPreviewMiniPlayerBackdrop") }

    /// ログイン中の「行きたい場所」に観光スポットを5か所入れておく（公開の台帳にあるスポットだけ）
    static var wishlistSample: [String] {
        #if DEBUG
        guard flag("JPPreviewWishlist") else { return [] }
        return ["higashi-chaya", "kanazawa-castle-park", "kochomon", "fushimi-inari-taisha", "enkoji"].map(SavedSpotKey.official)
        #else
        return []
        #endif
    }

    /// お知らせに「はじめてのいいね」の見本の行を出す
    static var opensFirstReaction: Bool { isSignedIn && flag("JPPreviewFirstReaction") }

    /// 端末に保存した旅の見本を2件出す（絵だけで、中身は開けない）
    static var savedTrips: Bool { isSignedIn && flag("JPPreviewSavedTrips") }

    /// 通知の説明（`PushPrimerView`）を起動のときに1回出す。許可の状態や、前に出したかは見ない
    static var opensPushPrimer: Bool { isSignedIn && flag("JPPreviewPushPrimer") }

    /// 通知の説明の場面。`reachOut` は初めてのフォロー、コメント、メッセージのあと。無ければ初めての投稿のあと
    static var pushPrimerMoment: PushPrimerMoment { text("JPPreviewPushPrimerMoment") == "reachOut" ? .reachOut : .firstPost }

    // MARK: - 本人のプロフィール（入っている本人にだけ重ねる）

    static let badgesKey = "JPPreviewBadges"

    /// 持たせるバッジ。`"prefectures:2,earlyUser:1"`
    static var badges: BadgeSet? {
        guard isSignedIn, let raw = text(badgesKey) else { return nil }
        let items = earned(raw, at: "2026-10-01T09:00:00Z")
        return items.isEmpty ? nil : BadgeSet(items)
    }

    /// 起動のあとに見せる新しい段。`"evening:3"`
    static var medalEarned: EarnedBadge? {
        guard isSignedIn, let raw = text("JPPreviewMedalEarned") else { return nil }
        return earned(raw, at: "2026-12-23T09:00:00Z").first
    }

    /// 買った直後に見せる Pro のメダル。`"supporter:1,proWinter2026:1"`（Sandbox の購入では、サーバーがメダルを付けない）
    static var purchaseMedals: [EarnedBadge] {
        guard isSignedIn, let raw = text("JPPreviewPurchaseMedals") else { return [] }
        return earned(raw, at: "2026-12-23T09:00:00Z")
    }

    /// 「鍵:段」を `,` で並べた字を読む。段が 1 より小さい物と、形の違う物は落とす
    private static func earned(_ raw: String, at: String) -> [EarnedBadge] {
        raw.split(separator: ",").compactMap { pair in
            let parts = pair.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, let tier = Int(parts[1]), tier >= 1 else { return nil }
            return EarnedBadge(key: parts[0], tier: tier, at: at)
        }
    }

    /// `GET /user/badges` の代わりに返す進み具合。持ち物は `badges`
    static var badgeStatus: BadgeStatus? {
        #if DEBUG
        guard isSignedIn, flag("JPPreviewBadgeStatus") else { return nil }
        let owned = badges ?? BadgeSet()
        var progress: [String: BadgeProgress] = [:]
        for kind in BadgeCatalog.kinds where !kind.closed {
            let tier = owned[kind.key]?.tier ?? 0
            progress[kind.key] = BadgeProgress(count: tier == 0 ? 2 : 128, tier: tier,
                                               next: tier >= kind.maxTier ? nil : tier == 0 ? 3 : 200)
        }
        return BadgeStatus(badges: owned, progress: progress)
        #else
        return nil
        #endif
    }

    static let displayBadgeKey = "JPPreviewDisplayBadge"

    /// 名前の横に出すバッジの鍵（`badges` に無い鍵は出ない）
    static var displayBadge: String? { isSignedIn ? text(displayBadgeKey) : nil }

    /// 本人の名前を差し替える（長い名前でも1行に収まるかを見る）
    static var displayName: String? { isSignedIn ? text("JPPreviewDisplayName") : nil }

    static let proKey = "JPPreviewPro"

    /// Pro の人の姿にする。Pro の口は、サーバーが本当の値で断る
    static var isPro: Bool { isSignedIn && flag(proKey) }

    static let supporterKey = "JPPreviewSupporter"

    /// サポーターの番号を持たせる（トランクの会員証は番号のある Pro にだけ出る）
    static var supporter: SupporterInfo? {
        guard isSignedIn, let number = text(supporterKey).flatMap({ Int($0) }), number >= 1 else { return nil }
        return SupporterInfo(number: number, since: "2026-10-01T09:00:00Z", months: 1)
    }

    /// メダルを回す全画面の硬貨を止める向きと強さ。`"0:1,0.45:1"`（横の回り:浮き彫りの強さ）。
    /// 最初の向きで止め、硬貨を押すと次へ進む（ふだんは勝手に回り、絵の角度が毎回ちがう）
    static var medalPoses: [MedalPose]? {
        guard isSignedIn, let poses = text("JPPreviewMedalPoses").map(MedalPose.parse), !poses.isEmpty else { return nil }
        return poses
    }

    static let paywallKey = "JPPreviewPaywall"

    /// マイページを開いたら Pro の案内（`PaywallView`）を1度だけ出す
    static var opensPaywall: Bool { isSignedIn && flag(paywallKey) }

    /// カバーが無いことにする（額縁を撮る）
    static var forcesNoCover: Bool { isSignedIn && flag("JPPreviewNoCover") }

    /// カバーも額縁も出さない
    static var forcesBareHeader: Bool { isSignedIn && flag("JPPreviewBareHeader") }

    /// 旅の記録の一行を、3つとも 0 の姿にする
    static var forcesNoTravel: Bool { isSignedIn && flag("JPPreviewNoTravel") }

    /// 曲の行を出さない
    static var forcesNoSong: Bool { isSignedIn && flag("JPPreviewNoSong") }

    /// 本人の曲をこの数にそろえる（足りない分は先頭の曲を写す）
    static var songCount: Int? {
        let count = isSignedIn ? number("JPPreviewSongCount") : 0
        return count > 0 ? min(count, ProfileSongs.max) : nil
    }

    static let songTitleKey = "JPPreviewSongTitle"
    static let songArtistKey = "JPPreviewSongArtist"

    /// 曲名と歌手名を差し替える（歌手名が無ければ曲のまま）
    static var songTitle: (title: String, artist: String?)? {
        guard isSignedIn, let title = text(songTitleKey) else { return nil }
        return (title, text(songArtistKey))
    }

    private static let themeColorKey = "JPPreviewThemeColor"

    /// 見本の利用者の色（`#rrggbb`）。編集の欄には開いた時点の値として入れるので、触らなければ保存で送らない
    static var themeColorOverride: String? { color(themeColorKey) }

    /// 見本の利用者の色を「なし」として、顔の色の輪を撮る（`-JPPreviewThemeColor none`）。編集の欄には効かない
    static var themeColorCleared: Bool { isSignedIn && text(themeColorKey) == "none" }

    /// 人のページの顔の色の輪を、この色で出す（本物の利用者の色はその人しだいなので、値まで確かめるために決めておく）
    static var othersThemeColorOverride: String? { color("JPPreviewOthersThemeColor") }

    private static func color(_ key: String) -> String? {
        guard isSignedIn, let value = text(key), ThemeColor.isValid(value) else { return nil }
        return value.lowercased()
    }

    enum CoverOfferPreview: String { case first, liked, likedNoCover }

    /// 起動のときに「この1枚をカバーに」を1回出す。`first` 初めての投稿、`liked` いいね（カバーあり）、`likedNoCover` カバーなし
    static var coverOffer: CoverOfferPreview? {
        isSignedIn ? text("JPPreviewCoverOffer").flatMap(CoverOfferPreview.init(rawValue:)) : nil
    }

    /// 起動のときにアイコンとカバーのお礼を1回出す。`avatar`、`cover`、`both`（設定済みの人に +6）
    static var coinReward: ProfileReward.Grant? {
        guard isSignedIn else { return nil }
        switch text("JPPreviewCoinReward")?.lowercased() {
        case "avatar": return ProfileReward.Grant(kinds: [.avatar], added: 3, coins: 5)
        case "cover": return ProfileReward.Grant(kinds: [.cover], added: 3, coins: 5)
        case "both": return ProfileReward.Grant(kinds: [.avatar, .cover], added: 6, coins: 8, existing: true)
        default: return nil
        }
    }

    // MARK: - 行った県、スタンプ帳

    static let visitedMapKey = "JPPreviewVisitedMap"

    /// 「行った県」に見本の記録を入れる（回数の段が地図に並ぶ）。端末には書かない
    static var visitedMapSeed: VisitedPrefectures? {
        #if DEBUG
        guard isSignedIn, flag(visitedMapKey) else { return nil }
        var book = VisitedPrefectures()
        let day = "2026-01-01"
        // 北から 31 県を 1 回、そのうち数県を 2・3・5 回にする
        let extra: [String: Int] = ["東京都": 5, "京都府": 3, "大阪府": 3, "神奈川県": 2, "長野県": 2, "北海道": 2]
        for name in RegionList.prefectures.prefix(31) {
            for _ in 0..<(extra[name] ?? 1) { book.add(name, day: day) }
        }
        for (name, times) in extra where book.count(name) == 0 {
            for _ in 0..<times { book.add(name, day: day) }
        }
        return book
        #else
        return nil
        #endif
    }

    /// 見本の写真の県（押さずに塗られる県）。記録の見本の外の4県と、記録と重なる1県
    static var visitedMapPhotoSeed: [String] {
        #if DEBUG
        return visitedMapSeed == nil ? [] : ["京都府", "福岡県", "長崎県", "鹿児島県", "沖縄県"]
        #else
        return []
        #endif
    }

    /// 旅のスタンプ帳の見本。`empty`、`few`、`many`
    static var stampBookSample: StampBook? {
        #if DEBUG
        guard isSignedIn else { return nil }
        return text("JPPreviewStampBook").flatMap(StampBookSamples.book)
        #else
        return nil
        #endif
    }

    /// スタンプ帳の道の駅の段の見本。端末には書かない
    static var michiStampSample: MichiStampLedger? {
        #if DEBUG
        guard isSignedIn, flag("JPPreviewMichiStamps") else { return nil }
        return MichiStampSamples.ledger(stations: .bundled)
        #else
        return nil
        #endif
    }

    /// 投稿のあとの「スタンプが写っています」。読めた1つと読めなかった1つ（候補は近くの駅）
    @MainActor
    static func michiPromptSample(ownerId: String?) -> MichiStampPromptCenter.Offer? {
        #if DEBUG
        guard let ownerId, isSignedIn, flag("JPPreviewMichiPrompt") else { return nil }
        let stations = MichiStations.bundled.stations(in: "山梨県")
        guard stations.count > 3 else { return nil }
        let near = [stations[1].coords]
        let read = MichiStampPromptCenter.Item(id: 0, source: 0, find: MichiStampFind(kind: .read(stations[1]), box: .zero),
                                               stamp: nil, photo: nil, day: "2026-11-03", photoId: nil, near: near)
        let unread = MichiStampPromptCenter.Item(
            id: 1, source: 0,
            find: MichiStampFind(kind: .unread(candidates: MichiStampMatcher.candidates(
                near: near, day: "2026-11-03", stations: .bundled, excluding: [stations[1].id])), box: .zero),
            stamp: nil, photo: nil, day: "2026-11-03", photoId: nil, near: near)
        return MichiStampPromptCenter.Offer(ownerId: ownerId, posted: true, items: [read, unread])
        #else
        return nil
        #endif
    }

    // MARK: - 投稿、ストーリー

    static let uploadSampleKey = "JPPreviewUploadSample"

    /// 投稿画面を、見本の写真1枚を選んだ状態で開く。写真を選ぶ画面は別プロセスで、CI では中の写真に触れない回がある
    static var opensUploadSample: Bool { isSignedIn && flag(uploadSampleKey) }

    /// 起動のときに「投稿しました」の1枚を見本で1回出す
    static var opensPostedSummary: Bool { isSignedIn && flag("JPPreviewPostedSummary") }

    /// 下書きの一覧を見本の中身で出す（投稿、ストーリー、自動の書きかけ、期限が近い物、読めない写真のある物）。端末に書く
    static var seedsDraftsSample: Bool { isSignedIn && flag("JPPreviewDrafts") }

    /// 写真の編集画面を狭い幅で出す（320pt の画面を持つ模擬機が無い）
    static var photoEditWidth: CGFloat? {
        let width = isSignedIn ? number("JPPreviewPhotoEditWidth") : 0
        return width > 0 ? CGFloat(width) : nil
    }

    /// 端末の中では場所が分からなかった形にして「AI に写真を見せて探す」を出す。答えは見本
    static var asksPhotoPlace: Bool { isSignedIn && flag("JPPreviewPlaceAsk") }

    /// 位置の無い見本の写真に、撮影地の候補の札を出す。無ければ、見本の写真では探さない
    static var showsPlaceCandidates: Bool { isSignedIn && flag("JPPreviewPlaceCandidates") }

    /// 見本（`-JPStoreDemo`）の利用者に持たせる自分の写真の枚数
    static var myPhotoCount: Int { max(0, number("JPPreviewMyPhotos")) }

    /// そのうち、いいねの付いた枚数（札「人気」を出す）
    static var myLikedCount: Int { max(0, number("JPPreviewMyLikes")) }

    /// 自分の日常の枚数（`PreviewBackend.dailyReply`）。付けない回は nil＝日常の口が無いサーバー
    static var myDailyCount: Int? {
        let key = "JPPreviewMyDaily"
        guard localBackend, UserDefaults.standard.object(forKey: key) != nil else { return nil }
        return max(0, number(key))
    }

    static let inspiredSampleKey = "JPPreviewInspired"

    /// 「この写真を見て撮影」の見本。どの写真にも元の写真が付いているものとし、公開一覧の別の1枚を要約で出す
    /// （`InspiredBy.previewSource`）。投稿画面は、公開一覧の1枚を元の写真に選んで始める
    static var showsInspiredSample: Bool { isSignedIn && flag(inspiredSampleKey) }

    /// 「ストーリーから作った写真」の見本。どの写真も本人のストーリーから作ったものとし、その写真の絵のストーリーを1本作る
    static func keptStorySample(photoId: String, src: String) -> Story? {
        #if DEBUG
        guard let userId, flag("JPPreviewKeptStory") else { return nil }
        let row: [String: Any] = [
            "id": "preview-kept-\(photoId)", "src": src, "userId": userId, "displayName": "あなた",
            "keptAs": photoId, "archive": true,
            "createdAt": ServerDate.string(Date().addingTimeInterval(-3600)),
            "expiresAt": ServerDate.string(Date().addingTimeInterval(20 * 3600)),
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: row) else { return nil }
        return try? JSONDecoder.api.decode(Story.self, from: data)
        #else
        return nil
        #endif
    }

    /// ストーリー作成を、見本の写真と曲を付けた状態で開く
    static var opensStorySongSample: Bool { isSignedIn && flag("JPPreviewStorySong") }

    /// 「写真を重ねて撮る」のカメラを、同梱の絵が撮れる見本に替える（シミュレータにはカメラが無い）。写真アプリには保存しない
    static var composeCamera: Bool { isSignedIn && flag("JPPreviewComposeCamera") }

    /// 端末の写真への保存を見本に替える。写真アプリには何も足さない
    ///
    /// - `-JPPreviewPhotoSave denied`: 許可を断られた形（許可の窓は、模擬機の状態で出たり出なかったりする）
    /// - `-JPPreviewPhotoSave allowedLater`: はじめは断られ、前面に戻ったら許可されている形
    /// - `-JPPreviewComposeCamera YES`: いつも保存できた形
    static var photoSaveWriter: PhotoSaveWriter? {
        #if DEBUG
        let mode = text("JPPreviewPhotoSave")
        guard mode != nil || composeCamera else { return nil }
        let left = PreviewBackgroundWatch()
        return PhotoSaveWriter(status: {
            switch mode {
            case nil: return .authorized
            case "allowedLater": return left.happened ? .authorized : .denied
            default: return .denied
            }
        }, request: { mode == nil ? .authorized : .denied }, write: { _ in })
        #else
        return nil
        #endif
    }

    // MARK: - すれちがい

    /// すれちがいの届いた束の見本（7枚）。公開一覧の他の人の写真から作る（シミュレータには電波が無い）
    static var passSample: Bool { isSignedIn && flag("JPPreviewPass") }

    /// 見本の束の写真を「見られなくなった」ことにする
    static var passPhotoGone: Bool { passSample && flag("JPPreviewPassGone") }

    // MARK: - 旅のトランク

    enum TrunkPreview: Equatable { case sample, empty }

    /// 旅のトランクの見本。`YES` は見本、`empty` は届いたラベルが1枚も無い人。貼る、削除、作り直しは端末の中だけ（`TrunkLocal`）
    static var trunkSample: TrunkPreview? {
        guard isSignedIn, let raw = text("JPPreviewTrunk")?.lowercased() else { return nil }
        if raw == "empty" { return .empty }
        return ["yes", "true", "1", "sample"].contains(raw) ? .sample : nil
    }

    /// トランクの最初の画面の状態。`coins` 手持ち0で硬貨あり、`none` どちらも0、`first` まだ何も届いていない、
    /// `loading` 読み込み中のまま、`offline` 圏外で前に読んだトランク、`complete` 部品が全部そろった、
    /// `converted` かけらを硬貨に替えた知らせ、`last` 部品が残り10点
    static var trunkHome: String? {
        guard trunkSample != nil, let raw = text("JPPreviewTrunkHome")?.lowercased(),
              ["coins", "none", "first", "loading", "offline", "complete", "converted", "last"].contains(raw) else { return nil }
        return raw
    }

    /// 見本の硬貨の枚数（無ければ見本の2枚）
    static var trunkCoins: Int? { trunkSample == nil ? nil : count("JPPreviewTrunkCoins") }

    /// 貼ったあと動かした切符を足し、その動かした回数にする（よれの強さを撮る。`0` はよれなし）
    static var trunkWrinkleMoves: Int? { trunkSample == .sample ? count("JPPreviewTrunkWrinkles") : nil }

    /// 0 から 99 の数。無いか、数でなければ nil
    private static func count(_ key: String) -> Int? {
        guard let value = text(key).flatMap({ Int($0) }), value >= 0 else { return nil }
        return min(99, value)
    }

    /// 「好きなデザインで作れる」状態にする（進みが 0、使える回数が 1）
    static var trunkCustomReady: Bool { isSignedIn && flag("JPPreviewTrunkCustomReady") }

    private static let trunkArrivedKey = "JPPreviewTrunkArrived"

    /// 起動のときに「ラベルが届きました」の画面を1回出す
    static var opensTrunkArrived: Bool { isSignedIn && flag(trunkArrivedKey) }

    /// 届いた画面の枚数（`-JPPreviewTrunkArrived 3` で3枚、`YES` は1枚）
    static var trunkArrivedCount: Int { opensTrunkArrived ? max(1, min(3, number(trunkArrivedKey))) : 0 }

    /// 届いた画面に、初めて押されたスタンプも添える
    static var trunkArrivedStamp: StampMoment.Pressed? {
        #if DEBUG
        return opensTrunkArrived && flag("JPPreviewTrunkArrivedStamp") ? StampBookSamples.pressed : nil
        #else
        return nil
        #endif
    }

    /// 人のプロフィールに見本の人のトランクを出す（どの人のページでも同じ見本。ラベルの写真はその人の公開写真から引く）
    static var theirTrunkSample: Bool { isSignedIn && flag("JPPreviewTheirTrunk") }

    /// 起動のときに「はじめての硬貨」の案内を1回出す。`YES` で 10 枚、数ならその枚数（上限に当たった姿）
    static var trunkWelcomeAdded: Int? {
        guard isSignedIn, let raw = text("JPPreviewTrunkWelcome")?.lowercased() else { return nil }
        if ["yes", "true"].contains(raw) { return 10 }
        guard let n = Int(raw), n > 0 else { return nil }
        return min(10, n)
    }

    // MARK: - 現像の札

    /// 端末の写真の代わりに、同梱の見本の絵で旅を作る（`DevelopPreview`）
    static var develop: Bool { isSignedIn && flag("JPPreviewDevelop") }

    /// 今日撮った写真の札を撮る。旅の見本は作らない（旅の札が先に出るため）
    static var developToday: Bool { develop && flag("JPPreviewDevelopToday") }

    /// 帰ってきた旅の見本を、同じ絵が何枚か続く20枚の旅に替える
    static var developSimilar: Bool { develop && flag("JPPreviewDevelopSimilar") }

    /// 圏外か、一部の写真だけ許可として撮る（`-JPPreviewDevelopState offline` か `limited`）
    static var developOffline: Bool { developState == "offline" }
    static var developLimited: Bool { developState == "limited" }
    private static var developState: String? { develop ? text("JPPreviewDevelopState") : nil }
}

/// 一度でも背面へ回ったか（見本の許可・`photoSaveWriter`。設定を開いて戻った形）
private final class PreviewBackgroundWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    var happened: Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    init() {
        NotificationCenter.default.addObserver(forName: Notification.Name("UIApplicationDidEnterBackgroundNotification"),
                                               object: nil, queue: nil) { [weak self] _ in self?.mark() }
    }

    private func mark() {
        lock.lock()
        defer { lock.unlock() }
        value = true
    }
}
