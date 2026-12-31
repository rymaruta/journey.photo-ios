import Foundation

/// 手元の一覧に無い写真を、id で1枚ずつ引いて覚える（2026-12-31）。
///
/// ほかの人の日常は公開の一覧に無いので、いいねや保存の一覧（id だけ）から引けない。消えた写真の id も混ざるので、
/// 無いと分かった id もこの起動の間は覚えて、開くたびに聞かない。日常の口が無いサーバーでは聞かない
@MainActor
final class LoosePhotos {

    static let shared = LoosePhotos()

    /// 1回に引く上限（枚）と、並べて送る数
    static let limit = 40
    static let width = 4

    private var owner: String?
    private var found: [String: Photo] = [:]
    private var gone: Set<String> = []

    typealias Fetch = @Sendable (String) async throws -> Photo?

    /// `ids` のうち `pools` に無い写真。読めなかった id は覚えない（次に開いたときまた聞く）
    /// - Parameter force: 引き下げの読み直し。無いと覚えた id も、期限のある画像の URL も聞き直す
    func photos(_ ids: Set<String>, missingFrom pools: [[Photo]], owner: String?, force: Bool = false,
                available: Bool? = nil, fetch: @escaping Fetch) async -> [Photo] {
        if self.owner != owner || force {
            self.owner = owner
            found = [:]
            gone = []
        }
        guard owner != nil, available ?? DailyAvailability.shared.isAvailable else { return [] }
        let known = Set(pools.flatMap { $0.map(\.id) })
        let loose = ids.subtracting(known)
        let ask = Array(loose.filter { found[$0] == nil && !gone.contains($0) }.sorted().prefix(Self.limit))
        for start in stride(from: 0, to: ask.count, by: Self.width) {
            let answers = await withTaskGroup(of: (String, Photo?, Bool).self) { group in
                for id in ask[start..<min(start + Self.width, ask.count)] {
                    group.addTask {
                        do { return (id, try await fetch(id), true) } catch { return (id, nil, false) }
                    }
                }
                var rows: [(String, Photo?, Bool)] = []
                for await row in group { rows.append(row) }
                return rows
            }
            // 待っている間に人が替わった
            guard self.owner == owner, !Task.isCancelled else { return [] }
            for (id, photo, answered) in answers {
                if let photo { found[id] = photo } else if answered { gone.insert(id) }
            }
        }
        return loose.compactMap { found[$0] }
    }
}
