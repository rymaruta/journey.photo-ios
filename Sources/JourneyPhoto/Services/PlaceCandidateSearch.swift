import Foundation
import ImageIO

/// 観光スポットの名前の表（`ScreenshotPlaceCatalog`）を1回だけ作る係。「スクショから見つける」と撮影地の候補が使う
@MainActor
final class ScreenshotPlaceCatalogLoader {
    private var load: Task<ScreenshotPlaceCatalog?, Never>?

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
/// - **写真も、写真の字も、端末の外へ出さない。** Apple の地図に渡すのは、同じ頃の写真の位置を約1kmに丸めた値だけ
/// - 順に、同じ頃に撮った写真の位置 → 写真の字。次の版の AI は `extraSteps` に足す（`onlyWhenEmpty`）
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
    }

    /// 1枚の字を読む上限（秒）
    static let readLimit: TimeInterval = 8
    /// 近くの場所と索引を待つ上限（秒）。圏外や遅い回線で、探しているままにしない
    static let networkLimit: Double = 6

    let hints: UploadPlaceHintsModel
    /// 足す係（次の版の AI）
    var extraSteps: (PendingPhoto) -> [PlaceCandidateStep] = { _ in [] }
    private let sources: Sources
    /// 読み終えた字（写真ごと。ほかの写真を足して探し直すときに、読み直さない）
    private var lines: [UUID: [ImageTextLine]] = [:]
    /// いま探している1枚で、最後まで調べられなかった（観光スポットの一覧、近くの場所、写真の字のどれかを読めなかった）
    private var isPartial = false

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
            }))
    }

    private nonisolated static func readLines(_ data: Data, deadline: MichiReadDeadline) -> [ImageTextLine]? {
        guard !deadline.isOver, let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let image = ImagePreparer.downsampledImage(source: source, maxPixelSize: ImagePreparer.maxPixelSize) else { return nil }
        return try? ImageTextReader.lines(in: image, deadline: deadline)
    }

    /// `item` の候補（確かな順）。`items` は同じ投稿の写真
    func find(for item: PendingPhoto, in items: [PendingPhoto], attaches: Bool) async -> PlaceCandidates.Outcome {
        guard attaches, item.prepared.coords == nil else { return .init(found: []) }
        isPartial = false
        let steps = [
            PlaceCandidateStep(source: .sameTime) { await self.sameTime(item, in: items) },
            PlaceCandidateStep(source: .text) { await self.text(item, in: items) },
        ]
        let all = await PlaceCandidates.run(steps + extraSteps(item))
        let found = PlaceCandidates.agreeing(all, center: hints.center(for: item, in: items, attaches: true)?.coords)
        return .init(found: found, isComplete: !isPartial)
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
                                        nearby: hints.nearby(for: item, in: items, attaches: true))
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
}
