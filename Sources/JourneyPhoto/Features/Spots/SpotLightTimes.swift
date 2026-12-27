import SwiftUI

/// 「おすすめの時間」の札の、日付の送りと朝夕の時刻（中身は `SpotLight`）。
///
/// - 日付は前後に送れる。旅の日を見ているときは、日付の横に「旅の2日目」
/// - ふつうの日は朝と夕を横に並べた**表**。ゴールデンアワーとブルーアワーの行の頭の色が、上の帯の色の見本を兼ねる
/// - 横に入らないとき（大きな文字、狭い画面）と、朝と夕がそろわない日（白夜、極夜の前後）は、1行ずつ並べる
struct SpotLightTimes: View {
    let sheet: SpotLight.Sheet
    /// 見ている日（今日から何日先か）
    let offset: Int
    var planDay: SpotLight.PlanDay? = nil
    @Binding var pickedOffset: Int?

    @Environment(\.dynamicTypeSize) private var typeSize

    /// 矢印の当たり（44）の内側の余白ぶん左右に広げ、矢印の印を札の中の字の端に近づける
    private static let arrowInset: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            dateBar.viewTypeBoundary()
            if !typeSize.isAccessibilitySize, let rows = SpotLight.table(sheet.blocks) {
                ViewThatFits(in: .horizontal) {
                    table(rows).viewTypeBoundary()
                    list.viewTypeBoundary()
                }
            } else {
                list.viewTypeBoundary()
            }
            Text(SpotLight.note(sheet.timeZone))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("spot.official.light")
    }

    // MARK: - 日付

    /// 日付を送る帯: ‹ 10月3日（土） 今日 ›。矢印・「今日」は当たり 44pt（label の内側で取る）。
    /// 日付は**切らない**（年付きでも折り返す）。アクセシビリティの大きさでは日付を上の行に出し、
    /// 矢印と「今日」をその下に並べる
    @ViewBuilder
    private var dateBar: some View {
        let date = dateText
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            .accessibilityIdentifier("spot.official.light.date")
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                date
                HStack(spacing: 4) {
                    stepButton(-1)
                    stepButton(1)
                    Spacer(minLength: 8)
                    todayButton
                }
                .padding(.leading, -Self.arrowInset)
            }
        } else {
            HStack(spacing: 4) {
                stepButton(-1)
                date
                stepButton(1)
                Spacer(minLength: 0)
                todayButton
            }
            .padding(.leading, -Self.arrowInset)
        }
    }

    private var dateText: Text {
        let date: Text = Text(SpotLight.dateLabel(sheet.ymd, offset: offset, todayYMD: sheet.todayYMD))
            .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.foreground)
        guard let note = SpotLight.planDayNote(planDay, showing: sheet.ymd) else { return date }
        return date + Text("\u{2002}\(note)").font(JPFont.caption).foregroundStyle(WebTheme.text3)
    }

    /// 前の日（-1）・次の日（+1）の矢印。当たりは 44pt
    private func stepButton(_ step: Int) -> some View {
        let atEdge = step < 0 ? offset <= -SpotLight.maxOffset : offset >= SpotLight.maxOffset
        return Button {
            pickedOffset = min(max(offset + step, -SpotLight.maxOffset), SpotLight.maxOffset)
        } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(WebTheme.foreground)
        .disabled(atEdge)
        .accessibilityLabel(step < 0 ? L("前の日", "Previous day") : L("次の日", "Next day"))
        .accessibilityIdentifier(step < 0 ? "spot.official.light.prev" : "spot.official.light.next")
    }

    /// 今日でないときだけ「今日」に戻す文字ボタン（黒地の上の手がかり＝真鍮）。
    /// 当たり 44pt は label の内側（frame＋contentShape）で取る——Button の外に付けた frame は当たりにならない
    @ViewBuilder
    private var todayButton: some View {
        if offset != 0 {
            Button {
                pickedOffset = 0
            } label: {
                Text(L("今日", "Today"))
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(WebTheme.accent)
            .accessibilityLabel(L("今日に戻す", "Back to today"))
            .accessibilityIdentifier("spot.official.light.today")
        }
    }

    // MARK: - 表（ふつうの日）

    /// 左に名前、右に朝と夕の時刻。読み上げは時刻ごとに「日の出 6:58 東南東 118°」と読むので、見出しは読まない
    private func table(_ rows: [SpotLight.TableRow]) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 8) {
            GridRow {
                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                columnTitle(L("朝", "Morning")).accessibilityHidden(true)
                columnTitle(L("夕", "Evening")).accessibilityHidden(true)
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    rowLabel(row.label, kind: SpotLight.kind(of: row.morning), font: JPFont.caption)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                    cell(row.morning, part: L("朝", "Morning"))
                    cell(row.evening, part: L("夕", "Evening"))
                }
            }
        }
    }

    private func columnTitle(_ text: String) -> some View {
        Text(text).font(JPFont.caption).foregroundStyle(WebTheme.text3)
    }

    /// 時刻と、日の出と日の入りだけ方角
    private func cell(_ row: SpotLight.Row, part: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(SpotLight.shortClock(row.value))
                .font(JPFont.mono(13, medium: true, relativeTo: .footnote))
                .foregroundStyle(WebTheme.foreground)
            if let detail = row.detail {
                Text(detail)
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([SpotLight.kind(of: row) == nil ? nil : part, row.label, SpotLight.shortClock(row.value), row.detail]
            .compactMap { $0 }.joined(separator: " "))
    }

    /// 名前。光の時間帯なら、頭に帯と同じ色の見本
    private func rowLabel(_ text: String, kind: SpotLight.LightSpan.Kind?, font: Font) -> some View {
        HStack(spacing: 5) {
            if let kind {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(kind == .golden ? WebTheme.accent : SpotDayBandView.blue)
                    .frame(width: 10, height: 10)
            }
            Text(text).font(font).foregroundStyle(WebTheme.text2)
        }
    }

    // MARK: - 1行ずつの並び

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(sheet.blocks.enumerated()), id: \.offset) { _, block in
                VStack(alignment: .leading, spacing: 6) {
                    columnTitle(block.title)
                    ForEach(Array(block.rows.enumerated()), id: \.offset) { _, row in
                        listRow(row).viewTypeBoundary()
                    }
                }
            }
        }
    }

    /// 1行（名前・方角・時刻）。アクセシビリティの大きさでは縦に積む（横に並べると時刻が切れる・折れる）
    @ViewBuilder
    private func listRow(_ row: SpotLight.Row) -> some View {
        let label = rowLabel(row.label, kind: SpotLight.kind(of: row), font: JPFont.body)
        let detail = row.detail.map {
            Text($0).font(JPFont.mono(13, relativeTo: .footnote)).foregroundStyle(WebTheme.text3)
        }
        let value = Text(SpotLight.shortClock(row.value))
            .font(JPFont.mono(15, medium: true, relativeTo: .subheadline))
            .foregroundStyle(WebTheme.foreground)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                label
                value.fixedSize(horizontal: false, vertical: true)
                if let detail { detail }
            }
            .accessibilityElement(children: .combine)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                label
                Spacer(minLength: 8)
                if let detail { detail }
                value.multilineTextAlignment(.trailing)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

extension SpotLightTimes {
    /// `ScreenTypeStackTests` が深さを測る部品（`OfficialSpotView.typeSegments` に並べる）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SpotLightTimes
        typealias D = ViewTypeDepth
        return [
            ("SpotLightTimes.body", V.Body.self),
            ("SpotLightTimes.dateBar", D.type { (v: V) in v.dateBar }),
            ("SpotLightTimes.table", D.type { (v: V, r: [SpotLight.TableRow]) in v.table(r) }),
            ("SpotLightTimes.list", D.type { (v: V) in v.list }),
            ("SpotLightTimes.listRow", D.type { (v: V, r: SpotLight.Row) in v.listRow(r) }),
        ]
    }
}
