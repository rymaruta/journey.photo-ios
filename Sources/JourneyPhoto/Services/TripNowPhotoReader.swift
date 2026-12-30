import Foundation
import ImageIO
import Photos

/// 「旅のいま」のために、今日この端末のカメラで撮った写真の日時と位置を読む（決まりは `TripNowPhotos`）。
///
/// **許可が無ければ読まない**（ここで許可を尋ねない）。読んだ物は端末の中だけで使い、どこにも送らず、残さない。
/// 写真の中身を開くのは、場所の近くで撮った数枚の機材の欄を見るときだけ。iCloud からは落とさない。
///
/// ライブラリに入った日時（`addedDate`）は iOS 26 から。それより前の端末では受け取った写真と見分けられないので、何も付けない
enum TripNowPhotoReader {

    /// 1つの場所で機材を確かめる枚数
    private static let checksPerStop = 5
    /// 今日の写真を見る枚数（新しい順）
    private static let limit = 1000

    /// `wanted` の場所のうち、今日の写真がある所と、そこで最初に撮った時刻
    @MainActor
    static func arrivals(_ stops: [TripNow.Stop], wanted: Set<String>, ymd: String, now: Date = Date()) async -> [String: Date] {
        guard !wanted.isEmpty, TripPlanText.ymd(pickedIn: .current, now) == ymd else { return [:] }
        // UI テストの見本では、端末の写真を読まない
        if TripPlanFixture.isOn { return TripPlanFixture.photoArrivals(stops, now: now) }
        guard PhotoLibrary.canRead(PhotoLibrary.status) else { return [:] }
        let system = TrunkSpinDiskCache.systemVersion
        let start = Calendar.current.startOfDay(for: now)
        let near = await OffMain.run {
            TripNowPhotos.shotsByStop(shots(from: start, to: now), stops).filter { wanted.contains($0.key) }
        }
        var out: [String: Date] = [:]
        for (key, shots) in near {
            for shot in shots.prefix(checksPerStop) {
                guard !Task.isCancelled else { return [:] }
                if await isThisCamera(shot.id, system: system) {
                    out[key] = shot.at
                    break
                }
            }
        }
        return out
    }

    /// 撮ってすぐ入った、位置のある今日の写真
    private nonisolated static func shots(from start: Date, to now: Date) -> [TripNowPhotos.Shot] {
        guard #available(iOS 26.0, *) else { return [] }
        let options = PHFetchOptions()
        options.fetchLimit = limit
        #if canImport(Darwin)
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", start as NSDate, now as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        #endif
        let result = PHAsset.fetchAssets(with: .image, options: options)
        return (0..<result.count).compactMap { index in
            let asset = result.object(at: index)
            guard let taken = asset.creationDate, taken >= start, taken <= now,
                  let coords = PhotoLibrary.position(of: asset),
                  let error = asset.location?.horizontalAccuracy, TripNowPhotos.isPrecise(error),
                  TripNowPhotos.isSavedOnCapture(taken: taken, added: asset.addedDate) else { return nil }
            return TripNowPhotos.Shot(id: asset.localIdentifier, coords: coords, at: taken)
        }
    }

    private nonisolated static func isThisCamera(_ id: String, system: String) async -> Bool {
        guard let data = await PhotoLibrary.imageData(for: id, onDeviceOriginal: true) else { return false }
        return await OffMain.run { isThisCamera(data, system: system) }
    }

    /// 写真の中身の機材の欄だけを読む（絵は開かない）
    nonisolated static func isThisCamera(_ data: Data, system: String) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] else { return false }
        return TripNowPhotos.isThisCamera(make: tiff[kCGImagePropertyTIFFMake] as? String,
                                          software: tiff[kCGImagePropertyTIFFSoftware] as? String, system: system)
    }
}
