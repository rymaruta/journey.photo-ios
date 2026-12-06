import Foundation
import Combine

/// 写真を読んで「スタンプが写っています」を出すもの（札 #829・2026-12-06 判断）。
///
/// - 投稿のあと（`scanPosted`）: 上がった写真を端末の中で読み、聞くものがあれば `RootView` が投稿の画面が閉じてから
///   1回だけ出す（`MichiStampPromptHost`）。投稿の前には聞かない（ふだんの投稿は今と同じ手数）
/// - 道の駅の頁の「スタンプを撮る」（`read`）: 撮った・選んだ写真を読み、その場で同じ画面を出す。
///   字が読めなくても、スタンプの所として写真の真ん中を出し、駅を選べるようにする（撮ったのは押したいから）
/// - 持っておくのは同じ起動の間だけ。人が替わったら捨てる（前の人の写真を次の人に出さない）
@MainActor
final class MichiStampPromptCenter: ObservableObject {

    static let shared = MichiStampPromptCenter()

    /// 読む1枚
    struct Source: Sendable {
        /// 写真の画素（JPEG）
        let data: Data
        /// 写真の位置（約1kmに丸めたもの）
        let coords: Photo.Coords?
        /// 撮影日（`YYYY-MM-DD`）
        let day: String?
        /// 投稿した写真の id（ページから撮ったときは nil）
        let photoId: String?
    }

    /// 聞く1つ
    struct Item: Identifiable, Sendable {
        let id: Int
        /// 何枚目の写真か（0 から）
        let source: Int
        let find: MichiStampFind
        /// 切り出した絵（無ければ写真のまま）
        let stamp: Data?
        /// 写真の縮めたもの
        let photo: Data?
        let day: String?
        let photoId: String?
        /// 候補を探す位置（写真の位置、同じ日のほかの写真の位置）
        let near: [Photo.Coords]
    }

    /// 出す1回分
    struct Offer: Identifiable {
        let id = UUID()
        let ownerId: String
        /// 投稿のあとか（題を「投稿しました」にする）。ページから撮ったときは false
        let posted: Bool
        let items: [Item]
    }

    /// 増えるたびに `RootView` が出す頃合いを見る
    @Published private(set) var requests = 0
    private(set) var pending: Offer?
    private var userId: String?

    /// 1回に読む写真の上限（投稿の上限と同じ）
    static let maxPhotos = 10

    func noteUser(_ id: String?) {
        if id != userId { pending = nil }
        userId = id
    }

    /// 出すものを受け取る（1回だけ）
    func consume(for userId: String?) -> Offer? {
        defer { pending = nil }
        guard let pending, pending.ownerId == userId else { return nil }
        return pending
    }

    /// 投稿のあと: 読んで、聞くものがあれば出す待ちに入れる
    func scanPosted(_ sources: [Source], ownerId: String?) {
        guard let ownerId, !sources.isEmpty else { return }
        Task {
            guard let offer = await read(sources, ownerId: ownerId, posted: true), !offer.items.isEmpty else { return }
            guard MichiStampStore.shared.userId == ownerId || MichiStampStore.shared.userId == nil else { return }
            pending = offer
            requests += 1
        }
    }

    /// 写真を読む（画面の処理の外で）。押してある駅は聞かない
    /// - Parameter posted: 投稿のあとか。ページから撮ったときは、字が読めなくても1つ聞く
    func read(_ sources: [Source], ownerId: String, posted: Bool) async -> Offer? {
        let pressed = Set(MichiStampStore.shared.ledger.records.map(\.stationId))
        let picked = Array(sources.prefix(Self.maxPhotos))
        let job = Task.detached(priority: .utility) { () -> [Item] in
            let stations = MichiStations.bundled
            var results: [MichiStampReader.Result?] = []
            for (index, source) in picked.enumerated() {
                // 家でまとめて撮ったとき: 同じ日のほかの写真の位置も候補を探す所にする（写真そのものの位置が先）
                let sameDay = picked.enumerated()
                    .filter { $0.offset != index && $0.element.day != nil && $0.element.day == source.day }
                    .compactMap(\.element.coords)
                let near = [source.coords].compactMap { $0 } + sameDay
                results.append(MichiStampReader.read(source.data, near: near, day: source.day, stations: stations))
            }
            if Task.isCancelled { return [] }
            var items: [Item] = []
            let perPhoto = results.map { $0?.finds ?? [] }
            for (photo, index) in MichiStampAsk.askable(perPhoto, pressed: pressed) {
                guard let result = results[photo] else { continue }
                let source = picked[photo]
                let sameDay = picked.filter { $0.day != nil && $0.day == source.day }.compactMap(\.coords)
                items.append(Item(id: items.count, source: photo, find: result.finds[index], stamp: result.stamps[index],
                                  photo: result.photo, day: source.day, photoId: source.photoId,
                                  near: [source.coords].compactMap { $0 } + sameDay))
            }
            if items.isEmpty, !posted, let source = picked.first {
                // ページから撮った: 字が読めなくても、写真の真ん中をスタンプとして駅を選べるようにする
                let near = [source.coords].compactMap { $0 }
                items.append(Item(id: 0, source: 0,
                                  find: MichiStampFind(kind: .unread(candidates: MichiStampMatcher.candidates(
                                      near: near, day: source.day, stations: stations, excluding: pressed)),
                                                       box: CGRect(x: 0, y: 0, width: 1, height: 1)),
                                  stamp: MichiStampReader.centerSquare(source.data),
                                  photo: MichiStampReader.downsized(source.data), day: source.day, photoId: nil, near: near))
            }
            return items
        }
        let items = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
        return Offer(ownerId: ownerId, posted: posted, items: items)
    }
}
