import SwiftUI

/// 旅の下書きで選んだ写真を読み、整える（**「旅の写真からまとめて」の選ぶ画面と同じ手順**・`LibraryTripPickView.load`）。
/// 読めた写真から1枚ずつ縮め、EXIF と GPS を落とす（撮影日と約1kmに丸めた座標は残す）。原本は持ち続けない
enum DevelopPhotos {

    /// 選んだ写真を読んで整え、今の投稿の画面に並べて開く（見直しの画面が閉じきってから呼ぶ）。
    /// 公開範囲は `DevelopTrips.startsPublic`（2026-12-21 から公開で始める）。題と公開範囲は投稿の画面で決める
    ///
    /// 1枚も読めなければ（iCloud にある写真を圏外で読んだ回など）投稿の画面は開かず、知らせと「もう一度」を出す（2026-12-22。
    /// 前は押しても何も起きず、ホームの札だけが消えていた）。何枚か読めなければ、開いた投稿の画面で枚数を言う。
    /// `opened` は投稿の画面を開くときに1回だけ呼ぶ（ホームは、ここで初めて札を下ろす）。
    /// `loading` は読み始めに true、読めなかったときに false で呼ぶ（読む間、ホームの札をもう一度押させない）
    @MainActor
    static func openUploadScreen(ids: [String], trip: LibraryTrip, published: Bool = DevelopTrips.startsPublic,
                                 toasts: ToastCenter, loading: @escaping @MainActor (Bool) -> Void = { _ in },
                                 opened: @escaping @MainActor () -> Void = {}) {
        loading(true)
        Task {
            let loaded = await prepare(ids: ids, trip: trip)
            guard !loaded.photos.isEmpty else {
                loading(false)
                toasts.show(unreadable, kind: .failure, actionTitle: Labels.Common.retry) {
                    openUploadScreen(ids: ids, trip: trip, published: published, toasts: toasts, loading: loading,
                                     opened: opened)
                }
                return
            }
            opened()
            TabRouter.shared.openDevelopUpload(loaded.photos, published: published, notice: missingNotice(loaded.failed))
        }
    }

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

    static func prepare(ids: [String], trip: LibraryTrip) async -> (photos: [ImagePreparer.Prepared], failed: Int) {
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
