import SwiftUI

/// 探すの最初の画面の写真の段（今日の一問・人気の撮影地・季節・おすすめ・色・機材）。2026-12-24 に `SearchView.swift` から分けた（札 #1059）。
extension SearchView {

    /// 今日の一問の段（2026-11-12 にホームの上の札から移した・案 第10章）。札の面はホームの上の札と同じ（`TopCardFace`）
    @ViewBuilder
    var quizSection: some View {
        if let quiz {
            NavigationLink {
                DailyQuizView(photos: model.everything,
                              photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded, photos: model.everything))
            } label: {
                TopCardFace(eyebrow: L("今日の一問", "DAILY QUIZ"), eyebrowLabel: L("今日の一問", "Today's question"),
                            title: L("この写真はどこ？", "Where is this?"),
                            line: quizAnswered
                                ? L("答えました、明日また新しい写真", "Answered, a new photo tomorrow")
                                : L("4つの中から撮影地を当てる", "Guess the spot from four choices"),
                            // 写真を出すなら作者とライセンスも出す（ホームの札と同じ・出典の頭は切らない `TopCardCredit`）
                            detail: nil, credit: TopCardCredit(photo: quiz.photo),
                            backdrop: nil, backdropURL: quiz.photo.url)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("search.quiz")
        }
    }

    /// 人気スポット（モック2）。**写真から数えた件数**を出す。
    ///
    /// モックの「富士山 12,421件」のような数は、場所そのものの台帳が
    /// 無いので出せない（`api-user` に場所のマスタは無い）。
    /// **この写真たちの中で何枚あるか**なら正確に言える。
    @ViewBuilder
    var popularSpots: some View {
        let spots = model.popularSpots
        if !spots.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("撮影地", "PLACES"), spoken: L("撮影地", "Places"),
                              title: L("人気の撮影地", "Popular places")) {
                    // 行き先はマップの札（板 11）。撮影地のピンが並ぶ
                    Button {
                        TabRouter.shared.openMap()
                    } label: {
                        MoreLink(text: L("地図で見る", "View on map"))
                    }
                    .buttonStyle(.plain)
                }
                // 156×116 の札を横に送る（板 11）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(spots) { spot in
                            spotLink(spot) { spotCard(spot).viewTypeBoundary() }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
    }

    /// 「人気の撮影地」の札の行き先（2026-10-11 判断: 旧「注目スポット」。指すのは写真から導く撮影地）。
    ///
    /// **2枚以上ある地点は、スポットの画面へ**（モック5）。この札が
    /// 指しているのは写真ではなく**場所**で、スポットの画面はその場所の
    /// 写真も並べる（`spotPhotos`）ので、集約へ行くより出るものが多い。
    ///
    /// 🔴 **ここを繋ぐまで、モック5 は誰にも出なかった。** 入口は
    /// 写真の詳細と地図のピンの2つだけで、どちらも「開いた写真の撮影地に
    /// 2枚以上あるか」「ピンをうまく押せるか」に左右される。実際 run 54 の
    /// 巡回では、いちばん新しい写真の撮影地（三条市, 日本）が1枚だったので
    /// 導線が出ず、**実機の絵を1枚も撮れなかった**。
    ///
    /// 1枚だけの地点は今までどおり集約（`TagPhotosView`）へ。どちらにするかは `PopularSpotDestination` が決める
    @ViewBuilder
    private func spotLink<Label: View>(_ spot: DiscoverySections.Spot,
                                       @ViewBuilder label: () -> Label) -> some View {
        NavigationLink {
            // 行き先の計算は開いたときだけ（`PopularSpotDestination`・2026-11-28 判断）。ここで呼ぶと body のたびに走る
            PopularSpotDestination(label: spot.id, photos: model.everything)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        // 実機の絵の道しるべ（`ScreenshotTests`）。**位置で探させない**
        .accessibilityIdentifier("search.spot")
    }

    /// 季節のおすすめ（モック2）。**いまの季節のタグ**から新しい順に。
    /// 3列の格子に1段ぶん、「すべて →」で全部（形は板 12）
    @ViewBuilder
    var seasonal: some View {
        let photos = model.seasonal
        if !photos.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // **「おすすめ」とは書かない**——推薦の口は無く、
                // 中身は「いまの季節のタグが付いた写真」そのもの。
                // どのタグで集めたかは「すべて」の先の注記に出す（板 11 はこの段に説明を置かない）
                sectionHeader(eyebrow: L("いまの季節", "THIS SEASON"), spoken: L("いまの季節", "This season"),
                              title: L("いまの季節の写真", "This season")) {
                    NavigationLink {
                        CollectionPhotosScreen(title: L("いまの季節の写真", "This season"),
                                               note: model.seasonalNote,
                                               photos: model.seasonalAll,
                                               eyebrow: L("いまの季節", "THIS SEASON"), eyebrowSpoken: L("いまの季節", "This season"))
                    } label: {
                        MoreLink(text: Labels.Common.seeAll)
                    }
                    .buttonStyle(.plain)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: WebTheme.gridSpacing),
                                         count: 3),
                          spacing: WebTheme.gridSpacing) {
                    ForEach(photos) { photo in
                        PhotoZoomLink(photo: photo) {
                            PhotoDetailView(photo: photo, context: model.seasonalAll)
                        } label: {
                            PhotoFrame(photo: photo, aspect: 1, corner: 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
                // 押したマスから写真の詳細が広がる（`PhotoZoom`）
                .photoZoomScope(photos)
                // v2（Search の板の `.grid3`）: 格子は端 16 の内側に置き、外枠だけ角 14 で丸める（中のすき間 2 はそのまま）
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// おすすめ · [カテゴリ名]（板 11）。**ホームと同じ塊**（`FeaturedGroups`）の
    /// 先頭の1つ。「すべて見る」の行き先もホームと同じそのカテゴリの集約
    @ViewBuilder
    var featured: some View {
        if let group = model.featured {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                // 2026-12-02 判断: 眉は「ピックアップ」、題は「おすすめ」（Web のホームの節と同じ順）。何のカテゴリかは眉の後ろに添える
                // （「すべて見る」の行き先がそのカテゴリなので、名前を消さない。英語の表示と同じ形）
                sectionHeader(eyebrow: L("ピックアップ\u{2002}\(group.label)", "PICKS\u{2002}\(group.label)"),
                              spoken: L("ピックアップ\u{2002}\(group.label)", "Picks\u{2002}\(group.label)"),
                              title: L("おすすめ", "Picks")) {
                    NavigationLink {
                        TagPhotosView(kind: .category(group.id))
                    } label: {
                        MoreLink(text: Labels.Common.seeAll)
                    }
                    .buttonStyle(.plain)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: WebTheme.gridSpacing) {
                        ForEach(group.photos) { photo in
                            PhotoZoomLink(photo: photo, corner: JPRadius.s) {
                                PhotoDetailView(photo: photo, context: group.photos)
                            } label: {
                                PhotoFrame(photo: photo, aspect: 3.0 / 4.0, corner: JPRadius.s)
                                    .frame(width: 120)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    // 押した札から写真の詳細が広がる（`PhotoZoom`）
                    .photoZoomScope(group.photos)
                }
            }
        }
    }

    /// 撮影地の札（板 11: 156×116・角丸14・枚数は等幅 12——板の 10 は本文の最小 12 に上げた）。
    /// **枚数は数えたもの**
    ///
    /// v2（2026-10-14・Search の板の PLACES）: 名前は明朝（板 16 → 明朝の下限の 18）。写真の上なので白だけ。
    ///
    /// 2026-10-30 判断（owner 採用・#419・Search の板の①）: **「◯枚の写真」の行を外し、名前だけにした。**
    /// 枚数は選ぶ手がかりにならない（並びはもう多い順）。名前は札の下端から 10（板の `padding: 28px 12px 10px`）
    func spotCard(_ spot: DiscoverySections.Spot) -> some View {
        Color.clear
            .frame(width: 156, height: 116)
            .overlay {
                DownsampledRemoteImage(url: spot.cover.gridImageURL, contentMode: .fill,
                                       aspectRatio: spot.cover.aspectRatio.map { CGFloat($0) },
                                       alignment: spot.cover.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
            }
            .overlay(alignment: .bottomLeading) {
                Text(LocationMatch.display(spot.id))
                    .font(JPFont.rowTitle)
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .padding(.horizontal, JPSpace.s)
                    .padding(.top, JPSpace.section)
                    .padding(.bottom, Self.spotNameBottomInset)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.8)],
                                   startPoint: .top, endPoint: .bottom)
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
    }

    /// 撮影地の札の名前と札の下端のあいだ（板の 10・2026-10-30 owner 採用）
    nonisolated static let spotNameBottomInset: CGFloat = 10

    /// 色から探す（モック9-5）。
    ///
    /// **色を持たない写真は出さない。** 代表色はアップロードのときに
    /// 計算して保存するもので、持っていない写真は「色が分からない」の
    /// であって「黒い」のではない。
    @ViewBuilder
    var colors: some View {
        let sections = model.colors
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("色", "COLORS"), spoken: L("色", "Colors"), title: L("色から探す", "Browse by color"))
                // 丸い写真に名前（板 11）。**幅を5つに割り、左から詰めて置く**——色味は最大5つ。
                //
                // 2026-10-30 判断（owner 採用・#419・Search の板の③）: 以前は並んだ数で幅を割っていたので、
                // 色が3つだと1つ1つが広がり、丸が左右に離れて浮いた。いまは数によらず5等分の位置
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top),
                                         count: Self.colorColumnCount),
                          alignment: .leading, spacing: JPSpace.s) {
                    ForEach(sections) { section in
                        NavigationLink {
                            ColorPhotosView(section: section)
                        } label: {
                            colorCircle(section)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
            }
        }
    }

    private func colorCircle(_ section: ColorFamilies.Section) -> some View {
        VStack(spacing: 6) {
            DownsampledRemoteImage(url: section.photos.first?.gridImageURL, contentMode: .fill,
                                       aspectRatio: section.photos.first?.aspectRatio.map { CGFloat($0) },
                                       alignment: section.photos.first?.gridAlignment ?? .center,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                // v2（Search の板）: 実際の写真の丸 62・縁は白 8%
                .frame(width: Self.colorCircleSize, height: Self.colorCircleSize)
                .background(WebTheme.surface, in: Circle())
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
            // 本文の最小 12pt（`.caption` は標準で 12pt・字の大きさの設定に追従する）。
            // 縮めずに2行まで折る（英語の「Forest & nature」が5列に入らない）
            Text(section.family.note)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ColorFamilies.accessibilityLabel(section.family, count: section.count))
    }

    /// 色の丸の大きさ（v2 の板の 62）
    nonisolated static let colorCircleSize: CGFloat = 62

    /// 色の丸の列の数。**並んだ色の数ではなく常に5**（色味の最大の数・2026-10-30 owner 採用）
    nonisolated static let colorColumnCount = 5

    /// 機材から探す。
    ///
    /// 2026-10-30 判断（owner 採用・#419・Search の板の②）: **縦の3行をやめ、横に並べた札3枚にした。**
    /// 札の中は上から カメラの印 → 名前 → 焦点距離。枚数と「›」は外した（数は合図ではなく、
    /// 札全体が押せることは形で分かる）。**写真の無い区分は出さず、残りで幅を等分する**
    /// （`GearGroups.sections` が空の区分を落とす。札は並んだ数の列に割る）。
    ///
    /// **分け方を隠さない**——名前の下の小さい字に「〜35mm」を出す。
    /// レンズ名で分けないのは、ズーム1本が広角も望遠も撮れるから。
    @ViewBuilder
    var gear: some View {
        let sections = model.gear
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                sectionHeader(eyebrow: L("機材", "GEAR"), spoken: L("機材", "Gear"), title: L("機材から探す", "Browse by gear"))
                HStack(spacing: Self.gearCardSpacing) {
                    ForEach(sections) { section in
                        NavigationLink {
                            GearPhotosView(section: section)
                        } label: {
                            gearCard(section)
                        }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(section.group.accessibilityLabel)
                        .accessibilityAddTraits(.isButton)
                        // 実機の絵の道しるべ（`ScreenshotTests`）
                        .accessibilityIdentifier("search.gear.\(section.group.rawValue)")
                    }
                }
                // 3枚の高さをそろえる（大きい字で1枚だけ伸びても、残りも同じ高さに伸ばす。
                // `minHeight` だけでは HStack は高さをそろえず、下端がずれた・2026-10-30 確かめ役の指摘）
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    /// 機材の札（板: 390 幅で約112×88・内側 上下10 左右12・角14・地 surface-1・縁 白8%）
    private func gearCard(_ section: GearGroups.Section) -> some View {
        // 今と同じ線のカメラの印（時間帯の札と同じ部品・`SearchIconCard`）
        SearchIconCard(symbol: "camera", title: section.group.label, detail: section.group.range)
    }

    /// 機材の札の寸法（Search の板の②・2026-10-30 owner 採用）。高さは押せる所の 44 を上回る
    nonisolated static let gearCardHeight: CGFloat = 88
    nonisolated static let gearCardSpacing: CGFloat = 8
    nonisolated static let gearCardPaddingV: CGFloat = 10
    nonisolated static let gearCardPaddingH: CGFloat = 12
    nonisolated static let gearIconSize: CGFloat = 24
    nonisolated static let gearIconGap: CGFloat = 6
    /// 機材の札の名前の行の上限（大きい字で切らずに折る）
    nonisolated static let gearNameLineLimit = 2

    private func sectionHeader(eyebrow: String, spoken: String, title: String) -> some View {
        sectionHeader(eyebrow: eyebrow, spoken: spoken, title: title) { EmptyView() }
    }

    /// 段の見出し。**v2（2026-10-14・Search の板）**: 眉（真鍮＋消える線）と右の「すべて ›」の行（#417 ②）→ 明朝 22
    /// （共通の `JPSectionHeading`・`MoreLink`）。以前は 12pt の灰の小さい見出しだった
    private func sectionHeader<Trailing: View>(eyebrow: String, spoken: String, title: String,
                                               @ViewBuilder trailing: () -> Trailing) -> some View {
        JPSectionHeading(eyebrow: eyebrow, spoken: spoken, title: title, trailing: trailing)
            .padding(.horizontal, JPSpace.gutter)
    }
}
