import SwiftUI
#if os(iOS)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

/// プロフィールの下の札（投稿 / 人気 / 旅の記録 / 行きたい場所 / 保存・人のページは 投稿 / 人気 / マップ）の中身を
/// **横に並べて持つ**入れ物。マイページと人のページで同じ部品。
///
/// **2026-10-24 判断（owner「切り替えスムーズにできるようにしたい」）。** 以前の引っかかり（コードで確かめた原因）:
/// 1. 中身が `if tab == … else if …` の枝だったので、札を替えるたびに前の中身を捨てて作り直していた。
///    格子の写真（`RemoteImage` ＝ `AsyncImage`・手元に絵の控えを持たない）は戻るたびに読み込み中の輪から
///    出直してちらつき、人のページの地図は作り直しで位置が戻っていた（通信の読み直しは無い——中身は画面の
///    持つ一覧から作る）
/// 2. 中身の高さが札ごとに違い、長い格子を下まで送ってから短い札へ替えると、スクロールの位置が
///    詰められて札の行ごと跳んだ
/// 3. 下線は札ごとに「選んでいれば真鍮・でなければ透明」で描き、切り替えにアニメーションが無かった
/// 4. 横の払いはマイページにだけあり（人のページには無い）、切り替えは動き無しで入れ替わるだけだった
///
/// 直し方:
/// - 一度開いた札の中身は**捨てずに持つ**（`ProfileTabPages`）。開いていない札は作らない（最初の読み込みを増やさない）
/// - 札を横に並べ（`ProfileTabPagerLayout`）、選んだ札の高さだけを使い、ほかは外に置いて切り抜く。
///   選んでいない札は押せず、読み上げにも出さない
/// - 中身の高さは**少なくとも「見えている高さ − 札の行と間」**（`minHeight`・`ProfileTabScroll.minPageHeight`）。
///   短い札へ替えても位置が詰められず、札の行が跳ばない。いちばん下まで送っても札の行が上端に残る
/// - 深く送ってから替えたときは、札の行を上端へ送って新しい札を頭から見せる（`ProfileTabScroll.scrollsToRow`・呼ぶ側）
/// - 保持した札の中身の計算は控えから（`MyPageTabMemo`）。見えていない札の分まで描き直しのたびに計算しない
/// - 切り替えは `ProfileTabMotion.animation` で滑らせる（「視差効果を減らす」のときは動かさない）
/// - **横の払いでは中身が指に付いてくる**（2026-10-28 判断・`ProfileTab.settled`・`ProfileTabSwipe`）。
///   動かし始めたら、その向きの隣の札を作って（まだなら）右か左から見せる
///
/// **2026-10-31 判断（#426）: 区分の型（`PagedTab`）で受ける。** ホームのフィード（おすすめ / フォロー中 / 新着）・
/// フォロー一覧・ストーリーの分析・すれちがい帳・着想の棚も、この入れ物で横にめくる（写しを作らない）
struct ProfileTabPager<Tab: PagedTab, Page: View>: View {

    let tabs: [Tab]
    @Binding var selection: Tab
    /// 中身の最低の高さ（画面に見えている高さ）。0 なら付けない
    var minHeight: CGFloat = 0
    /// 横の払いを受けない札（人のページの地図——地図の横の操作とぶつかる）。札の行の払いは受ける。
    /// **その札へ入る払いは受ける**（投稿の中身を左へ払えば地図へ移る）——止めるのは、その札を
    /// 選んでいる間の中身の上だけ（`ProfileTabSwipe.enabled`・2026-10-28 判断）
    var swipeBlocked: Set<Tab> = []
    /// 札の行が見えている上端からどれだけ上へ出ているか（深く送った回だけ正・`ProfileTabScroll.rowOverflow`）。
    /// **値ではなく読み方で受ける**（2026-10-28）——値で受けると、呼ぶ側は送るたびに変わる上端を
    /// 見張る値に置くことになり、1フレームごとに画面全体が作り直される（`ProfileTabRowSpot`）。読むのは払い始めだけ
    var rowOverflow: () -> CGFloat = { 0 }
    /// 画面を開いて手が空いたら先に作っておく札（人のページの地図——払いの途中に初めて作ると引っかかる）
    var prebuilt: [Tab] = []
    /// 選んでいる札から2つ以上離れた札の中身を捨てるか（2026-10-31 #426 確かめ役の見直し・ホームの重さ）。
    /// 既定は持ち続ける（マイページ・人のページ）。ホームは写真の一覧が長いので、選んでいる札と左右の隣だけを持つ
    /// ——隣へは払っている間に作り（`willShow`）、戻りは隣なので作り直さない（`ProfileTabPages.trim`）。
    /// **直前に選んでいた札は捨てない**（2026-10-31 #426 2回目の確かめ）: 選び替えた直後に捨てると、滑っている
    /// 最中に出ていく札が空になり、すぐ戻ると作り直して #423 で消した「ちらつき」が戻る。ばねが落ち着く時間を
    /// 待って捨てる案は採らない——待ち時間の間に続けて替えると、どの札を捨てるかが時間でずれ、
    /// 「視差効果を減らす」で滑らない回とも決まりが割れる。直前の札を残す方が、いつも同じ札が残って手ざわりが揃う
    var keepsDistantPages: Bool = true
    /// 払いを受ける枠を上へ広げる量（ホーム・2026-10-31 #426 確かめ役の見直し）。ホームは札の行が節の見出しで、
    /// 札の行と中身にそれぞれ払いを付けると、留まった札の行（中身の上に重なる）の上で2つが指を取り合い、
    /// 札の行の上の払いでは中身が指に付いてこなかった。中身の払い1つの枠を札の行まで広げ、どちらで払っても同じにする
    var swipeExtendsUp: CGFloat = 0
    /// 縦の送りの外に重ねた札の行（ホームの留まった札）と、中身の横の量の箱を分け合う（`ProfileTabOverlaySwipe`）。
    /// nil なら入れ物が自分の箱を持つ（マイページ・人のページ）
    var control: ProfileTabPagerControl<Tab>? = nil
    @ViewBuilder let page: (Tab) -> Page

    /// 作ってある札。**最初は空**で、出たとき（`onAppear`）に選んでいる札を入れる——以前は `.posts` 決め打ちで、
    /// 区分の型を広げたので初めの札を決められない（選んでいる札は `shown` で作るので、空でも中身は出る）
    @State private var pages = ProfileTabPages<Tab>()
    /// 指に付いてきている横の量。**入れ物の `body` はこれに依存しない**（2026-10-28 確かめ役の見直し）——
    /// `@State` に箱（参照）を置くだけで中を見張らないので、払っている間に毎フレーム全部の札の `page()` を
    /// 作り直さない。読むのは中身をずらす小さな子（`ProfileTabDragOffset`）だけ
    @State private var drag = ProfileTabDrag()
    /// 選んでいない札を下へずらす量（払い始めに `rowOverflow` を写す）
    @State private var lift: CGFloat = 0

    /// 横の量の箱。外から分け合う箱（`control`）があればそれ、無ければ自分の箱
    private var dragBox: ProfileTabDrag { control?.drag ?? drag }

    /// 払っている間（毎フレーム）: 隣の札を下げる量を写し、まだ作っていなければ作る（指の後ろから空の札が出てこない）。
    /// 状態を書くのは変わるときだけ
    private func prepare(_ next: Tab) {
        let overflow = rowOverflow()
        if lift != overflow { lift = overflow }
        if !pages.isBuilt(next) { pages.select(next) }
    }

    var body: some View {
        ProfileTabDragOffset(drag: dragBox, content:
            ProfileTabPagerLayout(index: tabs.firstIndex(of: selection) ?? 0) {
                ForEach(tabs, id: \.self) { option in
                    let shown = option == selection
                    Group {
                        if pages.isBuilt(option) || shown {
                            page(option)
                        } else {
                            Color.clear.frame(height: 0)
                        }
                    }
                    // **2026-10-28 判断（確かめ役: 深く送ってから払うと、入ってくる札が空に見えた）。**
                    // 隣の札は札の行の真下から並ぶので、深く送った回はいま見えている高さより上に頭があった。
                    // 払い始めに、選んでいない札を「札の行を上端へ送ったときの位置」まで下げて見せる
                    // （Instagram と同じく、隣の札は頭から）。替えたら呼ぶ側が札の行を上端へ送り
                    // （`ProfileTabScroll.scrollsToRow`）、同じ動きでこのずらしが 0 に戻るので、新しい札は跳ばない。
                    // 払い始めに札の行を先に上端へ送る案は採らない——指の下の一覧が縦に飛ぶ
                    .offset(y: shown ? 0 : lift)
                    .environment(\.isShownTabPage, shown)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
                }
            }
        )
        .frame(minHeight: minHeight, alignment: .top)
        .clipped()
        .modifier(ProfileTabSwipe(tabs: tabs, selection: $selection,
                                  enabled: !swipeBlocked.contains(selection), follow: dragBox,
                                  extendsUp: swipeExtendsUp,
                                  willShow: { next in prepare(next) }))
        .onAppear {
            pages.select(selection)
            // 重ねた札の行の払いからも、隣の札を作って下げる（`ProfileTabOverlaySwipe`）
            control?.willShow = { next in prepare(next) }
        }
        .onChange(of: selection) { previous, next in
            pages.select(next)
            if !keepsDistantPages { pages.trim(around: next, keeping: previous, in: tabs) }
        }
        // 払いの途中で画面を離れたら、ずらしを残さない
        .onDisappear { dragBox.offset = 0 }
        // 札の並びから、開いている札が消えたら（「人気」の写真が無くなった）先頭の札へ移る。型を深くしないよう、先に作る待ちと同じ所で見る
        .task(id: tabs.contains(selection)) {
            if let landing = ProfileTabPages.landing(from: selection, in: tabs) {
                selection = landing
                return
            }
            // 開いてすぐは見えている札の読み込みを優先し、少し待ってから作る
            guard !prebuilt.isEmpty else { return }
            try? await Task.sleep(nanoseconds: ProfileTabPrebuild.delayNanoseconds)
            guard !Task.isCancelled else { return }
            for tab in prebuilt where tabs.contains(tab) && !pages.isBuilt(tab) { pages.select(tab) }
        }
    }
}

private struct ShownTabPageKey: EnvironmentKey {
    static var defaultValue: Bool { true }
}

extension EnvironmentValues {
    /// いま選んでいる札の中身か。札を替えても中身は捨てずに持つので、`onDisappear` は来ない——
    /// 離れたときに片づける物（棚の見開きなど）はこれを見る。横にめくる入れ物の外ではいつも真
    var isShownTabPage: Bool {
        get { self[ShownTabPageKey.self] }
        set { self[ShownTabPageKey.self] = newValue }
    }
}

/// めくりの入れ物の外から中身を払うための箱（ホームの留まった札・`ProfileTabOverlaySwipe`）。
/// 横の量の箱（`drag`）を入れ物と分け合い、入れ物は「隣の札を作って下げる」手順（`willShow`）を入れる
final class ProfileTabPagerControl<Tab: Hashable> {
    let drag = ProfileTabDrag()
    var willShow: ((Tab) -> Void)?

    init() {}
}

/// 縦の送りの中を流れる「札の行＋横にめくる中身」（2026-10-31 判断・#426）。
///
/// 人のページ（`UserProfileView`）で組んだ形——札の行の位置の控え（`ProfileTabRowSpot`）・深く送ってから替えたら
/// 札の行を上端へ（`ProfileTabScroll.scrollsToRow`）・払っている間に隣の札を下げる（`rowOverflow`）・最低の高さ
/// （`minPageHeight`）——を1つにまとめた。フォロー一覧・ストーリーの分析・すれちがい帳・着想の棚がこれを使う
/// （画面ごとに同じ手順を写さない）。**置くのは縦の `ScrollView` の中**（見えている上端が 0 の画面）。
/// 札の行は上に留めない（マイページ・ホームのように留める画面は、それぞれの留め方で `ProfileTabBar` と
/// `ProfileTabPager` を直に使う）
struct ProfileTabSection<Tab: PagedTab, Page: View>: View {

    let tabs: [Tab]
    @Binding var selection: Tab
    /// 縦の送りの見えている高さ（呼ぶ側が `onGeometryChange` で測る）。0 なら最低の高さを付けない
    var viewport: CGFloat = 0
    /// 札の行と中身の間
    var spacing: CGFloat = JPSpace.m
    /// 札の字の左右の余白（`ProfileTabBar.gutter`）
    var gutter: CGFloat = ProfileTabStyle.gutter
    /// 札の名前の右の数（`ProfileTabBar.detail`）
    var detail: (Tab) -> String? = { _ in nil }
    @ViewBuilder let page: (Tab) -> Page

    @State private var row = ProfileTabRowSpot()
    @State private var rowHeight: CGFloat = ProfileTabStyle.height
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 札の行の目印（替えたら頭から）。1つの画面に1つだけ置く
    static var rowID: String { "tabs.section.row" }

    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: spacing) {
                ProfileTabBar(tabs: tabs, selection: $selection, gutter: gutter, detail: detail)
                    .modifier(ProfileTabSwipe(tabs: tabs, selection: $selection))
                    .id(Self.rowID)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .scrollView)
                    } action: { frame in
                        if let height = row.record(frame, height: rowHeight) { rowHeight = height }
                    }
                ProfileTabPager(tabs: tabs, selection: $selection,
                                minHeight: viewport > 0
                                    ? ProfileTabScroll.minPageHeight(viewport: viewport, visibleTop: 0,
                                                                     rowHeight: rowHeight, spacing: spacing)
                                    : 0,
                                rowOverflow: { ProfileTabScroll.rowOverflow(rowMinY: row.minY, visibleTop: 0) }) { tab in
                    page(tab)
                }
            }
            // 深く送ってから札を替えたら、新しい札は頭から（札の行を上端へ）。まだ送っていなければそのまま
            .onChange(of: selection) { _, _ in
                guard ProfileTabScroll.scrollsToRow(rowMinY: row.minY, visibleTop: 0) else { return }
                withAnimation(ProfileTabMotion.animation(reduceMotion: reduceMotion)) {
                    reader.scrollTo(Self.rowID, anchor: .top)
                }
            }
        }
    }
}

/// 画面を開いてから先に札を作るまでの待ち
enum ProfileTabPrebuild {
    static let delayNanoseconds: UInt64 = 1_200_000_000
}

/// 指に付いてくる横の量の箱。**見張るのは2つだけ**: 中身をずらす `ProfileTabDragOffset` と、
/// 札の行「絵と字」の線を寄せる `ProfileTabColumnRow`（マイページ・人のページの札の行が `follow` で渡す・2026-11-13 #187）。
/// 入れ物（`ProfileTabPager`・画面）は持つだけ——払っている間に描き直すのは、この2つの小さな子に限る
final class ProfileTabDrag: ObservableObject {
    @Published var offset: CGFloat = 0
    /// 払っている中身の幅（`offset` より先に書く。見張らない）。札の行「絵と字」が線を寄せる割合の分母
    /// （`ProfileTabColumnStyle.progress`・2026-11-13 #187）
    var width: CGFloat = 0
}

/// 中身を横にずらす小さな子。払っている間に描き直すのはここだけ。**中身は親が作った値で受け取る**
/// （作り方の関数で受けると、ここが描き直すたびに全部の札の `page()` を呼び直す）
struct ProfileTabDragOffset<Content: View>: View {
    @ObservedObject var drag: ProfileTabDrag
    let content: Content

    var body: some View {
        content.offset(x: drag.offset)
    }
}

/// どの札の中身を作ってあるか（画面を持たない計算）。**一度作った札は持ち続ける**
struct ProfileTabPages<Tab: Hashable>: Equatable {

    private(set) var built: [Tab]

    init() { built = [] }

    init(initial: Tab) { built = [initial] }

    /// 選んだ札を「作ってある」に足す（二度足さない）
    mutating func select(_ tab: Tab) {
        if !built.contains(tab) { built.append(tab) }
    }

    func isBuilt(_ tab: Tab) -> Bool { built.contains(tab) }

    /// 選んでいる札から2つ以上離れた札を捨てる。左右の隣と、**直前に選んでいた札**（`keeping`）は残す——
    /// 払って戻るときに作り直さない・滑っている最中に出ていく札を空にしない
    mutating func trim(around selected: Tab, keeping previous: Tab? = nil, in tabs: [Tab]) {
        guard let center = tabs.firstIndex(of: selected) else { return }
        built.removeAll { tab in
            if tab == previous { return false }
            guard let index = tabs.firstIndex(of: tab) else { return true }
            return abs(index - center) > 1
        }
    }

    /// 開いている札が並びから消えたときの行き先（先頭の札）。並びにあれば nil
    static func landing(from selected: Tab, in tabs: [Tab]) -> Tab? {
        tabs.contains(selected) ? nil : tabs.first
    }

    /// 選んだ札から見た、その札の置き場（画面幅いくつ分右か。左は負）
    static func offset(of tab: Tab, selected: Tab, in tabs: [Tab]) -> Int {
        guard let i = tabs.firstIndex(of: tab), let s = tabs.firstIndex(of: selected) else { return 0 }
        return i - s
    }
}

/// 札の中身を横に並べる。**高さは選んだ札のぶんだけ**（ほかの札の高さで行が伸び縮みしない）
struct ProfileTabPagerLayout: Layout {

    /// 選んでいる札の位置
    let index: Int

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.indices.contains(index) else { return CGSize(width: proposal.width ?? 0, height: 0) }
        let selected = subviews[index].sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? selected.width, height: selected.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for i in subviews.indices {
            subviews[i].place(at: CGPoint(x: bounds.minX + Self.x(of: i, selected: index, width: bounds.width),
                                          y: bounds.minY),
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }

    /// 札 `i` の左端（選んだ札が 0・右隣が画面幅）
    static func x(of i: Int, selected: Int, width: CGFloat) -> CGFloat {
        CGFloat(i - selected) * width
    }
}

/// 札の切り替えの動き。**「視差効果を減らす」のときは動かさない**（下線も中身も置くだけ）。
///
/// 2026-10-30 owner 採用（#418・案A）: 0.25 秒の easeOut から **0.28 秒のばね（減衰 0.85）** に替えた。
/// 下線が次の札の幅に伸び縮みしながら滑る動きと、中身の横の送り・札の行へ戻す送りを同じ手ざわりにする
/// （値は `ProfileTabStyle.springResponse`・`springDamping`）
enum ProfileTabMotion {
    static func animation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: ProfileTabStyle.springResponse,
                                     dampingFraction: ProfileTabStyle.springDamping)
    }
}

/// 横の払いで隣の札へ（札の行と中身の両方に付ける）。判定の数は `ProfileTab`（`startsSwipe`・`followOffset`・`settled`）。
///
/// **2026-10-28 判断（owner の実機で投稿から隣の札へ払っても替わらなかった）。** 以前は SwiftUI の
/// `DragGesture` を `simultaneousGesture` で付け、指を離したときに1回だけ判定していた。実機では
/// 縦の `ScrollView` の指の操作（UIKit のパン）が先に始まると SwiftUI の払いが取り消され、`onEnded` が
/// 呼ばれずに終わった——札の行の上の、勢いを付けない送り（UI テストの道）では通るのに、格子の上を普通の
/// 速さで払うと効かなかった。`gesture` に替えると今度は縦のスクロールと写真を押す操作を奪う。
///
/// いまは**縦の送りを持つ `UIScrollView` に、UIKit のパンを1本足す**（`ProfileSwipeCatcher`）:
/// - この部品の枠の中で始まった指だけを見る。動き始めが縦より横で、その向きに隣の札があれば始める
/// - 縦の送りは**こちらが「始めない」と決まってから動く**（`shouldBeRequiredToFailBy`）——横に払っている指で
///   一覧が縦に揺れない／縦に送っている指で札が替わらない（向きの固定）
/// - 始まったら写真を押す操作は取り消される（払って離した指で写真の詳細が開かない）。長押しのメニューは
///   指を止めたときだけなので、払いとはぶつからない
/// - `follow` を渡すと、動いている間の横の量をそこへ書く（中身が指に付いてくる・`ProfileTabPager`）。
///   中身（`ProfileTabPager`）に加え、マイページ・人のページの札の行も同じ箱（`tabPager.drag`）を渡す——
///   札の行の上で払っても中身と線が指に付いてくる（2026-11-13 #187 案 B。線は `ProfileTabColumnRow` が見張る）。
///   渡さない札の行（`ProfileTabSection` の字の札・フォロー一覧など）は、離したときに替わる
///
/// `enabled` が false の札（人のページの地図）では、この部品の枠の中の指を受けない——地図を横に
/// 動かす操作を優先する（2026-10-28 判断: 地図の中で払って札を替えると、地図を動かしたいのか札を替え
/// たいのか指だけでは分けられない。地図から出るのは札の行の払いか札を押す。地図へ入る払いは投稿の中身で効く）
struct ProfileTabSwipe<Tab: PagedTab>: ViewModifier {

    let tabs: [Tab]
    @Binding var selection: Tab
    /// false のときは中の操作（地図など）にだけ渡す
    var enabled: Bool = true
    /// 指に付いてくる横の量の書き込み先（中身を動かす `ProfileTabPager` だけが渡す）
    var follow: ProfileTabDrag? = nil
    /// 指を受ける枠を上へ広げる量（`ProfileTabPager.swipeExtendsUp`）
    var extendsUp: CGFloat = 0
    /// 動いている間、入ってくる隣の札を知らせる（作っておく・縦の位置をそろえる）
    var willShow: ((Tab) -> Void)? = nil
    /// UI テストの記録（`ProfileTabSwipeLog`）での名前。札の行は "row"、中身は "content"
    var probeTag: String = "content"
    /// 枠の中の横に流れる列に指を渡すか（既定は渡す——ホームの PICKS・季節の撮影スポットの列）。
    ///
    /// **2026-11-14 判断（#187 案 B・Mac run 1233 の記録）: 札の行（マイページ・人のページ）は false。**
    /// とても大きい字（AX3・AX5）で札の行が横に送る並び（`ProfileTabColumnRow` の `ScrollView(.horizontal)`）に替わると、
    /// 流れている札の行の上を右へ払っても札が替わらなかった。記録は `pan[row] receive -> no(hscroll)`——この払いが
    /// 札の行そのものの横の送りを「中の横の列」と見て指を渡し、横の送りが端で弾んだだけ（hxRange -105.0〜0）だった。
    /// 4列に入る字（AX1）・留まった札（`ProfileTabOverlaySwipe`）では同じ払いで替わる（AX1 は pan[row] settle next=posts）。
    /// false では指を受け、横の送りは**こちらが「始めない」と決まってから**動く（隣の札が無い向き・縦の動き）——
    /// 払えば札が替わり、選んだ札は横の送りが真ん中へ寄せる（字の大きさで手ざわりを割らない）
    var yieldsToHorizontalScrollers: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background {
                ProfileSwipeCatcher(
                    isEnabled: enabled,
                    tag: probeTag,
                    yieldsToHorizontalScrollers: yieldsToHorizontalScrollers,
                    shouldBegin: { dx, dy in
                        let starts = Tab.startsSwipe(from: selection, in: tabs, dx: dx, dy: dy)
                        ProfileTabSwipeLog.shared.note("pan[\(probeTag)] shouldBegin dx=\(ProfileTabSwipeLog.n(dx)) "
                            + "dy=\(ProfileTabSwipeLog.n(dy)) -> \(starts)")
                        return starts
                    },
                    holdsForTap: { dx, dy in Tab.holdsForTap(from: selection, in: tabs, dx: dx, dy: dy) },
                    onChange: { dx, width in
                        if let next = Tab.neighbor(of: selection, in: tabs, towards: dx) { willShow?(next) }
                        follow?.width = CGFloat(width)
                        follow?.offset = CGFloat(Tab.followOffset(from: selection, in: tabs,
                                                                  dx: dx, width: width))
                    },
                    onEnd: { dx, velocity, width in
                        let next = Tab.settled(from: selection, in: tabs,
                                               dx: dx, velocity: velocity, width: width)
                        ProfileTabSwipeLog.shared.note("pan[\(probeTag)] settle next=\(next.map { "\($0)" } ?? "nil")")
                        withAnimation(ProfileTabMotion.animation(reduceMotion: reduceMotion)) {
                            if let next { selection = next }
                            follow?.offset = 0
                        }
                    })
                    // 枠を上へ広げる（札の行が中身の上の見出しの画面）。広げた分も同じ1つの払いが受ける
                    .padding(.top, -extendsUp)
            }
    }
}

/// 縦の送りの `UIScrollView` に横のパンを足す見えない部品（`ProfileTabSwipe`）。指は受けない——枠の大きさと
/// 位置を測るためだけに置く。UIKit の部分は iOS だけ（`ProfileSwipePanHost`）。Linux の型検査では何も置かない
struct ProfileSwipeCatcher: View {

    var isEnabled: Bool
    /// UI テストの記録（`ProfileTabSwipeLog`）での名前
    var tag: String = ""
    /// 枠の中の横に流れる列に指を渡すか（`ProfileTabSwipe.yieldsToHorizontalScrollers`）
    var yieldsToHorizontalScrollers: Bool = true
    /// 動き始めの横・縦の量で、始めるか
    var shouldBegin: (Double, Double) -> Bool
    /// 触れた所からの横・縦の量で、まだ押しかもしれないか（`PagedTab.holdsForTap`）
    var holdsForTap: (Double, Double) -> Bool
    /// 動いている間（横の量・枠の幅）
    var onChange: (Double, Double) -> Void
    /// 離した・取り消された（横の量・横の速さ・枠の幅）。取り消しは量も速さも 0
    var onEnd: (Double, Double, Double) -> Void

    var body: some View {
        #if os(iOS)
        ProfileSwipePanHost(handlers: self)
        #else
        Color.clear
        #endif
    }
}

#if os(iOS)
/// 押しかもしれない間（`PagedTab.holdsForTap`）は指の動きを受け取らないパン。始まらないので、写真の押しを取り消さない
final class ProfileSwipePan: UIPanGestureRecognizer {

    /// 触れた所からの量（横、縦）で、まだ待つか
    var holds: (Double, Double) -> Bool = { _, _ in false }
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if start == nil { start = touches.first?.location(in: nil) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let start, let point = touches.first?.location(in: nil),
           holds(Double(point.x - start.x), Double(point.y - start.y)) {
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        super.reset()
        start = nil
    }
}

/// `ProfileSwipeCatcher` の UIKit の部分（`isUserInteractionEnabled = false` の見えない UIView）
struct ProfileSwipePanHost: UIViewRepresentable {

    let handlers: ProfileSwipeCatcher

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.backgroundColor = .clear
        probe.isUserInteractionEnabled = false
        probe.coordinator = context.coordinator
        context.coordinator.handlers = handlers
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        context.coordinator.handlers = handlers
        context.coordinator.attach(to: probe)
    }

    static func dismantleUIView(_ probe: Probe, coordinator: Coordinator) {
        coordinator.detach()
    }

    /// 窓に載った・外れたときに、パンを付け替える
    final class Probe: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: self)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {

        var handlers: ProfileSwipeCatcher?
        private weak var probe: UIView?
        private weak var host: UIScrollView?
        private lazy var pan: UIPanGestureRecognizer = {
            let pan = ProfileSwipePan(target: self, action: #selector(handle(_:)))
            pan.maximumNumberOfTouches = 1
            pan.delegate = self
            pan.holds = { [weak self] dx, dy in self?.handlers?.holdsForTap(dx, dy) ?? false }
            return pan
        }()

        /// いちばん近い祖先の `UIScrollView`（縦の送り）にパンを付ける
        func attach(to probe: UIView) {
            self.probe = probe
            guard probe.window != nil else { detach(); return }
            var view = probe.superview
            while let current = view, !(current is UIScrollView) { view = current.superview }
            guard let scroll = view as? UIScrollView else { detach(); return }
            guard scroll !== host || pan.view !== scroll else { return }
            detach()
            scroll.addGestureRecognizer(pan)
            host = scroll
        }

        /// 外す。**払いの途中なら「取り消し」として終える**（画面を離れたときにずらしを残さない）
        func detach() {
            if pan.state == .began || pan.state == .changed {
                handlers?.onEnd(0, 0, Double(probe?.bounds.width ?? 0))
            }
            pan.view?.removeGestureRecognizer(pan)
            host = nil
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let probe, let handlers else { return }
            let width = Double(probe.bounds.width)
            // UI テストの記録（Debug・`-JPPreviewTabSwipeProbe` のときだけ）: 始まり・終わりと移動量・速さ
            let log = ProfileTabSwipeLog.shared
            if log.enabled, pan.state != .changed {
                let move = pan.translation(in: probe), speed = pan.velocity(in: probe)
                let state: String
                switch pan.state {
                case .began: state = "began"
                case .ended: state = "ended"
                case .cancelled: state = "cancelled"
                case .failed: state = "failed"
                default: state = "state\(pan.state.rawValue)"
                }
                log.note("pan[\(handlers.tag)] \(state) dx=\(ProfileTabSwipeLog.n(Double(move.x))) "
                    + "dy=\(ProfileTabSwipeLog.n(Double(move.y))) vx=\(ProfileTabSwipeLog.n(Double(speed.x)))")
            }
            switch pan.state {
            case .began, .changed:
                handlers.onChange(Double(pan.translation(in: probe).x), width)
            case .ended:
                handlers.onEnd(Double(pan.translation(in: probe).x), Double(pan.velocity(in: probe).x), width)
            case .cancelled, .failed:
                handlers.onEnd(0, 0, width)
            default:
                break
            }
        }

        /// この部品の枠の中で始まった指だけ（枠の外の縦の送り・ハイライトの横の列には関わらない）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard gestureRecognizer === pan, let probe, probe.window != nil, handlers?.isEnabled == true else {
                return false
            }
            guard probe.bounds.contains(touch.location(in: probe)) else { return false }
            // 札の行（2026-11-14 #187・`ProfileTabSwipe.yieldsToHorizontalScrollers`）: 札の行の横の送りの上でも指を受ける
            if handlers?.yieldsToHorizontalScrollers == false {
                ProfileTabSwipeLog.shared.note("pan[\(handlers?.tag ?? "")] receive -> yes(row)")
                return true
            }
            // 2026-10-31 判断（#426・ホームの「おすすめ」には横に流れる列がある——PICKS・季節の撮影スポット）:
            // 横に流れる列の上で始まった指は、その列に渡す（列を流したいのか札を替えたいのか指だけでは分けられない）。
            // 札を替えるのは列の外の払いか札を押す
            // UI テストの記録（Debug・`-JPPreviewTabSwipeProbe` のときだけ）: この枠の中の指を受けたか・横の列に渡したか
            if ProfileTabSwipeLog.shared.enabled {
                let inScroller = Self.startsInHorizontalScroller(touch.view, host: host)
                ProfileTabSwipeLog.shared.note("pan[\(handlers?.tag ?? "")] receive -> \(inScroller ? "no(hscroll)" : "yes")")
            }
            return !Self.startsInHorizontalScroller(touch.view, host: host)
        }

        /// 指の下（`view`）から縦の送り（`host`）までの間に、横に流れる `UIScrollView` があるか
        static func startsInHorizontalScroller(_ view: UIView?, host: UIScrollView?) -> Bool {
            var current = view
            while let candidate = current, candidate !== host {
                if let scroll = candidate as? UIScrollView,
                   scroll.isScrollEnabled, scroll.contentSize.width > scroll.bounds.width + 1 {
                    return true
                }
                current = candidate.superview
            }
            return false
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            // ホームの送る人の列が開いている間は札を替える払いを始めない（2026-11-12 札 #543・`PhotoLiftCenter`）
            if gestureRecognizer === pan, PhotoLiftCenter.holding { return false }
            guard gestureRecognizer === pan, let probe, let handlers else { return true }
            var move = pan.translation(in: probe)
            if move == .zero { move = pan.velocity(in: probe) }
            return handlers.shouldBegin(Double(move.x), Double(move.y))
        }

        /// 縦の送りは、こちらが「始めない」と決まってから（向きの固定）。札の行（`yieldsToHorizontalScrollers` が false）の
        /// 中の横に送る並びも同じ——払えば札が替わり、隣の札が無い向き・縦の動きでは横の送りが動く（2026-11-14 #187）
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer === pan && otherGestureRecognizer === host?.panGestureRecognizer
                || gestureRecognizer === pan && waitsForRow(otherGestureRecognizer)
        }

        /// `other` が、この部品の枠の中にある横に送る並び（札の行の `ScrollView(.horizontal)`）の送りか。
        /// 札の行（`yieldsToHorizontalScrollers` が false）のときだけ
        private func waitsForRow(_ other: UIGestureRecognizer) -> Bool {
            guard handlers?.yieldsToHorizontalScrollers == false, let probe, let host,
                  let scroll = other.view as? UIScrollView, scroll !== host,
                  scroll.panGestureRecognizer === other, scroll.isDescendant(of: host) else { return false }
            let frame = scroll.convert(scroll.bounds, to: probe)
            let inside = probe.bounds.insetBy(dx: -1, dy: -1).contains(frame)
            // UI テストの記録（Debug・`-JPPreviewTabSwipeProbe` のときだけ）: 横の送りを待たせたか（枠に入らなければ待たせない）
            ProfileTabSwipeLog.shared.note("pan[\(handlers?.tag ?? "")] holds hscroll -> \(inside)")
            return inside
        }
    }
}
#endif

/// 札の行の位置の控え（マイページ・人のページ）。
///
/// **2026-10-28 判断（owner「スクロールするとなんか重い」）: 送るたびに変わる上端を `@State` に置かない。**
/// 札の行の上端は送るたびに（1フレームごとに）変わる。`@State` の値に書くと、そのたびに画面の
/// `body` ぜんぶ（見出し・保持した全部の札の `page()`）が作り直されていた。上端を読むのは
/// 札を替えたとき（`scrollsToRow`）と払い始め（`rowOverflow`）だけなので、見張らない箱に控える
/// （`@State` に置くのは箱の参照だけ。中を書き換えても描き直さない・`ProfileTabDrag` と同じ形）。
/// 高さは最低の高さの計算（描く値）に使い、文字の大きさでしか変わらないので、変わったときだけ返す
final class ProfileTabRowSpot {
    /// 札の行の上端（スクロールの見えている枠から）
    private(set) var minY: CGFloat = 0

    /// 測った枠を控える。戻り値は**描き直しが要るときだけ**新しい高さ（上端だけ動いた回は nil）
    func record(_ frame: CGRect, height current: CGFloat) -> CGFloat? {
        minY = frame.minY
        return frame.height == current ? nil : frame.height
    }
}

/// 札の行の位置の計算（画面を持たない計算・2026-10-24 確かめ役の見直し）
enum ProfileTabScroll {

    /// 札の行の目印（`ScrollViewReader.scrollTo`）
    static let rowID = "profile.tabs.row"

    /// 札を替えたとき、札の行を画面の上端へ送るか。**札の行が見えている上端より上へ出ているときだけ**
    /// （深く送ってから替えた回）。まだ送っていない回はそのまま（見出しを見ていた人を動かさない）
    /// - Parameters:
    ///   - rowMinY: 札の行の上端（スクロールの見えている枠から測る）
    ///   - visibleTop: 見えている上端（カバーを時計の裏まで伸ばしたマイページは時計の下＝安全域の高さ。ほかは 0）
    static func scrollsToRow(rowMinY: CGFloat, visibleTop: CGFloat) -> Bool {
        rowMinY < visibleTop - 0.5
    }

    /// 区分の札を上に留めるか（マイページ・#418）。札の行が見えている上端を越えた（`scrollsToRow` と同じ境）とき。
    /// ちょうど上端に居るとき（替えて頭へ送った直後）は元の行がそのまま見えている
    static func pinsRow(rowMinY: CGFloat, visibleTop: CGFloat) -> Bool {
        scrollsToRow(rowMinY: rowMinY, visibleTop: visibleTop)
    }

    /// 札の行が見えている上端からどれだけ上へ出ているか（出ていなければ 0）。払っている間、選んでいない札を
    /// これだけ下げると、札の行を上端へ送ったときの位置に頭が来る（`ProfileTabPager.lift`・2026-10-28）
    static func rowOverflow(rowMinY: CGFloat, visibleTop: CGFloat) -> CGFloat {
        scrollsToRow(rowMinY: rowMinY, visibleTop: visibleTop) ? visibleTop - rowMinY : 0
    }

    /// `scrollTo` の目印の縦の割合。札の行の上端を `visibleTop` に合わせる
    /// （`scrollTo` は札の行の中の同じ割合の点を、見えている枠の同じ割合の点にそろえる）
    static func anchorY(visibleTop: CGFloat, viewport: CGFloat, rowHeight: CGFloat) -> CGFloat {
        let room = viewport - rowHeight
        guard room > 0 else { return 0 }
        return min(1, max(0, visibleTop / room))
    }

    /// 札の中身の最低の高さ。**見えている高さ − 札の行と間**——いちばん下まで送っても札の行が
    /// 上端に残る（短い札へ替えても位置が詰められず、札の行が跳ばない）。余計な空きは作らない
    static func minPageHeight(viewport: CGFloat, visibleTop: CGFloat, rowHeight: CGFloat, spacing: CGFloat) -> CGFloat {
        max(0, viewport - visibleTop - rowHeight - spacing)
    }
}

/// 同じ入力なら前の答えを返す控え。**保持した札の中身の計算を、描き直しのたびに走らせない**
/// （見えていない札の分まで毎回計算していた・2026-10-24 確かめ役の見直し）。
/// 入力の比べは `==`（配列は同じ入れ物なら中身を見ずに一致する）
final class DerivedMemo<Key: Equatable, Value> {
    private var last: (key: Key, value: Value)?
    /// 計算した回数（テスト用）
    private(set) var computeCount = 0

    init() {}

    func value(for key: Key, _ make: () -> Value) -> Value {
        if let last, last.key == key { return last.value }
        let value = make()
        last = (key, value)
        computeCount += 1
        return value
    }
}

/// マイページの札の中身の計算の控え（写真・公開一覧・見せない人・行きたい場所の鍵が変わったときだけ計算し直す）
final class MyPageTabMemo {

    struct PoolKey: Equatable {
        let feed: [Photo]
        let mine: [Photo]
        let hidden: ModerationSnapshot?
    }

    struct WantedKey: Equatable {
        let keys: Set<String>
        let pool: [Photo]
    }

    struct SavedKey: Equatable {
        let ids: Set<String>
        let publicPool: [Photo]
        let mine: [Photo]
    }

    let shelf = DerivedMemo<[Photo], [TripBook.Trip]>()
    let posted = DerivedMemo<[Photo], [LibraryTrips.PostedShot]>()
    let publicPool = DerivedMemo<PoolKey, [Photo]>()
    let unfilteredPool = DerivedMemo<PoolKey, [Photo]>()
    let pool = DerivedMemo<PoolKey, [Photo]>()
    let wanted = DerivedMemo<WantedKey, [DerivedSpot.Place]>()
    let unfilteredWanted = DerivedMemo<WantedKey, [DerivedSpot.Place]>()
    let saved = DerivedMemo<SavedKey, [Photo]>()
    /// 旅の記録の数（見出しの下の節）。2026-10-28 判断: 描き直しのたびに数え直していた（古い順の並べ替え3回・
    /// 国の名前の当てはめ）ので、写真が変わったときだけ数える
    let travel = DerivedMemo<[Photo], ProfileTravelRecord.Summary>()
    /// 投稿の格子の「複数枚」の印の写真（同じく写真が変わったときだけ）
    let multiple = DerivedMemo<[Photo], Set<String>>()
    /// 札「人気」の並べ替え（同じく写真が変わったときだけ）
    let popular = DerivedMemo<[Photo], ProfilePopular>()
    /// 行きたい場所の観光スポットの行と、行けた場所（2026-12-13 判断: 索引 1,000 件超の表を描き直しのたびに作っていた）
    let officialRows = DerivedMemo<OfficialRowsKey, WishSpotIndex.Listing>()
    let visits = DerivedMemo<VisitsKey, [String: Photo]>()

    struct OfficialRowsKey: Equatable {
        let keys: Set<String>
        let index: WishSpotIndex
    }

    struct VisitsKey: Equatable {
        let keys: Set<String>
        let mine: [Photo]
        let spots: [OfficialSpot]
    }

    init() {}

    func officialWishRows(keys: Set<String>, index: WishSpotIndex) -> WishSpotIndex.Listing {
        officialRows.value(for: OfficialRowsKey(keys: keys, index: index)) {
            index.listing(keys: keys)
        }
    }

    func wishVisits(keys: Set<String>, mine: [Photo], spots: [OfficialSpot]) -> [String: Photo] {
        visits.value(for: VisitsKey(keys: keys, mine: mine, spots: spots)) {
            WishVisit.visits(keys: keys, mine: mine, spots: spots)
        }
    }

    func travelSummary(_ photos: [Photo]) -> ProfileTravelRecord.Summary {
        travel.value(for: photos) { ProfileTravelRecord.Summary(photos: photos) }
    }

    func multiPhotoIds(_ photos: [Photo]) -> Set<String> {
        multiple.value(for: photos) { PhotoGroups.multiPhotoIds(photos) }
    }

    func shelfTrips(_ photos: [Photo]) -> [TripBook.Trip] {
        shelf.value(for: photos) { TripBook.shelfTrips(from: photos, labels: TripBookNames.own) }
    }

    func postedShots(_ photos: [Photo]) -> [LibraryTrips.PostedShot] {
        posted.value(for: photos) { LibraryTrips.postedShots(of: photos) }
    }

    /// 見せない人を落とした公開一覧
    func visibleFeed(_ feed: [Photo], hidden: ModerationSnapshot) -> [Photo] {
        publicPool.value(for: PoolKey(feed: feed, mine: [], hidden: hidden)) { hidden.visible(feed) }
    }

    func wishlistPool(own: [Photo], feed: [Photo], hidden: ModerationSnapshot) -> [Photo] {
        pool.value(for: PoolKey(feed: feed, mine: own, hidden: hidden)) {
            MyPageView.wishlistPool(own: own, feed: feed, hidden: hidden)
        }
    }

    func unfilteredWishlistPool(own: [Photo], feed: [Photo]) -> [Photo] {
        unfilteredPool.value(for: PoolKey(feed: feed, mine: own, hidden: nil)) {
            ProfileSections.wishlistPool(feed: feed, mine: own)
        }
    }

    func wantedPlaces(keys: Set<String>, pool: [Photo]) -> [DerivedSpot.Place] {
        wanted.value(for: WantedKey(keys: keys, pool: pool)) {
            ProfileSections.wantedPlaces(keys: keys, pool: pool)
        }
    }

    func unfilteredWantedPlaces(keys: Set<String>, pool: [Photo]) -> [DerivedSpot.Place] {
        unfilteredWanted.value(for: WantedKey(keys: keys, pool: pool)) {
            ProfileSections.wantedPlaces(keys: keys, pool: pool)
        }
    }

    func savedPhotos(ids: Set<String>, publicPool: [Photo], mine: [Photo]) -> [Photo] {
        saved.value(for: SavedKey(ids: ids, publicPool: publicPool, mine: mine)) {
            LikedPhotos.resolve(ids, in: [publicPool, mine])
        }
    }
}

/// 人のページの旅の記録・旅の棚の計算の控え（2026-10-28 判断・マイページの `MyPageTabMemo.travelSummary` と同じ理由）。
/// 写真かブロックの関係が変わったときだけ数える
final class OthersTravelMemo {

    struct Key: Equatable {
        let photos: [Photo]
        let blocked: Bool
    }

    let summary = DerivedMemo<Key, ProfileTravelRecord.Summary>()
    let shelf = DerivedMemo<Key, ProfileTravelRecord.OthersShelf>()

    init() {}

    func othersSummary(_ photos: [Photo], blocked: Bool) -> ProfileTravelRecord.Summary {
        summary.value(for: Key(photos: photos, blocked: blocked)) {
            ProfileTravelRecord.othersSummary(photos, blocked: blocked)
        }
    }

    func othersShelf(_ photos: [Photo], blocked: Bool) -> ProfileTravelRecord.OthersShelf {
        shelf.value(for: Key(photos: photos, blocked: blocked)) {
            ProfileTravelRecord.othersShelf(photos, blocked: blocked)
        }
    }
}
