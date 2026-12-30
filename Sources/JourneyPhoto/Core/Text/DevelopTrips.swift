import Foundation

/// **旅から帰ったら、ホームに旅の下書きを1つ出す**（2026-11-12 札 #543 の「現像前の旅」を、2026-12-11 案3 で
/// 場所ごとの見直し `TripAlbumDraft` に替えた）。ここに残るのは、どの旅を札に出すかと、端末の控え。
///
/// **端末の中だけで済む。** 旅は端末の写真の一冊（`DeviceTripShelfStore`・サーバーに送らない）から探し、
/// 「ホームには出さない」「投稿した」も端末にだけ残す（`DevelopProgressStore`）。外へ出るのは最後の投稿だけ。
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
    /// - 終わった: もう帰っている（`isBackHome`・2026-12-28）。旅の最中の札にしない
    /// - 終わってから `freshDays` 日以内
    /// - 札を閉じた旅（×・投稿した）は出さない（`closed`）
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

    /// 出さない旅の id に、いま投稿の途中の写真（`held`・`TripDraftShelf.heldShotIds`）が入った旅を足す（二重に載せさせない）
    static func closed(_ closed: Set<String>, books: [LibraryTrip], held: Set<String>) -> Set<String> {
        guard !held.isEmpty else { return closed }
        return closed.union(books.filter { holds($0, held) }.map(\.id))
    }

    /// 投稿の途中の写真が入った旅か
    static func holds(_ trip: LibraryTrip, _ held: Set<String>) -> Bool {
        !held.isEmpty && trip.shots.contains { held.contains($0.id) }
    }

    /// 旅の写真から `ids` を除いた残り。一冊に足りなければ nil
    static func leaving(_ trip: LibraryTrip, _ ids: Set<String>) -> LibraryTrip? {
        guard holds(trip, ids) else { return trip }
        let left = trip.shots.filter { !ids.contains($0.id) }
        guard left.count >= TripBook.minPhotos else { return nil }
        return LibraryTrips.keeping(trip, shots: left, postedCount: trip.postedCount)
    }

    /// 旅でない投稿の途中の写真（`TripDraftShelf.looseShotIds`）を、旅から外す。残りが一冊に足りない旅は `gone`（出さない旅）に
    /// 入れる。並びからは抜かない（抜くと、ホームが代わりに古い旅の札を出す・`candidate`）
    static func leavingOut(_ ids: Set<String>, from books: [LibraryTrip]) -> (books: [LibraryTrip], gone: Set<String>) {
        guard !ids.isEmpty else { return (books, []) }
        var gone = Set<String>()
        let left = books.map { book -> LibraryTrip in
            if let rest = leaving(book, ids) { return rest }
            gone.insert(book.id)
            return book
        }
        return (left, gone)
    }

    /// ホームに出す1件。旅の下書き（`candidate`）、無ければ今日撮った写真（`today`・`TodayDraft`）。
    ///
    /// **旅の札を出さないと決めた日に、同じ写真を今日の写真として出さない**（2026-12-29）。日帰りの旅は2つの一冊に同じ写真が
    /// 入っているので、送っている間も載せたあとも、今日の札が続けて出ていた
    ///
    /// - `hidden`: 出さない id（`DevelopProgressStore.hidden`）
    /// - `held`: 投稿の途中の写真（`TripDraftShelf.heldShotIds`）
    /// - `loose`: 旅でない投稿の途中の写真（`TripDraftShelf.looseShotIds`）。残りの写真だけを出す
    /// - `posted`: 載せた旅の期間（`DevelopProgressStore.postedSpans`）
    /// - `knowsPosted`: 自分の写真を読めたか。読めるまで何も出さない——載せた写真が分からず、「まだ載せていない」と
    ///   選んだ形で差し出していた（2026-12-30。投稿の入口の「旅の下書き」と同じ）
    static func homeDraft(books all: [LibraryTrip], today: LibraryTrip?, hidden: Set<String>, held: Set<String>,
                          loose: Set<String> = [], posted: [ClosedRange<Date>], knowsPosted: Bool = true,
                          plans: [TripPlan], todayKey: String, now: Date,
                          timeZone: TimeZone = .current) -> LibraryTrip? {
        guard knowsPosted else { return nil }
        let (books, gone) = leavingOut(loose, from: all)
        let today = today.flatMap { leaving($0, loose) }
        let closed = closed(hidden.union(gone), books: books, held: held)
        if let trip = candidate(books: books, now: now, closed: closed, timeZone: timeZone),
           !isTravelling(trip, plans: plans, today: todayKey) {
            return trip
        }
        guard let today, !hidden.contains(today.id), !holds(today, held) else { return nil }
        let away = Set(books.filter { closed.contains($0.id) && $0.end >= today.start }.flatMap { $0.shots.map(\.id) })
        let left = today.shots.filter { shot in !away.contains(shot.id) && !posted.contains { $0.contains(shot.date) } }
        guard left.count != today.shots.count else { return today }
        guard left.count >= TripBook.minPhotos else { return nil }
        return LibraryTrips.keeping(today, shots: left, postedCount: today.postedCount)
    }

    /// 下書きとして出してよい旅か（上の 終わった・`freshDays` 日以内・閉じていない・2枚以上）
    private static func isDraft(_ trip: LibraryTrip, now: Date, closed: Set<String>, timeZone: TimeZone) -> Bool {
        isBackHome(trip, now: now, timeZone: timeZone)
            && daysSince(trip.end, now: now, timeZone: timeZone) <= freshDays && !closed.contains(trip.id)
            && LibraryTrips.canAddToTrips(count: frames(of: trip).count)
    }

    /// 帰ったと見てよい、最後の旅先の写真からの時間（家の近くの写真が無いとき）。同じ日の夜と、日をまたいだあと
    static let quietHoursTonight: Double = 5
    static let quietHoursNextDay: Double = 16
    /// 「今日の夜」の始まり（時）
    static let eveningHour = 18

    /// もう旅から帰っているか（2026-12-28 owner「帰った後にアップする」。前は帰った次の日まで札が出なかった）。
    /// **旅の途中の人に「帰った」と言わない**のがいちばん大事なので、確かな順に見る:
    ///
    /// 1. 最後の旅先の写真のあとに、家の近くで撮った写真がある → 帰っている
    /// 2. 帰り道に1枚も撮らなかった人は、旅先で撮らなくなってからの時間で決める
    ///    - 同じ日: 18時を過ぎ、最後の写真から5時間。旅の途中の人は夕食や夜の街を撮るので、たいていここで外れる
    ///    - 次の日から: 最後の写真から16時間。夜まで撮って宿で寝た翌朝には出さない（前は日が替わった瞬間に出ていた）
    ///
    /// 外れても、旅先で次の1枚を撮れば札は消える（`end` が動く）。日付のある旅行プランの最中は `isTravelling` が止める
    static func isBackHome(_ trip: LibraryTrip, now: Date, timeZone: TimeZone = .current) -> Bool {
        let quiet = now.timeIntervalSince(trip.end) / 3600
        guard quiet >= 0 else { return false }
        if trip.hasPhotoBackHome { return true }
        guard daysSince(trip.end, now: now, timeZone: timeZone) == 0 else { return quiet >= quietHoursNextDay }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.component(.hour, from: now) >= eveningHour && quiet >= quietHoursTonight
    }

    /// 日付のある旅行プランの最中で、まだ帰る日になっていないか（家の近くの写真があれば、早く帰ったと見る）。
    /// `today` は端末の暦の `YYYY-MM-DD`
    static func isTravelling(_ trip: LibraryTrip, plans: [TripPlan], today: String) -> Bool {
        !trip.hasPhotoBackHome && plans.contains { plan in
            guard let start = plan.startDate, let end = plan.endDate, !start.isEmpty else { return false }
            return start <= today && today < end
        }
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
    /// 日だけで決めた一冊（グループに持ち寄る写真・旅行プラン）も、旅先と見てよい写真が一冊に足りなければ `TodayDraft` と同じ選び方（2026-12-22。
    /// カメラの位置情報を切っている人は、見直しの画面が「0枚」から始まっていた）
    static func frames(of trip: LibraryTrip, limit: Int = frameLimit) -> [String] {
        if TodayDraft.isToday(trip) || (isByDays(trip) && trip.awayShots.count < TripBook.minPhotos) {
            return TodayDraft.frames(of: trip, limit: limit)
        }
        return LibraryTrips.spreadPick(trip, limit: limit)
    }

    /// はじめに選んでよい写真（`frames` が選ぶ元）。似た写真の束の上に置く1枚も、ここから選ぶ
    static func preferred(of trip: LibraryTrip) -> [LibraryShot] {
        TodayDraft.isToday(trip) || isByDays(trip) ? TodayDraft.preferred(of: trip) : trip.awayShots
    }

    static func isByDays(_ trip: LibraryTrip) -> Bool { GroupPhotoShare.isGroup(trip) || TripHomecoming.isPlan(trip) }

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
    /// ホームの札を閉じた（×）。**ホームには二度と出さない**。投稿の入口の「旅の下書き」には残る（うっかり押しても戻せる・2026-12-29）
    var closed = false
    /// 閉じた旅の始まりと終わり（2026-12-30）。旅の id はいちばん古い写真の id なので、その写真を端末で消すと別の旅に見え、
    /// 閉じた札がまた出ていた。前の控えには無い
    var closedStart: Date?
    var closedEnd: Date?
    /// 最後に触った時刻（古い控えを消す）
    var updatedAt: Date
    /// 投稿した旅の、そのときの終わり（最後の旅先の写真の時刻）。ホームの札は出さない（残りの写真で急がせない）が、
    /// 投稿の入口の「旅の下書き」には残りが並ぶ。旅先でさらに撮れば終わりが動き、札がまた出る（2026-12-28）
    var postedEnd: Date?
    /// 投稿した一冊の始まり（2026-12-29）。同じ写真の入った別の id の一冊（今日撮った写真、旅行プラン）も下ろすのに使う。
    /// 前の控えには無い
    var postedStart: Date?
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
    /// 別の置き場を使う。前は起動の引数で控えを空に見せていたが、それだとその起動の中で控えを書いても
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

    /// 旅の写真が上がった（`postedEnd` の注記）。上がる前にやめた人には、札がそのまま残る
    func markPosted(_ trip: LibraryTrip, for userId: String?, now: Date = Date()) {
        var current = progress(trip.id, for: userId) ?? DevelopProgress(updatedAt: now)
        current.postedStart = trip.start
        current.postedEnd = trip.end
        save(current, trip: trip.id, for: userId, now: now)
    }

    /// ホームの札を閉じる（×）。旅の期間も控える（今日の写真と、日で集めた一冊は id だけ。同じ日の別の一冊まで閉じない）
    func close(_ trip: LibraryTrip, for userId: String?, now: Date = Date()) {
        close(trip.id, span: Self.isFoundTrip(trip) ? trip.start...max(trip.start, trip.end) : nil, for: userId, now: now)
    }

    func close(_ tripId: String, span: ClosedRange<Date>? = nil, for userId: String?, now: Date = Date()) {
        var current = progress(tripId, for: userId) ?? DevelopProgress(updatedAt: now)
        current.closed = true
        if let span { (current.closedStart, current.closedEnd) = (span.lowerBound, span.upperBound) }
        save(current, trip: tripId, for: userId, now: now)
    }

    /// ホームの札に出さない旅（閉じた旅、投稿した旅）。`books` は今ある旅（投稿したあとに旅が伸びたかを見る）
    func hidden(for userId: String?, books: [LibraryTrip] = []) -> Set<String> {
        let ends = Dictionary(books.map { ($0.id, $0.end) }, uniquingKeysWith: max)
        let entries = all(for: userId)
        // 残りの写真がまるごと、載せた一冊の期間に入る旅（別の id で載せた同じ旅）
        let spans = Self.postedSpans(entries)
        let covered = books.filter { book in
            guard let first = book.shots.first?.date, let last = book.shots.last?.date else { return false }
            return spans.contains { $0.contains(first) && $0.contains(last) && $0.contains(book.end) }
        }
        // 閉じた旅と期間が重なる旅（最初の写真を消して id が替わった、旅先でさらに撮って伸びた）
        let closed = entries.values.compactMap { entry -> ClosedRange<Date>? in
            guard entry.closed, let start = entry.closedStart, let end = entry.closedEnd, start <= end else { return nil }
            return start...end
        }
        let again = books.filter { book in
            Self.isFoundTrip(book) && book.start <= book.end && closed.contains { $0.overlaps(book.start...book.end) }
        }
        return Set((covered + again).map(\.id)).union(entries.filter { entry in
            entry.value.closed || entry.value.postedEnd.map { (ends[entry.key] ?? $0) <= $0 } == true
        }.map(\.key))
    }

    /// 端末の写真から見つけた旅か（今日の写真、グループと旅行プランの日で集めた一冊ではない）
    private static func isFoundTrip(_ trip: LibraryTrip) -> Bool { !TodayDraft.isToday(trip) && !DevelopTrips.isByDays(trip) }

    /// 載せた旅の期間（今日の一冊から、その旅の写真を外す・`DevelopTrips.homeDraft`）。`trip` 自身の控えは数えない
    func postedSpans(for userId: String?, except trip: String? = nil) -> [ClosedRange<Date>] {
        Self.postedSpans(all(for: userId).filter { $0.key != trip })
    }

    private static func postedSpans(_ entries: [String: DevelopProgress]) -> [ClosedRange<Date>] {
        entries.values.compactMap { entry in
            guard let start = entry.postedStart, let end = entry.postedEnd, start <= end else { return nil }
            return start...end
        }
    }
}
