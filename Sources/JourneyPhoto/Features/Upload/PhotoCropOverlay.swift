import SwiftUI

/// 切り抜きの枠（2026-12-14）。切り抜きの札で、切る前の写真の上に重ねる。
///
/// - 枠の外は黒 55% で暗くする。枠は白 1pt、四隅に白い L の印（当たりは 44pt）
/// - **隅を引くと大きさ**（向かいの隅は動かない。比を選んでいれば比を保つ・`PhotoGeometryPlan.dragged`）、
///   **枠の中を引くと位置**（`PhotoGeometryPlan.moved`）
/// - 引いている間だけ三分割の線を出す（構図の目安）
/// - 写真の上なので白だけ（真鍮は写真の上では読めない）
struct PhotoCropOverlay: View {
    @Binding var screen: PhotoEditScreen
    /// 重ねる絵の縦横比（幅 ÷ 高さ・いま出ている絵の比）
    let imageAspect: Double

    /// 引き始めた枠（引いている間は、引き始めからの動きで決める）
    @State private var start: PhotoCropRect?

    private static let cornerLength: CGFloat = 18
    private static let cornerWidth: CGFloat = 3
    private static let hitSize: CGFloat = 44

    var body: some View {
        GeometryReader { proxy in
            let image = Self.fittedRect(box: proxy.size, aspect: imageAspect)
            let crop = screen.geometry.crop ?? .full
            let rect = CGRect(x: image.minX + image.width * crop.x, y: image.minY + image.height * crop.y,
                              width: image.width * crop.width, height: image.height * crop.height)
            ZStack(alignment: .topLeading) {
                // 枠の外を暗く（枠の形に穴を開ける）
                Path { path in
                    path.addRect(image)
                    path.addRect(rect)
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                if start != nil {
                    thirds(rect)
                }
                Rectangle()
                    .strokeBorder(Color.white, lineWidth: 1)
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                    .position(x: rect.midX, y: rect.midY)
                    .gesture(moveGesture(image: image))
                ForEach(PhotoGeometryPlan.Corner.allCases, id: \.self) { corner in
                    cornerHandle(corner, rect: rect, image: image)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("切り抜きの枠", "Crop frame"))
        .accessibilityValue(Self.accessibilityValue(screen.geometry))
        .accessibilityIdentifier("photoEdit.crop")
    }

    /// 写真の欄の中で、比 `aspect` の絵が収まる所（fit・真ん中）
    static func fittedRect(box: CGSize, aspect: Double) -> CGRect {
        guard box.width > 0, box.height > 0, aspect > 0 else { return .zero }
        let boxAspect = Double(box.width / box.height)
        let width = aspect > boxAspect ? box.width : box.height * CGFloat(aspect)
        let height = aspect > boxAspect ? box.width / CGFloat(aspect) : box.height
        return CGRect(x: (box.width - width) / 2, y: (box.height - height) / 2, width: width, height: height)
    }

    /// 読み上げ（「縦横比 4:5、傾き +1.5°」）。枠は指で動かすので、比と傾きを伝える
    static func accessibilityValue(_ geometry: PhotoGeometry) -> String {
        L("縦横比 \(geometry.aspect.label)、傾き \(PhotoEditScreen.degreesText(geometry.straighten))",
          "Aspect \(geometry.aspect.label), straighten \(PhotoEditScreen.degreesText(geometry.straighten))")
    }

    private func thirds(_ rect: CGRect) -> some View {
        Path { path in
            for i in 1...2 {
                let x = rect.minX + rect.width * CGFloat(i) / 3
                path.move(to: CGPoint(x: x, y: rect.minY))
                path.addLine(to: CGPoint(x: x, y: rect.maxY))
                let y = rect.minY + rect.height * CGFloat(i) / 3
                path.move(to: CGPoint(x: rect.minX, y: y))
                path.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
        }
        .stroke(Color.white.opacity(0.6), lineWidth: 0.5)
        .allowsHitTesting(false)
    }

    private func moveGesture(image: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                let from = start ?? (screen.geometry.crop ?? .full)
                if start == nil { start = from }
                guard image.width > 0, image.height > 0 else { return }
                screen.moveCrop(from: from, dx: Double(value.translation.width / image.width),
                                dy: Double(value.translation.height / image.height))
            }
            .onEnded { _ in
                start = nil
                screen.endDrag()
            }
    }

    private func cornerHandle(_ corner: PhotoGeometryPlan.Corner, rect: CGRect, image: CGRect) -> some View {
        let leading = corner == .topLeading || corner == .bottomLeading
        let top = corner == .topLeading || corner == .topTrailing
        let point = CGPoint(x: leading ? rect.minX : rect.maxX, y: top ? rect.minY : rect.maxY)
        return Path { path in
            // L の印（枠の内側へ向ける）
            let sx: CGFloat = leading ? 1 : -1
            let sy: CGFloat = top ? 1 : -1
            let c = CGPoint(x: Self.hitSize / 2, y: Self.hitSize / 2)
            path.move(to: CGPoint(x: c.x + sx * Self.cornerLength, y: c.y))
            path.addLine(to: c)
            path.addLine(to: CGPoint(x: c.x, y: c.y + sy * Self.cornerLength))
        }
        .stroke(Color.white, style: StrokeStyle(lineWidth: Self.cornerWidth, lineCap: .square))
        .frame(width: Self.hitSize, height: Self.hitSize)
        .contentShape(Rectangle())
        .position(x: point.x, y: point.y)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let from = start ?? (screen.geometry.crop ?? .full)
                    if start == nil { start = from }
                    guard image.width > 0, image.height > 0 else { return }
                    screen.dragCropCorner(corner, from: from, dx: Double(value.translation.width / image.width),
                                          dy: Double(value.translation.height / image.height))
                }
                .onEnded { _ in
                    start = nil
                    screen.endDrag()
                }
        )
    }
}
