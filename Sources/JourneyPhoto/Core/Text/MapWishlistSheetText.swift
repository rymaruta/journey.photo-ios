import Foundation

/// マップの札を押すと地図の上に半分の高さで開くシートの言葉と決まり（板「journey.photo 最高の案」18c）。
///
/// 2026-12-21 判断（ひゃんさんの許可「最高の案作業していいよ！」）: 札の2つの口（行きたい場所・旅行プラン）を
/// 押すと、地図の上に半分の高さのシートが開く。地図は上に見えたまま。行きたい場所の側は、場所ごとに**今日の日の入り**を
/// 並べ、Pro の人には**夕方の天気**も添える（光と天気の知らせと同じ `GET /user/light-forecast`・サーバーの回数は増やさない）。
/// 押す回数: 行きたい場所から旅行プランを作るまで 3 → 2（札、「この中から旅行プランを作る」）。
///
/// - 日の入りは端末で計算する（`SunTimes`・通信しない）。時刻帯が決まらない場所は出さない（作り話の時刻を言わない）
/// - 天気は Pro の人の観光スポットだけ（予報はサーバーが WeatherKit で取る）。予報の無い場所は日の入りだけ
/// - 作る口の字は、今ある2つの入口とそろえる（何も選んでいなければ「この中から旅行プランを作る」、
///   選んだら「このNか所で旅行プランを作る」）
enum MapWishlistSheetText {

    /// シートの2つの側（札の口と同じ順）
    enum Tab: String, Identifiable, Equatable, CaseIterable {
        case wishes
        case plans

        var id: String { rawValue }
    }

    /// 行きたい場所の側の眉。近い順に並んでいる回はその並び（日の入りと天気は、行の字を読めば分かる）。
    /// ほかの回は今日の日の入り。天気を出すときだけ「と天気」
    static func eyebrow(showsWeather: Bool, nearestFirst: Bool) -> String {
        if nearestFirst { return L("現在地から近い順", "Closest first") }
        return showsWeather ? L("今日の日の入りと天気", "Today's sunset and weather")
                     : L("今日の日の入り", "Today's sunset")
    }

    /// 作る口の字。何も選んでいなければ全部から（`MyPageWishlistText.makeTrip`）、選んだらその数で（`SavedSpotsTrip.createLabel`）
    static func createLabel(selected: Int) -> String {
        selected == 0 ? MyPageWishlistText.makeTrip : SavedSpotsTrip.createLabel(count: selected)
    }

    /// 行きたい場所の地図への行（今までの札の行き先・ピンを地図で選ぶ画面）
    static var mapLink: String { L("地図で見る", "View on map") }

    /// 旅行プランの一覧への行
    static var allPlansLink: String { L("旅行プランの一覧", "All trip plans") }

    static var noPlansTitle: String { L("旅行プランはまだありません", "No trip plans yet") }

    static var plansFailed: String {
        L("旅行プランを読み込めませんでした", "Couldn't load your trip plans")
    }

    static var retry: String { Labels.Common.retry }

    /// 旅行プランの行の2行目: 「12月26日〜28日、3か所」。日付が無ければ「日付未定、3か所」
    static func planLine(_ plan: TripPlan) -> String {
        let period = TripPlanText.period(start: plan.startDate, end: plan.endDate) ?? L("日付未定", "No dates yet")
        return period + L("、", ", ") + TripPlanText.placeCount(plan.itemCount)
    }

    // MARK: - Pro の案内

    /// Pro でない人への1行（2026-12-28 判断、札 #874 の1）
    static var proLine: String { L("夕方の天気は Pro で見られます", "See the evening weather with Pro") }

    /// Pro の1行を出すか。天気が付くのは観光スポットの行だけなので、その行があるときだけ。
    /// 観光スポットを読めていない回は、失敗の知らせと並べない
    /// - Parameter needsPro: Pro でないと分かっている（読んでいる途中、読めなかった回は false）
    static func showsProLine(needsPro: Bool, items: [SavedSpotsMap.Item], spots: WishSpotIndex.Phase) -> Bool {
        needsPro && spots == .current && items.contains { item in
            guard case .official(let row) = item.target else { return false }
            return row.spot != nil
        }
    }

    // MARK: - 日の入りと天気

    /// 行の2行目: 「日の入り 16:46、晴れ」。天気が無ければ「日の入り 16:46」。日の入りが出せなければ nil
    /// （画面は地域の行に戻す）
    static func line(sunset: String?, weather: LightForecast.Weather?) -> String? {
        guard let sunset else { return nil }
        let head = L("日の入り \(LightForecastText.shortClock(sunset))", "Sunset \(LightForecastText.shortClock(sunset))")
        guard let weather else { return head }
        return head + L("、", ", ") + LightForecastText.weatherWord(weather)
    }

    /// その場所の今日の行。予報（Pro）に今日の日があればその日の入りと夕方の天気、無ければ端末で計算した日の入り
    static func line(for item: SavedSpotsMap.Item, forecast: LightForecast.Place?, now: Date) -> String? {
        if let forecast, let today = LightForecastText.today(for: forecast, now: now),
           let day = forecast.days.first(where: { $0.date == today }), let sunset = day.sunset {
            return line(sunset: sunset.clock, weather: forecast.forecast ? day.evening?.weather : nil)
        }
        return line(sunset: sunset(for: item, now: now), weather: nil)
    }

    /// 端末で計算した今日の日の入り（その土地の時計の "HH:MM"）。座標か時刻帯が無い、日が沈まない日は nil
    static func sunset(for item: SavedSpotsMap.Item, now: Date) -> String? {
        guard let coords = item.coords, let zone = zone(for: item),
              let ymd = SpotLight.ymd(offset: 0, from: now, in: zone),
              let times = SunTimes.compute(ymd, lat: coords.lat, lng: coords.lng) else { return nil }
        return SunTimes.clock(times.sunset, in: zone)
    }

    /// 場所の時刻帯。観光スポットは台帳の行（`timeZone` が先、無ければ国）。撮影地は国を持たないので、
    /// **座標が日本の中のときだけ**日本の時刻帯（海外の撮影地に日本の時計で時刻を言わない）
    static func zone(for item: SavedSpotsMap.Item) -> TimeZone? {
        switch item.target {
        case .official(let row):
            guard let spot = row.spot else { return nil }
            return SunTimes.timeZone(named: spot.timeZone, country: spot.region?.country)
        case .place:
            guard let coords = item.coords, isInJapan(coords) else { return nil }
            return SunTimes.timeZone(forCountry: nil)
        }
    }

    /// 日本のおおよその範囲。撮影地の時刻帯を決めるためだけに使う。
    /// 1つの四角だと朝鮮半島（ソウル、釜山）まで入るので、近い国の陸に掛からない四角を6つ重ねる
    /// （南の島々、九州と五島、対馬、本州と四国、北海道）
    private static let japanBoxes: [(lat: ClosedRange<Double>, lng: ClosedRange<Double>)] = [
        (20.0...31.0, 122.9...154.0),   // 沖縄、先島、小笠原、沖ノ鳥島、南鳥島（台湾、フィリピンは西に外れる）
        (30.0...34.2, 128.0...135.5),   // 九州、五島、壱岐、四国の南（済州島は西に外れる）
        (34.2...34.75, 129.15...129.6), // 対馬（釜山は北と西に外れる）
        (33.0...35.7, 130.8...142.2),   // 本州の西から関東、四国、伊豆の島々（蔚山は西に外れる）
        (35.7...41.6, 133.0...142.2),   // 本州の北と隠岐（鬱陵島は西に外れる）
        (41.3...45.6, 139.3...148.9),   // 北海道と北方の島々（ウラジオストク、サハリンは外れる）
    ]

    static func isInJapan(_ c: Photo.Coords) -> Bool {
        japanBoxes.contains { $0.lat.contains(c.lat) && $0.lng.contains(c.lng) }
    }

    /// 予報の場所を、行きたい場所の鍵（`SPOT-<slug>`）で引けるようにする
    static func forecastByKey(_ forecast: LightForecast?) -> [String: LightForecast.Place] {
        guard let forecast else { return [:] }
        return Dictionary(forecast.places.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - 行を押したとき

    /// 行の左（写真と名前）を押した答え
    enum LeftTap: Equatable {
        case open
        case select
        /// 開けず、選べもしない（索引に無い観光スポット）
        case none
    }

    /// 開ける場所はページを開く。開けない場所は、選べるなら今までどおり選ぶ。右の丸はいつも選ぶ
    static func leftTap(_ item: SavedSpotsMap.Item) -> LeftTap {
        if item.canOpen { return .open }
        return SavedSpotsTrip.canSelect(item) ? .select : .none
    }

    // MARK: - 読み上げ

    static func rowAccessibility(name: String, distance: String?, line: String?) -> String {
        [name, distance, line].compactMap { $0 }.joined(separator: L("、", ", "))
    }

    static func leftHint(_ item: SavedSpotsMap.Item) -> String {
        switch leftTap(item) {
        case .open: return SavedSpotsMap.openHint(item)
        case .select: return selectHint
        case .none: return ""
        }
    }

    /// 右の丸
    static func selectAccessibility(name: String) -> String {
        L("「\(name)」を旅行プランに選ぶ", "Select \(name) for a trip")
    }

    static func selectedValue(order: Int?) -> String {
        order.map { L("\($0)番目に選んでいます", "Selected, number \($0)") } ?? ""
    }

    static var selectHint: String { L("押すと選ぶ、もう一度押すと外す", "Tap to select, tap again to deselect") }
}
