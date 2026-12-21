import SwiftUI

/// 上限で止める欄の下に出す「あと12字」（`PostLimits.remainingNote`）。残りが2割を切るまでは何も出さない。
///
/// 2026-12-21 判断（細かい直し 10）: 形は旅行プランの「その日のことば」の数（`DayWords.counter`）にそろえた
/// （12pt の等幅数字・text-3・欄の右下）。プロフィールの編集、意見、通報で同じものを使う
struct RemainingCount: View {
    let text: String
    let limit: Int

    var body: some View {
        if let note = PostLimits.remainingNote(text, limit: limit) {
            Text(note)
                .font(JPFont.meta)
                .foregroundStyle(WebTheme.text3)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}
