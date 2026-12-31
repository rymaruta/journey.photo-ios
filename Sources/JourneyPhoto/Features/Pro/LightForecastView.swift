import SwiftUI

/// 朝焼けと夕焼けの予報（Pro・デザインの板 LightAlert・2026-10-09。2026-12-10 に「光と天気の知らせ」から「行きたい場所の光と天気」へ、2026-12-21 に今の名前へ改めた）。今週の一覧。
///
/// 入口は2つ: 設定の「旅と写真」の「朝焼けと夕焼けの予報」（`LightForecastSettingsRow`）と、前の晩 20:00 のプッシュ（`type: "light"`・
/// お知らせの画面の上に積む `NotificationsViewModel.Route.light`）。
///
/// 板のとおり:
/// - 眉ラベル「行きたい場所の光（今週）」（真鍮・黒地の上の合図）
/// - 場所ごとの札（地 #121212・角 14）: 左に色の四角 56pt（角 10）、名前（14 太字）といつ（12・白65%）、
///   右に天気（13 太字）と見込み（12・白60%）。いちばん良いもの（見込み「高」のいちばん早い1枚）は真鍮 1.5pt の縁、
///   ほかは #222 の 1pt
/// - 注記（12・板の文言）
///
/// 板に無くて足したもの:
/// - **Apple Weather の印と法的な出典**（Apple が表示を求めている）。一覧の頭に、印（白）と出典のリンク（真鍮・外へ出るリンク）。
///   2026-11-25 に注記の下の字のリンクから移した（審査 5.2.5・`attributionRow`）
/// - 札を押すと、その場所の7日（朝焼け・夕焼け・夜景）を札の中に開く（応答は7日ぶん持っている）。
///   開閉の印（⌄ 閉じている / ⌃ 開いている）を右端に置く（2026-10-11・押せると分からなかった）。
///   7日は表（`LightWeekTable`・2026-12-28）
/// - 開いた中に「スポットを見る」（撮影スポットの頁）と「経路」（`SpotRouteView`）の行（2026-10-11・
///   以前は週の予報が開くだけの行き止まりだった）。撮影スポットは索引から slug で引く（`LightForecastText.spot`）
/// - 空のとき（行きたい場所が無い／撮影スポットが無い）・読めなかったとき（Pro でない・予報を読めない・圏外）
///
/// **四角はスポットの写真（2026-10-11）。** 応答は写真を持たないので、撮影スポットの索引の代表写真
/// （Wikimedia Commons）を引いて出す（マイページの行きたい場所の行と同じ 56pt・角 10・`SpotThumbImage`。
/// 出典は開いた先のスポットの頁に出る＝行きたい場所の行と同じ扱い）。写真が引けない場所だけ、
/// 板の4色を見込みの種類（朝焼け・夕焼け・夜景・低）に当てた四角（板の見本の4枚がちょうどその4つ）
///
/// **v2（2026-10-14・板 LightAlert）**: 眉ラベルは真鍮＋消えていく線（`JPEyebrowLine`）。札は v2 の札の地
/// （`WebTheme.card`）・角 14・内側 12、場所の名前は明朝（段の下限 18）、2行目に「いつ · 天気」（13・text-2・
/// 等幅の数字）、3行目に見込みの札（3つの見た目・`LightForecastStyle.Look`）。開いた中の2つは
/// 「撮影スポットを見る」（白 8% のカプセル）と「経路」。2026-12-23 から「経路」もアプリの中の画面を開くので、
/// 外へ出る印（真鍮の線と ↗）をやめて同じカプセルにした。空・読めないは土台の
/// 状態の型（`EmptyState`・`ErrorBanner`）
struct LightForecastView: View {

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @EnvironmentObject private var store: StoreService

    @State private var board = LightForecastText.Board()
    private var phase: LightForecastText.Board.Phase { board.phase }
    /// 一覧の「今日・明日」を決める時刻
    private var loadedAt: Date { board.now }
    /// この画面が出ているか（観光スポットの頁を積んでいる間は、戻ったときに読む）
    @State private var isOnScreen = false
    /// 開いている札（場所の鍵）
    @State private var expanded: Set<String> = []
    @State private var showPaywall = false
    @State private var deliveredAtPaywall = 0
    /// 撮影スポットの索引（札の写真・「スポットを見る」「経路」に使う）。読めなければ空のまま（札は色の四角）
    @State private var index: [OfficialSpot] = []
    /// 「経路」から開く画面
    @State private var route: SpotRouteRequest?

    var body: some View {
        // 2026-12-10 判断（設定の案 A）: 題は設定の行と同じ名前の大見出し（設定の下の画面と同じ入れ物 `SettingsPage`）。
        // 前は上のバーの題「光と天気の知らせ」で、行の名前とも、ほかの設定の下の画面（明朝 30 の大見出し）ともずれていた
        SettingsPage(LightForecastText.screenTitle) {
            VStack(alignment: .leading, spacing: LightForecastStyle.cardSpacing) {
                JPEyebrowLine(LightForecastText.weekEyebrow)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await load() }
        // 開いたまま翌朝に戻った回に、きのうの「今日」「明日」を残さない
        .background {
            MapReturnWatcher { if isOnScreen { Task { await load(refreshing: true) } } }
                .onAppear { isOnScreen = true }
                .onDisappear { isOnScreen = false }
        }
        // 札の場所が決まったら、その撮影スポット（写真・座標）を引く
        .task(id: placesKey) {
            guard case .loaded(let forecast) = phase else { return }
            await loadSpots(for: forecast)
        }
        .refreshable { await load(refreshing: true) }
        .spotRoute($route)
        .fullScreenCover(isPresented: $showPaywall, onDismiss: {
            // 案内で Pro になったら読み直す（`NameSideBadgeView` と同じ見分け方）
            guard store.deliveredRevision != deliveredAtPaywall else { return }
            Task { await load() }
        }) {
            PaywallView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            // 札と同じ形の骨組み（2026-12-10・前は回る印だけ。共通の `JPLoadingState`）
            JPLoadingState(kind: .places)
        case .failed(let failure):
            failureView(failure)
        case .loaded(let forecast):
            // Apple Weather の印と法的な出典は**一覧の頭**に出す（2026-11-25 審査 5.2.5 の差し戻し・札 #604）。
            // 前は一覧の下の注記の後ろに字のリンクだけで、審査で「 Weather の印と法的な出典のリンクをはっきり出す」と言われた
            attributionRow(forecast)
            if forecast.places.isEmpty {
                emptyView(LightForecastText.empty(wishlist: wishlist.spotIds))
            } else {
                let byKey = Dictionary(forecast.places.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
                ForEach(LightForecastText.cards(forecast, now: loadedAt)) { card in
                    cardView(card, place: byKey[card.id])
                }
            }
            footer(forecast)
        }
    }

    // MARK: - 札

    private func cardView(_ card: LightForecastText.Card, place: LightForecast.Place?) -> some View {
        let isOpen = expanded.contains(card.id)
        let week = place.map { LightForecastText.week($0, now: loadedAt) } ?? []
        let spot = place.flatMap { LightForecastText.spot(for: $0, in: index) }
        // 開いて出すものがあるときだけ開ける（週の予報か、スポットへの行）
        let opens = !week.isEmpty || spot != nil
        return VStack(alignment: .leading, spacing: 12) {
            // 縁の色だけでは意味が伝わらないので、言葉でも言う（読み上げは札の名前に入れてある）
            if card.isBest {
                Text(eyebrow: LightForecastText.bestEyebrow)
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
            }
            Button {
                guard opens else { return }
                if isOpen { expanded.remove(card.id) } else { expanded.insert(card.id) }
            } label: {
                HStack(spacing: JPSpace.s) {
                    thumbnail(spot?.photo, tone: card.tone)
                    VStack(alignment: .leading, spacing: 3) {
                        // 板 v2: 場所の名前は明朝（板は 16 だが、明朝の下限 18 で出す）
                        Text(card.name)
                            .font(JPFont.rowTitle)
                            .foregroundStyle(WebTheme.text)
                            .lineLimit(2)
                        // 板 v2: 「いつ · 天気」を1行に（13・text-2・数字は等幅）
                        Text(LightForecastStyle.whenLine(card))
                            .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                            .foregroundStyle(WebTheme.text2)
                            .fixedSize(horizontal: false, vertical: true)
                        if !card.kind.isEmpty {
                            chanceChip(card.kind, look: LightForecastStyle.look(card.chance))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // 開閉の印（形で見せる・色だけにしない）。開けない札には置かない
                    if opens {
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text3)
                            .frame(width: 14)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.accessibilityLabel)
            .accessibilityValue(opens ? LightForecastText.disclosureValue(isOpen: isOpen) : "")
            .accessibilityHint(!opens ? "" : (isOpen ? L("今週の予報を閉じます", "Hides this week")
                                                  : L("今週の予報を開きます", "Shows this week")))
            .accessibilityAddTraits(opens ? .isButton : [])   // `.ignore` はボタンの印を落とす
            .accessibilityIdentifier("lightForecast.card")

            if isOpen {
                if !week.isEmpty {
                    weekView(week)
                }
                if let spot {
                    spotLinks(spot, cardId: card.id)
                }
            }
        }
        .padding(JPSpace.s)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
        .overlay(
            RoundedRectangle(cornerRadius: JPRadius.m)
                .strokeBorder(card.isBest ? WebTheme.accent : WebTheme.line,
                              lineWidth: card.isBest ? LightForecastStyle.bestBorder : JPStroke.hairline)
        )
    }

    /// 見込みの札（板 LightForecast: 高さ 22・12 semibold）。見た目は3つ（`LightForecastStyle.Look`）:
    /// 見えそうは真鍮の塗りに墨、五分五分は真鍮の線、難しそうは灰の線。色だけで伝えない——字そのものが見込みを言う
    private func chanceChip(_ text: String, look: LightForecastStyle.Look) -> some View {
        Text(text)
            .font(JPFont.caption.weight(.semibold))
            .foregroundStyle(look == .filled ? WebTheme.accentText : look == .outlined ? WebTheme.accent : WebTheme.text2)
            .lineLimit(1)
            .padding(.horizontal, JPSpace.xs)
            .frame(minHeight: 22)
            .background(look == .filled ? WebTheme.accent : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(look == .filled ? Color.clear
                                            : look == .outlined ? WebTheme.accent.opacity(0.55) : WebTheme.line,
                                            lineWidth: JPStroke.hairline))
            .padding(.top, 2)
    }

    /// 札の左の四角。スポットの写真があれば写真、無ければ見込みの種類の色（板の4色）
    @ViewBuilder
    private func thumbnail(_ photo: SpotImage?, tone: LightForecastText.Tone) -> some View {
        Group {
            if let photo {
                // 56pt の枠なので縮めて読む（マイページの行きたい場所の行と同じ読み方）
                SpotThumbImage(image: photo, assumedRatioLimit: 2)
            } else {
                Self.color(tone.hex)
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .accessibilityHidden(true)
    }

    /// 開いた札の下の2つ（板 v2）: 「撮影スポットを見る」（頁へ積む・白 8% のカプセル）と
    /// 「経路」（`SpotRouteView`）。経路は座標のあるスポットだけ。当たりは 44pt
    private func spotLinks(_ spot: OfficialSpot, cardId: String) -> some View {
        HStack(spacing: JPSpace.xs) {
            NavigationLink {
                // 写真の一覧はこの画面に無い。「この場所の写真（0）まだありません」を言わせない
                OfficialSpotView(spot: spot, spots: index, photos: [], photosKnown: false)
            } label: {
                linkPill(title: L("観光スポットを見る", "See photo spot"), fills: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("lightForecast.openSpot")
            if let request = SpotRouteRequest(spot: spot) {
                Button { route = request } label: {
                    linkPill(title: L("経路", "Directions"), fills: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("\(spot.name)への経路", "Directions to \(spot.name)"))
                .accessibilityHint(SpotRoute.entryHint)
                .accessibilityIdentifier("lightForecast.directions")
            }
        }
    }

    /// 開いた札の中のカプセル（板 v2）。どちらもアプリの中へ進むので、白 8% の地に白の字。
    /// 板の見た目は 40 だが、押せるものは 44（`JPHeight.secondaryButton`）
    private func linkPill(title: String, fills: Bool) -> some View {
        Text(title)
            .font(JPFont.bodyEmphasis)
            .foregroundStyle(WebTheme.text)
            .lineLimit(1)
            .minimumScaleFactor(WebTheme.minimumScale(forTextSize: 15))
            .padding(.horizontal, JPSpace.m)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: JPHeight.secondaryButton)
            .frame(minWidth: fills ? nil : LightForecastStyle.directionsMinWidth)
            .background(Color.white.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
    }

    /// 札の中に開く1週間の表（板 LightForecast）: 行が日、列が朝焼け、夕焼け、夜景
    private func weekView(_ week: [LightForecastText.DayLine]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            JPCardDivider()
            LightWeekTable(week: week).padding(.top, 10)
        }
    }

    // MARK: - 注記・出典

    /// Apple Weather の印と法的な出典のリンク（WeatherKit の表示の決まり・`AppleWeatherAttributionRow`）
    private func attributionRow(_ forecast: LightForecast) -> some View {
        AppleWeatherAttributionRow(legalURL: forecast.attribution.legalURL)
    }

    private func footer(_ forecast: LightForecast) -> some View {
        // 2026-12-10 判断（設定の案 A・確かめ役の指摘）: 注記は説明と同じ 13pt の text-2（`JPRowStyle`）
        Text(LightForecastText.note)
            .font(JPRowStyle.detailFont)
            .lineSpacing(3)
            .foregroundStyle(JPRowStyle.detailColor)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
    }

    // MARK: - 空・読めない

    /// 空（v2 の板 LightAlert の「空」: 細い線の絵 → 明朝 20 の見出し → 説明）。並びは土台の `EmptyState`
    private func emptyView(_ empty: LightForecastText.Empty) -> some View {
        VStack(spacing: 0) {
            stateIcon("sun.horizon")
            // 押せる次の一手を置く（2026-10-21・run 609 の 84b: 説明だけで行き止まりだった）。
            // 写真の無い画面の主ボタン＝真鍮の塗りに墨（`EmptyState` の一手）
            EmptyState(title: LightForecastText.emptyTitle(empty), message: LightForecastText.emptyBody(empty),
                       actionTitle: LightForecastText.findSpotsAction,
                       actionIdentifier: "lightForecast.findSpots") {
                TabRouter.shared.openMap()
            }
        }
        .padding(.top, JPSpace.section)
    }

    /// 読めなかった（Pro でない・予報を読めない・圏外）。Pro でないのは失敗ではないので `EmptyState`
    /// （一手は写真の無い画面の主ボタン＝真鍮の塗り）、読めなかった回は `ErrorBanner`（「もう一度」）
    @ViewBuilder
    private func failureView(_ failure: LightForecastText.Failure) -> some View {
        switch failure {
        case .notPro:
            VStack(spacing: 0) {
                stateIcon("sparkles")
                EmptyState(icon: nil, title: LightForecastText.failureTitle(failure),
                           message: LightForecastText.failureBody(failure),
                           actionTitle: L("Pro について見る", "About Pro"),
                           actionIdentifier: "lightForecast.paywall") {
                    deliveredAtPaywall = store.deliveredRevision
                    showPaywall = true
                }
            }
            .padding(.top, JPSpace.section)
        case .signedOut:
            VStack(spacing: 0) {
                stateIcon("cloud.sun")
                EmptyState(icon: nil, title: LightForecastText.failureTitle(failure), message: LightForecastText.failureBody(failure))
            }
            .padding(.top, JPSpace.section)
        case .unavailable, .unreachable, .other:
            ErrorBanner(title: LightForecastText.failureTitle(failure),
                        message: LightForecastText.failureBody(failure)) {
                Task { await load() }
            }
            .padding(.top, JPSpace.section)
        }
    }

    /// 状態の上の細い線の絵（板 v2: 44・線 1・灰）。飾りなので読み上げない
    private func stateIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 36, weight: .ultraLight))
            .foregroundStyle(WebTheme.text3)
            .accessibilityHidden(true)
    }

    // MARK: - 読み込み

    private func load(refreshing: Bool = false) async {
        if let preview = LightForecastText.preview {
            // 見本は索引の本物のスポット（写真・座標のある行）の名前で組む（写真と行が出る絵を撮る）
            if preview == .sample { await loadIndexIfNeeded() }
            let now = Date()
            board.show(preview == .sample
                       ? LightForecastText.sample(now: now, spots: LightForecastText.previewSpots(index))
                       : LightForecast(places: []), now: now)
            return
        }
        board.begin(quietly: refreshing, now: Date())
        do {
            let forecast = try await LightForecastService(api: environment.api).fetch()
            board.show(forecast, now: Date())
        } catch {
            // 取り消し（画面を閉じた）は何も出さない
            if Task.isCancelled { return }
            board.fail(LightForecastText.failure(for: error))
        }
    }

    /// 札の場所（`.task(id:)` の鍵）。場所が変わったときだけ撮影スポットを引き直す
    private var placesKey: String {
        guard case .loaded(let forecast) = phase else { return "" }
        return forecast.places.map(\.slug).joined(separator: "|")
    }

    private func loadIndexIfNeeded() async {
        guard index.isEmpty, let fetched = try? await environment.spots.fetchIndex(),
              !Task.isCancelled else { return }
        index = fetched
    }

    /// 札の場所の撮影スポットを引く。索引だけの行（分けた置き場）なら、写真のある詳細を重ねる
    /// （`OfficialSpotService.withDetails`）。読めなければ札は色の四角のまま
    private func loadSpots(for forecast: LightForecast) async {
        await loadIndexIfNeeded()
        let needed = forecast.places.compactMap { LightForecastText.spot(for: $0, in: index) }
        guard !Task.isCancelled, needed.contains(where: \.isIndexOnly) else { return }
        let merged = await environment.spots.withDetails(index, for: needed)
        guard !Task.isCancelled else { return }
        index = merged
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255,
              green: Double((hex >> 8) & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }
}

/// 1週間の予報の表（板 LightForecast）。1マスは2段で、上に天気の印と時刻、下に見込み。
///
/// 前は日ごとに3行ずつ縦に続き、7日で 21 行になって見比べられなかった。
/// **語が途中で折れる大きさの文字と幅では表にしない**（`LightForecastStyle.tableWidth`）——日の下に時間帯を1行ずつ並べる
struct LightWeekTable: View {
    let week: [LightForecastText.DayLine]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // 表の要る幅を「ちょうどよい幅」として渡し、入らなければ縦の形を選ばせる（幅を測って組み直さない）
        if let needed = LightForecastStyle.tableWidth(typeSize) {
            ViewThatFits(in: .horizontal) {
                table.frame(minWidth: 0, idealWidth: needed, maxWidth: .infinity)
                stacked
            }
        } else {
            stacked
        }
    }

    private var table: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: JPSpace.xs) {
                Color.clear.frame(width: LightForecastStyle.dayColumn, height: 1)
                ForEach(LightForecastText.Moment.allCases, id: \.rawValue) { moment in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(moment.word)
                            .font(JPFont.footnote.weight(.semibold))
                            .foregroundStyle(WebTheme.text)
                        Text(moment.eventWord)
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, JPSpace.xs)
            // 見出しは、マスごとの読み上げに入れてある（`Cell.spoken`）
            .accessibilityHidden(true)
            ForEach(week) { day in
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
                HStack(spacing: JPSpace.xs) {
                    dayTitle(day.title)
                        .frame(width: LightForecastStyle.dayColumn, alignment: .leading)
                    ForEach(day.cells) { cell in
                        VStack(alignment: .leading, spacing: 2) {
                            clockLine(cell)
                            chanceLine(cell)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(cell.spoken(day: day.title))
                    }
                }
                .padding(.vertical, 6)
                .frame(minHeight: LightForecastStyle.rowHeight)
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            ForEach(week) { day in
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    dayTitle(day.title)
                    ForEach(day.cells) { cell in
                        stackedCell(cell)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(cell.spoken(day: day.title))
                    }
                }
            }
        }
    }

    /// 縦の形の1つの時間帯。横に1行で、アクセシビリティの大きな文字では3段に積む
    @ViewBuilder
    private func stackedCell(_ cell: LightForecastText.DayLine.Cell) -> some View {
        let word = Text(cell.moment.word)
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text2)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                word
                clockLine(cell)
                chanceLine(cell)
            }
        } else {
            HStack(spacing: JPSpace.xs) {
                word.frame(maxWidth: .infinity, alignment: .leading)
                clockLine(cell).frame(maxWidth: .infinity, alignment: .leading)
                chanceLine(cell).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func dayTitle(_ text: String) -> some View {
        Text(text)
            .font(JPFont.footnote.weight(.semibold))
            .foregroundStyle(WebTheme.text)
            .accessibilityHidden(true)
    }

    /// 天気の印と時刻。どちらかが無くても、下の見込みの左端はそろう
    private func clockLine(_ cell: LightForecastText.DayLine.Cell) -> some View {
        HStack(spacing: JPSpace.xxs) {
            if let outlook = cell.outlook {
                Image(systemName: LightForecastText.weatherSymbol(outlook.weather))
                    .jpSystemFont(12, relativeTo: .caption)
                    .frame(minWidth: 16)
            }
            Text(cell.clock ?? "\u{2014}")
                .font(JPFont.caption.monospacedDigit())
        }
        .foregroundStyle(cell.outlook == nil ? WebTheme.text3 : WebTheme.text2)
    }

    /// 見込み。塗った丸、半分の丸、輪の3つの形と、言葉で分ける。予報の無いマスは言葉だけ
    private func chanceLine(_ cell: LightForecastText.DayLine.Cell) -> some View {
        let look = LightForecastStyle.look(cell.outlook?.chance)
        return HStack(spacing: JPSpace.xxs) {
            if cell.outlook != nil {
                Image(systemName: look.symbol)
                    .jpSystemFont(12, relativeTo: .caption)
                    .foregroundStyle(look == .quiet ? WebTheme.text3 : WebTheme.accent)
                    .frame(minWidth: 16)
            }
            Text(cell.word)
                .font(look == .filled ? JPFont.caption.weight(.semibold) : JPFont.caption)
                .foregroundStyle(look == .filled ? WebTheme.text : look == .outlined ? WebTheme.text2 : WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 光と天気の知らせの見た目（v2 の板 LightAlert・2026-10-14）。テストで見張る
enum LightForecastStyle {
    /// 札と札の間（板: 10。物差しの 8 と 12 の間なので 12 に寄せた）
    static let cardSpacing: CGFloat = JPSpace.s
    /// いちばん良い札の真鍮の縁（板: 1.5）
    static let bestBorder: CGFloat = 1.5
    /// 「経路 ↗」の最小の幅（板: 96）
    static let directionsMinWidth: CGFloat = 96
    /// 1週間の表の、日の列の幅と行の高さ（板: 64・48）
    static let dayColumn: CGFloat = 64
    static let rowHeight: CGFloat = 48

    /// 12pt の字（Caption）の、文字の大きさの設定ごとの大きさ（HIG の表）。アクセシビリティの大きさは表にしないので nil
    static func captionSize(_ size: DynamicTypeSize) -> CGFloat? {
        switch size {
        case .xSmall, .small, .medium: return 11
        case .large: return 12
        case .xLarge: return 14
        case .xxLarge: return 16
        case .xxxLarge: return 18
        default: return nil
        }
    }

    /// 表に要る幅。語が途中で折れない幅で、いちばん長い「ブルーアワー」（全角6字）が決める。
    /// 見込みの行（印 16 以上、すき間 4、全角4字）はそれより狭い。nil なら表にしない
    static func tableWidth(_ size: DynamicTypeSize) -> CGFloat? {
        guard let caption = captionSize(size) else { return nil }
        let column = max(caption * 6, max(16, caption * 1.4) + JPSpace.xxs + caption * 4) + 1
        return dayColumn + (JPSpace.xs + column) * 3
    }

    /// 見込みの3つの見た目（札は塗りと線、表は丸の形）。**色だけで分けない**
    enum Look: CaseIterable {
        case filled, outlined, quiet

        /// 表のマスの印（SF Symbols）
        var symbol: String {
            switch self {
            case .filled: return "circle.fill"
            case .outlined: return "circle.lefthalf.filled"
            case .quiet: return "circle"
            }
        }
    }

    /// 見込みから見た目を決める。予報の無い所（nil）は控えめに
    static func look(_ chance: LightForecast.Chance?) -> Look {
        switch chance {
        case .high?: return .filled
        case .mid?: return .outlined
        case .low?, nil: return .quiet
        }
    }

    /// 札の2行目「明日 · 日の出 5:42 · 晴れ」（v1 は天気を右上に分けていた）。予報の無い場所は「… · 予報なし」
    static func whenLine(_ card: LightForecastText.Card) -> String {
        [card.when, card.weather].filter { !$0.isEmpty }.joined(separator: "\u{2002}")
    }
}
