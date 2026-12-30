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

/// 次の場所の札に添える文の行の上限。経路と「着いた」を画面の外へ押し出さない
private func noteLines(_ size: DynamicTypeSize) -> Int {
    // 大きな文字では、同じ文が倍ほどの行になる
    size.isAccessibilitySize ? 4 : 2
}

/// 次の場所の札に添える、日程に書いたメモ（2026-12-30）
struct TripNowNoteLine: View {
    let note: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        TripNowInfoLine(text: note, symbol: "text.bubble", limit: noteLines(typeSize))
            .accessibilityIdentifier("tripNow.next.note")
    }
}

/// 次の場所の札に添える、公式サイトで読んだ時間（2026-12-30）。**ある所だけ**。
/// 本文と一緒に後から届くので、**経路と「着いた」の下に置く**（押そうとしたボタンを下げない）。
/// 出どころは別の行に置く（長い時間を2行で切っても、出どころは消えない）
struct TripNowHoursLine: View {
    let hours: String

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(TripNow.hoursLine(hours))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.muted)
                    .lineLimit(noteLines(typeSize))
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
