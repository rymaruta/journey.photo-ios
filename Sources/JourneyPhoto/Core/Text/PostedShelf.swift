import Foundation

/// 投稿がその県の列に並ぶ（2026-12-19 頁32 下の案8・ひゃんさん「2つとも作る」）。
///
/// 2回目からの投稿のあとの知らせ「投稿しました」に、その県の自分の写真の小さな列を足す。
/// 今の写真が列のいちばん右に滑り込み、「山形県のあなたの写真 3枚」の数が 2 から 3 へくるっと上がる。
///
/// 決まり:
/// - 県は、行った県マップとメダルと同じ当て方（`PrefectureResolver`・数える写真も `isCountable`）
/// - 数は**自分の写真（今の投稿を含む）のうち、その県のもの**。今の投稿が同じ県に何枚あっても、前と後の2つの数で出す
/// - 県が当てられなければ出さない（ふつうの「投稿しました」のまま）
/// - 自分の写真の一覧と観光スポットの索引は、今ある口を読むだけ（サーバーの費用、データの形は変わらない）。
///   読むのは短い上限まで（`wait`）。間に合わなければ出さない
struct PostedShelf: Equatable {
    let prefecture: String
    /// 今の投稿より前の、その県の自分の写真の数
    let before: Int
    /// 今の投稿を含めた数
    let after: Int
    /// 列の絵（古い順、いちばん右が今の投稿）。3枚まで
    let thumbs: [URL]

    static let maxThumbs = 3
    /// 自分の写真と索引を待つ上限（秒）。「投稿しました」を長く止めない
    static let waitSeconds: Double = 1.5

    static func make(posted: [Photo], mine: [Photo], resolver: PrefectureResolver) -> PostedShelf? {
        let newOnes = posted.filter(PrefectureResolver.isCountable)
        guard let prefecture = newOnes.lazy.compactMap({ resolver.prefecture(of: $0) }).first else { return nil }
        let postedIds = Set(posted.map(\.id))
        let newInPrefecture = newOnes.filter { resolver.prefecture(of: $0) == prefecture }
        let earlier = mine
            .filter { !postedIds.contains($0.id) && PrefectureResolver.isCountable($0) && resolver.prefecture(of: $0) == prefecture }
            .sorted { ($0.createdAt ?? "") > ($1.createdAt ?? "") }
        let olderThumbs = earlier.prefix(maxThumbs - 1).reversed().compactMap(\.pinImageURL)
        guard let newest = newInPrefecture.first?.pinImageURL else { return nil }
        return PostedShelf(prefecture: prefecture, before: earlier.count,
                           after: earlier.count + newInPrefecture.count,
                           thumbs: Array(olderThumbs) + [newest])
    }

    /// 投稿の知らせに足す列を決める（アプリが `PostUploadCenter.postedShelf` に渡す）。
    /// 索引は投稿の画面が読んでいたもの（`known`）を先に使う。どちらも `wait` まで
    @MainActor
    static func resolve(posted: [Photo], known: [OfficialSpot], wait: Double = waitSeconds,
                        mine: @escaping @Sendable () async -> [Photo]?,
                        index: @escaping @Sendable () async -> [OfficialSpot]?) async -> PostedShelf? {
        guard posted.contains(where: PrefectureResolver.isCountable) else { return nil }
        // 索引は自分の写真と並べて読み始める（続けて待たない）
        let indexTask: Task<[OfficialSpot]?, Never>? = known.isEmpty ? Task { await index() } : nil
        // 自分の写真が読めなければ、今の投稿だけで数えない（実際より少ない数を正しい数のように出さない）
        guard let own = await AsyncTimeout.firstWithin(seconds: wait, { await mine() }) else {
            indexTask?.cancel()
            return nil
        }
        var spots = known
        if let indexTask {
            spots = await AsyncTimeout.firstWithin(seconds: wait / 2, { await indexTask.value }) ?? []
        }
        return make(posted: posted, mine: own, resolver: PrefectureResolver(spots: spots))
    }
}

enum PostedShelfText {
    static func title(_ prefecture: String) -> String {
        L("\(prefecture)のあなたの写真", "Your photos in \(prefecture)")
    }

    static func count(_ n: Int) -> String {
        L("\(n)枚", n == 1 ? "1 photo" : "\(n) photos")
    }

    /// 読み上げ（知らせの1行目に続けて読む）
    static func spoken(_ shelf: PostedShelf) -> String {
        L("\(title(shelf.prefecture))、\(count(shelf.after))", "\(title(shelf.prefecture)), \(count(shelf.after))")
    }
}
