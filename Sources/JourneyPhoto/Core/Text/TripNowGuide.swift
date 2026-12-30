import Foundation

/// 「旅のいま」の「いま」の札の中身（2026-12-22・最高の案「着いたら、いま居る所の案内になる」）の、画面を持たない決まり。
///
/// 「着いた」を押した所の写真、見どころ、ここで撮られた写真、「重ねて撮る」のカメラ。読んだもの（台帳の行、本文、写真、
/// 端末に保存した作例）を持ち、いま何を出すかを答える。読むのは `TripNowGuideModel`、画面は `TripNowHereCard`
struct TripNowGuide: Equatable {

    /// 見どころの数
    static let tipLimit = 3
    /// ここで撮られた写真の数
    static let stripLimit = 3

    /// 台帳の観光スポットの行（無い・まだ読んでいない・端末に保存した中身だけのときは nil）
    var spot: OfficialSpot?
    /// 札の写真を決める材料がそろったか（索引だけの行は、詳細を重ねるまで代表写真を持たない）
    var detailSettled = false
    /// 撮影地（写真から作った場所）
    var place: DerivedSpot.Place?
    /// 本文。nil は読んでいる最中
    var body: SpotBodyFetch?
    /// ここで撮られた写真（多く押された順）
    var photos: [Photo] = []
    /// 公開写真の全部（観光スポットのページへ渡す）。読めていなければ nil
    var everyPhoto: [Photo]?
    /// 端末に保存した旅の作例
    var saved: [SpotSample] = []

    // MARK: - どんな場所か

    enum Kind: Equatable {
        /// 観光スポット（写真、見どころ、カメラ）
        case spot
        /// 撮影地（写真だけ）
        case photos
        /// 撮影地で、写真をまだ読んでいる
        case loading
        /// 見せるものが無い。今までどおり次の場所の札にする
        case none
    }

    /// - `key`: `TripNow.Stop.key`（"spot:sp_…" / "location:slug"）
    /// - `savedSamples`: 端末に保存した作例の数
    /// - `placesSettled`: 撮影地の写真を聞き終えたか（読めなかった回も true）
    static func kind(key: String, hasSpot: Bool, hasPlace: Bool, savedSamples: Int, placesSettled: Bool) -> Kind {
        if key.hasPrefix(spotPrefix) { return hasSpot || savedSamples > 0 ? .spot : .none }
        if hasPlace || savedSamples > 0 { return .photos }
        return placesSettled ? .none : .loading
    }

    private static let spotPrefix = "spot:"

    /// 観光スポットの鍵（投稿の行き先に使う）。撮影地は nil
    static func spotId(key: String) -> String? {
        key.hasPrefix(spotPrefix) ? String(key.dropFirst(spotPrefix.count)) : nil
    }

    // MARK: - 上の写真

    enum Hero: Equatable {
        /// まだ分からない（同じ高さの地だけ）
        case pending
        /// 台帳の代表写真（出典つき）
        case ledger(SpotImage)
        /// 作例（本文か、端末に保存したもの）
        case sample(SpotSample)
        /// みんなの写真（撮影地）
        case photo(Photo)
        case none
    }

    /// 圏外では端末に保存した作例を先に出す（ほかの画像は読めない）
    func hero(_ kind: Kind, offline: Bool) -> Hero {
        if offline, let first = saved.first { return .sample(first) }
        switch kind {
        case .spot:
            if let photo = spot?.photo { return .ledger(photo) }
            if let first = body?.body?.samples.first ?? saved.first { return .sample(first) }
            return spot != nil && !(detailSettled && body != nil) ? .pending : .none
        case .photos:
            if let first = photos.first { return .photo(first) }
            if let first = saved.first { return .sample(first) }
            return place == nil || detailSettled ? .none : .pending
        case .loading: return .pending
        case .none: return .none
        }
    }

    // MARK: - 見どころ

    enum Tips: Equatable {
        case loading
        case lines([String])
        /// 読めなかった（「もう一度」を出す）
        case failed
        case none
    }

    func tips(_ kind: Kind, offline: Bool) -> Tips {
        guard kind == .spot, spot != nil else { return .none }
        switch body {
        case .loaded(let body), .previous(let body):
            return body.highlights.isEmpty ? .none : .lines(Array(body.highlights.prefix(Self.tipLimit)))
        case .missing: return .none
        // 圏外で保存した作例があるときは、写真とカメラだけにする（押しても読めない「もう一度」を出さない）
        case .failed: return offline && !saved.isEmpty ? .none : .failed
        case nil: return offline && !saved.isEmpty ? .none : .loading
        }
    }

    /// 公式サイトで読んだ、開いている時間（いくつかに分かれている所は、つなげて全部）。無い所と、まだ読めていない間は nil
    var hours: String? {
        body?.body?.visit?.groups.first { $0.kind == .hours }
            .map { $0.facts.map(\.text).joined(separator: L("。", ". ")) }
    }

    /// 「見どころを聞く」で読む本文（撮影地は本文を持たない）
    func talk(_ kind: Kind) -> SpotBody? {
        kind == .spot ? body?.body : nil
    }

    // MARK: - ここで撮られた写真

    /// 札に並べる写真。上に大きく出した1枚は繰り返さない。無ければ段ごと出さない
    func strip(_ kind: Kind, offline: Bool) -> [Photo] {
        guard !(offline && !saved.isEmpty) else { return [] }
        switch kind {
        case .spot: return Array(photos.prefix(Self.stripLimit))
        case .photos: return Array(photos.dropFirst().prefix(Self.stripLimit))
        case .loading, .none: return []
        }
    }

    /// その観光スポットの写真を、多く押された順に（重いので主スレッドの外で呼ぶ）
    static func linked(_ visible: [Photo], spotId: String, links: SpotPhotoLinks) -> [Photo] {
        GallerySort.popular.apply(SpotPhotoLinks.photos(visible, linkedTo: spotId, links: links))
    }

    // MARK: - カメラ

    enum Camera: Equatable {
        /// 重ねる写真をまだ読んでいる
        case loading
        /// 写真を重ねて撮る
        case overlay([SpotSample])
        /// 重ねる写真が無い・読めない（構図の線だけで撮る）
        case composition
        /// 出さない（撮影地。ほかの人の写真は重ねない）
        case none

        var title: String {
            switch self {
            case .overlay: return L("ここの写真を重ねて撮る", "Shoot with a photo from here")
            case .loading, .composition, .none: return StoryLibraryRules.compositionTitle
            }
        }

        var samples: [SpotSample] {
            if case .overlay(let samples) = self { return samples }
            return []
        }
    }

    func camera(_ kind: Kind, offline: Bool) -> Camera {
        guard kind == .spot else { return .none }
        if offline, !saved.isEmpty { return .overlay(saved) }
        // 圏外で出した前の本文は、作例の画像までは持っていない（重ねる入口を出すと何も重ならない）
        if offline, case .previous = body { return .composition }
        if let samples = body?.body?.samples, !samples.isEmpty { return .overlay(samples) }
        if spot != nil, body == nil { return .loading }
        return saved.isEmpty ? .composition : .overlay(saved)
    }
}
