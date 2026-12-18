import SwiftUI

/// 管理トップの「投稿の推移」（直近14日の日ごとの公開の投稿数・小さな棒の並び）。
///
/// 2026-12-18 判断（案 `iOS 管理画面案` の「投稿の推移」）:
/// - 棒は押して日を選ぶ（初めは今日）。選んだ日の数は棒の上に大きく、下の「この日の写真を見る」でその日の一覧へ行く
///   （押す回数: 管理画面 → 棒 → 見るの3回。今日の分は2回）。棒は幅が 44pt に届かないので、押す所は棒の列の全高にして、
///   確かな入口は下の 44pt のボタンに置く
/// - 色は選んだ日だけ真鍮（黒い地の上だけ）、ほかは縁の灰。数は SF の等幅数字
/// - 読み込み中は同じ高さの骨組み、読めなかったときは棒を出さず「—」（0 の棒を見せない）
/// - 数は読み込み済みの一覧から数えるだけ（通信なし・他人の写真は数だけで、画像も名前も出さない）
struct AdminTrendView: View {

    @ObservedObject var model: AdminPhotosModel
    /// 「この日の写真を見る」を押した
    let openDay: (Date) -> Void

    /// 選んだ日。nil は今日
    @State private var picked: Date?
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let barAreaHeight: CGFloat = 96

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                header
                content
            }
            .padding(JPSpace.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
            if let trend = model.trend, trend.dropped > 0 {
                Text(AdminTrendText.dropped(trend.dropped))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, JPSpace.xxs)
            }
        }
        .accessibilityIdentifier("admin.trend")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Text(AdminTrendText.title)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            Text(AdminTrendText.subtitle)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            skeleton
        case .loaded:
            if let trend = model.trend { chart(trend) }
        case .failed, .unavailable:
            // 読めなかった。0 の棒を出さない
            Text("—")
                .font(JPFont.figureLarge)
                .foregroundStyle(WebTheme.text3)
                .accessibilityLabel(AdminTrendText.unreadable)
        }
    }

    private var skeleton: some View {
        RoundedRectangle(cornerRadius: JPRadius.xs)
            .fill(WebTheme.surface4)
            .frame(maxWidth: .infinity)
            .frame(height: Self.barAreaHeight + 72)
            .accessibilityElement()
            .accessibilityLabel(L("読み込み中", "loading"))
    }

    // MARK: - 棒

    private func chart(_ trend: AdminPostTrend) -> some View {
        let calendar = model.context.calendar
        let today = trend.today?.start ?? Date()
        let selected = picked.flatMap { day in trend.days.first { calendar.isDate($0.start, inSameDayAs: day) } } ?? trend.today
        return VStack(alignment: .leading, spacing: JPSpace.s) {
            if let selected {
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(AdminTrendText.dayTitle(selected.start, today: today, calendar: calendar))
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                    Text(AdminTrendText.total(selected.count))
                        .font(JPFont.figureLarge)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("admin.trend.selected")
            }
            HStack(alignment: .bottom, spacing: typeSize.isAccessibilitySize ? 2 : 4) {
                ForEach(trend.days) { day in
                    bar(day, peak: trend.peak, selected: selected?.start == day.start, today: today, calendar: calendar)
                }
            }
            .frame(maxWidth: .infinity)
            if let selected {
                Button { openDay(selected.start) } label: {
                    Text(AdminTrendText.open).jpOutlineButton(.regular, fullWidth: true)
                }
                .buttonStyle(.plain)
                .disabled(selected.count == 0)
                .opacity(selected.count == 0 ? 0.4 : 1)
                .accessibilityIdentifier("admin.trend.open")
                if selected.count == 0 {
                    Text(AdminTrendText.noPosts)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
            }
        }
    }

    /// 1本。押せる所は棒の列の全高（日付の字まで）。0 の日も細い印を出して、日付の列を保つ
    private func bar(_ day: AdminPostTrend.Day, peak: Int, selected: Bool, today: Date, calendar: Calendar) -> some View {
        let ratio = CGFloat(day.count) / CGFloat(peak)
        return Button { picked = day.start } label: {
            VStack(spacing: JPSpace.xxs) {
                Spacer(minLength: 0)
                RoundedRectangle(cornerRadius: 3)
                    .fill(selected ? WebTheme.accent : WebTheme.outline)
                    .frame(height: max(day.count == 0 ? 2 : 6, Self.barAreaHeight * ratio))
                Text(AdminTrendText.dayNumber(day.start, calendar: calendar))
                    .font(JPFont.mono(12))
                    .foregroundStyle(selected ? WebTheme.text : WebTheme.text3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity)
            .frame(height: Self.barAreaHeight + 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(AdminTrendText.barLabel(day, today: today, calendar: calendar))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("admin.trend.bar")
    }
}
