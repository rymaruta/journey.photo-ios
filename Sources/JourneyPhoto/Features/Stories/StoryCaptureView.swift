import AVFoundation
import SwiftUI
import UIKit

/// ストーリーを撮る画面。中身は iPhone の標準の撮影の画面（`CameraPicker`。写真と、60 秒までの音つきの動画）。
///
/// 2026-12-30 判断（owner「その形で進めて」）: ストーリー用に自分で作ったカメラ（タイマー、長押しの動画など）はやめた。
/// 標準の画面は、許可を断られていても黒いまま何も言わない。開く前にここで確かめて、断られていたら案内を出す
struct StoryCaptureView: View {

    let onPhoto: (CameraCapture) -> Void
    /// 撮れた動画（受け取る側のものになる一時ファイル）。受け取れなかったら nil
    let onVideo: (URL?) -> Void
    /// 「写真から選ぶ」（許可の無い画面のボタン）。ここは自分で閉じ、呼ぶ側が写真選びへ戻す
    let onPickFromLibrary: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var state: ComposeGuide.CameraState = .preparing

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch state {
            case .preparing:
                ProgressView().tint(.white)
            case .ready:
                CameraPicker(savePlace: .story, onMovie: onVideo, onCapture: onPhoto).ignoresSafeArea()
            case .denied, .restricted, .unavailable:
                notice.viewTypeBoundary()
            }
        }
        .task {
            state = await Self.access(hasCamera: CameraPicker.isAvailable,
                                      status: AVCaptureDevice.authorizationStatus(for: .video),
                                      request: { await AVCaptureDevice.requestAccess(for: .video) })
        }
    }

    /// カメラを開いてよいか。まだ聞いていないときだけ、許可を聞く
    static func access(hasCamera: Bool, status: AVAuthorizationStatus,
                       request: () async -> Bool) async -> ComposeGuide.CameraState {
        guard hasCamera else { return .unavailable }
        switch status {
        case .authorized: return .ready
        case .notDetermined: return await request() ? .ready : .denied
        case .restricted: return .restricted
        default: return .denied
        }
    }

    /// 音の無い動画になったか（マイクを断っている）。標準の画面は何も言わずに音なしで撮るので、撮ったあとに知らせる
    static var recordsWithoutSound: Bool { silent(microphone: AVCaptureDevice.authorizationStatus(for: .audio)) }

    static func silent(microphone: AVAuthorizationStatus) -> Bool { microphone == .denied || microphone == .restricted }

    // MARK: - カメラを開けないとき

    /// 設定を開いても直らないときの説明。端末の制限（スクリーンタイムなど）なら、そう言う（写真を重ねて撮るカメラと同じ文）
    static func blockedMessage(_ state: ComposeGuide.CameraState) -> String {
        let choose = L("写真から選んでください。", "Choose from your photos instead.")
        guard state == .restricted, let blocked = ComposeGuide.blockedText(state) else { return choose }
        return blocked.detail + L("", " ") + choose
    }

    /// 板の空の状態の型（`EmptyState`）。閉じるのは左上の ✕
    private var notice: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                if !ComposeGuide.offersSettings(state) {
                    EmptyState(title: L("この端末ではカメラを使えません", "The camera isn't available on this device"),
                               message: Self.blockedMessage(state),
                               actionTitle: L("写真から選ぶ", "Choose from photos"),
                               actionIdentifier: "story.camera.noticeLibrary") { pickFromLibrary() }
                } else {
                    EmptyState(title: L("カメラを使う許可がありません", "Camera access is off"),
                               message: L("設定でカメラを許可すると、ここで撮れます。", "Allow the camera in Settings to shoot here."),
                               actionTitle: L("設定を開く", "Open Settings"),
                               actionIdentifier: "story.camera.openSettings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    Button { pickFromLibrary() } label: {
                        Text(L("写真から選ぶ", "Choose from photos")).jpPillButton(.outline)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, JPSpace.xl)
                    .accessibilityIdentifier("story.camera.noticeLibrary")
                }
            }
            .padding(.horizontal, JPSpace.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.regular))
                    .foregroundStyle(.white)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .jpGlass(in: Circle())
                    // 角の物は当たりを角の側へ 60pt 四方まで広げる（見た目はそのまま・`CornerTapArea`・2026-11-14）
                    .cornerTapArea(.topLeading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Labels.Common.close)
            .accessibilityIdentifier("story.camera.close")
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }

    private func pickFromLibrary() {
        onPickFromLibrary()
        dismiss()
    }
}
