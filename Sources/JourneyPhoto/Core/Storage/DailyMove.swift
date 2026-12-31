import Foundation
import Combine
import SwiftUI

/// 旅と日常の入れ替え（2026-12-31 owner）。写真の詳細の「…」と、マイページの長押しから。
///
/// - まとめて出した投稿は、全部の写真を1枚ずつ移す（投稿の途中で旅と日常に割れない）
/// - 終わると「元に戻す」。並び順も、題や撮影地も、サーバーが残しているので元どおりになる
/// - 移した姿を少しのあいだ手元に持つ。サーバーの一覧は遅れて付いてくるので、読み直しで元の札へ戻って見えないように
@MainActor
final class DailyMove: ObservableObject {

    static let shared = DailyMove()

    /// 入れ替えが通った回数。一覧の側はこれを見て並べ直す
    @Published private(set) var revision = 0
    private var recent: [String: (photo: Photo, at: Date)] = [:]
    /// 手元の姿を使う長さ（秒）。索引の遅れはふつう数秒
    static let keepSeconds: TimeInterval = 60

    /// 写真を直す口
    typealias Send = @MainActor (_ photoId: String, _ patch: PhotoPatch) async throws -> Void

    // MARK: - 言葉

    nonisolated static func menuTitle(toDaily: Bool) -> String {
        toDaily ? L("日常に移す", "Move to Daily") : L("旅に移す", "Move to Trips")
    }
    nonisolated static let menuSymbol = "arrow.left.arrow.right"
    nonisolated static func done(toDaily: Bool) -> String {
        toDaily ? L("日常に移しました", "Moved to Daily") : L("旅に移しました", "Moved to Trips")
    }
    nonisolated static func failed(left: Int, total: Int, toDaily: Bool) -> String {
        guard total > 1 else {
            return toDaily ? L("日常に移せませんでした", "Couldn\u{2019}t move to Daily") : L("旅に移せませんでした", "Couldn\u{2019}t move to Trips")
        }
        return L("\(total)枚のうち\(left)枚を移せませんでした", "Couldn\u{2019}t move \(left) of \(total) photos")
    }

    // MARK: - 移した姿

    /// 移したあとの1枚。日常には、題、撮影地、座標、カテゴリ、タグ、観光スポットを持たせない
    nonisolated static func moved(_ photo: Photo, toDaily: Bool, now: Date = Date()) -> Photo {
        var out = photo
        // 一覧の行がこれより新しくなるまで重ねる（`PhotoEditOverlay.caughtUp`）
        out.updatedAt = ServerDate.string(now)
        guard toDaily else {
            out.kind = nil
            return out
        }
        out.kind = Lenient(Photo.dailyKind)
        out.title = nil
        out.location = nil
        out.coords = nil
        out.geoApprox = nil
        out.category = nil
        out.tags = nil
        out.spotId = nil
        out.spotAuto = nil
        out.inspiredBy = nil
        return out
    }

    /// 読んだ一覧に、移したばかりの姿を重ねる。追いついた行はそのまま
    func applied(to photos: [Photo], now: Date = Date()) -> [Photo] {
        guard !recent.isEmpty else { return photos }
        return photos.map { row in
            guard let hit = recent[row.id], now.timeIntervalSince(hit.at) <= Self.keepSeconds,
                  hit.photo.isDaily != row.isDaily else { return row }
            return hit.photo
        }
    }

    /// 移したばかりの写真を並べ替えた。手元の姿にも新しい順を写す（遅れた一覧に重ねたとき、前の順に戻さない）
    func noteOrder(_ photos: [Photo]) {
        for photo in photos {
            guard let hit = recent[photo.id] else { continue }
            recent[photo.id] = (PhotoArrange.copyOrder(from: [photo], onto: [hit.photo])[0], hit.at)
        }
    }

    // MARK: - 移す

    /// 移して、知らせを出す。`post` は同じ投稿の写真の全部（1枚の投稿なら1枚）
    func run(_ post: [Photo], toDaily: Bool, ledger: PhotoEditLedger, toasts: ToastCenter, send: @escaping Send) async {
        let targets = post.filter { $0.isDaily != toDaily }
        guard !targets.isEmpty else { return }
        let left = await move(targets.map { ($0, Self.moved($0, toDaily: toDaily)) }, toDaily: toDaily, ledger: ledger, send: send)
        guard left.isEmpty else {
            toasts.show(Self.failed(left: left.count, total: targets.count, toDaily: toDaily), kind: .failure,
                        actionTitle: Labels.Common.retry) { [weak self] in
                Task { await self?.run(post, toDaily: toDaily, ledger: ledger, toasts: toasts, send: send) }
            }
            return
        }
        toasts.show(Self.done(toDaily: toDaily), undo: .init(title: L("元に戻す", "Undo")) { [weak self] in
            // 前の姿（題や撮影地のある行）にそのまま戻す
            let back = targets.map { photo -> (Photo, Photo) in
                var row = photo
                row.updatedAt = ServerDate.string(Date())
                return (photo, row)
            }
            return await self?.move(back, toDaily: !toDaily, ledger: ledger, send: send).isEmpty ?? false
        })
    }

    /// 1枚ずつ送る。止まったら、送れなかった写真を返す（通った分は移したまま。もう一度送れば残りだけが移る）
    private func move(_ rows: [(before: Photo, after: Photo)], toDaily: Bool, ledger: PhotoEditLedger, send: Send) async -> [String] {
        let mark = ledger.mark
        let after = Dictionary(rows.map { ($0.before.id, $0.after) }, uniquingKeysWith: { first, _ in first })
        var patch = PhotoPatch()
        patch.kind = toDaily ? Photo.dailyKind : "trip"
        let outcome = await PostBatch.run(rows.map(\.before.id)) { id in
            try await send(id, patch)
            guard let photo = after[id] else { return }
            self.recent[id] = (photo, Date())
            ledger.record(photo, since: mark)
        }
        if !outcome.done.isEmpty { revision += 1 }
        return outcome.left
    }
}

/// 旅と日常の入れ替えを受けて、画面の側の並べ直しを呼ぶ見えない部品。画面そのものには見張らせない
struct DailyMoveWatcher: View {
    @ObservedObject private var move = DailyMove.shared
    let moved: () -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: move.revision) { _, _ in moved() }
            .accessibilityHidden(true)
    }
}
