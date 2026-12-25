import SwiftUI
import UIKit

/// 今日撮った写真の札の「ストーリーにする」（板 43f・`TodayStory`）。「あとで」の場所に置く線のボタン。
///
/// 束が2つ以上なら押すとメニュー（場所ごとの束と「今日の写真ぜんぶ」。小さな絵、名前、枚数）、1つならすぐ開く。
/// 選んだ束は `onPick` で返し、作る画面を開くのはホーム（`HomeTopCardView`）
struct HomeTodayStoryButton: View {

    let choices: [TodayStory.Choice]
    let onPick: (TodayStory.Choice) -> Void

    /// メニューの小さな絵（束の1枚目・角を丸めた正方形）。読めるまではアイコン
    @State private var covers: [String: UIImage] = [:]

    var body: some View {
        Group {
            if choices.count > 1 {
                Menu {
                    Section(TodayStory.menuTitle) {
                        ForEach(choices) { choice in
                            Button { onPick(choice) } label: { row(choice) }
                        }
                    }
                } label: { face.viewTypeBoundary() }
                .menuOrder(.fixed)
            } else {
                Button { if let only = choices.first { onPick(only) } } label: { face.viewTypeBoundary() }
                    .disabled(choices.isEmpty)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TodayStory.buttonTitle)
        .accessibilityHint(TodayStory.buttonHint(choices: choices.count))
        .accessibilityIdentifier("home.todayDraft.story")
        .task(id: choices.compactMap(\.cover).joined(separator: "|")) { await loadCovers() }
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeTodayStoryButton
        typealias D = ViewTypeDepth
        return [
            ("HomeTodayStoryButton.body", V.Body.self),
            ("HomeTodayStoryButton.face", D.type { (v: V) in v.face }),
        ]
    }

    /// 線のボタン（「あとで」と同じ形・板 43f はストーリーの「＋」の印つき）
    private var face: some View {
        Label {
            Text(TodayStory.buttonTitle).lineLimit(1).minimumScaleFactor(0.85)
        } icon: {
            Image(systemName: "plus.circle.dashed")
        }
        .jpPillButton(.outline, height: JPHeight.primaryButton)
    }

    /// メニューの1行（題は名前、下の字は枚数）
    private func row(_ choice: TodayStory.Choice) -> some View {
        Label {
            Text(choice.title)
            Text(TodayStory.countLabel(choice))
        } icon: {
            if let id = choice.cover, let image = covers[id] {
                // メニューは絵を字の色で塗り替えるので、元の色のまま描く
                Image(uiImage: image).renderingMode(.original)
            } else {
                Image(systemName: choice.kind == .all ? "square.grid.2x2" : "mappin.and.ellipse")
            }
        }
    }

    private func loadCovers() async {
        for id in Set(choices.compactMap(\.cover)) where covers[id] == nil {
            let source: UIImage?
            if let sample = DevelopPreview.image(for: id) {
                source = sample
            } else {
                source = await LibraryThumbnails.shared.image(for: id, pixels: Self.side * 3)
            }
            if Task.isCancelled { return }
            if let source { covers[id] = Self.rounded(source) }
        }
    }

    /// メニューの絵の一辺（pt・板 43f の 36）
    private static let side: CGFloat = 36

    /// 真ん中を正方形に切り、角を丸める（メニューの絵は切り抜きの形を持てないので、絵そのものを丸める）
    private static func rounded(_ image: UIImage) -> UIImage {
        let size = CGSize(width: side, height: side)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 8).addClip()
            let scale = max(side / max(image.size.width, 1), side / max(image.size.height, 1))
            let w = image.size.width * scale, h = image.size.height * scale
            image.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
    }
}
