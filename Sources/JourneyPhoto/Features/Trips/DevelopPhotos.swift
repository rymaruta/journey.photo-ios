import SwiftUI

/// 旅の下書きで選んだ写真を読み、整える（**「旅の写真からまとめて」の選ぶ画面と同じ手順**・`LibraryTripPickView.load`）。
/// 読めた写真から1枚ずつ縮め、EXIF と GPS を落とす（撮影日と約1kmに丸めた座標は残す）。原本は持ち続けない
enum DevelopPhotos {

    /// 選んだ写真を読んで整え、今の投稿の画面に並べて開く（見直しの画面が閉じきってから呼ぶ）。
    /// 公開範囲は `DevelopTrips.startsPublic`（2026-12-21 から公開で始める）。題と公開範囲は投稿の画面で決める
    @MainActor
    static func openUploadScreen(ids: [String], trip: LibraryTrip, published: Bool = DevelopTrips.startsPublic) {
        Task {
            let loaded = await prepare(ids: ids, trip: trip)
            guard !loaded.photos.isEmpty else { return }
            TabRouter.shared.openDevelopUpload(loaded.photos, published: published)
        }
    }

    static func prepare(ids: [String], trip: LibraryTrip) async -> (photos: [ImagePreparer.Prepared], failed: Int) {
        let byId = Dictionary(trip.shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let zone = trip.timeZone
        var photos: [ImagePreparer.Prepared] = []
        var failed = 0
        for id in ids {
            if Task.isCancelled { break }
            guard let shot = byId[id], let data = await imageData(for: id) else {
                failed += 1
                continue
            }
            let prepared = try? await Task.detached(priority: .userInitiated) {
                ImagePreparer.fillingTakenDate(
                    try ImagePreparer.prepare(data: data, fileName: "photo", withThumbnail: true),
                    takenAt: shot.date, timeZone: zone)
            }.value
            if let prepared { photos.append(prepared) } else { failed += 1 }
        }
        return (photos, failed)
    }

    /// 端末の写真の本体。画面写真の試験の見本の旅は同梱の絵（`DevelopPreview.sampleData`・ふだんは見本の id が無いので通らない）。
    /// 今日の写真からストーリーを作る道（`StoryComposerSeed.Photos.library`）も使う
    static func imageData(for id: String) async -> Data? {
        if let sample = DevelopPreview.sampleData(for: id) { return sample }
        return await PhotoLibrary.imageData(for: id)
    }
}
