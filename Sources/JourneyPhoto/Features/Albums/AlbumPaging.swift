import Foundation

/// アルバムの写真の頁を読み進める決まり（グループの写真 `GroupAlbumModel` と、自分のアルバム `OwnAlbumModel` で1つ）。
/// どちらの口も、見る人に見せてよい写真だけを新しい順の頁で返し、続きは写真の id（`next`）で指す
@MainActor
enum AlbumPaging {

    struct Page: Equatable {
        var photos: [Photo]
        /// 続きの頁の位置（写真の id・無ければ全部読んだ）
        var next: String?
    }

    /// 空の頁（見せられない写真ばかり）が続いたときに、続けて読む回数の上限（サーバーも1回に読む数に上限がある）
    static let emptyPageFollowMax = 3

    /// 最初の頁が空（見せられない写真ばかり）で続きがあれば、見せる前に読み進める（上限まで）。
    /// 空のまま見せると「まだ写真がありません」で止まる（2026-12-11 確かめ役）。
    /// 空の頁のまま続きを読めなかったら投げる（呼ぶ側が失敗と「もう一度」を出す）
    static func filled(_ first: Page, read: (_ before: String) async throws -> Page) async throws -> Page {
        guard first.photos.isEmpty else { return first }
        var page = first
        for _ in 0..<emptyPageFollowMax {
            guard page.photos.isEmpty, let before = page.next else { break }
            page = try await read(before)
        }
        return page
    }

    /// 続きの頁を読んで、手元の並びにつなぐ。続きは**手元の並びの最後の写真**より古いものから。
    /// 新しく並んだ写真が0枚（見せられない写真ばかり・重なりを除いたら0枚）なら、空の頁と同じく続けて読む（上限まで）。
    /// `read` が nil（アルバムがもう無い）なら、そこで止める
    static func more(_ shown: Page, read: (_ before: String) async throws -> Page?) async -> (page: Page, failed: Bool) {
        var page = shown
        // 1回目のあとは、サーバーが読み終えた位置から（同じ所を読み直さない）
        var before = shown.photos.last?.id ?? shown.next
        for _ in 0...emptyPageFollowMax {
            guard page.next != nil, let cursor = before else { break }
            let more: Page?
            do {
                more = try await read(cursor)
            } catch {
                return (page, !Task.isCancelled)
            }
            guard let more else { break }
            var seen = Set(page.photos.map(\.id))
            let added = more.photos.filter { seen.insert($0.id).inserted }
            page = Page(photos: page.photos + added, next: more.next)
            before = more.next
            if !added.isEmpty { break }
        }
        return (page, false)
    }

    /// 読み直した最初の頁に、前に読んでいた続きをつなぐ（読み直しても、下の方の写真と見ていた位置を失わない）。
    ///
    /// 🔴 **つなぎ目は写真の id で探す**（2026-12-11 確かめ役。前は「前の最初の頁の枚数」で切っていて、新しい写真が増えると
    /// 最初の頁から押し出された写真が抜けた）。新しい最初の頁の最後の写真を前の並びで探し、その後ろだけをつなぐ。
    /// 見つからなければ（前の並びと重ならない）、新しい最初の頁だけにする（抜けた写真を、続きで読み直せる形に戻す）。
    /// 最初の頁で全部（`next` が無い）なら、それだけ。重なった写真は1枚にする
    nonisolated static func merged(first: Page, previous: Page) -> Page {
        guard first.next != nil, let anchor = first.photos.last?.id,
              let at = previous.photos.firstIndex(where: { $0.id == anchor }) else { return first }
        let rest = previous.photos[previous.photos.index(after: at)...]
        guard !rest.isEmpty else { return first }
        var seen = Set(first.photos.map(\.id))
        var joined = first.photos
        for photo in rest where seen.insert(photo.id).inserted { joined.append(photo) }
        return Page(photos: joined, next: previous.next)
    }
}
