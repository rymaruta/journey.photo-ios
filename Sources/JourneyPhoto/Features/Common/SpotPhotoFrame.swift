import SwiftUI

/// 観光スポットの写真 1〜4 枚の小さな枠（旅行プランのカードの組、場所を選ぶ行、「AI で作る」のカード・2026-12-27 札 #1099）。
///
/// - 詳細（写真の出どころ）は**この枠が画面に出たときに、要る分だけ**読む（同じ区分の取得はサービスが1本に寄せる）
/// - 写真があると分かっている間は無地の枠で待ち、印は出さない（印から写真へ替わって見えないように）
/// - 写真の無い所と、読めなかった所だけ印（`symbol`）
/// - 作者と出典は、ほかの小さな見本（`SpotThumbTile`、`OfficialSpotRow`）と同じく開いた先のスポットの頁に出す
struct SpotPhotoFrame: View {

    /// 出す候補（4 枚まで。写真の無い所は抜く）。**nil はまだ分からない**（索引を読んでいる）
    let spots: [OfficialSpot]?
    let side: CGFloat
    let corner: CGFloat
    /// 写真が無いときの印
    let symbol: String
    var symbolFont: Font = .system(size: 17)
    var symbolColor: Color = WebTheme.text2
    /// 読み直すきっかけ（電波が戻ったなど）
    var retry = false

    @EnvironmentObject private var environment: AppEnvironment
    @State private var loaded = Loaded()

    /// 読み終えた写真。どの組のものか（`ids`）を一緒に持つ
    struct Loaded: Equatable {
        var ids: [String] = []
        var photos: [String: SpotImage] = [:]
    }

    /// 枠の中身
    enum Face: Equatable {
        case symbol
        /// まだ分からない（無地の枠1枚）
        case waiting
        case photos([Cell])
    }

    struct Cell: Equatable, Identifiable {
        let id: String
        /// nil は届くまでの無地
        let image: SpotImage?
    }

    private struct TaskKey: Equatable {
        let ids: [String]
        let retry: Bool
    }

    nonisolated static let limit = 4
    /// 写真の間のすき間（板 1）
    nonisolated static let gap: CGFloat = 1

    private var picked: [OfficialSpot]? { spots.map(Self.picked) }

    var body: some View {
        content
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .accessibilityHidden(true)
            .task(id: TaskKey(ids: (picked ?? []).map(\.spotId), retry: retry)) { await load() }
    }

    @ViewBuilder
    private var content: some View {
        switch Self.face(spots: picked, loaded: loaded) {
        case .symbol:
            Image(systemName: symbol)
                .font(symbolFont)
                .foregroundStyle(symbolColor)
                .frame(width: side, height: side)
                .background(WebTheme.sheet)
        case .waiting:
            WebTheme.surface3
        case .photos(let cells):
            mosaic(cells).viewTypeBoundary()
        }
    }

    private func mosaic(_ cells: [Cell]) -> some View {
        let rects = Self.rects(count: cells.count, side: side)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(zip(cells, rects)), id: \.0.id) { cell, rect in
                tile(cell.image)
                    .frame(width: rect.width, height: rect.height)
                    .background(WebTheme.surface3)
                    .clipped()
                    .offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
    }

    @ViewBuilder
    private func tile(_ image: SpotImage?) -> some View {
        if let image {
            SpotThumbImage(image: image)
        } else {
            Color.clear
        }
    }

    private func load() async {
        let spots = environment.spots
        guard let picked, let next = await Self.read(picked, loaded: loaded, details: { await spots.withDetails($0, for: $0) }),
              !Task.isCancelled else { return }
        loaded = next
    }

    /// 要る行だけ詳細を読む。索引に写真が載っている（読む物が無い）か、もう全部そろっていれば読まずに nil
    @MainActor static func read(_ picked: [OfficialSpot], loaded: Loaded,
                                 details: ([OfficialSpot]) async -> [OfficialSpot]) async -> Loaded? {
        let needs = SpotDetailNeeds.indexOnly(picked)
        let ids = picked.map(\.spotId)
        guard !needs.isEmpty, loaded.ids != ids || needs.contains(where: { loaded.photos[$0.spotId] == nil }) else { return nil }
        let photos = await details(needs).compactMap { row in row.photo.map { (row.spotId, $0) } }
        return Loaded(ids: ids, photos: Dictionary(photos, uniquingKeysWith: { first, _ in first }))
    }

    // MARK: - 計算（Linux で試す）

    /// 出す所。写真のある所だけを、並んだ順に重ねず 4 つまで
    nonisolated static func picked(_ spots: [OfficialSpot]) -> [OfficialSpot] {
        var out: [OfficialSpot] = []
        for spot in spots where spot.hasPhoto && !out.contains(where: { $0.spotId == spot.spotId }) {
            out.append(spot)
            if out.count == limit { break }
        }
        return out
    }

    /// 枠の中身。`spots` は `picked` を通したもの。読み終えても写真が来なかった所は組から外す（穴を残さない）
    nonisolated static func face(spots: [OfficialSpot]?, loaded: Loaded) -> Face {
        guard let spots else { return .waiting }
        let settled = loaded.ids == spots.map(\.spotId)
        let cells = spots.compactMap { spot -> Cell? in
            let image = spot.photo ?? (settled ? loaded.photos[spot.spotId] : nil)
            return image == nil && settled ? nil : Cell(id: spot.spotId, image: image)
        }
        return cells.isEmpty ? .symbol : .photos(cells)
    }

    /// 枚数ごとの組み方。1枚は枠いっぱい、2枚は左右、3枚は左に縦長と右に上下、4枚は2×2（板 TripPlans）
    nonisolated static func rects(count: Int, side: CGFloat) -> [CGRect] {
        let half = (side - gap) / 2, far = half + gap
        let left = CGRect(x: 0, y: 0, width: half, height: side)
        let topRight = CGRect(x: far, y: 0, width: half, height: half)
        let bottomRight = CGRect(x: far, y: far, width: half, height: half)
        switch count {
        case ..<1: return []
        case 1: return [CGRect(x: 0, y: 0, width: side, height: side)]
        case 2: return [left, CGRect(x: far, y: 0, width: half, height: side)]
        case 3: return [left, topRight, bottomRight]
        default:
            return [CGRect(x: 0, y: 0, width: half, height: half), topRight,
                    CGRect(x: 0, y: far, width: half, height: half), bottomRight]
        }
    }
}

extension TripPlanText {

    /// 日程の項目から、写真を出す観光スポット（並んだ順・重ねない）。索引をまだ読んでいなければ nil、
    /// 撮影地だけなら索引を待たずに空。`failed` は索引を読めなかった（待たずに印を出す）
    static func photoSpots(for items: [TripItem], lookup: SpotLookup?, failed: Bool = false) -> [OfficialSpot]? {
        guard items.contains(where: { if case .spot = $0 { return true } else { return false } }) else { return [] }
        guard let lookup else { return failed ? [] : nil }
        return SpotPhotoFrame.picked(items.compactMap(lookup.spot(for:)))
    }
}
