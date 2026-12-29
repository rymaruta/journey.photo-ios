import SwiftUI

/// 見直しの画面の写真の並べ方。**写真は切らない**（2026-12-28 owner）: 段の高さをそろえ、幅は写真の形で分ける
/// （`EditorialLayout.pickRows`）。前は3列の正方形に切っていて、縦長の写真の上下が見えないまま選んでいた
enum TripDraftGrid {
    static let spacing: CGFloat = JPSpace.s
    static let corner: CGFloat = JPRadius.s
}

/// 場所の題と枚数
struct TripDraftHeading: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(L("\(count)枚", "\(count)"))
                .font(JPFont.mono(12, relativeTo: .caption))
                .foregroundStyle(WebTheme.text3)
            Spacer(minLength: 0)
        }
    }
}

/// 1つの場所の写真（題と枚数、写真の段）
struct TripDraftSectionView: View {

    let title: String
    let stacks: [SimilarShots.Stack]
    @Binding var board: TripReviewBoard
    let onCompare: (SimilarShots.Stack) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TripDraftHeading(title: title, count: stacks.reduce(0) { $0 + $1.ids.count })
            TripDraftRows(title: title, stacks: stacks, board: $board, onCompare: onCompare)
        }
        .padding(.horizontal, JPSpace.gutter)
    }
}

/// 写真の段。束の枚数は、段のすぐ下に写真と同じ幅で置く（写真には字を重ねない）
struct TripDraftRows: View {

    let title: String
    let stacks: [SimilarShots.Stack]
    @Binding var board: TripReviewBoard
    let onCompare: (SimilarShots.Stack) -> Void

    /// 段の組み（束の上に見せている写真が替わったときだけ組み直す。1枚押すたびに、数千枚を組み直さない）
    @State private var memo = DerivedMemo<[String], Rows>()

    private struct Rows {
        let rows: [EditorialLayout.PickRow]
        /// 上の1枚 → 束と、何番目か
        let byTop: [String: (number: Int, stack: SimilarShots.Stack)]
    }

    private var layout: Rows {
        // 段の組みは、束の上に見せている写真の形で決まる（束の中身は、上の1枚が同じでも替わりうるので枚数も鍵に入れる）
        let tops = stacks.map { board.top(of: $0) }
        return memo.value(for: zip(tops, stacks).map { "\($0)#\($1.id)#\($1.ids.count)" }) {
            Rows(rows: EditorialLayout.pickRows(tops, ratios: board.ratios),
                 byTop: Dictionary(zip(tops, stacks).enumerated().map { ($1.0, (number: $0 + 1, stack: $1.1)) },
                                   uniquingKeysWith: { a, _ in a }))
        }
    }

    var body: some View {
        let layout = layout
        let byTop = layout.byTop
        // 見えてきた段から作る。1つの場所に数千枚ある旅（観光スポットに当たらない写真など）で、全部の絵を一度に読まない
        LazyVStack(alignment: .leading, spacing: TripDraftGrid.spacing) {
            ForEach(layout.rows) { row in
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    PhotoRowLayout(shape: row.shape, gap: TripDraftGrid.spacing) {
                        ForEach(row.ids, id: \.self) { id in
                            if let item = byTop[id] { tile(item.stack, number: item.number) }
                        }
                    }
                    if row.ids.contains(where: { byTop[$0]?.stack.isStack == true }) {
                        PhotoCaptionLayout(shape: row.shape, gap: TripDraftGrid.spacing) {
                            ForEach(row.ids, id: \.self) { id in countLine(byTop[id]?.stack) }
                        }
                        // 枚数は束の読み上げ（「似た写真 4枚」）が言う
                        .accessibilityHidden(true)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ stack: SimilarShots.Stack, number: Int) -> some View {
        if stack.isStack {
            TripDraftStackTile(stack: stack, place: title, number: number, board: $board) {
                board.touch()
                onCompare(stack)
            }
        } else {
            single(stack.best, number: number)
        }
    }

    private func countLine(_ stack: SimilarShots.Stack?) -> some View {
        Text(stack.map { $0.isStack ? TripAlbumDraft.stackBadge(count: $0.ids.count, selected: board.count(in: $0)) : " " } ?? " ")
            .font(JPFont.mono(12, relativeTo: .caption))
            .foregroundStyle(WebTheme.text2)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func single(_ id: String, number: Int) -> some View {
        let isOn = board.selected.contains(id)
        return Button { board.toggle(id) } label: {
            TripDraftPhoto(id: id, isOn: isOn)
                .overlay(alignment: .topTrailing) { TripDraftMark(isOn: isOn).padding(6) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("\(title)の写真 \(number)枚目", "\(title), photo \(number)"))
        .accessibilityValue(isOn ? L("載せる", "Will post") : L("載せない", "Won't post"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("tripDraft.photo")
    }
}

/// 似た写真の束。後ろに重なった縁（枚数は段の下・`TripDraftRows`。写真の上には選んだ印だけ・2026-12-28 owner「写真に字を重ねない」）。押すと見くらべる画面、右上の印を押すと載せる・外す、
/// 長押しと読み上げの操作でも同じことができる
struct TripDraftStackTile: View {

    let stack: SimilarShots.Stack
    let place: String
    let number: Int
    @Binding var board: TripReviewBoard
    let onOpen: () -> Void

    private var picked: Int { board.count(in: stack) }
    private var isOn: Bool { picked > 0 }
    private var toggleTitle: String { isOn ? TripAlbumDraft.skipLabel : TripAlbumDraft.postLabel }
    private var spokenName: String {
        L("\(place)の写真 \(number)つ目、似た写真 \(stack.ids.count)枚",
          "\(place), photo \(number), \(Plural.count(stack.ids.count, "similar photo"))")
    }
    private var spokenState: String {
        isOn ? L("\(picked)枚を載せる", "Will post \(picked)") : L("載せない", "Won't post")
    }

    var body: some View {
        Button(action: onOpen) {
            TripDraftPhoto(id: board.top(of: stack), isOn: isOn)
                .background { edge }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: onOpen) { Label(TripAlbumDraft.compareLabel, systemImage: "rectangle.on.rectangle") }
            Button { board.toggle(stack) } label: { Label(toggleTitle, systemImage: isOn ? "minus.circle" : "checkmark.circle") }
        }
        .accessibilityLabel(spokenName)
        .accessibilityValue(spokenState)
        .accessibilityHint(TripAlbumDraft.compareLabel)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityAction(named: toggleTitle) { board.toggle(stack) }
        .accessibilityIdentifier("tripDraft.stack")
        // 印は 44pt の別のボタン（束を開かずに、1回で外せる）。読み上げは上の操作が同じことをするので読ませない
        .overlay(alignment: .topTrailing) {
            Button { board.toggle(stack) } label: {
                TripDraftMark(isOn: isOn)
                    .padding(6)
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget, alignment: .topTrailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
    }

    /// 後ろに重なった1枚の縁（板: 3度傾けて上に少しのぞく）
    private var edge: some View {
        RoundedRectangle(cornerRadius: TripDraftGrid.corner)
            .fill(Color.white.opacity(0.28))
            .padding(.horizontal, 4)
            .offset(y: -4)
            .rotationEffect(.degrees(3))
    }
}

/// 並びの1枚（枠は写真の形・`PhotoRowLayout`）。外している写真は薄くする。下に黒を敷くので、薄くしても束の縁は透けない
private struct TripDraftPhoto: View {
    let id: String
    let isOn: Bool

    var body: some View {
        Color.black
            .overlay { LibraryShotImage(id: id, side: 180).opacity(isOn ? 1 : 0.35) }
            .clipShape(RoundedRectangle(cornerRadius: TripDraftGrid.corner))
            .contentShape(Rectangle())
    }
}

/// 右上の印: 選んでいれば白の丸に墨のチェック、外していれば白の輪。
/// 2026-12-12 判断: 写真の上なので真鍮を置かない（板: 写真の上は白だけ）。`InspiredPickerView` の選んだ印と同じ形
struct TripDraftMark: View {
    let isOn: Bool
    var side: CGFloat = 20

    var body: some View {
        if isOn {
            Image(systemName: "checkmark")
                .font(.system(size: side * 0.55, weight: .bold))
                .foregroundStyle(WebTheme.accentText)
                .frame(width: side, height: side)
                .background(Color.white, in: Circle())
        } else {
            Circle()
                .strokeBorder(Color.white.opacity(0.8), lineWidth: 1.5)
                .background(Circle().fill(Color.black.opacity(0.3)))
                .frame(width: side, height: side)
        }
    }
}

/// 写真を選んでいる間の骨組み。一言と場所の題の高さを空けておき、写真が出たときに格子が上下に動かない
struct TripDraftSkeleton: View {
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(" ").font(JPFont.screenTitle)
                Text(" ").font(JPFont.caption)
                Text(" ").font(JPFont.caption)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(" ").font(JPFont.rowTitle)
                JPLoadingState(kind: .photoGrid(count: count, spacing: TripDraftGrid.spacing, corner: TripDraftGrid.corner))
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, 12)
        .accessibilityIdentifier("tripDraft.skeleton")
    }
}
