import SwiftUI

/// 手持ちのラベル（モック Pocket.dc.html・上限つき・2026-10-17）。
///
/// 上の札: まだ貼っていないラベルの数と上限の棒・いっぱいの間の説明・Pro の案内。
/// 格子は3列（#121212 の札 104・選んでいる札は真鍮の 2pt の縁と右上のチェック）。
/// ラベルの下に土地と時季の字。
/// 下の帯: 選んでいるラベル → 貼る（真鍮の塗り）・好きなデザインで作る（作れる回数があるときだけ・#706）・削除（赤い字だけ）。
/// 2026-11-23（札 #706）: Pro の月3回の作り直しはやめた（作り直しは届いた画面で、全員が1枚につき3回）。
/// **「捨てる」とは言わない**（削除）。削除は確認してから（戻せない）。
/// 2026-12-12（案1）: 入口は貼る画面の「一覧と設定」（シート）。いちばん下に受け取りのスイッチ。
struct TrunkPocketView: View {
    @ObservedObject var model: TrunkViewModel
    /// 0枚のときの「写真を投稿する」（貼る画面ごと閉じてから投稿の画面を開く）
    let onPost: () -> Void

    @Environment(\.tabMovesReachable) private var tabMovesReachable
    @ToastSender private var toasts
    @State private var selectedId: String?
    @State private var confirmDelete = false
    /// 好きなデザインで作るラベル（#706）
    @State private var customTarget: TrunkLabel?
    /// 作り直しの最中・届かなかった（届いた画面と同じ部品 `TrunkRedoSection`・#706）
    @State private var rolling = false
    @State private var redoFailed = false
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showPaywall = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        Group {
            if let state = model.state {
                content(state)
            } else {
                JPLoadingState(kind: .rows)
            }
        }
        .webScreen()
        // 選ぶラベルが替わったら、前のラベルの「届かなかった」を持ち越さない
        .onChange(of: selectedId) { _, _ in redoFailed = false }
        .navigationTitle(L("手持ちのラベル", "Label pocket"))
        .navigationBarTitleDisplayMode(.inline)
        .deleteConfirmation(.trunkLabel, isPresented: $confirmDelete) { Task { await deleteSelected() } }
        .fullScreenCover(item: $customTarget) { label in
            TrunkCustomView(model: model, labelId: label.id)
        }
        .fullScreenCover(isPresented: $showPaywall, onDismiss: {
            // 買えたかもしれない: 上限（150 枚）を読み直す
            Task { await model.refreshAfterPaywall() }
        }) { PaywallView(origin: .trunk) }
        // 知らせは、置いた側のシートに重ねる（`TrunkStickView`）
    }

    private func content(_ state: TrunkState) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                header(state)
                if let error = model.actionError {
                    Text(error)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.danger)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if state.pocket.isEmpty {
                    EmptyState(title: L("手持ちのラベルはありません", "Your pocket is empty"),
                               message: TrunkPocketEmpty.message(receives: state.receiveLabels),
                               actionTitle: TrunkPocketEmpty.offersPost(receives: state.receiveLabels, reachable: tabMovesReachable)
                                   ? MyPageEmpty.postTitle : nil,
                               actionIdentifier: "trunk.pocket.post", action: onPost)
                        // 子の目印（押せるもの）を消さないよう、入れ物の要素にしてから名前を付ける（2026-10-17・run 464）
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("trunk.pocket.empty")
                } else {
                    LazyVGrid(columns: columns, spacing: JPSpace.s) {
                        ForEach(state.pocket) { label in cell(label) }
                    }
                }
                // 大きな文字では、作り直しの列を帯に入れると一覧が隠れるので、一覧の下に置いて送れるようにする
                if typeSize.isAccessibilitySize { redoSection(state) }
                receiveCard(state)
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.top, 8)
            .padding(.bottom, JPSpace.xl)
        }
        // 下の帯の高さは中身で変わる（作り直しの列、文字の大きさ）。一覧の終わりは、その分だけ自分で空く
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !state.pocket.isEmpty { actionBar(state) }
        }
    }

    /// ラベルを受け取るか（オフの間は投稿してもラベルは届かない。戻してもさかのぼらない）。
    /// 2026-12-12 案1: トランクの画面の下の札から、ラベルを扱うこの画面へ移した（#706 のときからの予定）
    private func receiveCard(_ state: TrunkState) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: Binding(get: { model.state?.receiveLabels ?? true },
                                 set: { on in
                                     Task {
                                         // 失敗の一行は画面の上に出て、下のこの切り替えからは見えないことがある。その場でも知らせる（2026-12-12）
                                         let saved = await model.setReceiveLabels(on)
                                         if !saved, let error = model.actionError {
                                             toasts.show(error, kind: .failure)
                                         }
                                     }
                                 })) {
                Text(L("投稿のお礼にラベルを受け取る", "Receive a label when you post"))
                    .font(.subheadline)
                    .foregroundStyle(WebTheme.text)
            }
            .tint(WebTheme.accent)
            .disabled(model.busy || model.showingSaved)
            .accessibilityIdentifier("trunk.receive")
            if !state.receiveLabels {
                Text(L("止めている間に投稿した写真には、あとから受け取りに戻しても届きません。",
                       "Photos you post while this is off won\u{2019}t bring labels later, even if you turn it back on."))
                    .font(.caption)
                    .foregroundStyle(TrunkStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .trunkCard(radius: 14)
        .padding(.top, 8)
    }

    private var pocketEyebrow: some View {
        Text(eyebrow: L("まだ貼っていないラベル", "Not stuck yet"))
            .jpEyebrow()
            .foregroundStyle(WebTheme.accent)
    }

    private func pocketCount(_ state: TrunkState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(String(state.pocket.count))
                .font(JPFont.number(22, weight: .semibold, relativeTo: .title2))
                .foregroundStyle(WebTheme.text)
            Text(L(" / \(state.limit)枚", " / \(state.limit)"))
                .font(JPFont.mono(15, relativeTo: .subheadline))
                .foregroundStyle(TrunkStyle.muted)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(state.limit)枚のうち\(state.pocket.count)枚",
                              "\(state.pocket.count) of \(state.limit)"))
    }

    /// 上の札（数・棒・説明・Pro の案内）
    private func header(_ state: TrunkState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // 横に入らない大きさ（文字の大きさの設定）では数を眉ラベルの下へ回す（2026-10-21・Mac run 628 で
            // 「まだ貼っていないラ…」と切れた）
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    pocketEyebrow
                    Spacer()
                    pocketCount(state)
                }
                VStack(alignment: .leading, spacing: 4) {
                    pocketEyebrow
                    pocketCount(state)
                }
            }
            TrunkPocketBar(count: state.pocket.count, limit: state.limit)
                .padding(.top, 10)
            Text(TrunkText.pocketNote)
                .font(JPFont.footnote)
                .lineSpacing(4)
                .foregroundStyle(TrunkStyle.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
            if !state.isPro {
                Button { showPaywall = true } label: {
                    HStack(spacing: 8) {
                        ProTag()
                        Text(TrunkText.proPocketLink)
                            .font(.subheadline)
                            .underline()
                            .foregroundStyle(WebTheme.accent)
                    }
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .accessibilityIdentifier("trunk.pocket.pro")
            }
        }
        .padding(16)
        .trunkCard(radius: 16)
    }

    private func cell(_ label: TrunkLabel) -> some View {
        let selected = selectedId == label.id
        return Button {
            selectedId = selected ? nil : label.id
        } label: {
            VStack(spacing: 6) {
                TrunkLabelThumb(label: label, maxWidth: 92, maxHeight: 76)
                    .frame(maxWidth: .infinity)
                    .frame(height: 104)
                    .trunkCard(radius: 14)
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.accent, lineWidth: 2)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(WebTheme.accentText)
                                .frame(width: 22, height: 22)
                                .background(WebTheme.accent, in: Circle())
                                .overlay(Circle().strokeBorder(Color.black, lineWidth: 2).padding(-2))
                                .padding(6)
                                .accessibilityHidden(true)
                        }
                    }
                Text(TrunkLabelDesign.caption(label))
                    .font(JPFont.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? WebTheme.accent : TrunkStyle.muted)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TrunkLabelDesign.accessibilityLabel(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("trunk.pocket.cell")
    }

    /// 好きなデザインで作れるか（サーバーが対応していて、使える回数がある）
    private func canMakeCustom(_ state: TrunkState) -> Bool {
        state.supportsLabelReroll && (state.custom?.tickets ?? 0) > 0
    }

    /// 下の帯のボタン（貼る・好きなデザインで作る・削除）。縦に積むとき（`stacked`）は、どれも幅いっぱい
    @ViewBuilder
    private func actionButtons(_ state: TrunkState, selected: TrunkLabel?, stacked: Bool) -> some View {
        Button {
            guard let selected else { return }
            Task {
                if await model.stick(selected.id) {
                    selectedId = nil
                    toasts.show(L("トランクに貼りました", "Stuck on your trunk"))
                }
            }
        } label: {
            TrunkButtonFace(title: L("貼る", "Stick"))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trunk.pocket.stick")
        // 作れる回数があるときだけ出す（無い人に押せないボタンを見せない・#706）
        if canMakeCustom(state) {
            Button {
                guard let selected else { return }
                customTarget = selected
            } label: {
                TrunkButtonFace(title: TrunkText.customPocketTitle, kind: .secondaryTall, fullWidth: stacked)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("trunk.pocket.custom")
        }
        Button {
            guard selected != nil else { return }
            confirmDelete = true
        } label: {
            TrunkButtonFace(title: Labels.Common.delete, kind: .danger, fullWidth: stacked)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trunk.pocket.delete")
    }

    /// 選んでいるラベルの作り直し（#706）: 届いた画面と同じ候補の列とボタン
    @ViewBuilder
    private func redoSection(_ state: TrunkState) -> some View {
        if let selected = state.pocket.first(where: { $0.id == selectedId }) {
            TrunkRedoSection(model: model, label: selected, offline: connectivity.isOffline, rolling: $rolling,
                             failed: $redoFailed, idPrefix: "trunk.pocket")
        }
    }

    /// 下の帯（選んでいるラベル・作り直しの列・貼る・好きなデザインで作る・削除）
    private func actionBar(_ state: TrunkState) -> some View {
        let selected = state.pocket.first { $0.id == selectedId }
        return VStack(spacing: JPSpace.s) {
            if !typeSize.isAccessibilitySize { redoSection(state) }
            Text(selected.map { L("\(TrunkLabelDesign.caption($0)) を選んでいます", "\(TrunkLabelDesign.caption($0)) selected") }
                 ?? L("ラベルを選んでください", "Choose a label"))
                .font(JPFont.footnote)
                .foregroundStyle(TrunkStyle.muted)
                .lineLimit(1)
            // 横に入らない大きさ（文字の大きさの設定）では3つのボタンを縦に積む（2026-10-21・横 3 つでは字が切れる）
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actionButtons(state, selected: selected, stacked: false) }
                VStack(spacing: 8) { actionButtons(state, selected: selected, stacked: true) }
            }
            // 薄くするのは `TrunkButtonFace`（押せない間。保存している間も薄くなる）
            .disabled(selected == nil || model.busy)
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
        // 下の帯の地は黒（家のバーの下まで）。帯の上の 32 だけ、ラベルが黒に溶ける
        .background(alignment: .top) {
            Color.black
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [Color.black.opacity(0), Color.black], startPoint: .top, endPoint: .bottom)
                        .frame(height: JPSpace.section)
                        .offset(y: -JPSpace.section)
                        .allowsHitTesting(false)
                }
        }
    }

    private func deleteSelected() async {
        guard let id = selectedId else { return }
        if await model.remove(id) {
            selectedId = nil
            toasts.show(L("ラベルを削除しました", "Label deleted"))
        }
    }
}

/// 手持ちのラベルが0枚のときの文
enum TrunkPocketEmpty {
    /// 「写真を投稿する」を出すか。受け取りを止めている間は投稿しても届かず、`reachable` が偽の所では投稿の画面が裏に隠れる
    static func offersPost(receives: Bool, reachable: Bool) -> Bool { receives && reachable }

    static func message(receives: Bool) -> String {
        receives ? L("写真を投稿すると、お礼のラベルがここに届きます。", "Post a photo and a thank-you label will arrive here.")
                 : L("ラベルの受け取りを止めています。下のスイッチを入れると、次の投稿から届きます。",
                     "Labels are turned off. Turn on the switch below to get one with your next post.")
    }
}
