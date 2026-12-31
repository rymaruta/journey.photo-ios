import SwiftUI

/// 格子のマス（`PhotoZoomButton`）から開く写真の詳細。中身は押した時の値のまま（開いている間に一覧が並べ替わっても動かない）
struct ZoomedPhotoPage: BoxedPage {
    let photo: Photo
    var fromPublicFeed = true
    /// 大きく見るときに左右へ送る並び
    let context: [Photo]
    /// 広がる動きの元（押したマスの格子）
    let space: PhotoZoomSpace?
    var openedAt = Date()

    func page(_ input: NoPageInput) -> some View {
        PhotoDetailView(photo: photo, fromPublicFeed: fromPublicFeed, context: context)
            .environment(\.photoZoomSpace, space)
    }

    /// 続けて2回押した2回目か（積んでいる途中の画面を積み直さない）
    static func isRepeat(_ now: Date, after openedAt: Date) -> Bool {
        (0..<0.6).contains(now.timeIntervalSince(openedAt))
    }

    /// 詳細を開く。**マスを押せたなら前の詳細は見えていない**ので、前の値が残っていても外して積み直す
    @MainActor
    func open(in item: Binding<PageBox<ZoomedPhotoPage>?>) {
        let box = PageBox(target: self, input: NoPageInput())
        guard let last = item.wrappedValue else {
            item.wrappedValue = box
            return
        }
        guard !Self.isRepeat(openedAt, after: last.target.openedAt) else { return }
        item.wrappedValue = nil
        Task { @MainActor in item.wrappedValue = box }
    }
}
