import SwiftUI

/// 🔴 **写真の窓**（全ての券面が使う・2026-10-17）。owner の決まり「設定した写真は一切加工しない」:
/// 枠（幅・高さ）に収めて角を丸めるだけ。**色・形・反転・映り込み・ぼかし・合成・透明度を付けない**
/// （`PassFaceWiringTests.testPhotoWindowIsUntouched` が、下の印の間の書き方を見張る）
struct PassFacePhoto: View {
    let photo: Photo?
    let width: CGFloat
    let height: CGFloat
    var corner: CGFloat = 0
    /// 写真が見られなくなった。写真は読まず、灰色の面に記号を置く（なぜ写真が無いかが分かる・2026-12-23 札 #1055）
    var gone = false
    /// 写真を押した（束の画面: 全面で見る）
    var onTap: (() -> Void)? = nil

    var body: some View {
        // PHOTO-WINDOW-BEGIN
        let window = Color.clear
            .frame(width: width, height: height)
            .overlay {
                if gone {
                    PhotoGoneWindow()
                } else if let photo {
                    DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                           aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                           alignment: photo.gridAlignment)
                } else {
                    WebTheme.surface
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
        // PHOTO-WINDOW-END
        if let onTap {
            window
                .contentShape(Rectangle())
                .onTapGesture(perform: onTap)
        } else {
            window
        }
    }
}

/// 見られなくなった写真の窓（板 PassViewerGone: 灰色の面の真ん中に 24 の記号）
private struct PhotoGoneWindow: View {
    var body: some View {
        WebTheme.surface4.overlay { PhotoGoneIcon(size: 24, ground: WebTheme.surface4) }
    }
}

/// 「写真がもう無い」の記号（写真の絵に斜めの線）。SF Symbols に同じ形が無いので、写真の印に線を重ねる
struct PhotoGoneIcon: View {
    let size: CGFloat
    /// 線の両わきを抜く色（置く地の色）
    let ground: Color

    var body: some View {
        Image(systemName: "photo")
            .font(.system(size: size * 0.8))
            .overlay { slash.stroke(ground, lineWidth: size * 0.2) }
            .overlay { slash.stroke(WebTheme.text3, style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round)) }
            .foregroundStyle(WebTheme.text3)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var slash: Path {
        Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: size * 0.95, y: size * 0.85))
        }
    }
}
