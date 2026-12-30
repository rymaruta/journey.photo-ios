import SwiftUI

/// 帰着済みの旅行プランの頭の「おかえりなさい」の札（`TripHomecoming`・最高の案「新しい案」1・2026-12-21）。
///
/// 見た目はホームの旅の下書きの札（`HomeTripDraftCard`）にそろえる（カードの地、真鍮 35% の縁、真鍮の眉、明朝ではなく本文の字）。
/// 主ボタンは真鍮（黒い地の上の主ボタン）。端末の写真が読めるときは旅の日の写真の見直し、読めないときは1か所目の投稿
struct TripHomecomingCard: View {

    /// 写真の無い観光スポットの数
    let missing: Int
    /// 1か所目の名前（端末の写真が読めないときのボタンの字）
    let firstName: String?
    /// 端末の旅の日の写真の数。nil なら差し出さない（許可が無い、少ない）
    let libraryCount: Int?
    /// 出たらすぐ旅の写真の見直しを開くか（帰った次の日の知らせを押した）
    var opensNow = false
    let onPost: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(eyebrow: TripHomecoming.eyebrow)
                .foregroundStyle(WebTheme.accent)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(TripHomecoming.eyebrowSpoken)
                .accessibilityAddTraits(.isHeader)
            Text(TripHomecoming.line(missing: missing))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
            if let libraryCount {
                Text(TripHomecoming.libraryLine(count: libraryCount))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onPost) {
                Text(TripHomecoming.button(hasLibrary: libraryCount != nil, first: firstName)).jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tripPlan.homecoming.post")
        }
        .offerCard()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tripPlan.homecoming")
        .task(id: opensNow) {
            guard opensNow else { return }
            // 画面を積む動きの最中に出すと、見直しの画面が出ないことがある
            for _ in 0..<20 where ModalProbe.isTransitioning() {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            guard !Task.isCancelled, !ModalProbe.isPresenting() else { return }
            onPost()
        }
    }
}
