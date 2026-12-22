import Foundation

/// 旅行プランを作る途中の書きかけ（選んだ場所・日付・題）。**保存せずに閉じても、次に続きから始められる**（2026-12-22）。
///
/// 場所は名前や座標ごと残す——台帳や写真を読む前（圏外でも）に、選んだ場所をそのまま見せて外せるように
struct TripCreateDraft: Codable, Equatable {

    /// 1か所（`TripDraft.Place` の写し）
    struct Spot: Codable, Equatable {
        var item: TripItem
        var name: String
        var regionLabel: String?
        var latitude: Double?
        var longitude: Double?
        var regionKey: String
        var regionName: String?
        var times: [String]
        var tie: String

        init(_ place: TripDraft.Place) {
            item = place.item
            name = place.name
            regionLabel = place.regionLabel
            latitude = place.coords?.lat
            longitude = place.coords?.lng
            regionKey = place.region.key
            regionName = place.region.label
            times = place.times
            tie = place.tie
        }

        var place: TripDraft.Place {
            var coords: Photo.Coords?
            if let latitude, let longitude { coords = Photo.Coords(lat: latitude, lng: longitude) }
            return TripDraft.Place(item: item, name: name, regionLabel: regionLabel, coords: coords,
                                   region: TripPicker.Region(key: regionKey, label: regionName), times: times, tie: tie)
        }
    }

    /// 選んだ順
    var spots: [Spot]
    var start: String?
    var end: String?
    var undated: Bool
    var dayCount: Int
    var title: String

    /// 続きから出す形。場所が無ければ nil。**出発の日が過ぎていたら日付は外す**（暦で押せない日を選んだままにしない）
    func resumable(today: String) -> TripCreateDraft? {
        guard !spots.isEmpty else { return nil }
        var out = self
        if let start, start < today {
            out.start = nil
            out.end = nil
        }
        out.dayCount = min(max(dayCount, 1), TripPlanService.daysMax)
        return out
    }
}

/// `TripCreateDraft` の端末の置き場。人ごとに1件（同じ端末で人が替わっても、前の人の分は見えない）
struct TripCreateDraftStore {

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    static func key(_ userId: String) -> String { "journey-photo-trip-create-draft.\(userId)" }

    func load(for userId: String) -> TripCreateDraft? {
        guard !userId.isEmpty, let data = defaults.data(forKey: Self.key(userId)) else { return nil }
        return try? JSONDecoder().decode(TripCreateDraft.self, from: data)
    }

    /// 書く。場所を全部外したら消す（空の続きを出さない）
    func save(_ draft: TripCreateDraft, for userId: String) {
        guard !userId.isEmpty else { return }
        guard !draft.spots.isEmpty, let data = try? JSONEncoder().encode(draft) else { return removeData(for: userId) }
        defaults.set(data, forKey: Self.key(userId))
    }

    /// 旅行プランを保存できたとき・退会のとき（`AccountLocalData.remove`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: Self.key(userId))
    }
}
