import Foundation

/// **旅から帰ったら、ホームに旅の下書きを1つ出す**（2026-11-12 札 #543 の「現像前の旅」を、2026-12-11 案3 で
/// 場所ごとの見直し `TripAlbumDraft` に替えた）。ここに残るのは、どの旅を札に出すかと、端末の控え。
///
/// **端末の中だけで済む。** 旅は端末の写真の一冊（`DeviceTripShelfStore`・サーバーに送らない）から探し、
/// 「あとで」「この旅は出さない」も端末にだけ残す（`DevelopProgressStore`）。外へ出るのは最後の投稿だけ。
/// 識別子（`home.develop`・`DevelopTrips`・控えの鍵）は前のまま
enum DevelopTrips {

    /// 旅が終わってから何日のあいだ札を出すか（章の推奨値 7日・2026-11-12 判断）
    static let freshDays = 7
    /// 初めから選んでおく枚数。**今の「旅の写真からまとめて」の最初の選びと同じ10枚**（`UploadViewModel.maxSelection`）
    static let frameLimit = 10

    // MARK: - 札に出す旅

    /// ホームに出す「現像前の旅」。**いちばん新しく終わった旅だけを見る**（一冊の札 `HomeTopCard.bookReady` と同じ考え。
    /// 古い旅の札を後から出さない）。
    ///
    /// - `books`: 端末の写真の一冊の棚（`DeviceTripShelfStore.books`——**投稿した日がある旅はもう落ちている**）
    /// - 終わった: 最後の旅先の写真の日（端末の暦）が今日より前。2026-11-12 判断: 旅の最中の札にしない
    ///   ——同じ日のうちは、まだ撮るかもしれない
    /// - 終わってから `freshDays` 日以内
    /// - 札を閉じた旅（「この旅は出さない」・投稿した）は出さない（`closed`）
    /// - 端末が選ぶコマが2枚に届かない旅は出さない（一冊は2枚から・`LibraryTrips.canAddToTrips`）
    static func candidate(books: [LibraryTrip], now: Date, closed: Set<String>,
                          timeZone: TimeZone = .current) -> LibraryTrip? {
        guard let latest = books.max(by: { $0.end < $1.end }),
              isDraft(latest, now: now, closed: closed, timeZone: timeZone) else { return nil }
        return latest
    }

    /// 投稿の入口の「旅の下書き」に並べる旅（新しい順・2026-12-27 判断・札 #874 の 6・板 EntryPostA）。
    /// 旅ごとの決まりはホームの札と同じ。違うのは、いちばん新しい旅だけに絞らないこと（本人が見に来た一覧なので、
    /// 同じ週の旅を全部選べる）
    static func drafts(books: [LibraryTrip], now: Date, closed: Set<String>,
                       timeZone: TimeZone = .current) -> [LibraryTrip] {
        books.filter { isDraft($0, now: now, closed: closed, timeZone: timeZone) }.sorted { $0.end > $1.end }
    }

    /// 下書きとして出してよい旅か（上の 終わった・`freshDays` 日以内・閉じていない・2枚以上）
    private static func isDraft(_ trip: LibraryTrip, now: Date, closed: Set<String>, timeZone: TimeZone) -> Bool {
        let since = daysSince(trip.end, now: now, timeZone: timeZone)
        return since >= 1 && since <= freshDays && !closed.contains(trip.id)
            && LibraryTrips.canAddToTrips(count: frames(of: trip).count)
    }

    /// `date` の日から `now` の日まで何日か（端末の暦の日で数える）
    static func daysSince(_ date: Date, now: Date, timeZone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                       to: calendar.startOfDay(for: now)).day ?? 0
    }

    /// 初めから選んでおく写真（旅の並び＝日時順の id）。**今の自動の選び方**（日ごとにばらける・`LibraryTrips.spreadPick`）
    /// 今日撮った写真の一冊は `TodayDraft.frames`（位置の付いた写真から。1枚も無い日だけ全部から・2026-12-22）
    /// 日だけで決めた一冊（グループに持ち寄る写真・旅行プラン）も、位置の付いた写真が1枚も無ければ全部から選ぶ（2026-12-22。
    /// カメラの位置情報を切っている人は、見直しの画面が「0枚」から始まっていた）
    static func frames(of trip: LibraryTrip, limit: Int = frameLimit) -> [String] {
        let byDays = GroupPhotoShare.isGroup(trip) || TripHomecoming.isPlan(trip)
        if TodayDraft.isToday(trip) || (byDays && trip.locatedShots.isEmpty) { return TodayDraft.frames(of: trip, limit: limit) }
        return LibraryTrips.spreadPick(trip, limit: limit)
    }

    /// 旅の下書き・1年前から来た投稿・「旅の写真から」の投稿を**公開で始めるか**。
    /// **2026-12-21 owner「おすすめで」: 公開で始める**（#1011 の調べ）。前は「owner の判断が出るまで」非公開で始めていて、
    /// 公開に替える所が「詳しい設定」の中に畳まれていたので（+3回）、身近な人に見せたい旅が黙って非公開のまま上がっていた。
    /// 非公開の写真は共同アルバムにも入らない（`upload.ts`）。公開範囲は今までどおり投稿の画面で替えられる
    static let startsPublic = true

    /// 旅の写真から来た投稿の画面を非公開で始めるか。`startsPublic` が真なら、旅の写真から来ても公開で始める。
    /// 本人が公開を選んで来たときも公開で始める
    static func uploadStartsPrivate(hasTripPhotos: Bool, chosePublic: Bool) -> Bool {
        hasTripPhotos && !chosePublic && !startsPublic
    }

    // MARK: - 状態の字（章「状態」・2026-11-12 札 #543）

    /// 札の3行目。どこから見つけた旅かを1行で言う（資料「説明なしで分かるアプリ」項目6・1.1.85 束H）。
    /// **一部の写真だけ許可**のときは「選んで許可した写真の中から見つけました」（章「状態」のまま）
    static func cardDetail(limited: Bool, posted: Int = 0) -> String {
        // 載せたことのある旅（札 #710 の案2）。急がせる言葉は使わない
        if posted > 0 {
            return L("\(posted)枚載せました。続きを選べます", posted == 1 ? "You posted 1. Pick the rest when you like."
                                                                     : "You posted \(posted). Pick the rest when you like.")
        }
        return limited ? L("選んで許可した写真の中から見つけました", "Found among the photos you allowed")
                : L("写真アプリから見つけました", "Found in your Photos app")
    }
}

/// 旅の下書きの札の控え（端末の中だけ・サーバーに送らない）。
/// 前の払う画面の控え（払った向き・表紙）も同じ鍵に入っているが、読むときは捨てる（使う欄だけ読む）
struct DevelopProgress: Codable, Equatable {
    /// 札を閉じた（「この旅は出さない」・投稿した）。**二度と出さない**
    var closed = false
    /// 最後に触った時刻（古い控えを消す）
    var updatedAt: Date
    /// 「あとで」を押した時刻（旅の下書きの札・`TripAlbumDraft.laterDays` 日のあいだ畳む・案3）。前の控えには無い
    var laterAt: Date?
}

/// 札の控えの置き場（`UserDefaults`・人ごと）。鍵は旅の id
final class DevelopProgressStore {

    /// 控えを残す日数。札は7日で消えるので、それより長く持たない（30日で消す）
    static let keepDays = 30

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// ホームの札が使う控え。画面写真の試験（`PreviewSession.develop`・Debug のみ）では、起動のたびに空から始まる
    /// 別の置き場を使う。前は起動の引数で控えを空に見せていたが、それだとその起動の中で「あとで」を書いても
    /// 引数の値に負けて読めず、札が残った（2026-12-11 Mac run 48694566486）
    static func forHome() -> DevelopProgressStore {
        guard PreviewSession.develop, previewSuiteCleared,
              let defaults = UserDefaults(suiteName: previewSuite) else { return DevelopProgressStore() }
        return DevelopProgressStore(defaults: defaults)
    }

    private static let previewSuite = "com.journeyphoto.preview.develop"

    /// 起動ごとに1回だけ、試験用の置き場を空にする
    private static let previewSuiteCleared: Bool = {
        UserDefaults(suiteName: previewSuite)?.removePersistentDomain(forName: previewSuite)
        return true
    }()

    private func key(_ userId: String) -> String { "develop.progress.v1.\(userId)" }

    func all(for userId: String?) -> [String: DevelopProgress] {
        guard let userId, let data = defaults.data(forKey: key(userId)),
              let decoded = try? JSONDecoder().decode([String: DevelopProgress].self, from: data) else { return [:] }
        return decoded
    }

    func progress(_ tripId: String, for userId: String?) -> DevelopProgress? {
        all(for: userId)[tripId]
    }

    func save(_ progress: DevelopProgress, trip tripId: String, for userId: String?, now: Date = Date()) {
        guard let userId else { return }
        var entries = all(for: userId)
        var stamped = progress
        stamped.updatedAt = now
        entries[tripId] = stamped
        // 古い控えは消す（札は7日で消えるので、端末に溜めない）
        let limit = now.addingTimeInterval(-Double(Self.keepDays) * 86_400)
        entries = entries.filter { $0.value.updatedAt >= limit }
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key(userId)) }
    }

    /// 退会した人の控えを消す（`AccountLocalData`）
    func removeData(for userId: String) {
        defaults.removeObject(forKey: key(userId))
    }

    /// 札を閉じる（「この旅は出さない」・投稿した）
    func close(_ tripId: String, for userId: String?, now: Date = Date()) {
        var current = progress(tripId, for: userId) ?? DevelopProgress(updatedAt: now)
        current.closed = true
        save(current, trip: tripId, for: userId, now: now)
    }

    /// 札に出さない旅（閉じた旅と、「あとで」から `TripAlbumDraft.laterDays` 日たっていない旅・案3）
    func hidden(for userId: String?, now: Date = Date()) -> Set<String> {
        let window = Double(TripAlbumDraft.laterDays) * 86_400
        return Set(all(for: userId).filter { entry in
            entry.value.closed || entry.value.laterAt.map { now.timeIntervalSince($0) < window } == true
        }.map(\.key))
    }

    /// もう出さない旅だけ（閉じた旅）。投稿の入口の「旅の下書き」が使う。ホームで「あとで」と畳んだ旅は、
    /// 畳んでいる間もここから開ける（2026-12-27 判断）
    func closed(for userId: String?) -> Set<String> {
        Set(all(for: userId).filter(\.value.closed).map(\.key))
    }

    /// 「あとで」。1回目は畳むだけ（`laterDays` 日後にもう一度出す）。2回目は閉じる（もう出さない）
    func later(_ tripId: String, for userId: String?, now: Date = Date()) {
        var current = progress(tripId, for: userId) ?? DevelopProgress(updatedAt: now)
        if current.laterAt != nil {
            current.closed = true
        } else {
            current.laterAt = now
        }
        save(current, trip: tripId, for: userId, now: now)
    }
}
