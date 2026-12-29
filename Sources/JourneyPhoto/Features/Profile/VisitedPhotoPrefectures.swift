import SwiftUI

/// 写真で分かった県（札 #763）。**出す所はここ1つ。** 行った県の画面（`VisitedMapModel.applyPhotos`）・
/// スタンプ帳（`StampBookModel`）・マイページの札（`readsPhotoPrefectures`）は、自分の写真を読んだら結果をここへ書く。
/// マイページの「行った県」の札と画面の地図は、ここを読む。
///
/// 2026-12-28 判断（owner の報告「行った県だけ — のまま」）: 札はスタンプ帳の読み込みを待っていて、それが取り消された・
/// 1回読めなかっただけで「—」が残った。札はもう読み終えている自分の写真から、ここで県を出す（`read`）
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
    /// 読み終えた人。**これも知らせる**——0県の人は `prefectures` が空のまま変わらず、札が骨組みから替わらない（2026-12-29）
    @Published private(set) var userId: String?

    /// 自分の写真から写真の県を出す（JIS の順）。数える写真はメダルと同じ（`PrefectureResolver.found`）。
    /// 索引が読めなかったときは `spots` を空で渡す（撮影地の文字と、索引の無い分は当てない）
    nonisolated static func resolve(_ photos: [Photo], spots: [OfficialSpot]) -> [String] {
        PrefectureResolver(spots: spots).found(in: photos)
    }

    /// 書く（読み終えた人のもの）
    func update(_ prefectures: [String], for userId: String?) {
        guard let userId else { return forget() }
        if self.userId != userId { self.userId = userId }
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

    /// 読み終えた自分の写真から県を出して書く。索引が読めなければ撮影地の文字だけで出す（行った県の画面と同じ決まり）。
    /// 計算は画面の処理の外で。取り消された・読んでいる間に人が替わった回は書かない（今までの数が残る）
    ///
    /// 索引が `patience` 秒で届かなければ、撮影地の文字だけの数を先に出し、届いたら出し直す（電波が弱い初回に骨組みの
    /// まま待たせない）。もう数が出ている人は、少ない数に戻さずに待つ。文字だけで1県も出ないときは先に出さない
    /// （「0 / 47」と出てから増える。索引が決まれば0県でも書く）
    func read(_ photos: [Photo], for reader: String?, patience: TimeInterval = VisitedPhotoPrefectures.indexPatience,
              current: @MainActor () -> String?, index: @escaping @MainActor @Sendable () async -> [OfficialSpot]?) async {
        let running = Running<[OfficialSpot]?>(task: Task { await index() })
        defer { running.task.cancel() }
        if await running.result(within: patience) == nil, !hasRead(for: reader) {
            await write(photos, spots: [], for: reader, current: current, skipsEmpty: !photos.isEmpty)
        }
        guard !Task.isCancelled else { return }
        let spots = try? await running.task.valueReleasingOnCancel()
        await write(photos, spots: (spots ?? nil) ?? [], for: reader, current: current)
    }

    /// 索引を待つ秒数
    nonisolated static let indexPatience: TimeInterval = 5

    private func write(_ photos: [Photo], spots: [OfficialSpot], for reader: String?, current: @MainActor () -> String?,
                       skipsEmpty: Bool = false) async {
        guard !Task.isCancelled, reader == current() else { return }
        let found = await OffMain.run { Self.resolve(photos, spots: spots) }
        guard !Task.isCancelled, !(skipsEmpty && found.isEmpty) else { return }
        update(found, readBy: reader, current: current())
    }

    /// その人の写真の県。別の人・まだ読んでいなければ空
    func prefectures(for userId: String?) -> [String] {
        guard let userId, userId == self.userId else { return [] }
        return prefectures
    }

    /// その人の写真の県を、この起動で読み終えたか（0県でも読み終えていれば true）。
    /// マイページの旅の記録の一行は、読み終えるまで行った県の数を骨組みにする（「0 / 47」から跳ねない・札 #794）
    func hasRead(for userId: String?) -> Bool {
        guard let userId else { return false }
        return userId == self.userId
    }

    /// 退会・ログアウト・人が替わったとき
    func forget() {
        if userId != nil { userId = nil }
        if !prefectures.isEmpty { prefectures = [] }
    }
}

extension View {
    /// 自分の写真から写真の県を出して置き場に書く（行った県の数を出す札に付ける）。
    /// 写真が変わった・人が替わった・札がまた出たときに出し直す
    /// - Parameter photos: 読み終えた自分の写真。まだ・読めなかったは nil（何もしない）
    func readsPhotoPrefectures(from photos: [Photo]?, for userId: String?) -> some View {
        modifier(PhotoPrefectureReading(source: .init(userId: userId, photos: photos)))
    }
}

private struct PhotoPrefectureReading: ViewModifier {
    struct Source: Equatable {
        let userId: String?
        let photos: [Photo]?
    }

    let source: Source
    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment

    func body(content: Content) -> some View {
        content.task(id: source) {
            guard let userId = source.userId else { return }
            // UI テストの見本（Release では必ず通らない）: 旅の記録が0の人は0県、行った県の見本は画面と同じ写真の県
            if PreviewSession.forcesNoTravel { return VisitedPhotoPrefectures.shared.update([], for: userId) }
            if PreviewSession.visitedMapSeed != nil {
                return VisitedPhotoPrefectures.shared.update(PreviewSession.visitedMapPhotoSeed, for: userId)
            }
            guard let photos = source.photos else { return }
            await VisitedPhotoPrefectures.shared.read(photos, for: userId, current: { auth.userId },
                                                      index: { try? await environment.spots.fetchIndex() })
        }
    }
}
