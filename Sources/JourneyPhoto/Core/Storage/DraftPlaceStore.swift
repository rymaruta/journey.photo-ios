import Foundation

/// 投稿の下書き1件に添える、撮影地の候補の控え（2026-12-26・owner「下書きになっている時に裏の処理でその案使えばいいんじゃない？」）。
///
/// 🔴 **下書きの記録（`UploadDraftStore.Draft`）には足さず、別の小さなファイルに置く。** 裏で探した答えを書いている途中で
/// 終了しても、ファイルが壊れても、下書きそのものは失わない。前の版の下書きも今までどおり読める（控えが無いだけ）。
///
/// - 端末の中だけ。残すのは、撮った時刻と、見つけた場所（公開の名前と、約1kmに丸めた座標）。**写真の丸める前の位置は残さない**
/// - 写真とは、下書きの1枚の印（`UploadDraftStore.Item.key`）で結ぶ。印は保存し直すと替わるので、古い控えが別の写真に付かない
/// - 下書きを消すと一緒に消える（`UploadDraftStore.clear`）。消し損ねは起動の掃除が拾う（`sweepOrphans`）
struct DraftPlaceStore {

    /// 見つけた場所
    struct Place: Codable, Equatable, Sendable {
        /// 観光スポットなら、その印。写真や名前は開いたときに索引から引き直す
        var spotId: String?
        var name: String
        var latitude: Double?
        var longitude: Double?
        var area: String?
        /// 市区町村（近くの場所だけ。撮影地の字に添える）。前の版の控えには無い
        var city: String?
        /// `PlaceCandidate.Source`
        var source: Int
        /// 札の絵にする本人の写真の印と、一緒に選んだ写真から見つけたか（`PlaceCandidate`）。前の版の控えには無い
        var photoId: String?
        var isTogether: Bool?
    }

    struct Record: Codable, Equatable, Sendable {
        /// 撮った時刻（同じ頃の写真の位置から探すため）
        var takenAt: Date?
        /// その時刻が確かか（`PhotoPlaceHint.takenAtIsExact`）。無ければ確かとしない
        var takenAtIsExact: Bool?
        /// 見つけた場所。nil はまだ探していない、空は探したが無かった
        var places: [Place]?
        /// AI にも見せたか。無ければ見せていない（あとで AI を許したら、そこだけ続きを探す）
        var askedAI: Bool?
        /// 探したときに読めた写真の広さ（`LibraryAccess.breadth`）。前の版の控えには無い（読めなかったと見る）。
        /// -1 は、その日の所を引き切れなかった回（`PlaceCandidates.Outcome.breadthToKeep`）
        var libraryBreadth: Int?

        /// 見つけた場所のうち、今も探し終えたと言える答え。許可が広がったら、無かった写真（その日の所しか無い写真も）は「まだ探していない」に戻す
        func settledPlaces(for access: StoryCameraRules.LibraryAccess) -> [Place]? {
            isUnanswered && access.breadth > libraryBreadth ?? 0 ? nil : places
        }

        /// 探したが、答えが無かったか（`PlaceCandidates.isUnanswered`）
        var isUnanswered: Bool { places?.allSatisfy { $0.source == PlaceCandidate.Source.sameDay.rawValue } == true }

        /// 撮った時刻の手がかり（位置は残していない）
        var hint: PhotoPlaceHint? {
            takenAt.map { PhotoPlaceHint(takenAt: $0, takenAtIsExact: takenAtIsExact == true) }
        }
    }

    static let filePrefix = "draft-places-"

    let url: URL

    /// 写真の印 → 控え。無い、壊れているときは空（もう一度探すだけ）
    func read() -> [String: Record] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Record].self, from: data)) ?? [:]
    }

    func write(_ records: [String: Record]) {
        guard !records.isEmpty, let data = try? JSONEncoder().encode(records) else { return remove() }
        try? data.write(to: url, options: .atomic)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    /// 撮影地の候補を探す写真（送り始めた写真は除く。1つの投稿で撮影地の欄が1組なら、欄の出る先頭だけ）。
    /// 位置情報のある写真と、本人が撮影地を入れた写真は探さない
    @MainActor
    static func searchItems(of draft: UploadDraftStore.Draft) -> [UploadDraftStore.Item] {
        // 日常の写真の撮影地は探さない
        guard draft.kind != Photo.dailyKind else { return [] }
        let items = UploadDraftStore.restorable(draft).items
        let oneSet = draft.groupsAsOnePost && draft.writesPerPhoto != true && draft.fromTrip != true
        return (oneSet ? Array(items.prefix(1)) : items).filter { item in
            item.coords == nil && item.pickedCoords == nil
                && item.location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// 一覧に出す、その下書きの候補の数
    @MainActor
    func count(for draft: UploadDraftStore.Draft) -> Int {
        let records = read()
        return Self.searchItems(of: draft).reduce(0) { sum, item in
            sum + (item.key.flatMap { records[$0]?.places?.count } ?? 0)
        }
    }
}

extension DraftPlaceStore.Place {
    init(_ candidate: PlaceCandidate) {
        self.init(name: candidate.name, latitude: candidate.coords?.lat, longitude: candidate.coords?.lng,
                  area: candidate.area, source: candidate.source.rawValue, photoId: candidate.photoId,
                  isTogether: candidate.isTogether ? true : nil)
        switch candidate.place {
        case .spot(let spot): spotId = spot.spotId
        case .nearby(let place): city = place.city
        }
    }

    /// 候補に戻す。観光スポットは今の索引に在るものだけ
    func candidate(spots: [String: OfficialSpot]) -> PlaceCandidate? {
        let source = PlaceCandidate.Source(rawValue: source) ?? .sameTime
        let place: PlaceCandidate.Place
        if let spotId {
            guard let spot = spots[spotId] else { return nil }
            place = .spot(spot)
        } else {
            guard let latitude, let longitude else { return nil }
            place = .nearby(NearbyPlace(name: name, coords: Photo.Coords(lat: latitude, lng: longitude), kind: .sight, city: city, area: area))
        }
        return PlaceCandidate(place: place, source: source, photoId: photoId, isTogether: isTogether == true)
    }
}
