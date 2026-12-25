import SwiftUI

/// 探すの絞り込みの札（種類・カテゴリ・タグ・季節と時間帯）。2026-12-24 に `SearchView.swift` から分けた（札 #1059）。
extension SearchView {

    /// 種類（板 11 の「すべて／写真／人／タグ／撮影地」）。
    /// **いまの検索の中身を種類で絞る**（`SearchScope`）——新しい検索は増やさない
    var scopeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchScope.allCases) { scope in
                    PillChip(title: scope.label, selected: model.scope == scope) {
                        model.select(scope: scope)
                    }
                    // UI テストが「字を打つ前は出ない」を見る所（2026-11-16 A10）
                    .accessibilityIdentifier("search.scope.\(scope.rawValue)")
                }
            }
            .padding(.horizontal, 16)
        }
        // 札の押せる余白（上下 4）の分だけ詰め、並びの見た目の間隔は前のまま
        .padding(.vertical, -PillChip.tapSlack)
    }

    /// カテゴリ（モック9-2 の丸い札）。**絵はその分類でいちばん人気の1枚**
    /// ——決め打ちの絵を持たないので、写真が増えれば札の顔も変わる。
    /// **「すべて」を先頭に置く**（戻れない絞り込みを作らない）
    var categoryChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                circleChip(label: L("すべて", "All"), selected: model.category == nil) {
                    model.select(category: nil)
                } face: {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(model.category == nil ? WebTheme.accentText : WebTheme.muted2)
                }

                ForEach(model.categoryCovers) { item in
                    let selected = model.category.map {
                        CategoryChoices.isChosen(current: $0, choice: item.category)
                    } ?? false
                    circleChip(label: Labels.Category.name(item.category), selected: selected) {
                        model.select(category: item.category)
                    } face: {
                        DownsampledRemoteImage(url: item.cover.gridImageURL, contentMode: .fill,
                                               aspectRatio: item.cover.aspectRatio.map { CGFloat($0) },
                                               alignment: item.cover.gridAlignment,
                                               assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 2)
        }
    }

    /// 丸い札。選んでいる間は**白い輪**で囲む（色だけだと分かりにくい）
    private func circleChip<Face: View>(label: String, selected: Bool,
                                        action: @escaping () -> Void,
                                        @ViewBuilder face: () -> Face) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                face()
                    .frame(width: 56, height: 56)
                    .background(selected ? AnyShapeStyle(WebTheme.foreground)
                                         : AnyShapeStyle(WebTheme.surface),
                                in: Circle())
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(
                        selected ? WebTheme.foreground : WebTheme.hairline,
                        lineWidth: selected ? 2.5 : 1))
                Text(label)
                    .font(.caption)
                    .foregroundStyle(selected ? WebTheme.foreground : WebTheme.text2)
                    .lineLimit(1)
            }
            .frame(width: 68)
            .contentShape(Rectangle())
            .viewTypeBoundary()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// タグ。**枚数を添える**（押す前に手応えが分かる）
    var tagChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 0枚のチップは出さない。**ただし選んでいるものは残す**——カテゴリで
                // 0 になったとき、押して外す手立てが消える
                ForEach(model.tagChips.filter { $0.count > 0 || TagChoices.key(searched) == TagChoices.key($0.tag) },
                        id: \.tag) { item in
                    // v2（2026-10-14・Search の板の県のチップ）: 共通のチップに、枚数を灰の等幅で添える。
                    // 以前はここだけ自前の大きい札（42 前後）で、枚数も同じ字の色だった
                    PillChip(title: item.tag, count: item.count,
                             selected: TagChoices.key(searched) == TagChoices.key(item.tag)) {
                        // タグのチップは送ったのと同じ（すぐ結果・札 #662）
                        setSearched(TagChoices.key(searched) == TagChoices.key(item.tag) ? "" : item.tag)
                    }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
        // 札の押せる余白（上下 5）の分だけ詰め、並びの見た目の間隔は前のまま
        .padding(.vertical, -PillChip.tapSlack)
    }

    /// 種類のチップを出すか（2026-11-16 判断 A10）。季節・時間帯と同じく**0件の間は畳み**、選んでいる種類があれば外せるよう残す
    nonisolated static func showsCategoryChips(zeroHit: Bool, categoryChosen: Bool) -> Bool {
        !zeroHit || categoryChosen
    }

    /// 季節・時間帯のチップを出すか。**0件の間は畳む**（チップの列が0件の文をキーボードの裏へ押し下げていた）。
    /// ただし季節・時間帯を選んでいる間は残す（外す手立てを消さない）
    nonisolated static func showsTimeChips(zeroHit: Bool, timeFilterEmpty: Bool) -> Bool {
        !zeroHit || !timeFilterEmpty
    }

    /// 季節と時間帯の札（2026-10-03・戦略の計画6）。**1列に 春 夏 秋 冬 ｜ 朝 日中 夕 夜**。
    ///
    /// 札は板の「絞り込み」の丸チップ（`PillChip`・選ぶと白塗り）。季節と時間帯は**1つずつ選べて、
    /// 重ねられる**（「秋」＋「夕」＝秋の夕方）。押し直すと外す。2つの群の間には細い縦線を置き、
    /// 読み上げは「季節 秋」「時間帯 夕」と群の名前から言う（字だけでは「夕」が何の札か分からない）
    var shootingTimeChips: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ShootingTime.Season.allCases) { season in
                        PillChip(title: season.label, selected: model.timeFilter.season == season) {
                            model.select(season: season)
                        }
                        .accessibilityLabel(L("季節 \(season.label)", "Season: \(season.label)"))
                        .accessibilityIdentifier("search.season.\(season.rawValue)")
                    }
                    Rectangle()
                        .fill(WebTheme.line)
                        .frame(width: JPStroke.hairline, height: 20)
                        .padding(.horizontal, 2)
                        .accessibilityHidden(true)
                    ForEach(ShootingTime.DayPart.allCases) { part in
                        let selected = model.timeFilter.dayPart == part
                        // 当たる写真も撮影地も無い時間帯は薄く出して押せなくする（選んでいる札は外せるよう残す）
                        let usable = selected || availableDayParts.contains(part)
                        PillChip(title: part.label, selected: selected) {
                            model.select(dayPart: part)
                        }
                        .disabled(!usable)
                        .opacity(usable ? 1 : 0.35)
                        .accessibilityLabel(L("時間帯 \(part.label)（\(part.hours)）", "Time of day: \(part.label) (\(part.hours))"))
                        .accessibilityIdentifier("search.dayPart.\(part.rawValue)")
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, -PillChip.tapSlack)

            // 条件を選んだときだけ表示。横スクロールしなくても解除できるよう固定する。
            if !model.timeFilter.isEmpty {
                Button {
                    model.clearTimeFilter()
                } label: {
                    // 🔴 2026-10-14: 字が墨（`accentText` #07090A）で、黒地の上で見えなかった。
                    // 黒地の上の手がかりなので真鍮（CLAUDE.md の owner の好み「デザインの箇所は白より真鍮」）
                    Text(L("すべて解除", "Clear all"))
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .padding(.horizontal, 8)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("季節、時間帯の絞り込みをすべて解除", "Clear all season and time filters"))
                .accessibilityIdentifier("search.clearTimeFilters")
                .fixedSize()
                .padding(.trailing, 8)
            }
        }
    }
}
