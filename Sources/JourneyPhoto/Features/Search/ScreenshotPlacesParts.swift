import PhotosUI
import SwiftUI
import UIKit

// 「スクショから見つける」（`ScreenshotPlacesView`）の部品

/// 選んだ画像の小さな絵の列（模型: 64×112・角 10）。読み終わった画像から絵が入る
struct ScreenshotStrip: View {
    let thumbnails: [UIImage?]

    private static let size = CGSize(width: 64, height: 112)

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: JPSpace.xs) {
                ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, thumbnail in
                    cell(thumbnail)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func cell(_ thumbnail: UIImage?) -> some View {
        ZStack {
            WebTheme.surface3
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFill()
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.s).strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
    }
}

/// 見つかった場所の1行: 写真 → 名前、県、決められなかった理由 → 選んだ印（もう入っている所は字）
struct ScreenshotPlaceRow: View {
    let item: ScreenshotPlaces.Found
    let isOn: Bool
    /// もう入っている所の字。選んでいる所には出さない（送っている間に印が字に変わらない）
    let takenLabel: String?
    let action: () -> Void

    private var isTaken: Bool { takenLabel != nil && !isOn }

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                photo
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.spot.name)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(2)
                    if let area = ScreenshotPlacesText.area(of: item.spot) {
                        Text(area).font(JPFont.footnote).foregroundStyle(WebTheme.text3)
                    }
                    if let note = ScreenshotPlacesText.note(for: item) {
                        Text(note).font(JPFont.caption).foregroundStyle(WebTheme.text3)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: JPSpace.xs)
                if let takenLabel, isTaken {
                    Text(takenLabel).font(JPFont.footnote).foregroundStyle(WebTheme.text3).fixedSize()
                } else {
                    TripPickMark(isOn: isOn)
                }
            }
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: 64)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isTaken)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityHint(hint)
        .accessibilityIdentifier("screenshots.place")
    }

    private var hint: String {
        if isTaken { return "" }
        return isOn ? L("押すと外します", "Tap to deselect") : L("押すと選びます", "Tap to select")
    }

    private var photo: some View {
        Group {
            if let image = item.spot.photo {
                SpotThumbImage(image: image)
            } else {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: 17))
                    .foregroundStyle(WebTheme.text2)
            }
        }
        .frame(width: TripStyle.pickThumb, height: TripStyle.pickThumb)
        .background(WebTheme.surface3)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .accessibilityHidden(true)
    }
}

/// 「見つからなかった字」と、読めなかった枚数。どちらも無ければ何も置かない
struct ScreenshotMissedWords: View {
    let words: [String]
    let unreadable: Int

    var body: some View {
        if !words.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(L("見つからなかった字", "Not in the app yet"))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityAddTraits(.isHeader)
                ForEach(words, id: \.self) { word in
                    Text(word)
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityIdentifier("screenshots.missed")
        }
        if let line = ScreenshotPlacesText.unreadable(unreadable) {
            Text(line)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .accessibilityIdentifier("screenshots.unreadable")
        }
    }
}

/// 下の帯: 主ボタン（入れる・足す）と「このまま旅行プランにする」。入れる場所がもう無ければ、旅行プランが主ボタンになる
struct ScreenshotPlacesBar: View {
    let title: String
    /// 選んだ場所がある
    let isReady: Bool
    var isBusy = false
    var failedCount = 0
    let action: () -> Void
    var makeTrip: (() -> Void)?

    var body: some View {
        VStack(spacing: JPSpace.xxs) {
            if failedCount > 0 {
                Text(ScreenshotPlacesText.failed(count: failedCount))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("screenshots.failed")
            }
            if isReady || isBusy || makeTrip == nil {
                mainButton
                if let makeTrip { tripTextButton(makeTrip) }
            } else if let makeTrip {
                Button(action: makeTrip) {
                    Text(ScreenshotPlacesText.makeTrip).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("screenshots.makeTrip")
            }
        }
        .jpBottomBar()
    }

    private var mainButton: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.xs) {
                if isBusy { ProgressView().tint(WebTheme.accentText) }
                Text(title)
            }
            .jpPillButton(.main(onPhoto: false))
        }
        .buttonStyle(.plain)
        .disabled(!isReady || isBusy)
        .opacity(isReady ? 1 : TripStyle.disabledOpacity)
        .accessibilityIdentifier("screenshots.add")
    }

    private func tripTextButton(_ makeTrip: @escaping () -> Void) -> some View {
        Button(action: makeTrip) {
            Text(ScreenshotPlacesText.makeTrip)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.accent)
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityIdentifier("screenshots.makeTrip")
    }
}

/// 写真選び（許可の要らない形・最大10枚）。スクショだけの一覧と、写真ぜんぶの一覧を切り替える。
/// 選び方の順番は変えられない（`PHPickerFilter` は絞るだけ）ので、「スクショを先に」ではなくスクショだけの一覧を先に開く
struct ScreenshotPicker: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var items: [PhotosPickerItem]
    let onlyScreenshots: Bool
    let onPick: ([PhotosPickerItem]) -> Void

    private var filter: PHPickerFilter { onlyScreenshots ? .screenshots : .images }

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $items,
                          maxSelectionCount: ScreenshotPlacesModel.shotLimit, matching: filter,
                          preferredItemEncoding: .current)
            .onChange(of: items) { _, picked in
                guard !picked.isEmpty else { return }
                items = []
                onPick(picked)
            }
    }
}

/// 旅行プランにする場所
struct ScreenshotTripRequest: Identifiable, Equatable {
    let id = UUID()
    let spots: [OfficialSpot]

    static func == (a: ScreenshotTripRequest, b: ScreenshotTripRequest) -> Bool { a.id == b.id }
}

/// 「このまま旅行プランにする」: 作る流れ（`TripCreateView`）を日付の段から開き、保存したらそのプランの画面を積む。
/// ログインしていなければ先にログインの板を出し、ログインできたら続きを開く
struct ScreenshotTripLaunch: ViewModifier {
    @Binding var request: ScreenshotTripRequest?

    @EnvironmentObject private var auth: AuthStore
    @StateObject private var plans = TripPlansModel()
    @State private var creating: ScreenshotTripRequest?
    /// ログインを待っている頼み
    @State private var waiting: ScreenshotTripRequest?
    @State private var signIn: SignInRequest?
    /// 保存したプラン。**板が閉じ切ってから積む**（`SavedSpotsMapView` と同じ）
    @State private var pendingPlanId: String?
    @State private var createdPlanId: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, next in
                guard let next else { return }
                request = nil
                if auth.userId == nil {
                    waiting = next
                    signIn = SignInRequest(reason: SignUpBenefit.tripPlan.signInReason)
                } else {
                    creating = next
                }
            }
            .sheet(item: $signIn, onDismiss: {
                let next = waiting
                waiting = nil
                if auth.userId != nil { creating = next }
            }) { request in
                SignInSheet(reason: request.reason, entry: request.entry)
            }
            .fullScreenCover(item: $creating, onDismiss: {
                createdPlanId = pendingPlanId
                pendingPlanId = nil
            }) { request in
                TripCreateView(plans: plans,
                               initial: request.spots.prefix(TripPicker.pickMax).map { TripDraft.place(spot: $0) },
                               startAtDates: true,
                               notice: WishlistTripStart.overflowNotice(total: request.spots.count)) { planId in
                    pendingPlanId = planId
                    creating = nil
                }
            }
            .navigationDestination(item: $createdPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
    }
}

/// 旅行プランを作る画面の行き先の段に置く入口の1行
struct ScreenshotEntryRow: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: JPSpace.s) {
                Image(systemName: ScreenshotEntryRow.symbol)
                    .font(.system(size: 17))
                    .foregroundStyle(WebTheme.text)
                    .frame(width: TripStyle.pickThumb, height: TripStyle.pickThumb)
                    .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.s))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ScreenshotPlacesText.title)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                    Text(ScreenshotPlacesText.entryNote)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text3)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: JPSpace.xs)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: TripStyle.pickRowMinHeight)
            .overlay(alignment: .bottom) {
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tripCreate.screenshots")
    }

    /// 入口の印（探すの一覧の行も同じ）
    static let symbol = "text.viewfinder"
}
