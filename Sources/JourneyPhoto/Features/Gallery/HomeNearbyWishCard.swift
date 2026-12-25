import SwiftUI

/// ホームの一番上の「いま近くにいます」の札（案7「着いたら開く」・2026-12-11・板 15h）。
///
/// 行きたい場所に入れた観光スポットから 500 m 以内でホームを開いたときだけ出る。決め方は `NearbyWish`。
///
/// - 位置は**尋ねない**（`locateIfAllowed`）。許可の無い人・行きたい場所が無い人には何も描かず、通信もしない
/// - 同じ場所は1日1回。× で閉じた場所も、その日は出さない（端末の中の控え・人ごと）
/// - 「写真を見る」は観光スポットの頁、「ここで撮る」はカメラ（投稿の撮影）を開く
/// - 写真はホームが読んだ公開の写真から、その観光スポットに結んだものを3枚（他人の写真は見せるだけ。
///   保存や作り替えの道はここに無い）
struct HomeNearbyWishCard: View {

    /// ホームが読んだ公開の写真（ブロックを落とした後）
    let photos: [Photo]

    @EnvironmentObject private var auth: AuthStore
    @EnvironmentObject private var environment: AppEnvironment
    @EnvironmentObject private var wishlist: WishlistStore
    private var tabRouter: TabRouter { TabRouter.shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var location = CurrentLocation()

    @State private var spots: [OfficialSpot] = []
    @State private var links: SpotPhotoLinks = .empty
    /// 今日、この起動より前に出した・閉じた場所（起動のはじめに読む）
    @State private var skipAtLaunch: Set<String> = []
    /// この起動で × を押した場所
    @State private var closedNow: Set<String> = []
    /// この起動で出している場所（出したまま、次に開いたときには出さない）
    @State private var shownNow: String?

    private var today: String { TripPlanText.ymd(pickedIn: .current, Date()) }

    private var hit: NearbyWish.Hit? {
        guard case let .located(lat, lng) = location.state, !spots.isEmpty else { return nil }
        // この起動で出した場所は、出したまま（同じ起動の間に札が消えない）
        let skip = skipAtLaunch.union(closedNow).subtracting(shownNow.map { [$0] } ?? [])
        return NearbyWish.pick(lat: lat, lng: lng, wishedKeys: wishlist.spotIds, spots: spots, skip: skip)
    }

    var body: some View {
        Group {
            if let hit {
                card(hit)
                    .viewTypeBoundary()
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .onAppear { markShown(hit.spot.slug) }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: hit?.spot.slug)
        .task(id: "\(auth.userId ?? "-")#\(wishlist.spotIds.count)") { await start() }
    }

    // MARK: - 札

    private func card(_ hit: NearbyWish.Hit) -> some View {
        let spot = hit.spot
        let linked = SpotPhotoLinks.photos(photos, linkedTo: spot.spotId, links: links)
        let peak = SpotShotHours.hours(linked)?.peaks.first
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(eyebrow: L("行きたい場所の近くにいます", "NEAR A PLACE YOU WANT TO GO"))
                    .foregroundStyle(WebTheme.accent)
                Spacer(minLength: 8)
                Button { close(spot.slug) } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -14)
                .padding(.trailing, -14)
                .accessibilityLabel(L("今日は出さない", "Hide for today"))
                .accessibilityIdentifier("home.nearbyWish.close")
                .viewTypeBoundary()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(spot.name)
                    .font(JPFont.display(24, relativeTo: .title2))
                    .foregroundStyle(WebTheme.foreground)
                    .fixedSize(horizontal: false, vertical: true)
                Text(NearbyWish.distanceText(hit.meters))
                    .font(JPFont.mono(13, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text3)
            }
            if !linked.isEmpty { strip(Array(linked.prefix(3))).viewTypeBoundary() }
            if let line = NearbyWish.photoLine(count: linked.count, peakHour: peak) {
                Text(line)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
            HStack(spacing: 10) {
                Button { tabRouter.openOnHome(.officialSpot(slug: spot.slug)) } label: {
                    Text(L("写真を見る", "See photos")).jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.nearbyWish.open")
                .viewTypeBoundary()
                Button { tabRouter.openPost(.camera) } label: {
                    Text(L("ここで撮る", "Shoot here")).jpPillButton(.outline, height: JPHeight.primaryButton)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.nearbyWish.camera")
                .viewTypeBoundary()
            }
        }
        .padding(16)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.l))
        // 板 15h: 真鍮 35% の縁（行きたい場所の札だけの印）
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l)
            .strokeBorder(WebTheme.accent.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.nearbyWish")
    }

    private func strip(_ shown: [Photo]) -> some View {
        HStack(spacing: 4) {
            ForEach(shown) { photo in
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 96)
                    .overlay {
                        DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                               aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                               alignment: photo.gridAlignment)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            }
        }
        // 写真は飾り（読み上げは名前と枚数で足りる）
        .accessibilityHidden(true)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = HomeNearbyWishCard
        typealias D = ViewTypeDepth
        return [
            ("HomeNearbyWishCard.body", V.Body.self),
            ("HomeNearbyWishCard.card", D.type { (v: V, h: NearbyWish.Hit) in v.card(h) }),
            ("HomeNearbyWishCard.strip", D.type { (v: V, p: [Photo]) in v.strip(p) }),
        ]
    }

    // MARK: - 読み込みと控え

    private func start() async {
        let memo = NearbyWish.loadMemo(userId: auth.userId, today: today)
        skipAtLaunch = memo.skip.subtracting(shownNow.map { [$0] } ?? [])
        // 行きたい場所が無ければ、位置も索引も読まない
        guard !wishlist.spotIds.isEmpty else { return }
        location.locateIfAllowed()
        if spots.isEmpty, let fetched = try? await environment.spots.fetchIndex(), !Task.isCancelled {
            spots = fetched
        }
        let fetchedLinks = await environment.spots.fetchPhotoLinks()
        if !Task.isCancelled { links = fetchedLinks }
    }

    private func markShown(_ slug: String) {
        guard shownNow != slug else { return }
        shownNow = slug
        var memo = NearbyWish.loadMemo(userId: auth.userId, today: today)
        memo.shown.insert(slug)
        NearbyWish.saveMemo(memo, userId: auth.userId)
    }

    private func close(_ slug: String) {
        closedNow.insert(slug)
        if shownNow == slug { shownNow = nil }
        var memo = NearbyWish.loadMemo(userId: auth.userId, today: today)
        memo.closed.insert(slug)
        NearbyWish.saveMemo(memo, userId: auth.userId)
    }
}
