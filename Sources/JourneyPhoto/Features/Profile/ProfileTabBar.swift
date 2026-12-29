import SwiftUI

/// プロフィールの下線の札（板 v2 MyPage・UserProfile の「棚」のタブ）。マイページと人のページで同じ見た目。
///
/// **既定の `segmented` を使わない**——黒地の上で帯だけ明るく浮く。
///
/// **2026-10-30 owner 採用（#418・板「マイページ」の区分の札の案A）**: 字と線を磨いた（値は `ProfileTabStyle`）。
/// - 字 15。選んだ札は真鍮の 600（semibold）、ほかは text-3 の 500（medium）。札の間 24・左右 16・高さ 48（当たり 48）
/// - 真鍮の下線は 2pt・角丸 1・長さは字の幅＋左右 2（`ProfileTabStyle.underlineWidth`）・札の下端。下に白 8% の線
/// - 押している間は字を白 95%、離すと 0.15 秒で戻す（`ProfileTabPressStyle`）
/// - 切り替えは下線が 0.28 秒のばね（減衰 0.85）で次の札の幅に伸び縮みしながら滑る。字の色は 0.15 秒。
///   「視差効果を減らす」では滑らせずに置く（`ProfileTabMotion`）
/// - 送って上に留まったとき（`stuck`・マイページの `pinnedTabRow`）は地を黒 100%・下の線を白 12% に濃くする
/// - **押せる範囲は札の間の半分（12）まで左右に広げる**（2026-10-30 確かめ役の見直し: 字の幅＋2 だけだと「投稿」「保存」が
///   約 34pt で 44 に足りなかった）。並びは「札ごとに左右 12 の余白・端は 16−12＝4」で、見た目は札の間 24・左右 16 のまま。
///   広げた並び（`fill`）では割り当ての幅いっぱいが押せる
///
/// 色だけで言わない——下線と太さと読み上げの「選択中」でも言う。
///
/// **入らなければ（大きい文字・狭い端末）幅いっぱいに割って縮める**（`TabRowLayout`・中身の幅＋余りの等分）。
/// 下線はそのときも字の幅＋左右 2（割り当てた幅いっぱいにしない）
///
/// **2026-10-31 判断（#426）: アプリ全体の下線の札。** 区分の型（`PagedTab`）で受け、ホームのフィード・
/// フォロー一覧・ストーリーの分析・すれちがい帳・着想の棚・写真の編集・地図の見せ方も
/// この1つで描く（画面ごとに見た目と手ざわりを割らない）。画面ごとの違いは、名前の右の数（`detail`）・
/// 真鍮の点（`dot`）・読み上げ（`spokenLabel`）・左右の余白（`gutter`）だけ
struct ProfileTabBar<Tab: PagedTab>: View {

    let tabs: [Tab]
    @Binding var selection: Tab
    /// 上に留まっているか（地を黒 100%・下の線を白 12% に）。人のページは留めないので既定は false
    var stuck: Bool = false
    /// 字の左右の余白（見た目）。既定 16。札の行を画面の端から端まで置き、字を中身の端にそろえる。
    /// 札の入れ物が既に左右を空けている画面は 0（`ProfileTabStyle.rowInset(gutter:)`）
    var gutter: CGFloat = ProfileTabStyle.gutter
    /// 名前の右に添える数（フォロー一覧の人数・図鑑の「3/10」）。SF の等幅数字・選んでも太さは変えない
    var detail: (Tab) -> String? = { _ in nil }
    /// 名前の右上の真鍮の点（ホームの「フォロー中」に新しい写真・#417 ⑨）。お知らせの未読の点と同じ形
    var dot: (Tab) -> Bool = { _ in false }
    /// 読み上げの名前（点があるときに「新しい写真あり」を足す画面など）。nil なら名前と数
    var spokenLabel: ((Tab) -> String)? = nil
    /// 選び替えで中身も動かすか（2026-10-31 #426 確かめ役の見直し）。既定は動かす——横にめくる中身
    /// （`ProfileTabPager`）は札と同じばねで滑る。**札だけの画面（地図・写真の編集）は false**: 下線だけを
    /// ばねで滑らせ、中身は前と同じく一瞬で替える（地図や編集の道具まで、ばねの取引で入れ替えない）
    var movesContent: Bool = true
    /// 札の行「絵と字」で描くか（2026-11-13 owner 承認 #187・案 B）。**プロフィール（マイページ・人のページ）だけ**。
    /// 幅を等しく割り、印（`PagedTab.tabSymbol`）の下に名前、高さ 56（`ProfileTabColumnRow`）。
    /// ホーム・フォロー一覧などは印を持たない区分なので、今の字の札のまま
    var iconColumns: Bool = false
    /// 中身の横の量（`ProfileTabPager` と分け合う箱）。渡すと、払っている間に線が指に付いてくる（`iconColumns` のとき）
    var follow: ProfileTabDrag? = nil
    /// 名前の字の大きさ（`.subheadline` と同じだけ伸びる。既定 15）。縮める下限の計算に使う
    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = ProfileTabStyle.labelSize
    /// 下線を選んだ札へ滑らせる目印（2026-10-24 判断・owner「切り替えスムーズに」）。
    /// 以前は札ごとに「選んでいれば真鍮・でなければ透明」で描き、切り替えで瞬時に入れ替わっていた
    @Namespace private var underline
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if iconColumns {
                ProfileTabColumnRow(tabs: tabs, selection: $selection, drag: follow ?? ProfileTabDrag(),
                                    movesContent: movesContent, spoken: spoken)
                    // 読み上げ: 札の並びを1つのまとまりに（`.isTabBar` の印は付けない・下の注記）
                    .accessibilityElement(children: .contain)
            } else {
                textRow
            }
        }
        // 区切り線は地の側（`background`）——真鍮の下線の上に重ねない
        .background {
            (stuck ? Color.black : Color.clear)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.white.opacity(ProfileTabStyle.lineOpacity(stuck: stuck)))
                        .frame(height: JPStroke.hairline)
                }
        }
    }

    /// 字の札の行（2026-10-30 owner 採用 #418・案A）。ホーム・フォロー一覧・地図の見せ方などの画面
    private var textRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                ForEach(tabs, id: \.self) { option in tab(option, fill: false) }
                Spacer(minLength: 0)
            }
            TabRowLayout(minimum: isCrowded ? WebTheme.minTapTarget : 0) {
                ForEach(tabs, id: \.self) { option in tab(option, fill: true) }
            }
        }
        // 札だけの画面: 選び替えは取引の外で書き、下線（札の行の中）だけをばねで動かす
        .modifier(ProfileTabRowMotion(selection: selection, animation: movesContent ? nil
                                      : ProfileTabMotion.animation(reduceMotion: reduceMotion)))
        // 読み上げ: 札の並びを1つのまとまりにし、札ごとに「3つのうち2つ目」を値で言う（`ProfileTabStyle.position`）。
        // 🔴 **`.isTabBar` の印は付けない**（2026-10-31 #426 2回目の確かめ）: XCUITest はこの印の付いたものを
        // `app.tabBars` として数え、ホームの札の行が画面の下のタブより先に `tabBars.firstMatch` で掴まれる
        // （`SmokeTests`・`CriticalFlowTests`・`ScreenshotTests` の下のタブの探し方が崩れる）。
        // まとまり（`.contain`）は札のボタンをそのまま中に見せるので、`app.buttons["…"]` の探し方は変わらない
        // （マイページの留まった札 `mypage.tabs.pinned` と同じ形）
        .accessibilityElement(children: .contain)
        .padding(.horizontal, ProfileTabStyle.rowInset(gutter: gutter))
    }

    /// 札が6つ以上（写真の編集の「くわしく」・2026-12-29）。ふつうの余白では幅 390 でも入らず、短い「色」の字が切れるので、
    /// 左右に割る並びでは余白を詰め、残りの幅を当たりの小さい札から広げる
    private var isCrowded: Bool { tabs.count > 5 }

    /// 1つの札。下線は字の幅＋左右 2（`fill` のときも割り当てた幅いっぱいにしない）
    private func tab(_ option: Tab, fill: Bool) -> some View {
        let selected = selection == option
        return Button {
            // 滑らせる（「視差効果を減らす」のときは動かさない・`ProfileTabMotion`）。
            // 中身を動かさない画面は取引の外で替え、下線は `ProfileTabRowMotion` が動かす
            if movesContent {
                withAnimation(ProfileTabMotion.animation(reduceMotion: reduceMotion)) {
                    selection = option
                }
            } else {
                selection = option
            }
        } label: {
            label(option, selected: selected)
                .padding(.horizontal, ProfileTabStyle.underlineInset)
                .frame(minHeight: ProfileTabStyle.height)
                .overlay(alignment: .bottom) {
                    // 真鍮の下線は1本だけ。選んだ札へ形ごと移る（`matchedGeometryEffect`）——幅も次の札の字の幅に伸び縮みする。
                    // 長さは字の幅＋左右 2（広げた当たりの余白の内側）。
                    // id に並びの別（`fill`）を足す——`ViewThatFits` の2案が同じ id を持つと、両方が元になる
                    if selected {
                        RoundedRectangle(cornerRadius: ProfileTabStyle.underlineRadius)
                            .fill(WebTheme.accent)
                            .frame(height: JPStroke.emphasis)
                            .matchedGeometryEffect(id: "profile.tab.underline.\(fill)", in: underline)
                    }
                }
                // 真鍮の点（字の右端から 11・上から 9・板 Main）。下線と同じく字の箱に付ける
                .overlay(alignment: .topTrailing) {
                    if dot(option) { ProfileTabDot() }
                }
                // 押せる範囲: 左右に札の間の半分（12）、広げた並びでは割り当ての幅いっぱい
                .padding(.horizontal, fill && isCrowded ? ProfileTabStyle.crowdedHitSlack : ProfileTabStyle.hitSlack)
                .frame(maxWidth: fill ? .infinity : nil)
                .contentShape(Rectangle())
        }
        // 字の色（選んだ・押している）は押し方の部品で 0.15 秒。その動きは色だけに閉じ込め、下線はばねで滑らせる
        .buttonStyle(ProfileTabPressStyle(selected: selected))
        .accessibilityLabel(spoken(option))
        .accessibilityValue(ProfileTabStyle.position(of: option, in: tabs) ?? "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        // 実機の絵の道しるべ（`ScreenshotTests`）。**位置で探させない**
        .accessibilityIdentifier(option.tabIdentifier)
    }

    /// 読み上げの名前（既定は「名前 数」）
    private func spoken(_ option: Tab) -> String {
        if let spokenLabel { return spokenLabel(option) }
        guard let count = detail(option) else { return option.tabTitle }
        return "\(option.tabTitle) \(count)"
    }

    /// 名前（と右の数）。**幅は太字で測る**（選ぶたびに幅が変わって並びが揺れないように）。
    /// 太さは選んでいる札だけ変える（選んだ 600・ほか 500）。数は太さを変えない
    private func label(_ option: Tab, selected: Bool) -> some View {
        HStack(spacing: ProfileTabStyle.detailSpacing) {
            Text(option.tabTitle)
                .font(ProfileTabStyle.font(selected: true))
                .lineLimit(1)
                .hidden()
                .accessibilityHidden(true)
                .overlay {
                    Text(option.tabTitle)
                        .font(ProfileTabStyle.font(selected: selected))
                        .lineLimit(1)
                        // **縮めても 12pt まで**（本文の最小）
                        .minimumScaleFactor(WebTheme.minimumScale(forTextSize: labelSize))
                }
            if let count = detail(option) {
                Text(count)
                    .font(ProfileTabStyle.detailFont)
                    .lineLimit(1)
            }
        }
    }
}

/// 縦の送りの外に重ねた札の行（ホームの留まった札）の横の払い（2026-10-31 #426）。
///
/// 重ねた札は縦の送り（`UIScrollView`）の外なので、縦の送りに足すパン（`ProfileTabSwipe`）が届かない。
/// ここは縦の送りが無い所なので、SwiftUI の指の操作で受けても縦の送りとぶつからない（`ProfileTabSwipe` の注記の
/// 「縦の送りが先に始まると取り消される」件は起きない）。中身の横の量の箱（`ProfileTabPagerControl.drag`）を動かすので、
/// 札の行の上で払っても中身が指に付いてくる。決まりの数は中身の払いと同じ（`PagedTab.startsSwipe`・`settled`）
struct ProfileTabOverlaySwipe<Tab: PagedTab>: ViewModifier {
    let tabs: [Tab]
    @Binding var selection: Tab
    let control: ProfileTabPagerControl<Tab>

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var width: CGFloat = 0
    /// この指で払いを始めたか（nil はまだ決めていない）
    @State private var swiping: Bool?

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width = $0 }
            .simultaneousGesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { value in
                        let dx = Double(value.translation.width)
                        if swiping == nil {
                            swiping = Tab.startsSwipe(from: selection, in: tabs, dx: dx, dy: Double(value.translation.height))
                            // UI テストの記録（Debug・`-JPPreviewTabSwipeProbe` のときだけ）
                            ProfileTabSwipeLog.shared.note("overlay began dx=\(ProfileTabSwipeLog.n(dx)) "
                                + "dy=\(ProfileTabSwipeLog.n(Double(value.translation.height))) -> \(swiping == true)")
                        }
                        guard swiping == true else { return }
                        if let next = Tab.neighbor(of: selection, in: tabs, towards: dx) { control.willShow?(next) }
                        control.drag.width = width
                        control.drag.offset = CGFloat(Tab.followOffset(from: selection, in: tabs, dx: dx, width: Double(width)))
                    }
                    .onEnded { value in
                        defer { swiping = nil }
                        guard swiping == true else { return }
                        let next = Tab.settled(from: selection, in: tabs, dx: Double(value.translation.width),
                                               velocity: Double(value.velocity.width), width: Double(width))
                        ProfileTabSwipeLog.shared.note("overlay ended dx=\(ProfileTabSwipeLog.n(Double(value.translation.width))) "
                            + "vx=\(ProfileTabSwipeLog.n(Double(value.velocity.width))) next=\(next.map { "\($0)" } ?? "nil")")
                        withAnimation(ProfileTabMotion.animation(reduceMotion: reduceMotion)) {
                            if let next { selection = next }
                            control.drag.offset = 0
                        }
                    }
            )
            // 払いの途中で重ねた札が消えたら（送って留まりが外れた・画面を離れた）、`onEnded` は来ない。
            // 取り消しとして終え、中身のずらしを残さない（UIKit の払いの `ProfileSwipePanHost.detach` と同じ扱い）
            .onDisappear {
                if swiping == true { control.drag.offset = 0 }
                swiping = nil
            }
    }
}

/// 札の行の中だけに掛けるばね（`ProfileTabBar.movesContent` が false の画面）。`animation` が nil なら何もしない
/// ——既定の画面に `.animation(nil, value:)` を掛けると、押したときの `withAnimation` まで札の行で消える
struct ProfileTabRowMotion<Value: Equatable>: ViewModifier {
    let selection: Value
    let animation: Animation?

    func body(content: Content) -> some View {
        if let animation {
            content.animation(animation, value: selection)
        } else {
            content
        }
    }
}

/// 札の名前の右上の真鍮の点（8・外へ黒 2 の縁。お知らせの未読の点と同じ形）。
/// 位置は字の右端から 11・上から 9（板 Main の「フォロー中」の点・#417 ⑨）
struct ProfileTabDot: View {
    var body: some View {
        Circle().fill(WebTheme.accent)
            .frame(width: ProfileTabStyle.dotSize, height: ProfileTabStyle.dotSize)
            .overlay(Circle().strokeBorder(WebTheme.background, lineWidth: 2).padding(-2))
            .offset(x: ProfileTabStyle.dotOffset.x, y: ProfileTabStyle.dotOffset.y)
            .accessibilityHidden(true)
    }
}

/// 区分の札の値（2026-10-30 owner 採用 #418・板「マイページ」の区分の札の案A）。
/// Linux のテストで見張るため `nonisolated static` で持つ（`ProfileTabBarStyleTests`）
enum ProfileTabStyle {
    /// 字の大きさ（`.subheadline` ＝ 15）
    nonisolated static let labelSize: CGFloat = 15
    /// 札と札の間（板 gap 24。v2 の 22 から広げた）
    nonisolated static let gap: CGFloat = 24
    /// 左右の余白（字の左の 2 の外側まで）
    nonisolated static let gutter: CGFloat = JPSpace.gutter
    /// 押せる範囲を札の左右に広げる量（札の間の半分）。札の間 24 はこの 2 つ分
    nonisolated static let hitSlack: CGFloat = gap / 2
    /// 札が6つ以上のときの、左右に割る並びの余白（`ProfileTabBar.isCrowded`）
    nonisolated static let crowdedHitSlack: CGFloat = 3
    /// 行の端の余白（左右 16 から、端の札の広げた分を引く）
    nonisolated static let rowInset: CGFloat = gutter - hitSlack
    /// 左右の余白を変えた画面の行の端（見た目の余白から広げた分を引く）。余白が 12 より狭い画面（入れ物が既に
    /// 左右を空けている）では負になり、端の札の当たりが入れ物の外へ 12 まではみ出す——字は入れ物の端にそろう
    nonisolated static func rowInset(gutter: CGFloat) -> CGFloat { gutter - hitSlack }
    /// 札の高さ（当たりも 48）
    nonisolated static let height: CGFloat = 48
    /// 下線を字からはみ出させる量（左右それぞれ）。札の字の左右の余白も同じ
    nonisolated static let underlineInset: CGFloat = 2
    /// 下線の角丸
    nonisolated static let underlineRadius: CGFloat = 1
    /// 押している間の字の白の濃さ
    nonisolated static let pressedOpacity: Double = 0.95
    /// 字の色の入れ替え（選んだ・押した・離した）の秒
    nonisolated static let colorFade: Double = 0.15
    /// 下線のばね（秒・減衰）
    nonisolated static let springResponse: Double = 0.28
    nonisolated static let springDamping: Double = 0.85
    /// 名前と右の数の間
    nonisolated static let detailSpacing: CGFloat = 6
    /// 真鍮の点の大きさと位置（板 Main: 8px・right -11px・top 9px＝字の右端から 11・上から 9）
    nonisolated static let dotSize: CGFloat = 8
    nonisolated static let dotOffset = (x: CGFloat(11), y: CGFloat(9))
    /// 下の線の白の濃さ（ふだん 8%・上に留まったら 12%）
    nonisolated static func lineOpacity(stuck: Bool) -> Double { stuck ? 0.12 : 0.08 }

    /// 下線の長さ＝字の幅＋左右 2
    nonisolated static func underlineWidth(textWidth: CGFloat) -> CGFloat {
        textWidth + underlineInset * 2
    }

    /// 字（選んだ 600＝semibold・ほか 500＝medium。どちらも 15＝subheadline）
    static func font(selected: Bool) -> Font {
        selected ? JPFont.bodyEmphasis : Font.subheadline.weight(.medium)
    }

    /// 札の並びの何番目か（読み上げの値「3つのうち2つ目」）。並びに無ければ nil。
    /// 「2/3」は日本語の VoiceOver で分数（3分の2）と読まれるおそれがあるので、言葉で言う（2026-10-31 #426）
    nonisolated static func position<T: Equatable>(of tab: T, in tabs: [T]) -> String? {
        guard let index = tabs.firstIndex(of: tab) else { return nil }
        return L("\(tabs.count)つのうち\(index + 1)つ目", "\(index + 1) of \(tabs.count)")
    }

    /// 名前の右の数（SF の等幅数字・15・regular）
    static var detailFont: Font {
        JPFont.number(JPTypeScale.body, weight: .regular, relativeTo: .subheadline)
    }

    /// 名前の色。選んでいる札は真鍮（黒地の上だけ——札を置く画面はどれも黒地）
    @MainActor
    static func color(selected: Bool) -> Color {
        selected ? WebTheme.accent : WebTheme.text3
    }

    /// 押している間の色を含めた名前の色（押している間は選んでいても白 95%）
    @MainActor
    static func color(selected: Bool, pressed: Bool) -> Color {
        pressed ? Color.white.opacity(ProfileTabStyle.pressedOpacity) : color(selected: selected)
    }
}

/// 札を押したときの字の色（押している間は白 95%、離すと 0.15 秒で戻す）。選び替えの色も 0.15 秒。
/// **0.15 秒の動きは色だけに閉じ込める**（`value:` 付きの `.animation` だと、中の下線のばねまで 0.15 秒の直線になる）
struct ProfileTabPressStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        // 0.15 秒の動きは字の色だけに付ける（`animation(_:body:)`）。中の下線の動き（ばね）には掛けない
        configuration.label
            .animation(.easeOut(duration: ProfileTabStyle.colorFade)) { content in
                content.foregroundStyle(ProfileTabStyle.color(selected: selected, pressed: configuration.isPressed))
            }
    }
}
