import Foundation

/// ホームの「いま近くにいます」の札（案7・2026-12-11・板 15h）。
///
/// 行きたい場所に入れた観光スポットの近く（`radiusMeters` 以内）でアプリを開いたときだけ、ホームの一番上に出す。
///
/// - **位置は尋ねない。** 許可済みの人だけ（`CurrentLocation.locateIfAllowed`・「使用中のみ」で足りる）。
///   距離はこの端末の中で計算し、サーバーへ送らない
/// - 位置は km 級（`kCLLocationAccuracyKilometer`・精細な位置は求めない決まり）なので、距離は「約」で
///   100 m 単位に丸めて言う
/// - **同じ場所は1日1回。** その日に一度出した場所は、次に開いたときには出さない（同じ起動の間は出したまま）。
///   × で閉じた場所も、その日は出さない
/// - 投稿の数・撮影時刻は、ホームが読んだ公開の写真から数える（足りなければ言わない）
enum NearbyWish {

    /// 近くと言う幅（m）
    static let radiusMeters = 500.0

    struct Hit: Equatable {
        let spot: OfficialSpot
        let meters: Double
    }

    /// いちばん近い行きたい場所（幅の中だけ）。`skip` はその日に出した・閉じた場所の slug
    static func pick(lat: Double, lng: Double, wishedKeys: Set<String>, spots: [OfficialSpot],
                     skip: Set<String>) -> Hit? {
        guard lat.isFinite, lng.isFinite, !wishedKeys.isEmpty else { return nil }
        let here = Photo.Coords(lat: lat, lng: lng)
        return OfficialWishlist.rows(keys: wishedKeys, index: spots)
            .compactMap { row -> Hit? in
                guard let spot = row.spot, !spot.isDraft, !skip.contains(spot.slug), let coords = spot.coords
                else { return nil }
                let meters = TravelDistance.kilometers(from: here, to: coords) * 1000
                return meters <= radiusMeters ? Hit(spot: spot, meters: meters) : nil
            }
            .min { $0.meters != $1.meters ? $0.meters < $1.meters : $0.spot.slug < $1.spot.slug }
    }

    /// 「ここから約 200 m」。100 m 単位に丸め、100 m に満たなければ「すぐ近く」
    static func distanceText(_ meters: Double) -> String {
        let rounded = Int((meters / 100).rounded()) * 100
        guard rounded >= 100 else { return L("すぐ近く", "Right nearby") }
        return L("ここから約 \(rounded) m", "About \(rounded) m away")
    }

    /// 「みんなの写真 128枚」と、多く撮られた時。写真が無ければ nil（行ごと出さない）
    static func photoLine(count: Int, peakHour: Int?) -> String? {
        guard count > 0 else { return nil }
        var line = L("みんなの写真 \(count)枚", count == 1 ? "1 photo by everyone" : "\(count) photos by everyone")
        if let peakHour {
            line += L("　多く撮られたのは \(SpotShotHours.hourLabel(peakHour))", ", mostly around \(SpotShotHours.hourLabel(peakHour))")
        }
        return line
    }

    // MARK: - その日に出した場所

    /// その日に出した・閉じた場所の控え（人ごと・端末の中だけ）
    struct DayMemo: Codable, Equatable {
        var day: String
        var shown: Set<String> = []
        var closed: Set<String> = []

        /// 今日の控え。日が替わっていれば空から
        func on(_ today: String) -> DayMemo { day == today ? self : DayMemo(day: today) }

        /// 次に開いたときに出さない場所（出した・閉じた）
        var skip: Set<String> { shown.union(closed) }
    }

    static func memoKey(userId: String?) -> String { "home.nearbyWish.\(userId ?? "guest")" }

    static func loadMemo(userId: String?, today: String, defaults: UserDefaults = .standard) -> DayMemo {
        guard let data = defaults.data(forKey: memoKey(userId: userId)),
              let memo = try? JSONDecoder().decode(DayMemo.self, from: data) else { return DayMemo(day: today) }
        return memo.on(today)
    }

    static func saveMemo(_ memo: DayMemo, userId: String?, defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(memo) else { return }
        defaults.set(data, forKey: memoKey(userId: userId))
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    static func removeData(for userId: String, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: memoKey(userId: userId))
    }
}
