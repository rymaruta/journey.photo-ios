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
    private var libraryLooked: [UUID: (breadth: Int, at: Date)] = [:]
    /// 前後24時間の写真の位置（写真ごと）と、読んだときの広さと時刻
    private var dayShots: [UUID: (shots: [LibraryShot], breadth: Int, at: Date)] = [:]
    /// 同じ場所で撮ったと、本人が選んだ1枚（写真ごと）
    private(set) var chosen: [UUID: PhotoPlaceHints.ChosenPhoto] = [:]
    /// 撮影地を決めた写真から分かった、カメラの時計のずれ（決めた順）。**この投稿の中だけで使い、どこにも残さない**
    private var clocks: [Clock] = []

    /// 撮影地を決めた写真1枚から分かった、その機種の時計のずれ
    struct Clock: Equatable {
        let id: UUID
        let camera: String
        /// 足すと正しい時刻になる秒数
        let shift: TimeInterval
    }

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

    /// 投稿の写真1枚ぶんの手がかり。時計のずれが分かっていれば、撮った時刻を直す。🔴 **直した時刻は「確か」にしない**
    func shot(_ item: PendingPhoto) -> PhotoPlaceHints.Shot {
        var hint = item.prepared.placeHint
        let shift = clockShift(for: item)
        if shift != 0, let takenAt = hint?.takenAt {
            hint?.takenAt = takenAt.addingTimeInterval(shift)
            hint?.takenAtIsExact = false
        }
        return PhotoPlaceHints.Shot(id: item.id, coords: item.prepared.coords, hint: hint, photoId: item.libraryId, chosen: chosen[item.id])
    }

    // MARK: - 1枚で教える、時計のずれ

    /// 同じ場所で撮ったと、本人が選んだ1枚を覚える
    func choose(_ photo: PhotoPlaceHints.ChosenPhoto, for id: UUID) { chosen[id] = photo }

    /// ずれを当てる機種。機種の分からない写真は nil。iPhone の時計は合っているので当てない
    private static func camera(of item: PendingPhoto) -> String? {
        guard let camera = item.prepared.exif?.camera?.trimmingCharacters(in: .whitespaces), !camera.isEmpty,
              !camera.lowercased().contains("iphone") else { return nil }
        return camera
    }

    /// その写真の時計のずれ（いちばん後に決めた、同じ機種の写真から）。分かっていなければ 0
    func clockShift(for item: PendingPhoto) -> TimeInterval {
        guard let camera = Self.camera(of: item) else { return 0 }
        return clocks.last { $0.camera == camera }?.shift ?? 0
    }

    /// `item` の撮影地を `candidate` に決めたときに分かる、時計のずれ。その場所の写真が端末に無ければ nil。
    /// `items` は同じ投稿の写真（同じ機種の写真の時刻で、ずれを裏づける）
    func clock(of item: PendingPhoto, at candidate: PlaceCandidate, in items: [PendingPhoto]) async -> Clock? {
        guard let camera = Self.camera(of: item), let raw = item.prepared.placeHint?.takenAt else { return nil }
        // ほかの写真からもう分かっているずれは、直した上で比べる
        let known = clocks.last { $0.camera == camera && $0.id != item.id }?.shift ?? 0
        let takenAt = raw.addingTimeInterval(known)
        let library = await shotsOfDay(for: item.id, at: takenAt)
        let photo = candidate.source == .chosen ? chosen[item.id] : nil
        let others = items.filter { $0.id != item.id && Self.camera(of: $0) == camera }
            .compactMap { $0.prepared.placeHint?.takenAt?.addingTimeInterval(known) }
        let shift = await OffMain.run { () -> TimeInterval? in
            // 札の写真があれば、それを撮った所。無ければ、札の場所のすぐ近く
            let own = photo?.coords ?? candidate.photoId.flatMap { id in library.first { $0.id == id }?.coords }
            guard let place = own ?? candidate.place.coords else { return nil }
            return PhotoPlaceHints.clockShift(takenAt: takenAt, at: place,
                                              km: own == nil ? UploadPlaceStatus.closeSpotKm : PhotoPlaceHints.dayPlaceKm,
                                              library: library, others: others, chosen: photo)
        }
        return shift.map { Clock(id: item.id, camera: camera, shift: known + $0) }
    }

    func remember(_ clock: Clock) {
        forgetClock(from: clock.id)
        clocks.append(clock)
    }

    /// 撮影地を戻した写真から分かったずれを消す
    func forgetClock(from id: UUID) { clocks.removeAll { $0.id == id } }

    /// `at` の前後24時間の、端末の写真。もう許可があるときだけ、写真ごとに1回読む（許可が広がったか、時刻が変わったら読み直す）
    private func shotsOfDay(for id: UUID, at takenAt: Date) async -> [LibraryShot] {
        let breadth = libraryAccess().breadth, known = dayShots[id]
        if let known, known.at == takenAt, breadth <= known.breadth { return known.shots }
        guard breadth > 0 else { return [] }
        let found = await libraryShots(takenAt)
        if Task.isCancelled { return [] }
        dayShots[id] = (found, breadth, takenAt)
        return found
    }

    // MARK: - 探す

    /// その写真の候補を探す位置
    func center(for item: PendingPhoto, in items: [PendingPhoto], attaches: Bool) -> PhotoPlaceHints.Center? {
        PhotoPlaceHints.center(for: self.shot(item), in: items.map(self.shot), library: libraryCoords[item.id],
                               attaches: attaches)
    }

    /// 同じ日に居た所（同じ投稿の写真と、写真ライブラリの写真の位置）。並べ直しにだけ使い、AI にも地図にも渡さない。
    /// ライブラリは、もう許可があるときだけ読み、長くは待たない
    func whereabouts(for item: PendingPhoto, in items: [PendingPhoto]) async -> [PhotoPlaceHints.Sighting] {
        let shot = self.shot(item)
        let post = PhotoPlaceHints.whereabouts(of: shot, in: items.map(self.shot))
        guard libraryAccess().breadth > 0, let takenAt = shot.hint?.takenAt else { return post }
        return post + (await AsyncTimeout.firstWithin(seconds: Self.dayLimit) { [libraryOfDay] in await libraryOfDay(takenAt) } ?? [])
    }

    /// 同じ日の写真の位置を待つ上限（秒）
    static let dayLimit: Double = 2

    /// その日に居た、ほかの所（`PhotoPlaceHints.dayPlaces`）。同じ頃の写真の位置（`center`）が決まってから呼ぶ。
    /// - Parameter includesNear: 同じ頃の写真の位置も1か所に数える（時計のずれを直して並べ直すとき）
    func dayPlaces(for item: PendingPhoto, in items: [PendingPhoto], includesNear: Bool = false) async -> [PhotoPlaceHints.DayPlace] {
        let shot = self.shot(item)
        var library: [LibraryShot] = []
        if let takenAt = shot.hint?.takenAt { library = await shotsOfDay(for: item.id, at: takenAt) }
        if Task.isCancelled { return [] }
        let post = items.map(self.shot), home = home()
        let center = includesNear ? nil : center(for: item, in: items, attaches: true)?.coords
        return await OffMain.run { [library] in PhotoPlaceHints.dayPlaces(for: shot, in: post, library: library, besides: center, home: home) }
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
        let post = items.map(self.shot)
        let breadth = libraryAccess().breadth
        for item in wanted {
            let shot = self.shot(item)
            // 時計のずれで時刻が変わったら、前の時刻で見つけた位置は使わない
            if let looked = libraryLooked[item.id], looked.at != shot.hint?.takenAt {
                libraryLooked[item.id] = nil
                libraryCoords[item.id] = nil
            }
            guard libraryCoords[item.id] == nil, breadth > libraryLooked[item.id]?.breadth ?? 0,
                  PhotoPlaceHints.needsLibraryLookup(for: shot, in: post, attaches: attaches),
                  let takenAt = shot.hint?.takenAt else { continue }
            libraryLooked[item.id] = (breadth, takenAt)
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
