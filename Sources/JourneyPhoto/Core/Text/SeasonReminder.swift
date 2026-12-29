import Foundation

/// **見頃のお知らせ**（行きたい場所の季節が来たら知らせる・端末の中だけ）。
///
/// owner・2026-09-30 の「毎日開く理由」案③。サーバーは使わない——端末の中で1件だけ予約する
/// ローカル通知（`SeasonReminderScheduler`）。
///
/// ## 決まりごと
///
///  - 予約するのは**次の季節の始まり**（3月・6月・9月・12月の1日）の朝9時（端末の時刻帯）に**1件だけ**。
///    季節ごとに1回＝「多くても週に1回」の約束の内側（案③）
///  - 知らせるのは、「行きたい」に入れた**公開済みのスポットのうち、その季節の案内を持つもの**があるときだけ。
///    無ければ予約しない（空の知らせを送らない）
///  - 季節の区切りは台帳と同じ（`SpotBodyText.season(ofMonth:latitude:)`）。南半球の場所は、その土地の季節で見る。
///    季節の名前は1つしか言わないので、日本と同じ季節の場所があればそちらだけ、無ければ南半球の場所を知らせる。**「見頃」とは言わない**
///    （台帳の季節の案内は時期を確かめた文ではない・`HomeTopCard` と同じ判断）
///  - 数は「行きたい場所の何か所」だけ（自分の数）。人数・順位は出さない
enum SeasonReminder {

    struct Plan: Equatable {
        /// 予約する時刻（グレゴリオ暦・`year` `month` `day` `hour`。時刻帯は付けない＝鳴る時点のその土地の時刻）
        let fireAt: DateComponents
        /// "spring"〜"winter"
        let season: String
        let title: String
        let body: String
        /// 知らせに名前を出したスポットの綴り（`OfficialSpot.slug`・名前と同じ順）。押した先を決める（`destination`）
        var slugs: [String] = []
    }

    /// 押した先（2026-11-15 札 #618）。前は押してもアプリが開くだけだった
    enum Destination: Equatable {
        /// 1か所だけの知らせ: そのスポットの頁
        case spot(slug: String)
        /// 何か所かの知らせ・綴りの無い知らせ（前の版が予約したもの）: マイページの「行きたい場所」
        case wishlist
    }

    /// 通知の中身に入れる、押した先の鍵
    static let slugsKey = "slugs"

    /// 押した通知の中身から行き先を決める。この知らせでなければ nil（ほかの道に任せる）。
    /// 2026-11-15 判断: **名前を出したのが1か所ならその頁、2か所以上なら「行きたい場所」**
    /// （知らせの文に名前が出ているものへ連れて行く。何か所かのときに1つ目だけを開くと、ほかが見えない）。
    /// 綴りがパスに入れない形（`PathID`）なら「行きたい場所」に倒す
    static func destination(_ userInfo: [AnyHashable: Any]) -> Destination? {
        guard userInfo["kind"] as? String == kind else { return nil }
        let slugs = (userInfo[slugsKey] as? [String] ?? []).filter { !$0.isEmpty }
        if slugs.count == 1, let slug = slugs.first, PathID.isSafe(slug) { return .spot(slug: slug) }
        return .wishlist
    }

    /// 通知の識別子。**1つだけ**（入れ替えるたびに前の予約を消す）
    static let identifier = "journey-photo.season-reminder"
    /// 通知の中身の印（押したときにお知らせ画面へ飛ばさない）
    static let kind = "seasonReminder"
    /// 何時に鳴らすか（端末の時刻帯）
    static let hour = 9

    /// 季節を数える暦（**グレゴリオ暦・端末の時刻帯**）。端末の暦のままだとイスラム暦などで月の番号が違い、
    /// 季節を取り違える（`SpotBodyText.currentSeason` と同じ判断）
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    /// `now` のあとの最初の季節の始まり（その季節の最初の月の1日の `hour` 時）。
    /// **季節の始まりの日の `hour` 時より前なら、その日**——朝のうちに開いて、その朝の知らせを
    /// 次の季節へ入れ替えて消していた
    static func nextSeasonStart(after now: Date, calendar: Calendar) -> (year: Int, month: Int) {
        let c = calendar.dateComponents([.year, .month, .day, .hour], from: now)
        let year = c.year ?? 2000
        let month = c.month ?? 1
        if [3, 6, 9, 12].contains(month), c.day == 1, (c.hour ?? 0) < hour { return (year, month) }
        // 季節の最初の月: 3・6・9・12
        for start in [3, 6, 9, 12] where start > month {
            return (year, start)
        }
        return (year + 1, 3)
    }

    /// 次の予約。知らせるものが無ければ nil
    static func plan(now: Date, spots: [OfficialSpot], wishlist: Set<String>, calendar: Calendar) -> Plan? {
        let next = nextSeasonStart(after: now, calendar: calendar)
        func localSeason(of spot: OfficialSpot) -> String {
            SpotBodyText.season(ofMonth: next.month, latitude: spot.coords?.lat)
        }
        let wished = spots
            .filter { !$0.isDraft && wishlist.contains(SavedSpotKey.official($0.slug)) }
            // 種類で見る（索引だけの行でも答えられる・`OfficialSpot.seasonKeys`）
            .filter { $0.hasSeason(localSeason(of: $0)) }
            .sorted { $0.spotId < $1.spotId }
        let home = SpotBodyText.season(ofMonth: next.month)
        guard let season = wished.contains(where: { localSeason(of: $0) == home }) ? home : wished.first.map(localSeason(of:)) else { return nil }
        let picked = wished.filter { localSeason(of: $0) == season }
        let names = picked.map(\.name)
        guard let first = names.first else { return nil }
        let label = TripLight.seasonLabel(season)
        let body = names.count == 1
            ? L("行きたい場所の「\(first)」に\(label)の撮影ガイドがあります。",
                "\(first) on your want-to-go list has \(withArticle(label.lowercased())) guide.")
            : L("行きたい場所の「\(first)」ほか\(names.count - 1)か所に\(label)の撮影ガイドがあります。",
                "\(first) and \(names.count - 1) more on your want-to-go list have \(label.lowercased()) guides.")
        var fireAt = DateComponents()
        // **暦を付ける。** 付けないと予約（トリガー）は端末の暦で読む——和暦の端末で「令和2026年」、
        // 仏暦で過去の年になり、一度も鳴らなかった（56686f6 のレビュー）
        // 時刻帯は付けない——付けると予約した時点の時刻帯の 9時に固定され、アプリを開かずに旅先へ
        // 移ると深夜に鳴りうる。付けなければ、鳴る時点のその土地の 9時（実機での確認は未）
        var fireCalendar = Calendar(identifier: .gregorian)
        // 暦の時刻帯も**端末に追従する**ものにする（`.current` は予約した時点の時刻帯を写し取る）。
        // 実機での `nextTriggerDate()` の確認は未
        fireCalendar.timeZone = .autoupdatingCurrent
        fireAt.calendar = fireCalendar
        fireAt.year = next.year
        fireAt.month = next.month
        fireAt.day = 1
        fireAt.hour = hour
        return Plan(fireAt: fireAt, season: season,
                    title: L("\(label)の観光スポット", "\(label) photo spots"), body: body,
                    slugs: picked.map(\.slug))
    }
}

extension SeasonReminder {
    /// 英語の不定冠詞を付けた語（"an autumn"・"a winter"）。2026-10-07: "a autumn guide" と出ていた。
    /// 季節の名前だけに使うので、頭の文字が母音かどうかで決める
    static func withArticle(_ word: String) -> String {
        let vowel = word.lowercased().first.map { "aeiou".contains($0) } ?? false
        return "\(vowel ? "an" : "a") \(word)"
    }
}
