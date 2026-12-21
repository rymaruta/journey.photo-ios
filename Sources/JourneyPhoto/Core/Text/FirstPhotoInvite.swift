import Foundation

/// **写真の無い観光スポットへの「この観光スポットの最初の1枚に」の誘い**（2026-11-29 判断・owner 承認「1〜3、全部進めて」・
/// 集客の計画の案3）。
///
/// 輪の「行く・撮る → 載せる」を太くする。写真0枚の観光スポットの頁（代表写真・作例・利用者の写真のどれも無い頁。
/// Web の `spotPageHasPhotos`）は検索から外している（案1・2026-11-29 時点で 809 頁）ので、写真が1枚入れば検索に戻る。
///
/// **置き場はホームの上の札（2026-11-29 判断）。** 投稿の画面の場所を選ぶ所にも置けるが、そこへ来るには
/// 投稿 → 写真を選ぶ → 撮影地の欄、と先に3回押す。ホームの札なら、札を押すと**その写真と観光スポットが入った
/// 投稿の画面**が開き、「投稿する」で終わる（押す回数: 今 投稿 → 写真を選ぶ → 撮影地を打って選ぶ → 投稿する の4回以上 → 2回）。
///
/// **見るのは本人の写真だけ。** 端末の写真の一冊（`DeviceTripShelfStore`・まだ載せていない旅の写真）の撮影地を、
/// 端末の中で観光スポットの索引と突き合わせる。写真も位置もどこにも送らない（`DevelopTrips` と同じ）。
/// 他人の写真は材料にしない（CLAUDE.md「他人の写真は、その人のもの」）。
///
/// **写真が0枚かは、Web の頁と同じ判定**（`spotPageHasPhotos`）。写しを作らず2つに分けて読む:
/// - 代表写真・作例: 索引の行の `pagePhotos`（Web が同じ関数 `spotPageHasEditorialPhotos` で付ける）
/// - 利用者の写真: 公開の一覧と `SpotPhotoLinks.spotId`（本人が選んだ `spotId` と自動の結び・観光スポットの頁と同じ）
/// 数を読めていないとき（一覧・結びの表が読めない・`pagePhotos` を持たない古い索引・圏外）は誘わない
/// （`FirstPhoto.announces` と同じ「言いすぎるより言わない」）。サーバー・DB・AI は使わない（費用 0円）
enum FirstPhotoInvite {

    /// 誘う1件。写真は本人の端末の1枚
    struct Hit: Equatable {
        let spot: OfficialSpot
        let shot: LibraryShot
        /// 写真の入っている旅（投稿の画面に渡す写真を読む・`DevelopPhotos.prepare`）
        let trip: LibraryTrip
        /// 写真から観光スポットまでの距離（km）
        let km: Double
    }

    /// 数える公開の一覧（ホームの全件。**ブロックで絞る前**——頁に並ぶ写真を数える）と、読めたか
    struct Census: Equatable {
        var photos: [Photo] = []
        var known = false
    }

    /// 写真を観光スポットで撮ったと見なす距離（km）。**自動の結びと同じ線**（`SpotAutoLink.maxKm`・5km）。
    /// 2026-11-29 判断: 線の中で**いちばん近い観光スポット**だけを見る（写真のある観光スポットの方が近ければ、
    /// その写真は写真のある方で撮ったものとして誘わない）。街なかで隣の観光スポットを取り違えないため
    static let nearKm = SpotAutoLink.maxKm

    /// 探す材料
    struct Input {
        /// 端末の写真の一冊（`DeviceTripShelfStore.books`。投稿したコマはもう落ちている）
        var trips: [LibraryTrip]
        /// 観光スポットの索引（読めなければ空）
        var spots: [OfficialSpot]
        /// 公開の写真の一覧（ホームの全件・観光スポットの頁と同じ材料）
        var photos: [Photo]
        /// 一覧を読めたか（読めていなければ誘わない）
        var photosKnown: Bool
        /// 自動の結びの表（`OfficialSpotService.fetchPhotoLinks`）。nil は読めていない（誘わない）
        var links: SpotPhotoLinks?
        /// 圏外か（写真の数を確かめ直せないので誘わない）
        var offline: Bool
        /// 誘いから投稿できた・「出さない」を選んだ観光スポット（`FirstPhotoInviteMemory`）
        var declined: Set<String>
    }

    /// 誘う1件を選ぶ。無ければ nil（札を出さない・空き地を作らない）。
    ///
    /// 選び方（2026-11-29 判断）: **新しく終わった旅から**見る（帰ってきたばかりの旅の方が載せたい気持ちが強い）。
    /// その旅で当たった観光スポットのうち、いちばん新しく撮った写真の場所。写真は**その観光スポットにいちばん近い1枚**
    /// （同じ距離なら新しい方）。候補がたくさんあっても札は1枚で、投稿するか「出さない」を選ぶと次の候補に替わる
    /// - Parameter grid: 索引から作った升（控えてあれば渡す・`FirstPhotoInviteModel`）。nil ならここで作る
    static func pick(_ input: Input, grid prebuilt: SpotGrid? = nil) -> Hit? {
        guard input.photosKnown, !input.offline, let links = input.links, knowsPagePhotos(input.spots) else { return nil }
        let grid = prebuilt ?? SpotGrid(spots: input.spots)
        guard !grid.isEmpty else { return nil }
        // 写真のある観光スポット: 代表写真か作例のある頁（索引の `pagePhotos`）と、利用者の写真が結ばれた頁
        // （自動の結びも数える・`FirstPhoto.count` と同じ数え方を1回で）。**いちばん近い観光スポットを選んだあとで**見る
        // ——写真のある観光スポットの方が近い写真は、そちらで撮ったものとして誘わない
        var photographed = Set(input.spots.lazy.filter { $0.pagePhotos?.value == true }.map(\.spotId))
        for photo in input.photos {
            if let id = links.spotId(for: photo) { photographed.insert(id) }
        }
        for trip in input.trips.sorted(by: { $0.end > $1.end }) {
            // その旅の観光スポットごとの、いちばん近い写真（同じ距離なら新しい方）と、いちばん新しく撮った時刻
            var best: [String: (spot: OfficialSpot, shot: LibraryShot, km: Double, latest: Date)] = [:]
            for shot in trip.locatedShots {
                guard let coords = shot.coords, let near = grid.nearest(to: coords, withinKm: nearKm) else { continue }
                let id = near.spot.spotId
                guard !photographed.contains(id), !input.declined.contains(id) else { continue }
                if let held = best[id] {
                    let closer = near.km < held.km || (near.km == held.km && shot.date > held.shot.date)
                    best[id] = (held.spot, closer ? shot : held.shot, closer ? near.km : held.km, max(held.latest, shot.date))
                } else {
                    best[id] = (near.spot, shot, near.km, shot.date)
                }
            }
            // 同じ時刻なら spotId の順（毎回同じ答え）
            if let top = best.values.max(by: { ($0.latest, $1.spot.spotId) < ($1.latest, $0.spot.spotId) }) {
                return Hit(spot: top.spot, shot: top.shot, trip: trip, km: top.km)
            }
        }
        return nil
    }

    /// 索引が `pagePhotos` を持つか（Web が 2026-11-29 に足した印）。**1行も持たない索引は古い**ので、代表写真・作例の
    /// 有無が分からず誘わない（今の索引では公開 4,733 行のうち 3,924 行が持つ）
    static func knowsPagePhotos(_ spots: [OfficialSpot]) -> Bool {
        spots.contains { $0.pagePhotos != nil }
    }

    /// 結びの表を「読めた」と見なすか。**空の表は読めていない扱い**（`fetchPhotoLinks` は読めないと空を返す。
    /// 空のまま数えると、自動で結んだ写真しか無い観光スポットを0枚と言ってしまう）
    static func knownLinks(_ links: SpotPhotoLinks) -> SpotPhotoLinks? {
        links.links.isEmpty ? nil : links
    }

    // MARK: - 札の字（2026-11-29 判断）
    //
    // 案の模型は題「（観光スポットの名前）の最初の1枚に」・2行目「この場所の頁には、まだ写真がありません」だった。
    // 上の札は題も2行目も1行（`HomeTopCardView.lineLimit`・背 116）で、字の幅は 6.9 インチでも明朝 18 の約12字。
    // 「ひがし茶屋街の最初の1枚に」（13字）で「最初の1枚に」が切れて意味が消えるので、**題は観光スポットの名前だけ**
    // （季節の札と同じ）、2行目を「写真はまだありません」、3行目をどの写真か、にした。「最初の1枚」は
    // 眉の読み上げと、投稿のあとの知らせ（`FirstPhoto.postedTitle`）で言う

    /// 札の眉と、その読み上げ（2026-12-02 判断: 日本語の表示は日本語の眉。英語の表示だけ英字）
    static var eyebrow: String { L("最初の1枚", "FIRST PHOTO") }
    static var eyebrowSpoken: String { L("最初の1枚", "First photo") }
    /// 札の2行目。2026-11-29 判断（Mac run 1931 の画面写真）: 「この観光スポットの写真はまだありません」（17字）は、6.9 インチの
    /// 札でも右上の ⋯ と右下の「投稿する」の分だけ狭く「…まだあり…」で切れた。題が観光スポットの名前なので、言葉を縮めた（10字）
    static var line: String { L("写真はまだありません", "No photos yet") }
    /// 札の3行目（どの写真か）「11月3日に撮った写真」。日は撮った土地の暦（旅の時間帯）
    static func shotLine(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day], from: date)
        let month = parts.month ?? 0, day = parts.day ?? 0
        return L("\(month)月\(day)日に撮った写真", "Your photo from \(month)/\(day)")
    }
    /// 札の右下のボタン（押すと投稿の画面）。投稿の画面の主ボタンと同じ言葉
    static var postLabel: String { L("投稿する", "Post") }
    /// 札の読み上げの補い
    static var hint: String {
        L("この写真を、この観光スポットの最初の1枚として投稿する画面を開きます", "Opens a new post of this photo as the first one here")
    }
    /// ⋯ の中の「出さない」
    static var muteTitle: String { L("この観光スポットは出さない", "Don't suggest this spot") }
    /// 写真を読めなかったとき（iCloud から落とせなかった）の札の3行目。**その場で知らせる**（真ん中の窓は出さない・
    /// 人間工学の「必ず」7）。札と「投稿する」はそのまま残り、押し直せる。右下の「投稿する」に潜らない長さ（約13字）
    static var unreadable: String { L("写真を読み込めませんでした", "Couldn't load the photo") }

    /// 投稿の画面を**公開で始める**か（2026-11-29 判断）。この札は観光スポットの頁に載せるための入口なので公開で始める
    /// （旅の写真から来たふつうの投稿も 2026-12-21 から公開で始める・`DevelopTrips.startsPublic`）。公開範囲は投稿の画面に出ていて、
    /// 「投稿する」の前に1回押せば変えられる
    static let startsPublic = true
}

/// 観光スポットを約10kmの升に分けた索引（写真ごとに 4,700 件を全部なめない）。公開済みで座標のある観光スポットだけ
struct SpotGrid {
    /// 升の一辺（度）。0.1度 ≒ 緯度で約11km
    static let cellDegrees = 0.1

    private struct Cell: Hashable {
        let lat: Int
        let lng: Int
    }

    private var cells: [Cell: [OfficialSpot]] = [:]

    init(spots: [OfficialSpot]) {
        var seen = Set<String>()
        for spot in spots where !spot.isDraft {
            guard let coords = spot.coords, seen.insert(spot.spotId).inserted else { continue }
            cells[Self.cell(coords), default: []].append(spot)
        }
    }

    var isEmpty: Bool { cells.isEmpty }

    private static func cell(_ c: Photo.Coords) -> Cell {
        Cell(lat: Int((c.lat / cellDegrees).rounded(.down)), lng: Int((c.lng / cellDegrees).rounded(.down)))
    }

    /// `km` 以内でいちばん近い観光スポット（同じ距離なら spotId の順）。無ければ nil
    func nearest(to here: Photo.Coords, withinKm km: Double) -> (spot: OfficialSpot, km: Double)? {
        let center = Self.cell(here)
        // 緯度の1度 ≒ 111km。経度は緯度で縮むので、見る升の幅を広げる（極の近くは広げすぎない）
        let latSpan = Int((km / (111 * Self.cellDegrees)).rounded(.up))
        let shrink = max(cos(here.lat * .pi / 180), 0.05)
        let lngSpan = min(Int((km / (111 * shrink * Self.cellDegrees)).rounded(.up)), 36)
        var found: (spot: OfficialSpot, km: Double)?
        for dLat in -latSpan...latSpan {
            for dLng in -lngSpan...lngSpan {
                guard let list = cells[Cell(lat: center.lat + dLat, lng: center.lng + dLng)] else { continue }
                for spot in list {
                    guard let coords = spot.coords else { continue }
                    let d = TravelDistance.kilometers(from: here, to: coords)
                    guard d <= km else { continue }
                    if let held = found, (held.km, held.spot.spotId) <= (d, spot.spotId) { continue }
                    found = (spot, d)
                }
            }
        }
        return found
    }
}

/// 誘いから投稿できた・「出さない」を選んだ観光スポット（端末の中だけ・人ごと）。**同じ観光スポットを何度も誘わない**。
/// 2026-11-29 判断: 札を押しただけでは付けない——投稿の画面が開かなかった・投稿をやめたときは、また誘ってよい
final class FirstPhotoInviteMemory {
    /// 覚えておく数の上限（古いものから忘れる）
    static let limit = 300

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(_ userId: String) -> String { "firstPhotoInvite.v1.\(userId)" }

    func declined(for userId: String?) -> Set<String> {
        Set(list(for: userId))
    }

    /// 出さない印を付ける（誘いから投稿できた・「出さない」を選んだ）
    func decline(_ spotId: String, for userId: String?) {
        guard let userId else { return }
        var ids = list(for: userId).filter { $0 != spotId }
        ids.append(spotId)
        if ids.count > Self.limit { ids.removeFirst(ids.count - Self.limit) }
        defaults.set(ids, forKey: Self.key(userId))
    }

    func removeAll(for userId: String) {
        defaults.removeObject(forKey: Self.key(userId))
    }

    private func list(for userId: String?) -> [String] {
        guard let userId else { return [] }
        return defaults.stringArray(forKey: Self.key(userId)) ?? []
    }
}
