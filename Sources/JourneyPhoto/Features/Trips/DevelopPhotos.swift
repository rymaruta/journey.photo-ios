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

    /// 写真アプリに付いた位置を読む口（`PhotoLibrary.location`。試験は差し替える）
    typealias Locate = @Sendable (String) async -> Photo.Coords?

    /// ファイルに位置が無ければ、写真アプリに付いた、その写真の位置を入れる。
    /// 🔴 旅の写真で、旅を作ったときに位置の無かった写真には入れない（家の近くかを見ていないので、`nearHomeIds` で外せない）
    static func located(_ made: ImagePreparer.Prepared, id: String, trip: LibraryTrip?,
                        locate: Locate) async -> ImagePreparer.Prepared {
        guard made.coords == nil else { return made }
        if let shot = trip?.shots.first(where: { $0.id == id }), shot.coords == nil { return made }
        return ImagePreparer.fillingLocation(made, from: await locate(id))
    }

    /// 読んだ旅の写真1枚を整える（縮小、EXIF と GPS を落とす、撮影日と位置を補う、旅の側の決まり）。整えられなければ nil。
    /// 撮影日時の無い写真には、写真アプリの撮った時刻を旅の時間帯で付ける（一冊から落ちない）
    /// - Parameter attaches: 「地図に位置を載せる」。オフなら写真アプリの位置を読まない
    /// - Parameters locate, prepare: 試験は差し替える
    static func make(_ data: Data, shot: LibraryShot, trip: LibraryTrip, place: TripShotPlace? = nil,
                     attaches: Bool = UploadLocationPreference().attachesLocation(userId: AIServerConsent.currentUserId),
                     locate: Locate = { await PhotoLibrary.location(for: $0) },
                     prepare: (@Sendable (Data) throws -> ImagePreparer.Prepared)? = nil) async -> ImagePreparer.Prepared? {
        let zone = trip.timeZone
        guard let dated = try? await Task.detached(priority: .userInitiated, operation: {
            let made = try prepare?(data) ?? ImagePreparer.prepare(data: data, fileName: "photo", withThumbnail: true)
            return ImagePreparer.fillingTakenDate(made, takenAt: shot.date, timeZone: zone)
        }).value else { return nil }
        let made = attaches ? await located(dated, id: shot.id, trip: trip, locate: locate) : dated
        return settled(made, id: shot.id, trip: trip, place: place)
    }

    static func prepare(ids: [String], trip: LibraryTrip, places: [String: TripShotPlace] = [:]) async -> (photos: [ImagePreparer.Prepared], failed: Int) {
        let byId = Dictionary(trip.shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var photos: [ImagePreparer.Prepared] = []
        var failed = 0
        for id in ids {
            if Task.isCancelled { break }
            guard let shot = byId[id],
                  let data = await AsyncTimeout.firstWithin(seconds: loadTimeout, { await imageData(for: id) }) else {
                failed += 1
                continue
            }
            if let made = await make(data, shot: shot, trip: trip, place: places[id]) { photos.append(made) } else { failed += 1 }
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
