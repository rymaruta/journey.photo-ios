import Foundation

/// みんなの一冊（2026-12-14・頁23の案4・サーバーの `api-user/src/tripShare.ts` の `GET/PUT /trip-share/{planId}/book`）。
///
/// 共有した旅行プランの仲間が、旅の日付に撮った**公開の写真**を、1冊にまとめて日ごとに見る。
/// - **入れるかは本人だけが決める。** 自分の写真を入れる、やめるだけができる（人の写真を足す道は無い）
/// - 並ぶのは、もう誰にでも見えている写真だけ（サーバーが公開の一覧と同じふるいを通す）。一冊に入れても見える範囲は広がらない
/// - ほかの人の写真は見るだけ。押すと写真の詳細を開き、保存やストーリーは撮った人だけ（写真の詳細の決まりのまま）
enum TripBookTogether {

    /// 仲間1人（`in` は一冊に自分の写真を入れているか）
    struct Member: Decodable, Equatable, Identifiable, Sendable {
        let id: String
        let name: String
        let username: String?
        let deleted: Bool?
        let owner: Bool?
        let inBook: Bool

        private enum CodingKeys: String, CodingKey { case id, name, username, deleted, owner, inBook = "in" }

        init(id: String, name: String, username: String? = nil, deleted: Bool? = nil, owner: Bool? = nil, inBook: Bool) {
            self.id = id
            self.name = name
            self.username = username
            self.deleted = deleted
            self.owner = owner
            self.inBook = inBook
        }
    }

    /// サーバーの答え（読む口と、入れる・やめる口で同じ形）
    struct Book: Decodable, Equatable {
        let members: [Member]
        let photos: [Photo]
        let startDate: String?
        let endDate: String?

        private enum CodingKeys: String, CodingKey { case members, photos, startDate, endDate }

        init(members: [Member], photos: [Photo], startDate: String?, endDate: String?) {
            self.members = members
            self.photos = photos
            self.startDate = startDate
            self.endDate = endDate
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // 読めない行は落とす（1人のせいで一冊ごと開けなくしない）
            members = try c.decode([Lenient<Member>].self, forKey: .members).compactMap(\.value)
            photos = (try? c.decode(LenientPhotoList.self, forKey: .photos))?.photos ?? []
            startDate = try c.decodeIfPresent(String.self, forKey: .startDate)
            endDate = try c.decodeIfPresent(String.self, forKey: .endDate)
        }

        /// 写真だけをふるいに通した一冊（通報した写真、ブロックした人の写真を外す）
        func showing(_ keep: ([Photo]) -> [Photo]) -> Book {
            Book(members: members, photos: keep(photos), startDate: startDate, endDate: endDate)
        }

        /// 旅の日付があるか（無ければサーバーは写真を返さない）
        var hasDates: Bool { TripPlanText.date(fromYMD: startDate ?? endDate) != nil }

        func isIn(_ me: String?) -> Bool {
            guard let me else { return false }
            return members.first { $0.id == me }?.inBook == true
        }
    }

    /// 「みんなの写真」と「自分の写真」の切り替え
    enum Scope: Hashable { case all, mine }

    /// 1日ぶんの写真（見出しは日程と同じ「1日目　2027年4月3日」）
    struct Day: Equatable, Identifiable {
        let ymd: String
        let heading: String
        let photos: [Photo]
        var id: String { ymd }
    }

    /// 日本時間の暦（撮影日の無い写真を、投稿した日で数えるとき。サーバーの `photoDayOf` と同じ）
    private static let tokyo: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return c
    }()

    /// その写真の日（`YYYY-MM-DD`）。撮影日を先に見て、無ければ投稿した日（日本時間の暦日）
    static func day(of photo: Photo) -> String? {
        if let taken = GallerySort.takenDay(photo) {
            return String(format: "%04d-%02d-%02d", taken / 10_000, (taken / 100) % 100, taken % 100)
        }
        guard let raw = photo.createdAt, let instant = ServerDate.parse(raw) else { return nil }
        let p = tokyo.dateComponents([.year, .month, .day], from: instant)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// 選んだ範囲の写真
    static func photos(_ book: Book, scope: Scope, me: String?) -> [Photo] {
        switch scope {
        case .all: return book.photos
        case .mine: return book.photos.filter { me != nil && $0.userId == me }
        }
    }

    /// 日ごとに分ける（日の古い順・日の中はサーバーの並びのまま）。旅の日付の外の写真は入れない
    static func days(_ photos: [Photo], startDate: String?, endDate: String?) -> [Day] {
        let start = startDate ?? endDate
        let end = endDate ?? startDate
        guard let first = TripPlanText.date(fromYMD: start), let last = TripPlanText.date(fromYMD: end),
              first <= last else { return [] }
        var grouped: [String: [Photo]] = [:]
        var order: [String] = []
        for photo in photos {
            guard let ymd = day(of: photo), let date = TripPlanText.date(fromYMD: ymd),
                  date >= first, date <= last else { continue }
            if grouped[ymd] == nil { order.append(ymd) }
            grouped[ymd, default: []].append(photo)
        }
        return order.sorted().compactMap { ymd in
            guard let date = TripPlanText.date(fromYMD: ymd),
                  let offset = TripPlanText.calendar.dateComponents([.day], from: first, to: date).day else { return nil }
            let number = L("\(offset + 1)日目", "Day \(offset + 1)")
            let heading = TakenDay.label(ymd).map { "\(number)\u{2002}\($0)" } ?? number
            return Day(ymd: ymd, heading: heading, photos: grouped[ymd] ?? [])
        }
    }

    // MARK: - 画面の言葉

    static let title = L("みんなの一冊", "Our trip book")
    static let tabTitle = L("写真", "Photos")
    static let joinButton = L("自分の写真を入れる", "Add my photos")
    static let leaveButton = L("入れるのをやめる", "Remove my photos")
    static let joinNote = L("旅の日付に撮って公開している写真が、みんなの一冊に並びます。入れるかどうかは、1人ずつ決めます。",
                            "Public photos you took on the trip dates show in the shared book. Each person decides for themselves.")
    static let inLine = L("自分の写真も入っています", "Your photos are in the book")
    static let othersNote = L("ほかの人の写真は見るだけです。保存やストーリーに載せることは、撮った人だけができます。",
                              "Other people's photos are view only. Only the person who took a photo can save it or add it to a story.")
    static let noDates = L("旅行プランに日付を入れると、その日に撮った写真が並びます。",
                           "Add dates to the trip to see the photos taken on those days.")
    static let emptyAll = L("旅の日付に撮った公開の写真は、まだありません。",
                            "No public photos from the trip dates yet.")
    static let emptyMine = L("旅の日付に撮った、公開している自分の写真はまだありません。",
                             "You have no public photos from the trip dates yet.")
    static let joinFailed = L("写真を入れる設定を変えられませんでした。通信を確かめて、もう一度お試しください。",
                              "Couldn't change whether your photos are included. Check your connection and try again.")
    static let offlineNote = L("通信がつながると、写真を入れるかどうかを変えられます。",
                               "You can change this once you're back online.")

    /// 切り替えの名前（枚数はチップが添える）
    static func scopeName(_ scope: Scope) -> String {
        switch scope {
        case .all: return L("みんなの写真", "Everyone")
        case .mine: return L("自分の写真", "Mine")
        }
    }

    /// まだ入れていない仲間（自分と、退会した人は除く）。「あおさんは、まだ写真を入れていません。…」。3人より多ければ「ほか N 人」
    static func waitingLine(_ members: [Member], me: String?) -> String? {
        let names = members.filter { $0.id != me && $0.deleted != true && !$0.inBook }.map(\.name)
        guard !names.isEmpty else { return nil }
        let shown = names.prefix(3).map { L("\($0)さん", $0) }
        let rest = names.count - shown.count
        let joined = shown.joined(separator: L("、", ", ")) + (rest > 0 ? L("、ほか\(rest)人", " and \(rest) more") : "")
        return L("\(joined)は、まだ写真を入れていません。入れるかどうかは本人が決めます。",
                 "\(joined) hasn't added photos yet. Each person decides for themselves.")
    }
}
