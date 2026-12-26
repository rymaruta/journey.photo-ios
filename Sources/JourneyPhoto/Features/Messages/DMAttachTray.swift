import SwiftUI

extension DMAttach.Tab: PagedTab {
    var tabTitle: String { title }
    var tabIdentifier: String { "dm.attach.tab.\(rawValue)" }
}

/// 会話の「＋」で下から出るトレイ（2026-12-11・札 #875・案「使いづらい画面の案」1 の模型どおり）。
///
/// 高さ 360・地は surface-2（`WebTheme.sheet`）・上の角 24・上に白 8% の線。上に下線の札（自分の写真、行きたい場所、
/// 旅行プラン・アプリ全体の `ProfileTabBar`）、下に中身。**押せばすぐ送る**（呼ぶ側が送ってトレイを閉じる）。
///
/// 状態: 読み込み中は骨組み、空は「まだ〜ありません」と次の一手、失敗は「読み込めませんでした」と「もう一度」。
/// 圏外は前に読めた分を出したまま、押せなくする（上の圏外の帯が訳を言う）。**読めなかったのに空と言わない**
struct DMAttachTray: View {
    @Binding var tab: DMAttach.Tab
    let photos: DMAttach.Load<Photo>
    let spots: DMAttach.Load<DMAttach.Spot>
    let plans: DMAttach.Load<TripPlan>
    /// 送れる写真が無いときの訳（自分の写真が無い・全体に公開した写真が無い）
    let photoEmpty: DMAttach.PhotoEmpty
    /// 旅行プランの札の上の1行（「共有すると、[名前]さんも…」）
    let planNote: String
    /// 旅行プランを共有できないときの1行（承認前など）。あれば行を押せなくする
    let planLock: String?
    /// 押して送れるか（圏外・送っている最中・共有を待つ間は false・`DMAttach.canBegin`）
    let enabled: Bool
    let onRetry: (DMAttach.Tab) -> Void
    /// 投稿の画面へ移れるか（ストーリーの上の会話などでは移れないので、ボタンを出さない）
    let canPost: Bool
    let onPost: () -> Void
    /// 行きたい場所が0件: 観光スポットを探す画面を会話の上に積む
    let onFindSpots: () -> Void
    /// 旅行プランが0件: 旅行プランを作る画面を開く
    let onMakePlan: () -> Void
    let onPickPhoto: (Photo) -> Void
    let onPickSpot: (DMAttach.Spot) -> Void
    let onPickPlan: (TripPlan) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ProfileTabBar(tabs: DMAttach.Tab.allCases, selection: $tab, movesContent: false)
            Group {
                switch tab {
                case .photo: photoPane
                case .wish: spotPane
                case .plan: planPane
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .padding(.top, JPSpace.xxs)
        .frame(height: DMLook.attachTrayHeight)
        .background(WebTheme.sheet, in: UnevenRoundedRectangle(topLeadingRadius: JPRadius.xl, topTrailingRadius: JPRadius.xl))
        // 上の白 8% の線（模型の `border-top`）。角の丸みにかからないよう、丸みの内側だけに引く
        .overlay(alignment: .top) {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline).padding(.horizontal, JPRadius.xl)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dm.attach.tray")
    }

    // MARK: 自分の写真

    @ViewBuilder
    private var photoPane: some View {
        switch photos {
        case .loading:
            photoBones
        case .failed:
            failed(.photo)
        case .loaded(let items) where items.isEmpty:
            ScrollView {
                switch photoEmpty {
                case .noPosts:
                    EmptyState(icon: nil, title: DMAttach.emptyPhotosTitle, message: DMAttach.emptyPhotosMessage,
                               actionTitle: canPost ? MyPageEmpty.postTitle : nil, actionIdentifier: "dm.attach.post",
                               action: onPost)
                case .noPublic:
                    EmptyState(icon: nil, title: DMAttach.noPublicPhotosTitle, message: DMAttach.noPublicPhotosMessage,
                               actionTitle: canPost ? MyPageEmpty.postTitle : nil, actionIdentifier: "dm.attach.post",
                               action: onPost)
                }
            }
        case .loaded(let items):
            ScrollView {
                paneNote(DMAttach.photoHint, identifier: "dm.attach.photoHint")
                LazyVGrid(columns: gridColumns, spacing: DMLook.attachGridGap) {
                    ForEach(items) { photo in photoCell(photo) }
                }
                .padding(.vertical, DMLook.attachGridGap)
            }
            .accessibilityIdentifier("dm.attach.photos")
        }
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: DMLook.attachGridGap), count: 3)
    }

    private func photoCell(_ photo: Photo) -> some View {
        Button { onPickPhoto(photo) } label: {
            Color.clear
                .aspectRatio(DMLook.attachPhotoAspect, contentMode: .fit)
                .overlay(RemoteImage(url: photo.gridImageURL).allowsHitTesting(false))
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel(L("\(photo.accessibilityText)を送る", "Send \(photo.accessibilityText)"))
        .accessibilityIdentifier("dm.attach.photo")
    }

    /// 読み込み中の骨組み（写真の格子と同じ 3 列・4:5・6 枚。読み終えても形が変わらない）
    private var photoBones: some View {
        LazyVGrid(columns: gridColumns, spacing: DMLook.attachGridGap) {
            ForEach(0..<6, id: \.self) { _ in
                WebTheme.surface4.aspectRatio(DMLook.attachPhotoAspect, contentMode: .fit)
            }
        }
        .padding(.vertical, DMLook.attachGridGap)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    // MARK: 行きたい場所

    @ViewBuilder
    private var spotPane: some View {
        switch spots {
        case .loading:
            JPLoadingState(kind: .places).padding(.horizontal, JPSpace.gutter)
        case .failed:
            failed(.wish)
        case .loaded(let items) where items.isEmpty:
            ScrollView {
                EmptyState(icon: nil, title: DMAttach.emptyWishTitle, message: DMAttach.emptyWishMessage,
                           actionTitle: FindSpotsButton.title, actionIdentifier: "dm.attach.findSpots",
                           action: onFindSpots)
            }
        case .loaded(let items):
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { spot in
                        row(title: spot.name, detail: spot.region, identifier: "dm.attach.spot",
                            action: DMAttach.sendLabel, spoken: L("\(spot.name)を送る", "Send \(spot.name)"),
                            enabled: enabled, onTap: { onPickSpot(spot) }) {
                            if let image = spot.image {
                                SpotThumbImage(url: image.smallURL, fallbackURL: image.smallFallbackURL)
                            } else {
                                thumbMark("mappin.and.ellipse")
                            }
                        }
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    // MARK: 旅行プラン

    @ViewBuilder
    private var planPane: some View {
        switch plans {
        case .loading:
            JPLoadingState(kind: .places).padding(.horizontal, JPSpace.gutter)
        case .failed:
            failed(.plan)
        case .loaded(let items) where items.isEmpty:
            // 共有できない会話（承認前）では、作っても送れない。訳だけを言い、ボタンは出さない
            ScrollView {
                EmptyState(icon: nil, title: DMAttach.emptyPlanTitle, message: planLock ?? DMAttach.emptyPlanMessage,
                           actionTitle: DMAttach.offersMakePlan(lock: planLock) ? HomePlanEntryText.createAction : nil,
                           actionIdentifier: "dm.attach.makePlan", action: onMakePlan)
            }
        case .loaded(let items):
            ScrollView {
                paneNote(planLock ?? planNote, identifier: planLock == nil ? "dm.attach.planNote" : "dm.attach.planLock")
                LazyVStack(spacing: 0) {
                    ForEach(items) { plan in
                        let title = DMAttach.planTitle(plan)
                        row(title: title,
                            detail: TripStyle.planLine(start: plan.startDate, end: plan.endDate,
                                                       places: plan.itemCount, finished: false),
                            identifier: "dm.attach.plan", action: DMAttach.shareLabel,
                            spoken: L("\(title)を共有する", "Share \(title)"), enabled: enabled && planLock == nil,
                            onTap: { onPickPlan(plan) }) {
                            thumbMark("flag")
                        }
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    // MARK: 部品

    /// 1行（模型: 高さ 72・写真 56 角 10・明朝の名前と 13 の副文・右に真鍮の「送る」）。行ぜんたいが押せる
    private func row<Thumb: View>(title: String, detail: String?, identifier: String, action: String, spoken: String,
                                  enabled: Bool, onTap: @escaping () -> Void,
                                  @ViewBuilder thumb: () -> Thumb) -> some View {
        Button(action: onTap) {
            HStack(spacing: JPSpace.s) {
                thumb()
                    .frame(width: DMLook.attachThumb, height: DMLook.attachThumb)
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(2)
                    if let detail, !detail.isEmpty {
                        Text(detail)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: JPSpace.xs)
                Text(action)
                    .font(JPFont.body.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
            }
            .frame(minHeight: DMLook.attachRowHeight)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }

    /// 札の中身の上の1行（押す前に何が起きるか・押せない訳）。13 の text-2・左右は画面の端の余白
    private func paneNote(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(JPFont.footnote)
            .foregroundStyle(WebTheme.text2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, JPSpace.xs)
            .accessibilityIdentifier(identifier)
    }

    /// 写真の無い行の印（旗・ピン）。旅行プランの一覧の枠と同じ形
    private func thumbMark(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title3)
            .foregroundStyle(WebTheme.accent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WebTheme.surface4)
    }

    private func failed(_ which: DMAttach.Tab) -> some View {
        ScrollView {
            ErrorBanner(title: DMAttach.failedTitle, message: DMAttach.failedMessage) { onRetry(which) }
        }
        .accessibilityIdentifier("dm.attach.failed")
    }
}
