import SwiftUI

/// **今週のお題**（札 #537 案2・2026-11-11。前は「今日のテーマ」・モック1 の「今日のミッション」）。
///
/// **通信をしない。** お題は日付から決まり（`WeeklyTheme`）、参加したかどうかは自分の写真を見て決める。
/// **みんなの参加**は公開の写真（今週お題のタグを付けて載せたもの）を横に並べる——数はその写真の数で、
/// サーバーで数えた値ではない（`WeeklyTheme.participants`）。押すとそのタグの写真の一覧へ
struct WeeklyThemeCard: View {

    /// 公開の写真（ブロックを落としたもの）。**みんなの参加**に使う
    let photos: [Photo]
    /// 自分の写真（参加したかの判定に使う）
    let myPhotos: [Photo]
    /// ホームの上段で横にめくる並びの中か（`HomeTopCardView`）。並びの中では
    /// 外の余白を持たず、隣の札と背を揃えるため高さいっぱいに伸びる
    var inCarousel = false

    /// 今週のお題。**札を作るときに1回だけ決める**（2026-12-14 軽量化・札 #899。前は body のたびに7回決めていた）。
    /// 札は持ち物が変わらないので、body は作り直したときにしか走らない（前と同じ時に決め直す）
    private let theme = WeeklyTheme.current()

    /// 札の中身（みんなの参加）の控え。今週のお題と公開の写真が同じなら前の答えを返す
    /// （2026-12-14 軽量化・札 #899。前は body のたびに公開の写真を全部なめていた）
    @State private var contentMemo = DerivedMemo<WeeklyThemeCardContent.Key, WeeklyThemeCardContent>()

    /// 札に並べる参加の数の上限（幅 24 の写真。右の「参加する」と並んで1行に収める）
    nonisolated static let participantThumbs = 3
    /// 参加の写真の大きさ（板の 1 行 12pt の字より一段大きく、札の背に収まる）
    nonisolated static let participantSize: CGFloat = 24
    /// 参加の行の当たりを広げる量。上は題（押せない）へ、下は札の端まで。合わせて 12 ＋ 24 ＋ 8 ＝ 44
    /// （「参加する」は右か、間 8 をおいた下にあるので重ならない・2026-12-28）
    nonisolated static let participantTapTop: CGFloat = 12
    nonisolated static let participantTapBottom: CGFloat = 8

    /// **v2（2026-10-14・Main の板の「TODAY'S THEME」の札）**: 隣の札（`HomeTopCardView`）と同じ
    /// 地（#0E0E0F）・白 8% の縁・角 16。眉は真鍮＋消える線、題は明朝、説明は text-2。
    /// 「参加する」は**写真のある画面の主ボタン＝白**（CLAUDE.md・`JPPillStyle.main(onPhoto: true)` の塗りと字）。
    ///
    /// **2026-12-28（板 HomeTopCards）: 背を隣の札（96）にそろえ、字の後ろの写真をやめた。** 左に 眉、題、一行、
    /// 右の真ん中に「参加する」（見た目 36・当たり 44）。並ばないときは下（`TopCardSideRow`）
    ///
    /// **#537 案2（2026-11-11）: 今週の参加があれば、説明の行を「みんなの参加」の行に替える**
    /// （24 の写真を最大3枚、入らなければ1枚か0枚＋「今週 N件の投稿」）。参加が0件の週は説明のまま
    var body: some View {
        let now = Date()
        let content = contentMemo.value(for: WeeklyThemeCardContent.Key(theme: theme, week: WeeklyTheme.weekRange(now),
                                                                        photos: photos)) {
            WeeklyThemeCardContent.make(theme: theme, photos: photos, now: now)
        }
        let participants = content.participants
        TopCardSideRow {
            VStack(alignment: .leading, spacing: HomeTopCardView.lineSpacing) {
                // 眉ラベル。札の地は黒なので真鍮。タグは右に添え書き
                JPEyebrowLine(L("今週のお題", "THIS WEEK"), spoken: L("今週のお題", "This week's theme"),
                              trailing: "#\(theme.tag)")
                Text(theme.title)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if participants.isEmpty {
                    Text(theme.prompt)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    participantsRow(participants).viewTypeBoundary()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewTypeBoundary()
        } button: {
            joinControl.viewTypeBoundary()
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.vertical, HomeTopCardView.verticalInset)
        .frame(maxWidth: .infinity, minHeight: HomeTopCardView.cardHeight,
               maxHeight: inCarousel ? .infinity : nil, alignment: .leading)
        .jpCardFace()
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.l))
        .padding(.horizontal, inCarousel ? 0 : JPSpace.gutter)
    }

    /// **みんなの参加**の行（#537 案2）。押すとお題のタグの写真の一覧（`TagPhotosView`）へ。
    /// 見た目は 24 の行だが、当たりは上下に広げて 44（`contentShape`）。読み上げは1つにまとめる
    private func participantsRow(_ participants: [Photo]) -> some View {
        NavigationLink {
            TagPhotosView(kind: .tag(theme.tag))
        } label: {
            // 字を切らず、入るまで写真を減らす（狭い画面と大きい字）
            ViewThatFits(in: .horizontal) {
                ForEach(Self.thumbSteps(participants.count), id: \.self) { thumbs in
                    participantsFace(participants, thumbs: thumbs)
                }
            }
            .viewTypeBoundary()
            // 字が大きいときは伸びる（決まった高さに切らない）
            .frame(minHeight: Self.participantSize)
            // 当たりを上下に広げて 44 に（並びの高さは 24 のまま）
            .padding(.top, Self.participantTapTop)
            .padding(.bottom, Self.participantTapBottom)
            .contentShape(Rectangle())
            .padding(.top, -Self.participantTapTop)
            .padding(.bottom, -Self.participantTapBottom)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeeklyThemeText.participantsSpoken(participants.count))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.theme.participants")
    }

    /// 参加の行の写真の枚数の候補（多い順）。3枚 → 1枚 → 写真なし
    nonisolated static func thumbSteps(_ count: Int) -> [Int] {
        [participantThumbs, 1, 0].map { min($0, count) }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    private func participantsFace(_ participants: [Photo], thumbs: Int) -> some View {
        HStack(spacing: JPSpace.xxs) {
            ForEach(participants.prefix(thumbs)) { photo in
                RemoteImage(url: photo.gridImageURL, alignment: photo.gridAlignment)
                    .frame(width: Self.participantSize, height: Self.participantSize)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
            }
            Text(WeeklyThemeText.participantsLine(participants.count))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(1)
                .padding(.leading, thumbs > 0 ? JPSpace.xxs : 0)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(WebTheme.text2)
        }
    }

    /// 右の小ボタン（見た目 36・当たり 44）。参加済みは**押せない印**（同じ週に何度も促さない）
    @ViewBuilder
    private var joinControl: some View {
        if WeeklyTheme.hasJoined(theme, myPhotos: myPhotos) {
            HStack(spacing: JPSpace.xxs) {
                Image(systemName: "checkmark.circle.fill")
                    .accessibilityHidden(true)
                Text(L("参加済み", "Joined"))
            }
            .jpCapsuleFace(font: JPOutlineSize.inline.font, text: WebTheme.text, fill: WebTheme.surface,
                           border: Color.clear, fullWidth: false, minHeight: JPOutlineSize.inline.height,
                           textInset: Self.joinInset)
            .fixedSize()
            .padding(.vertical, JPOutlineSize.inline.tapSlack)
        } else {
            Button {
                MissionRouter.shared.join(tag: theme.tag)
            } label: {
                HStack(spacing: JPSpace.xxs) {
                    Text(L("参加する", "Join"))
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .accessibilityHidden(true)
                }
                .viewTypeBoundary()
                .jpCapsuleFace(font: JPOutlineSize.inline.font, text: WebTheme.accentText,
                               fill: JPPillStyle.main(onPhoto: true).fill, border: Color.clear, fullWidth: false,
                               minHeight: JPOutlineSize.inline.height, textInset: Self.joinInset)
                .fixedSize()
                // 当たりは 44（見た目 36 の上下に 4 ずつ）
                .padding(.vertical, JPOutlineSize.inline.tapSlack)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = WeeklyThemeCard
        typealias D = ViewTypeDepth
        return [
            ("WeeklyThemeCard.body", V.Body.self),
            ("WeeklyThemeCard.joinControl", D.type { (v: V) in v.joinControl }),
            ("WeeklyThemeCard.participantsFace", D.type { (v: V, p: [Photo]) in v.participantsFace(p, thumbs: p.count) }),
            ("WeeklyThemeCard.participantsRow", D.type { (v: V, p: [Photo]) in v.participantsRow(p) }),
        ]
    }

    /// 「参加する」の字の左右（板 padding 0 14）
    nonisolated static let joinInset: CGFloat = 14

}

/// 今週のお題の札の中身（みんなの参加）。描くたびに作らず、今週と公開の写真が同じなら
/// 前の答えを使う（`WeeklyThemeCard.contentMemo`・2026-12-14 軽量化・札 #899）
struct WeeklyThemeCardContent {
    /// 控えの鍵（今週のお題・今週の範囲・公開の写真）
    struct Key: Equatable {
        let theme: WeeklyTheme.Theme
        let week: Range<Date>?
        let photos: [Photo]
    }

    /// みんなの参加（`WeeklyTheme.participants`）
    let participants: [Photo]
    static func make(theme: WeeklyTheme.Theme, photos: [Photo], now: Date = Date()) -> WeeklyThemeCardContent {
        WeeklyThemeCardContent(participants: WeeklyTheme.participants(theme, photos: photos, now: now))
    }
}

/// 今週のお題の札の文（試験で読む）
enum WeeklyThemeText {
    /// 「今週 3件の投稿」
    static func participantsLine(_ count: Int) -> String {
        L("今週\(count)件の投稿", count == 1 ? "1 post this week" : "\(count) posts this week")
    }

    /// 読み上げ: 「みんなの参加、今週 3件の投稿」
    static func participantsSpoken(_ count: Int) -> String {
        L("みんなの参加、\(participantsLine(count))", "Everyone's posts, \(participantsLine(count))")
    }
}
