import SwiftUI

/// 場所と場所の間の行の下の「途中に3か所 ›」。押すと寄れる所のシート（`TripViaSheet`）が開く。
/// 行の右には見込みと矢印と「i」が並んでいて入らないので、行の中の2段目に置く（幅と文字の大きさで形が変わらない）
struct TripViaLink: View {
    let leg: TripTravel.Leg
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: JPSpace.xxs) {
                Text(TripVia.linkLabel(count))
                    .font(JPFont.footnote.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(WebTheme.accent)
            // 番号の丸の右（見込みの字の頭）にそろえる
            .padding(.leading, TripStyle.stopNumberSide + JPSpace.s)
            .webTappable(width: false, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TripVia.linkSpoken(leg, count: count))
        .accessibilityHint(L("押すと、寄れる所の一覧を開きます", "Opens the list of places"))
        .accessibilityIdentifier("trip.via")
    }
}

/// 日程の区間の、途中で寄れる所を探す（主スレッドの外で。区間、台帳、入っている場所が変わったときだけ）
struct TripViaFinder: ViewModifier {
    let key: TripVia.Key
    @Binding var found: [String: [TripVia.Candidate]]

    func body(content: Content) -> some View {
        content.task(id: key) {
            let key = key
            let next = key.legs.isEmpty || key.index.isEmpty ? [:] : await OffMain.run { TripVia.find(key) }
            guard !Task.isCancelled, next != found else { return }
            found = next
        }
    }
}

/// 途中で寄れる所のシート。押すと2点の間に入り、もう一度押すと取り消す（「場所を足す」のシートと同じ動き）。
/// 開いたままなので続けて入れられる。押す回数は 行 → ＋ の2回
struct TripViaSheet: View {
    let target: TripVia.Target
    let rows: [TripVia.Row]
    /// 今の日程（親の下書き。入れるたびに親が書き換え、ここへ届き直す）
    let days: [TripDay]
    /// 入れる（入ったら true）
    let onAdd: (OfficialSpot) -> Bool
    let onUndo: (TripVia.Row) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    /// 写真を重ねた観光スポット（索引の行は写真を持たない）
    @State private var detailed: [String: OfficialSpot] = [:]
    /// このシートで入れた場所（取り消せるのはこれだけ）
    @State private var addedHere: [TripPlanSearch.Added] = []

    private var available: Bool { TripVia.span(target, in: days) != nil }
    private var isFull: Bool {
        days.indices.contains(target.day) && days[target.day].items.count >= TripPlanService.itemsPerDayMax
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                Text(TripVia.lead(target.leg))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
                notice
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        TripViaRow(row: row, spot: detailed[row.id] ?? row.spot, state: state(row), available: available,
                                   hint: TripVia.addHint(target.leg)) { tap(row) }
                    }
                }
                if rows.contains(where: { $0.extra != nil }) {
                    Text(TripVia.extraNote)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.l)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .webScreen()
        .jpSheetHeader(TripVia.title, closeIdentifier: "trip.via.close")
        .task { await loadPhotos() }
    }

    /// 入れられないわけ（いっぱいの日、開いている間に仲間が日程を変えた）
    @ViewBuilder
    private var notice: some View {
        if !available {
            JPStateBand(kind: .partial, title: TripVia.changedTitle, message: TripVia.changedNote)
        } else if isFull {
            JPStateBand(kind: .partial, title: TripPlanSearch.hint(dayCount: TripPlanService.itemsPerDayMax),
                        message: TripVia.fullNote)
        }
    }

    private func state(_ row: TripVia.Row) -> TripPlanSearch.RowState {
        TripPlanSearch.state(of: row.item, days: days, selectedDay: target.day, addedHere: addedHere)
    }

    private func tap(_ row: TripVia.Row) {
        let added = TripPlanSearch.Added(key: SavedSpotsTrip.itemKey(row.item), day: target.day)
        switch state(row) {
        case .open:
            if onAdd(row.spot) { addedHere.append(added) }
        case .added:
            onUndo(row)
            addedHere.removeAll { $0 == added }
        case .inPlan, .full:
            return
        }
    }

    private func loadPhotos() async {
        let spots = target.candidates.map(\.spot)
        let merged = await environment.spots.withDetails(spots, for: spots)
        guard !Task.isCancelled else { return }
        detailed = Dictionary(merged.map { ($0.spotId, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

/// 寄れる所の1行（写真 56、名前、県と市、増える時間、入れる印）。行のどこを押しても入る
private struct TripViaRow: View {
    let row: TripVia.Row
    let spot: OfficialSpot
    let state: TripPlanSearch.RowState
    /// 区間がまだ日程にあるか
    let available: Bool
    let hint: String
    let tap: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private static let photoSide: CGFloat = 56
    private static let minHeight: CGFloat = 72

    /// 入れた場所の取り消しは、区間が変わったあとでもできる
    private var locked: Bool {
        switch state {
        case .added: return false
        case .open: return !available
        case .inPlan, .full: return true
        }
    }

    var body: some View {
        let stateText = TripPlanSearch.stateLine(state)
        return Button(action: tap) {
            HStack(spacing: JPSpace.s) {
                SpotThumbTile(spot: spot, side: Self.photoSide)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.spot.name)
                        .font(JPFont.headline)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let region = row.spot.regionLabel {
                        Text(region)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if typeSize.isAccessibilitySize { extra }
                    if let stateText {
                        Text(stateText)
                            .font(JPFont.caption.weight(.semibold))
                            .foregroundStyle(state == .added ? WebTheme.accent : WebTheme.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize { extra }
                TripAddMark(state: state)
            }
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: Self.minHeight)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.5 : 1)
        .accessibilityLabel(TripVia.spoken(row))
        .accessibilityValue(stateText ?? "")
        .accessibilityAddTraits(state == .added ? .isSelected : [])
        .accessibilityHint(state == .added ? L("押すと取り消します", "Tap to undo") : hint)
        .accessibilityIdentifier("trip.via.row")
    }

    @ViewBuilder
    private var extra: some View {
        if let minutes = row.extra {
            Text(TripVia.extraLabel(minutes))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.accent)
                .fixedSize()
        }
    }
}
