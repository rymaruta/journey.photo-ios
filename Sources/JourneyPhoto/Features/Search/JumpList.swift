import SwiftUI

/// 上のチップで段へ跳べる縦の並び（「47都道府県」と「海外の国と地域」で同じ部品・2026-12-23 に `PrefectureGridView` から切り出した）。
///
/// - チップの帯は流しても上に残る。**今見ている段のチップに印**を付け、印のチップが見える所まで帯を送る
/// - 段は**遅延させない1つの並び**に入れる（札の並びの中は遅延のまま）。跳ぶ先の目印がいつも木にあり、遠い段へも1回で着く。
///   2026-12-02 判断（Mac の回 2107、2122）: 遅延の並びに段を1つずつ置くと、まだ描いていない段の目印へは送れず、
///   沖縄のチップを押しても東海と近畿の所で止まった（回 2122 の要素の木: 沖縄のチップに印が付き、札の並びは動いていない）
/// - 呼ぶ側は、段を `JumpSection(id:)` で包んで並べる
struct JumpList<Header: View, Content: View>: View {

    let items: [JumpItem]
    /// 識別子の頭（「prefectures」→ `prefectures.list`・`prefectures.jump.<鍵>`）
    let name: String
    /// チップの帯の読み上げ
    let spokenBar: String
    var fill: PillChip.Fill = .white
    @ViewBuilder let header: () -> Header
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 今見ている段（チップの印）。nil はまだ流していない（最初の段）
    @State private var current: String?
    /// 段の位置（窓の中の上端）。**流すたびに画面を描き直さない**ように箱に入れる
    @State private var marks = JumpMarks()
    /// 跳ぶチップの帯の高さ（跳んだ先の見出しを帯の下に出す）
    @State private var barHeight: CGFloat = 58
    @State private var viewport: CGFloat = 800
    /// 跳ぶチップの帯の位置（印のチップを帯の真ん中へ送る。この帯だけを動かす）
    @State private var chipFocus: String?
    /// 跳んだあとの合わせ直し（続けて押したら前の分は取り消す）
    @State private var settle: Task<Void, Never>?

    private var shown: String? { current ?? items.first?.id }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    header()
                    Section {
                        VStack(alignment: .leading, spacing: 0) {
                            content()
                            Color.clear
                                .frame(height: 0)
                                .accessibilityHidden(true)
                                .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(JumpMarks.space)).minY }) { y in
                                    marks.end = y
                                    track()
                                }
                        }
                        .environment(\.jumpBarHeight, barHeight)
                        .environment(\.jumpPlace) { id, y in
                            marks.tops[id] = y
                            track()
                        }
                    } header: {
                        if !items.isEmpty { bar(proxy) }
                    }
                }
                .padding(.bottom, JPSpace.screenEnd)
            }
            .coordinateSpace(.named(JumpMarks.space))
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { viewport = $0 }
            .accessibilityIdentifier("\(name).list")
        }
    }

    /// 跳ぶチップの帯。印のチップを帯の真ん中へ送るのは**この帯の位置**（`scrollPosition`）で行う。
    /// 2026-12-02 判断: 帯の中で `ScrollViewProxy.scrollTo` を使うと、外の縦の並びも一緒に動かそうとし、
    /// 跳んでいる途中の縦の送りとぶつかる（回 2122: 沖縄のチップに印が付いたのに、縦の並びが動かなかった）
    private func bar(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                ForEach(items) { item in
                    PillChip(title: item.title, selected: item.id == shown, fill: fill) { jump(to: item.id, proxy) }
                        .id(item.id)
                        .accessibilityIdentifier("\(name).jump.\(item.id)")
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, JPSpace.gutter)
        }
        .scrollPosition(id: $chipFocus, anchor: .center)
        .onChange(of: current) { _, id in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { chipFocus = id }
        }
        .padding(.top, JPSpace.xxs)
        .padding(.bottom, JPSpace.xxs)
        .background(WebTheme.background)
        .overlay(alignment: .bottom) { Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline) }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spokenBar)
    }

    /// 跳ぶ。段の頭の目印（チップの帯の高さだけ上）へ送り、帯の下に見出しを出す。
    /// 札の並びの中は遅延なので、描いていない札の行の高さは見積もり。少し待ってもう1回、同じ目印へ合わせる
    /// （全国の一覧の跳ぶチップと同じ・`OfficialSpotIndexView.jumpChips`）
    private func jump(to id: String, _ proxy: ScrollViewProxy) {
        marks.jumpedAt = Date()
        current = id
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) {
            proxy.scrollTo(JumpMarks.anchor(id), anchor: .top)
        }
        settle?.cancel()
        settle = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            marks.jumpedAt = Date()
            proxy.scrollTo(JumpMarks.anchor(id), anchor: .top)
        }
    }

    /// 流れに合わせて今の段を決める（チップで跳んだ直後は動かさない）
    private func track() {
        // 2回の合わせ（0.35 秒後に 0.2 秒）が終わるまでは、流れで印を動かさない
        if let at = marks.jumpedAt, Date().timeIntervalSince(at) < 1.0 { return }
        guard !items.isEmpty else { return }
        let next = PrefectureAreas.current(tops: marks.tops, line: barHeight + 24,
                                           atEnd: marks.end < viewport, names: items.map(\.id))
        if next != shown { current = next }
    }
}

/// `JumpList` の跳ぶ先（段の鍵と、チップの字）
struct JumpItem: Identifiable, Equatable {
    let id: String
    let title: String
}

/// 段の位置の控え（`JumpList`）。書いても画面は描き直さない
@MainActor
final class JumpMarks {
    var tops: [String: CGFloat] = [:]
    var end: CGFloat = .infinity
    /// チップで跳んだ時刻（跳んでいる間は流れの印を動かさない）
    var jumpedAt: Date?

    nonisolated static let space = "jumpList.space"
    nonisolated static func anchor(_ id: String) -> String { "area." + id }
}

/// `JumpList` の段1つ。頭に跳ぶ先の目印を置き、流れに合わせて自分の位置を知らせる
struct JumpSection<Content: View>: View {
    let id: String
    @ViewBuilder let content: () -> Content
    @Environment(\.jumpBarHeight) private var barHeight
    @Environment(\.jumpPlace) private var place

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 跳んだ先の目印（チップの帯の高さだけ上に置き、見出しを帯の下に出す）
            Color.clear
                .frame(height: barHeight)
                .id(JumpMarks.anchor(id))
                .padding(.top, -barHeight)
                .accessibilityHidden(true)
            content()
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .named(JumpMarks.space)).minY }) { place(id, $0) }
    }
}

/// 段の見出し（名前と数）
struct JumpSectionTitle: View {
    let title: String
    /// 「75件」「3,975か所」。数える前は nil
    var count: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
            Text(title)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.text)
                .accessibilityAddTraits(.isHeader)
            if let count {
                Text(count)
                    .font(JPFont.caption.monospacedDigit())
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.l)
        .padding(.bottom, 10)
    }
}

private struct JumpBarHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct JumpPlaceKey: EnvironmentKey {
    static let defaultValue: @MainActor (String, CGFloat) -> Void = { _, _ in }
}

extension EnvironmentValues {
    fileprivate var jumpBarHeight: CGFloat {
        get { self[JumpBarHeightKey.self] }
        set { self[JumpBarHeightKey.self] = newValue }
    }

    fileprivate var jumpPlace: @MainActor (String, CGFloat) -> Void {
        get { self[JumpPlaceKey.self] }
        set { self[JumpPlaceKey.self] = newValue }
    }
}
