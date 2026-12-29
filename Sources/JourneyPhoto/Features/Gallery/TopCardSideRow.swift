import SwiftUI

/// ホームの上の札の「左に字、右にボタン」の並び（旅行プランの札、今週のお題）。
/// 字が大きいとき（xxLarge から）と、画面が狭くて字に `textMinimum` が残らないとき（幅 320）は、ボタンを字の下へ送る
struct TopCardSideRow<Texts: View, Side: View>: View {
    @ViewBuilder let texts: Texts
    @ViewBuilder let button: Side
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 右にボタンを置いてよい、字の幅の下限（題の「行きたい場所 8か所」が 0.8 までの縮みで入る）
    nonisolated static var textMinimum: CGFloat { 140 }

    nonisolated static func stacks(_ size: DynamicTypeSize) -> Bool { size > .xLarge }

    var body: some View {
        if Self.stacks(typeSize) {
            stacked.viewTypeBoundary()
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: JPSpace.xs) {
                    texts
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(idealWidth: Self.textMinimum)
                    button
                }
                .viewTypeBoundary()
                stacked.viewTypeBoundary()
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            texts
            button
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TopCardSideRow
        typealias D = ViewTypeDepth
        return [
            ("TopCardSideRow.body", V.Body.self),
            ("TopCardSideRow.stacked", D.type { (v: V) in v.stacked }),
        ]
    }
}
