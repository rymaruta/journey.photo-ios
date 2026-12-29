import SwiftUI
import Photos

/// マイページの「旅の記録」の、**端末の写真の一冊**の段（2026-10-16 owner 決定・決まりは `DeviceTrips`）。
///
/// - まだ許可を尋ねていなければ、説明の札（何に使うか・端末の中だけ・どこにも送らない）と許可の主ボタン
/// - 許されていれば、見つかった旅は**本棚に投稿した旅と一緒に並ぶ**（背に iPhone の印・`TripShelfList`）。
///   ここに出すのは、探している間の1行と、一部だけ許可しているときの「写真を追加で選ぶ」だけ
/// - 断られていれば何も出さない（今までどおり投稿した写真の一冊だけ）
///
/// 2026-11-23 owner 判断（札 #714）: 棚に説明の文を出さない。端末の旅のプライバシーの文は初めの許可の札
/// （`DeviceTripIntroCard`）に残し、「端末の中だけ」の眉、撮影日時と場所の説明、「家から50km」の文は外した。
///
/// **本人のマイページだけに置く**（人のプロフィールには置かない・`DeviceTrips.books(isMine:)`）。
/// 黒地の上なので文字のリンクは真鍮、主ボタンは真鍮の塗りに墨（写真の無い札・CLAUDE.md）
struct DeviceTripSection: View {

    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var store: DeviceTripShelfStore
    /// 上の棚が「旅が見つかりませんでした」と「写真を追加で選ぶ」を出している（同じ口を2つ並べない）
    var shelfOffersPhotos = false

    var body: some View {
        Group {
            if PhotoLibrary.canRead(store.status) {
                status
            } else if store.status == .notDetermined && !store.introDismissed {
                DeviceTripIntroCard(onAllow: { Task { await store.requestAccess() } })
            }
        }
        // 棚が出たら（まだなら）読み始める。設定アプリで許可して戻ってきたときも
        .onAppear { store.startIfNeeded() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.startIfNeeded() }
        }
    }

    @ViewBuilder
    private var status: some View {
        let showsLimitedBar = store.status == .limited && !shelfOffersPhotos
        if store.isScanning || showsLimitedBar {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                if store.isScanning {
                    HStack(spacing: JPSpace.xs) {
                        ProgressView().tint(WebTheme.text3).controlSize(.small)
                        Text(L("写真から旅を探しています", "Looking for trips in your photos"))
                            .font(JPFont.caption)
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                if showsLimitedBar { limitedBar }
            }
            .padding(.horizontal, JPSpace.gutter)
        }
    }

    /// 一部だけ許可しているときの1行（「旅の写真から」の一覧と同じ形）。黒地の文字リンクなので真鍮
    private var limitedBar: some View {
        HStack(spacing: JPSpace.xs) {
            Text(L("一部の写真だけを許可しています", "You've allowed only some photos"))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await store.addMorePhotos() }
            } label: {
                Text(L("写真を追加で選ぶ", "Select more photos"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .webTappable()
            }
            .buttonStyle(.plain)
            .disabled(store.isPickingMore)
        }
    }
}

/// 端末の写真を読み終えて旅が1つも無かったとき（棚の下。文は `DeviceTripNotFound`）
struct DeviceTripNotFoundState: View {
    let result: DeviceTripNotFound
    @ObservedObject var store: DeviceTripShelfStore

    var body: some View {
        EmptyState(icon: nil, title: DeviceTripNotFound.title, message: result.message,
                   actionTitle: result.actionTitle, actionIdentifier: "trips.notFoundNext") {
            switch result.next {
            case .addPhotos: Task { await store.addMorePhotos() }
            case .post: TabRouter.shared.openPost(.photo)
            }
        }
        .disabled(store.isPickingMore)
        .padding(.horizontal, JPSpace.gutter)
    }
}

/// 「端末の中だけ」の線の札（黒地の上: text-2 の字に白 14% の線）。開いた一冊の頭に出す。
/// **色だけで言わない**——印（iPhone）と字で、投稿した一冊と見分ける
struct DeviceOnlyChip: View {
    var body: some View {
        HStack(spacing: JPSpace.xxs) {
            Image(systemName: "iphone")
                .accessibilityHidden(true)
            Text(L("端末の中だけ", "On this iPhone only"))
        }
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text2)
            .padding(.horizontal, JPSpace.xs)
            .padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: JPRadius.s)
                .strokeBorder(WebTheme.line, lineWidth: JPStroke.hairline))
    }
}

/// 端末の一冊の字（説明の札の約束は下の extension）
enum DeviceTripText {}

/// 写真を許可する前の説明の札（**何に使うかを許可の前に言う**・2026-10-16）。
/// 写真の無い札なので主ボタンは真鍮の塗りに墨
struct DeviceTripIntroCard: View {

    let onAllow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            Text(eyebrow: L("端末の写真から", "From your photos"))
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
            Text(L("撮りためた旅を、棚に並べる", "Line up the trips you've shot"))
                .font(JPFont.stateTitle)
                .foregroundStyle(WebTheme.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(L("撮影日時と場所から、家から離れた旅を見つけます。",
                   "We find trips away from home from when and where your photos were taken."))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: JPSpace.s) {
                point("iphone", DeviceTripText.introPrivacy)
                point("location", DeviceTripText.introPlaceNames)
                point("photo.on.rectangle", DeviceTripText.introLimited)
            }
            .padding(.top, JPSpace.xxs)
            MoreInfoLink(DeviceTripText.introMoreInfo)
            // **自前の札のボタンは「続ける」**（2026-10-16 判断）。押すと iOS の許可のダイアログが出る。
            // 自前の札で「許可」と言うと、iOS の許可を先に押させる形に見える（Apple の手引きは
            // 確かめていないが、安全側に倒した）
            Button(action: onAllow) {
                Text(L("続ける", "Continue"))
                    .jpPillButton(.accent)
            }
            .buttonStyle(.plain)
            .padding(.top, JPSpace.xxs)
            .accessibilityIdentifier("trips.deviceAllow")
            // 2026-11-25 判断（審査 5.1.1(iv) の差し戻し・札 #604）: 「今はしない」を外した。許可の前の説明に、
            // iOS の確認を先送りする道を置かない。前に「今はしない」で閉じた人には、今までどおり札を出さない
            // （`DeviceTripShelfStore.introDismissed`）
        }
        .padding(JPSpace.m)
        .jpCardFace()
        .padding(.horizontal, JPSpace.gutter)
    }

    private func point(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: JPSpace.s) {
            Image(systemName: systemImage)
                .font(.system(size: 16))
                .foregroundStyle(WebTheme.foreground)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(text)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 写真を許可する前の説明の点（棚の札 `DeviceTripIntroCard` と、旅の写真からまとめて `LibraryTripFlowView` の両方で使う）。
///
/// 2026-12-10 判断（長い説明の移し先・owner「過剰な説明はプライバシーポリシーとかなどの方に移設したい」）:
/// 許可の前の説明なので3点は残し、1点ずつ1行に縮めた。回数（一冊に1回）と精度（約1km）の細かい点は
/// プライバシーポリシーの5節「端末の中だけで動く機能」と9節にあるので、「くわしく ›」から読む
extension DeviceTripText {
    /// 説明の札の約束（**端末の中だけで読み、送らない**）
    static var introPrivacy: String { L("写真は端末の中だけで読み、送りません",
                                "Photos are read on this iPhone only and never uploaded.") }
    static var introPlaceNames: String { L("旅の名前を調べるときだけ、大まかな位置を Apple の地図に渡します",
                                   "Only to name a trip, a rough location is sent to Apple Maps.") }
    static var introLimited: String { L("一部の写真だけ許可しても使えます",
                                "Works even if you allow only some photos.") }
    /// 細かい点の行き先（ポリシーの5節）
    static let introMoreInfo = MoreInfo.privacyFeatures
}

/// 端末の一冊を開いた画面。**投稿した一冊（`TripBookView`）と同じ形**（札 #859・2026-12-09 owner 承認）:
/// 表紙 → 数字の段 → 日ごとのページ（1枚ずつ大きく、縦長の2枚は横に）→ 終わりの所。部品は `TripBookParts`。
/// 前は日ごとの4列の格子だった（一覧に見え、「一冊」にならなかった）。
///
/// 端末の写真は撮影地の名前を1冊に1つしか引かない（`DeviceTripShelfStore.names`）ので、たどった場所は出さず、
/// 日の見出しは日付だけ。写真の寸法は開いたときに引き、**引き終えるまでは骨組み**（`PhotoLibrary.sizes`）。
///
/// **共有（この一冊を送る）は出さない**（`DeviceTrips.canShare`）。下の主ボタンで
/// 「旅の写真から」の流れへ進み、この旅の写真を選んで投稿できる（既存の流れ・写真のある画面なので白）
struct DeviceTripBookView: View {

    let trip: LibraryTrip
    let name: String?
    /// 開いたあとに地名・時間帯が分かっても、日の切り方を追う（`DeviceTrips.shown`）
    @ObservedObject private var store: DeviceTripShelfStore
    /// 一冊の中身（寸法・数字・行）。日の切り方が替わったときだけ数える。**引き終えるまでは骨組み**
    @State private var summary: TripBookReading.DeviceSummary?

    init(trip: LibraryTrip, name: String?, store: DeviceTripShelfStore = .shared) {
        self.trip = trip
        self.name = name
        _store = ObservedObject(wrappedValue: store)
    }

    /// いまの一冊（時間帯が分かっていれば、その土地の日）
    private var shown: LibraryTrip {
        DeviceTrips.shown(trip, trips: store.trips, zones: store.zones)
    }

    /// 棚が引いた地名。開いたときにまだ無ければ、あとから入ったものを使う
    private var shownName: String? {
        let resolved = store.names[trip.id]?.trimmingCharacters(in: .whitespaces) ?? ""
        return resolved.isEmpty ? name : resolved
    }

    /// 端末の一冊の終わりの一言（見えるのは本人だけ、と言う）
    nonisolated static var note: String {
        L("端末の写真から見つけた旅です。投稿するまで、ほかの人には見えません",
          "Found from the photos on this iPhone. No one else can see it until you post.")
    }

    var body: some View {
        let shown = self.shown
        let title = DeviceTrips.title(of: shown, name: shownName)
        ScrollView {
            VStack(spacing: 0) {
                // 題が期間なら、下の1行は日数だけ（投稿した一冊と同じ）
                TripBookCover(title: title, dateLine: TripBookReading.deviceDateLine(shown, name: shownName),
                              shape: shown.cover.map {
                                  SpotScreen.HeroShape(id: $0.id, ratio: LibraryThumbnails.shared.aspectRatio(for: $0.id))
                              }) {
                    if let cover = shown.cover {
                        LibraryThumbView(id: cover.id, side: 390, contentMode: .fit)
                    }
                } badge: {
                    DeviceOnlyChip()
                }
                TripBookFigureRow(figures: summary?.figures)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, JPSpace.m)
                pages
                TripBookColophon(note: Self.note)
                    .padding(.horizontal, JPSpace.gutter)
                    .padding(.top, CGFloat(TripBook.daySpacing))
            }
            .padding(.bottom, JPSpace.emptyTop)
            .tripDayFlipCatcher()
        }
        // 日のページを左右でめくる（札 #714・投稿した一冊と同じ `TripDayFlip`）。id は日の id（`TripBookDayHeading.flipID`）
        .modifier(TripDayFlip(dayIDs: shown.days.map(\.id)))
        .webScreen()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(TripBookChrome(title: title, pills: summary?.pills ?? [:]))
        .safeAreaInset(edge: .bottom) {
            Button {
                TabRouter.shared.openTripImport(shown)
            } label: {
                Text(L("この旅の写真を投稿する", "Post photos from this trip"))
                    .jpPillButton(JPPillStyle.main(onPhoto: true))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, JPSpace.l)
            .padding(.bottom, JPSpace.xs)
            .accessibilityIdentifier("trips.devicePost")
        }
        // 日の切り方（写真）が替わったときだけ、寸法を引いて数え直す（端末の中だけ・寸法は画面の処理の外で引く）
        .task(id: shown.days) {
            let current = shown
            let sizes = await PhotoLibrary.sizes(for: current.shots.map(\.id))
            guard !Task.isCancelled else { return }
            // 数えるのも画面の処理の外（`TripBookReading.offMain`）。日の切り方が替わったら前の計算は捨てる
            guard let made = await TripBookReading.offMain({ TripBookReading.deviceSummary(current, sizes: sizes) }) else { return }
            summary = made
        }
    }

    /// 日ごとのページ。数え終えるまでは、最初の日の骨組み
    private var pages: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if let summary {
                ForEach(summary.rows) { row in
                    Group {
                        switch row.kind {
                        case .header(let day):
                            // 日めくりの「いまの日」と読み上げの「次の日」「前の日」も、ここで数える（`TripDayFlip`）
                            TripBookDayHeading(number: day.number, monthDay: TripBookReading.monthDay(day), place: "",
                                               count: day.shots.count, flipID: day.id)
                        case .single(let shot):
                            Color.clear
                                .aspectRatio(CGFloat(TripBookReading.ratio(summary.sizes[shot.id])), contentMode: .fit)
                                .overlay { LibraryThumbView(id: shot.id, side: 390) }
                                .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
                                .padding(.horizontal, -JPSpace.xs)
                                .accessibilityHidden(true)
                        case .pair(let left, let right):
                            TripBookPairRow {
                                LibraryThumbView(id: left.id, side: 195)
                            } right: {
                                LibraryThumbView(id: right.id, side: 195)
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    .padding(.top, row.topSpacing)
                    .padding(.bottom, row.bottomSpacing)
                }
            } else {
                TripBookPageSkeleton(showsPlace: false)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        // 1日目の見出しの行は中に `headerLead` を持つので、その分を引く（見出しの位置は前と同じ）
        .padding(.top, JPSpace.section - CGFloat(TripBook.headerLead))
    }
}
