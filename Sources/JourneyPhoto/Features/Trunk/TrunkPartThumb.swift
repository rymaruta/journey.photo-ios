import SwiftUI

/// 部品の絵の控え。「中身と確率」は 108 点を並べるので、1点を1度だけ描いて画像で持つ。
/// 画面が持つので、画面を閉じると消える（メモリが足りないときは `NSCache` が先に捨て、見えたときに描き直す）
@MainActor
final class TrunkPartThumbs {
    /// 部品の枠と、影のために外へ取る余白
    nonisolated static let size = 84.0, margin = 6.0

    /// `NSCache` に入れるための箱
    private final class Kept {
        let image: Image
        init(_ image: Image) { self.image = image }
    }

    private let cache = NSCache<NSString, Kept>()

    func has(_ part: TrunkPart) -> Bool { cache.object(forKey: part.id as NSString) != nil }

    func image(_ part: TrunkPart) -> Image? {
        if let made = cache.object(forKey: part.id as NSString) { return made.image }
        let made = TrunkPerfMeter.measure("PartThumb") {
            TrunkPartView(part: part, size: Self.size).padding(Self.margin).picture()
        }
        guard let made else { return nil }
        cache.setObject(Kept(made), forKey: part.id as NSString)
        return made
    }
}

/// 並べる部品1点。見えた分だけ、`order` の順に1コマずつずらして描く（一度に描くと送りが引っかかる）
struct TrunkPartThumb: View {
    let part: TrunkPart
    let order: Int
    let thumbs: TrunkPartThumbs
    var size = TrunkPartThumbs.size

    @State private var image: Image?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: size)
            .overlay {
                if let image {
                    image.resizable()
                        .scaleEffect(1 + 2 * TrunkPartThumbs.margin / TrunkPartThumbs.size)
                        .transition(.opacity)
                }
            }
            // 鍵の絵だけ、96 の枠の左に寄っている
            .offset(x: part.kind == .key ? (48 - TrunkOdds.artBox(part).midX) * size / 96 : 0)
            .accessibilityHidden(true)
            .task {
                guard image == nil else { return }
                if !thumbs.has(part) {
                    try? await Task.sleep(for: .milliseconds(16 * order))
                    // 描く前に送り過ぎたら、次に見えたときに描く
                    guard !Task.isCancelled else { return }
                }
                let made = thumbs.image(part)
                withAnimation(.easeOut(duration: 0.12)) { image = made }
            }
    }
}
