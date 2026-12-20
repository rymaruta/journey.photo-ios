import Foundation

/// 写真の詳細の「〇〇さんの写真」（2026-12-19 板「最高の案」の案1・40b）。
///
/// 好きな写真に出会ったとき、同じ人のほかの写真を作者の行のすぐ下に4枚並べ、
/// 「すべて見る ›」でその人のページへ、作者の行のフォローへつなぐ。
///
/// - **拾うのは読み込み済みの公開写真だけ**（`PublicGalleryService.fetchPhotos` の控え）。
///   人のページ（`UserProfileView`）と同じ絞り方（`userId ?? uploadedBy`）で、新しい口は使わない
/// - **上に出ている写真は入れない。** 開いた1枚と、上で送れる束（`PhotoGroups.siblings`）。
///   「この近くで撮られた写真」（`NearbyPhotos.around`）と同じ数え方
/// - **自分の写真では出さない**（自分のほかの写真はマイページにある）。0枚なら節ごと出さない
/// - 下の1行の枚数は**この人の公開写真の全部**（上の写真も含む）。人のページの「投稿」の数と同じ数え方
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる
enum AuthorMorePhotos {

    /// 並べる枚数（板 40b: 4列の1段）
    static let limit = 4

    struct Shelf: Equatable {
        /// 並べる写真（最大 `limit` 枚）
        let photos: [Photo]
        /// この人の公開写真の枚数（上に出ている写真も含む）
        let total: Int
        /// 撮影地の文字から読めた都道府県（多い順・同じ数なら先に出た順）
        let prefectures: [String]
        /// 県の読めた写真の枚数（`total` より少なければ、ほかの所でも撮っている）
        let placedCount: Int

        static let empty = Shelf(photos: [], total: 0, prefectures: [], placedCount: 0)

        /// ブロック・通報のあと、手元の並びだけを絞り直す（通信しない）。落とした分は枚数からも引く。
        /// 全部落ちたら節ごと出さない
        func keeping(_ kept: [Photo]) -> Shelf {
            let ids = Set(kept.map(\.id))
            let left = photos.filter { ids.contains($0.id) }
            guard !left.isEmpty else { return .empty }
            let removed = photos.count - left.count
            return Shelf(photos: left, total: max(total - removed, left.count), prefectures: prefectures,
                         placedCount: min(placedCount, max(total - removed, left.count)))
        }
    }

    /// その人のほかの写真を拾う。
    /// - Parameters:
    ///   - photo: 開いている1枚
    ///   - all: 公開写真（見せない写真は呼び元で落としてから渡す・`ModerationStore.visible`）
    ///   - context: 開いた一覧（上の束を数える・`PhotoGroups.siblings`）
    ///   - isMine: 自分の写真か（`PhotoOwnership.isMine`）
    static func shelf(for photo: Photo, in all: [Photo], context: [Photo] = [], isMine: Bool) -> Shelf {
        guard !isMine, let owner = ownerId(of: photo) else { return .empty }
        let theirs = all.filter { ownerId(of: $0) == owner }
        var seen = Set(PhotoGroups.siblings(of: photo, in: context).map(\.id))
        seen.insert(photo.id)
        var picked: [Photo] = []
        for item in theirs where seen.insert(item.id).inserted {
            picked.append(item)
            if picked.count >= limit { break }
        }
        guard !picked.isEmpty else { return .empty }
        // 開いた1枚が公開一覧に無い（下書き・控えが古い）回も、上に出ているので数に入れる
        let total = theirs.contains { $0.id == photo.id } ? theirs.count : theirs.count + 1
        let placed = theirs.filter { RegionList.prefecture(inText: $0.location) != nil }.count
        return Shelf(photos: picked, total: total, prefectures: prefectures(of: theirs), placedCount: placed)
    }

    /// 写真の持ち主（人のページと同じ・`userId ?? uploadedBy`）
    static func ownerId(of photo: Photo) -> String? {
        let id = (photo.userId ?? photo.uploadedBy)?.trimmingCharacters(in: .whitespaces)
        return id?.isEmpty == false ? id : nil
    }

    /// 撮影地の文字に**正式名で**書かれた都道府県（`RegionList.prefecture(inText:)`）を多い順に。
    /// 「京都」だけの文字は東京都と区別できないので数えない（言えないことは言わない）
    static func prefectures(of photos: [Photo]) -> [String] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for photo in photos {
            guard let name = RegionList.prefecture(inText: photo.location) else { continue }
            if counts[name] == nil { order.append(name) }
            counts[name, default: 0] += 1
        }
        return order.enumerated()
            .sorted { (counts[$0.element] ?? 0, -$0.offset) > (counts[$1.element] ?? 0, -$1.offset) }
            .map(\.element)
    }

    /// 見出し（板 40b:「ka_trip さんの写真」）
    static func heading(name: String) -> String {
        L("\(name) さんの写真", "More from \(name)")
    }

    /// 格子の下の1行（板 40b:「香川県、愛媛県などで 42枚」）。
    ///
    /// 県は2つまで。**ほかにも撮った所がある**（3県目がある・県の読めない写真がある）ときだけ「など」。
    /// 県が1つも読めなければ枚数だけ（「42枚」）
    static func caption(_ shelf: Shelf) -> String {
        // 英語は1枚のときを分ける（`EnglishPluralTests`。上の写真と並べた写真で2枚以上になるが、数え方に頼らない）
        let count = L("\(shelf.total)枚", shelf.total == 1 ? "1 photo" : "\(shelf.total) photos")
        let shown = Array(shelf.prefectures.prefix(2))
        guard !shown.isEmpty else { return count }
        let more = shelf.prefectures.count > shown.count || shelf.placedCount < shelf.total
        let places = shown.joined(separator: L("、", ", "))
        return more
            ? L("\(places)などで \(count)", "\(count) in \(places) and more")
            : L("\(places)で \(count)", "\(count) in \(places)")
    }
}
