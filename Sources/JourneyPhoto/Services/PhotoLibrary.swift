import Foundation
import SwiftUI
import UIKit
import Photos
import PhotosUI
import CoreLocation

/// 端末の写真ライブラリ（PhotoKit）を読む口。「旅の写真からまとめて」で使う。
///
/// **写真はどこにも送らない。** 旅を探すのは端末の中だけ（`LibraryTrips`）。
/// 外へ出るのは、地名を引くためのおおよその位置（約1km・Apple の地図）だけで、
/// 本体は本人が選んで「旅の記録に入れる」を押した写真だけを読む。
///
/// 普段の投稿の写真選び（`PhotosPicker`）は許可が要らない。こちらはライブラリを
/// 自分で見て回るので許可が要る——**一部だけの許可（`.limited`）でも動かす**
/// （許された写真の中から探すだけ）。
enum PhotoLibrary {

    /// 遡る年数。全部を見ると数万枚になり、古い旅はもう投稿したか忘れている
    static let lookbackYears = 3

    static var status: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    /// 許可の段（画面の外の決まりの形）
    static var access: StoryCameraRules.LibraryAccess { StoryCameraRules.libraryAccess(status) }

    /// 許可を尋ねる（まだ決まっていないときだけダイアログが出る）
    static func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// あとで本体を読める写真の id（`imageData` が読める）。全部の許可なら全部、一部だけの許可なら
    /// `fetchAssets` で見つかる分（許した写真）だけ、許可が無ければ空。
    /// 投稿の下書きに残す読めなかった写真を、読み直せる分だけに絞るのに使う（札 #793・2026-12-06）
    static func reachableIds(_ ids: [String]) -> [String] {
        guard !ids.isEmpty else { return [] }
        if status == .authorized { return ids }
        guard status == .limited else { return [] }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        let present = Set((0..<found.count).map { found.object(at: $0).localIdentifier })
        return ids.filter(present.contains)
    }

    /// 写真の寸法（画素・鍵は id）。開いた端末の一冊で、縦長の2枚を横に並べるかを決める（札 #859・`TripBookReading.item(width:height:)`）。
    /// 端末に覚える要約（`DeviceTrips.Index`）には寸法を持たせない（5万枚で要約が膨らむ）。一冊を開いたときに、その旅の分だけ引く。
    /// **画面の処理（MainActor）の外で**引く。見つからない写真は入らない
    static func sizes(for ids: [String]) async -> [String: TripBookReading.PixelSize] {
        guard !ids.isEmpty else { return [:] }
        return await Task.detached(priority: .userInitiated) {
            let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var sizes: [String: TripBookReading.PixelSize] = [:]
            for index in 0..<found.count {
                let asset = found.object(at: index)
                sizes[asset.localIdentifier] = TripBookReading.PixelSize(width: asset.pixelWidth, height: asset.pixelHeight)
            }
            return sizes
        }.value
    }

    /// 読める段か。**一部だけの許可も読める**
    static func canRead(_ status: PHAuthorizationStatus) -> Bool {
        status == .authorized || status == .limited
    }

    /// 一部だけ許可した人が、許可する写真を選び足す画面を出す（閉じるまで待つ）。
    /// 起動ごとの iOS の案内は止めている（Info.plist の
    /// `PHPhotoLibraryPreventAutomaticLimitedAccessAlert`）ので、選び足す口はここだけ
    /// - Returns: 選び足す画面を出せたか。**出せなかったら false**（呼び手は探し直さない）
    @MainActor
    static func presentLimitedPicker() async -> Bool {
        guard let top = topController() else { return false }
        _ = await PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
        return true
    }

    /// いちばん上に出ている画面（全画面の流れの上に出す）
    @MainActor
    private static func topController() -> UIViewController? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                var top = window.rootViewController
                while let next = top?.presentedViewController { top = next }
                return top
            }
        }
        return nil
    }

    /// 直近 `lookbackYears` 年の画像を、新しい順に `LibraryShot` へ写す。
    /// **重いので画面の処理（MainActor）の外で**——数万枚を1枚ずつ見る
    static func shots(now: Date = Date()) async -> [LibraryShot] {
        await Task.detached(priority: .userInitiated) {
            fetchShots(now: now)
        }.value
    }

    private static func fetchShots(now: Date) -> [LibraryShot] {
        let since = Calendar(identifier: .gregorian).date(byAdding: .year, value: -lookbackYears, to: now) ?? now
        let options = PHFetchOptions()
        // 絞り込みと並べ替えは PhotoKit に任せる。Linux の Foundation では
        // キー文字列の並べ替えが作れないので、模型の型検査からは外す
        // （下の `since` の見張りは両方で効く）
        #if canImport(Darwin)
        options.predicate = NSPredicate(format: "creationDate >= %@", since as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        #endif
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var shots: [LibraryShot] = []
        shots.reserveCapacity(result.count)
        for index in 0..<result.count {
            let asset = result.object(at: index)
            // **スクリーンショットは旅に入れない。** 旅先で見た地図や予約の画面は旅の写真ではなく、
            // 位置の無い写真として期間に紛れ込む
            if asset.mediaSubtypes.contains(.photoScreenshot) { continue }
            // 撮影日時の無い写真は旅に並べられない
            guard let date = asset.creationDate, date >= since else { continue }
            let coordinate = asset.location?.coordinate
            shots.append(LibraryShot(id: asset.localIdentifier, date: date,
                                     lat: coordinate?.latitude, lng: coordinate?.longitude))
        }
        return shots
    }

    /// `date` に居た所を、位置のある写真から決める（前後90分、または同じ日の前と後ろが同じ所。`PhotoPlaceHints.placeAt`）。
    /// 位置の無い写真（位置を記録しないカメラの写真など）の撮影地の候補を探すのに使う（2026-12-14）。
    ///
    /// **許可が無ければ読まない**（ここで許可を尋ねない）。読むのは撮影日時と位置だけで、画像は読まない。
    /// 位置は**端末の中だけ**で使う（サーバーへは送らない。Apple の地図に渡すのは呼び手が約1kmに丸めた位置）。
    /// 重くしない: 前後3時間の写真だけを PhotoKit に絞らせる。画面の処理（MainActor）の外で読む
    static func coords(takenNear date: Date) async -> PhotoPlaceHints.Stay? {
        guard canRead(status) else { return nil }
        return await Task.detached(priority: .utility) {
            let shots = located(around: date, window: PhotoPlaceHints.stayWindow)
            return PhotoPlaceHints.placeAt(date, among: shots.compactMap { shot in shot.coords.map { (shot.date, $0) } })
        }.value
    }

    /// `date` の前後24時間に撮った、位置のある写真（その日に居た所を札に並べる・`PhotoPlaceHints.dayPlaces`）。
    /// 決まりは `coords(takenNear:)` と同じ。何百枚撮った日でも離れた時刻の所が落ちないよう、枚数では切らない
    static func shots(onDayOf date: Date) async -> [LibraryShot] {
        guard canRead(status) else { return [] }
        return await Task.detached(priority: .utility) { located(around: date, window: PhotoPlaceHints.dayWindow) }.value
    }

    /// `date` の前後 `window` 秒の、位置のある写真。**画面の処理（MainActor）の外で**呼ぶ
    private static func located(around date: Date, window: TimeInterval) -> [LibraryShot] {
        let options = PHFetchOptions()
        #if canImport(Darwin)
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                        date.addingTimeInterval(-window) as NSDate,
                                        date.addingTimeInterval(window) as NSDate)
        #endif
        let result = PHAsset.fetchAssets(with: .image, options: options)
        return (0..<result.count).compactMap { index in
            let asset = result.object(at: index)
            guard let taken = asset.creationDate, let coords = position(of: asset) else { return nil }
            return LibraryShot(id: asset.localIdentifier, date: taken, lat: coords.lat, lng: coords.lng)
        }
    }

    /// `date` の前後24時間に撮った写真の位置と時刻（2026-12-26・AI の答えの並べ直し）。決まりは `coords(takenNear:)` と同じ
    /// （許可が無ければ読まない、位置だけ、端末の中だけ、画面の処理の外）。
    /// 重くしない: 前と後ろの、時刻の近い方から100枚ずつまで
    static func sightings(onDayOf date: Date) async -> [PhotoPlaceHints.Sighting] {
        guard canRead(status) else { return [] }
        return await Task.detached(priority: .utility) {
            [true, false].flatMap { isBefore -> [PhotoPlaceHints.Sighting] in
                let options = PHFetchOptions()
                options.fetchLimit = 100
                #if canImport(Darwin)
                options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: !isBefore)]
                let end = date.addingTimeInterval(isBefore ? -PhotoPlaceHints.dayWindow : PhotoPlaceHints.dayWindow)
                options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                                min(date, end) as NSDate, max(date, end) as NSDate)
                #endif
                let result = PHAsset.fetchAssets(with: .image, options: options)
                return (0..<result.count).compactMap { index in
                    let asset = result.object(at: index)
                    return position(of: asset).map { PhotoPlaceHints.Sighting(coords: $0, at: asset.creationDate) }
                }
            }
        }.value
    }

    /// 1枚の位置を待つ上限（秒）。写真ライブラリが返さなくても、写真を並べるのを止めない
    static let locationLimit: Double = 3

    /// 写真アプリに付いている、その写真自身の位置（カメラの写真に、メーカーのアプリや写真アプリで付けた位置）。
    /// ファイルに位置の無い写真に使う（`DevelopPhotos.located`）。決まりは `coords(takenNear:)` と同じ
    /// （許可が無ければ読まない、位置だけ、画面の処理の外）
    static func location(for id: String) async -> Photo.Coords? {
        guard canRead(status) else { return nil }
        return await AsyncTimeout.firstWithin(seconds: locationLimit) {
            await Task.detached(priority: .userInitiated) {
                PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject.flatMap(position)
            }.value
        }
    }

    /// 撮った場所と言える位置。スクリーンショットの位置は撮った場所ではない（地図や予約の画面）
    static func position(of asset: PHAsset) -> Photo.Coords? {
        guard !asset.mediaSubtypes.contains(.photoScreenshot), let coordinate = asset.location?.coordinate,
              !(coordinate.latitude == 0 && coordinate.longitude == 0) else { return nil }
        return Photo.Coords(lat: coordinate.latitude, lng: coordinate.longitude)
    }

    /// 写真の本体（元のファイルの中身）。**iCloud にしか無い写真も落とす。**
    /// 落とせなかった（通信が無い・消された）ときは nil
    ///
    /// - Parameter onDownload: iCloud から落とし始めたときに呼ぶ（PhotoKit の進み具合の口から・別の糸。何度か呼ばれる）。
    ///   投稿の画面が「iCloud から写真を読み込んでいます」と遅い理由を出すのに使う（2026-12-01）
    /// - Parameter onDeviceOriginal: 端末に在る、直す前の元のファイルだけを読む（iCloud からは落とさない・`TripNowPhotoReader`）
    static func imageData(for id: String, onDeviceOriginal: Bool = false,
                          onDownload: (@Sendable () -> Void)? = nil) async -> Data? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
            return nil
        }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = !onDeviceOriginal
        // 1回だけ呼ばれる形（`.opportunistic` は粗い版と本番で2回呼ばれる）
        options.deliveryMode = .highQualityFormat
        options.version = onDeviceOriginal ? .original : .current
        if let onDownload {
            options.progressHandler = { _, _, _, _ in onDownload() }
        }
        // **取り消せるようにする**（「やめる」・画面を離れた）。iCloud から落とす読み込みには
        // 時間の上限が無いので、取り消しで PhotoKit の要求も止める。
        // 続きは箱が**一度だけ**再開する——取り消しの口からも nil で再開するので、PhotoKit が
        // 結果の口を呼ばなくても仕事が残らない（結果の口があとで呼ばれても二度目は捨てる）
        let manager = PHImageManager.default()
        let request = ImageRequestBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard request.begin(continuation) else { return }
                let id = manager.requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                    request.finish(data)
                }
                if request.set(id) { manager.cancelImageRequest(id) }
            }
        } onCancel: {
            if let id = request.cancel() { manager.cancelImageRequest(id) }
        }
    }

    /// 要求の続き・番号・「取り消された」印を、取り消しの口（別の糸で走る）と分け合う箱。
    /// **続きは一度だけ再開する**
    private final class ImageRequestBox: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Data?, Never>?
        private var id: PHImageRequestID?
        private var cancelled = false

        /// 続きを預ける。**もう取り消されていたら nil で再開して false**（要求は出さない）
        func begin(_ continuation: CheckedContinuation<Data?, Never>) -> Bool {
            lock.lock()
            if cancelled {
                lock.unlock()
                continuation.resume(returning: nil)
                return false
            }
            self.continuation = continuation
            lock.unlock()
            return true
        }

        /// 番号を控える。**もう取り消されていたら true**（呼び手がすぐ止める）
        func set(_ id: PHImageRequestID) -> Bool {
            lock.lock(); defer { lock.unlock() }
            self.id = id
            return cancelled
        }

        /// 結果で再開する（二度目以降は捨てる）
        func finish(_ data: Data?) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: data)
        }

        /// 取り消す。待っている続きは nil で再開し、番号が分かっていればそれを返す
        func cancel() -> PHImageRequestID? {
            lock.lock()
            cancelled = true
            let waiting = continuation
            continuation = nil
            let known = id
            lock.unlock()
            waiting?.resume(returning: nil)
            return known
        }
    }

    /// 地名（市区町村、無ければ都道府県）と、その土地の時間帯。地名は旅の名前と日ごとの見出しに、
    /// 時間帯は旅の日を撮った土地の暦で切るのに使う（`LibraryTrips.recut`・2026-10-07）。
    ///
    /// **座標は約1km に丸めてから渡す**（`LibraryTrips.roundedForLookup`）——Apple の地図に
    /// 細かい位置を渡さない。引けなければどちらも nil（画面は日付だけを出す）。
    /// **1回の問い合わせで両方を取る**（短い間に何度も呼ぶと断られる）
    static func place(near coords: Photo.Coords) async -> (name: String?, timeZone: TimeZone?) {
        let rounded = LibraryTrips.roundedForLookup(coords)
        let location = CLLocation(latitude: rounded.lat, longitude: rounded.lng)
        guard let marks = try? await CLGeocoder().reverseGeocodeLocation(location),
              let mark = marks.first else { return (nil, nil) }
        let name = [mark.locality, mark.administrativeArea]
            .compactMap { $0 }
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return (name, mark.timeZone)
    }
}

/// 写真ライブラリの許可を、画面の外の決まり（`StoryCameraRules.LibraryAccess`）の形に直す
extension StoryCameraRules {
    static func libraryAccess(_ status: PHAuthorizationStatus) -> LibraryAccess {
        switch status {
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }
}

/// 写真ライブラリのサムネイル。**1つの管理役を使い回す**（`PHCachingImageManager` は
/// 作るたびに縮小の控えが空になる）
@MainActor
final class LibraryThumbnails {

    static let shared = LibraryThumbnails()

    private let manager = PHCachingImageManager()
    /// id から引いた写真（毎回引き直さない）
    private var assets: [String: PHAsset] = [:]

    /// `pixels` は一辺のピクセル数。`allowsNetwork` が偽なら、iCloud にしか無い写真は落とさない（端末に在る分だけ・
    /// 本棚の背の細い絵。落とすのは開くときの表紙だけ・2026-12-09）
    func image(for id: String, pixels: CGFloat, allowsNetwork: Bool = true) async -> UIImage? {
        guard let asset = asset(for: id) else { return nil }
        let options = PHImageRequestOptions()
        // 1回だけ呼ばれる形。iCloud にしか無い写真も縮小を落とす（`allowsNetwork` のとき）
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = allowsNetwork
        let size = CGSize(width: pixels, height: pixels)
        return await withCheckedContinuation { continuation in
            manager.requestImage(for: asset, targetSize: size, contentMode: .aspectFill,
                                 options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    /// 写真の縦横比（幅 ÷ 高さ）。引いた写真の控えから読むので、2回目からは引き直さない。読めなければ nil
    func aspectRatio(for id: String) -> Double? {
        guard let asset = asset(for: id), asset.pixelWidth > 0, asset.pixelHeight > 0 else { return nil }
        return Double(asset.pixelWidth) / Double(asset.pixelHeight)
    }

    private func asset(for id: String) -> PHAsset? {
        if let known = assets[id] { return known }
        let found = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        assets[id] = found
        return found
    }
}

/// 写真ライブラリの1枚のサムネイル。読めるまでは面の色。**大きさは置く側が決める**
/// （`side` は読み込む縮小の一辺・pt）
struct LibraryThumbView: View {

    let id: String
    let side: CGFloat
    /// `.fit` は切らずに全体を見せる（絵が出たら、余りは黒）
    var contentMode: ContentMode = .fill
    /// 写真を読めなかったとき（消した写真、許可が無い）。置く側が別の絵に替える
    var onMissing: (() -> Void)?
    @State private var image: UIImage?

    var body: some View {
        (image != nil && contentMode == .fit ? WebTheme.background : WebTheme.surface)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                }
            }
            .clipped()
            .task(id: id) {
                // 画面の倍率は3倍で見積もる（2倍の機種では少し大きく取るだけ）
                image = await LibraryThumbnails.shared.image(for: id, pixels: side * 3)
                if image == nil, !Task.isCancelled { onMissing?() }
            }
    }
}
