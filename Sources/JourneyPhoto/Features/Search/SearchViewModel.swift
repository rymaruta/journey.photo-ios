import SwiftUI

/// 探すの状態と読み込み（写真の絞り込み・発見の段・人の検索）。画面は `SearchView`。
@MainActor
final class SearchViewModel: ObservableObject {

    @Published private(set) var users: [UserProfile] = []
    @Published private(set) var isSearching = false
    /// 人の検索が**通信などで失敗した**（「見つかりませんでした」と分ける）
    @Published private(set) var usersFailed = false
    /// 人の検索に**短すぎる語**（英数字1字・`@` だけ）。サーバーは探さずに空で返すので、
    /// 「見つかりませんでした」と言わずに何字から探せるかを出す
    @Published private(set) var peopleQueryTooShort = false
    /// いまの `users` を引いた語。**同じ語で失敗した回は一覧を残す**
    /// （通報・引き下げで読み直して圏外だった回に、開いているプロフィールの元の行を消さない）
    private var usersQuery: String?
    /// 写真の一覧を取れなかった（読み込み中・0枚と分ける）
    @Published private(set) var loadFailed = false
    /// 最初の読み込みが（成功でも失敗でも）返ったか
    @Published private(set) var hasLoaded = false
    /// 候補タグと枚数（提案の絵の「winter 13」）
    @Published private(set) var tagCounts: [(tag: String, count: Int)] = []
    /// 丸い札に出す分類と、その代表写真（モック9-2）
    @Published private(set) var categoryCovers: [CategoryCovers.Item] = []
    /// 発見の塊（モック2）
    @Published private(set) var popularSpots: [DiscoverySections.Spot] = []
    /// 格子に出す数だけ（`SearchDiscovery.seasonalPreview`）
    @Published private(set) var seasonal: [Photo] = []
    /// 「すべて →」の先に並べる全部
    @Published private(set) var seasonalAll: [Photo] = []
    /// おすすめ · [カテゴリ名]（板 11）
    @Published private(set) var featured: FeaturedGroups.Group?
    /// 種類チップ（板 11）
    @Published private(set) var scope: SearchScope = .all
    /// 機材から探す（モック9）。**焦点距離で分ける**——レンズ名では
    /// ズーム1本が広角も望遠も含んでしまう
    @Published private(set) var gear: [GearGroups.Section] = []
    /// 色から探す（モック9-5）
    @Published private(set) var colors: [ColorFamilies.Section] = []
    @Published private(set) var category: String?
    @Published private(set) var sort: GallerySort = .new
    /// 季節・時間帯で絞る（2026-10-03・戦略の計画6）。写真と撮影スポットの両方に効く（`ShootingTime`）
    @Published private(set) var timeFilter = ShootingTime.Filter()
    /// 撮影時刻の分かる写真がある時間帯（無い札は薄く出す）
    @Published private(set) var dayPartsWithPhotos = Set<ShootingTime.DayPart>()
    /// 「時間帯で探す」の札の写真（`ShootingTime.covers`）。**nil はまだ選んでいない**（札は骨組み）。
    /// 写真の一覧が替わったときだけ、主スレッドの外で選び直す（`refreshDayPartCovers`）
    @Published private(set) var dayPartCovers: [ShootingTime.DayPart: Photo]?
    /// 札の写真を選んでいる途中の仕事。一覧が続けて替わったら前の分は取り消す
    private var dayPartCoverTask: Task<Void, Never>?

    /// 画面に出す写真。**打っていないときはカテゴリ／タグの結果を出す**
    /// ——空の画面にしない（探しに来た人を手ぶらで帰さない）
    ///
    /// 2026-10-28 判断: **絞り方の材料が同じ間は1回だけ作る**（`ShownKey`）。画面は1回の描き直しで
    /// 件数・空かどうか・格子のために5〜6回読むので、そのたびに全写真を絞って並べ替えていた
    /// （1打鍵ごとに5〜6回）。材料（語・並び・種類・カテゴリ・季節と時間帯・一覧）が1つでも
    /// 変われば作り直す
    var shown: [Photo] {
        let key = ShownKey(query: query, sort: sort, scope: scope, category: category,
                           timeFilter: timeFilter, photosVersion: photosVersion)
        if let cached = shownCache, cached.key == key { return cached.photos }
        // 打っていないときは全部（タグ／撮影地はその欄を持つ写真）、
        // 打っているときは種類ごとの欄に当てる（`SearchScope`）
        let photos = sort.apply(filtered(query: query))
        shownCache = (key, photos)
        shownBuilds += 1
        return photos
    }

    /// `shown` を作る材料。**`filtered(query:)` と `sort` が読むものを全部入れる**
    /// （足し忘れると、材料が変わっても古い結果を出す）
    private struct ShownKey: Equatable {
        let query: String
        let sort: GallerySort
        let scope: SearchScope
        let category: String?
        let timeFilter: ShootingTime.Filter
        /// 一覧（`allPhotos`）と探すための字（`searchTexts`）の版
        let photosVersion: Int
    }

    /// 最後に作った `shown` と、その材料。`@Published` にしない（読むだけで描き直させない）
    private var shownCache: (key: ShownKey, photos: [Photo])?
    /// `shown` を作り直した回数（試験で「1回だけ作る」を確かめる口）
    private(set) var shownBuilds = 0
    /// `allPhotos`・`searchTexts` が替わるたびに上げる（`ShownKey.photosVersion`）
    private var photosVersion = 0

    /// タグのチップと、**押したときに出る枚数**（0 もそのまま持つ。出すかどうかは画面）。
    ///
    /// 並びと候補は `tagCounts`（タグを持つ写真の数）で決め、数は押した後の
    /// 結果（`shown` と同じ絞り方）で出す。「すべて」「写真」はタグの語を題・
    /// 撮影地にも当てる（`SearchScope`）ので、タグの数を出すと「山 1」を押して
    /// 富士山・山中湖の写真まで出て数が合わなかった。
    /// **打鍵ごとには数え直さない**——一覧・種類・カテゴリが変わったときだけ
    /// （`refreshTagChips`）。描くたびに数えると、12語×全写真の文字の畳み込みが走る
    @Published private(set) var tagChips: [(tag: String, count: Int)] = []

    private func refreshTagChips() {
        tagChips = tagCounts.map { (tag: $0.tag, count: filtered(query: $0.tag).count) }
    }

    /// 写真 id → 探すための畳んだ字（題・説明・撮影地・カテゴリ・タグ）。一覧が変わったときだけ作る
    /// ——`shown` は描くたびに何度も読まれるので、そのたびに全写真の説明を畳み直さない（2026-10-07）
    private var searchTexts: [String: String] = [:] {
        didSet { photosVersion &+= 1 }
    }

    /// `shown` の絞り方（並べ替えの前まで）
    private func filtered(query: String, filter: ShootingTime.Filter? = nil) -> [Photo] {
        // 季節・時間帯はカテゴリと同じく、語と種類で絞った上にかける（「秋の京都」）
        let base = ShootingTime.photos(scope.photos(allPhotos, query: query, texts: searchTexts), filter: filter ?? timeFilter)
        guard let category else { return base }
        let key = CategoryChoices.key(category)
        return base.filter { CategoryChoices.key($0.category ?? "") == key }
    }

    /// いま打っている文字（`shown` の出し分けに使う）。
    /// **変わったら描き直す**——写真の絞り込みはここから導く
    @Published private var query = ""

    /// 発見の段（`SearchDiscovery.order` の並び）。中身の無い段は出さない。
    /// - Parameter hasQuiz: 今日の一問が取れた（取れた日だけ段を置く・2026-11-12）
    /// - Parameter hasRecentSpots: 最近見た観光スポットがある（初めての人には出さない・札 #797）
    /// - Parameter hasSights: 「季節で探す」の札が1つ以上ある（0件の札は出さない）
    /// - Parameter hasDayParts: 当たるものがある時間帯が1つ以上ある（「時間帯で探す」・0件の札は出さない）
    func discovery(hasQuiz: Bool = false, hasRecentSpots: Bool = false, hasSights: Bool = false,
                   hasDayParts: Bool = false) -> [SearchDiscovery.Section] {
        var present = Set<SearchDiscovery.Section>()
        if hasQuiz { present.insert(.quiz) }
        if hasRecentSpots { present.insert(.recentSpots) }
        if hasSights { present.insert(.sights) }
        if hasDayParts { present.insert(.dayParts) }
        if !popularSpots.isEmpty { present.insert(.spots) }
        // 場所から探すの段はいつも置く（札はアプリに持つ写真・件数の読み込み中は札が骨格を出す・札 #797）
        present.insert(.places)
        if featured != nil { present.insert(.featured) }
        if !colors.isEmpty { present.insert(.colors) }
        if !seasonal.isEmpty { present.insert(.seasonal) }
        if !gear.isEmpty { present.insert(.gear) }
        // 構図のガイドはアプリの中の作例なので、いつも置く（頁29 案4）
        present.insert(.composition)
        return SearchDiscovery.sections(present: present)
    }

    /// 「いまの季節の写真」の先の小さい字（どのタグで集めたかを隠さない。英語表示では英語）
    var seasonalNote: String {
        DiscoverySections.seasonalNote()
    }

    func select(scope: SearchScope) {
        self.scope = scope
        refreshTagChips()
    }

    func select(category: String?) {
        // 押し直したら外す
        if let category, let current = self.category,
           CategoryChoices.isChosen(current: current, choice: category) {
            self.category = nil
        } else {
            self.category = category
        }
        refreshTagChips()
    }

    func select(sort: GallerySort) { self.sort = sort }

    /// 季節を選ぶ。**押し直したら外す**（カテゴリと同じ）
    func select(season: ShootingTime.Season?) {
        timeFilter.season = (season == timeFilter.season) ? nil : season
        refreshTagChips()
    }

    /// 時間帯を選ぶ。押し直したら外す
    func select(dayPart: ShootingTime.DayPart?) {
        timeFilter.dayPart = (dayPart == timeFilter.dayPart) ? nil : dayPart
        refreshTagChips()
    }

    /// 文で探したときの読み取りを、季節・時間帯のチップに入れる（札 #623・`SearchSentence.filter(applying:to:)`）。
    /// 押し直しで外す `select` と違い、**読めた軸を選んだ状態にする**（もう選んでいても外さない）
    func apply(reading: SearchSentence.Reading) {
        let next = SearchSentence.filter(applying: reading, to: timeFilter)
        guard next != timeFilter else { return }
        timeFilter = next
        refreshTagChips()
    }

    /// 語と季節・時間帯を替えたら何枚になるか（文で探して0件のときの外し方を選ぶ・`SearchSentence.relaxation`）。
    /// 種類とカテゴリは今のまま
    func count(query: String, filter: ShootingTime.Filter) -> Int {
        filtered(query: query, filter: filter).count
    }

    /// 季節・時間帯をそのまま置く（0件で1つ外す・戻す。`SearchSentence.removing` / `restoring`）
    func set(timeFilter next: ShootingTime.Filter) {
        guard next != timeFilter else { return }
        timeFilter = next
        refreshTagChips()
    }

    /// 季節・時間帯をまとめて外す。**画面にボタンは置いていない**（札を押し直せば1つずつ外れる）
    func clearTimeFilter() {
        timeFilter = ShootingTime.Filter()
        refreshTagChips()
    }

    /// 種類・カテゴリ・季節と時間帯を全部外す（使う人が替わったとき）。並びはそのまま
    func clearFilters() {
        scope = .all
        category = nil
        clearTimeFilter()
    }

    /// 読み込んだ写真そのもの。**スポットの画面に渡す**
    /// ——`shown` は絞り込んだあとなので、突き合わせ（近くの地点など）に
    /// 使うと、絞った瞬間に「近く」が消える
    var everything: [Photo] { allPhotos }

    private var allPhotos: [Photo] = [] {
        didSet { photosVersion &+= 1 }
    }
    /// 打つたびに投げない。**最後の打鍵から少し待つ**
    private var searchTask: Task<Void, Never>?
    /// 何回目の検索か。**返事を反映してよいのは、いちばん新しい回だけ**
    /// ——取り消した回の返事が後から届いても捨てる
    private var searchGeneration = 0

    /// どの読み出し口の回で読んだか（`PublicGalleryService.restrictedEpoch`）
    /// 最後に知らされた読み出し口の回（`restrictedChanges`）
    private var loadedEpoch: Int?
    /// **手元の一覧を作った回**（サービスが返す）。画面が知らされた回ではなく、
    /// 一覧の中身が誰の読み出し口で読まれたかで「前の人の一覧か」を見分ける。
    /// 知らせより先に読み直しが終わると、画面の回は nil のままでも、中身は
    /// 前の人（切り替え前）の限定公開を含みうる
    private var listEpoch: Int?

    func loadPhotos(environment: AppEnvironment, epoch: Int) async {
        // **2つを分けて見る。**
        // - 人が替わった（知らされた回が進んだ）→ 画面の選択を片づける
        // - 一覧が古い（一覧を作った回が今の回より前）→ 一覧を捨てて読み直す
        // 新しい人の一覧が知らせより先に届くことがある（ブロックの差し替えで
        // 読み直しが先に走る）。一覧の古さだけで決めると、そのとき選択が残った
        // まだ知らされていない（最初の知らせ）ときは、手元の一覧の回と比べる
        // ——知らせより先に読み直しが一覧を埋め、その一覧でカテゴリを選んだ後に
        // 人が替わると、最初の知らせで選択が外れなかった
        let switched = (loadedEpoch ?? listEpoch).map { $0 < epoch } ?? false
        let stale = listEpoch.map { $0 < epoch } ?? false
        // 回は戻さない（2回続けて替わった後に古い知らせが届いても、古い一覧を通さない）
        loadedEpoch = max(loadedEpoch ?? epoch, epoch)
        if switched {
            // 選んでいたカテゴリを外す（次の人の一覧に無いと、0件で選択中の札も見えない）
            category = nil
        }
        guard allPhotos.isEmpty || stale else {
            if switched { rebuildDerived() }
            return
        }
        // 🔴 **一覧が古ければ、読み直しに失敗しても前の一覧を残さない**
        // （前の人の限定公開の写真が入っている）
        if stale {
            allPhotos = []
            listEpoch = nil
            // 読み直しが返るまでは「読み込み中」（前の結果で「見つかりません」を出さない）
            hasLoaded = false
            rebuildDerived()
        }
        await reloadPhotos(environment: environment)
    }

    /// 手元の公開一覧を「見せない」の写しで絞り直す（通信なし）。
    /// **戻った瞬間のフラッシュを止める**（`SearchView.onAppear`）。何度掛けても同じ
    func applyHidden(_ hidden: ModerationSnapshot) {
        allPhotos = hidden.visible(allPhotos)
        rebuildDerived()
    }

    /// 控えがあっても読み直す。**ブロック／通報のあとに使う**
    /// ——`loadPhotos` は一度読んだら二度と読まないので、そのままだと
    /// ブロックした相手の写真が検索結果に残り続ける。
    /// - Parameter hidden: いまの「見せない」。取れなかった回に手元の一覧を絞る
    ///   （公開一覧の絞り込みは返す値にしか掛からない——ブロックの直後に
    ///   読み直しが落ちると、ブロックした人の写真が手元に残っていた）
    func reloadPhotos(environment: AppEnvironment, force: Bool = false,
                      hidden: ModerationSnapshot? = nil) async {
        let startedAt = loadedEpoch
        do {
            let fetched = try await environment.gallery.fetchPhotosTagged(force: force)
            // **知らされた回より古い一覧は書かない**（人の切り替えの前に読んだもの）。
            // 新しい回の一覧は、知らせより先に届いても書く（中身は今の人のもの）
            // 一覧の回とも比べる（知らせより先に新しい一覧が入った後、古い取得が
            // 遅れて返っても上書きしない）
            let newest = max(loadedEpoch ?? .min, listEpoch ?? .min)
            if fetched.epoch < newest { return }
            allPhotos = fetched.photos
            listEpoch = fetched.epoch
            loadFailed = false
        } catch {
            // 失敗の知らせは、始めてから回が替わっていなければ出す
            // （替わっていれば、今の回の読み込みが状態を決める）
            guard startedAt == loadedEpoch else { return }
            // 取れなかった回は手元のぶんを残す（引き下げの失敗で一覧を消さない）
            if let hidden { allPhotos = hidden.visible(allPhotos) }
            loadFailed = true
        }
        hasLoaded = true
        rebuildDerived()
    }

    /// 一覧から作る段（チップ・発見の段・カテゴリ）を作り直す。
    /// **人が替わって一覧を空にしたときも呼ぶ**——呼ばないと、読み直しが返るまで
    /// 前の人の一覧（限定公開を含む）から作ったチップ・季節の写真・機材が残っていた
    private func rebuildDerived() {
        // 先に作る（下の `refreshTagChips` も `filtered` を通る）
        searchTexts = PhotoQuery.searchTexts(allPhotos)
        tagCounts = PhotoQuery.tagCounts(in: allPhotos)
        refreshTagChips()
        popularSpots = DiscoverySections.popularSpots(in: allPhotos)
        seasonalAll = DiscoverySections.seasonal(in: allPhotos, limit: .max)
        seasonal = Array(seasonalAll.prefix(SearchDiscovery.seasonalPreview))
        featured = SearchDiscovery.featured(in: allPhotos)
        // **機材・色は枚数で切らない**（既定は12）。行の「N枚」と押した先の一覧は
        // 段の写真そのものなので、12で切ると13枚目から先が数えられず出てこなかった。
        // 行に描くのは先頭の1枚だけ。押した先の格子（`PhotoGrid`）は `LazyVStack` で
        // 見える段だけを作る（2026-10-28）
        gear = GearGroups.sections(in: allPhotos, limit: .max)
        categoryCovers = CategoryCovers.items(in: allPhotos)
        colors = ColorFamilies.sections(in: allPhotos, limit: .max)
        dayPartsWithPhotos = ShootingTime.dayParts(photos: allPhotos, spots: [])
        refreshDayPartCovers()
    }

    /// 時間帯の札の写真を選び直す（全部の写真をなめるので主スレッドの外・`OffMain.run`）。
    /// 選び終わるまでは前の札を残す（戻るたびに骨組みへ瞬かない）。ただし**一覧から消えた写真**
    /// （ブロック、通報、人の切り替え）は、待たずにすぐ外す
    private func refreshDayPartCovers() {
        let photos = allPhotos
        let version = photosVersion
        if let current = dayPartCovers {
            let left = current.filter { cover in photos.contains { $0.id == cover.value.id } }
            if left.count != current.count { dayPartCovers = left }
        }
        dayPartCoverTask?.cancel()
        dayPartCoverTask = Task { [weak self] in
            let covers = await OffMain.run { ShootingTime.covers(photos: photos) }
            guard !Task.isCancelled, let self, self.photosVersion == version else { return }
            self.dayPartCovers = covers
        }
    }

    func search(_ query: String, environment: AppEnvironment) async {
        startSearch(query, environment: environment)
    }

    /// 人の検索を始める（待たずに返す）。打った字を受けたその場で呼ぶ（2026-12-13 軽量化・札 #899）。
    /// 欄の字・送った字・人の一覧を同じ回で替えるので、1字打つたびの画面の組み直しが1回で済む
    func startSearch(_ query: String, environment: AppEnvironment) {
        let service = environment.search
        startSearch(query) { try await service.search(query: $0) }
    }

    /// 人の一覧を最後に探し始めた語（同じ語で2回始めないための目印）
    var lastSearchedQuery: String { query }

    /// サーバーが探す語か（`userSearch.ts` の `normalizeQuery` と `isSearchableQuery` と同じ）
    nonisolated static func isSearchablePeopleQuery(_ raw: String) -> Bool {
        var q = Substring(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        while q.first == "@" { q = q.dropFirst() }
        let normalized = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return false }
        if normalized.unicodeScalars.contains(where: { !$0.isASCII }) { return true }
        return normalized.utf16.count >= 2
    }

    /// 人の検索の本体。**引き先を差し替えられる**（テストで返事の順を操るため）。
    ///
    /// - 待ちの間（打鍵のあとの 300ms）も**探している扱い**にする。
    ///   そうしないと、その間だけ「見つかりませんでした」がちらつく
    /// - 返事を反映するのは**いちばん新しい回だけ**。取り消した回の返事が
    ///   後から届いて人の一覧を上書きしたり、新しい回の途中で
    ///   「探しています…」を消したりしない
    /// - 空にしたら人の一覧も空にする（前の語の人を残さない）
    func search(_ query: String,
                debounce: Duration = .milliseconds(300),
                fetchUsers: @escaping @MainActor (String) async throws -> [UserProfile]) async {
        startSearch(query, debounce: debounce, fetchUsers: fetchUsers)
    }

    /// `search(_:debounce:fetchUsers:)` の本体。待つ所は中の `searchTask` だけなので、呼んだその場で終わる
    func startSearch(_ query: String,
                     debounce: Duration = .milliseconds(300),
                     fetchUsers: @escaping @MainActor (String) async throws -> [UserProfile]) {
        searchTask?.cancel()
        searchGeneration += 1
        let generation = searchGeneration
        self.query = query
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        // **サーバーが探さない語は送らない。** `userSearch.ts` は先頭の `@` を落とし、英数字だけ
        // なら2字から探す（満たさないと探さずに空を返す）。空の答えを「見つかりませんでした」
        // と出すと、居る人を居ないと言う（Web は `isSearchableQuery` を満たすまで言わない）
        let searchable = Self.isSearchablePeopleQuery(trimmed)
        peopleQueryTooShort = !trimmed.isEmpty && !searchable
        guard searchable else {
            users = []
            usersQuery = nil
            isSearching = false
            usersFailed = false
            return
        }
        // 写真は手元の一覧から即座に絞る（往復しない・`shown` が `query` から導く）

        // 2026-11-22 判断（札 #695）: 別の語に打ち替えたら、返事を待つ間も前の語の人を出さない（「探しています…」を出す）。
        // 前は返事が着くまで前の語の人が「人」の段に残り、押すと関係ない人のページが開いた。
        // 同じ語での読み直し（通報・ブロックの後）は今の一覧を残す
        if usersQuery != trimmed {
            users = []
            usersQuery = nil
        }
        isSearching = true
        searchTask = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled, generation == self.searchGeneration else { return }
            // **失敗を0人にしない。** 圏外で「見つかりませんでした」と出すと、
            // 居る人を「居ない」と言うことになる
            let found: [UserProfile]?
            do {
                found = try await fetchUsers(trimmed)
            } catch {
                found = nil
            }
            guard !Task.isCancelled, generation == self.searchGeneration else { return }
            if let found {
                users = found
                usersQuery = trimmed
            } else if usersQuery != trimmed {
                // 別の語の人を残さない
                users = []
                usersQuery = nil
            }
            usersFailed = found == nil
            isSearching = false
        }
    }

}
