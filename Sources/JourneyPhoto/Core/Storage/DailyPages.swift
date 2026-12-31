import Foundation
import Combine

/// 日常の写真を少しずつ読む（ホームの日常と、人のページの日常で同じ・2026-12-31）
@MainActor
final class DailyPages: ObservableObject {

    typealias Read = (_ cursor: String?) async throws -> FeedPage

    /// 読めた写真。`nil` はまだ一度も答えが無い
    @Published private(set) var photos: [Photo]?
    /// 続きを読めなかった（「もう一度」を出す）
    @Published private(set) var moreFailed = false
    @Published private(set) var isLoadingMore = false
    /// 読んだ頁の数（続きの目印を作り直す）
    @Published private(set) var pageCount = 0
    @Published private(set) var hasMore = false

    /// 空の頁を続けて読む上限（知らない人の日常が続いたときだけ、空なのに続きがある）
    static let emptyPageLimit = 5

    private var cursor: String?
    private var read: Read?
    /// 読み込みの回。後から始まった回があれば、前の回の答えは捨てる（人が替わった、読み直した）
    private var turn = 0
    /// 初めから読んでいる回。その間は続きを読まず（古い続きの印で読むと、並びが飛ぶ）、読み終えてから読む
    private var loadingTurn: Int?
    private var wantsMore = false

    /// 読んだ結果
    enum Outcome {
        case read
        case failed(Error)
        /// 取り消された、後の回に追い越された（何も分からない）
        case dropped
    }

    /// 初めから読む。読めなかった回は前の写真を残す
    /// - Parameter keepingPages: いま並んでいる枚数まで読む（写真の URL を取り直すとき、見ている所を失わない）
    @discardableResult
    func load(keepingPages: Bool = false, _ read: @escaping Read) async -> Outcome {
        turn += 1
        let mine = turn
        loadingTurn = mine
        // 途中だった続きの答えは捨てる。印も下ろす（立てたままだと、この回が読めなかったときに続きが止まる）
        if isLoadingMore {
            isLoadingMore = false
            wantsMore = true
        }
        defer {
            if loadingTurn == mine {
                loadingTurn = nil
                if wantsMore {
                    wantsMore = false
                    Task { await loadMore() }
                }
            }
        }
        do {
            let (items, next) = try await Self.first(read, atLeast: keepingPages ? photos?.count ?? 0 : 0)
            guard mine == turn, !Task.isCancelled else { return .dropped }
            self.read = read
            photos = Self.settled(items)
            cursor = next
            hasMore = next != nil
            moreFailed = false
            pageCount += 1
            return .read
        } catch {
            guard mine == turn, !Task.isCancelled, !(error is CancellationError) else { return .dropped }
            if photos == nil { photos = [] }
            return .failed(error)
        }
    }

    /// 続きを読む。重ねて読まない
    func loadMore() async {
        guard loadingTurn == nil else {
            wantsMore = true
            return
        }
        guard let read, let cursor, !isLoadingMore else { return }
        let mine = turn
        isLoadingMore = true
        moreFailed = false
        do {
            let page = try await read(cursor)
            guard mine == turn else { return }
            photos = Self.settled((photos ?? []) + page.items)
            self.cursor = page.nextCursor
            hasMore = page.nextCursor != nil
        } catch {
            guard mine == turn else { return }
            // 画面を離れて取り消された回は、戻ったときに目印がまた頼む
            moreFailed = !(error is CancellationError)
        }
        isLoadingMore = false
        pageCount += 1
    }

    /// 人が替わった
    func clear() {
        turn += 1
        loadingTurn = nil
        wantsMore = false
        photos = nil
        cursor = nil
        read = nil
        hasMore = false
        moreFailed = false
        isLoadingMore = false
    }

    /// 旅へ移した分を、読み直しを待たずに落とす
    func dropMoved() {
        guard let photos else { return }
        let kept = Self.settled(photos)
        if kept != photos { self.photos = kept }
    }

    /// 投稿したばかりの日常を先に並べる（索引が遅れて返らないことがある・`PostedPhotos`）
    func insert(_ posted: [Photo]) {
        let new = PostedPhotos.showable(posted).filter { $0.isDaily && $0.published != false }
        guard !new.isEmpty, let photos else { return }
        self.photos = Self.settled(GallerySort.new.apply(new) + photos)
    }

    private static func first(_ read: Read, atLeast count: Int) async throws -> (items: [Photo], next: String?) {
        let page = try await read(nil)
        var (items, cursor) = (page.items, page.nextCursor)
        var empty = 0
        while items.count < max(1, count), let next = cursor, empty < emptyPageLimit {
            let page = try await read(next)
            empty = page.items.isEmpty ? empty + 1 : 0
            items += page.items
            cursor = page.nextCursor
        }
        return (items, cursor)
    }

    /// 同じ写真を1枚にし、旅へ移したばかりの写真を落とす
    private static func settled(_ photos: [Photo]) -> [Photo] {
        var seen = Set<String>()
        return DailyMove.shared.applied(to: photos).filter { $0.isDaily && seen.insert($0.id).inserted }
    }
}
