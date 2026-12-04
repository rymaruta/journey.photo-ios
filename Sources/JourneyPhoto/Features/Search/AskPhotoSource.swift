import Foundation

/// 「AI に頼む」の答え（みんなの写真）に使う公開の写真を取る（札 #837・2026-12-04 判断）。
///
/// 前は探すの読み方（`SearchViewModel`）をそのまま使っていた。読み終えると、探すの段（タグの数、機材、色、季節、
/// 特集など・`rebuildDerived`）を全部の写真からメインの流れで作り、「見せない」を掛け直すときにもう一度作っていた。
/// AI の画面が使うのは写真そのものだけなのに、開いた直後にメインの流れが 1.3〜3.1 秒止まっていた（probe の timeline の
/// `hitch2638@1712, loadEnd@1894` など、止まりが `loadEnd` の前後に集まる）。
/// ここでは取って「見せない」を掛けるだけにし、掛けるのもメインの外で行う。
enum AskPhotoSource {
    /// 取れなければ nil（画面は空の一覧で「取りに行き終えた」とする。探すの `hasLoaded` と同じ扱い）
    /// - Parameter filter: 「見せない」の写し（`ModerationSnapshot.visible`）。メインの外で1回だけ掛ける
    nonisolated static func load(fetch: @escaping @Sendable () async throws -> [Photo],
                                 filter: @escaping @Sendable ([Photo]) -> [Photo]) async -> [Photo]? {
        guard let fetched = try? await fetch() else { return nil }
        // 呼び手（画面）の流れを継がない。呼び手がメインでも、絞り込みはメインの外で走る
        return await Task.detached(priority: .userInitiated) { filter(fetched) }.value
    }
}
