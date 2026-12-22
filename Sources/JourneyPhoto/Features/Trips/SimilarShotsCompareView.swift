import SwiftUI

/// 似た写真を大きく見くらべる画面（案6・2026-12-22）。束の写真を横に払い、「この写真にする」で1枚に決める。
/// 「この束から何枚も選ぶ」を押すと、写真を押して印を付けられる。
///
/// 印はその場で見直しの画面へ移すので、途中で閉じても選んだ写真は残る。ここからは何も送らない
struct SimilarShotsCompareView: View {

    let stack: SimilarShots.Stack
    @Binding var board: TripReviewBoard

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 見ている写真
    @State private var page: String
    /// 何枚も選んでいる
    @State private var several: Bool
    /// 読めなかった写真と、読み直した回数
    @State private var failed: Set<String> = []
    @State private var attempts: [String: Int] = [:]

    init(stack: SimilarShots.Stack, board: Binding<TripReviewBoard>) {
        self.stack = stack
        _board = board
        // いま上に置いている写真から始める。もう何枚も選んでいる束は、選ぶ形のまま開く
        _page = State(initialValue: board.wrappedValue.top(of: stack))
        _several = State(initialValue: board.wrappedValue.count(in: stack) > 1)
    }

    var body: some View {
        VStack(spacing: JPSpace.s) {
            TabView(selection: $page) {
                ForEach(stack.ids, id: \.self) { id in
                    pageView(id).tag(id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            caption
            buttons
        }
        .padding(.bottom, JPSpace.s)
        .background(Color.black)
        .jpSheetHeader(TripAlbumDraft.compareTitle(stack.ids.count), closeIdentifier: "similar.close", background: .black)
        .presentationBackground(Color.black)
        .jpSheetDetents([.fraction(0.86), .large])
        .sensoryFeedback(.selection, trigger: board.selected)
        // 別の写真へ送ったら、「上限です」の一言を下ろす
        .onChange(of: page) { _, _ in board.touch() }
    }

    // MARK: - 写真

    /// 大きな1枚（切らずに全部見せる）。読めなければ、その場でもう一度読める
    private func pageView(_ id: String) -> some View {
        let isOn = board.selected.contains(id)
        return LibraryShotImage(id: id, side: 400, onFailed: { failed.insert(id) },
                                loadingText: L("写真を読み込んでいます", "Loading photo"), contentMode: .fit)
            .id(attempts[id, default: 0])
            .overlay(alignment: .topTrailing) {
                if several || isOn { TripDraftMark(isOn: isOn, side: 28).padding(JPSpace.s) }
            }
            .contentShape(Rectangle())
            .onTapGesture { if several { board.toggle(id) } }
            .modifier(SimilarShotSpoken(position: position(of: id), isOn: isOn, turn: { turn($0) },
                                        toggle: {
                                            // 印を付け外しするなら何枚も選ぶ形に（下の「この写真にする」で消さない）
                                            several = true
                                            board.toggle(id)
                                        }))
            .overlay { if failed.contains(id) { retry(id) } }
    }

    private func retry(_ id: String) -> some View {
        VStack(spacing: JPSpace.s) {
            Text(Labels.Common.loadFailed)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.muted2)
            Button {
                failed.remove(id)
                attempts[id, default: 0] += 1
            } label: {
                Text(Labels.Common.retry).jpOutlineButton()
            }
            .buttonStyle(.plain)
        }
    }

    private func position(of id: String) -> String {
        TripAlbumDraft.comparePosition(stack.ids.firstIndex(of: id) ?? 0, of: stack.ids.count)
    }

    /// 読み上げの「増やす・減らす」で隣の写真へ
    private func turn(_ step: Int) {
        guard let next = stack.ids.firstIndex(of: page).map({ $0 + step }), stack.ids.indices.contains(next) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { page = stack.ids[next] }
    }

    // MARK: - 下

    /// 何枚目か（何枚も選ぶときは印の付け方も）。上限で足せないときは、その理由とどうすればよいか
    private var captionText: String {
        if board.refused { return TripAlbumDraft.fullInCompare }
        return several ? position(of: page) + TripAlbumDraft.severalHint : position(of: page)
    }

    private var caption: some View {
        Text(captionText)
            .font(JPFont.caption)
            .foregroundStyle(board.refused ? WebTheme.foreground : WebTheme.text3)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, JPSpace.gutter)
            .accessibilityIdentifier("similar.caption")
    }

    private var buttons: some View {
        VStack(spacing: JPSpace.xs) {
            Button(action: finish) {
                Text(several ? TripAlbumDraft.pickedSeveralTitle(board.count(in: stack)) : TripAlbumDraft.useThisPhoto)
                    .jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("similar.use")
            if !several {
                Button { several = true } label: {
                    Text(TripAlbumDraft.pickSeveral).jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("similar.several")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    private func finish() {
        // 何枚も選ぶときの印は、押したときにもう移してある
        if several || board.choose(page, in: stack) { dismiss() }
    }
}

/// 大きな1枚の読み上げ（何枚目か、載せるか。上下に払うと隣の写真、操作で載せる・外す）
private struct SimilarShotSpoken: ViewModifier {
    let position: String
    let isOn: Bool
    let turn: (Int) -> Void
    let toggle: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(position)
            .accessibilityValue(isOn ? L("載せる", "Will post") : L("載せない", "Won't post"))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: turn(1)
                case .decrement: turn(-1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: isOn ? TripAlbumDraft.skipLabel : TripAlbumDraft.postLabel, toggle)
            .accessibilityIdentifier("similar.page")
    }
}
