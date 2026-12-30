import SwiftUI

/// 「旅のいま」の次の場所の札の1行（着く時刻の目安、移動、日の入りなど）
struct TripNowInfoLine: View {
    let text: String
    let symbol: String
    /// 行の数の上限。nil なら全部
    var limit: Int?

    var body: some View {
        Label {
            Text(text)
                .lineLimit(limit)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(WebTheme.text3)
        }
        .font(JPFont.body)
        .foregroundStyle(WebTheme.muted)
    }
}

/// 次の場所の札に添える、日程に書いたメモと、公式サイトで読んだ時間（2026-12-30）。**ある所だけ**。
/// どちらも2行まで（経路と「着いた」を画面の外へ押し出さない）。
/// 時間は本文と一緒に後から届くので、行の並びの最後に置く（上の行を動かさない）
struct TripNowStopNotes: View {
    let note: String?
    let hours: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// 大きな文字では、同じ文が倍ほどの行になる
    private var limit: Int { typeSize.isAccessibilitySize ? 4 : 2 }

    var body: some View {
        if let note {
            TripNowInfoLine(text: note, symbol: "text.bubble", limit: limit)
                .accessibilityIdentifier("tripNow.next.note")
        }
        if let hours { hoursLine(hours) }
    }

    /// 出どころは別の行に置く（長い時間を2行で切っても、出どころは消えない）
    private func hoursLine(_ hours: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(TripNow.hoursLine(hours))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(limit)
                    .fixedSize(horizontal: false, vertical: true)
                Text(TripNow.hoursSource)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        } icon: {
            Image(systemName: "door.left.hand.open").font(JPFont.body).foregroundStyle(WebTheme.text3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tripNow.next.hours")
    }
}
