import SwiftUI
import UIKit

/// 編集中の写真（2026-12-29 に `PhotoEditView` から分けた）。黒地に収める（fit）。
///
/// - **写真の上には何も置かない。** 例外は、比べている間の「編集前」、結果の一言（3秒）、切り抜きの枠、選んだ範囲を動かす線と点だけ。
///   「元の写真」のボタンは写真の下の段（`PhotoEditMiddleRow`）へ移した
/// - 「白い所を選ぶ」の間は、写真を押すとそこの色に合わせる（`pickWhite`）
/// - 1本指の長押しで元の写真、2本指で拡大（1〜4倍）と移動、2回押しで等倍（`PhotoEditTouchCatcher`）。
///   切り抜きの札では拡大しない。拡大している間は大きめの絵に差し替える（`PhotoEditPreview.showsLarge`）
struct PhotoEditPhotoArea: View {
    @Binding var screen: PhotoEditScreen
    @ObservedObject var preview: PhotoEditPreview
    /// 帯の編集済みサムネ（編集済みの写真で開き直したとき）。編集後の最初の絵が届くまで仮に出す
    let placeholder: Image?
    /// 結果の一言（写真に保存した、フィルムを残した など）
    let message: String?
    let start: (CGSize) -> Void

    @State private var zoom = ZoomPan()

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Color.black
                picture(box: proxy.size).viewTypeBoundary()
                // 比べている間も外さない（枠が長押しの指を受けているので、外すと離したことが届かない。絵だけ隠す）
                if screen.tab == .crop, let aspect = imageAspect {
                    PhotoCropOverlay(screen: $screen, imageAspect: aspect)
                }
                if screen.tab == .region, screen.selectedRegion?.kind.isFound == false {
                    PhotoRegionOverlay(screen: $screen, photo: zoomedPhoto(proxy.size), box: proxy.size)
                }
                captions.viewTypeBoundary()
            }
            // 枠の大きさが 0 の回は待ち、次に大きさが取れたときに始める（`PhotoEditLoadSteps`）
            .onAppear { start(proxy.size) }
            .onChange(of: proxy.size) { _, size in
                zoom.refit(container: size, content: fittedSize(size))
                start(size)
            }
        }
        .onDisappear { preview.stop() }
        // 切り抜きの札に移ったとき、形（切り抜き、回転）が変わったときは等倍に戻す
        .onChange(of: screen.previewRecipe.geometry) { _, _ in resetZoom() }
        .onChange(of: screen.tab == .crop) { _, _ in resetZoom() }
    }

    private func resetZoom() {
        zoom.reset()
        preview.showsLarge(false)
    }

    private func fittedSize(_ box: CGSize) -> CGSize {
        PhotoCropOverlay.fittedRect(box: box, aspect: imageAspect ?? 0).size
    }

    /// 拡大と移動の後の、見えている写真の所（枠の左上から）
    private func zoomedPhoto(_ box: CGSize) -> CGRect {
        let size = fittedSize(box), scale = CGFloat(zoom.scale)
        return CGRect(x: box.width / 2 + zoom.offset.width - size.width * scale / 2,
                      y: box.height / 2 + zoom.offset.height - size.height * scale / 2,
                      width: size.width * scale, height: size.height * scale)
    }

    // MARK: - 写真

    private func picture(box: CGSize) -> some View {
        content
            .scaleEffect(zoom.scale)
            .offset(x: zoom.offset.width, y: zoom.offset.height)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .overlay { touches(box: box) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(preview.failed ? "photoEdit.loadFailed" : "photoEdit.photo")
            // 読み上げでは長押しが届かない。操作で切り替える（`PhotoEditScreen.toggleCompare`・2026-10-17）
            .accessibilityAction(named: screen.compareActionName) { PhotoEditView.toggleCompare(&screen) }
            // 読み上げでは写真の好きな所を押せないので、真ん中の色で合わせる操作を付ける
            .accessibilityActions {
                if screen.whitePick.isOn {
                    Button(L("写真の真ん中の色で合わせる", "Match the center of the photo")) { pickWhite(at: CGPoint(x: 0.5, y: 0.5)) }
                }
            }
    }

    private var spokenLabel: String {
        if preview.failed { return Self.failureTitle + L("。", ". ") + Self.failureHint }
        return screen.showsBeforeLabel ? L("元の写真", "Original photo") : L("編集中の写真", "Photo being edited")
    }

    private func touches(box: CGSize) -> some View {
        let photo = fittedSize(box)
        return PhotoEditTouchCatcher(
            allowsZoom: screen.tab != .crop,
            onHold: { screen.press($0 ? .hold : .ended) },
            onZoom: { zoom.step(pinch: $0, at: $1, moved: $2, container: box, content: photo) },
            onZoomEnd: { settle() },
            onDoubleTap: { withAnimation(.easeOut(duration: 0.2)) { resetZoom() } },
            onTap: screen.whitePick.isOn ? { at in
                guard let point = PhotoWhiteBalance.fraction(at: at, container: box, content: photo, zoom: zoom) else { return }
                pickWhite(at: point)
            } : nil)
    }

    /// 押した所が灰色になる色温度と色かぶりを探して入れる。計算は画面の処理の外で、続けて押したら最後の分だけを使う
    private func pickWhite(at point: CGPoint) {
        guard let count = screen.beganWhitePick() else { return }
        let geometry = screen.previewRecipe.geometry
        Task { @MainActor in
            let answer = await preview.whiteBalance(at: point, geometry: geometry)
            let matched = screen.finishedWhitePick(answer, count: count)
            if matched || screen.whitePick == .missed {
                UIAccessibility.post(notification: .announcement,
                                     argument: matched ? PhotoEditScreen.whitePickedMessage : screen.whitePick.label)
            }
        }
    }

    /// 指を離した。大きめの絵に替えるか捨てるかは、ここで決まった倍率で決める（指の途中の行き来では動かさない）
    private func settle() {
        withAnimation(.easeOut(duration: 0.2)) { zoom.settle() }
        preview.showsLarge(zoom.isZoomed)
    }

    /// いま出ている絵の縦横比（描き直しの途中でも、枠と拡大の範囲が絵からずれない）。絵がまだ無ければ写真の大きさから
    private var imageAspect: Double? {
        if let edited = preview.edited, edited.size.height > 0 { return Double(edited.size.width / edited.size.height) }
        guard let frame = screen.cropFrameSize, frame.height > 0 else { return nil }
        return frame.width / frame.height
    }

    /// 写真の欄の中身（`PhotoEditScreen.photoShown`）
    @ViewBuilder
    private var content: some View {
        switch screen.photoShown(hasEdited: preview.edited != nil, hasBefore: preview.before != nil,
                                 hasPlaceholder: placeholder != nil, failed: preview.failed,
                                 renderFailed: preview.renderFailed) {
        case .edited:
            if let edited = preview.edited {
                Image(uiImage: edited).resizable().aspectRatio(contentMode: .fit)
            }
        case .before, .beforeRenderFailed:
            if let before = preview.before {
                Image(uiImage: before).resizable().aspectRatio(contentMode: .fit)
            }
        case .placeholder:
            // 帯の編集済みサムネ（長い辺 360px なので仮）。編集後の絵が届いたら差し替わる。
            // 写真の上なので、読み込み中の合図は白
            ZStack {
                placeholder?.resizable().aspectRatio(contentMode: .fit)
                ProgressView().tint(Color.white)
            }
        case .spinner:
            // 黒地の上なので真鍮（デザインシステム: 真鍮は黒い地の上だけ）
            ProgressView().tint(WebTheme.accent)
        case .failed:
            failure
        }
    }

    /// 手元の写真を読めないときは、もう一度読んでも同じなので、次にすることを言う
    private static var failureTitle: String { L("写真を読み込めませんでした", "Couldn't load the photo") }
    private static var failureHint: String { L("閉じて、写真を選び直してください", "Close this and choose the photo again.") }

    private var failure: some View {
        VStack(spacing: JPSpace.xs) {
            Text(Self.failureTitle)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text)
            Text(Self.failureHint)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, JPSpace.gutter)
    }

    // MARK: - 写真の上の一言

    /// 左上に「編集前」、上の真ん中に結果の一言、下に「描けなかった」。指は受けない
    private var captions: some View {
        VStack {
            if screen.showsBeforeLabel {
                caption(L("編集前", "Original")).frame(maxWidth: .infinity, alignment: .leading)
            } else if let message {
                caption(message)
            }
            Spacer(minLength: 0)
            if couldNotDraw {
                caption(L("編集後の写真を表示できませんでした", "Couldn't show the edited photo"))
            }
        }
        .padding(12)
        // 写真の上の字は上限で止める（`PhotoEditView.typeLimit`）
        .dynamicTypeSize(...PhotoEditView.typeLimit)
        .allowsHitTesting(false)
        .accessibilityHidden(!couldNotDraw)
    }

    private var couldNotDraw: Bool {
        preview.renderFailed && preview.edited == nil && preview.before != nil && !screen.showsBeforeLabel
    }

    /// 写真の上なので白（真鍮は写真の上では読めない）
    private func caption(_ text: String) -> some View {
        Text(text)
            .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
            .foregroundStyle(Color.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.62), in: Capsule())
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("PhotoArea", Self.Body.self), ("PhotoArea.picture", D.type { (v: Self) in v.picture(box: .zero) }),
                ("PhotoArea.captions", D.type { (v: Self) in v.captions })]
    }
}
