import SwiftUI

/// 見直しの画面の写真の並べ方（3列。板 Trv6New）。束の後ろに縁を重ねるぶん、すき間を空けて角を丸める
enum TripDraftGrid {
    static let spacing: CGFloat = JPSpace.s
    static let corner: CGFloat = JPRadius.s
    static var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: 3) }
}

/// 1つの場所の写真（題と枚数、3列の写真）
struct TripDraftSectionView: View {

    let section: TripReviewBoard.Section
    @Binding var board: TripReviewBoard
    let onCompare: (SimilarShots.Stack) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(section.place.name)
                    .font(JPFont.display(18, relativeTo: .headline))
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text(L("\(section.place.shotIds.count)枚", "\(section.place.shotIds.count)"))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
            }
            LazyVGrid(columns: TripDraftGrid.columns, spacing: TripDraftGrid.spacing) {
                ForEach(Array(section.stacks.enumerated()), id: \.element.id) { index, stack in
                    if stack.isStack {
                        TripDraftStackTile(stack: stack, place: section.place.name, number: index + 1, board: $board) {
                            board.touch()
                            onCompare(stack)
                        }
                    } else {
                        single(stack.best, number: index + 1)
                    }
                }
            }
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    private func single(_ id: String, number: Int) -> some View {
        let isOn = board.selected.contains(id)
        return Button { board.toggle(id) } label: {
            TripDraftPhoto(id: id, isOn: isOn)
                .overlay(alignment: .topTrailing) { TripDraftMark(isOn: isOn).padding(6) }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("\(section.place.name)の写真 \(number)枚目", "\(section.place.name), photo \(number)"))
        .accessibilityValue(isOn ? L("載せる", "Will post") : L("載せない", "Won't post"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("tripDraft.photo")
    }
}

/// 似た写真の束。後ろに重なった縁、写真の下に枚数（写真の上には選んだ印だけ・2026-12-28 owner「写真に字を重ねない」）。押すと見くらべる画面、右上の印を押すと載せる・外す、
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
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                TripDraftPhoto(id: board.top(of: stack), isOn: isOn)
                    .background { edge }
                countLine
            }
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

    private var countLine: some View {
        Text(TripAlbumDraft.stackBadge(count: stack.ids.count, selected: picked))
            .font(JPFont.mono(12, relativeTo: .caption))
            .foregroundStyle(WebTheme.text2)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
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

/// 並びの1枚（正方形）。外している写真は薄くする。下に黒を敷くので、薄くしても束の縁は透けない
private struct TripDraftPhoto: View {
    let id: String
    let isOn: Bool

    var body: some View {
        Color.black
            .aspectRatio(1, contentMode: .fit)
            .overlay { LibraryShotImage(id: id, side: 130).opacity(isOn ? 1 : 0.35) }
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
            Text(" ").font(JPFont.caption)
            VStack(alignment: .leading, spacing: 8) {
                Text(" ").font(JPFont.display(18, relativeTo: .headline))
                JPLoadingState(kind: .photoGrid(count: count, spacing: TripDraftGrid.spacing, corner: TripDraftGrid.corner))
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.vertical, 12)
        .accessibilityIdentifier("tripDraft.skeleton")
    }
}
