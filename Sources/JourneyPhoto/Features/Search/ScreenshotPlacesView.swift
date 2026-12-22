import PhotosUI
import SwiftUI

/// 写真アプリにたまった旅のスクショから観光スポットを見つけて、まとめて行きたい場所に入れる画面
/// （2026-12-22・模型 `Trv2New`）。入口は探すの欄を押したときの一覧と、旅行プランを作る画面の行き先の段。
///
/// 流れ: 選ぶ（許可の要らない写真選び）か文を貼る → 端末の中で読む → 見つかった場所（決められた所は選んである）→
/// まとめて入れる。押す回数は、1か所ずつ名前を打って開いて入れると1か所に3回ほど、ここでは何か所でも選んだ後の1回
struct ScreenshotPlacesView: View {

    /// 旅行プランを作る画面から開いたとき。行きたい場所ではなく、作っているプランの行き先に足す
    var trip: TripCreateModel?

    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    @Environment(\.dismiss) private var dismiss
    @ToastSender private var toasts
    @StateObject private var model = ScreenshotPlacesModel()

    @State private var choosing = false
    @State private var chosen: [PhotosPickerItem] = []
    /// 写真選びにスクショだけを並べる。画像で保存した記事や地図は「ほかの写真から選ぶ」で
    @State private var onlyScreenshots = true
    @State private var tripRequest: ScreenshotTripRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                Text(ScreenshotPlacesText.title)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                if !model.thumbnails.isEmpty { ScreenshotStrip(thumbnails: model.thumbnails) }
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.xl)
        }
        .webScreen()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if model.phase == .results { againMenu }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if model.phase == .results, !model.result.found.isEmpty { bottomBar }
        }
        .modifier(ScreenshotPicker(isPresented: $choosing, items: $chosen, onlyScreenshots: onlyScreenshots) { items in
            begin(.photos(items))
        })
        .modifier(ScreenshotTripLaunch(request: $tripRequest))
        .task { await model.prepare(environment: environment) }
        .onAppear { model.resume(environment: environment) }
        .onDisappear { model.stop() }
    }

    // MARK: - 状態ごとの中身

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .start:
            Text(ScreenshotPlacesText.entryNote)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            sources
        case .reading(let current, let total):
            working(ScreenshotPlacesText.reading(current: current, total: total))
        case .matching:
            working(ScreenshotPlacesText.matching)
        case .unreadable:
            ErrorBanner(title: L("選んだ画像を読めませんでした", "Couldn't read these images"),
                        message: L("写真が iCloud にあるときは、電波の届く所でもう一度お試しください。",
                                   "If they're stored in iCloud, try again where you have a signal.")) {
                model.reread(environment: environment)
            }
            sources
        case .spotsFailed:
            ErrorBanner(title: L("観光スポットの一覧を読み込めませんでした", "Couldn't load spots"),
                        message: Labels.Common.checkConnection) {
                model.rematch(environment: environment)
            }
        case .results:
            if model.result.found.isEmpty { nothingFound } else { results }
        }
    }

    /// 読んでいる間（何枚目か・骨組み）
    private func working(_ line: String) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            Text(line)
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("screenshots.reading")
            JPLoadingState(kind: .places)
        }
    }

    @ViewBuilder
    private var results: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow: L("見つかった場所", "Places found"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, JPSpace.xxs)
            let already = taken
            ForEach(model.result.found) { item in
                ScreenshotPlaceRow(item: item, isOn: model.selected.contains(item.id),
                                   takenLabel: already.contains(item.id) ? takenLabel : nil) { toggle(item) }
                    .disabled(model.isSending)
            }
        }
        ScreenshotMissedWords(words: model.result.missed, unreadable: model.unreadableCount)
    }

    @ViewBuilder
    private var nothingFound: some View {
        EmptyState(icon: "text.viewfinder", title: L("観光スポットは見つかりませんでした", "No spots found"),
                   message: ScreenshotPlacesText.emptyMessage(noText: model.result.noText),
                   actionTitle: L("別のスクショを選ぶ", "Choose other screenshots"),
                   actionIdentifier: "screenshots.empty.again") { choose(screenshots: true) }
        ScreenshotMissedWords(words: model.result.missed, unreadable: model.unreadableCount)
        pasteRow
    }

    // MARK: - 選ぶ口

    /// スクショ、ほかの写真、文
    private var sources: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            Button { choose(screenshots: true) } label: {
                Text(ScreenshotPlacesText.pickShots).jpPillButton(.main(onPhoto: false))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("screenshots.pick")
            Button { choose(screenshots: false) } label: {
                Text(ScreenshotPlacesText.pickOthers).jpPillButton(.outline)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("screenshots.pickOthers")
            pasteRow
            Text(ScreenshotPlacesText.onDevice)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 文を貼り付ける。`PasteButton` は押した人がそのまま貼るので、「ペーストを許可」の確かめが出ない
    private var pasteRow: some View {
        HStack(spacing: JPSpace.s) {
            Text(ScreenshotPlacesText.pasteText)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
            Spacer(minLength: 0)
            PasteButton(payloadType: String.self) { strings in
                begin(.text(strings.joined(separator: "\n")))
            }
            .accessibilityIdentifier("screenshots.paste")
        }
        .frame(minHeight: WebTheme.minTapTarget)
    }

    private var againMenu: some View {
        Menu {
            Button(L("別のスクショを選ぶ", "Choose other screenshots")) { choose(screenshots: true) }
            Button(ScreenshotPlacesText.pickOthers) { choose(screenshots: false) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: WebTheme.toolbarIconSize, weight: .regular))
                .foregroundStyle(WebTheme.foreground)
                .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
        }
        .disabled(model.isSending)
        .accessibilityLabel(L("その他", "More"))
        .accessibilityIdentifier("screenshots.more")
    }

    private func choose(screenshots: Bool) {
        onlyScreenshots = screenshots
        choosing = true
    }

    private func begin(_ source: ScreenshotPlacesModel.Source) {
        // 画面そのものは渡さない（状態が画面を、画面が状態を持ち合う形になる）
        model.begin(source, environment: environment) { [trip, wishlist] found in
            (Self.takenIDs(found, trip: trip, wishlist: wishlist), Self.room(trip: trip))
        }
    }

    // MARK: - 選ぶ、入れる

    /// あと何か所選べるか（旅行プランは上限まで）
    private static func room(trip: TripCreateModel?) -> Int {
        guard let trip else { return .max }
        return max(0, TripPicker.pickMax - trip.count)
    }

    /// もう入っている場所（行きたい場所か、作っているプラン）
    private static func takenIDs(_ found: [ScreenshotPlaces.Found], trip: TripCreateModel?,
                                 wishlist: WishlistStore) -> Set<String> {
        let taken = found.filter { item in
            if let trip { return trip.isSelected(TripDraft.place(spot: item.spot).id) }
            return wishlist.contains(item.wishKey)
        }
        return Set(taken.map(\.id))
    }

    private var taken: Set<String> { Self.takenIDs(model.result.found, trip: trip, wishlist: wishlist) }

    private var takenLabel: String {
        trip == nil ? ScreenshotPlacesText.alreadyWanted : ScreenshotPlacesText.alreadyInTrip
    }

    private func toggle(_ item: ScreenshotPlaces.Found) {
        if !model.toggle(item, room: Self.room(trip: trip)) {
            toasts.show(L("選べるのは\(TripPicker.pickMax)か所までです",
                          "You can pick up to \(TripPicker.pickMax) places."), kind: .failure)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        let count = model.selected.count
        if trip != nil {
            ScreenshotPlacesBar(title: ScreenshotPlacesText.addToTrip(count: count), isReady: count > 0,
                                action: addToTrip)
        } else {
            ScreenshotPlacesBar(title: ScreenshotPlacesText.add(count: count), isReady: count > 0,
                                isBusy: model.isSending, failedCount: model.failedCount, action: addToWishlist,
                                makeTrip: tripAction)
        }
    }

    /// 「このまま旅行プランにする」。プランにする場所が無ければ出さない
    private var tripAction: (() -> Void)? {
        let places = ScreenshotPlaces.tripPlaces(model.result.found, selected: model.selected, added: model.added, taken: taken)
        guard !places.isEmpty else { return nil }
        return { tripRequest = ScreenshotTripRequest(spots: places) }
    }

    private func addToWishlist() {
        Task {
            let count = await model.addToWishlist(store: wishlist, service: environment.savedSpots)
            // 入れられなかった数は下の帯に残す（もう一度押せる所に）。全部入ったときだけ知らせる
            if count > 0, model.failedCount == 0 { toasts.show(ScreenshotPlacesText.added(count: count)) }
        }
    }

    private func addToTrip() {
        guard let trip else { return }
        let picked = model.picked
        trip.addFound(picked.map { TripDraft.place(spot: $0.spot) })
        toasts.show(ScreenshotPlacesText.addedToTrip(count: picked.count))
        dismiss()
    }
}
