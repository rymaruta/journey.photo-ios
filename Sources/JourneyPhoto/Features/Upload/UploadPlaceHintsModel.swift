import Foundation
import SwiftUI

/// 投稿画面の撮影地の候補のうち、**写真の近くの場所**（寺、公園、店など）を探して持つ（2026-12-14）。
///
/// owner「exif情報から撮影地の候補出して欲しい。アップするのが忙しいと忘れたりして、これどこだっけなってなってしまう」。
/// 写真の位置（EXIF の GPS）から、Apple の地図で近くの場所を引き、近い順にチップへ出す（`UploadPlaceStatus.chips`）。
/// 位置の無い写真は、同じ投稿で同じ頃に撮った写真、無ければ端末の写真ライブラリで同じ頃に撮った写真の位置から探す
/// （`PhotoPlaceHints.center`）。
///
/// - 🔴 **Apple へ渡すのは約1kmに丸めた位置だけ**（`PhotoPlaceHints.requestCenter`）。丸める前の位置で並べ替えるのは端末の中
/// - 🔴 **「地図に位置を載せる」がオフなら探さない**（オフは「写真の位置を使わない」）
/// - 写真ライブラリを読むのは、もう許可がある（全部か一部）ときだけ。候補のためにダイアログは出さない
/// - サーバーは使わない（費用0円）。同じ丸めた位置は1回だけ引く
@MainActor
final class UploadPlaceHintsModel: ObservableObject {
    /// 丸めた位置（`PhotoPlaceHints.cacheKey`）ごとの近くの場所。引いて0件でも空の配列で覚える（引き直さない）。引けなかった回は入れない
    @Published private(set) var nearbyByKey: [String: [NearbyPlace]] = [:]
    /// 写真ライブラリで同じ頃に撮った写真の位置（位置の無い写真ごと）。見つからなかった写真は入れない
    @Published private(set) var libraryCoords: [UUID: PhotoPlaceHints.Stay] = [:]
    /// 近くの観光スポットを探す索引（まだ読んでいなければ nil。読めなければ空）
    @Published private(set) var spotIndex: [OfficialSpot]?
    /// 位置ごとの近くの観光スポット。画面は描くたびに写真ごとに聞くので、7,000行あまりを毎回たどらない
    /// （2026-12-23。何枚かを並べて開くと、写真の数×描く回数だけたどって画面が固まっていた）
    private var spotsByPosition: [Photo.Coords: [OfficialSpot]] = [:]

    private let findNearby: (Photo.Coords) async -> [NearbyPlace]?
    private let libraryCoordsNear: (Date) async -> PhotoPlaceHints.Stay?
    private let libraryOfDay: (Date) async -> [PhotoPlaceHints.Sighting]
    private let libraryShots: (Date) async -> [LibraryShot]
    private let home: () -> Photo.Coords?
    private let libraryAccess: () -> StoryCameraRules.LibraryAccess
    private let findSpots: (Photo.Coords, [OfficialSpot]) -> [OfficialSpot]
    /// ライブラリを引き終えた写真と、そのとき読めた広さ（`LibraryAccess.breadth`）。見つからなかった写真も入れる。
    /// 引き直すのは、見つからなかった写真で、許可が広がったときだけ
    private var libraryLooked: [UUID: Int] = [:]
    /// 前後24時間の写真の位置（写真ごと）と、読んだときの広さ
    private var dayShots: [UUID: (shots: [LibraryShot], breadth: Int)] = [:]

    init(findNearby: @escaping (Photo.Coords) async -> [NearbyPlace]? = { await NearbyPlaceFinder.places(around: $0) },
         libraryCoordsNear: @escaping (Date) async -> PhotoPlaceHints.Stay? = { await PhotoLibrary.coords(takenNear: $0) },
         libraryOfDay: @escaping (Date) async -> [PhotoPlaceHints.Sighting] = { await PhotoLibrary.sightings(onDayOf: $0) },
         libraryShots: @escaping (Date) async -> [LibraryShot] = { await PhotoLibrary.shots(onDayOf: $0) },
         home: @escaping () -> Photo.Coords? = { DeviceTripShelfStore.shared.home?.spot },
         libraryAccess: @escaping () -> StoryCameraRules.LibraryAccess = { PhotoLibrary.access },
         findSpots: @escaping (Photo.Coords, [OfficialSpot]) -> [OfficialSpot] = {
             PlaceSpotSuggestions.suggestions(query: "", near: $0, index: $1)
         }) {
        self.findNearby = findNearby
        self.libraryCoordsNear = libraryCoordsNear
        self.libraryOfDay = libraryOfDay
        self.libraryShots = libraryShots
        self.home = home
        self.libraryAccess = libraryAccess
        self.findSpots = findSpots
    }

    /// 観光スポットの索引を入れる
    func useSpots(_ index: [OfficialSpot]) {
        spotsByPosition = [:]
        spotIndex = index
    }

    /// その位置の近くの観光スポット（近い順）。同じ位置は1回だけ探す。索引を読む前は空
    func nearSpots(around coords: Photo.Coords) -> [OfficialSpot] {
        guard let spotIndex else { return [] }
        if let known = spotsByPosition[coords] { return known }
        let found = findSpots(coords, spotIndex)
        spotsByPosition[coords] = found
        return found
    }

    /// 投稿の写真1枚ぶんの手がかり
    static func shot(_ item: PendingPhoto) -> PhotoPlaceHints.Shot {
        PhotoPlaceHints.Shot(id: item.id, coords: item.prepared.coords, hint: item.prepared.placeHint, photoId: item.libraryId)
    }

    /// その写真の候補を探す位置
    func center(for item: PendingPhoto, in items: [PendingPhoto], attaches: Bool) -> PhotoPlaceHints.Center? {
        PhotoPlaceHints.center(for: Self.shot(item), in: items.map(Self.shot), library: libraryCoords[item.id],
                               attaches: attaches)
    }

    /// 同じ日に居た所（同じ投稿の写真と、写真ライブラリの写真の位置）。並べ直しにだけ使い、AI にも地図にも渡さない。
    /// ライブラリは、もう許可があるときだけ読み、長くは待たない
    func whereabouts(for item: PendingPhoto, in items: [PendingPhoto]) async -> [PhotoPlaceHints.Sighting] {
        let shot = Self.shot(item)
        let post = PhotoPlaceHints.whereabouts(of: shot, in: items.map(Self.shot))
        guard libraryAccess().breadth > 0, let takenAt = shot.hint?.takenAt else { return post }
        return post + (await AsyncTimeout.firstWithin(seconds: Self.dayLimit) { [libraryOfDay] in await libraryOfDay(takenAt) } ?? [])
    }

    /// 同じ日の写真の位置を待つ上限（秒）
    static let dayLimit: Double = 2

    /// その日に居た、ほかの所（`PhotoPlaceHints.dayPlaces`）。同じ頃の写真の位置（`center`）が決まってから呼ぶ。
    /// ライブラリは、もう許可があるときだけ、写真ごとに1回読む（許可が広がったら読み直す）
    func dayPlaces(for item: PendingPhoto, in items: [PendingPhoto]) async -> [PhotoPlaceHints.DayPlace] {
        let shot = Self.shot(item), breadth = libraryAccess().breadth
        if breadth > dayShots[item.id]?.breadth ?? 0, let takenAt = shot.hint?.takenAt {
            let found = await libraryShots(takenAt)
            if Task.isCancelled { return [] }
            dayShots[item.id] = (found, breadth)
        }
        let library = dayShots[item.id]?.shots ?? [], post = items.map(Self.shot), home = home()
        let center = center(for: item, in: items, attaches: true)?.coords
        return await OffMain.run { PhotoPlaceHints.dayPlaces(for: shot, in: post, library: library, besides: center, home: home) }
    }

    /// 近くの場所を、いくつか同時に引く（同じ丸めた位置は1回だけ）。引けた分はすぐ控えに入る
    /// - Returns: 全部引けたか
    func lookUp(_ places: [Photo.Coords]) async -> Bool {
        let centers = Dictionary(places.map { (PhotoPlaceHints.cacheKey($0), PhotoPlaceHints.requestCenter($0)) },
                                 uniquingKeysWith: { first, _ in first })
        let asks = centers.filter { nearbyByKey[$0.key] == nil }.map { key, center in
            Task {
                guard let found = await self.findNearby(center), !Task.isCancelled else { return }
                self.nearbyByKey[key] = found
            }
        }
        await withTaskCancellationHandler {
            for ask in asks { await ask.value }
        } onCancel: {
            asks.forEach { $0.cancel() }
        }
        return centers.keys.allSatisfy { nearbyByKey[$0] != nil }
    }

    /// その写真の近くの場所（近い順・`PhotoPlaceHints.limit` まで）。まだ引いていなければ空
    func nearby(for item: PendingPhoto, in items: [PendingPhoto], attaches: Bool) -> [NearbyPlace] {
        guard let center = center(for: item, in: items, attaches: attaches),
              let found = nearbyByKey[PhotoPlaceHints.cacheKey(center.coords)] else { return [] }
        return PhotoPlaceHints.rank(found, from: center.coords, exact: center.exact)
    }

    /// 候補を出す写真（`wanted`）の手がかりをそろえる。ライブラリを引いてから、近くの場所を引く
    func refresh(wanted: [PendingPhoto], in items: [PendingPhoto], attaches: Bool) async {
        guard attaches, !wanted.isEmpty else { return }
        let post = items.map(Self.shot)
        let breadth = libraryAccess().breadth
        for item in wanted where libraryCoords[item.id] == nil && breadth > libraryLooked[item.id] ?? 0 {
            let shot = Self.shot(item)
            guard PhotoPlaceHints.needsLibraryLookup(for: shot, in: post, attaches: attaches),
                  let takenAt = shot.hint?.takenAt else { continue }
            libraryLooked[item.id] = breadth
            if let coords = await libraryCoordsNear(takenAt) { libraryCoords[item.id] = coords }
            if Task.isCancelled { return }
        }
        for item in wanted {
            guard let center = center(for: item, in: items, attaches: attaches) else { continue }
            let key = PhotoPlaceHints.cacheKey(center.coords)
            guard nearbyByKey[key] == nil else { continue }
            let found = await findNearby(PhotoPlaceHints.requestCenter(center.coords))
            if Task.isCancelled { return }
            if let found { nearbyByKey[key] = found }
        }
    }
}
