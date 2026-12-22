import Foundation

/// **旅から帰った旅行プランの「おかえりなさい」の札**（最高の案「新しい案」1・2026-12-21 ひゃんさん「まかせる」）。
///
/// 旅行プランの点線の「＋」（`TripPlanPhotos.invites`）は、前は旅のその日のうちしか出なかった。帰ってから開いても、
/// 撮ったのに載せていない場所へ進む口が無く、プランはただの記録で止まっていた。帰着済みのプランの頭に札を出し、
///
/// - 写真をまだ載せていない観光スポットの数を言う（`missingSpots`）
/// - 「旅の写真を選んで載せる」で、**旅の日の端末の写真**を旅の下書きと同じ見直しの画面（`TripDraftReviewView`）に渡す
///   （`trip`）。場所ごとに分け、撮影地も先に入れる流れは、ホームの旅の下書きと同じ
/// - 端末の写真が読めない（許可が無い、旅の日の写真が少ない）ときは、1か所目の投稿の画面を開く（今の「＋」と同じ）
///
/// 決まり:
/// - **端末の中だけで決める。** サーバーとデータの形は変えない。送るのは最後に投稿した写真だけ
/// - 数えるのは**自分の写真だけ**（`TripPlanPhotos.mine`・他人の写真は行に入れない）
/// - 日付の無い日は数えない（どの日の写真か言えない）
enum TripHomecoming {

    /// 一冊の id の頭（`plan:<planId>`）。ホームの旅の下書き（写真の id）と今日の一冊（`today:`）と混ざらない
    static let idPrefix = "plan:"

    static func isPlan(_ trip: LibraryTrip) -> Bool { trip.id.hasPrefix(idPrefix) }

    /// 札に出す最小の枚数（一冊と同じ2枚から）
    static let minPhotos = TripBook.minPhotos

    /// 札を出すか。**帰着済み**（帰着の日が今日より前）で、写真の無い観光スポットが1つでもあるとき
    static func showsCard(end: String?, today: String, missing: Int) -> Bool {
        missing > 0 && TripStyle.isFinished(end: end, today: today)
    }

    /// 写真をまだ載せていない観光スポット（日程の順・同じ観光スポットは1回）。**今日までの、日付のある日だけ**。
    ///
    /// - `days`: 日ごとの日付（`TripPlanText.dayDate`）と項目
    static func missingSpots(days: [(date: String?, items: [TripItem])], today: String, mine: [Photo]) -> [TripItem] {
        var seen = Set<String>()
        var out: [TripItem] = []
        for day in days {
            guard let date = day.date, date <= today else { continue }
            for item in day.items {
                guard case .spot(let spotId, _) = item, !seen.contains(spotId) else { continue }
                // 同じ観光スポットを別の日にも入れていたら、どちらかの日に撮っていれば数えない
                if days.contains(where: { other in
                    other.items.contains(item) && TripPlanPhotos.mine(for: item, on: other.date, mine: mine) != nil
                }) {
                    seen.insert(spotId)
                    continue
                }
                seen.insert(spotId)
                out.append(item)
            }
        }
        return out
    }

    /// 旅の日（`start`〜`end`・`YYYY-MM-DD`）に撮った端末の写真の一冊。**載せた写真は外す**（撮影日時で突き合わせる）。
    /// 写真が `minPhotos` 枚に届かない、日付が読めなければ nil
    ///
    /// - `shots`: 端末の写真（並びは問わない・スクリーンショットは入っていない）
    /// - `posted`: 自分の投稿の撮影日と撮影日時（`LibraryTrips.postedShots`）
    static func trip(planId: String, start: String?, end: String?, shots: [LibraryShot],
                     posted: [LibraryTrips.PostedShot], timeZone: TimeZone = .current) -> LibraryTrip? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let first = TripPlanText.pickerDate(fromYMD: start, in: timeZone),
              let last = TripPlanText.pickerDate(fromYMD: end ?? start, in: timeZone) else { return nil }
        let from = calendar.startOfDay(for: first)
        guard let until = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)), from < until else {
            return nil
        }
        let inTrip = shots.filter { $0.date >= from && $0.date < until }.sorted { $0.date < $1.date }
        guard inTrip.count >= minPhotos else { return nil }

        let firstKey = start ?? ""
        let lastKey = end ?? firstKey
        let stamps = Set(posted.filter { $0.key >= firstKey && $0.key <= lastKey }.compactMap(\.stamp))
        let kept = inTrip.filter { !TodayDraft.isPosted($0, stamps: stamps, calendar: calendar) }
        guard kept.count >= minPhotos else { return nil }

        let base = LibraryTrip(id: idPrefix + planId, shots: [], start: kept[0].date, end: kept[kept.count - 1].date,
                               days: [], center: LibraryTrips.busiestCellCenter(of: kept), timeZone: timeZone,
                               zoneIsKnown: true)
        return LibraryTrips.keeping(base, shots: kept, postedCount: inTrip.count - kept.count)
    }

    // MARK: - 札の字

    static var eyebrow: String { L("おかえりなさい", "WELCOME BACK") }
    static var eyebrowSpoken: String { L("おかえりなさい", "Welcome back") }

    /// 「写真をまだ載せていない場所が 3か所あります」
    static func line(missing: Int) -> String {
        L("写真をまだ載せていない場所が \(missing)か所あります",
          missing == 1 ? "1 place on this trip has no photo yet" : "\(missing) places on this trip have no photo yet")
    }

    /// 端末の写真を差し出せるとき「旅の日の写真が 24枚あります。場所ごとに分けて、撮影地も入れておきます」
    static func libraryLine(count: Int) -> String {
        L("旅の日の写真が \(count)枚あります。場所ごとに分けて、撮影地も入れておきます",
          count == 1 ? "You took 1 photo on this trip. We'll fill in its location." : "You took \(count) photos on this trip. We'll group them by place and fill in the locations.")
    }

    /// 主ボタン。端末の写真を差し出せるときは見直しの画面、無いときは1か所目の投稿の画面
    static func button(hasLibrary: Bool, first: String?) -> String {
        if hasLibrary { return L("旅の写真を選んで載せる", "Choose trip photos to post") }
        if let first, !first.isEmpty { return L("「\(first)」の写真を載せる", "Post a photo of \(first)") }
        return L("写真を載せる", "Post a photo")
    }
}
