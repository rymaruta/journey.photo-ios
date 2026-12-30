import Foundation
import ImageIO

/// 観光スポットの名前の表（`ScreenshotPlaceCatalog`）を1回だけ作る係。「スクショから見つける」と撮影地の候補が使う
@MainActor
final class ScreenshotPlaceCatalogLoader {
    private var load: Task<ScreenshotPlaceCatalog?, Never>?
    private var aiNames: PhotoPlaceNames?

    /// AI の答えを突き合わせる表。別名まで読めた回だけ作る（足りない表で突き合わせて「無かった」と覚えない）
    func photoPlaceNames(spots: OfficialSpotService) async -> PhotoPlaceNames? {
        if let aiNames { return aiNames }
        guard let index = try? await spots.fetchIndex(), !index.isEmpty else { return nil }
        let aliases = await spots.fetchAliases()
        guard !aliases.isEmpty else { return nil }
        aiNames = await OffMain.run { PhotoPlaceNames(index: index, aliases: aliases) }
        return aiNames
    }

    /// 読み込みは1本に寄せ、読めなかった回は次に読み直す
    func catalog(spots: OfficialSpotService) async -> ScreenshotPlaceCatalog? {
        if let load { return await load.value }
        let started = Task { () -> ScreenshotPlaceCatalog? in
            guard let index = try? await spots.fetchIndex(), !index.isEmpty else { return nil }
            let aliases = await spots.fetchAliases()
            return await OffMain.run { ScreenshotPlaceCatalog(index: index, aliases: aliases) }
        }
        load = started
        let made = await started.value
        if made == nil { load = nil }
        return made
    }
}

/// 位置情報の無い写真1枚の、撮影地の候補を探す（2026-12-26 owner 承認）。
///
/// - 順に、同じ頃に撮った写真の位置 → 写真の字 → どちらでも1つも無かったときだけ AI。その日に居たほかの所も、控えめな候補として足す
/// - AI のほかは端末の中だけ。Apple の地図に渡すのは、写真の位置を約1kmに丸めた値だけ
/// - AI には、許した人の写真だけを送る（`PhotoPlaceConsent`、`PhotoPlaceAI`）
/// - 字を読むのは専用の列で、時間を区切って、1枚ずつ（`MichiReadRunner`）。呼んだ側の Task を止めれば読むのも止まる
/// - 「地図に位置を載せる」がオフなら探さない（`UploadPlaceHintsModel` と同じ）
@MainActor
final class PlaceCandidateSearch {

    /// 外から借りる口（試験は差し替える）
    struct Sources {
        /// 写真の字。読めなければ nil
        var readLines: (Data) async -> [ImageTextLine]?
        /// 観光スポットの索引
        var spots: () async -> [OfficialSpot]
        /// 名前の表
        var catalog: () async -> ScreenshotPlaceCatalog?
        /// AI に見せた答え。頼まなかった、答えが来なかった回は nil
        /// （2つめは、送る直前に、まだ探してよい写真かを確かめる口）
        var ai: @MainActor (Data, @escaping @MainActor () -> Bool) async -> [OfficialSpot]? = { _, _ in nil }
        /// その写真の、名前は同じで決まらなかった所（`PhotoPlaceNames.sameNames`）。AI には頼まない
        var sameNames: @MainActor (Data) async -> [OfficialSpot] = { _ in [] }
    }

    /// 1枚の字を読む上限（秒）
    static let readLimit: TimeInterval = 8
    /// 近くの場所と索引を待つ上限（秒）。圏外や遅い回線で、探しているままにしない
    static let networkLimit: Double = 6
    /// その日に居た所をそろえる上限（秒）。間に合わなかった所は出さない
    var dayLimit: Double = 4

    let hints: UploadPlaceHintsModel
    /// 足す係（画面写真の見本）
    var extraSteps: (PendingPhoto) -> [PlaceCandidateStep] = { _ in [] }
    private let sources: Sources
    /// 読み終えた字（写真ごと。ほかの写真を足して探し直すときに、読み直さない）
    private var lines: [UUID: [ImageTextLine]] = [:]
    /// いま探している1枚で、最後まで調べられなかった（観光スポットの一覧、近くの場所、写真の字のどれかを読めなかった）
    private var isPartial = false
    /// AI の答え（写真ごと。直した写真を送り直さない）
    private var aiAnswers: [UUID: [OfficialSpot]] = [:]

    init(sources: Sources, hints: UploadPlaceHintsModel? = nil) {
        self.sources = sources
        self.hints = hints ?? UploadPlaceHintsModel(findNearby: { center in
            await AsyncTimeout.firstWithin(seconds: Self.networkLimit) { await NearbyPlaceFinder.places(around: center) }
        })
    }

    convenience init(spots: OfficialSpotService, qos: DispatchQoS.QoSClass = .utility) {
        let names = ScreenshotPlaceCatalogLoader()
        self.init(sources: Sources(
            readLines: { data in
                await MichiReadRunner.run(limit: Self.readLimit, qos: qos) { Self.readLines(data, deadline: $0) }
            },
            spots: {
                await AsyncTimeout.firstWithin(seconds: Self.networkLimit) { try? await spots.fetchIndex() } ?? []
            },
            catalog: {
                await AsyncTimeout.firstWithin(seconds: Self.networkLimit) { await names.catalog(spots: spots) }
            },
            ai: { await Self.askAI($0, names: names, spots: spots, mayAsk: $1) },
            sameNames: { photo in
                guard let table = await names.photoPlaceNames(spots: spots) else { return [] }
                return await PhotoPlaceAI.shared.sameNames(for: photo, names: table)
            }))
    }

    /// 許した人の写真だけを AI に見せる（決まりは `PhotoPlaceAI`）
    static func askAI(_ photo: Data, names: ScreenshotPlaceCatalogLoader, spots: OfficialSpotService,
                      mayAsk: @MainActor () -> Bool) async -> [OfficialSpot]? {
        guard PhotoPlaceAI.shared.isOn, let table = await names.photoPlaceNames(spots: spots) else { return nil }
        return await PhotoPlaceAI.shared.spots(for: photo, names: table, mayAsk: mayAsk)
    }

    private nonisolated static func readLines(_ data: Data, deadline: MichiReadDeadline) -> [ImageTextLine]? {
        guard !deadline.isOver, let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: ImagePreparer.maxPixelSize) else { return nil }
        return try? ImageTextReader.lines(in: image, deadline: deadline)
    }

    /// `item` の、端末の中で見つけた候補（確かな順）。`items` は同じ投稿の写真。AI には見せない（`askAI`）
    func find(for item: PendingPhoto, in items: [PendingPhoto], attaches: Bool) async -> PlaceCandidates.Outcome {
        guard attaches, item.prepared.coords == nil else { return .init(found: []) }
        isPartial = false
        let near = await sameTime(item, in: items)
        if Task.isCancelled { return .init(found: [], isComplete: false) }
        // 本人が場所を教えた写真は、その近くだけ
        if hints.chosen[item.id] != nil, !near.isEmpty { return .init(found: near, isComplete: !isPartial) }
        // その日の所は、字を読んでいる間に引く（待ち時間を足さない）
        let day = Task { await self.sameDay(item, in: items) }
        return await withTaskCancellationHandler {
            let steps = [
                PlaceCandidateStep(source: .sameTime) { near },
                PlaceCandidateStep(source: .text) { await self.text(item, in: items) },
            ]
            let all = await PlaceCandidates.run(steps + extraSteps(item))
            let found = PlaceCandidates.agreeing(all, center: hints.center(for: item, in: items, attaches: true)?.coords)
            let isComplete = !isPartial, seen = await day.value
            return .init(found: PlaceCandidates.adding(day: seen.found, to: found), isComplete: isComplete, missedDay: !seen.isAll)
        } onCancel: {
            day.cancel()
        }
    }

    /// 本人が選んだ写真の近くの場所。Apple の地図に渡すのは、ここでも丸めた位置だけ
    /// - Returns: `isAll` は、観光スポットの一覧も近くの場所も読めたか
    func near(_ photo: PhotoPlaceHints.ChosenPhoto) async -> (found: [PlaceCandidate], isAll: Bool) {
        if hints.spotIndex == nil {
            let index = await sources.spots()
            if !index.isEmpty { hints.useSpots(index) }
        }
        let isNamed = await hints.lookUp([photo.coords])
        let index = hints.spotIndex ?? [], nearby = hints.nearbyByKey[PhotoPlaceHints.cacheKey(photo.coords)] ?? []
        let found = await OffMain.run {
            PlaceCandidates.sameTime(center: photo.coords,
                                     nearSpots: PlaceSpotSuggestions.suggestions(query: "", near: photo.coords, index: index),
                                     nearby: PhotoPlaceHints.rank(nearby, from: photo.coords, exact: true), source: .chosen)
        }
        return (found, isNamed && hints.spotIndex != nil)
    }

    /// 並べ直すための、その日の所。`includesNear` は `UploadPlaceHintsModel.dayPlaces`
    func day(for item: PendingPhoto, in items: [PendingPhoto], includesNear: Bool) async -> [PlaceCandidate] {
        await sameDay(item, in: items, includesNear: includesNear).found
    }

    /// その日に居た、ほかの所。観光スポットで名前の付く所は、Apple の地図に聞かない
    private func sameDay(_ item: PendingPhoto, in items: [PendingPhoto],
                         includesNear: Bool = false) async -> (found: [PlaceCandidate], isAll: Bool) {
        let start = Date()
        let seen = await AsyncTimeout.firstWithin(seconds: dayLimit) { await self.daySpots(item, in: items, includesNear: includesNear) }
        guard let seen, !Task.isCancelled else { return ([], false) }
        let unnamed = seen.filter { $0.spot == nil }.map(\.place.coords)
        let rest = dayLimit - Date().timeIntervalSince(start)
        let isNamed = unnamed.isEmpty ? true : await AsyncTimeout.firstWithin(seconds: rest) { await self.hints.lookUp(unnamed) } ?? false
        let found = seen.compactMap { place, spot in
            PlaceCandidates.sameDay(place, spot: spot, nearby: hints.nearbyByKey[PhotoPlaceHints.cacheKey(place.coords)] ?? [])
        }
        // 観光スポットの一覧を読めなかった回は、名前の付く所を落としているかもしれない
        return (found, isNamed && (seen.isEmpty || hints.spotIndex != nil))
    }

    /// その日に居た所と、すぐ近くの観光スポット（7,000行あまりをたどるので、画面の処理の外で）
    private func daySpots(_ item: PendingPhoto, in items: [PendingPhoto],
                          includesNear: Bool) async -> [(place: PhotoPlaceHints.DayPlace, spot: OfficialSpot?)] {
        let places = await hints.dayPlaces(for: item, in: items, includesNear: includesNear)
        guard !places.isEmpty, !Task.isCancelled else { return [] }
        if hints.spotIndex == nil {
            // 一覧が遅い回は、Apple の地図に聞く時間を残して先へ進む
            let index = await AsyncTimeout.firstWithin(seconds: dayLimit / 2) { await self.sources.spots() } ?? []
            if Task.isCancelled { return [] }
            if !index.isEmpty { hints.useSpots(index) }
        }
        let index = hints.spotIndex ?? []
        return await OffMain.run {
            places.map { place in
                let near = PlaceSpotSuggestions.suggestions(query: "", near: place.coords, index: index).first
                let isClose = near?.coords.map {
                    TravelDistance.kilometers(from: place.coords, to: $0) <= UploadPlaceStatus.closeSpotKm
                } ?? false
                return (place, isClose ? near : nil)
            }
        }
    }

    /// 下書きの間に見つけた場所を、今の索引で候補に戻す
    func restore(_ places: [DraftPlaceStore.Place]) async -> [PlaceCandidate] {
        let index = places.contains { $0.spotId != nil } ? await sources.spots() : []
        let wanted = Set(places.compactMap(\.spotId))
        let spots = Dictionary(index.filter { wanted.contains($0.spotId) }.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
        return places.compactMap { $0.candidate(spots: spots) }
    }

    private func sameTime(_ item: PendingPhoto, in items: [PendingPhoto]) async -> [PlaceCandidate] {
        await hints.refresh(wanted: [item], in: items, attaches: true)
        guard !Task.isCancelled, let center = hints.center(for: item, in: items, attaches: true) else { return [] }
        if hints.nearbyByKey[PhotoPlaceHints.cacheKey(center.coords)] == nil { isPartial = true }
        if hints.spotIndex == nil {
            let index = await sources.spots()
            // 読めなかった回は覚えない（電波が戻ってから探し直せるように）
            if index.isEmpty { isPartial = true } else { hints.useSpots(index) }
        }
        return PlaceCandidates.sameTime(center: center.coords, nearSpots: hints.nearSpots(around: center.coords),
                                        nearby: hints.nearby(for: item, in: items, attaches: true),
                                        isTogether: center.source == .otherPhoto,
                                        source: center.source == .chosen ? .chosen : .sameTime)
    }

    private func text(_ item: PendingPhoto, in items: [PendingPhoto]) async -> [PlaceCandidate] {
        if lines[item.id] == nil {
            let read = await sources.readLines(item.prepared.data)
            guard !Task.isCancelled else { return [] }
            // 読み切れなかった回は「字が無かった」と覚えない
            guard let read else {
                isPartial = true
                return []
            }
            lines[item.id] = read
        }
        guard let read = lines[item.id], !read.isEmpty else { return [] }
        guard let catalog = await sources.catalog(), !Task.isCancelled else {
            isPartial = true
            return []
        }
        // 確かな位置だけが、字の場所を消せる
        let center = hints.center(for: item, in: items, attaches: true)
        let anchor = center?.isSure == true ? center?.coords : nil
        return await OffMain.run { PlaceCandidates.fromText(read, in: catalog, anchor: anchor) }
    }

    /// AI に見せる。端末の中で最後まで調べて、答えの無かった写真だけ（`Outcome.isEmptyHanded`）
    /// - Parameter mayAsk: 送る直前に、まだ探してよい写真か
    func askAI(for item: PendingPhoto, in items: [PendingPhoto], mayAsk: @escaping @MainActor () -> Bool = { true }) async -> PlaceCandidates.AIAnswer {
        if aiAnswers[item.id] == nil {
            guard item.prepared.coords == nil, let spots = await sources.ai(item.prepared.data, mayAsk) else { return .notAsked }
            aiAnswers[item.id] = spots
        }
        let spots = aiAnswers[item.id] ?? []
        let sameNames = await sources.sameNames(item.prepared.data)
        // 行けない所を消してよいのは、時刻が確かで（時計のずれで直した時刻は、確かではない）、位置を記録しないカメラの写真だけ
        let hint = hints.shot(item).hint
        let sureTime = hint?.takenAtIsExact == true && PhotoPlaceHints.isStandaloneCamera(item.prepared.exif?.camera) ? hint?.takenAt : nil
        // 並べ直す物も、消せる物も無ければ、写真ライブラリも読まない
        let around = spots.count > 1 || !sameNames.isEmpty || (sureTime != nil && !spots.isEmpty) ? await hints.whereabouts(for: item, in: items) : []
        // 止められた回は、手がかりを読み切れていない。その並びを答えにせず、次の回が控えの答えから並べ直す
        if Task.isCancelled { return .notAsked }
        return .found(PlaceCandidates.fromAI(spots, sameNames: sameNames, around: around, takenAt: sureTime))
    }
}
