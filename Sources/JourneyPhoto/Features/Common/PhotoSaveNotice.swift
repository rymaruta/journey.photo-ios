import SwiftUI
import UIKit

/// 写真に保存できなかったときの知らせ（`PhotoSaveCenter`・どの画面も同じ部品）。
///
/// 許可が無いときだけ「設定を開く」。閉じるまで消えない（押せば閉じる。`ToastOverlay` と同じ）。出す物が無い間は場所を取らない
struct PhotoSaveNotice: View {
    let places: [PhotoSaveCenter.Place]
    /// 知らせの周りの余白（出していない間は、余白も取らない）
    var padding = EdgeInsets()

    @ObservedObject private var center = PhotoSaveCenter.shared
    @Environment(\.openURL) private var openURL

    init(_ places: PhotoSaveCenter.Place..., padding: EdgeInsets = EdgeInsets()) {
        self.places = places
        self.padding = padding
    }

    var body: some View {
        if let notice = center.notice(in: places) {
            band(notice)
                .padding(padding)
                // 字の外の余白も含めて、押したら閉じる
                .contentShape(Rectangle())
                .onTapGesture { center.close(notice.place) }
                .accessibilityAction(named: Labels.Common.close) { center.close(notice.place) }
                .onAppear {
                    UIAccessibility.post(notification: .announcement,
                                         argument: [notice.title, notice.message].compactMap { $0 }.joined(separator: "、"))
                }
                .id(notice.id)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private func band(_ notice: PhotoSaveCenter.Notice) -> some View {
        switch notice.kind {
        case .denied:
            JPStateBand(kind: .partial, title: notice.title, message: notice.message,
                        actionTitle: L("設定を開く", "Open Settings"), actionIdentifier: "photoSave.settings",
                        stacksWhenNarrow: true) {
                Task {
                    await center.openSettings {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
            }
        case .failed:
            JPStateBand(kind: .partial, title: notice.title, message: notice.message,
                        actionIdentifier: "photoSave.retry", stacksWhenNarrow: true) { Task { await center.retry() } }
        case .restricted:
            JPStateBand(kind: .partial, title: notice.title, message: notice.message, stacksWhenNarrow: true)
        case .saved:
            JPStateBand(kind: .empty(symbol: "checkmark.circle"), title: notice.title)
        }
    }
}

extension View {
    /// 画面の上端に、写真に保存できなかった知らせを出す（中身を下げて、写真やボタンに重ねない）
    func photoSaveNotice(_ place: PhotoSaveCenter.Place) -> AnyView {
        self
            .safeAreaInset(edge: .top, spacing: 0) {
                PhotoSaveNotice(place, padding: EdgeInsets(top: JPSpace.xs, leading: JPSpace.gutter,
                                                           bottom: JPSpace.xs, trailing: JPSpace.gutter))
            }
            .onDisappear { PhotoSaveCenter.shared.close(place) }
            .viewTypeBoundary()
    }

    /// 写真のすぐ下（写真の外）に出す。出している間だけ、写真を**縦横の比を変えずに**縮めて場所を空ける
    /// （枠の形を変えると、置いた文字と札の場所、切り取られる所がずれる）
    /// - Parameter shown: 写真の上で文字を打っている間などは false（元の大きさに戻し、知らせも隠す）
    func photoSaveNoticeBelow(_ place: PhotoSaveCenter.Place, shown: Bool) -> AnyView {
        modifier(PhotoSaveNoticeBelow(place: place, shown: shown)).viewTypeBoundary()
    }
}

enum PhotoSaveLayout {
    /// 写真の大きさの倍率。知らせの分だけ空ける。小さくなりすぎない
    nonisolated static func scale(photo: CGFloat, notice: CGFloat) -> CGFloat {
        guard photo > 0, notice > 0 else { return 1 }
        return max(0.5, min(1, (photo - notice) / photo))
    }
}

private struct PhotoSaveNoticeBelow: ViewModifier {
    let place: PhotoSaveCenter.Place
    let shown: Bool

    @ObservedObject private var center = PhotoSaveCenter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photoHeight: CGFloat = 0
    @State private var noticeHeight: CGFloat = 0

    private var visible: Bool { shown && center.notice(in: [place]) != nil }
    private var scale: CGFloat { visible ? PhotoSaveLayout.scale(photo: photoHeight, notice: noticeHeight) : 1 }

    func body(content: Content) -> some View {
        content
            .scaleEffect(scale, anchor: .top)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: scale)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { photoHeight = $0 }
            .overlay(alignment: .bottom) {
                if visible {
                    PhotoSaveNotice(place, padding: EdgeInsets(top: JPSpace.xs, leading: JPSpace.s, bottom: 0, trailing: JPSpace.s))
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { noticeHeight = $0 }
                }
            }
    }
}
