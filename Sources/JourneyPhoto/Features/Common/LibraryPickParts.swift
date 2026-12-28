import SwiftUI
import UIKit

/// 写真の一覧の段の部品（投稿とストーリーで同じもの・2026-11-18 判断・案 B1）。
///
/// 見出しの行（左にガラスの丸の「閉じる」、真ん中に題、右に「アルバム」「選択」）、許可を増やす1行、
/// 一覧の上の入口のチップ。どちらの画面もここから組む（写しを作らない）

/// 一覧の段の見出しの行（案 B1: 左のガラスの丸 44・真ん中 SF 600 17・右の「選択」13 600）
struct LibraryPickHeader: View {

    let title: String
    let onClose: () -> Void
    /// 「選択」を入れているか（入れている間は「キャンセル」と出し、字を真鍮にする）
    let selecting: Bool
    /// 「選択」。nil なら出さない（許可が無い段は埋め込みの写真選びが印を付ける・run 1465 の絵で、押しても何も起きない
    /// 「選択」が出ていた）
    let onToggleSelect: (() -> Void)?
    /// アルバム（PHPicker・検索と古い写真）。nil なら出さない（許可の無い段は埋め込みの写真選びがその役）
    var onAlbums: (() -> Void)? = nil
    /// 読み込み中は「選択」「アルバム」を押せない
    var busy: Bool = false
    /// 識別子の頭（`post.library` / `story.library`）
    var idPrefix: String
    /// 「選択」の読み上げの補足
    var selectHint: String

    var body: some View {
        ZStack {
            // 2026-11-18 判断（owner 採用の模型 B1 どおり）: 題は SF 600 17（`.headline`）。板の決まり（見出しは明朝）とは
            // ずれるが、owner が採った模型の寸法を正とした（`CreateFlowRules.headerHeight` の注記）
            Text(title)
                .font(.headline)
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
                .padding(.horizontal, 110)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .jpGlass(in: Circle())
                        // 角の物は当たりを角の側へ広げる（見た目はそのまま・`CornerTapArea`）
                        .cornerTapArea(.topLeading)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Labels.Common.close)
                .accessibilityIdentifier("\(idPrefix).close")
                Spacer(minLength: 0)
                if let onAlbums {
                    Button(action: onAlbums) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(WebTheme.foreground)
                            .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(busy || selecting)
                    .opacity(busy || selecting ? 0.4 : 1)
                    .accessibilityLabel(L("アルバムから選ぶ", "Choose from albums"))
                    .accessibilityIdentifier("\(idPrefix).albums")
                }
                if let onToggleSelect {
                Button(action: onToggleSelect) {
                    Text(selecting ? Labels.Common.cancel : L("選択", "Select"))
                        .font(JPFont.footnote.weight(.semibold))
                        // 入れている間は真鍮（黒地の上の合図・形も「キャンセル」に変わる）
                        .foregroundStyle(selecting ? WebTheme.accent : WebTheme.foreground)
                        .padding(.horizontal, 8)
                        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(busy)
                .accessibilityHint(selecting ? "" : selectHint)
                .accessibilityIdentifier("\(idPrefix).select")
                }
            }
        }
        .frame(minHeight: CreateFlowRules.headerHeight)
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }
}

/// 許可を増やす1行（一部だけ許可・許可が無い）。決まりは `StoryLibraryRules`
enum LibraryAccessRows {

    /// 一部だけ許可した人の1行（左に説明、右に真鍮の「写真を増やす」）
    @MainActor
    static func limited(idPrefix: String, onAdd: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(StoryLibraryRules.limitedNote)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onAdd) {
                Text(StoryLibraryRules.limitedAction)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("\(idPrefix).addAllowed")
        }
        .padding(.horizontal, 16)
    }

    /// 許可の無い人の1行（埋め込みの写真選びの上・押すと許可のダイアログか設定）。写真を選んでいる間は押せない
    /// （許可すると一覧に替わり、写真選びで付けた印が消える）
    @MainActor
    static func offer(_ offer: StoryLibraryRules.AccessOffer, idPrefix: String, enabled: Bool,
                      onAsk: @escaping () -> Void, onSettings: @escaping () -> Void) -> some View {
        Button {
            switch offer {
            case .ask: onAsk()
            case .openSettings: onSettings()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "square.grid.3x3")
                    .font(.footnote.weight(.semibold))
                Text(StoryLibraryRules.offerTitle(offer))
                    .font(JPFont.footnote.weight(.semibold))
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(WebTheme.accent)
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(StoryLibraryRules.offerHint(offer))
        .accessibilityIdentifier("\(idPrefix).allow")
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }
}

/// 一覧の上の入口のチップ（「旅の下書き n」「旅の写真からまとめて」「下書き n」・前の選ぶシートの行から移した）。
/// チップの高さは `CreateFlowRules.chipHeight`
struct LibraryEntryChips: View {

    let entries: [CreateFlowRules.Entry]
    let onTrip: () -> Void
    /// 端末が見つけた旅の下書き（`entries` の `.tripDrafts` の中身）
    var tripDrafts: [TripDraftShelf.Draft] = []
    var onTripDraft: (TripDraftShelf.Draft) -> Void = { _ in }
    let onDrafts: () -> Void
    /// 写真を選んでいる間は押せない（別の画面へ移ると、付けた印が消える）。薄さは隣の「アルバム」、カメラと同じ
    var enabled: Bool = true
    /// 投稿の入口の中なら、チップの行の場所を知らせる（行の横の送りで投稿とストーリーを替えない・`CreateFlowRules.swiped`）
    @Environment(\.createFlow) private var createFlow

    var body: some View {
        if !entries.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        chip(entry)
                    }
                }
                .padding(.horizontal, 16)
                .disabled(!enabled)
                .opacity(enabled ? 1 : 0.4)
            }
            .background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear { createFlow?.noteChipsFrame(geometry.frame(in: .global)) }
                        .onChange(of: geometry.frame(in: .global)) { _, frame in createFlow?.noteChipsFrame(frame) }
                        .onDisappear { createFlow?.noteChipsFrame(nil) }
                }
            }
            .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func chip(_ entry: CreateFlowRules.Entry) -> some View {
        switch entry {
        case .tripDrafts(let count):
            tripDraftsChip(count).viewTypeBoundary()
        case .trip:
            Button(action: onTrip) {
                chipLabel(symbol: "suitcase", title: L("旅の写真からまとめて", "From a trip in your photos"), count: nil)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("撮影日と場所から旅を見つけます。", "Finds trips by when and where you shot."))
            .accessibilityIdentifier("post.choice.trip")
        case .drafts(let count):
            Button(action: onDrafts) {
                chipLabel(symbol: "square.and.pencil", title: DraftsText.title, count: count)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(DraftsText.entryAccessibility(count))
            .accessibilityIdentifier("post.choice.drafts")
        }
    }

    /// 旅の下書き。1件ならそのまま開き、2件以上ならどの旅かをメニューで選ぶ
    @ViewBuilder
    private func tripDraftsChip(_ count: Int) -> some View {
        let label = chipLabel(symbol: "suitcase.fill", title: TripDraftsText.title, count: count, accented: true)
        Group {
            if tripDrafts.count == 1, let only = tripDrafts.first {
                Button { onTripDraft(only) } label: { label }
            } else {
                Menu {
                    ForEach(tripDrafts) { draft in
                        Button { onTripDraft(draft) } label: {
                            Text(draft.title)
                            Text(TripAlbumDraft.dateRange(draft.trip))
                        }
                    }
                } label: { label }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(TripDraftsText.accessibility(count))
        .accessibilityIdentifier("post.choice.tripDrafts")
    }

    /// `accented`: 真鍮の字と縁（板 EntryPostA の旅の下書き。黒地の上の合図）
    private func chipLabel(symbol: String, title: String, count: Int?, accented: Bool = false) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline)
                .lineLimit(1)
            if let count {
                // 件数は真鍮のバッジ（黒地の上の合図・前の「下書き n ›」と同じ）
                CountBadge(count: count)
            }
        }
        .foregroundStyle(accented ? WebTheme.accent : WebTheme.chipText)
        .padding(.horizontal, 16)
        .frame(minHeight: CreateFlowRules.chipHeight)
        .background(Color.white.opacity(0.07), in: Capsule())
        .overlay(Capsule().strokeBorder(accented ? WebTheme.accent.opacity(0.7) : WebTheme.hairline, lineWidth: 1))
        .contentShape(Capsule())
    }
}

/// 「旅の下書き」のチップの言葉
enum TripDraftsText {
    static var title: String { L("旅の下書き", "Trip drafts") }
    static func accessibility(_ count: Int) -> String {
        L("旅の下書き、\(count)件", count == 1 ? "1 trip draft" : "\(count) trip drafts")
    }
}

/// 一覧の段が出たときに旅の下書きを読み、出ている間に変わったら読み直す（あとから足さない・`CreateFlowRules.tripDrafts`）
struct TripDraftWatch: ViewModifier {
    @ObservedObject private var shelf = TripDraftShelf.shared
    @ObservedObject private var trips = DeviceTripShelfStore.shared
    /// 投稿の入口の外（テーマや観光スポットから開いた回）では読まない
    let active: Bool
    let userId: String?
    @Binding var drafts: [TripDraftShelf.Draft]

    func body(content: Content) -> some View {
        content
            .onAppear { read(opening: true) }
            .onChange(of: shelf.revision) { _, _ in read() }
            .onChange(of: trips.hasCompleted) { _, _ in read() }
            .onChange(of: trips.trips) { _, _ in read() }
            .onChange(of: trips.names) { _, _ in read() }
            .onChange(of: userId) { _, _ in read() }
    }

    private func read(opening: Bool = false) {
        let latest = active ? shelf.drafts(for: userId) : []
        let next = CreateFlowRules.tripDrafts(shown: drafts, latest: latest, opening: opening)
        if next != drafts { drafts = next }
    }
}

/// 一覧の下の「投稿 | ストーリー」（ガラスのカプセル 260×56・字 15 600。寸法は `CreateFlowRules.capsuleWidth` の注記）。
///
/// **選んでいる側は真鍮の塗り（`accentFill` #B8955A）に墨の字**（2026-12-04 判断・owner「どっち選んでるかわからないよ。。
/// デザインの真鍮の色とかにしたらわかりやすい」）。前は #2C2C2E（`surface8`）の塗りに白の字で、ガラス越しの暗い写真の上では
/// 選んでいない側（灰の字）との差がほとんど見えなかった。板は「真鍮は写真、ガラスの上に置かない」だが、それは細い字や線が
/// 写真の色に溶けるため。ここは字ではなく塗りの面で、上の字（墨）は塗りに対して 7.11:1（`accentFill` の決まり）なので、
/// 下の写真の色によらず読める。owner の好み（デザインの箇所は白より真鍮）を板より先にする（CLAUDE.md）
struct CreateModeSwitcher: View {

    /// 選んでいる側の塗りと字（`StoryV2DesignTests` が見張る）
    static let selectedFill = WebTheme.accentFill
    static let selectedText = WebTheme.accentText

    let mode: CreateFlowRules.Mode
    let onSelect: (CreateFlowRules.Mode) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CreateFlowRules.Mode.allCases) { item in
                Button { onSelect(item) } label: {
                    Text(CreateFlowRules.segmentTitle(item))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(item == mode ? Self.selectedText : WebTheme.text2)
                        .frame(maxWidth: .infinity, minHeight: CreateFlowRules.capsuleHeight - 2 * CreateFlowRules.capsuleInset)
                        .background {
                            if item == mode {
                                Capsule().fill(Self.selectedFill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == mode ? .isSelected : [])
                .accessibilityIdentifier(CreateFlowRules.segmentIdentifier(item))
            }
        }
        .padding(CreateFlowRules.capsuleInset)
        .frame(width: CreateFlowRules.capsuleWidth, height: CreateFlowRules.capsuleHeight)
        .jpGlass(in: Capsule())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("投稿とストーリーの切り替え", "Post or story"))
    }
}

/// 投稿の入口（下の「投稿」）の中で開いた画面か。中なら一覧の段に「旅の写真から」「構図」の入口を出し、
/// 一覧を見ている間を知らせる（`CreateFlow.libraryShown`）。外（テーマ・観光スポット・下書きから開いた投稿の画面）では nil
struct CreateFlowKey: EnvironmentKey {
    static let defaultValue: CreateFlow? = nil
}

extension EnvironmentValues {
    var createFlow: CreateFlow? {
        get { self[CreateFlowKey.self] }
        set { self[CreateFlowKey.self] = newValue }
    }
}

/// 投稿の入口の状態（いまの切り替え、一覧を見ているか、写真を選んでいるか、選んだ入口）
@MainActor
final class CreateFlow: ObservableObject {

    @Published private(set) var mode: CreateFlowRules.Mode
    /// 中の画面が一覧の段を出しているか
    @Published private(set) var libraryShown = true
    /// 中の画面で写真を選んでいる最中か（`notePicking`）。何枚選んだかは持たない（1枚ごとに入口全体を描き直さない）
    @Published private(set) var picking = false
    /// 切り替えを出し、払って替えられるか
    var canSwitch: Bool { CreateFlowRules.showsSwitcher(libraryShown: libraryShown, picking: picking) }
    /// 選んだ入口（旅の写真から・構図・下書き）。入口の画面を閉じきってから呼び手が開く
    private(set) var chosen: PostEntry?
    /// 写真を投稿した・ストーリーを作り始めた（閉じたあとにマイページ・ホームを読み直す）
    var used = false

    init(mode: CreateFlowRules.Mode = .post) {
        self.mode = mode
    }

    /// 入口を選んだ（画面は呼び手が閉じる）
    func choose(_ entry: PostEntry) {
        chosen = entry
    }

    /// 閉じきったあとに1回だけ取り出す
    func takeChosen() -> PostEntry? {
        defer { chosen = nil }
        return chosen
    }

    /// 一覧の上のチップの行の場所（画面の座標）。ここで始まった指は払いに数えない
    private(set) var chipsFrame: CGRect?

    func noteChipsFrame(_ frame: CGRect?) {
        chipsFrame = frame
    }

    /// UI テストだけ: 一覧を見ているかの知らせの順（`createflow.probe`・`PreviewSession.createFlowProbe`）。
    /// ストーリーから投稿に替えたときに切り替えが消えるか（替えた直後の「一覧」と、前の画面が離れた「一覧でない」の順）を数で見る
    private(set) var probeLog: [String] = []

    func noteProbe(_ entry: String) {
        guard PreviewSession.createFlowProbe else { return }
        probeLog.append(entry)
        if probeLog.count > 24 { probeLog.removeFirst(probeLog.count - 24) }
    }

    /// 中の画面が一覧の段を出した・離れた。**今の切り替えの画面（`mode`）からの知らせだけを受ける。**
    /// run 1511 の値: ストーリーから投稿に替えると、投稿の「一覧」（note:1）のあとに離れた側の「一覧でない」
    /// （note:0）が届き、切り替えが消えていた（`log=…,select:post,note:1,note:0`）。送り手を記録に残す（`note:<mode>:<0|1>`）
    func noteLibrary(_ shown: Bool, from sender: CreateFlowRules.Mode) {
        guard sender == mode else {
            noteProbe("skip:\(sender.rawValue):\(shown ? 1 : 0)")
            return
        }
        noteProbe("note:\(sender.rawValue):\(shown ? 1 : 0)")
        if libraryShown != shown { libraryShown = shown }
        if !shown { used = true }
    }

    /// 中の画面で写真を選び始めた、選び終えた。`noteLibrary` と同じく、今の切り替えの画面からの知らせだけを受ける
    func notePicking(_ value: Bool, from sender: CreateFlowRules.Mode) {
        guard sender == mode, picking != value else { return }
        noteProbe("pick:\(sender.rawValue):\(value ? 1 : 0)")
        picking = value
    }

    /// 投稿とストーリーを替える。替えた先も一覧から、選んでいない形で始まる（中の画面が離れたら知らせ直す）
    func switchMode(to next: CreateFlowRules.Mode) {
        guard next != mode, canSwitch else { return }
        noteProbe("select:\(next.rawValue)")
        mode = next
        libraryShown = true
        picking = false
    }
}

/// 写真を選んでいる最中かを、投稿の入口へ知らせる（投稿の画面とストーリーの作る画面で同じ。入口の外では何もしない）
struct CreateFlowPickingNote: ViewModifier {
    let picking: Bool
    let sender: CreateFlowRules.Mode
    @Environment(\.createFlow) private var createFlow

    func body(content: Content) -> some View {
        content
            .onAppear { createFlow?.notePicking(picking, from: sender) }
            .onChange(of: picking) { _, value in createFlow?.notePicking(value, from: sender) }
            .onDisappear { createFlow?.notePicking(false, from: sender) }
    }
}

/// **下の「投稿」で開く画面**（案 B1）。投稿の画面（`UploadView`）とストーリーの作る画面（`StoryComposerView`）を
/// 下の切り替えで入れ替える。どちらも最初の段は同じ写真の一覧（`LibraryGrid`）。
///
/// 一覧を見ていて、写真を選んでいない間だけ（`CreateFlow.canSwitch`）、下にガラスの「投稿 | ストーリー」を出し、
/// 一覧を左右に払っても替わる。欄を書く段、作る段、写真を選んでいる間は、出さず、払っても替えない
/// （書きかけや選んだ印を、払っただけで失わない）
struct CreateFlowView: View {

    @StateObject private var flow: CreateFlow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(mode: CreateFlowRules.Mode = .post, flow: CreateFlow? = nil) {
        _flow = StateObject(wrappedValue: flow ?? CreateFlow(mode: mode))
    }

    var body: some View {
        // UI テストのときだけ: body の評価を数える（`PerfTimeline`）
        let _ = PerfTimeline.shared.count("body.createFlow")
        ZStack {
            Color.black.ignoresSafeArea()
            switch flow.mode {
            case .post:
                NavigationStack {
                    // 上がった写真をマイページ・ホームに先に並べる（`TabRouter.notePosted`・下の「投稿」から開いたとき）
                    UploadView(onSaved: { TabRouter.shared.notePosted($0) })
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            case .story:
                NavigationStack {
                    StoryComposerView()
                }
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .environment(\.createFlow, flow)
        // 替えられる間だけ下に切り替え。中の画面の下の物（「次へ（N枚）」）はこの上に乗る
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if flow.canSwitch {
                CreateModeSwitcher(mode: flow.mode) { select($0) }
                    .padding(.top, 8)
                    .padding(.bottom, CreateFlowRules.capsuleBottomGap)
                    .frame(maxWidth: .infinity)
            }
        }
        // 一覧を左右に払っても替わる（替えられる間だけ。ほかでは中の指の操作だけを通す）。
        // 上のチップの行で始まった指は数えない（横に送っただけで替わらないように）
        .simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .onEnded { value in
                    guard flow.canSwitch,
                          let next = CreateFlowRules.swiped(
                            from: flow.mode, dx: value.translation.width, dy: value.translation.height,
                            startsInChips: flow.chipsFrame?.contains(value.startLocation) ?? false) else { return }
                    select(next)
                },
            including: flow.canSwitch ? .all : .subviews
        )
        // UI テストだけ: 切り替えの段と、一覧を見ているかの知らせの順（`PreviewSession.createFlowProbe`）
        .overlay(alignment: .topLeading) {
            if PreviewSession.createFlowProbe {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("createflow.probe")
                    .accessibilityValue("mode=\(flow.mode.rawValue) libraryShown=\(flow.libraryShown)"
                                        + " picking=\(flow.picking)"
                                        + " log=\(flow.probeLog.joined(separator: ","))")
            }
        }
    }

    private func select(_ mode: CreateFlowRules.Mode) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { flow.switchMode(to: mode) }
    }
}
