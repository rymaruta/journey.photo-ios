import Foundation

/// 写真を「旅」にまとめる。
///
/// **帰ってきたら、旅が勝手に一冊になっている。** 投稿は入力でしかなく、
/// 返ってくるのは自分の旅の記録——これがこのアプリを開く理由。
/// 撮った人が何も指定しなくても、日付と場所から一冊が立ち上がる。
///
/// 規則はたった3つ:
///
/// 1. **日が近ければ同じ旅**（`maxGapDays` 日まで空いてよい）。
///    旅は連続した日々だが、移動日に1枚も撮らない日はよくある
/// 2. **2枚以上で一冊。** 1枚は旅ではない（ただのその日の写真）
/// 3. **題はその旅でいちばん多い撮影地。** 無ければ日付で呼ぶ
///
/// **場所では切らない。** 金沢へ行って、帰りに福井へ寄った——これは
/// 2つの旅ではなく1つの旅。場所で切ると、**移動そのものが消える**。
enum TripBook {

    /// 同じ旅と見なす日の空き。**3日**——2泊3日の旅で中日に撮らなくても、
    /// 前後がつながる
    static let maxGapDays = 3

    /// 一冊に要る最小の枚数
    static let minPhotos = 2

    struct Trip: Identifiable, Equatable {
        let id: String
        /// 画面に出す題（いちばん多い撮影地）。無ければ空
        let place: String
        let start: Date
        let end: Date
        /// 時間順（古い順＝旅の進む向き）
        let photos: [Photo]
        /// 投稿日時を暦の日に直すときの時刻帯（`day(of:in:)`）。アプリでは
        /// 端末の時刻帯。日の段・ルート図・移動（直線）もこれで数え直す
        var timeZone: TimeZone = .current
        /// 1つの投稿としてまとめた束（`groupId`）から作った一冊なら、その `groupId`。
        /// 日付で束ねた一冊は nil
        var groupId: String? = nil
        /// **自分だけ**の一冊（非公開の写真が1枚でも入っている）。棚の札に鍵を付け、
        /// 人に見える所には出さない
        var isPrivate: Bool = false
        /// 本人が付けた旅の名前（この端末の中だけ・`TripBookNames`）。無ければ撮影地か期間で呼ぶ
        var name: String? = nil
        /// 本人が書いた旅のひとこと（この端末の中だけ・`TripBookNames`）。出すのは `TripBook.word`
        var word: String? = nil

        /// 表紙。**いいねがいちばん多い1枚**、並びが同じなら最初の1枚
        var cover: Photo? {
            photos.max { ($0.likes ?? 0) < ($1.likes ?? 0) } ?? photos.first
        }

        /// 何日間の旅か（同じ日なら1日）。**暦の日で数える**——経過秒で割ると、
        /// 時刻を持つ写真（投稿日で代用したもの）で「2026.05.01 — 05.03」の旅が
        /// 「2日間」になり、並べて出す期間の範囲と食い違う
        var days: Int {
            max(1, TripBook.calendarDays(from: start, to: end) + 1)
        }
    }

    /// 新しい旅が先頭。
    ///
    /// **旅は1人のもの。** 投稿者ごとに分けてからまとめる——日付だけで
    /// 束ねると、**同じ日に別の人が撮った写真が1つの旅に混ざる**
    /// （公開一覧は全員のぶんが入っているので、人が増えた瞬間に起きる）。
    static func trips(from photos: [Photo], timeZone: TimeZone = .current) -> [Trip] {
        var byUser: [String: [Photo]] = [:]
        for photo in photos {
            // 投稿者が分からない写真は**それだけで1つの束**にしない。
            // 空文字を鍵にすると、身元の分からない写真どうしが
            // 「同じ人の旅」になってしまう
            byUser[photo.userId ?? photo.uploadedBy ?? "unknown-\(photo.id)", default: []].append(photo)
        }
        return byUser.values.flatMap { tripsForOnePerson($0, timeZone: timeZone) }
            .sorted { $0.start > $1.start }
    }

    private static func tripsForOnePerson(_ photos: [Photo], timeZone: TimeZone) -> [Trip] {
        // **撮影日を持たない写真は旅に入れない。** 投稿日で代用すると、昔の旅をまとめて
        // 上げた日に、別々の旅の写真が1冊に束ねられた（2026-10-02 の owner「分類めちゃくちゃ」・
        // 実データ: 公開30枚のうち22枚に撮影日が無く、1月20日に上げた19枚がパリ・
        // ヴェルサイユ・北海道・香川・茨城をまたいで「1日の旅」になっていた）。
        // 投稿日は「いつ上げたか」で「いつ行ったか」ではない
        let dated = inOrder(photos, timeZone: timeZone).compactMap { photo -> (Photo, Date)? in
            guard hasTakenDay(photo), let date = day(of: photo, in: timeZone) else { return nil }
            return (photo, date)
        }

        var groups: [[(Photo, Date)]] = []
        for item in dated {
            if let last = groups.last?.last,
               item.1.timeIntervalSince(last.1) <= Double(maxGapDays) * 86_400 {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }

        return groups
            .filter { $0.count >= minPhotos }
            .compactMap { group -> Trip? in
                guard let start = group.first?.1, let end = group.last?.1 else { return nil }
                let photos = group.map(\.0)
                return Trip(
                    id: photos.map(\.id).joined(separator: "-"),
                    place: mainPlace(of: photos),
                    start: start,
                    end: end,
                    photos: photos,
                    timeZone: timeZone
                )
            }
    }

    /// その写真の日。**撮影日を優先**し、無ければ投稿日で代用する
    /// （撮った日の方が旅の順番に合う）。
    ///
    /// **返すのは「その日の UTC 0 時」**——撮影日（`2026-05-02`）はそう読むので、
    /// 投稿日時も同じ基準に揃える。投稿日時は UTC の瞬間（`…T22:00:00Z`）なので、
    /// **`timeZone` の暦日に直してから** 0 時にする。アプリからは既定の
    /// **端末の時刻帯**（`.current`）で呼ぶ——撮った人の時刻帯ではない
    /// （写真は投稿した場所の時刻帯を持っていない）。直さないと、
    /// 日本時間の 0〜9 時の投稿が前の日になり（JST 5/2 07:00 は UTC では 5/1）、
    /// 同じ日の2枚が「05.01 — 05.02・2日間」に割れる
    static func day(of photo: Photo, in timeZone: TimeZone = .current) -> Date? {
        if let date = photo.date, let parsed = dayFormatter.date(from: String(date.prefix(10))) {
            return parsed
        }
        if let created = photo.createdAt {
            if let instant = instant(created) {
                var local = Calendar(identifier: .gregorian)
                local.timeZone = timeZone
                let parts = local.dateComponents([.year, .month, .day], from: instant)
                return utcCalendar.date(from: parts)
            }
            // 時刻の無い日付だけの投稿日は、撮影日と同じく書いてある日のまま
            return dayFormatter.date(from: String(created.prefix(10)))
        }
        return nil
    }

    /// 共有してよい一冊か。**自分だけの一冊（非公開の写真を含む）は共有しない**——表紙に
    /// 非公開の写真が載った画像が外へ出る（安全側の既定）
    static func canShare(_ trip: Trip) -> Bool {
        !trip.isPrivate
    }

    /// 開いた一冊で「この一冊を送る」を出すか。**人の一冊（人のプロフィールから開いた）は出さない**
    /// （2026-10-16 判断）——共有の画像にも文にも撮った人の名前が入らず、他人の写真を
    /// 名前なしで配れてしまう。自分の一冊は今までどおり `canShare(_:)`
    static func canShare(_ trip: Trip, isMine: Bool) -> Bool {
        isMine && canShare(trip)
    }

    /// **自分の旅の棚**（マイページの「旅の記録」・ホームの「一冊ができた」）。**絞り方はここ1か所**。
    ///
    /// 2つを合わせる（期間の新しい順）:
    ///
    /// 1. **1つの投稿としてまとめた束（`groupId`）は、公開・非公開に関係なく一冊**
    ///    （`groupTrips`・**旅の写真の流れで上げた束だけ**）。旅の写真からまとめて上げた写真は非公開で始まるので、
    ///    下書きを落とすだけだと、本人が「旅の記録に入れる」を押した旅が棚に出なかった。
    ///    束は本人が「これで一冊」と選んだものなので、下書きを入れない規則の例外にする
    /// 2. **残りの公開写真を日付で束ねる**（今までどおり）。下書きは入れない——見せていない
    ///    写真が一冊に紛れ込み、入口によって同じ旅の枚数・表紙・区切りが変わる。
    ///    **一冊になった束の写真は抜く**（同じ写真を2冊に数えない）
    ///
    /// `labels` は端末で付けた名前とひとこと（`groupTrips`）
    static func shelfTrips(from photos: [Photo], timeZone: TimeZone = .current,
                           labels: (String?) -> TripBookNames.Labels = { _ in .init() }) -> [Trip] {
        let groups = groupTrips(from: photos, timeZone: timeZone, labels: labels)
        let inGroups = Set(groups.flatMap { $0.photos.map(\.id) })
        let dated = trips(from: photos.filter { $0.published != false && !inGroups.contains($0.id) },
                          timeZone: timeZone)
        return (groups + dated).sorted { $0.start > $1.start }
    }

    /// 「旅の写真からまとめて」で上げた束（`groupId` が `trip-` で始まる・持ち主＋`groupId`）を一冊にする。
    /// **撮影日のある写真が2枚以上の束だけ**（1枚は旅ではない）。題は `mainPlace`、期間は撮影日の最小と最大。
    /// id は `"group#<groupId>"`——日付の束の id（写真の id をつないだもの）と重ならない。
    ///
    /// **撮影日の幅が `LibraryTrips.maxDays`（30日）を超える束は一冊にしない**（2026-10-02 判断）。
    /// 別々の旅の写真を1つの投稿にまとめて上げると、何か月にまたがる一冊になる。
    /// 一冊にしなかった束の写真は、公開なら日付の束に戻る。「非公開を含む束だけ」に絞らないのは、
    /// 一冊を公開したとたんに束がばらけて日付で分け直されるため
    ///
    /// `labels` は端末で付けた名前とひとこと（持ち主の id で引く）。**自分の一冊を作る側だけが `TripBookNames.own` を渡す**。
    /// 渡さなければ撮影地か期間で呼ぶ
    static func groupTrips(from photos: [Photo], timeZone: TimeZone = .current,
                           labels: (String?) -> TripBookNames.Labels = { _ in .init() }) -> [Trip] {
        var order: [String] = []
        var buckets: [String: [Photo]] = [:]
        for photo in photos {
            // **旅の写真の流れで上げた束だけ**（`UploadGrouping.tripPrefix`・2026-10-02 判断）。
            // ふだんの「1つの投稿にまとめる」は今までどおり日付の一冊に入る
            guard UploadGrouping.isTripGroup(photo.groupId) else { continue }
            // **撮影日の無い写真は落とす**（日付の一冊と同じ `hasTakenDay`）。投稿日で数えると、
            // 上げた日が旅の期間に入る。落とした写真は日付の一冊と同じく棚に出ない
            guard hasTakenDay(photo) else { continue }
            let key = PhotoGroups.groupKey(of: photo)
            // 持ち主の分からない写真は1枚の束（`single#`）——一冊にしない
            guard key.hasPrefix("group#") else { continue }
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(photo)
        }
        // 持ち主ごとに1回だけ読む
        var labelsByOwner: [String: TripBookNames.Labels] = [:]
        func ownLabels(_ photo: Photo?) -> TripBookNames.Labels {
            let owner = photo.flatMap { $0.userId ?? $0.uploadedBy } ?? ""
            let found = labelsByOwner[owner] ?? labels(owner)
            labelsByOwner[owner] = found
            return found
        }
        return order.compactMap { key -> Trip? in
            guard let items = buckets[key], items.count >= minPhotos,
                  let groupId = items.first?.groupId?.trimmingCharacters(in: .whitespaces) else { return nil }
            let ordered = inOrder(items, timeZone: timeZone)
            let days = ordered.compactMap { day(of: $0, in: timeZone) }
            guard let start = days.min(), let end = days.max(),
                  end.timeIntervalSince(start) <= Double(LibraryTrips.maxDays) * 86_400 else { return nil }
            let own = ownLabels(items.first)
            return Trip(
                id: "group#\(groupId)",
                place: mainPlace(of: ordered),
                start: start,
                end: end,
                photos: ordered,
                timeZone: timeZone,
                groupId: groupId,
                isPrivate: ordered.contains { $0.published == false },
                name: own.names[groupId],
                word: own.words[groupId]
            )
        }
    }

    /// 端末の旅の写真を足す先の束（2026-12-28）。同じ旅の日に撮った自分の写真を、旅の道で前に載せていれば、その束の印。
    /// 前は載せるたびに新しい印を作っていたので、残りの写真をあとで載せると別の一冊になっていた。
    /// いくつもあれば、旅の日の写真がいちばん多い束（同じ数なら後に載せた方）。
    ///
    /// **足すと一冊でなくなる束には足さない**（2026-12-29）: 束の写真と旅の日を合わせた幅が `LibraryTrips.maxDays` を超えると、
    /// `groupTrips` が一冊にしなくなり、前にできていた一冊が棚から消える
    static func groupToContinue(_ trip: LibraryTrip, in photos: [Photo]) -> String? {
        let calendar = LibraryTrips.stampCalendar(trip.timeZone)
        func day(_ date: Date) -> String { String(LibraryTrips.wallStamp(date, calendar: calendar).prefix(10)) }
        let first = day(trip.start), last = day(trip.end)
        var found: [String: (count: Int, newest: String, first: String, last: String)] = [:]
        for photo in photos {
            guard let groupId = photo.groupId?.trimmingCharacters(in: .whitespaces), UploadGrouping.isTripGroup(groupId),
                  hasTakenDay(photo), let taken = photo.date.map({ String($0.prefix(10)) }) else { continue }
            let had = found[groupId] ?? (0, "", first, last)
            found[groupId] = (had.count + (taken >= first && taken <= last ? 1 : 0), max(had.newest, photo.createdAt ?? ""),
                              min(had.first, taken), max(had.last, taken))
        }
        return found.filter { $0.value.count > 0 && spanDays($0.value.first, $0.value.last) <= LibraryTrips.maxDays }
            .max { ($0.value.count, $0.value.newest, $0.key) < ($1.value.count, $1.value.newest, $1.key) }?.key
    }

    /// `YYYY-MM-DD` の間の日数（読めなければ超えていると見る）
    private static func spanDays(_ first: String, _ last: String) -> Int {
        guard let a = dayFormatter.date(from: first), let b = dayFormatter.date(from: last) else { return .max }
        return calendarDays(from: a, to: b)
    }

    /// 旅のひとこと（表紙の題の下）。旅の道の投稿は先頭の写真の説明にひとことを入れる。
    ///
    /// 1. 端末に覚えてあるひとこと（`Trip.word`）と同じ説明の写真。残りの写真を足して説明が増えても、これが旅のひとこと
    /// 2. 覚えていなければ（ほかの端末、ほかの人）、**説明を持つ写真が1枚だけ**のときのその説明。何枚にも書いてある一冊は、
    ///    今までどおりそれぞれの写真の下で読む
    static func word(of trip: Trip) -> (photoId: String, text: String)? {
        guard trip.groupId != nil else { return nil }
        let told = trip.photos.compactMap { photo -> (photoId: String, text: String)? in
            photo.paragraphs.isEmpty ? nil : (photo.id, photo.paragraphs.joined(separator: "\n"))
        }
        if let known = trip.word, let kept = told.first(where: { sameWords($0.text, known) }) { return kept }
        return told.count == 1 ? told.first : nil
    }

    /// 空白と改行の差を見ずに同じ文か（サーバーは説明を段落に分けて返す）
    private static func sameWords(_ a: String, _ b: String) -> Bool {
        a.filter { !$0.isWhitespace } == b.filter { !$0.isWhitespace }
    }

    /// `day(of:in:)` が**撮影日**で日を決めたか（false なら投稿日で代用した・日が無い）。
    /// 読み方は `day(of:in:)` と同じ——別の読み方で判定すると、端の値で食い違う
    static func hasTakenDay(_ photo: Photo) -> Bool {
        guard let date = photo.date else { return false }
        return dayFormatter.date(from: String(date.prefix(10))) != nil
    }

    /// 旅の進む向きに並べる。**日で並べ、同じ日の中は投稿の時刻順**
    /// （日に丸めたあとで並べるだけだと、同じ日の写真の順が決まらない）。
    /// 日の決まらない写真は後ろ（旅には入らない）。
    ///
    /// ⚠️ **撮影日の時刻は見ていない。** `date` に時刻の入った写真
    /// （EXIF 由来の `2024-11-01T07:30:00`、`…Z` 形）も `day(of:in:)` で日に
    /// 丸めるので、同じ日の中は**撮った時刻ではなく投稿の時刻順**になる
    /// （撮った順と違う順に投稿すると、撮った順とは食い違う）。投稿日時の無い
    /// 写真はその日の先頭に来る。
    ///
    /// プロフィールの距離（`TravelDistance.total`）はこの並びを使わない
    /// （Web の `compareOldest` に合わせてあり、端末の時刻帯に左右されない）
    static func inOrder(_ photos: [Photo], timeZone: TimeZone = .current) -> [Photo] {
        photos.enumerated().sorted { lhs, rhs in
            let l = day(of: lhs.element, in: timeZone) ?? .distantFuture
            let r = day(of: rhs.element, in: timeZone) ?? .distantFuture
            if l != r { return l < r }
            let lt = lhs.element.createdAt.flatMap(instant) ?? .distantPast
            let rt = rhs.element.createdAt.flatMap(instant) ?? .distantPast
            if lt != rt { return lt < rt }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func instant(_ text: String) -> Date? {
        ServerDate.parse(text)
    }

    /// その旅でいちばん多い撮影地。同数なら**先に出てきた方**
    /// （旅の始まりの土地を題にする）。
    static func mainPlace(of photos: [Photo]) -> String {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for place in photos.compactMap(\.location) {
            let trimmed = place.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if counts[trimmed] == nil { order.append(trimmed) }
            counts[trimmed, default: 0] += 1
        }
        return order.max { (counts[$0] ?? 0, order.firstIndex(of: $1) ?? 0)
                            < (counts[$1] ?? 0, order.firstIndex(of: $0) ?? 0) } ?? ""
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()
}
