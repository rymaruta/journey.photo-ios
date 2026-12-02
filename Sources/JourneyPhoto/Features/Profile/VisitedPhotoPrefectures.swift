import Foundation
import Combine

/// 写真で分かった県（札 #763）。**出す所はここ1つ。** 行った県の画面（`VisitedMapModel.applyPhotos`）と
/// スタンプ帳（`StampBookModel`）は、自分の写真を読んだら結果をここへ書く。マイページの「行った県」の札と
/// 画面の地図は、ここを読む。
///
/// 2026-11-29 判断（確かめ役の指摘 3）: 前は画面とスタンプ帳がそれぞれ県を出していた。マイページの札は
/// スタンプ帳の分（この起動で1回だけ読む）を見ていたので、投稿したあとに画面で数が増えても、札は古いままだった。
/// 観光スポットの索引が読めなかった回も、どちらも同じ当て方（撮影地の文字と座標・`resolve`）にそろえる。
///
/// 同じ起動の間だけ覚える。端末には書かない（写真の県は開くたびに自分の写真から出し直す）。1人分だけ
@MainActor
final class VisitedPhotoPrefectures: ObservableObject {

    static let shared = VisitedPhotoPrefectures()

    @Published private(set) var prefectures: [String] = []
    private(set) var userId: String?

    /// 自分の写真から写真の県を出す（JIS の順）。数える写真はメダルと同じ（`PrefectureResolver.found`）。
    /// 索引が読めなかったときは `spots` を空で渡す（撮影地の文字と、索引の無い分は当てない）
    nonisolated static func resolve(_ photos: [Photo], spots: [OfficialSpot]) -> [String] {
        PrefectureResolver(spots: spots).found(in: photos)
    }

    /// 書く（読み終えた人のもの）
    func update(_ prefectures: [String], for userId: String?) {
        guard let userId else { return forget() }
        self.userId = userId
        if self.prefectures != prefectures { self.prefectures = prefectures }
    }

    /// 読み始めた人（`reader`）が今の人（`current`）のときだけ書く（途中で人が替わったら書かない・札 #763 見直し 3）。
    /// 書いたら true
    @discardableResult
    func update(_ prefectures: [String], readBy reader: String?, current: String?) -> Bool {
        guard let reader, reader == current else { return false }
        update(prefectures, for: reader)
        return true
    }

    /// その人の写真の県。別の人・まだ読んでいなければ空
    func prefectures(for userId: String?) -> [String] {
        guard let userId, userId == self.userId else { return [] }
        return prefectures
    }

    /// その人の写真の県を、この起動で読み終えたか（0県でも読み終えていれば true）。
    /// マイページの旅の記録の札は、読み終えるまで行った県の数を骨組みにする（「0 / 47」から跳ねない・札 #794）
    func hasRead(for userId: String?) -> Bool {
        guard let userId else { return false }
        return userId == self.userId
    }

    /// 退会・ログアウト・人が替わったとき
    func forget() {
        userId = nil
        if !prefectures.isEmpty { prefectures = [] }
    }
}
