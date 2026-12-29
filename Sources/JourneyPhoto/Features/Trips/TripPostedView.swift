import SwiftUI

/// 旅を投稿したら開く画面（2026-12-28 owner「帰った後にアップする」・`TripPostCenter`）。
///
/// **上げ終わりを待たせない。** 上げている間は端末の写真で一冊の形を出し、上がり終えたら同じ画面が本物の一冊
/// （`TripBookView`）に替わる。閉じても送り続け、終わったら知らせ「投稿しました　見る」から同じ一冊が開く。
/// 前は「投稿しました」の知らせで終わり、できた一冊を見るにはマイページから探していた
struct TripPostedView: View {

    let plan: TripPostPlan

    @ObservedObject private var center: TripPostCenter
    @ObservedObject private var posts: PostUploadCenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ratios: [String: Double]?

    init(plan: TripPostPlan, center: TripPostCenter = .shared, posts: PostUploadCenter = .shared) {
        self.plan = plan
        _center = ObservedObject(wrappedValue: center)
        _posts = ObservedObject(wrappedValue: posts)
    }

    var body: some View {
        NavigationStack {
            page
                .viewTypeBoundary()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        SheetCloseButton().accessibilityIdentifier("tripPosted.close")
                    }
                }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: center.finished[plan.id] != nil)
        .task {
            guard ratios == nil else { return }
            ratios = await DevelopPhotos.ratios(for: plan.shotIds)
        }
    }

    @ViewBuilder
    private var page: some View {
        if let made = center.finished[plan.id] {
            TripBookView(trip: made.book, isMine: true, arrival: made.arrival)
        } else {
            sending.viewTypeBoundary()
        }
    }

    // MARK: - 上げている間

    private var sending: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                if let ratios = shownRatios {
                    TripBookCover(title: plan.name, dateLine: TripBookReading.deviceDateLine(plan.trip, name: plan.name),
                                  shape: plan.shotIds.first.map { SpotScreen.HeroShape(id: $0, ratio: ratios[$0]) }) {
                        if let first = plan.shotIds.first { PostedShotImage(id: first, side: 390, contentMode: .fit, edited: edited[first]) }
                    } badge: {
                        EmptyView()
                    }
                    TripBookWordLine(text: plan.word)
                    status.viewTypeBoundary()
                        .padding(.horizontal, JPSpace.gutter)
                    rest(ratios).viewTypeBoundary()
                        .padding(.horizontal, JPSpace.gutter)
                }
            }
            .padding(.bottom, JPSpace.emptyTop)
        }
        .webScreen()
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TripBookChrome(title: plan.name, pills: [:]))
        .accessibilityIdentifier("tripPosted.sending")
    }

    /// 編集した写真の、編集後の絵（送り始めるときに渡される・`TripPostCenter.edited`）
    private var edited: [String: TripPostCenter.EditedShot] { center.edited[plan.id] ?? [:] }

    /// 並べるときの縦横比。編集した写真は編集後の値
    private var shownRatios: [String: Double]? {
        guard let ratios else { return nil }
        return Self.ratios(ratios, edited: edited)
    }

    static func ratios(_ originals: [String: Double], edited: [String: TripPostCenter.EditedShot]) -> [String: Double] {
        originals.merging(edited.compactMapValues(\.ratio)) { _, new in new }
    }

    /// この旅を送っている投稿（送り終えたか、手放したら nil）
    private var job: PostUploadCenter.Job? { posts.jobs.first { $0.model.tripPlan?.id == plan.id } }

    @ViewBuilder
    private var status: some View {
        if let job, let failure = job.failure, !job.sending {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(PostUploadOutcome.failedText).font(JPFont.rowTitle).foregroundStyle(WebTheme.foreground)
                if failure != PostUploadOutcome.failedText {
                    Text(failure).font(JPFont.caption).foregroundStyle(WebTheme.text2)
                }
                retryButton(job)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else if job == nil, center.done.contains(plan.id) {
            // 上がったが一冊にならなかった（撮った日の分からない写真だけ など）
            Text(PostedCardHabit.quietText).font(JPFont.rowTitle).foregroundStyle(WebTheme.foreground)
        } else {
            HStack(spacing: JPSpace.xs) {
                ProgressView().tint(WebTheme.text2)
                Text(sendingLine).font(JPFont.footnote).foregroundStyle(WebTheme.text2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }

    private var sendingLine: String {
        let done = job?.done ?? plan.shotIds.count
        let total = job?.total ?? plan.shotIds.count
        return L("送っています \(done) / \(total)。閉じても続きます", "Posting \(done) / \(total). You can close this")
    }

    private func retryButton(_ job: PostUploadCenter.Job) -> some View {
        let canRetry = posts.canRetry(job)
        return Button {
            if canRetry { posts.retry(job.id) } else {
                // 直さないと通らない: 投稿の画面で開き直す（この画面が閉じるのを待って開く・`RootView`）
                dismiss()
                posts.requestEditing(job.id)
            }
        } label: {
            Text(canRetry ? PostUploadOutcome.retryAction : PostUploadOutcome.editAction).jpOutlineButton(.inline)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tripPosted.retry")
    }

    /// 表紙のほかの写真（切らずに並べる）
    private func rest(_ ratios: [String: Double]) -> some View {
        VStack(spacing: JPSpace.xxs) {
            ForEach(EditorialLayout.pickRows(Array(plan.shotIds.dropFirst()), ratios: ratios)) { row in
                PhotoRowLayout(shape: row.shape, gap: JPSpace.xxs) {
                    ForEach(row.ids, id: \.self) { id in
                        PostedShotImage(id: id, side: 180, edited: edited[id])
                            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("ほかの写真 \(max(plan.shotIds.count - 1, 0))枚",
                              Plural.count(max(plan.shotIds.count - 1, 0), "more photo")))
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = TripPostedView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("page", D.type { (v: V) in v.page }),
            ("sending", D.type { (v: V) in v.sending }),
            ("status", D.type { (v: V) in v.status }),
            ("rest", D.type { (v: V) in v.rest([:]) }),
        ]
    }
}

/// 送っている間の一冊の写真1枚。編集した写真は編集後の絵、していなければ端末の写真。
/// 編集後の絵がまだ描けていない間は地の色だけを出す（切り抜いて隠した所を、原本で見せない）
struct PostedShotImage: View {
    let id: String
    let side: CGFloat
    var contentMode: ContentMode = .fill
    let edited: TripPostCenter.EditedShot?

    var body: some View {
        if let edited {
            (contentMode == .fit && edited.image != nil ? Color.clear : WebTheme.surface4)
                .overlay { edited.image?.resizable().aspectRatio(contentMode: contentMode) }
                .clipped()
        } else {
            LibraryShotImage(id: id, side: side, contentMode: contentMode)
        }
    }
}

/// 旅のひとこと（表紙の題の下・送っている間と、できた一冊で同じ）。空なら場所も取らない
struct TripBookWordLine: View {
    let text: String

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, JPSpace.gutter)
                .accessibilityIdentifier("trips.word")
        }
    }
}

/// 「宮城県に色がつきました　これで14県　›」（投稿したすぐあとに開いた一冊だけ）。押すと、行った県マップ。
/// 真鍮の丸は、その地図の色
struct NewPrefectureLine: View {
    let arrival: NewPrefecture

    /// 開いている地図（箱で積む・`PageBox`）
    @State private var opened: PageBox<AppPage>?

    var body: some View {
        Button { opened = .opening(.visitedMap, over: opened) } label: {
            HStack(spacing: JPSpace.s) {
                Circle().fill(WebTheme.accent).frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 2) {
                    Text(arrival.title).font(JPFont.rowTitle).foregroundStyle(WebTheme.foreground)
                    Text(arrival.detail).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.gutter)
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trips.newPrefecture")
        .boxedDestination(item: $opened)
    }
}

/// `TripPostCenter` が開いた投稿を、画面いっぱいに出す（`RootView`）
struct TripPostedPresenter: ViewModifier {
    /// 上に出ているシートを閉じる（`RootView`）
    let closeSheets: @MainActor () -> Void
    let isFree: @MainActor () -> Bool

    @ObservedObject private var center = TripPostCenter.shared
    @ToastSender private var toasts

    func body(content: Content) -> some View {
        content
            .fullScreenCover(item: $center.presented) { TripPostedView(plan: $0) }
            // 知らせの「見る」をシートの中で押した: 閉じきってから開く（`TripPostCenter.open`）
            .onChange(of: center.openRequests) { _, _ in
                Task { @MainActor in
                    guard await TabRouter.waitUntilFree(closing: closeSheets, isFree: isFree) else {
                        _ = center.takeRequested()
                        toasts.show(L("いま開いている画面を閉じてから、マイページの旅の記録でご覧ください",
                                      "Close the current screen, then open it from your trips on your profile."), kind: .info)
                        return
                    }
                    if let plan = center.takeRequested() { center.presented = plan }
                }
            }
    }
}
