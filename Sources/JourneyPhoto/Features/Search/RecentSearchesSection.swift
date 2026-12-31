import SwiftUI

/// 探すの欄が空の間に、候補のいちばん上に出す「最近の検索」（`RecentSearchesStore`）。
///
/// - 言葉は白、時計の印と × は text-3。AI に頼んだ文は出さない（`RecentSearchesStore.searchWords`）
/// - 見出しは小さい副文（発見の段より前に出しゃばらない）。行・×・「すべて消す」の当たりは 44pt
/// - 確かめずに消す（取り返しの付かない操作ではない）
struct RecentSearchesSection: View {

    let words: [String]
    var onPick: (String) -> Void
    var onRemove: (String) -> Void
    var onRemoveAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("最近の検索", "Recent searches"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onRemoveAll) {
                    Text(L("すべて消す", "Clear all"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("最近の検索をすべて消す", "Clear all recent searches"))
                .accessibilityIdentifier("search.recent.clearAll")
            }
            ForEach(words, id: \.self) { word in
                row(word)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityIdentifier("search.recent")
    }

    private func row(_ word: String) -> some View {
        HStack(spacing: JPSpace.s) {
            Button { onPick(word) } label: {
                HStack(spacing: JPSpace.s) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.subheadline)
                        .foregroundStyle(WebTheme.text3)
                        // 下に続く候補の行（印の枠 40）と、字の頭をそろえる（板 SearchSuggestBlank）
                        .frame(width: 40)
                        .accessibilityHidden(true)
                    Text(word)
                        .font(.subheadline)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("\(word)で探す", "Search for \(word)"))
            .accessibilityIdentifier("search.recent.word")

            Button { onRemove(word) } label: {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("「\(word)」を最近の検索から消す", "Remove \"\(word)\" from recent searches"))
            .accessibilityIdentifier("search.recent.remove")
        }
    }
}
