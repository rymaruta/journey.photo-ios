import Foundation
import Combine

/// 撮影地マップの頭。絞りの条件を持ち、地図は `shown` から描く。
/// リストは同じ条件（上の欄・カテゴリ）で `photos` と撮影スポットを
/// 都道府県ごとにまとめる（`RegionList`）。
///
/// 絞るのは手元の配列だけ。打っている間に通信はしない。
@MainActor
final class PhotoMapViewModel: ObservableObject {

    /// 「リストで見る」のシートの中の切り替え（2026-12-11 判断・札 #875 の案4）。
    /// 前は地図の上に「地図 / スポット / リスト」の札を積んでいた（#426）。地図は画面いっぱいにし、
    /// 一覧はシートにまとめた。目印は `map.list.<名前>`
    enum ListMode: String, CaseIterable, Identifiable, Hashable {
        /// 観光スポットを近い順に / 都道府県ごとのまとまり
        case spots, regions
        var id: String { rawValue }
        var label: String {
            switch self {
            case .spots: return L("観光スポット", "Spots")
            case .regions: return L("県ごと", "By prefecture")
            }
        }
    }

    @Published private(set) var photos: [Photo] = []
    @Published private(set) var loaded = false
    /// 見頃の前線（紅葉、雪、桜の写真が、この7週間にどこで撮られたか・`SeasonFront`）。
    /// **写真が替わったときだけ作り直す**（描くたびに全件を読まない）
    @Published private(set) var seasonFront = SeasonFront.Snapshot.empty
    /// 前線を作るときの「今」。**試験のためだけに差し替える**
    var now: () -> Date = { Date() }
    /// 写真の一覧を取れなかった（圏外で控えも無い）。**0枚とは分ける**
    @Published private(set) var loadFailed = false
    /// 撮影スポットの行・画面で写真の数を言ってよいか（読み込み前・初回の失敗で手元が空なら「0枚」と言わない）。
    /// 地図の行・リスト・札・撮影スポットの画面は**全部これを読む**（2026-11-11 確かめ役の指摘: 画面ごとに
    /// 式を書いていて、どこかを `true` に固定しても試験が落ちなかった。`MapPhotosKnownTests` が動きで見る）
    var photosKnown: Bool {
        SpotScreen.photosKnown(loadFailed: loadFailed || !loaded, photos: photos)
    }
    /// 絞りに効いている語。**入れたらその場で絞り直す**（探すから来た語・× で消す・確定）。
    /// 欄に打っている途中の字は `typedQuery` に入り、間引いてからここへ写す
    @Published var query = "" {
        didSet {
            // 欄の字もそろえ、待っている写しは捨てる（古い字で上書きしない）
            queryDebounceTask?.cancel()
            queryDebounceTask = nil
            if typedQuery != query { typedQuery = query }
            refresh()
        }
    }

    // MARK: - もしかして（2026-12-26）

    /// 「もしかして」で選んだ所の枠。名前の似た所や同じ名前の撮影地がほかにあっても、選んだ所へ寄せる。
    /// 語でもほかの絞り込みでも、絞り直したら捨てる（`refresh`）
    private var suggestedFrame: MapFraming.Frame?

    /// 語が何にも当たらないと決まったか（索引と別名を取り終えてから。ほかの絞り込みで隠れた所は、打ち間違いではない）
    var searchesCloseSpots: Bool {
        hasNothingToShow && !MapSearch.fold(textQuery).isEmpty && !withoutPhotos && place == nil
            && officialIndexState == .ready && aliasesSettled
    }

    /// 「もしかして」で選んだ所を欄の語にして、そのピンを返す（画面は枠へ寄せて札を開く）
    func choose(suggested spot: OfficialSpot) -> OfficialPins.Pin? {
        areaFrame = nil
        query = spot.name
        suggestedFrame = spot.coords.flatMap { MapFraming.frame(for: [(latitude: $0.lat, longitude: $0.lng)]) }
        return officialPins.first { $0.spotId == spot.spotId }
    }

    /// 検索欄に打っている字（欄の束ね先）。**打つたびには絞り直さない**——
    /// 1字ごとに全件を絞り、ピンを束ね直していた（docs/QUALITY_2026-10-03.md の P2）。
    /// 打つのが `queryDebounce` だけ止まったら `query` へ写す。確定（return）は `commitTypedQuery()`、
    /// × は `query = ""` でその場で効かせる。
    ///
    /// 2026-10-07 判断: 間引きは 250ms。探すの人の検索（`SearchViewModel.search`・300ms）は通信の
    /// ための待ちで、ここは手元の絞りだけなので少し短くする。仕組みは同じ（前の待ちを取り消し、
    /// 眠ってから写す）だが、あちらは通信の回の番号まで持つので関数は分けたまま
    @Published var typedQuery = "" {
        didSet {
            guard typedQuery != oldValue else { return }
            scheduleQueryCommit()
        }
    }

    /// 打つのが止まってから絞るまでの間。**試験のためだけに差し替える**
    var queryDebounce: Duration = .milliseconds(250)
    private var queryDebounceTask: Task<Void, Never>?

    /// 打っている字を、いま絞りに効かせる（return・試験）。同じ語なら何もしない
    func commitTypedQuery() {
        queryDebounceTask?.cancel()
        queryDebounceTask = nil
        guard query != typedQuery else { return }
        query = typedQuery
    }

    /// 欄で確定した（return）。種類の名前なら、欄を空けてチップの選択へ移す（欄の中に「建築 ×」が出る）。
    /// 打っている途中（間引きの回）には移さない——続けて打つ語を欄から消さない
    func submitQuery() {
        commitTypedQuery()
        guard let typed = typedCategory else { return }
        category = typed
        query = ""
    }

    /// 間引きの待ちが済むまで待つ。**試験のためだけ**
    func awaitTypedQuery() async {
        await queryDebounceTask?.value
    }

    private func scheduleQueryCommit() {
        queryDebounceTask?.cancel()
        queryDebounceTask = nil
        // `query` の didSet から揃えた回（同じ字）は待たない
        guard typedQuery != query else { return }
        let delay = queryDebounce
        queryDebounceTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.commitTypedQuery()
        }
    }

    /// 絞り直した回数。**打つたびに絞り直していないことを試験で数えるためだけ**
    private(set) var refreshCount = 0
    /// チップで選んだ種類（写真の分類）
    @Published private(set) var category: String?
    /// 欄の語が種類の名前そのもの（「建築」「自然」など）なら、その種類（`CategoryChoices.named`）。
    /// 2026-12-11 判断（札 #875 の案4）: 欄に種類の名前を打てば、チップを開かずに種類で絞る（押す回数 0）。
    /// その間は語を撮影地や観光スポットの名前には当てない（当てると「建築」で観光スポットのピンが消える）。
    /// 絞り直す（`refresh`）ときだけ決める——描くたびに語を比べない
    @Published private(set) var typedCategory: String?
    /// いま写真に効いている種類。欄に打った種類がチップより先（いま打っている方が新しい）
    var activeCategory: String? { typedCategory ?? category }
    /// 「写真がまだ無い所」で絞っているか（頁29 案5・2026-12-16 owner「4,5も欲しいね」）。
    /// 絞っている間は写真のピンを出さず、観光スポットのピンを写真の結びが1枚も無いものだけにする。
    /// 種類のチップとは同時に効かせない（種類は写真の分類で、写真を出さない絞りと重ならない）
    @Published private(set) var withoutPhotos = false
    /// 場所のバッジが数える所だけに絞っているか（「近くの城を地図で見る」・2026-12-22）。`withoutPhotos` と同じく
    /// 写真のピンは出さず、種類のチップとは同時に効かせない
    @Published private(set) var place: BadgePlace?
    /// 写真のピンを出さない絞り込みの間か
    var hidesPhotos: Bool { withoutPhotos || place != nil }
    /// 写真の結びがある観光スポット（`withoutPhotos` の間だけ、絞り直すときに数え直す）
    private var spotsWithPhotos: Set<String> = []
    /// シートの中の切り替え（観光スポット / 県ごと）
    @Published var listMode: ListMode = .spots
    /// 「このエリアを検索」で固定した範囲
    @Published private(set) var areaFrame: MapFraming.Frame?

    /// いま地図に見えている範囲。`onMapCameraChange` が届くたびに入れ替わる。
    ///
    /// **`@Published` にしない。** 地図を動かすたびに知らせを出すと、
    /// 画面 → 描き直し → カメラの知らせ → 画面… と回り続ける。
    /// 実機で**マップのタブを押すとアプリが固まった**（CI の UI テストが
    /// 4分待って応答を得られず落ちた・run 37）。**見えている範囲は
    /// 描画に要らない**——押したときに読めればよい。
    private(set) var visibleFrame: MapFraming.Frame?

    /// 「このエリアを検索」を押せるか。**一度 false → true になるだけ**
    /// （ここだけは画面に要るので知らせるが、回り続けない）
    @Published private(set) var canSearchArea = false

    /// 条件に合う写真。座標の無い写真は入らない（`MapSearch` の約束）。
    ///
    /// **計算のたびに絞り直さない。** 画面は1回描くあいだに `shown` と
    /// `pins` を5回以上読む（空の判定・件数・ピン・札）ので、
    /// 計算属性のままだと写真の数だけ何度も走る。
    @Published private(set) var shown: [Photo] = []

    /// ピン（約1km で束ねた写真）
    @Published private(set) var pins: [MapPin] = [] { didSet { cachedPhotoFrame = nil } }

    /// 地図に**置く**写真の印（`MapPinClusters.layout`）。多すぎるときだけ近いピンを束ねる。
    /// 札・枠・件数は今までどおり `pins` から（束はピンを選ばない）。
    ///
    /// **組み方が変わったときだけ入れ替える**（`officialPins` と同じ・run 37 の固まり方）
    @Published private(set) var pinLayout = MapPinClusters.Layout()

    /// 撮影スポットの索引（`app/data/spots.json`）。**取れなければ空**
    /// ——本番は Web の変更が main に入るまで 404 で、そのあいだピンが
    /// 出ないだけ（写真の機能は止めない）。描画には `officialPins` を使うので
    /// ここは知らせない
    private(set) var officialSpots: [OfficialSpot] = []
    /// `officialSpots` がいまの索引か（端末に残っていた前回の分なら false。載っていないことを「無い」と言わない）
    private(set) var officialSpotsAreCurrent = false
    /// 撮影スポットの台帳を読み終えたか（「リストで見る」の「観光スポット」の「読み込み中」と「無い」を分ける）。
    /// **これは知らせる**——台帳は1回しか届かないので回り続けない。知らせないと、
    /// 台帳が届く前に「リストで見る」を押した回に空の一覧のまま止まる
    /// （ピンの集合は寄せていないと空のままで、`officialPins` の知らせが来ない）
    @Published private(set) var officialIndexState: IndexState = .loading
    /// 撮影スポットの別名（slug → 別名・`OfficialSpotService.fetchAliases`）。取れなければ空で、
    /// 名前・読み・地域だけで当てる。**「さがす」と同じ当て方にする**——別名で当たったスポットを
    /// 地図へ持ってきた回に「見つかりませんでした」にしない。届くのは1回なので知らせる
    @Published private(set) var spotAliases: [String: [String]] = [:]
    /// 別名を取り終えたか（取れなかった回も立つ）。語への寄せの当たり外れはこれを待って決める
    @Published private(set) var aliasesSettled = false
    /// 写真を撮影スポットに自動で結んだ表（`OfficialSpotService.fetchPhotoLinks`・2026-10-31 #425）。
    /// 「観光スポット」の行の枚数と「県ごと」の県の段が、`spotId` と同じに数える。取れなければ空（`spotId` だけ）。
    /// 索引と一緒に届ける（索引の「読み終えた」より前に入れ、数が後から変わらないようにする）
    @Published private(set) var photoLinks = SpotPhotoLinks.empty {
        // 結びの表が後から届いたら、「写真がまだ無い所」を数え直す（表の前の数で写真のある所を出し続けない）
        didSet { if withoutPhotos { refresh() } }
    }
    /// 表に映した `SpotLinkRevision` の値（同じ値では読み直さない）
    private var appliedLinkRevision = 0

    /// 写真の詳細で外した・戻したあと（`SpotLinkRevision` が上がった）に表を読み直す。行の枚数と県の段が
    /// サイトの作り直しを待たずにそろう。表は控えから返る（通信しない）。
    ///
    /// 🔴 **「反映済み」は表を読み終えて入れてから記録する**（2026-10-31 見直しの指摘）。読む前に記録すると、
    /// 読んでいる途中で取り消された回（画面を離れた）に古い表のまま「反映済み」になり、次に外す・戻すまで
    /// 数がそろわなかった。待つ間に新しい回が入れていたら、古い回の答えで上書きしない
    func refreshPhotoLinks(revision: Int, spots: OfficialSpotService) async {
        guard revision != appliedLinkRevision else { return }
        let links = await spots.fetchPhotoLinks()
        guard !Task.isCancelled, revision > appliedLinkRevision else { return }
        photoLinks = links
        appliedLinkRevision = revision
    }
    enum IndexState { case loading, ready, failed }

    /// 地図に置く撮影スポットのピン。**寄せたときと、名前で絞ったときだけ**
    /// （`OfficialPins.visible`）。
    ///
    /// **id の集まりが変わったときだけ入れ替える。** `update(visible:)` は
    /// 地図が落ち着くたびに届くので、届くたびに入れ替えると
    /// 描き直し → カメラの知らせ → … と回る（run 37 の固まり方）
    @Published private(set) var officialPins: [OfficialPins.Pin] = [] { didSet { cachedSpotFrame = nil } }

    /// `officialPins` を何回入れ替えたか。**回り続けていないことを試験で
    /// 数えるためだけ**にある（模型の Combine には `objectWillChange` が無い）
    private(set) var officialPinsUpdates = 0

    /// 索引の取得。**写真を待たせない**ために別の Task で走らせ、届いたら
    /// ピンだけ入れ替える（`load` は写真が届いた時点で戻る）
    private var indexTask: Task<Void, Never>?
    /// 読み込みの回の番号。**新しい回が始まったら、古い回の答えは書かない**——
    /// 「もう一度」を続けて押すと、遅れて返った古い回（失敗）が新しい回（成功）を
    /// 上書きしていた（2026-10-02 のレビュー）
    ///
    /// 画面からは読むだけ（一覧の詳細の `.task(id:)` に混ぜる——`SpotDetailNeeds.listTaskId`）
    private(set) var loadGeneration = 0
    /// 写真を読んでいる最中（「もう一度」を止める）
    @Published private(set) var isLoading = false

    /// 索引が届くまで待つ。**試験のためだけ**（画面は待たない——届いたら
    /// `officialPins` が入れ替わって描き直される）
    func awaitIndex() async {
        await indexTask?.value
    }

    /// 「見つかりませんでした」を出してよいか。**写真もスポットも無いときだけ**
    /// ——名前で絞ってスポットだけ当たった回に、ピンの上に帯を出さない
    var hasNothingToShow: Bool {
        loaded && shown.isEmpty && officialPins.isEmpty
            // 場所で絞っている間は、台帳が届くまで「見つかりませんでした」と言わない
            && !(place != nil && officialIndexState == .loading)
            // 語で当てる索引をそろえている間も言わない（すぐ当たるかもしれない）
            && !spotMatchPending
    }

    /// 絞り直す。条件が変わったときにだけ呼ぶ
    private func refresh() {
        refreshCount += 1
        suggestedFrame = nil
        let typed = CategoryChoices.named(query)
        if typed != typedCategory { typedCategory = typed }
        if place != nil {
            shown = []
        } else if withoutPhotos {
            // 写真のピンは出さない。結びのある観光スポットを数える（自動の結びも数える・`FirstPhoto.count` と同じ）
            shown = []
            spotsWithPhotos = Set(photos.compactMap { photoLinks.spotId(for: $0) })
        } else {
            shown = MapSearch.photos(photos, filter: MapSearch.Filter(query: textQuery, category: activeCategory, frame: areaFrame))
        }
        pins = MapPin.group(shown)
        pinLayout = MapPinClusters.layout(pins, frame: visibleFrame)
        refreshOfficialPins()
        refreshCategoryEmpty()
    }

    /// **種類で絞っていて、見えている範囲（範囲で絞っていればその枠）にその種類の写真が1枚も無いか**（2026-12-11）。
    /// 地図の上の帯「この辺りに「人物」の写真はありません」に使う。観光スポットのピンは残るので、黙ると
    /// 「写真が読めていない」のか「この辺りに無い」のか分からない。読めなかった回は言わない（失敗の帯が言う）。
    /// 変わったときだけ知らせる（地図が動くたびに描き直させない）
    @Published private(set) var categoryEmptyHere = false

    private func refreshCategoryEmpty() {
        let next: Bool
        if withoutPhotos {
            // 「写真がまだ無い所」: 見えている所に当たる観光スポットが1つも無い（引いていて置かない回も含む）
            next = loaded && photosKnown && officialPins.isEmpty
        } else if activeCategory == nil || !loaded || (loadFailed && photos.isEmpty) {
            next = false
        } else if let frame = areaFrame ?? visibleFrame {
            next = !shown.contains { photo in
                photo.coords.map { MapSearch.contains(frame, latitude: $0.lat, longitude: $0.lng) } ?? false
            }
        } else {
            next = shown.isEmpty
        }
        if next != categoryEmptyHere { categoryEmptyHere = next }
    }

    /// 撮影地と観光スポットの名前に当てる語。欄の語が種類の名前なら空（種類として効かせる・`typedCategory`）
    var textQuery: String { typedCategory == nil ? query : "" }

    /// 地図が動いたときの束ね直し。**組み方が変わらなければ知らせない**
    private func refreshPinLayout() {
        let next = MapPinClusters.layout(pins, frame: visibleFrame)
        guard next != pinLayout else { return }
        pinLayout = next
        pinLayoutUpdates += 1
    }

    /// `pinLayout` を地図の動きで何回入れ替えたか。**回り続けていないことを試験で数えるためだけ**
    private(set) var pinLayoutUpdates = 0

    /// 「このエリアを検索」中はその範囲の中だけ、そうでなければ見えている枠で数える（寄せたかの決め方は `OfficialPins.zoomedFrame`）。
    ///
    /// 🔴 **2026-12-11 判断（札 #875 の案4・owner 決定）: 種類で絞っても観光スポットのピンは残す。**
    /// 種類は写真の分類（風景・建築…）なので、絞るのは写真のピンだけ。前（2026-10-08〜）はピンごと隠し、
    /// 「「風景」で絞っている間は、観光スポットを出しません」の帯をもう1段積んでいた。
    /// 欄に種類の名前を打った回（`typedCategory`）も、語を名前に当てずにピンを残す（`textQuery`）
    private func refreshOfficialPins() {
        // 索引をそろえている間は置かない（主スレッドで全件をそろえ直さない）。そろったらここを通り直す
        let next = spotMatchPending ? [] : OfficialPins.visible(
            officialSpots, frame: visibleFrame, area: areaFrame, query: textQuery, aliases: spotAliases, place: place,
            excluding: withoutPhotos ? spotsWithPhotos : [], index: spotIndex)
        requestPinDetails(next)
        guard OfficialPins.changed(officialPins, next) else { return }
        officialPins = next
        officialPinsUpdates += 1
    }

    // MARK: - 語で当てる索引（2026-12-25）

    /// 字をそろえ終えた索引（探すと同じ `OfficialSpotIndex.Prepared`）。**台帳か別名が替わったときだけ、主スレッドの外で作る**
    /// ——前は語を入れたまま地図を動かすたびに、7,000件を超える行の字を主スレッドでそろえ直していた。
    /// 届いたことを画面に知らせる（当たりが0件の回は `officialPins` の知らせが来ない）
    @Published private(set) var spotIndex: OfficialSpotIndex.Prepared?
    /// `spotIndex` を作った別名
    private var spotIndexAliases: [String: [String]] = [:]

    /// 語があり、台帳は届いたが、索引をまだそろえている
    private var spotMatchPending: Bool {
        spotIndex == nil && !officialSpots.isEmpty && !MapSearch.fold(textQuery).isEmpty
    }

    /// 索引をそろえ直して、語で絞っていればピンを数え直す。当てる材料が同じなら今の索引をそのまま使う
    private func rebuildSpotIndex(generation: Int) async {
        let spots = officialSpots, aliases = spotAliases
        guard !spots.isEmpty else {
            spotIndex = nil
            return
        }
        let current = spotIndexAliases == aliases ? spotIndex : nil
        let built = await OffMain.run { () -> OfficialSpotIndex.Prepared in
            if let current, SearchSpotHits.sameMaterial(current.spots, spots) { return current }
            return OfficialSpotIndex.Prepared(spots, aliases: aliases)
        }
        guard loadGeneration == generation else { return }
        spotIndexAliases = aliases
        if built !== spotIndex { spotIndex = built }
        if !MapSearch.fold(textQuery).isEmpty { refreshOfficialPins() }
    }

    /// 「リストで見る」で語に当たる観光スポット（語が無ければ全部）。地図のピンと同じ当て方と索引
    func matchedListSpots() -> [OfficialSpot] {
        guard !MapSearch.fold(textQuery).isEmpty else { return listSpots }
        guard let spotIndex else {
            return OfficialSpotIndex.matches(listSpots, query: textQuery, aliases: spotAliases)
        }
        let listed = Set(listSpots.map(\.spotId))
        return spotIndex.matches(query: textQuery, in: officialSpots).filter { listed.contains($0.spotId) }
    }

    // MARK: - ピンの詳細（分けた置き場・2026-10-07）

    /// 索引を読んだサービス（ピンの詳細を読むのに使う）
    private var spotService: OfficialSpotService?
    /// ピンの詳細を読んでいる回
    private var pinDetailTask: Task<Void, Never>?
    /// 最後に読みに行った行の鍵。**同じ集まりで叩き直さない**（取れなかった区分で回り続けない）
    private var pinDetailKey = ""

    /// 置いたピンのうち、まだ索引だけの行（写真が無い）の詳細を読み、届いたらピンを入れ替える。
    /// 詳細の和が小さいうちはサービスが全区分を読んでいるので、何もしない（`SpotDetailNeeds`）
    private func requestPinDetails(_ pins: [OfficialPins.Pin]) {
        guard let service = spotService, !pins.isEmpty else { return }
        let ids = Set(pins.map(\.spotId))
        let needs = SpotDetailNeeds.indexOnly(officialSpots.filter { ids.contains($0.spotId) })
        let key = SpotDetailNeeds.key(needs)
        guard !needs.isEmpty, key != pinDetailKey else { return }
        pinDetailKey = key
        let generation = loadGeneration
        pinDetailTask = Task { [weak self] in
            guard let self else { return }
            let merged = await service.withDetails(self.officialSpots, for: needs)
            // 待っている間に読み直しが始まっていたら書かない（新しい回の索引を古い行で上書きしない）
            guard self.loadGeneration == generation else { return }
            let next = SpotDetailNeeds.overlay(self.officialSpots, with: merged)
            guard next != self.officialSpots else { return }
            self.officialSpots = next
            // 一覧（「リストで見る」のシート）も同じ行を出す。ピンの側が先に重ねた回も描き直させる
            // ——一覧の鍵はこの行を「重ね済み」と見て読まないので、知らせないと古い行のまま残る
            self.listDetailsRevision += 1
            self.refreshOfficialPins()
        }
    }

    /// `officialSpots` に詳細を重ねた回数（ピン・一覧のどちらの道でも）。**一覧に描き直させるためだけ**に知らせる
    /// （`officialSpots` は知らせない値・地図の描き直しで回らないように、行が変わった回だけ上がる）
    @Published private(set) var listDetailsRevision = 0

    /// 「リストで見る」の「観光スポット」「県ごと」に出す行（`needs`・`SpotDetailNeeds.mapSpotList` / `mapRegionList`）の詳細を読み、
    /// 届いたら行を入れ替えて一覧を描き直させる（分けた置き場・2026-10-08）。
    ///
    /// 詳細の和が予算（`OfficialSpotService.detailPrefetchBudget`）を超えると、索引のあとは全区分を読まない。
    /// ピンだけ読んでいた回は、一覧の行が索引だけのまま（丸写真が無くカメラの印）になっていた。
    /// 画面は `.task(id: SpotDetailNeeds.listTaskId(needs, generation: loadGeneration))` で呼ぶ——重ねたら鍵が空になって止まる。
    ///
    /// **読み込みの回（`loadGeneration`）も鍵に入れる**（2026-10-08 のレビュー）。読んでいる途中に読み直し（`load`）が
    /// 始まると、下の見張りでこの回の答えは捨てる。索引は60秒の控えから同じ索引だけの行で返るので、`needs` だけの鍵は
    /// 変わらず、`.task` が走り直さない——行がカメラの印のまま残っていた。回が変われば鍵も変わり、読み直す。
    ///
    /// **取れなかった区分は時間で叩き直さない。** 行は索引のまま残り、鍵も変わらないので回り続けない。
    /// 直るのは、一覧が次の頁に進んで深さが上がったとき（鍵が変わる）・札を開き直したとき（`.task` が走り直す）・
    /// 読み直し（`load`・回が変わる）のとき。区分の側も取れなかった区分を60秒は叩かない（`OfficialSpotService.shardRetryAt`）
    func loadListDetails(_ needs: [OfficialSpot]) async {
        guard let service = spotService, !needs.isEmpty else { return }
        let generation = loadGeneration
        let merged = await service.withDetails(officialSpots, for: needs)
        // 待っている間に読み直しが始まっていたら書かない（新しい回の索引を古い行で上書きしない）
        guard loadGeneration == generation else { return }
        // 待っている間に変わった行（ピンの側が先に重ねた行など）は戻さない
        let next = SpotDetailNeeds.overlay(officialSpots, with: merged)
        guard next != officialSpots else { return }
        officialSpots = next
        // `officialSpots` は知らせない値なので、ここで一覧に描き直させる（届いた回だけ・回り続けない）
        listDetailsRevision += 1
        refreshOfficialPins()
    }

    /// ピンの詳細が届くまで待つ。**試験のためだけ**
    func awaitPinDetails() async {
        await pinDetailTask?.value
    }

    /// チップに出すカテゴリ。**座標のある写真だけ**から数える——座標の無い
    /// 写真しか持たないカテゴリのチップは、押しても地図が空になる。
    /// 写真が入れ替わったとき（読み込み・ブロック）だけ数え直す（描くたびに全件を見ない）
    @Published private(set) var categories: [String] = []

    private func recountCategories() {
        let next = CategoryChoices.present(in: photos.filter { $0.coords != nil })
        if next != categories { categories = next }
        let front = SeasonFront.snapshot(photos, now: now())
        if front != seasonFront { seasonFront = front }
    }

    /// 何かで絞っているか（空のときの言葉を「無い」と「見つからない」で分ける）
    var isFiltering: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeCategory != nil || areaFrame != nil
            || hidesPhotos
    }

    /// ブロック／通報の直後に、読み込み済みのピンから落とす（通信しない）
    func drop(hiddenBy hidden: ModerationStore) {
        photos = hidden.visible(photos)
        recountCategories()
        refresh()
    }

    func load(environment: AppEnvironment) async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        // 前の回の索引は取り消す（答えが来ても下の世代の見張りで書かない）
        indexTask?.cancel()
        spotService = environment.spots
        pinDetailKey = ""
        // **索引は写真と並行に取る。** 直列に待つと、索引が遅い回に写真の
        // ピンと最初の寄せまで遅れる（通信の上限は20秒）。届いたらピンだけ
        // 入れ替える。取れなくても写真は出す——索引は無くても地図は成り立つ
        indexTask = Task { [weak self] in
            // 自動の結びの表は索引と並行に読む（どちらも小さな静的 JSON・控えがあれば通信しない）
            async let links = environment.spots.fetchPhotoLinks()
            let read = try? await environment.spots.readIndex()
            let fetched = read?.rows
            let linkTable = await links
            guard let self, self.loadGeneration == generation else { return }
            self.photoLinks = linkTable
            self.officialSpots = fetched ?? []
            self.officialSpotsAreCurrent = read?.isPrevious == false
            self.refreshOfficialPins()
            self.officialIndexState = fetched == nil ? .failed : .ready
            await self.rebuildSpotIndex(generation: generation)
            guard self.loadGeneration == generation else { return }
            // 別名は索引のあと（索引のピンを待たせない）。届いたらピンを数え直し、
            // **取り終えた印を立てる**——語への寄せが「当たらなかった」と決めてよいのは
            // 別名まで見てから（探すから別名だけで当たる語が来た回に、寄せが下りていた）
            let aliases = fetched == nil ? [:] : await environment.spots.fetchAliases()
            guard self.loadGeneration == generation else { return }
            if !aliases.isEmpty {
                self.spotAliases = aliases
                await self.rebuildSpotIndex(generation: generation)
                guard self.loadGeneration == generation else { return }
            }
            self.aliasesSettled = true
        }
        let result: Result<[Photo], Error>
        do {
            result = .success(try await environment.gallery.fetchPhotos())
        } catch {
            result = .failure(error)
        }
        // 待っている間に新しい回が始まっていたら書かない（新しい回が書く）
        guard loadGeneration == generation else { return }
        switch result {
        case .success(let fetched):
            photos = fetched
            loadFailed = false
            recountCategories()
        case .failure:
            // **取れなかったのを「写真が無い」と言わない**。手元のぶんは残す
            loadFailed = true
        }
        isLoading = false
        loaded = true
        refresh()
    }

    /// チップ。**押し直すと外れる**（`CategoryChoices.toggle` と同じ約束）
    ///
    /// 🔴 **押し直しは、いま効いている種類（`activeCategory`）と比べる**（2026-12-11 確かめ役の指摘）。欄に「人物」と
    /// 打っている間は「人物」のチップが選んだ形で見えるので、押したら外す（欄の語も下ろす）。前はチップの選択だけと
    /// 比べていて、押しても外れなかった。別の種類を押したら、欄の語は下ろしてそちらにする
    func select(category choice: String?) {
        let current = activeCategory
        // 種類を選んだら（「すべて」も）「写真がまだ無い所」は外す（同時には効かせない）
        withoutPhotos = false
        place = nil
        if typedCategory != nil { query = "" }
        guard let choice, !(current.map { CategoryChoices.isChosen(current: $0, choice: choice) } ?? false) else {
            category = nil
            refresh()
            return
        }
        category = choice
        refresh()
    }

    /// 「写真がまだ無い所」のチップを出せるか。**写真の数を読めていて、観光スポットの台帳がある回だけ**
    /// （読めなかった回に写真のある所を「まだ無い」と出さない・`FirstPhoto.announces` と同じ守り）
    var canFilterWithoutPhotos: Bool { photosKnown && !officialSpots.isEmpty }

    /// 「リストで見る」に並べる観光スポット。「写真がまだ無い所」の間は写真の結びが無いものだけ
    var listSpots: [OfficialSpot] {
        if let place { return officialSpots.filter(place.includes) }
        return withoutPhotos ? officialSpots.filter { !spotsWithPhotos.contains($0.spotId) } : officialSpots
    }

    /// 場所のバッジで絞る・外す。前の語・種類・範囲は外す（残すと、近くにあるのに出ない）
    func show(place next: BadgePlace?) {
        if next != nil { clearAllFilters() }
        place = next
        refresh()
    }

    /// 語、種類、範囲、「写真がまだ無い所」、場所のバッジを全部外す
    private func clearAllFilters() {
        areaFrame = nil
        category = nil
        withoutPhotos = false
        place = nil
        query = ""  // 欄の打ちかけの字も空になり、ここで絞り直す
    }

    /// いま使っている人
    private var owner: String?

    /// 使う人を知らせる。替わったら、前の人の語と絞り込みを次の人に残さない
    /// （外すかの決まりは「さがす」と同じ。ログインしただけの回は残す）
    func use(owner next: String?) {
        guard next != owner else { return }
        let leaving = owner
        owner = next
        if SearchSubmit.forgetsTyping(leaving: leaving) { clearAllFilters() }
    }

    /// 観光スポットのピンを置かないほど引いているか（語で探していない回だけ・`OfficialPins.maxLatitudeSpan`）。
    /// 「写真がまだ無い所」で何も出ないときに、「寄せると出る」のか「この辺りに無い」のかを言い分ける
    var officialPinsNeedZoom: Bool {
        guard MapSearch.fold(textQuery).isEmpty else { return false }
        return OfficialPins.zoomedFrame(visible: visibleFrame, area: areaFrame) == nil
    }

    /// 「写真がまだ無い所」を入れる、外す。入れたら種類のチップと欄に打った種類は下ろす
    func toggleWithoutPhotos() {
        if withoutPhotos {
            withoutPhotos = false
        } else {
            guard canFilterWithoutPhotos else { return }
            category = nil
            place = nil
            if typedCategory != nil { query = "" }
            withoutPhotos = true
        }
        refresh()
    }

    /// 欄の中に「建築 ×」（チップの選択）を出すか。欄に種類の名前を打っている間は出さない
    /// ——同じ種類が欄の字と「×」で二重に見え、どちらを外せばよいか割れる（効いている値は `activeCategory` の1つ）
    var showsChosenCategoryChip: Bool { typedCategory == nil && category != nil }

    // MARK: - いま効いている絞り込み（「リストで見る」のシートの1行・2026-12-11）

    /// いま効いている絞り込み（種類・語）。シートの頭に「「人物」で絞り込み中 ×」で出し、その場で外せる
    struct ActiveFilter: Equatable, Identifiable {
        enum Kind: Equatable { case category, query, withoutPhotos, place }
        let kind: Kind
        /// 画面に出す名前（種類は画面の言葉・語は打ったまま）
        let name: String
        var id: String { "\(kind):\(name)" }
    }

    var activeFilters: [ActiveFilter] {
        var out: [ActiveFilter] = []
        if let category = activeCategory {
            out.append(ActiveFilter(kind: .category, name: Labels.Category.name(category)))
        }
        if withoutPhotos { out.append(ActiveFilter(kind: .withoutPhotos, name: Self.withoutPhotosLabel)) }
        if let place { out.append(ActiveFilter(kind: .place, name: place.name)) }
        let text = textQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { out.append(ActiveFilter(kind: .query, name: text)) }
        return out
    }

    /// 「リストで見る」のシートに出す絞り込みの行。**「観光スポット」の一覧では種類の行を出さない**——種類で絞れるのは写真だけで、
    /// 観光スポットの行は種類で減らない（出すと絞れていると読める・2026-12-11 見直しの指摘）。語の行はどちらにも出す
    var listFilters: [ActiveFilter] {
        listMode == .spots ? activeFilters.filter { $0.kind != .category } : activeFilters
    }

    /// その絞り込みを外す（種類は欄に打った種類も一緒に下ろす・`select(category: nil)`）
    func clear(_ filter: ActiveFilter) {
        switch filter.kind {
        case .category: select(category: nil)
        case .query: query = ""
        case .withoutPhotos: if withoutPhotos { toggleWithoutPhotos() }
        case .place: show(place: nil)
        }
    }

    /// 「写真がまだ無い所」のチップと欄の名前
    nonisolated static var withoutPhotosLabel: String { L("写真がまだ無い所", "No photos yet") }

    /// 「「人物」で絞り込み中」
    nonisolated static func filterLine(_ name: String) -> String {
        L("「\(name)」で絞り込み中", "Filtered by “\(name)”")
    }

    /// 地図を絞りの当たりへ寄せ直してよいか。**欄に種類の名前を打っただけでは寄せない**（2026-12-11 確かめ役の指摘:
    /// 「街」と打って止まっただけで地図が勝手に動いた）。寄せるのは確定（return）でチップへ移ったとき。
    /// 範囲で絞っている間は動かさない（押した範囲がそのまま答え）
    var reframesOnFilterChange: Bool { areaFrame == nil && typedCategory == nil }

    /// 地図が落ち着いたときに呼ばれる。**知らせを出さない**
    /// （出すと描き直し → カメラの知らせ → … で回り続ける）。
    /// 押せるようになったことだけは、一度だけ知らせる
    ///
    /// 撮影スポットのピンだけは枠から数える——ただし**集まりが変わった
    /// ときだけ**入れ替える（`refreshOfficialPins`）
    func update(visible frame: MapFraming.Frame) {
        visibleFrame = frame
        if !canSearchArea { canSearchArea = true }
        refreshPinLayout()
        refreshOfficialPins()
        // 種類か「写真がまだ無い所」で絞っている間だけ数える（絞っていなければ帯は出さないので、写真を見ない）
        if activeCategory != nil || withoutPhotos || categoryEmptyHere { refreshCategoryEmpty() }
    }

    /// 「このエリアを検索」。**押したときの範囲**で固定する
    func applyArea() {
        guard let visibleFrame else { return }
        areaFrame = visibleFrame
        refresh()
    }

    func clearArea() {
        areaFrame = nil
        refresh()
    }

    /// 札（押した時点のピンの写し）を、いまのピンに差し替えた値。消えていれば nil。
    ///
    /// 🔴 **`MapPin ==` は id（座標）しか比べない**ので、`==` で「変わったか」を
    /// 見ると、同じ座標に前の人あての写真が混ざっていても差し替わらない。
    /// 人が替わったあとに使うので、見つかれば必ずいまのピンを返す
    static func refreshed(_ pin: MapPin?, in pins: [MapPin]) -> MapPin? {
        // 札もこれで描く（押した時点の写しではなく、いまの絞り込みの中身）
        guard let pin else { return nil }
        return pins.first { $0.id == pin.id }
    }

    /// 撮影スポットの札も写真の札（`refreshed`）と同じ約束（いま出ているピンのぶんだけ）
    func stillShown(official pin: OfficialPins.Pin?) -> Bool {
        guard let pin else { return false }
        return officialPins.contains { $0.id == pin.id }
    }

    /// 撮影スポットの札を出すか。
    ///
    /// 🔴 **札から開いた画面を上に積んでいる間（`onScreen == false`）は下げない。**
    /// 裏で地図が動いて（遅れて届いた現在地など）ピンが外れても、戻る途中で札を見失わせない。
    /// 戻ってきたら、いま出ているピンのぶんだけに戻す
    func showsCard(official pin: OfficialPins.Pin?, onScreen: Bool) -> Bool {
        guard pin != nil else { return false }
        return !onScreen || stillShown(official: pin)
    }

    /// 地図の下に描く札（写真のピン → 観光スポット → 地図で押した地点の順）
    enum ShownCard: Equatable {
        case pin(MapPin)
        case official(OfficialPins.Pin)
        case place
    }

    /// 選びのうち、いま描く札。**選びが残っていても、ピンが消えていれば nil**（選びは絞りの間も持ち続けるため）
    func shownCard(pin: MapPin?, official: OfficialPins.Pin?, hasPlace: Bool, onScreen: Bool) -> ShownCard? {
        if let current = Self.refreshed(pin, in: pins) { return .pin(current) }
        if let official, showsCard(official: official, onScreen: onScreen) { return .official(official) }
        return hasPlace ? .place : nil
    }

    /// ピンの元の行（画面へ渡す。概要・近くのスポットはここから）
    func officialSpot(for pin: OfficialPins.Pin) -> OfficialSpot? {
        officialSpots.first { $0.spotId == pin.spotId }
    }

    /// いまのピンに合わせた枠（無ければ nil＝地図の既定に任せる）。
    ///
    /// **写真が当たらず、名前でスポットだけ当たった回はスポットの座標群で作る**
    /// ——「たかや」と打って高屋神社のピンが出たのに、地図がパリに居たままに
    /// しない。名前で絞っていないとき（寄せただけで出ているピン）には使わない
    ///
    /// **覚えておく。** 画面は描き直すたびにこれを読み（`PhotoMapView.statusLine`）、塊の計算は
    /// 写真の地点が世界に数百あると Debug で1回 60ms ほどかかる（run 206 で地図の画面が
    /// 落ち着かなくなった回の調べ）。写真の枠は `pins` が、スポットの枠は `officialPins` が
    /// 入れ替わったときだけ捨てる（`query` が変わると `refresh` が必ず `pins` を入れ直す）。
    /// 分けて覚えるのは、地図を動かすたびに入れ替わる `officialPins` で写真の枠まで捨てないため
    var frame: MapFraming.Frame? {
        if let suggestedFrame { return suggestedFrame }
        if let photos = photoFrame { return photos }
        guard !MapSearch.fold(textQuery).isEmpty else { return nil }
        return spotFrame
    }

    /// 写真の枠。塊の重さはピンの写真の枚数（ピンの数ではない）
    private var photoFrame: MapFraming.Frame? {
        if let cachedPhotoFrame { return cachedPhotoFrame }
        let value = MapFraming.frame(for: pins.map { (latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude) },
                                     weights: pins.map(\.photos.count))
        cachedPhotoFrame = .some(value)
        frameComputations += 1
        return value
    }

    /// 名前で当たったスポットの枠
    private var spotFrame: MapFraming.Frame? {
        if let cachedSpotFrame { return cachedSpotFrame }
        let value = MapFraming.frame(for: officialPins.map { (latitude: $0.coords.lat, longitude: $0.coords.lng) })
        cachedSpotFrame = .some(value)
        frameComputations += 1
        return value
    }

    /// 覚えている枠（外側の nil は「まだ計算していない」）
    private var cachedPhotoFrame: MapFraming.Frame??
    private var cachedSpotFrame: MapFraming.Frame??
    /// 枠を何回計算したか。**描き直しのたびに計算していないことを試験で数えるためだけ**にある
    private(set) var frameComputations = 0
}

// MARK: - 地図の文字（単数・複数と読み上げ）

extension PhotoMapViewModel {
    /// 「3枚」／「1 photo」「3 photos」。英語は1枚のとき単数形
    nonisolated static func photoCountLabel(_ count: Int) -> String {
        L("\(count)枚", count == 1 ? "1 photo" : "\(count) photos")
    }

    /// 「2地点」／「1 place」「2 places」。英語は1地点のとき単数形
    nonisolated static func placeCountLabel(_ count: Int) -> String {
        L("\(count)か所", count == 1 ? "1 place" : "\(count) places")
    }

    /// 範囲で絞っているときの帯「この範囲の写真3枚 2地点」／「3 photos · 1 place here」。
    /// 枚数と地点数は上の2つの関数で数える（単数形をここで書き直さない）
    nonisolated static func areaCountLabel(photos: Int, places: Int) -> String {
        L("この範囲の写真\(photoCountLabel(photos))\u{2002}\(placeCountLabel(places))",
          "\(photoCountLabel(photos))\u{2002}\(placeCountLabel(places)) here")
    }

    /// ピンの札の「この周辺の写真 3枚」
    nonisolated static func nearbyCountLabel(_ count: Int) -> String {
        L("この周辺の写真\(count)枚", count == 1 ? "1 photo nearby" : "\(count) photos nearby")
    }

    /// 写真のピンの札の、一覧を開くボタン（「12枚の写真を見る」）。**1枚だけのピンには置かない**（nil）
    /// ——札の写真と名前を押すと、その写真が開く
    nonisolated static func openAllLabel(_ count: Int) -> String? {
        count > 1 ? L("\(count)枚の写真を見る", "See \(photoCountLabel(count))") : nil
    }

    /// 束ねたピン（`MapPinClusters`）の読み上げ名（「3地点の写真 12枚。押すと寄ります」）
    nonisolated static func clusterSpokenLabel(photos: Int, places: Int) -> String {
        L("\(placeCountLabel(places))の写真\(photos)枚。押すと寄ります",
          "\(photoCountLabel(photos)) at \(placeCountLabel(places)). Tap to zoom in")
    }

    /// 写真のピンの読み上げ名（「パリ、写真 3枚」）。撮影地が無ければ
    /// 札と同じ「場所の名前なし」
    nonisolated static func pinSpokenLabel(place: String?, count: Int) -> String {
        let name = place?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = (name?.isEmpty == false) ? name! : L("場所の名前なし", "No place name")
        return L("\(shown)、写真\(count)枚", "\(shown), \(photoCountLabel(count))")
    }
}
