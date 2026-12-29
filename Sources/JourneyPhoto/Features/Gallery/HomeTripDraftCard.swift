import SwiftUI

/// ホームの旅の下書きの札（案3・2026-12-11。形は 2026-12-28 の承認の絵「帰ったら、もうまとまっている」の1番）。
///
/// 旅の名前、日付と選んだ枚数、選んだ写真（形のまま横に並べる）、「見て載せる」1つ。出す旅は `DevelopTrips.homeDraft` が決める。
/// 上の札の並び（横にめくる札）には入れず、その上に1枚で置く。
///
/// 今日撮った写真（`TodayDraft`・2026-12-21・板 41b）も同じ札。違うのは、眉「今日撮った写真」、場所の小さな札、
/// 「ストーリーにする」（板 43f）が付くこと
struct HomeTripDraftCard: View {

    let trip: LibraryTrip
    let name: String?
    /// 観光スポットの索引（今日の札の場所の名前を引く）。読めていなければ空
    let spots: [OfficialSpot]
    /// 写真の一部だけを許可している（どこから見つけたかの一言を出す）
    let limited: Bool
    let onReview: () -> Void
    let onClose: () -> Void
    /// 今日の札の「ストーリーにする」で束を選んだ（板 43f・`TodayStory`）
    var onStory: (TodayStory.Choice) -> Void = { _ in }

    @State private var places: [TripAlbumDraft.Place] = []
    /// 並べる写真。選びと縦横比がそろうまでは高さだけ空けておく
    @State private var frames: Frames?

    /// 並べる写真（見直しの画面のはじめの選びと同じ・`TripReviewBoard.firstPicks`）と、その縦横比。
    /// **2つを一度に替える**——写真だけが先に替わると、比の無い写真が正方形に切れて出た
    private struct Frames {
        let trip: String
        let ids: [String]
        let ratios: [String: Double]
    }

    /// 選び直す合図。写真、家の近くかどうか、索引のどれかが替わったとき
    private struct FramesKey: Equatable {
        let trip: LibraryTrip
        let spots: Int
    }

    /// 似た写真の読み取りを待つ間（見直しの画面と同じ）。過ぎたら、束にしない選びで出す
    private static let grace: Duration = .milliseconds(600)

    private var isToday: Bool { TodayDraft.isToday(trip) }
    private var shown: Frames? { frames?.trip == trip.id ? frames : nil }

    /// 写真の段の高さ
    static let photoHeight: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(count: shown?.ids.count).viewTypeBoundary()
            photos(shown).viewTypeBoundary()
            if isToday { chips }
            buttons.viewTypeBoundary()
            if let note {
                Text(note)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .offerCard()
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(isToday ? "home.todayDraft" : "home.tripDraft")
        .task(id: FramesKey(trip: trip, spots: spots.count)) { await pickFrames() }
        // 場所に分けるのは画面の処理の外（写真の数 × 近くの観光スポットの数の距離を計算する）
        .task(id: "\(trip.id)#\(trip.shots.count)#\(spots.count)") {
            guard isToday else { return }
            let found = await OffMain.run { [trip, spots] in TripAlbumDraft.places(trip, spots: spots) }
            if !Task.isCancelled { places = found }
        }
    }

    /// 並べる写真を決める。似た写真の読み取りの控えがあれば、見直しの画面と同じ1枚ずつ。無ければ読む
    /// （前は束にせずに数えたので、札の「8枚」が、開くと「5枚を投稿」になった）。
    /// 今日の札は選んだ枚数を言わないので、控えがあるときだけ使う（1枚撮るたびに読み直さない）
    private func pickFrames() async {
        let store = SimilarShotStore.shared
        if isToday || store.kept(for: trip) != nil {
            await show(store.kept(for: trip))
            return
        }
        let early = Task {
            guard (try? await Task.sleep(for: Self.grace)) != nil else { return }
            await show(nil)
        }
        let reading = await store.reading(for: trip)
        early.cancel()
        await early.value
        await show(reading)
    }

    private func show(_ reading: SimilarShots.Reading?) async {
        // 場所に分けて束にするのは画面の処理の外
        let ids = await OffMain.run { [trip, spots] in TripReviewBoard.firstPicks(trip, spots: spots, reading: reading) }
        guard !Task.isCancelled, ids != shown?.ids else { return }
        let ratios = await DevelopPhotos.ratios(for: ids)
        guard !Task.isCancelled else { return }
        frames = Frames(trip: trip.id, ids: ids, ratios: ratios)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeTripDraftCard
        typealias D = ViewTypeDepth
        return [
            ("HomeTripDraftCard.body", V.Body.self),
            ("HomeTripDraftCard.heading", D.type { (v: V) in v.heading(count: 0) }),
            ("HomeTripDraftCard.photos", D.type { (v: V) in v.photos(nil) }),
            ("HomeTripDraftCard.buttons", D.type { (v: V) in v.buttons }),
        ]
    }

    /// 旅の名前と、日付と枚数（選び終えるまでは日付だけ）。右上に ×
    private func heading(count: Int?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                if isToday {
                    Text(eyebrow: TodayDraft.eyebrow)
                        .foregroundStyle(WebTheme.accent)
                        // 大きな文字では切らずに2行へ
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(TodayDraft.eyebrowSpoken)
                }
                Text(DeviceTrips.tripTitle(of: trip, name: name))
                    .font(JPFont.display(24, relativeTo: .title2))
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text(isToday ? TripAlbumDraft.summary(trip, places: places) : TripAlbumDraft.cardLine(trip, picked: count))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(WebTheme.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            OfferCloseButton(label: isToday ? TodayDraft.closeLabel : TripAlbumDraft.closeLabel,
                             hint: isToday ? TodayDraft.closeHint : TripAlbumDraft.closeHint, identifier: "home.tripDraft.close",
                             action: onClose)
        }
    }

    /// 選んだ写真。**切らずに、形のまま**同じ高さで並べる（2026-12-28 owner）。入りきらない分は横に送る
    private func photos(_ frames: Frames?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if let frames {
                    ForEach(frames.ids, id: \.self) { id in
                        let width = Self.photoHeight * CGFloat(frames.ratios[id] ?? 1)
                        LibraryShotImage(id: id, side: max(width, Self.photoHeight))
                            .frame(width: width, height: Self.photoHeight)
                            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
                    }
                }
            }
            .frame(minHeight: Self.photoHeight)
        }
        .accessibilityHidden(true)
    }

    /// 今日の札の、多い場所の小さな札（折り返す。大きな文字や長い名前でも切らない）
    @ViewBuilder
    private var chips: some View {
        let chips = TripAlbumDraft.chips(places)
        if !chips.isEmpty { FlowChips(chips: chips) }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(action: onReview) {
                // 写真のある札の主ボタンは白
                Text(L("見て載せる", "Review and post")).jpPillButton(.main(onPhoto: true))
            }
            .buttonStyle(.plain)
            // 前の「まだ載せていない旅」の札と同じ識別子（押すと見直しの画面が開く）
            .accessibilityIdentifier("home.develop")
            .viewTypeBoundary()
            if TodayStory.offers(trip) {
                HomeTodayStoryButton(choices: TodayStory.choices(trip, places: places), onPick: onStory)
            }
        }
    }

    /// 札の下の一言。ふつうの旅では出さない（一部の写真だけ許可した人、続きを載せる人にだけ）
    private var note: String? {
        if limited || trip.postedCount > 0 { return DevelopTrips.cardDetail(limited: limited, posted: trip.postedCount) }
        return isToday ? TripAlbumDraft.footnote : nil
    }
}

/// 場所の小さな札。押せない印なので、線のボタンと紛れないよう縁ではなく白 8% の地で出す。入りきらなければ次の行へ
private struct FlowChips: View {
    let chips: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(chips, id: \.self, content: chip) }
            VStack(alignment: .leading, spacing: 6) { ForEach(chips, id: \.self, content: chip) }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.foreground.opacity(0.8))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.white.opacity(0.08), in: Capsule())
            .lineLimit(1)
    }
}
