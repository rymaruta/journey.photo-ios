import Foundation

/// 投稿で、行った県マップに新しい県の色がついた（2026-12-28・旅の投稿のあとの1行）。
/// 県の当て方は行った県マップと同じ（`PrefectureResolver`・数える写真も `isCountable`）
struct NewPrefecture: Equatable {
    /// 新しく色がついた県（JIS の順）
    let prefectures: [String]
    /// 今の投稿を含めた県の数
    let total: Int

    /// - `mine`: 今の投稿より前の自分の写真も入った一覧（読めなかったら呼ばない——数を小さく言わない）
    /// - `marked`: 本人が地図で押した県（もう色がついている）
    static func make(posted: [Photo], mine: [Photo], marked: Set<String>, resolver: PrefectureResolver) -> NewPrefecture? {
        let ids = Set(posted.map(\.id))
        let before = Set(resolver.found(in: mine.filter { !ids.contains($0.id) })).union(marked)
        let now = resolver.found(in: posted)
        let new = now.filter { !before.contains($0) }
        guard !new.isEmpty else { return nil }
        return NewPrefecture(prefectures: new, total: before.union(now).count)
    }

    /// 「宮城県に色がつきました」「宮城県、山形県に色がつきました」
    var title: String {
        let names = prefectures.joined(separator: L("、", ", "))
        return L("\(names)に色がつきました", "\(names) is now on your map")
    }

    /// 「これで14県」（北海道、東京都、大阪府、京都府も入るので、数え方は「都道府県」ではなく短く「県」）
    var detail: String { L("これで\(total)県", total == 1 ? "1 prefecture so far" : "\(total) prefectures so far") }
}
