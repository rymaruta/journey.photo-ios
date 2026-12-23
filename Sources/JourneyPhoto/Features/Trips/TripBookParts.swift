import SwiftUI

/// 開いた一冊の部品（札 #859・2026-12-09 owner 承認・案の頁「今の一冊を、細部まで磨く」）。
/// 投稿した一冊（`TripBookView`）と端末の一冊（`DeviceTripBookView`）で同じ部品を使う。決まりと数は `TripBookReading`。
///
/// 上のバー・いまの日の表示・読んでいる所は `TripBookChrome`

// MARK: - 表紙

/// 表紙（3:4）。写真は状態バーの裏まで伸ばし、下の陰を深くして字を載せる（題の影はやめた）。
/// 眉は「旅の一冊」だけ（自動でまとまった旨は終わりの所の一言へ）。題は2行まで、括弧の前で折る
struct TripBookCover<Photo: View, Badge: View>: View {
    let title: String
    let dateLine: String
    @ViewBuilder let photo: () -> Photo
    @ViewBuilder let badge: () -> Badge

    @Environment(\.tripBookTopInset) private var topInset
    @Environment(\.tripBookReading) private var reading
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 下の陰の段（案の頁: 黒 100% → 24% で 88% → 58% で 42% → 0。高さは表紙の 300/520）
    static var scrimStops: [(location: Double, opacity: Double)] {
        [(0, 0), (0.42, 0.42), (0.76, 0.88), (1, 1)]
    }
    static var scrimHeightRatio: CGFloat { 300.0 / 520.0 }

    var body: some View {
        Color.clear
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    photo()
                        .frame(width: proxy.size.width, height: proxy.size.height + topInset)
                        .clipped()
                        .offset(y: -topInset)
                }
            }
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(stops: Self.scrimStops.map {
                                           Gradient.Stop(color: Color.black.opacity($0.opacity), location: $0.location)
                                       },
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: proxy.size.height * Self.scrimHeightRatio)
                    }
                }
                .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) { text }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 眉ラベル。**写真の上なので白**（真鍮は夕日の写真の上で読めなくなる・`BrandPalette` の規則）
            Text(eyebrow: L("旅の一冊", "TRIP BOOK"))
                .jpEyebrow()
                .foregroundStyle(Color.white.opacity(0.88))
                // 読み上げは「旅の一冊」（「トリップブック」と英語で読ませない）
                .accessibilityLabel(L("旅の一冊", "Trip book"))
            // v2: 字の段の Display（32・`JPTypeScale.display` が「旅の一冊の表紙」）。2行まで、括弧の前で折る
            Text(TripBookReading.coverTitle(title))
                .font(JPFont.photoTitle)
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(TripBookReading.coverTitleLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isHeader)
            Text(dateLine)
                .font(JPFont.mono(13, relativeTo: .footnote))
                .foregroundStyle(WebTheme.muted)
            badge()
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 字の塊の上端で、上のバーの地と題を出す（値は 0.1 刻みで、変わったときだけ知らせる）
        .onGeometryChange(for: Double.self) { proxy in
            TripBookReading.barOpacity(titleTop: Double(proxy.frame(in: .scrollView).minY), reduceMotion: reduceMotion)
        } action: { opacity in
            reading?.setBar(opacity)
        }
    }
}

// MARK: - 持ち主の行（ほかの人の一冊）

/// 表紙の下の持ち主の行（アイコン・名前・›）。押すとプロフィール
struct TripBookOwnerRow: View {
    let userId: String
    let name: String

    var body: some View {
        NavigationLink {
            UserProfileView(userId: userId)
        } label: {
            HStack(spacing: 10) {
                FaceImage(url: UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil), name: name)
                    .frame(width: 32, height: 32)
                    .clipShape(Circle())
                    .accessibilityHidden(true)
                Text(name)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.l)
        .padding(.top, JPSpace.xxs)
        .accessibilityLabel(L("\(name)のプロフィール", "\(name)'s profile"))
        .accessibilityIdentifier("trips.owner")
    }
}

// MARK: - 数字の段

/// 数字の段（いつも3つ）。**読み込み中（nil）は骨組み**（「0」を先に出して跳ねさせない）
struct TripBookFigureRow: View {
    let figures: [TripBookReading.Figure]?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if let figures {
                // 大きな字の設定では縦に1つずつ（3列に詰めると数字が欠ける）
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: JPSpace.s) {
                        ForEach(Array(figures.enumerated()), id: \.offset) { _, figure in cell(figure) }
                    }
                } else {
                    HStack(alignment: .top, spacing: JPSpace.xs) {
                        ForEach(Array(figures.enumerated()), id: \.offset) { _, figure in cell(figure) }
                    }
                }
            } else {
                HStack(alignment: .top, spacing: JPSpace.xs) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: JPSpace.xs) {
                            bone(width: 52, height: 28)
                            bone(width: 44, height: 11)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("読み込み中", "Loading"))
            }
        }
        // 3つを1つの要素に（読み上げは「12 枚、3 撮影地、…」と続けて読む）。
        // スクリーンショットの `31-旅の足取り` がルート図の無い旅で代わりに探す
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trips.stats")
    }

    /// 数1つ（板 TripBook の `.fig`: 28 の数字（semibold）と 13 の単位 → 12 の text-3 の名前）
    private func cell(_ figure: TripBookReading.Figure) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(figure.value)
                    .font(JPFont.figureLarge)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit = figure.unit {
                    Text(unit)
                        .font(JPFont.mono(13, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            Text(figure.label)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bone(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(WebTheme.surface4)
            .frame(width: width, height: height)
    }
}

// MARK: - たどった場所

/// たどった場所: 真鍮の眉 → 図（番号の丸と真鍮の実線。距離が出せれば上に ROUTE の行）→ 1か所1行（番号・何日目・地名・›）。
/// 行を押すと、その日の見出しへ飛ぶ。**2か所以上のときだけ**（呼ぶ側が `isEmpty` で出し分ける）
///
/// 写真が足りる旅（`trace`）では、図の上に写真の窓を出し、線を指でなぞると写真が旅の順にめくれる
/// （2026-12-22・`TripRouteTrace`、`TripTraceModel`、`TripRouteTraceViews`）
struct TripBookRouteCard: View {
    let stops: [TripBook.RouteStop]
    /// 「ROUTE 128 km」。距離が出せない旅は nil（行ごと出さない）
    let routeLine: String?
    /// 線をなぞって写真をめくる並び。写真や場所が足りない旅は nil（図だけ）
    let trace: TripRouteTrace?
    /// 写真に個別ページが在るか（`TripBookView.isPublic`）
    let isPublic: (Photo) -> Bool

    /// なぞる段取り。**見張らない箱**に置く（指が動くたびにこの札と行を描き直さない）
    @State private var tracing: TripTraceModel

    init(stops: [TripBook.RouteStop], routeLine: String?, trace: TripRouteTrace?, isPublic: @escaping (Photo) -> Bool) {
        self.stops = stops
        self.routeLine = routeLine
        self.trace = trace
        self.isPublic = isPublic
        _tracing = State(initialValue: TripTraceModel(trace: trace))
    }

    @Environment(\.tripDayFlip) private var flip

    /// 図の地（v2 の板 TripBook の `#0B0C0E`）
    static let ground = Color(red: Double((TripStyle.routeGround >> 16) & 0xFF) / 255,
                              green: Double((TripStyle.routeGround >> 8) & 0xFF) / 255,
                              blue: Double(TripStyle.routeGround & 0xFF) / 255)
    /// 行の高さ（押せる最小）
    static let rowHeight: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // v2: 真鍮の眉と右へ消える線（板 TripBook）
            JPEyebrowLine(L("たどった場所", "Where you went"))
            if trace != nil {
                TripTraceWindow(model: tracing, isPublic: isPublic)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let routeLine {
                    Text(routeLine)
                        .font(JPFont.meta)
                        .tracking(1.5)
                        .foregroundStyle(WebTheme.text3)
                        .padding(.horizontal, 14)
                        .padding(.top, 8)
                } else {
                    Color.clear.frame(height: 6)
                }
                GeometryReader { proxy in
                    drawing(width: proxy.size.width)
                }
                .frame(height: TripRouteLayout.height)
                .background { if trace != nil { TripTraceBand(flip: flip, model: tracing) } }
            }
            .jpCardFace(fill: Self.ground)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.spokenLabel(stops))
            .modifier(TripTraceSpoken(model: tracing, isOn: trace != nil))
            // スクリーンショットの `31-旅の足取り` がここまで送って撮る
            .accessibilityIdentifier("trips.route")
            if trace != nil, tracing.showsHint {
                TripTraceHint(model: tracing)
            }
            VStack(spacing: 0) {
                ForEach(Array(stops.enumerated()), id: \.offset) { index, stop in
                    row(index: index, stop: stop)
                }
            }
        }
        .onChange(of: trace) { _, next in tracing.use(next) }
        // 小さい版の写真を先に読む。本を開く動きの間は始めない（`TripBookView` のカード作りと同じ待ち）
        .task(id: trace != nil) {
            guard trace != nil else { return }
            try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.openTotal * 1_000_000_000))
            guard !Task.isCancelled else { return }
            tracing.loadPictures()
        }
        .onDisappear { tracing.stopLoading() }
    }

    /// 番号の丸と、丸をつなぐ真鍮の細い実線（v1 の淡い帯と点線をやめた）。なぞれる旅では、通った所を太く重ねて玉を置く
    private func drawing(width: CGFloat) -> some View {
        let points = TripRouteLayout.layout(count: stops.count, width: width).points
        let curves = TripRouteLayout.curves(points)
        return ZStack(alignment: .topLeading) {
            Path(route: curves)
                .stroke(WebTheme.accent.opacity(trace == nil ? 1 : TripStyle.routeIdleOpacity),
                        style: StrokeStyle(lineWidth: TripStyle.routeLineWidth, lineCap: .round, lineJoin: .round))
            if trace != nil {
                TripTraceWalkedLine(ball: tracing.ball, curves: curves)
            }
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                TripBookStopDot(number: index + 1, isLast: index == points.count - 1)
                    .position(x: point.x, y: point.y)
            }
            if trace != nil {
                TripTraceBallView(model: tracing, ball: tracing.ball, curves: curves, width: width)
            }
        }
    }

    /// 1か所1行（44pt）。押すとその日の見出しへ
    private func row(index: Int, stop: TripBook.RouteStop) -> some View {
        Button {
            flip?.go(to: TripBookPageFlip.headerID(day: stop.day))
        } label: {
            HStack(spacing: JPSpace.s) {
                TripBookStopDot(number: index + 1, isLast: index == stops.count - 1)
                Text(L("\(stop.day)日目", "DAY \(stop.day)"))
                    .font(JPFont.number(JPTypeScale.caption, weight: .regular))
                    .foregroundStyle(WebTheme.text3)
                    .frame(minWidth: 40, alignment: .leading)
                    .fixedSize()
                // 画面に出す形（`LocationMatch.display`）。同じ日かどうかの比べは元の文字のまま
                Text(LocationMatch.display(stop.place))
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 2)
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        .accessibilityLabel("\(index + 1)\u{2002}\(Self.spokenDay(stop.day))\u{2002}\(LocationMatch.display(stop.place))")
        .accessibilityHint(L("その日へ移ります", "Goes to that day"))
        .accessibilityIdentifier("trips.stop.\(index + 1)")
    }

    /// 読み上げの「何日目」。**見た目の「DAY n」をそのまま読ませない**
    /// ——日本語の読み上げでは「ディーエーワイ」「デイ」になり、何の数か伝わらない
    nonisolated static func spokenDay(_ number: Int) -> String {
        L("\(number)日目", "Day \(number)")
    }

    /// 図の読み上げ（「1日目 金沢、2日目 富山」）
    nonisolated static func spokenLabel(_ stops: [TripBook.RouteStop]) -> String {
        stops.map { "\(spokenDay($0.day)) \(LocationMatch.display($0.place))" }.joined(separator: L("、", ", "))
    }
}

/// 番号の丸（板 TripBook: 黒に真鍮の線と数字。終点だけ真鍮の塗りに墨の数字＝どこで旅が終わったか）
private struct TripBookStopDot: View {
    let number: Int
    let isLast: Bool

    var body: some View {
        Text("\(number)")
            .font(JPFont.number(JPTypeScale.caption, weight: .bold))
            .foregroundStyle(isLast ? WebTheme.accentText : WebTheme.accent)
            .frame(width: TripStyle.routeDot, height: TripStyle.routeDot)
            .background(isLast ? WebTheme.accent : Color.black, in: Circle())
            .overlay(Circle().strokeBorder(WebTheme.accent, lineWidth: TripStyle.stopNumberStroke))
            .accessibilityHidden(true)
    }
}

// MARK: - 写真を開く

/// 一冊の中の写真から写真の詳細へ。旅の一冊の写真は持ち主の写真だけ（`TripBook.shelfTrips`）。
/// 投稿直後の写真は個別ページがまだ無い（`PhotoLink`）ので、公開一覧に載っているかを呼ぶ側が渡す。
/// 載っているかと並びは、**開くときにだけ**引く（行を描くたびに一冊の写真を絞り直さない）
struct TripBookPhotoLink<Label: View>: View {
    let photo: Photo
    let isPublic: (Photo) -> Bool
    /// 詳細で左右に送る並び（一冊の写真）
    let context: () -> [Photo]
    let label: Label

    var body: some View {
        NavigationLink {
            PhotoDetailView(photo: photo, fromPublicFeed: isPublic(photo), context: context())
        } label: {
            label
                // 絵だけのリンク。写真の題（無ければ撮影地）を読み上げる
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isImage)
                .accessibilityLabel(photo.accessibilityText)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 日の区切り

/// 日の見出し（真鍮の眉「1日目　09.12」と右へ消える線・右にその日の枚数 → 明朝 22 の地名。英語の表示は「DAY 1」）。
/// 形は共通の節の見出し（`JPSectionHeading`）。地名が無い日は眉だけ。
/// 日めくりの「いまの日」と、いまの日の表示の「近い・過ぎた」をここで数える
struct TripBookDayHeading: View {
    let number: Int
    let monthDay: String
    /// その日でいちばん多い撮影地（元の文字）。無ければ空
    let place: String
    let count: Int
    /// 日めくりの見出しの id（`TripBookPageFlip.headerID` か、端末の一冊の日の id）
    let flipID: String

    @Environment(\.tripBookReading) private var reading

    var body: some View {
        JPSectionHeading(eyebrow: L("\(number)日目", "DAY \(number)") + "\u{2002}\(monthDay)",
                         spoken: Self.spoken(number, monthDay: monthDay),
                         title: place.isEmpty ? nil : LocationMatch.display(place)) {
            // 右の欄は 44 の当たりを見込んで上下へはみ出させる（`JPSectionHeadingLayout.trailingBleed`）。字だけを置くと
            // 背が負になって眉の行より上へずれ、バーに半分隠れた（Mac run 2247 の 34e）。押せない字も 44 の箱に入れる
            Text(TripBookReading.dayCount(count))
                .font(JPFont.number(JPTypeScale.caption, weight: .regular))
                .foregroundStyle(WebTheme.text3)
                .fixedSize()
                .frame(minHeight: WebTheme.minTapTarget)
                .allowsHitTesting(false)
        }
        .padding(.bottom, JPSpace.s)
        .tripDayHeader(id: flipID)
        // いまの日の表示（見出しが近い・過ぎた）。値は居場所が替わったときだけ知らせる
        .onGeometryChange(for: TripBookReading.HeaderZone.self) { proxy in
            TripBookReading.zone(headerTop: Double(proxy.frame(in: .scrollView).minY))
        } action: { zone in
            reading?.header(number, zone: zone)
        }
        .accessibilityIdentifier("trips.day.\(number)")
    }

    /// 日の見出しの読み上げ（「1日目、09.12」）。眉の英字「DAY」を読ませない
    nonisolated static func spoken(_ number: Int, monthDay: String) -> String {
        TripBookRouteCard.spokenDay(number) + L("、", ", ") + monthDay
    }
}

// MARK: - 写真の並び

/// 題も文も無い縦長の写真を2枚、横に並べる（3:4 の枠・間 6）。写真は文字の端より左右 8 ずつ広げる
struct TripBookPairRow<Left: View, Right: View>: View {
    /// それぞれの写真の下に小さく出す撮影時刻（「07:12」・設定は省く）。無ければ出さない
    var leftTime: String? = nil
    var rightTime: String? = nil
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        HStack(alignment: .top, spacing: CGFloat(TripBookReading.pairGap)) {
            cell(left, time: leftTime)
            cell(right, time: rightTime)
        }
        .padding(.horizontal, -JPSpace.xs)
    }

    private func cell<Content: View>(_ content: () -> Content, time: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(TripBookReading.pairRatio, contentMode: .fit)
                .overlay { content() }
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            if let time {
                Text(time)
                    .font(JPFont.meta)
                    .foregroundStyle(WebTheme.text3)
                    .padding(.horizontal, JPSpace.xs)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 読み込み中のページ（眉・地名・写真の枠）。数え終えたら同じ所に本物が入る
struct TripBookPageSkeleton: View {
    /// 地名の棒を置くか（端末の一冊は日の見出しが日付だけ）
    let showsPlace: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            RoundedRectangle(cornerRadius: 4).fill(WebTheme.surface4).frame(width: 110, height: 11)
            if showsPlace {
                RoundedRectangle(cornerRadius: 4).fill(WebTheme.surface4).frame(width: 90, height: 24)
            }
            RoundedRectangle(cornerRadius: JPRadius.m).fill(WebTheme.surface4)
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .padding(.horizontal, -JPSpace.xs)
                .padding(.top, JPSpace.xs)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }
}

// MARK: - 終わりの所

/// 一冊の終わり: 前の一冊・次の一冊・棚に戻る（棚から開いたときだけ）と、一言。**数字はくり返さない**
struct TripBookColophon: View {
    let note: String

    @Environment(\.tripBookShelfLinks) private var links
    @Environment(\.tripBookReading) private var reading
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: JPSpace.s) {
            if let links {
                if links.previous != nil || links.next != nil {
                    // 大きな字の設定では縦に1つずつ（横に並べると題が1字ずつしか入らない）
                    if typeSize.isAccessibilitySize {
                        VStack(spacing: JPSpace.xs) {
                            neighbor(links.previous, label: L("前の一冊", "Previous"), open: links.open)
                            neighbor(links.next, label: L("次の一冊", "Next"), open: links.open)
                        }
                    } else {
                        HStack(spacing: JPSpace.xs) {
                            neighbor(links.previous, label: L("前の一冊", "Previous"), open: links.open)
                            neighbor(links.next, label: L("次の一冊", "Next"), open: links.open)
                        }
                    }
                }
                Button(action: links.backToShelf) {
                    Text(L("棚に戻る", "Back to shelf"))
                        .jpPillButton(.outline, height: JPHeight.secondaryButton)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("trips.backToShelf")
            }
            Text(note)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.top, JPSpace.xxs)
        }
        .padding(.top, JPSpace.xl)
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
        }
        // 終わりの所が近づいたら、いまの日の表示を下げる
        .onGeometryChange(for: Bool.self) { proxy in
            // 見えている高さ。取れないとき（スクロールの外）は、終わりとみなさない
            let height = proxy.bounds(of: .scrollView)?.height ?? 0
            return height > 0 && TripBookReading.endIsNear(endTop: Double(proxy.frame(in: .scrollView).minY),
                                                           viewHeight: Double(height))
        } action: { near in
            reading?.end(near: near)
        }
        // 2026-12-09 判断（Mac run 2249）: 入れ物にだけ識別子を付ける。`.contain` が無いと、識別子が中のボタンにまで
        // 移り「棚に戻る」「前と次の一冊」が `trips.colophon` になって見つからなかった
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trips.colophon")
    }

    /// 前と次の一冊の札（表紙の小さな写真・「前の一冊」・明朝の題）。無い側は同じ幅の空きにする（並びを動かさない）
    @ViewBuilder
    private func neighbor(_ book: TripBookshelf.Book?, label: String,
                          open: @escaping (TripBookshelf.Book) -> Void) -> some View {
        if let book {
            Button {
                open(book)
            } label: {
                HStack(spacing: 10) {
                    TripBookNeighborThumb(book: book)
                        .frame(width: 40, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                        Text(book.title)
                            .font(JPFont.display(16, relativeTo: .callout))
                            .foregroundStyle(WebTheme.text)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
                .jpCardFace()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(label)\u{2002}\(TripBookshelf.spokenLabel(book))")
            .accessibilityIdentifier(book.isDevice ? "trips.neighbor.device" : "trips.neighbor")
        } else if !typeSize.isAccessibilitySize {
            // 無い側は同じ幅の空き（横に並べるときだけ。並びを動かさない）
            Color.clear.frame(maxWidth: .infinity, minHeight: 72)
                .accessibilityHidden(true)
        }
    }
}

/// 前と次の一冊の小さな表紙。棚で読んでおいた表紙があればそれを、無ければ表紙の写真を小さく読む
private struct TripBookNeighborThumb: View {
    let book: TripBookshelf.Book

    var body: some View {
        if let image = BookCoverCache.image(for: book) {
            Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            switch book.source {
            // 白い本は前と次の一冊に入らない（`TripBookReading.neighbors`）
            case .posted, .plan:
                DownsampledRemoteImage(url: book.postedCover?.gridImageURL, contentMode: .fill, showsProgress: false)
            case .device(let trip):
                if let cover = trip.cover {
                    LibraryThumbView(id: cover.id, side: 52)
                } else {
                    WebTheme.surface4
                }
            }
        }
    }
}
