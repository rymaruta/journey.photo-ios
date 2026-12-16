import SwiftUI

/// 探すの最初の画面の頭に置く、段へ飛ぶチップの1列（「場所」「季節」「時間帯」「色」「機材」「構図」）。
///
/// 2026-12-04 判断（owner 採用の案「探すのチップ」）:
/// - 押すとその段まで画面が動くだけで、新しい画面は開かない（戻る操作も増えない）
/// - 列は送りの外（明朝の「探す」の下）に置くので、下へ流しても上に留まる
/// - 今見ている段のチップを真鍮で塗る（黒地の上なので真鍮でよい・`PillChip.Fill.brass`）。頭にいる間はどれも塗らない
/// - 出している段のチップだけを出す（`SearchDiscovery.jumps(in:)`）。押しても何も起きないチップを作らない
/// - 読み上げはタブの並びとして読ませる: まとまりの名前「探し方」、札ごとに「5つのうち2つ目」、今の札は選んでいる印。
///   `.isTabBar` の印は付けない（XCUITest が `app.tabBars` として数え、下のタブの探し方が崩れる・`ProfileTabBar` の注記）
struct SearchJumpChips: View {
    let jumps: [SearchDiscovery.Jump]
    let selected: SearchDiscovery.Jump?
    let onSelect: (SearchDiscovery.Jump) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: JPSpace.xs) {
                    ForEach(jumps) { jump in
                        PillChip(title: jump.label, selected: selected == jump, fill: .brass) { onSelect(jump) }
                            .accessibilityValue(ProfileTabStyle.position(of: jump, in: jumps) ?? "")
                            .accessibilityHint(L("その段へ移ります", "Scrolls to that section"))
                            .accessibilityIdentifier("search.jump.\(jump.rawValue)")
                            .id(jump)
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
            // 大きな文字で列が画面からはみ出たとき、塗った札が見える所まで列を送る
            .onChange(of: selected) { _, now in
                guard let now else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                    proxy.scrollTo(now, anchor: .center)
                }
            }
        }
        // 札の押せる余白（上下 5）の分だけ詰め、並びの見た目の間隔を保つ
        .padding(.vertical, -PillChip.tapSlack)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("探し方", "Browse by"))
        .accessibilityIdentifier("search.jumps")
    }
}

/// 読み込みの途中に出す、チップの種類の数（6つ）の薄い骨組み（2026-12-04 確かめ役の指摘）。
/// 読み終えてから数を決める——途中で「場所」1つ → 5つと数を変えて、列が跳ねないようにする。
/// 札の形は `PillChip` と同じ寸法（字は見せずに幅だけ取る）なので、大きな文字でも読み終えた列と高さがそろう
struct SearchJumpChipsSkeleton: View {
    var body: some View {
        HStack(spacing: JPSpace.xs) {
            ForEach(SearchDiscovery.Jump.allCases.prefix(SearchDiscovery.skeletonCount)) { jump in
                Text(jump.label)
                    .font(JPFont.footnote)
                    .lineLimit(1)
                    .hidden()
                    .padding(.horizontal, 14)
                    .frame(minWidth: WebTheme.minTapTarget, minHeight: PillChip.height)
                    .background(WebTheme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityHidden(true)
    }
}

/// 段の頭の位置の控え（送るたびに変わる値）。**`@State` に入れる参照**なので、書き換えても画面は描き直さない。
/// 今見ている段が替わったときだけ、画面の側の `@State` を書き換える（探すの body は大きいので、送るたびに描き直さない）
@MainActor
final class SearchJumpTracker {
    /// 出している段の頭（送りの枠の上から）。消えた段は外す
    var tops: [SearchDiscovery.Section: CGFloat] = [:]
    /// 中身の下端と、送りの枠の見える下端（下の欄の上）。どちらも送りの枠の上から
    var contentBottom: CGFloat = .infinity
    var visibleBottom: CGFloat = 0
    /// チップで飛んでいる間は、途中の段で印を動かさない（押した札のまま動き終える）
    var lockedUntil = Date.distantPast

    /// 印の次の姿
    struct Follow: Equatable {
        let jump: SearchDiscovery.Jump?
        /// 今の印から変わったか（変わったときだけ画面の `@State` を書く）
        let changed: Bool
    }

    /// 次の印。飛んでいる途中（止めている間）は nil（印を動かさない）
    func follow(from current: SearchDiscovery.Jump?, scrolled: Bool, now: Date = Date()) -> Follow? {
        guard now >= lockedUntil else { return nil }
        let next = SearchDiscovery.current(tops: tops, scrolled: scrolled, atBottom: atBottom)
        return Follow(jump: next, changed: next != current)
    }

    /// チップを押した: 印を止める。止める時間が切れたら、画面の側が `follow` を1回呼び直す
    /// （飛んだ先で画面の位置が動かないと、位置の知らせが来ず、印が押した札のまま残るため）
    func lock(now: Date = Date(), reduceMotion: Bool) -> TimeInterval {
        let duration = Self.lockDuration(reduceMotion: reduceMotion)
        lockedUntil = now.addingTimeInterval(duration)
        return duration
    }

    /// 印を止める長さ。動きを減らす設定では動かないので、並べ直しを待つだけの短さ
    nonisolated static func lockDuration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0.15 : lockDuration
    }

    /// 飛ぶ動きの長さと、印を止めておく長さ（動きより少し長く）
    nonisolated static let jumpDuration: Double = 0.35
    nonisolated static let lockDuration: TimeInterval = 0.6

    /// いちばん下まで送ったか
    var atBottom: Bool { Self.isAtBottom(contentBottom: contentBottom, visibleBottom: visibleBottom) }

    nonisolated static func isAtBottom(contentBottom: CGFloat, visibleBottom: CGFloat) -> Bool {
        contentBottom <= visibleBottom + 1
    }
}

/// チップを押した知らせ。同じチップを続けて押しても届くよう、回数を持つ
struct SearchJumpRequest: Equatable {
    let jump: SearchDiscovery.Jump
    let serial: Int
}

extension View {
    /// 段へ飛ぶときの的。段の頭から 12 上を的にして、飛んだ後に見出しが枠の縁に貼り付かないようにする（並びの寸法は変えない）
    func searchJumpAnchor(_ section: SearchDiscovery.Section) -> some View {
        padding(.top, SearchJumpChips.anchorGap)
            .id(section)
            .padding(.top, -SearchJumpChips.anchorGap)
    }
}

extension SearchJumpChips {
    /// 飛んだ後の、枠の上の縁から段の頭までの間
    nonisolated static let anchorGap: CGFloat = 12
}
