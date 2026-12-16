import SwiftUI

/// **次の旅の種**（2026-12-14・デザインの頁23の案5・owner「3つとも作る」）。
///
/// 自分の旅の一冊の終わり（奥付の上）に、次の旅につながる場所を3つまで並べ、押すと旅行プランの下書きを作る画面を開く。
/// 種を選ぶ決まりは `NextTripSeeds`（行けなかった場所と、季節を変えてまた行く場所。AI は使わない）。
///
/// - **種が無ければ何も出さない**（見出しだけの空の節を置かない）。読めなかったときも同じ（一冊の本筋ではないので、失敗の帯は出さない）
/// - 読むのは本を開く動きのあと（`TripBookMotion.openTotal`・表紙のカードと同じ）。数えるのは主スレッドの外
/// - 下書きが1つなら、選ぶシートを挟まずにすぐ作る画面を開く（押す回数を減らす）
/// - 作ったら、その旅行プランを開く。一冊に戻ると、作ったプランへの行が残る
struct NextTripSeedsSection: View {
    let book: TripBook.Trip

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore
    @StateObject private var plans = TripPlansModel()

    @State private var seeds: [NextTripSeeds.Seed] = []
    @State private var drafts: [NextTripSeeds.Draft] = []
    @State private var showPick = false
    @State private var pick: NextTripSeeds.Draft?
    /// シートを閉じ終えてから作る画面を開く（シートと全画面を同時に動かさない）
    @State private var queued: NextTripSeeds.Draft?
    @State private var creating: NextTripSeeds.Draft?
    @State private var made: Made?
    @State private var openedPlanId: String?

    struct Made: Equatable {
        let title: String
        let planId: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !seeds.isEmpty { content }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: "\(book.id)|\(book.photos.count)") { await load() }
        .sheet(isPresented: $showPick, onDismiss: {
            guard let next = queued else { return }
            queued = nil
            creating = next
        }) {
            NextTripDraftPickSheet(drafts: drafts, pick: $pick) { chosen in
                queued = chosen
                showPick = false
            }
        }
        .fullScreenCover(item: $creating, onDismiss: {
            if let made { openedPlanId = made.planId }
        }) { draft in
            TripCreateView(plans: plans, initial: draft.places, startAtDates: true, start: draft.start,
                           title: draft.name) { planId in
                made = Made(title: TripPlan.displayTitle(plans.plan(planId)?.title ?? draft.name), planId: planId)
                creating = nil
            }
        }
        .navigationDestination(item: $openedPlanId) { planId in
            TripPlanDetailView(planId: planId, model: plans)
        }
    }

    // MARK: - 見た目

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(WebTheme.line).frame(height: 1)
                .padding(.bottom, JPSpace.xl)
            JPEyebrowLine(NextTripSeeds.eyebrow, spoken: L("次の旅の種", "Ideas for your next trip"))
                .padding(.bottom, JPSpace.xs)
            ForEach(seeds) { seed in
                NextTripSeedRow(seed: seed, tripMonth: NextTripSeeds.tripMonth(book))
            }
            if let made {
                madeRow(made)
                    .padding(.top, JPSpace.m)
            } else if !drafts.isEmpty {
                Button(action: start) {
                    Text(NextTripSeeds.makeTitle)
                        .jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .padding(.top, JPSpace.m)
                .accessibilityIdentifier("nextTrip.make")
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.section)
        .accessibilityIdentifier("nextTrip.section")
    }

    private func madeRow(_ made: Made) -> some View {
        Button { openedPlanId = made.planId } label: {
            HStack(spacing: JPSpace.s) {
                Image(systemName: "checkmark.circle.fill")
                    .jpSystemFont(18, relativeTo: .body)
                    .foregroundStyle(WebTheme.accent)
                    .accessibilityHidden(true)
                Text(NextTripSeeds.madeLine(made.title))
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: JPSpace.xs)
                Image(systemName: "chevron.right")
                    .jpSystemFont(13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(WebTheme.muted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.m)
            .frame(minHeight: JPHeight.row)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.m).strokeBorder(WebTheme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("旅行プランを開きます", "Opens the trip plan"))
        .accessibilityIdentifier("nextTrip.made")
    }

    // MARK: - 動き

    private func start() {
        if drafts.count == 1 {
            creating = drafts[0]
        } else {
            pick = drafts.first
            showPick = true
        }
    }

    /// 本を開く動きのあとで、旅行プラン・索引・結びの表・公開の写真を読み、主スレッドの外で種を選ぶ
    private func load() async {
        try? await Task.sleep(nanoseconds: UInt64(TripBookMotion.openTotal * 1_000_000_000))
        guard !Task.isCancelled else { return }
        async let indexCall = try? await environment.spots.fetchIndex()
        async let feedCall = try? await environment.gallery.fetchPhotos()
        await plans.load(environment: environment)
        let links = await environment.spots.fetchPhotoLinks()
        let index = await indexCall ?? []
        let feed = await feedCall ?? []
        guard !Task.isCancelled,
              let today = TakenDay.ymd(TripPlanText.ymd(pickedIn: .current, Date())) else { return }
        let picked = await Self.pickSeeds(book: book, plans: plans.plans, index: index, feed: feed, links: links,
                                          dropped: hidden.snapshot, today: today)
        guard !Task.isCancelled else { return }
        seeds = picked
        drafts = NextTripSeeds.drafts(picked, tripMonth: NextTripSeeds.tripMonth(book), today: today)
    }

    /// 公開の写真を全部なめるので、主スレッドの外で選ぶ（`PhotoDetailView.countVisitMonths` と同じ形）
    nonisolated private static func pickSeeds(book: TripBook.Trip, plans: [TripPlan], index: [OfficialSpot],
                                              feed: [Photo], links: SpotPhotoLinks, dropped: ModerationSnapshot,
                                              today: (year: Int, month: Int, day: Int)) async -> [NextTripSeeds.Seed] {
        await OffMain.run {
            let visible = dropped.visible(feed)
            return NextTripSeeds.seeds(book: book, plan: NextTripSeeds.plan(for: book, in: plans), index: index,
                                       places: DerivedSpot.allMergedBySlug(in: visible), feed: visible,
                                       links: links, today: today)
        }
    }
}

/// 種の1行（44 の写真、名前、なぜ次の旅に向くか、季節の札）。見るだけの行（押す所は下の主ボタン）
private struct NextTripSeedRow: View {
    let seed: NextTripSeeds.Seed
    let tripMonth: Int

    var body: some View {
        HStack(spacing: JPSpace.s) {
            thumb
            VStack(alignment: .leading, spacing: 2) {
                Text(seed.name)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                Text(seed.why)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: JPSpace.xs)
            if let season = seed.seasonLabel(tripMonth: tripMonth) {
                Text(season)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.accent)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .overlay(Capsule().strokeBorder(WebTheme.accent.opacity(0.6), lineWidth: 1))
            }
        }
        .frame(minHeight: JPHeight.tallRow)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nextTrip.seed")
    }

    @ViewBuilder
    private var thumb: some View {
        Group {
            if let url = seed.image {
                SpotThumbImage(url: url, fallbackURL: nil)
            } else {
                ZStack {
                    WebTheme.surface
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 17))
                        .foregroundStyle(WebTheme.muted)
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .accessibilityHidden(true)
    }
}

/// どの下書きを作るか（下書きが2つのときだけ）。選んで「下書きを作る」で、作る画面へ
private struct NextTripDraftPickSheet: View {
    let drafts: [NextTripSeeds.Draft]
    @Binding var pick: NextTripSeeds.Draft?
    let choose: (NextTripSeeds.Draft) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            ForEach(drafts) { draft in
                Button { pick = draft } label: { option(draft) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(pick == draft ? .isSelected : [])
                    .accessibilityIdentifier("nextTrip.draft")
            }
            Text(NextTripSeeds.sheetNote)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                if let pick { choose(pick) }
            } label: {
                Text(NextTripSeeds.sheetButton)
                    .jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .disabled(pick == nil)
            .accessibilityIdentifier("nextTrip.draftMake")
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.top, JPSpace.m)
        .padding(.bottom, JPSpace.m)
        .webScreen()
        .jpSheetHeader(NextTripSeeds.sheetTitle, closeIdentifier: "nextTrip.pickClose")
        .jpSheetDetents([.medium, .large])
    }

    private func option(_ draft: NextTripSeeds.Draft) -> some View {
        let isOn = pick == draft
        return HStack(spacing: JPSpace.s) {
            TripPickMark(isOn: isOn)
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.name)
                    .font(JPFont.bodyEmphasis)
                    .foregroundStyle(WebTheme.text)
                Text(draft.note(now: Date()))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(JPSpace.m)
        .frame(minHeight: JPHeight.tallRow)
        .overlay(RoundedRectangle(cornerRadius: JPRadius.m)
            .strokeBorder(isOn ? WebTheme.accent : WebTheme.line, lineWidth: isOn ? 1.5 : 1))
        .contentShape(Rectangle())
    }
}
