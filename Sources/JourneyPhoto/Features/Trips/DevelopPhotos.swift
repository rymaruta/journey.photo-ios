import SwiftUI

/// 端末の旅の写真を読み、整える（グループの「写真を足す」と、写真の無い観光スポットへの誘い。旅の投稿は `TripPoster`・**「旅の写真からまとめて」の選ぶ画面と同じ手順**・`LibraryTripPickView.load`）。
/// 読めた写真から1枚ずつ縮め、EXIF と GPS を落とす（撮影日と約1kmに丸めた座標は残す）。原本は持ち続けない
enum DevelopPhotos {

    static var unreadable: String {
        L("写真を読み込めませんでした。電波の届く所でもう一度お試しください",
          "Couldn't load your photos. Try again where you have a signal.")
    }

    /// 読めなかった枚数（無ければ nil）
    static func missingNotice(_ failed: Int) -> String? {
        guard failed > 0 else { return nil }
        return L("\(failed)枚は読み込めませんでした", "\(failed) photo(s) couldn't be loaded")
    }

    /// 1枚を読むのを待つ上限（秒）。iCloud から届かない1枚で、押したあと何も起きないままにしない（投稿の画面の読み込みと同じ60秒）
    static let loadTimeout: Double = 60

    /// 旅の側で分かっていることを入れる: 端末の写真の id と、見直しで決まった撮影地。家の近くの写真は撮った位置を外し、
    /// 観光スポットに当たっていれば、その名前と観光スポットの位置だけを付ける（旅の投稿の `TripPostPlan.settled` と同じ決まり）
    static func settled(_ made: ImagePreparer.Prepared, id: String, trip: LibraryTrip,
                        place: TripShotPlace? = nil) -> ImagePreparer.Prepared {
        var prepared = trip.nearHomeIds.contains(id) ? made.withoutLocation() : made
        prepared.libraryId = id
        prepared.place = place
        return prepared
    }

    static func prepare(ids: [String], trip: LibraryTrip, places: [String: TripShotPlace] = [:]) async -> (photos: [ImagePreparer.Prepared], failed: Int) {
        let byId = Dictionary(trip.shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let zone = trip.timeZone
        var photos: [ImagePreparer.Prepared] = []
        var failed = 0
        for id in ids {
            if Task.isCancelled { break }
            guard let shot = byId[id],
                  let data = await AsyncTimeout.firstWithin(seconds: loadTimeout, { await imageData(for: id) }) else {
                failed += 1
                continue
            }
            let prepared = try? await Task.detached(priority: .userInitiated) {
                ImagePreparer.fillingTakenDate(
                    try ImagePreparer.prepare(data: data, fileName: "photo", withThumbnail: true),
                    takenAt: shot.date, timeZone: zone)
            }.value
            if let prepared { photos.append(settled(prepared, id: id, trip: trip, place: places[id])) } else { failed += 1 }
        }
        return (photos, failed)
    }

    /// 写真の縦横比（切らずに並べる・見直しの画面）。画素の数を引くだけで、絵は読まない。画面の処理の外で引く
    static func ratios(for ids: [String]) async -> [String: Double] {
        let samples = ids.compactMap { id in DevelopPreview.image(for: id).map { (id, Double($0.size.width / $0.size.height)) } }
        if !samples.isEmpty { return Dictionary(samples, uniquingKeysWith: { a, _ in a }) }
        return await PhotoLibrary.sizes(for: ids).compactMapValues { size in
            size.width > 0 && size.height > 0 ? Double(size.width) / Double(size.height) : nil
        }
    }

    /// 端末の写真の本体。画面写真の試験の見本の旅は同梱の絵（`DevelopPreview.sampleData`・ふだんは見本の id が無いので通らない）。
    /// 今日の写真からストーリーを作る道（`StoryComposerSeed.Photos.library`）も使う
    static func imageData(for id: String) async -> Data? {
        if let sample = DevelopPreview.sampleData(for: id) { return sample }
        return await PhotoLibrary.imageData(for: id)
    }
}
