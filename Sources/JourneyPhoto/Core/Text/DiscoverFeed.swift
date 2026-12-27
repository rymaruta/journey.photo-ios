import Foundation

/// **発見フィード**（ホームの「一覧 | フィード」のフィードの側・デザインの板 頁30と頁31・2026-12-16 owner「固まったら実装して」）。
///
/// 全画面の写真を縦に1枚ずつめくる。画面の部品は `DiscoverFeedView`、ここは並べ方と言葉だけ（値で試せる形）。
///
/// **並べ方（頁31 l）**:
///
///     1. 選ばれた写真（`featured`）を先に
///     2. 残りは点の高い順。点は いいね（対数）＋ 季節（撮った月が今月の前後1か月）＋ 近さ（位置を許可済みの人だけ）
///     3. 2週間以内に載った写真は、3枠に1つ混ぜる（新しい人の写真も届くように）
///     4. 同じ人は2枚まで続けてよい。同じ場所（観光スポットか撮影地）は10枚の中に1回まで
///     5. 前に見た写真は後ろへ（端末で覚える・`DiscoverFeedMemory`）。新しい写真が尽きたら知らせを挟む
///     6. 並びは1日のあいだ変えない（同じ点の写真の順を日付と写真の id で決める）
///
/// 出さない写真: 自分の写真、下書き、公開範囲を絞った写真、「この写真を表示しない」にした写真。
/// ブロックと報告は呼ぶ側が落とした並び（`GalleryView.visibleAllPhotos`）を渡す。1つの投稿からは1枚だけ。
///
/// **サーバーの費用とデータの形は変えない。** 並びは端末で、今ある公開の一覧から作る。
enum DiscoverFeed {

    /// 「新しく載った」とみなす日数
    static let recentDays = 14
    /// 新しく載った写真を混ぜる間隔（3枠に1つ）
    static let recentEvery = 3
    /// 同じ人が続いてよい数
    static let samePersonRun = 2
    /// 同じ場所を出さない幅（この枚数の中に1回まで）
    static let samePlaceGap = 10
    /// 「近い」とみなす距離（km）
    static let nearKm = 50.0
    /// 先に読んでおく枚数（見ている写真の次から）
    static let prefetchAhead = 2

    /// 並べた結果。`fresh` がまだ見ていない写真、`seen` が前に見た写真（知らせの後ろに続ける）
    struct Arranged: Equatable {
        var fresh: [Photo]
        var seen: [Photo]

        var isEmpty: Bool { fresh.isEmpty && seen.isEmpty }
    }

    /// 並べるのに要るもの
    struct Context: Equatable, Sendable {
        var now: Date
        var viewerId: String?
        /// 前に見た写真の id
        var seen: Set<String> = []
        /// 「この写真を表示しない」にした写真の id
        var hidden: Set<String> = []
        /// 今いる所（位置を許可済みの人だけ。尋ねない）
        var near: Photo.Coords?
        var calendar: Calendar = DiscoverFeed.japanCalendar
    }

    static let japanCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return calendar
    }()

    // MARK: - 並べる

    static func arrange(_ photos: [Photo], context: Context) -> Arranged {
        let pool = eligible(photos, viewerId: context.viewerId, hidden: context.hidden)
        let day = dayKey(context.now, calendar: context.calendar)
        let fresh = pool.filter { !context.seen.contains($0.id) }
        let seen = pool.filter { context.seen.contains($0.id) }
        return Arranged(fresh: order(fresh, context: context, day: day),
                        seen: order(seen, context: context, day: day))
    }

    /// 見ている1枚を頭に置き、その次からまだ見ていない写真を続ける（`settled`）。
    /// 並びに無い写真（消えた・ブロックした）なら、そのまま返す
    static func resumed(_ arranged: Arranged, from id: String) -> Arranged {
        guard let current = (arranged.fresh + arranged.seen).first(where: { $0.id == id }) else { return arranged }
        return Arranged(fresh: [current] + arranged.fresh.filter { $0.id != id },
                        seen: arranged.seen.filter { $0.id != id })
    }

    /// 並べ直した後の並びと、出しておく1枚（`DiscoverFeedView.arrange`・2026-12-25）。
    ///
    /// 🔴 **見ている1枚はもう「見た写真」**なので、そのまま並べると「ここまで」の後ろへ移り、次に新しい写真が来なかった。
    /// まだ見ていない側（`before.fresh`）で見ていた回と、長く離れて戻った回（`restarted`）は、その1枚から
    /// まだ見ていない写真を続ける。「ここまで」の後ろ（前に見た写真）を見ていた回は、そのまま
    ///
    /// - Parameter viewing: 見ている1枚の id。無い・もう並びに無いなら先頭から
    /// - Parameter sameViewer: 前に並べたときと同じ人か。替わった回は前の人が見ていた1枚を引き継がず、先頭から
    static func settled(_ next: Arranged, before: Arranged, viewing: String?, sameViewer: Bool,
                        restarted: Bool) -> (arranged: Arranged, current: String?) {
        guard sameViewer, let viewing, (next.fresh + next.seen).contains(where: { $0.id == viewing }) else {
            return (next, (next.fresh.first ?? next.seen.first)?.id)
        }
        let resumes = restarted || before.fresh.contains { $0.id == viewing }
        return (resumes ? resumed(next, from: viewing) : next, viewing)
    }

    /// 前に並べたときと同じ人か（`settled`）。**前がまだ分からない回（起動直後のログインの確かめの途中・ログインの前）は
    /// 同じ人とみなす**——確かめが終わった瞬間に、見ていた写真が先頭の別の写真へ飛ばないように
    static func sameViewer(before: String?, now: String?) -> Bool { before == nil || before == now }

    /// 出してよい写真（1つの投稿から1枚・先に出てきた1枚）
    static func eligible(_ photos: [Photo], viewerId: String?, hidden: Set<String>) -> [Photo] {
        var groups = Set<String>()
        var out: [Photo] = []
        for photo in photos {
            guard PhotoTrip.isPublic(photo), !hidden.contains(photo.id) else { continue }
            if let viewerId, !viewerId.isEmpty, owner(of: photo) == viewerId { continue }
            guard groups.insert(PhotoGroups.groupKey(of: photo)).inserted else { continue }
            out.append(photo)
        }
        return out
    }

    static func order(_ pool: [Photo], context: Context, day: String) -> [Photo] {
        let tie = { (photo: Photo) in stableHash(day + "#" + photo.id) }
        let featured = pool.filter { $0.featured == true }.sorted { tie($0) < tie($1) }
        let rest = pool.filter { $0.featured != true }
        let cutoff = context.now.addingTimeInterval(-Double(recentDays) * 86_400)
        let isRecent = { (photo: Photo) -> Bool in
            guard let raw = photo.createdAt, let date = ServerDate.parse(raw) else { return false }
            return date >= cutoff && date <= context.now.addingTimeInterval(3_600)
        }
        let recent = rest.filter(isRecent).sorted {
            ($0.createdAt ?? "", tie($1)) > ($1.createdAt ?? "", tie($0))
        }
        let thisMonth = context.calendar.component(.month, from: context.now)
        let scored = rest.filter { !isRecent($0) }.map { photo in
            (photo: photo, score: score(photo, month: thisMonth, near: context.near))
        }
        let others = scored.sorted {
            $0.score != $1.score ? $0.score > $1.score : tie($0.photo) < tie($1.photo)
        }.map(\.photo)

        var merged = featured
        var recentLeft = recent[...]
        var othersLeft = others[...]
        var slot = 0
        while !recentLeft.isEmpty || !othersLeft.isEmpty {
            slot += 1
            if slot % recentEvery == 0, let next = recentLeft.popFirst() {
                merged.append(next)
            } else if let next = othersLeft.popFirst() {
                merged.append(next)
            } else if let next = recentLeft.popFirst() {
                merged.append(next)
            }
        }
        return spaced(merged)
    }

    /// 点（いいね、季節、近さ）
    static func score(_ photo: Photo, month: Int, near: Photo.Coords?) -> Double {
        var value = log1p(Double(max(0, photo.likes ?? 0)))
        if let taken = takenMonth(photo), monthGap(taken, month) <= 1 { value += 2 }
        if let near, let coords = photo.coords, distanceKm(near, coords) <= nearKm { value += 1.5 }
        return value
    }

    /// 同じ人が続きすぎない、同じ場所が近くに出ないように並べ直す。
    /// 合う写真が無いときは、順番どおりの次を出す（写真を落とさない）
    static func spaced(_ list: [Photo]) -> [Photo] {
        var rest = list
        var out: [Photo] = []
        out.reserveCapacity(list.count)
        while !rest.isEmpty {
            let index = rest.firstIndex { fits($0, after: out) } ?? 0
            out.append(rest.remove(at: index))
        }
        return out
    }

    static func fits(_ photo: Photo, after shown: [Photo]) -> Bool {
        let person = owner(of: photo)
        if let person, shown.count >= samePersonRun,
           shown.suffix(samePersonRun).allSatisfy({ owner(of: $0) == person }) {
            return false
        }
        if let place = placeKey(of: photo),
           shown.suffix(samePlaceGap - 1).contains(where: { placeKey(of: $0) == place }) {
            return false
        }
        return true
    }

    // MARK: - 小さな決まり

    static func owner(of photo: Photo) -> String? {
        let raw = (photo.userId ?? photo.uploadedBy ?? "").trimmingCharacters(in: .whitespaces)
        return raw.isEmpty ? nil : raw
    }

    /// 同じ場所の鍵。観光スポットに結んだ写真はその id、無ければ撮影地の slug
    static func placeKey(of photo: Photo) -> String? {
        if let spot = PhotoTrip.normalizedSpotId(photo.spotId) { return "spot#" + spot }
        let label = (photo.location ?? "").trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return nil }
        let slug = LocationSlug.make(label)
        return slug.isEmpty ? nil : "place#" + slug
    }

    /// 撮った月（`date` の「YYYY-MM」、無ければ載せた日）
    static func takenMonth(_ photo: Photo) -> Int? {
        for raw in [photo.date, photo.createdAt] {
            guard let raw, raw.count >= 7 else { continue }
            let chars = Array(raw)
            guard chars[4] == "-", let month = Int(String(chars[5...6])), (1...12).contains(month) else { continue }
            return month
        }
        return nil
    }

    /// 月の差（12月と1月は1）
    static func monthGap(_ a: Int, _ b: Int) -> Int {
        let gap = abs(a - b) % 12
        return min(gap, 12 - gap)
    }

    static func distanceKm(_ a: Photo.Coords, _ b: Photo.Coords) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.lat - a.lat) * rad
        let dLng = (b.lng - a.lng) * rad
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(a.lat * rad) * cos(b.lat * rad) * sin(dLng / 2) * sin(dLng / 2)
        return 6_371 * 2 * atan2(sqrt(h), sqrt(max(0, 1 - h)))
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// 起動ごとに変わらない hash（`hashValue` は起動ごとに変わるので使わない・FNV-1a）
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return hash
    }

    /// 写真の主な色（`#RRGGBB`）。読み込み中の地に使う。読めなければ nil
    static func rgb(_ hex: String?) -> (red: Double, green: Double, blue: Double)? {
        guard var raw = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt32(raw, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// 横の写真か（横の写真は切らずに出し、文字を写真の外に置く）
    static func isLandscape(_ photo: Photo) -> Bool {
        (photo.aspectRatio ?? 0.75) > 1.05
    }

    // MARK: - 言葉

    static var feedTab: String { L("フィード", "Feed") }
    static var listTab: String { L("一覧", "List") }
    static var switchSpoken: String { L("ホームの見方", "Home view") }
    static var endTitle: String { L("新しい写真は、ここまでです", "You're all caught up") }
    static var endNoteWithSeen: String { L("このまま進むと、前に見た写真をもう一度めくれます", "Keep going to see photos you've already seen") }
    static var endNoteNoSeen: String { L("また明日、新しい写真が届きます", "New photos arrive tomorrow") }
    static var again: String { L("最初からめくる", "Start over") }
    static var openList: String { L("一覧で見る", "See as list") }
    static var emptyTitle: String { L("まだ写真がありません", "No photos yet") }
    static var wantToGo: String { L("行きたい", "Want to go") }
    /// 右の列の行き先のボタン。狭い列なので短く、行き先の種類で言う（観光スポットか撮影地）
    static func toPlace(isSpot: Bool) -> String { isSpot ? L("スポット", "Spot") : L("撮影地", "Place") }
    static var like: String { L("いいね", "Like") }
    static var menuWish: String { L("行きたい場所に入れる", "Add to Want to go") }
    static var menuUnwish: String { L("行きたい場所から外す", "Remove from Want to go") }
    static var menuSpot: String { L("観光スポットのページを開く", "Open the spot page") }
    static var menuPlace: String { L("撮影地のページを開く", "Open the place page") }
    static var menuPerson: String { L("撮った人を見る", "See who took it") }
    static var menuDetail: String { L("写真の詳細とコメント", "Photo details and comments") }
    static var menuShare: String { L("リンクを共有", "Share link") }
    static var menuHide: String { L("この写真を表示しない", "Don't show this photo") }
    static var menuReport: String { L("報告する", "Report") }
    static var undoHide: String { L("元に戻す", "Undo") }
    static var hiddenNotice: String { L("この写真はフィードに出しません", "This photo won't appear in your feed") }

    /// 題の行の字（押すと写真のページが開く）。題が無い・場所の名前と同じ写真は「写真とコメント」。
    /// 場所は画面に出した名前（`place`）と、写真に書かれた撮影地の両方と比べる（「パリ, フランス」は画面では「パリ」）
    static func titleLine(_ photo: Photo, place: String) -> String {
        let title = photo.displayTitle
        let places = [place, photo.location ?? ""].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let repeatsPlace = places.contains { $0.caseInsensitiveCompare(title) == .orderedSame }
        return title.isEmpty || repeatsPlace ? L("写真とコメント", "Photo and comments") : title
    }

    /// 場所の名前の下に出す地域（「京都府 京都市」・板 P31Portrait・2026-12-28 判断）。観光スポットに結んだ写真は台帳の県と市、
    /// ほかは撮影地に書かれた残り（「パリ, フランス」の「フランス」）。場所の名前と同じ・分からない写真は nil。
    ///
    /// 板にある「日の入りの18分前」は出さない。公開の写真の撮影時刻には時差が無く、旅先では何時間もずれる（`LightSticker` と同じ決まり）
    static func region(_ photo: Photo, spot: OfficialSpot?, place: String) -> String? {
        let region: String
        if let spot {
            region = spot.regionLabel ?? ""
        } else {
            let whole = LocationMatch.display(photo.location)
            guard !place.isEmpty, whole.hasPrefix(place) else { return nil }
            region = whole.dropFirst(place.count).trimmingCharacters(in: CharacterSet(charactersIn: "（）(),，、 "))
        }
        return region.isEmpty || region == place ? nil : region
    }

    /// 1枚の読み上げ（撮影地、地域、題、撮った人、撮影情報を1つに）。題（無い写真は「金沢 の写真」）が場所の名前を
    /// 含むときは、場所を2度読まない（一覧の札の `HomeTileText.readout` と同じ）。地域も同じ（「パリ, フランス の写真」）
    static func spoken(photo: Photo, place: String, region: String? = nil, byline: String) -> String {
        let base = photo.accessibilityText
        return [place.isEmpty || base.contains(place) ? nil : place, region.flatMap { base.contains($0) ? nil : $0 }, base,
                byline.isEmpty ? nil : byline, PhotoMetaLine.exifLine(photo.exif)]
            .compactMap { $0 }
            .joined(separator: L("、", ", "))
    }
}
