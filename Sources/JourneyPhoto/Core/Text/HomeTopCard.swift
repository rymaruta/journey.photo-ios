import Foundation

/// ホームの上段に出す札を決める（元は板 01・55「開く場面ごとに1枚」。いまは並び）。
///
/// **当たる札を全部、優先順に並べ、その中に必ず「今日のテーマ」を置く**（2026-09-28・
/// owner「1年前の今ごろ、今日のテーマなど両方欲しい」）。ホームでは横にめくる札の
/// 並びにする——縦に積むと写真の一覧が札の数だけ下がる（写真が主役）。
///
/// レビュー（2026-09-27）で一番欠けていたのが「毎回開きたくなるか」だった。
/// ホームが毎日同じ形で、旅の前・最中・後で出す物が変わらない。材料は
/// もうアプリの中にある（旅行プラン・旅の一冊・自分の写真の日付）ので、
/// **その日に当たる札を上に出す**。
///
/// 優先順（上ほど前。**種類ごとに1枚まで**）:
///
///  1. **出発が近い** — 出発日まで 0〜`departureWindowDays` 日の旅行プラン
///  2. **旅の最中** — 出発日を過ぎ、帰着日までの旅行プラン
///  3. **一冊ができた** — 旅が閉じて（最後の写真から `TripBook.maxGapDays` 日空いて）
///     から `bookFreshDays` 日以内で、**まだ開いていない**一冊
///  4. **行きたい場所のこの季節** — 「行きたい」に入れた公開済みのスポットのうち、
///     いまの季節の案内を持つものを**日替わり**で1件（2026-09-29・owner「こういう感じのを
///     もっと増やしたい」。2026-10-18 に季節の札と一緒に週替わりから日替わりへ）
///  5. **この季節の撮影スポット** — 公開済みで写真があり、**いまの季節の案内を持つ**
///     スポットを**日替わり**で1件（2026-09-29 に日替わりで入れた・owner「毎日開きたくなる
///     仕組みがアプリ側にない」。2026-09-30 に owner「週替わりとかにして欲しい」で週替わりへ。
///     🔴 **2026-10-18 に owner の決定で日替わりに戻した**——「今の季節の撮影スポットが毎日同じに
///     みえる」→「日替わりだね」。9/30 の「週替わり」はこれで覆った）。4 と同じスポットの日は出さない
///  6. **今日のテーマ** — 毎日（当たる札が無い日は、これ1枚）
///  6'. **今日の一問** — その日の問題のファイルが取れた日だけ（2026-09-30・owner「毎日開く理由を
///     作りたい」への案①）。問題は Web がビルド時に書き出したもの（`DailyQuiz`）
///  7. **1年前の今ごろ** — 1年前の今日の前後 `yearAgoWindowDays` 日に撮った自分の写真。
///     **振り返りなので最後**（2026-09-29・owner「1年前の今頃とかは振り返りなので
///     カードの最後の方でいい」）。これから撮りに行く札を前に出す
///
/// 5 は板 55 の④「今月の見ごろ」。以前は季節の案内がアプリ向けの一覧
/// （`app/data/spots.json`）に載っていなかったので入れていなかった。
///
/// **季節の札は今日のテーマより前**（owner・2026-09-29「旅の札 → 今月の見ごろ → 今日のテーマ
/// → 振り返り」）。以前は後ろに置いていた——季節の札はほぼ毎日当たる（季節ごとに100〜150件が
/// 案内を持つ）ので、**今日のテーマはほぼ毎日2枚目になる**。それを承知で owner が選んだ並び。
///
/// **「見頃」とは言わない。見出しは季節の名前（「秋の撮影スポット」）。** 台帳の
/// 季節の案内は「その季節に何が撮れるか」で、開花のような時期を確かめた文ではない。
/// 文の中の月（「9月から10月にかけて…」）で出す日を絞ることは**しない**——
/// 「4月まで」「9月半ばから3月」「5月2日から4日は…3月上旬には…」のような書き方を
/// 規則で読むと、実データで落とす・出すの誤りが両方出た（2026-09-29 のレビュー）。
/// 季節の名前を見出しにすれば、11月末に「9月から10月にかけて」が出ても
/// 「秋の案内」として正しく読める
///
/// 🔴 **当たる物が無い日に空き地を作らない。** 数は自分の枚数・日数だけで、
/// 人数・順位・連続記録は出さない。催促の文言も書かない
enum HomeTopCard {

    enum Choice: Equatable {
        /// `daysUntil` が 0 なら出発当日
        case departure(plan: TripPlan, daysUntil: Int)
        /// `dayNumber` は1から（出発日が1日目）
        case onTrip(plan: TripPlan, dayNumber: Int)
        case bookReady(trip: TripBook.Trip)
        /// 旅から帰ってきた・まだ投稿していない端末の旅（①現像・2026-11-12 札 #543・`DevelopTrips.candidate`）。
        /// `name` は端末の一冊の地名（引けていなければ nil）
        case develop(trip: LibraryTrip, name: String?)
        /// `byUploadDate` は撮影日が無く、投稿日で当てたとき（「1年前に投稿」と言う）
        case oneYearAgo(photo: Photo, byUploadDate: Bool)
        /// 「行きたい」に入れたスポットの、いまの季節の案内
        case wishlistSeason(spot: OfficialSpot, season: String, guide: String)
        /// `season` は `spring`〜`winter`、`guide` はその季節の案内の文（台帳の文のまま）
        case inSeason(spot: OfficialSpot, season: String, guide: String)
        case theme
        /// 今日の一問（Web の `/q` と同じ問題）。**その日のファイルが取れたときだけ**
        case quiz(DailyQuiz)
        /// 撮影スポットを払う入口（2026-11-11・`SpotSwipe`）。`withSwipe` が並びの頭に入れ、ホームに何枚目で
        /// 出すかは `arrange` の人ごとの表（`spotSwipe`）が決める（1.1.84 のまとめ・第10章）。
        /// `cover` は左の写真に使う撮影スポット（写真を出せるものが無い回は nil・写真なしの札）
        case swipe(cover: OfficialSpot?)
        /// 友達が、自分の行きたい場所で撮った写真（札 #710 の案9・`FriendWish`）。1日に1枚まで
        case friendWish(FriendWish.Hit)
        /// 本人の写真が、写真の無い観光スポットの近くで撮られていた（2026-11-29・集客の計画の案3・`FirstPhotoInvite`）
        case firstPhoto(FirstPhotoInvite.Hit)
        /// 先頭の旅行プランの札のうち、日付のあるプランが無い日の中身（`planCard`・2026-12-11 札 #875 の3）
        case planEntry(PlanEntry)
        /// 今年の旅（12月と1月の最初の週だけ・`YearRecap`・2026-12-12 案「次のおすすめ6案」の1）
        case yearRecap(YearRecap.Summary)

        /// 並びの中の目印。**種類ごとに1枚まで**なので種類で足りる（並び順で持つと、
        /// 一冊の札が下がったときに隣の札と取り違える）
        /// 旅の下書き（案3）。横にめくる並びに入れず、上に1枚で置く（`HomeTopCardView.content`）
        var isTripDraft: Bool {
            if case .develop = self { return true }
            return false
        }

        var slot: String {
            switch self {
            case .departure: return "departure"
            case .onTrip: return "onTrip"
            case .bookReady: return "bookReady"
            case .develop: return "develop"
            case .oneYearAgo: return "oneYearAgo"
            case .wishlistSeason: return "wishlistSeason"
            case .inSeason: return "inSeason"
            case .theme: return "theme"
            case .quiz: return "quiz"
            case .swipe: return "spotSwipe"
            case .friendWish: return "friendWish"
            case .firstPhoto: return "firstPhoto"
            case .planEntry: return "planEntry"
            case .yearRecap: return "yearRecap"
            }
        }
    }

    // MARK: - ホームに出す並び（最大3枚・人ごと）

    /// 誰の画面か（2026-11-12 判断・デザインの案 第10章「どこに何を置くか」）。
    /// 札の1枚目を人で替える: 未ログイン＝撮影スポットを払う・新しい人＝今週のお題で最初の1枚・常連＝旅の札
    enum Audience: Equatable {
        /// ログインしていない
        case guest
        /// ログインして、公開した投稿が `newcomerMaxPosts` 枚まで
        case newcomer
        /// それ以外（自分の写真をまだ読めていない間もここ——読めるまで札の並びを割らない）
        case regular

        /// - Parameter myPhotos: 自分の写真。**読めていないときは nil**（常連として扱う）
        static func of(signedIn: Bool, myPhotos: [Photo]?) -> Audience {
            guard signedIn else { return .guest }
            guard let myPhotos else { return .regular }
            let posted = myPhotos.filter { $0.published != false }.count
            return posted <= newcomerMaxPosts ? .newcomer : .regular
        }
    }

    /// 「新しい人」の投稿の数の上限（案の仮の数「投稿 0〜2」。2026-11-12 判断: 登録からの日数はアプリが持たないので枚数で数える）
    static let newcomerMaxPosts = 2

    /// ホームの上の札は**最大3枚**（2026-11-12・案 第10章）。当たる日は6枚並び、今日のテーマが4枚目（3回払う）になっていた
    static let maxCards = 3

    /// 札の種類（`Choice.slot`）の、人ごとの**選ぶ順**と**並べる順**。
    ///
    /// 🔴 **ほかの章の担当が札の種類を足すときは、`Choice` に case を足し、この2つの表に `slot` を書く。**
    /// 表に無い種類は選ぶ順の最後（空きがある日だけ出る）。`spotSwipe` は「撮影スポットを払う」の札の場所（第7章）
    ///
    /// - 旅の札（出発が近い・旅の最中・一冊ができた・現像前の旅）は**どれか1枚**（`tripSlots`）。
    ///   現像前の旅（`develop`・札 #543 ①）は 1.1.84 のまとめで表に足した（表に無いと常連の3枚に入らず、札が出なかった）
    /// - 季節の札（行きたい場所の季節・今日の撮影スポット）は**どれか1枚**（`seasonSlots`・案「見頃の2枚並びを1枚に」）。
    ///   行きたい場所の方が先（自分で選んだ場所）
    /// - 今日の一問はホームに出さない（探すへ移した）。1年前は常連の3枚目だけ（届いた日だけ割り込む）
    /// - 今年の旅（`yearRecap`・2026-12-12）は常連だけ、旅の札のすぐ後ろ（12月と1月の最初の週だけ当たる）
    static func priority(for audience: Audience) -> [String] {
        switch audience {
        case .guest:
            return ["spotSwipe", "theme", "wishlistSeason", "inSeason"]
        // 2026-11-23（札 #710 の案9）: 友達の行きたい場所の札（`friendWish`）は、旅の札のすぐ後ろ（話す・計画するの入口）。
        // 新しい人は今週のお題と払う入口の後ろ。未ログインには出さない
        // 2026-11-29 判断（集客の計画の案3）: 写真の無い観光スポットへの誘い（`firstPhoto`）は、新しい人には今週のお題の次
        // （最初の1枚を載せる入口）、常連には友達の札の次。未ログインには出さない（投稿はログインしてから）
        case .newcomer:
            // 2026-12-28 owner「帰った後にアップする」: 旅の下書きがある日は、公開した投稿が少ない人でも1番目。前は最下位で、
            // 最大3枚の札にほとんど入らなかった（最初の投稿をいちばん助ける札が、始めたばかりの人にだけ出ていなかった）
            return ["develop", "theme", "firstPhoto", "spotSwipe", "friendWish", "wishlistSeason", "inSeason", "departure", "onTrip",
                    "bookReady", todayDraftKey]
        case .regular:
            return ["develop", "departure", "onTrip", "bookReady", todayDraftKey, "yearRecap", "friendWish", "firstPhoto", "theme", "oneYearAgo",
                    "wishlistSeason", "inSeason", "spotSwipe"]
        }
    }

    /// 選んだ札を並べる順（左から）。振り返り（1年前）はいちばん右
    static func order(for audience: Audience) -> [String] {
        switch audience {
        case .guest:
            return ["spotSwipe", "theme", "wishlistSeason", "inSeason"]
        case .newcomer:
            return ["develop", "theme", "spotSwipe", "firstPhoto", "friendWish", "departure", "onTrip", "bookReady", todayDraftKey,
                    "wishlistSeason", "inSeason"]
        case .regular:
            return ["develop", "departure", "onTrip", "bookReady", todayDraftKey, "yearRecap", "friendWish", "firstPhoto", "theme", "wishlistSeason",
                    "inSeason", "spotSwipe", "oneYearAgo"]
        }
    }

    /// 今日撮った写真の札（`TodayDraft`）の順位の名前。旅の下書きと同じ札（`slot` は `develop`）だが、1番目にするのは旅だけ
    static let todayDraftKey = "todayDraft"

    /// 順位を引く名前
    private static func rankKey(_ choice: Choice) -> String {
        if case .develop(let trip, _) = choice, TodayDraft.isToday(trip) { return todayDraftKey }
        return choice.slot
    }

    /// ホームに出さない種類（今日の一問は探すの段へ・2026-11-12）
    static let hiddenOnHome: Set<String> = ["quiz"]
    static let tripSlots: Set<String> = ["departure", "onTrip", "bookReady", "develop"]
    static let seasonSlots: Set<String> = ["wishlistSeason", "inSeason"]

    /// 当たる札（`cards`）から、その人のホームに出す**最大3枚**を選んで並べる。
    /// 空にしない——今日のテーマはどの人の表にもあり、`cards` は必ずテーマを含む
    static func arrange(_ all: [Choice], audience: Audience) -> [Choice] {
        let candidates = all.filter { !hiddenOnHome.contains($0.slot) }
        let wanted = priority(for: audience)
        let rank: (Choice) -> Int = { wanted.firstIndex(of: rankKey($0)) ?? wanted.count }
        var picked: [Choice] = []
        var usedTrip = false
        var usedSeason = false
        // 同じ順位（表に無い種類どうし）は元の並びのまま
        let ranked = candidates.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
        for choice in ranked {
            guard picked.count < maxCards else { break }
            if tripSlots.contains(choice.slot) {
                if usedTrip { continue }
                usedTrip = true
            }
            if seasonSlots.contains(choice.slot) {
                if usedSeason { continue }
                usedSeason = true
            }
            picked.append(choice)
        }
        let layout = order(for: audience)
        let place: (Choice) -> Int = { layout.firstIndex(of: rankKey($0)) ?? layout.count }
        return picked.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    /// 出発の何日前から出すか
    static let departureWindowDays = 7
    /// 旅が閉じてから何日間「一冊ができた」を出すか
    static let bookFreshDays = 7
    /// 1年前の今日から前後何日までを「今ごろ」と呼ぶか
    static let yearAgoWindowDays = 7

    /// 今日の札の並び。**空にならない**（`.theme` を必ず1枚含む。前に旅・季節の札、後ろに1年前が付く日がある）。
    ///
    /// - Parameters:
    ///   - now: いまの時刻。**端末の時刻帯（`timeZone`）の暦日**に直して数える
    ///   - plans: 自分の旅行プラン（未ログインなら空）
    ///   - myPhotos: 自分の写真（未ログインなら空）
    ///   - openedBookDays: 札から一度開いた一冊の日（`bookKey`・`OpenedTripBooks`）
    ///   - spots: 撮影スポットの索引（取れなかった回は空＝季節の札が出ないだけ）
    ///   - wishlist: 「行きたい」の鍵（`WishlistStore.spotIds`・`SavedSpotKey`）
    ///   - develop: 現像前の旅（①・`DevelopTrips.candidate` が選んだもの）。旅の札（一冊ができた）の後ろに置く
    ///   - firstPhoto: 写真の無い観光スポットへの誘い（`FirstPhotoInvite.pick`・2026-11-29）
    ///   - photoCards: 自分の写真から決まる2枚（`photoCards(today:myPhotos:openedBookDays:timeZone:)`）。控えてあれば渡す
    ///     （2026-11-24 札 #594・`HomeTopCardMemo.photoCards`）。nil ならここで作る
    static func cards(now: Date, plans: [TripPlan], myPhotos: [Photo],
                      openedBookDays: Set<String>, spots: [OfficialSpot] = [],
                      wishlist: Set<String> = [],
                      quiz: DailyQuiz? = nil,
                      develop: Choice? = nil,
                      friendWish: FriendWish.Hit? = nil,
                      firstPhoto: FirstPhotoInvite.Hit? = nil,
                      photoCards: PhotoCards? = nil,
                      seasonCards: SeasonCards? = nil,
                      timeZone: TimeZone = .current) -> [Choice] {
        // 今日の一問は**今日のテーマの直後**（毎日替わる札どうしを並べる。1年前の振り返りより前）。
        // 取れなかった日は出さない（空き地を作らない）
        let daily: [Choice] = [.theme] + [quiz.map { Choice.quiz($0) }].compactMap { $0 }
        guard let today = today(now, in: timeZone) else { return daily }
        let mine = photoCards ?? Self.photoCards(today: today, myPhotos: myPhotos, openedBookDays: openedBookDays,
                                                 timeZone: timeZone)
        let found: [Choice?] = [
            departure(today: today, plans: plans),
            onTrip(today: today, plans: plans),
            mine.bookReady,
            // 2026-11-12 判断（札 #543 ①）: 現像前の旅は**旅の札の並び**（帰ってきた旅の話）。種類を足すだけで、
            // 並べ方は「置き場」の担当が持つ
            develop.flatMap { if case .develop = $0 { return $0 } else { return nil } },
            // 友達が行きたい場所で撮った（札 #710 の案9）。選ぶ順と並べる順は人ごとの表で決める
            friendWish.map { Choice.friendWish($0) },
            firstPhoto.map { Choice.firstPhoto($0) },
            mine.yearRecap,
        ]
        let seasonal = seasonCards ?? Self.seasonCards(today: today, spots: spots, wishlist: wishlist, quiz: quiz)
        // 旅の札 → 季節の札（今月の見ごろ）→ 今日のテーマ → 振り返り（owner・2026-09-29）
        let season: [Choice?] = [seasonal.wished, seasonal.inSeason]
        return found.compactMap { $0 } + season.compactMap { $0 } + daily + [mine.yearAgo].compactMap { $0 }
    }

    /// 撮影スポットの索引から決まる2枚（行きたい場所のこの季節・今日の観光スポット）。
    ///
    /// 2026-11-26 判断（アプリを軽く・Mac run 1804 の `testUsageSurveyProbe`）: 札の並び（`home.topCard.choices`）は
    /// body のたびに 1 回 15〜46ms かかっていた（起動 5 回 229ms・写真の詳細の往復 19 回 298ms・36 回で計 716ms）。
    /// 写真から決まる2枚と現像・友達の札はもう控えてあり、残りはこの2枚: 行きたい場所の札は索引の全件（いまは 4,733 件）で
    /// 行ごとに鍵の文字を作って突き合わせ、季節の札は季節の候補（数千件）を日替わりの並びに何度も写し直していた。
    /// 答えは今日・索引・行きたい場所の鍵・今日の一問で決まるので、`HomeTopCardMemo.seasonCards` がこれを控える
    struct SeasonCards: Equatable {
        let wished: Choice?
        let inSeason: Choice?
    }

    static func seasonCards(today: Date, spots: [OfficialSpot], wishlist: Set<String>, quiz: DailyQuiz?) -> SeasonCards {
        // **今日の一問の選択肢（4つ）と同じスポットは、その日は季節の札の候補から外す**——名前つきの札と
        // 同じ写真の問題の札が横に並び、答えが見える（週に1%前後・f3bcf5a のレビュー）。
        // 2026-10-07 判断: 正解だけでなく**外れの選択肢も除く**。外れの場所が名前と写真つきで並ぶと
        // 消去法の手がかりになる（下の段 `HomeSpotShelf.excluded` と同じく4つとも）。
        // 🔴 **選んでから札ごと落とさない。** 先に候補から外して選ぶので、次の候補が出る
        // （除くものが1つから4つに増え、札ごと落とすと札の消える日がぐっと増えた・2026-10-07 のレビュー）
        let quizIds = Set((quiz?.choices.map(\.spotId) ?? []) + [quiz?.answer].compactMap { $0 })
        let wished = wishlistSeason(today: today, spots: spots, wishlist: wishlist, excluding: quizIds)
        var seasonExcluded = quizIds
        if case .wishlistSeason(let spot, _, _)? = wished { seasonExcluded.insert(spot.spotId) }
        return SeasonCards(wished: wished, inSeason: inSeason(today: today, spots: spots, excluding: seasonExcluded))
    }

    /// 自分の写真から決まる札（一冊ができた・1年前の今ごろ・今年の旅）。
    ///
    /// 2026-11-24 判断（札 #594・owner「アプリ全体的に挙動重い」1.2.1）: Mac run 1779 の `testUsageSurveyProbe` で、札の並び
    /// （`home.topCard.choices`）が body のたびに 1 回 約 10ms（起動 7 回 127ms・写真の詳細の往復 19 回 217ms）かかっていた。
    /// そのうち一冊の棚（`TripBook.shelfTrips`・全部の写真を日で束ねて並べる）と1年前（写真ごとに日を読む）は、
    /// 写真・開いた印・今日が同じなら同じ答えになる。`HomeTopCardMemo.photoCards` がこれを控える
    struct PhotoCards: Equatable {
        let bookReady: Choice?
        let yearAgo: Choice?
        /// 今年の旅（2026-12-12・`YearRecap`）。時期の外か写真が少なければ nil
        var yearRecap: Choice? = nil
    }

    static func photoCards(today: Date, myPhotos: [Photo], openedBookDays: Set<String>, timeZone: TimeZone) -> PhotoCards {
        PhotoCards(bookReady: bookReady(today: today, myPhotos: myPhotos, openedBookDays: openedBookDays, timeZone: timeZone),
                   yearAgo: oneYearAgo(today: today, myPhotos: myPhotos, timeZone: timeZone),
                   yearRecap: YearRecap.summary(today: today, myPhotos: myPhotos, timeZone: timeZone).map { Choice.yearRecap($0) })
    }

    /// 札の並びの**1枚目**に、撮影スポットを払う入口を置く（2026-11-11 owner「撮影スポットを払う」の①・
    /// 新しい段は足さない）。`cards` は変えない——入口は毎日あるので、`cards` の「当たる札」とは分ける
    ///
    /// - Parameters:
    ///   - choices: `cards` の並び
    ///   - spots: 撮影スポットの索引（左の写真を選ぶ。ほかの札に出ている場所は使わない）
    ///   - today: `today(_:in:)` の今日（写真を日替わりにする）。nil なら索引の先頭から
    ///   - pool: `spots` から作った写真の候補の並び（控えてあれば渡す・2026-11-14 札 #594）。nil ならここで作る
    static func withSwipe(_ choices: [Choice], spots: [OfficialSpot], today: Date?,
                          pool: SpotSwipe.CoverPool? = nil) -> [Choice] {
        let cover = (pool ?? SpotSwipe.CoverPool(spots: spots))
            .cover(spots: spots, excluding: swipeShown(choices), day: swipeDay(today))
        return withSwipe(choices, cover: cover)
    }

    /// 入口の写真に使わない場所（ほかの札に出ている場所・今日の一問の選択肢）
    static func swipeShown(_ choices: [Choice]) -> Set<String> {
        var shown = Set<String>()
        for choice in choices {
            switch choice {
            case .inSeason(let spot, _, _), .wishlistSeason(let spot, _, _): shown.insert(spot.spotId)
            case .quiz(let quiz): shown.formUnion(quiz.choices.map(\.spotId) + [quiz.answer])
            default: break
            }
        }
        return shown
    }

    /// 入口の写真を日替わりにする日の番号（今日が決まらなければ 0）
    static func swipeDay(_ today: Date?) -> Int { today.map(dayNumber) ?? 0 }

    /// 選んだ入口の写真で、入口を1枚目に置く（2026-11-26 判断: 写真は `HomeTopCardMemo.swipeCover` が控える。
    /// 索引の全件を body のたびに数え直さない）
    static func withSwipe(_ choices: [Choice], cover: OfficialSpot?) -> [Choice] {
        [.swipe(cover: cover)] + choices.filter { $0.slot != "spotSwipe" }
    }

    /// 端末の時刻帯の今日を、**その日の UTC 0 時**にする（`TripPlanText` と `TripBook.day` の基準）
    static func today(_ now: Date, in timeZone: TimeZone) -> Date? {
        TripPlanText.date(fromYMD: TripPlanText.ymd(pickedIn: timeZone, now))
    }

    // MARK: - 0. 先頭の旅行プランの札（2026-12-11 owner 承認・札 #875 の3「旅行プランの入口」）

    /// 先頭の旅行プランの札の、日付のあるプランが無い日の中身
    enum PlanEntry: Equatable {
        /// 旅行プランを読んでいる（骨組み）
        case loading
        /// 行きたい場所がある: 「行きたい場所 N か所」。押すと行きたい場所を全部選んだ状態で日付の画面
        case create(wishCount: Int)
        /// 行きたい場所が無い: 「次の旅を決めよう」。押すと観光スポットを払う画面
        case explore
        /// 日付の無いプランがある: 1つならそのプラン（`plan`）、いくつかなら一覧を開く
        case existing(plan: TripPlan?, count: Int)
    }

    /// 旅行プランの読み込み（札を出すかを決める）
    enum PlanLoad: Equatable {
        case loading, loaded, failed
    }

    /// 先頭の旅行プランの札が持つ種類（`lineup` が、3枚の並びからこれを抜いて先頭に置く）
    static let planSlots: Set<String> = ["departure", "onTrip", "planEntry"]

    /// 先頭の旅行プランの札（ログイン中だけ。呼び手が未ログインでは呼ばない）。
    ///
    /// 2026-12-11 判断（札 #875 の3・案の頁「使いづらい画面の案」の 3）: 前は日付のあるプランの出発前（7日以内）と
    /// 旅の最中にしか札が出ず、旅行プランの入口は ≡ とマイページの荷札の奥だった（押す回数 2、行きたい場所から作るまで 4）。
    /// **いつも先頭に1枚置く**（押す回数 1）。中身は
    /// - 読めなかった → 出さない（ホームは壊さない。今と同じ）。読んでいる間は骨組み
    /// - 旅の最中 → 今の「旅の途中」の札（いま一番要る日程なので、出発の近いほかのプランより前）
    /// - 日付のあるプランの出発前 → 今の出発前の札（7日より先でも出す。「出発まで10日」）
    /// - 日付の無いプランがある → そのプラン（1つのとき）か一覧を開く札（2026-12-11 確かめ役の指摘:
    ///   日付を決めていないプランを持つ人に「作る」を出すと、同じ旅を2つ作らせる）。過ぎた旅のプランは数えない
    ///   （次の旅を作る入口を隠さない）
    /// - プランが無い → 行きたい場所があれば「旅行プランを作る」、無ければ「観光スポットを探す」
    /// `wishCount` は選べる行きたい場所の数（`WishlistTripStart.count`）。まだ数えていなければ nil（骨組み）
    static func planCard(today: Date?, plans: [TripPlan], load: PlanLoad, wishCount: Int?) -> Choice? {
        switch load {
        case .failed:
            return nil
        case .loading:
            return .planEntry(.loading)
        case .loaded:
            if let today, let dated = onTrip(today: today, plans: plans) ?? departure(today: today, plans: plans, window: nil) {
                return dated
            }
            // 日付の無いプランだけを数える。過ぎた旅のプランしか無い人には、次の旅を作る入口（作る・探す）を出す
            let undated = plans.filter { $0.startDate == nil }
            if !undated.isEmpty {
                return .planEntry(.existing(plan: undated.count == 1 ? undated[0] : nil, count: undated.count))
            }
            guard let wishCount else { return .planEntry(.loading) }
            return .planEntry(wishCount > 0 ? .create(wishCount: wishCount) : .explore)
        }
    }

    /// ホームの札の並び: 先頭に旅行プランの札（あれば）、後ろに今までの最大3枚（`arrange`）。
    /// 旅行プランの札は3枚の数に入れない（入れると、今週のお題や旅の一冊が押し出される日が増える）。
    /// 先頭の札があるときは、3枚の側から出発前・旅の途中の札を抜く（同じプランを2枚出さない・旅の一冊の枠を空ける）
    /// 先頭が「観光スポットを探す」（払う画面を開く）の日は、3枚の側から払う入口（`spotSwipe`）も抜く
    /// （同じ画面へ行く札を2枚並べない・2026-12-11 確かめ役の指摘）
    static func lineup(_ all: [Choice], audience: Audience, plan: Choice?) -> [Choice] {
        guard let plan else { return arrange(all, audience: audience) }
        var dropped = planSlots
        if plan == .planEntry(.explore) { dropped.insert("spotSwipe") }
        return [plan] + arrange(all.filter { !dropped.contains($0.slot) }, audience: audience)
    }

    /// 旅行プランの読み込み（先頭の札を出すか）。**この人のプランを札に入れ終えたら読めた**（`shownOwner`）。
    /// 取れても、ホームが見えるまで差し替えを待つ間（`pendingPlans`）は骨組みのまま——空の一覧で「作る」を一瞬出さない。
    /// 一度入れたら、読み直しの失敗では札を消さない。一度も読めずに失敗したら出さない
    static func planLoad(me: String?, shownOwner: String?, failed: Bool) -> PlanLoad {
        if let me, shownOwner == me { return .loaded }
        return failed ? .failed : .loading
    }

    // MARK: - 1. 出発が近い

    /// 一番近い出発。**同じ日なら先に作ったプラン**（並びが開くたびに変わらないように）。
    /// `window` が nil なら何日先でも（先頭の旅行プランの札・`planCard`）
    static func departure(today: Date, plans: [TripPlan], window: Int? = departureWindowDays) -> Choice? {
        let candidates = plans.compactMap { plan -> (TripPlan, Int)? in
            guard let start = TripPlanText.date(fromYMD: plan.startDate) else { return nil }
            let days = TripBook.calendarDays(from: today, to: start)
            guard days >= 0, window.map({ days <= $0 }) ?? true else { return nil }
            return (plan, days)
        }
        guard let best = candidates.min(by: { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            return (lhs.0.createdAt ?? lhs.0.planId) < (rhs.0.createdAt ?? rhs.0.planId)
        }) else { return nil }
        return .departure(plan: best.0, daysUntil: best.1)
    }

    // MARK: - 2. 旅の最中

    /// 出発日の翌日から帰着日まで。**帰着日の無いプランは当てない**
    /// （いつまで旅なのか分からないものを「旅の最中」と言い続けない）
    static func onTrip(today: Date, plans: [TripPlan]) -> Choice? {
        let candidates = plans.compactMap { plan -> (TripPlan, Int)? in
            guard let start = TripPlanText.date(fromYMD: plan.startDate),
                  let end = TripPlanText.date(fromYMD: plan.endDate) else { return nil }
            let sinceStart = TripBook.calendarDays(from: start, to: today)
            let untilEnd = TripBook.calendarDays(from: today, to: end)
            guard sinceStart >= 1, untilEnd >= 0 else { return nil }
            return (plan, sinceStart + 1)
        }
        // 重なっていたら、後に出発した方（いま進んでいる方）
        guard let best = candidates.min(by: { $0.1 < $1.1 }) else { return nil }
        return .onTrip(plan: best.0, dayNumber: best.1)
    }

    // MARK: - 3. 一冊ができた

    /// 閉じたばかりで、まだ札から開いていない一冊。**一番新しい旅だけを見る**
    /// ——古い旅の札を後から出さない（新しい旅がもう閉じているなら、そちらが今の話）。
    /// 旅は**マイページの「旅の記録」と同じ棚**（`TripBook.shelfTrips`）。
    /// **自分だけの一冊（非公開の束）も出す**——この札は本人の端末のホームにしか出ない
    static func bookReady(today: Date, myPhotos: [Photo], openedBookDays: Set<String>,
                          timeZone: TimeZone) -> Choice? {
        // **終わりのいちばん遅い一冊を見る。** 棚は始まりの新しい順なので、日付の一冊の途中に
        // 束の一冊があると、束の方が先頭に来て、旅の最中に「閉じた」と言っていた。
        // 日付の一冊どうしは重ならないので、日付だけの棚では今までと同じ一冊になる
        guard let latest = TripBook.shelfTrips(from: myPhotos, timeZone: timeZone, labels: TripBookNames.own)
            .max(by: { $0.end < $1.end }) else { return nil }
        let sinceEnd = TripBook.calendarDays(from: latest.end, to: today)
        let closed = sinceEnd > TripBook.maxGapDays
        let fresh = sinceEnd <= TripBook.maxGapDays + bookFreshDays
        guard closed, fresh, !isOpened(latest, openedBookDays: openedBookDays) else { return nil }
        return .bookReady(trip: latest)
    }

    /// 開いた印に使う鍵（旅の**始まりの日** `YYYY-MM-DD`）。
    ///
    /// 🔴 **旅の id（写真の id をつないだもの）で持たない。** 撮り残しを1枚足す・
    /// 1枚消すだけで id が変わり、開いた一冊の札がまた出てきた
    ///
    /// **束から作った一冊は束の id（`group#…`）で持つ。** 同じ日々に、束の一冊と
    /// 日付で束ねた一冊が並ぶことがある（旅の写真からまとめて上げ、別に公開でも上げた）。
    /// 始まりの日で持つと、片方を開いただけでもう片方の札まで下がる
    static func bookKey(_ trip: TripBook.Trip) -> String {
        trip.groupId != nil ? trip.id : TripPlanText.ymd(trip.start)
    }

    /// 印の日が**この旅の期間の中にあれば**開いたことにする。始まりの日で持つので、
    /// 開いたあとに前の日の写真を足して始まりが早まっても、同じ旅と分かる
    static func isOpened(_ trip: TripBook.Trip, openedBookDays: Set<String>) -> Bool {
        // 束の一冊は束の id だけを見る（日付の鍵では下げない）。日付の鍵は日として読めるものだけ
        // （`group#…` は日として読めないので、日付の一冊を下げない）
        if trip.groupId != nil { return openedBookDays.contains(trip.id) }
        return openedBookDays.contains { key in
            guard let day = TripPlanText.date(fromYMD: key) else { return false }
            return day >= trip.start && day <= trip.end
        }
    }

    // MARK: - 4. 1年前の今ごろ

    /// 1年前の今日に一番近い1枚（前後 `yearAgoWindowDays` 日まで）。**下書きは出さない**
    /// （一冊の札と同じく、公開した写真だけ）。
    /// **撮影日のある写真を先に見る**——撮った日の方が「今ごろ」の話に合う。
    /// 同じ近さなら、いいねの多い方・id の順（開くたびに入れ替わらない）
    static func oneYearAgo(today: Date, myPhotos: [Photo], timeZone: TimeZone) -> Choice? {
        guard let target = TripPlanText.calendar.date(byAdding: .year, value: -1, to: today) else { return nil }
        let candidates = myPhotos.filter { $0.published != false }.compactMap { photo -> (Photo, Int, Bool)? in
            guard let day = TripBook.day(of: photo, in: timeZone) else { return nil }
            let distance = abs(TripBook.calendarDays(from: target, to: day))
            guard distance <= yearAgoWindowDays else { return nil }
            let byUploadDate = !TripBook.hasTakenDay(photo)
            return (photo, distance, byUploadDate)
        }
        guard let best = candidates.min(by: { lhs, rhs in
            if lhs.2 != rhs.2 { return !lhs.2 }
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            if (lhs.0.likes ?? 0) != (rhs.0.likes ?? 0) { return (lhs.0.likes ?? 0) > (rhs.0.likes ?? 0) }
            return lhs.0.id < rhs.0.id
        }) else { return nil }
        return .oneYearAgo(photo: best.0, byUploadDate: best.2)
    }

    // MARK: - 6. この季節の撮影スポット

    /// **日の番号**。`today`（端末の暦の今日を UTC 0 時に置いたもの・`today(_:in:)`）の、紀元
    /// （1970-01-01）からの日数——端末の暦で 0 時を過ぎたら次の日に替わり、同じ日なら何度開いても同じ。
    /// ホームのスポット（季節の札・行きたい場所の札・「いまの季節の撮影スポット」の段）は**日替わり**
    /// （🔴 owner・2026-10-18「今の季節の撮影スポットが毎日同じにみえる」→「日替わりだね」。
    /// 2026-09-30 の「ホームのスポットは週替わり」を覆した。週の番号 `weekNumber` は消した）
    static func dayNumber(_ today: Date) -> Int {
        Int((today.timeIntervalSince1970 / 86_400).rounded(.down))
    }

    /// いまの季節の案内を持つ、写真のある公開済みのスポットから**日替わりで1件**。
    ///
    /// - 季節は `today`（端末の暦の今日を UTC 0 時に置いたもの）の月から決める
    ///   （春3〜5月・夏6〜8月・秋9〜11月・冬12〜2月。`SpotBodyText.season`）
    /// - 候補は `spotId` の順に並べ、**3つの組と1日ぶんの窓**で選ぶ（`HomeDailySpots`）——同じ日なら
    ///   何度開いても同じ札、**3日続けて同じ札は出ない**（隣り合う3日は別の組）。窓の中で写真のある
    ///   最初の1件。写真のある候補の無い組があれば（候補の少ない季節）、写真のある候補を1日1件ずつ回す
    ///   （2件あれば翌日は別の札）。`spotId` は名前と無関係な
    ///   16進なので、県や種別が続けて並ぶことはない
    /// - **下書き・写真の無い行は出さない**（写真が主役の札。下書きを「おすすめ」と
    ///   して出さない）
    ///
    /// - Parameter excluding: 候補から外す `spotId`（行きたい場所の札に出したもの・今日の一問の選択肢）。
    ///   **選ぶ前に外す**ので、外れた日も次の候補が出る
    static func inSeason(today: Date, spots: [OfficialSpot], excluding: Set<String> = []) -> Choice? {
        let guides = seasonGuides(today: today, spots: spots)
        let day = dayNumber(today)
        guard let row = HomeDailySpots.top(guides.rows, day: day, excluding: excluding) else { return nil }
        return .inSeason(spot: row.spot, season: guides.season, guide: row.guide)
    }

    /// いまの季節と、その季節の案内を持つ**公開済み**のスポット（`spotId` の順・案内の文は前後の空白を落とす）。
    /// 季節の札（`inSeason`）と、ホームの「いまの季節のスポット」の段（`HomeSpotShelf`）が同じ候補を使う。
    ///
    /// **南半球の観光スポットは入れない。** 札と段は1つの季節（日本のいまの季節）を名乗るので、半年ずれた場所が
    /// 混じると、12月に「冬」としてシドニーの6月の案内が出る（2026-12-28）。
    /// 自分で「行きたい」に入れた南半球の場所は、その土地の季節で `wishlistSeason` に出る
    ///
    /// **候補は季節の「種類」で選ぶ**（`OfficialSpot.seasonKeys`・2026-10-07）。索引だけの行（分けた置き場）は
    /// 文を持たないので案内は空で返り、画面が詳細を重ねたあとに同じ候補で文が入る（`HomeDetailNeeds`）
    static func seasonGuides(today: Date, spots: [OfficialSpot]) -> (season: String, rows: [(spot: OfficialSpot, guide: String)]) {
        let month = TripPlanText.calendar.component(.month, from: today)
        let season = SpotBodyText.season(ofMonth: month)
        // 2026-11-07 判断（札 #435 / #429）: **同じ索引・同じ季節なら作り直さない。** ホームの `body` は札と段で
        // 何度もここを通り（`choices`・`visibleShelf`・`shelfKey`）、そのたびに 2,853 件を走査していた。
        // 鍵は「配列の中身の置き場（先頭の番地と件数）」+ 季節。**キャッシュが配列を持ち続ける**ので、持っている間は
        // 同じ番地に別の中身が来ない（呼ぶ側が書き換えると配列は複製され、番地が変わる）＝中身が同じことが保証される。
        // 索引が取り直された・詳細が重なった・季節が替わったときは鍵が合わず、作り直す
        let address = spots.withUnsafeBufferPointer { $0.baseAddress.map { UnsafeRawPointer($0) } }
        if let address {
            seasonGuidesLock.lock()
            let hit = seasonGuidesCache
            seasonGuidesLock.unlock()
            if let hit, hit.season == season, hit.address == address, hit.spots.count == spots.count {
                return (season, hit.rows)
            }
        }
        let rows = spots
            .filter { !$0.isDraft && $0.hasSeason(season) && SpotBodyText.season(ofMonth: month, latitude: $0.coords?.lat) == season }
            .map { spot -> (spot: OfficialSpot, guide: String) in
                let text = spot.seasons.first(where: { $0.season == season })?.text ?? ""
                return (spot, text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .sorted { $0.spot.spotId < $1.spot.spotId }
        if let address {
            seasonGuidesLock.lock()
            seasonGuidesCache = SeasonGuidesCache(season: season, address: address, spots: spots, rows: rows)
            seasonGuidesLock.unlock()
        }
        return (season, rows)
    }

    /// `seasonGuides` の直近の答え（1件）。`spots` を持つことで、鍵の番地が使い回されないようにする
    private struct SeasonGuidesCache {
        let season: String
        let address: UnsafeRawPointer
        let spots: [OfficialSpot]
        let rows: [(spot: OfficialSpot, guide: String)]
    }
    nonisolated(unsafe) private static var seasonGuidesCache: SeasonGuidesCache?
    private static let seasonGuidesLock = NSLock()

    /// 行きたい場所の札の眉と読み（「行きたい場所　秋」。2026-12-02 から日本語の表示は眉の字もこれ。英語の表示の眉は「WISHLIST」）
    static func wishlistEyebrow(_ season: String) -> String {
        guard let label = SpotBodyText.seasonLabel(season) else {
            return L("行きたい場所", "Your wishlist")
        }
        return L("行きたい場所\u{2002}\(label)", "Your wishlist\u{2002}\(label)")
    }

    /// 季節の札の眉の読み（「今日の観光スポット　秋」）。**日替わり**なのでそう名乗る（2026-10-18・
    /// 週替わりの間は「今週の」）。知らない季節は季節を付けない。見える眉の字は `seasonCardEyebrow`（季節を付けない）
    static func seasonEyebrow(_ season: String) -> String {
        guard let label = SpotBodyText.seasonLabel(season) else {
            return L("今日の観光スポット", "Today's photo spot")
        }
        return L("今日の観光スポット\u{2002}\(label)", "Today's photo spot\u{2002}\(label)")
    }

    /// 季節の札の見える眉（「今日の観光スポット」。英語の表示は「AUTUMN SPOT」の形）。
    ///
    /// 2026-12-02 判断（確かめ役の指摘）: 眉は1行で幅を固定する（`JPEyebrowLine`。AX の大きさまでは折り返さない）。
    /// 375pt の並びの札の字の幅は、375 − 余白 32 − 次の札の見せ幅 8 − すき間 8 − 写真 112 − 内の余白 28 − 「›」と間 約 20 ＝ 約 167pt。
    /// 文字 xxxLarge では眉（caption2）が 17pt になり、「今日の観光スポット　秋」（11.5 字）は約 203pt ではみ出す。
    /// 季節を外した9字なら約 159pt で収まる。季節は読み上げ（`seasonEyebrow`）と札の一行（季節の撮影の案内）で伝わる
    static func seasonCardEyebrow(_ season: String) -> String {
        L("今日の観光スポット", "\(season.uppercased()) SPOT")
    }

    /// ホームの上の札の眉の字の数の上限（日本語の表示）。上の見積もりで 9 字まで1行に収まる
    static let cardEyebrowMaxCharacters = 9

    // MARK: - 5. 行きたい場所のこの季節

    /// 「行きたい」に入れた公開済みのスポットのうち、いまの季節の案内を持つものから
    /// **日替わりで1件**（2026-10-18・季節の札と段にそろえて週替わりから変えた。`spotId` の順に並べ、
    /// 日の番号で1件ずつ進める。行きたい場所は数件しかないので半分には分けない——2件以上あれば翌日は別の札）。
    /// **写真は無くてもよい**——自分で選んだ場所なので、写真が無くても出す価値がある。
    /// `excluding`（今日の一問の選択肢の `spotId`）は**選ぶ前に外す**（`inSeason` と同じ）
    static func wishlistSeason(today: Date, spots: [OfficialSpot], wishlist: Set<String>,
                               excluding: Set<String> = []) -> Choice? {
        guard !wishlist.isEmpty else { return nil }
        let month = TripPlanText.calendar.component(.month, from: today)
        let candidates = spots
            .filter { !$0.isDraft && !excluding.contains($0.spotId) && wishlist.contains(SavedSpotKey.official($0.slug)) }
            // 季節は場所ごとに、その土地のもの（南半球は半年ずれる）
            .map { (spot: $0, season: SpotBodyText.season(ofMonth: month, latitude: $0.coords?.lat)) }
            .filter { $0.spot.hasSeason($0.season) }
            .sorted { $0.spot.spotId < $1.spot.spotId }
        guard !candidates.isEmpty else { return nil }
        let day = dayNumber(today)
        let index = ((day % candidates.count) + candidates.count) % candidates.count
        let (spot, season) = candidates[index]
        // 文は詳細（索引だけの行は空・`seasonGuides` の注記）
        let guide = spot.seasons.first(where: { $0.season == season })?.text ?? ""
        return .wishlistSeason(spot: spot, season: season, guide: guide.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
