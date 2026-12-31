import SwiftUI
import UIKit

/// 書き出し画像の見本を1枚ずつ出す画面（UI テストが絵を撮る・Debug のみ）。「次へ」で次の組み合わせ
struct GalleryPreviewPager: View {
    /// 目印の頭（`<identifier>.label`・`.card`・`.next`）
    let identifier: String
    let names: [String]
    let render: @MainActor (Int) async -> Data?

    @State private var index = 0
    @State private var image: UIImage?

    /// 起動の指定があるか。Release では必ず false
    static func isRequested(_ launchKey: String) -> Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: launchKey)
        #else
        return false
        #endif
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("\(index) \(names[index]) \(image.map { "\(Int($0.size.width))x\(Int($0.size.height))" } ?? "-") \(image == nil ? "…" : "ready")")
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .accessibilityIdentifier("\(identifier).label")
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(names[index])
                        .accessibilityIdentifier("\(identifier).card")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Button(L("次へ", "Next")) {
                image = nil
                index += 1
            }
            .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
            .disabled(index + 1 >= names.count)
            .accessibilityIdentifier("\(identifier).next")
        }
        .padding(.vertical, 8)
        .background(Color.black)
        .task(id: index) {
            let data = await render(index)
            guard !Task.isCancelled else { return }
            image = data.flatMap(UIImage.init(data:))
        }
    }
}
