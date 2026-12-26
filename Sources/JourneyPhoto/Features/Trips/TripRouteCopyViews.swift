import SwiftUI

// ほかの人の旅の一冊から、同じ順の旅行プランを作る（2026-12-22・決まりは `TripRouteCopy`）。
//
// 押す回数: 今は場所ごとに写真を開いて行きたい場所に入れ、作る流れで選び直す（3か所で10回あまり）
// → 4回（同じ順で旅行プランにする、出発の日、下書きを見る、保存）。
// 日付から先は旅行プランを作る流れ（`TripCreateView`）をそのまま使う

/// ほかの人の一冊の下の帯「同じ順で旅行プランにする」。**置ける場所が1か所も無ければ帯ごと出さない**
struct TripRouteCopyBar: View {

    let book: TripBook.Trip
    let action: () -> Void

    @EnvironmentObject private var environment: AppEnvironment
    /// 撮影地の文字が無い一冊で、結ばれた観光スポットが見つかった
    @State private var foundSpot = false

    private var isShown: Bool { foundSpot || TripRouteCopy.hasNamedPlace(book.photos) }

    var body: some View {
        VStack(spacing: 0) {
            if isShown {
                Button(action: action) {
                    // 写真のある画面の主ボタンは白（自分の一冊の「この一冊を送る」と同じ）
                    Text(TripRouteCopy.buttonTitle)
                        .jpPillButton(.main(onPhoto: true))
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("場所と順番だけを写します。写真と文は写しません",
                                     "Copies only the places and their order, not photos or text"))
                .accessibilityIdentifier("trips.copyRoute")
                .jpBottomBar()
            }
        }
        .task(id: book.photos.map(\.id)) {
            // 撮影地の文字があれば必ず1か所は置ける。無いときだけ、写真と観光スポットの結びを読んで決める
            guard !TripRouteCopy.hasNamedPlace(book.photos) else { return }
            // 出すかを決めるだけなので、前回の索引でもよい（作る時は `TripRouteCopyCover` がいまの索引を読む）
            let route = await TripRouteCopyLoader.route(of: book, photos: book.photos, environment: environment,
                                                        allowsPrevious: true)
            guard !Task.isCancelled else { return }
            foundSpot = route.map { !$0.isEmpty } ?? false
        }
    }
}

/// 帯を押したあとの受け口（ログインの案内、作る流れ、保存したプランを開く）。一冊の並びの中に置く見えない部品
/// （下の帯の中に置くと、画面を積む口がナビゲーションに届くか確かめられない・`NextTripSeedsSection` と同じ置き方）
struct TripRouteCopyHost: View {

    let book: TripBook.Trip
    @Binding var isRequested: Bool

    @EnvironmentObject private var auth: AuthStore
    @StateObject private var plans = TripPlansModel()
    @State private var signIn: SignInRequest?
    @State private var isCreating = false
    /// 保存したプラン。**板が閉じ切ってから積む**
    @State private var pendingPlanId: String?
    @State private var openedPlanId: String?

    var body: some View {
        Color.clear
            .frame(height: 0)
            .accessibilityHidden(true)
            .onChange(of: isRequested) { _, requested in
                guard requested else { return }
                isRequested = false
                start()
            }
            // ログインできたら、押し直させずに続きを開く
            .sheet(item: $signIn, onDismiss: {
                if auth.userId != nil { isCreating = true }
            }) { request in
                SignInSheet(reason: request.reason, entry: request.entry)
            }
            .fullScreenCover(isPresented: $isCreating, onDismiss: {
                openedPlanId = pendingPlanId
                pendingPlanId = nil
            }) {
                TripRouteCopyCover(book: book, plans: plans) { planId in
                    pendingPlanId = planId
                    isCreating = false
                }
            }
            .navigationDestination(item: $openedPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
    }

    private func start() {
        if auth.userId == nil {
            // 起動直後の確かめ中は開かない（`SignInPrompt.request`）
            signIn = SignInPrompt.request(SignUpBenefit.tripPlan.signInReason,
                                          signUpReason: SignUpBenefit.tripPlan.signUpReason,
                                          userId: auth.userId, isResolving: auth.isResolving)
                .map(SignInPrompt.signUpRequest(from:))
        } else {
            isCreating = true
        }
    }
}

/// 道順を作ってから、作る流れの日付の段を開く
private struct TripRouteCopyCover: View {

    let book: TripBook.Trip
    @ObservedObject var plans: TripPlansModel
    let onSaved: (String) -> Void

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var hidden: ModerationStore

    private enum Phase {
        case loading, failed
        case ready(TripRouteCopy.Route)
    }
    @State private var phase: Phase = .loading
    /// 「もう一度試す」で読み直す
    @State private var attempt = 0

    var body: some View {
        if case .ready(let route) = phase, !route.isEmpty {
            TripCreateView(plans: plans, startAtDates: true, route: route, onSaved: onSaved)
        } else {
            NavigationStack {
                waiting
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .webScreen()
                    .navigationTitle(L("旅行プランを作る", "New trip"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                    }
            }
            .task(id: attempt) { await load() }
        }
    }

    @ViewBuilder
    private var waiting: some View {
        switch phase {
        case .loading:
            JPLoadingState(kind: .rows)
        case .failed:
            ErrorBanner(title: L("観光スポットの一覧を読み込めませんでした", "Couldn't load photo spots"),
                        message: Labels.Common.checkConnection) {
                phase = .loading
                attempt += 1
            }
        case .ready:
            // 開いている間に写真が非公開になった、など
            EmptyState(icon: nil, title: L("プランに入れられる場所がありません", "No places to add"),
                       message: L("この旅の写真には、場所の分かるものがありません",
                                  "None of the photos in this trip has a known place."))
        }
    }

    private func load() async {
        // 押した時点でブロックや通報をしている分を落とす
        let photos = hidden.snapshot.visible(book.photos)
        let route = await TripRouteCopyLoader.route(of: book, photos: photos, environment: environment)
        guard !Task.isCancelled else { return }
        phase = route.map(Phase.ready) ?? .failed
    }
}

/// 観光スポットの索引、別名、写真との結びを読み、主スレッドの外で道順を作る。索引を読めなければ nil
/// （名前の分かる観光スポットまで撮影地として入れてしまうので、読めないまま作らない）
@MainActor
private enum TripRouteCopyLoader {
    /// - Parameter allowsPrevious: プランを作る時は false。前回の索引では作らない
    ///   （あとから公開された観光スポットが撮影地の名前になり、プランに残る）
    static func route(of book: TripBook.Trip, photos: [Photo], environment: AppEnvironment,
                      allowsPrevious: Bool = false) async -> TripRouteCopy.Route? {
        let spots = environment.spots
        guard let index = allowsPrevious ? try? await spots.fetchIndex() : await spots.latestIndex() else { return nil }
        let aliases = await environment.spots.fetchAliases()
        let links = await environment.spots.fetchPhotoLinks()
        guard !Task.isCancelled else { return nil }
        return await OffMain.run {
            TripRouteCopy.route(of: book, photos: photos, index: index, aliases: aliases, links: links)
        }
    }
}
