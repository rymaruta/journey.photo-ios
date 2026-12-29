import SwiftUI
import UIKit
import MapKit

/// 「行きたい場所」を地図で見る（3か月の計画の7の第一歩・2026-10-03）。
///
/// マイページの「行きたい場所」のタブの「地図で見る」から積む。並べるのは一覧と同じ行
/// （撮影地と台帳の撮影スポット）で、分け方・枠の計算は `SavedSpotsMap`（Linux で試験）。
///
///  - 地図はバーの下から、下に札（2026-12-11 判断・札 #875 の案7・owner 決定）
///  - 地図の枠は**保存した場所が全部入る範囲**（`SavedSpotsMap.frame`。地図のタブのように
///    「いちばん重い塊」には寄せない）
///  - ピンは撮影スポットと同じ印（`SpotMapMarker`・真鍮）。**押すと選ぶ／外す**（複数えらべる）。同時に
///    **その場所の札を下に出す**（写真・名前・「開く ›」）。選んだピンは accent-deep の丸・白 3pt の縁に
///    **選んだ順の番号**（色だけで状態を言わない——形と数も変える）。決め方は `SavedSpotsTrip.tap`
///  - 1か所以上選ぶと札の下に「この N か所で旅行プランを作る」（写真の無い画面の主ボタン＝真鍮の塗り＋墨）。
///    押すと作る流れの日付の段へ（`TripCreateView`・板 WishlistTab と同じ流れ）
///  - 旅行プランに入っている場所はピンの右上に小さな印（プランの一覧と突き合わせるだけ）
///  - 座標の無いものは札の下の「地図に置けない場所」から一覧で見る（黙って消さない）
///  - 位置を許可している人には、自分の点と、札の場所までの距離を出す（2026-12-26。尋ねない）
///  - 0件のときは「観光スポットを探す」（地図のタブ）への出口
///
/// 押す回数: 開くのは「ピン、開く」の2回、3か所でプランを作るのは「ピン3、作る」の4回（前と同じ）。
/// 前は使い方の説明を2行置き、開くには地図の下の「選んだ場所」の行まで送っていた
///
/// 🔴 **行は積んだときの写しを受け取る**（`MyPageView.wishIds` と同じ理由）。開いた
/// スポットで♥を外した瞬間に行が消えると、開いている画面が閉じる。戻れば一覧が取り直す
struct SavedSpotsMapView: View {

    let split: SavedSpotsMap.Split
    /// 撮影スポットの画面に渡す索引（近くのスポットを出すのに使う）
    let officialSpots: [OfficialSpot]
    /// 撮影地・撮影スポットの画面に渡す写真の集まり（マイページの `pool`）
    let photos: [Photo]
    /// 写真の一覧が読めているか（`OfficialSpotView.photosKnown`）
    let photosKnown: Bool
    /// 開いた側（マップの札のシート）がもう知っている現在地。シートの行と同じ距離を言う。無いか古ければこの画面が取る
    var here: SavedSpotsNearest.Fix? = nil
    /// 観光スポットを読めていないときの帯（地図に出ていない場所があると言う）。言うことが無ければ何も出ない
    var spotBand: WishSpotIndexBand? = nil

    /// 自分で取る現在地（許可済みのときだけ・尋ねない・札の距離を出すだけ）
    @StateObject private var location = CurrentLocation()
    @State private var ownFix: SavedSpotsNearest.Fix?
    /// これより前に取った位置は使わない（古いと分かって取り直した時刻）
    @State private var hereSince: Date?

    @EnvironmentObject private var environment: AppEnvironment
    @ToastSender private var toasts

    @State private var camera: MapCameraPosition = .automatic
    /// 枠を決めたときのピンの鍵（同じ集まりなら決め直さない・`frameIfNeeded`）
    @State private var framedKeys: [String]?
    /// 押したピン・行の鍵。開く先は `navigationDestination(item:)`
    @State private var opened: String?
    /// 選んだ場所（押した順）
    @State private var selection = SavedSpotsTrip.Selection()
    /// 下の札に出している場所の鍵（最後に押したピン・`SavedSpotsTrip.tap`）
    @State private var focused: String?
    /// 作っている最中（この画面だけの印）。**押した瞬間に同期で立てる**——`plans.busy` は
    /// `Task` の中で立つので、その前の二度押しで2つ作られうる
    @State private var creating = false
    /// 旅行プランの一覧（どのプランに入っているかの印と、作る口）。既存の model をそのまま使う
    @StateObject private var plans = TripPlansModel()
    /// 作ったプラン。日程の画面へ積む（板 WishlistTab: 押すと TripPlanDays へ）
    @State private var createdPlanId: String?
    /// 作れなかった事情（サーバーの言い分をそのまま）
    @State private var createError: String?
    /// 地図に置けない場所の一覧（札の下の行から開くシート）と、そこから開いた場所
    @State private var showUnplaced = false
    @State private var openedUnplaced: String?
    /// 開いた行の写し。**開いた先で「行きたい」を外すと `split` から消える**ので、見ている頁はこれから出す
    @State private var openedItem: SavedSpotsMap.Item?

    /// 選んだ順の場所（並べ方は作る流れが決める・`TripDraft.plan`）
    private var selectedItems: [SavedSpotsMap.Item] {
        selection.items(in: split.pinned)
    }
    /// 作る流れ（日付の段から・2026-11-10 札 #521）
    @State private var showCreate = false
    /// 作るボタンを押した（ログインしていなければ先に聞く・`TripSignInGate`）
    @State private var asksToCreate = false
    /// 作る流れで保存したプラン。**板が閉じ切ってから積む**
    @State private var pendingPlanId: String?
    /// 項目の鍵 → 入っているプランの題。**一覧が取れたときだけ**（取れない回に「入っていない」と言わない）
    private var membership: [String: [String]] {
        plans.status == .loaded ? SavedSpotsTrip.membership(plans.plans) : [:]
    }
    /// 下の札に出している場所（地図に無くなった鍵は出さない）
    private var focusedItem: SavedSpotsMap.Item? {
        focused.flatMap { key in split.pinned.first { $0.key == key } }
    }

    var body: some View {
        bandedContent
            .viewTypeBoundary()
            .webScreen()
            .navigationTitle(L("行きたい場所", "Want to go"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(item: $opened) { key in
                destination(for: key)
            }
            .navigationDestination(item: $createdPlanId) { planId in
                TripPlanDetailView(planId: planId, model: plans)
            }
            .fullScreenCover(isPresented: $showCreate, onDismiss: {
                guard let planId = pendingPlanId else { return }
                pendingPlanId = nil
                selection = SavedSpotsTrip.Selection()
                focused = nil
                createdPlanId = planId
            }) {
                TripCreateView(plans: plans, initial: SavedSpotsTrip.draftPlaces(selectedItems), startAtDates: true) { planId in
                    pendingPlanId = planId
                    showCreate = false
                }
            }
            .sheet(isPresented: $showUnplaced) {
                unplacedSheet.viewTypeBoundary()
            }
            .onAppear { frameIfNeeded() }
            .onChange(of: split.pinned.map(\.key)) { _, _ in frameIfNeeded() }
            // 日程の画面から戻るたびに取り直す（そこで外した・足した場所の印を合わせる）
            .task(id: createdPlanId == nil) {
                guard createdPlanId == nil else { return }
                await plans.load(environment: environment)
            }
    }

    /// 中身と、その上の帯
    private var bandedContent: some View {
        content
            .viewTypeBoundary()
            .background { TripSignInGate(isRequested: $asksToCreate) { showCreate = true } }
            .safeAreaInset(edge: .top, spacing: 0) {
                if let spotBand, spotBand.title != nil {
                    spotBand
                        .padding(.horizontal, JPSpace.gutter)
                        .padding(.vertical, JPSpace.xs)
                }
            }
    }

    /// 地図に置けない場所のシートの中
    private var unplacedSheet: some View {
        NavigationStack {
            ScrollView { unplacedList { openedItem = $0; openedUnplaced = $0.key }.viewTypeBoundary().padding(.vertical, JPSpace.m) }
                .webScreen()
                .navigationTitle(L("地図に置けない場所", "Not on the map"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
                }
                .navigationDestination(item: $openedUnplaced) { key in
                    destination(for: key)
                }
        }
    }

    /// 地図に置ける場所があれば、地図を画面いっぱいに敷いて下に札。無ければ今までどおり一覧（と空の出口）
    @ViewBuilder
    private var content: some View {
        if split.pinned.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if split.isEmpty {
                        emptyArea
                    } else {
                        Text(SavedSpotsMap.summary(split))
                            .font(.footnote)
                            .foregroundStyle(WebTheme.faint)
                            .padding(.horizontal, 16)
                        unplacedList { open($0) }.viewTypeBoundary()
                    }
                }
                .padding(.vertical, 16)
            }
        } else {
            // 地図はバーの下から札の上まで。2026-12-11 判断: 模型はバーの裏まで地図を敷くが、そうすると全部が入る枠
            // （`frameIfNeeded`）の上の端のピンがバーの裏に隠れた（Mac run 2364 の 63・五稜郭）。札の分だけ地図を上げ、
            // Apple の地図のロゴと「リーガル」を札で隠さない
            map
                .viewTypeBoundary()
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    bottomCard.viewTypeBoundary()
                }
        }
    }

    // MARK: - 地図

    private var map: some View {
        Map(position: $camera) {
            // 自分の位置の点。許可がある人にだけ出て、これ自体は尋ねない
            UserAnnotation()
            ForEach(split.pinned) { item in
                // 題は MapKit がピンの下に字で描く（地図のタブの撮影スポットと同じ）
                Annotation(item.name, coordinate: coordinate(item)) {
                    pin(item)
                }
            }
        }
        .task { refreshOrigin() }
        .onChange(of: location.state) { _, state in
            guard case .located(let latitude, let longitude) = state else { return }
            ownFix = .init(coords: Photo.Coords(lat: latitude, lng: longitude), takenAt: Date())
        }
        .background { MapReturnWatcher { refreshOrigin() } }
        // 地図そのものにラベルを付けない（1つの要素にまとまってピンに入れなくなりうる・`TripDayMapView` と同じ）
    }

    /// ピン。**選べる場所は押すと選ぶ／外す**（札も出す）。選べない場所（プランに入れる鍵の無い撮影地）は札だけ
    private func pin(_ item: SavedSpotsMap.Item) -> some View {
        let selectable = SavedSpotsTrip.canSelect(item)
        let number = selection.number(of: item.key)
        let inPlans = SavedSpotsTrip.plans(containing: item, in: membership)
        return Button {
            tap(item)
        } label: {
            // 印は 32〜44pt、押せる範囲は 44pt（中心は変わらない）
            SavedSpotPin(photoURL: item.imageURL, fallbackURL: item.imageFallbackURL,
                         number: number, inPlan: !inPlans.isEmpty)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 作っている最中は選び直させない（送った日程と画面の選択が食い違う）
        .disabled(isBusy)
        // 選ばずに開く口（長押し・VoiceOver の操作）。**上限に達していても開ける**
        .contextMenu {
            if item.canOpen {
                Button { open(item) } label: {
                    Label(L("開く", "Open"), systemImage: "arrow.up.right.square")
                }
            }
        }
        .accessibilityAction(named: L("開く", "Open")) { open(item) }
        .accessibilityLabel(pinLabel(item, inPlans: inPlans))
        // 選択の状態は値と特性の両方で伝える（VoiceOver は「選択中」と読む）
        .accessibilityValue(selectable ? (number.map { L("\($0)番目に選択中", "Selected, stop \($0)") }
                                           ?? L("未選択", "Not selected")) : "")
        .accessibilityAddTraits(number != nil ? .isSelected : [])
        .accessibilityHint(selectable
            ? (number != nil ? L("押すと選択を外します", "Double-tap to deselect")
                             : L("押すと旅行プランに入れる場所として選びます", "Double-tap to select for a trip"))
            : L("押すと下に場所のカードを出します", "Double-tap to show this place below"))
        .accessibilityIdentifier("savedMap.pin")
    }

    private func pinLabel(_ item: SavedSpotsMap.Item, inPlans: [String]) -> String {
        var parts = [SavedSpotsMap.spokenLabel(item)]
        if let phrase = SavedSpotsTrip.membershipPhrase(inPlans) { parts.append(phrase) }
        return parts.joined(separator: "\u{2002}")
    }

    /// ピンを押した（`SavedSpotsTrip.tap`）。上限なら知らせだけ
    private func tap(_ item: SavedSpotsMap.Item) {
        guard !isBusy else { return }
        refreshOrigin()
        let wasSelected = selection.contains(item.key)
        let result = SavedSpotsTrip.tap(item, selection: selection, focused: focused)
        focused = result.focused
        guard !result.hitLimit else {
            // 上限: 選ばずに札だけ出し、写真から選ぶ板（`TripPickerView.choose`）と同じ知らせを出す
            toasts.show(SavedSpotsTrip.limitText, kind: .failure)
            return
        }
        selection = result.selection
        createError = nil
        guard SavedSpotsTrip.canSelect(item) else { return }
        announce(wasSelected ? removedText(item) : L("\(item.name)を選びました。選んだ場所\(selection.count)か所",
                                                     "Selected \(item.name). \(selection.count) selected"))
    }

    private func removedText(_ item: SavedSpotsMap.Item) -> String {
        L("\(item.name)を外しました。選んだ場所\(selection.count)か所",
          "Removed \(item.name). \(selection.count) selected")
    }

    /// 読み上げ（選んだ・外したを、焦点を動かさずに伝える）
    private func announce(_ text: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 200_000_000)
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    /// 札の距離の起点
    private var origin: SavedSpotsNearest.Fix? { SavedSpotsNearest.latest([here, ownFix], since: hereSince) }

    /// 起点が無ければ取り、古ければ使うのをやめて取り直す（尋ねない）。取れるまで距離は出さない。
    /// 見るのは、開いたとき、離れて戻ったとき、ピンを押したとき
    private func refreshOrigin() {
        let now = Date()
        guard !SavedSpotsNearest.isFresh(takenAt: origin?.takenAt, now: now) else { return }
        if origin != nil { hereSince = now }
        location.refreshIfAllowed()
    }

    private func coordinate(_ item: SavedSpotsMap.Item) -> CLLocationCoordinate2D {
        let coords = item.coords ?? Photo.Coords(lat: 0, lng: 0)
        return CLLocationCoordinate2D(latitude: coords.lat, longitude: coords.lng)
    }

    /// 枠は全部が入る範囲（`SavedSpotsMap.frame`）。点が無ければ地図の既定のまま。
    ///
    /// 🔴 **ピンの集まりが変わったときだけ**決め直す。開いた画面から戻るたびに決め直すと、
    /// 利用者が寄せた・動かした地図が全体の枠へ戻った（レビュー）。行は積んだときの写しなので、
    /// ふだんは初回の1度だけ。行が差し替わった（索引が後から届いた）ときは決め直す
    private func frameIfNeeded() {
        let keys = split.pinned.map(\.key)
        guard framedKeys != keys else { return }
        framedKeys = keys
        guard let frame = SavedSpotsMap.frame(for: split.pinned.compactMap(\.coords)) else { return }
        camera = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: frame.latitude, longitude: frame.longitude),
            span: MKCoordinateSpan(latitudeDelta: frame.latitudeSpan,
                                   longitudeDelta: frame.longitudeSpan)
        ))
    }

    // MARK: - 下の札（案7）

    /// 地図の下の札（案7の模型: シートの地 surface-2・上の角 24・左右 16）。
    /// 押す前は一行の案内、押したらその場所（写真 56・名前は明朝 17 で2行まで・「開く ›」）。
    /// 選んでいれば下に主ボタン。座標の無い場所があれば一番下に一覧への行
    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            if let item = focusedItem {
                focusedRow(item).viewTypeBoundary()
                if selection.count >= 2 {
                    orderRow.viewTypeBoundary()
                }
            } else {
                HStack(spacing: JPSpace.s) {
                    Image(systemName: "calendar")
                        .font(.system(size: 20))
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityHidden(true)
                    Text(L("ピンを押すと、旅行プランに選べます", "Tap a pin to choose it for a trip"))
                        .font(.subheadline)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 56, alignment: .leading)
                .accessibilityIdentifier("savedMap.hint")
            }
            if let createError {
                Text(createError)
                    .font(.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("savedMap.createError")
            }
            if !selection.isEmpty {
                createButton.viewTypeBoundary()
            }
            if !split.unplaced.isEmpty {
                unplacedLink.viewTypeBoundary()
            }
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.m)
        .padding(.bottom, JPSpace.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 地は下のタブの裏まで敷く（札とタブの間に地図を覗かせない）。上の縁は白 8% の線（案7の模型）
        .background {
            UnevenRoundedRectangle(topLeadingRadius: JPRadius.xl, topTrailingRadius: JPRadius.xl)
                .fill(WebTheme.sheet)
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: JPRadius.xl, topTrailingRadius: JPRadius.xl)
                        .stroke(WebTheme.hairline, lineWidth: JPStroke.hairline)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// 押した場所の行（写真・名前・距離と地域・「開く ›」）。選べない場所は一行の断り
    private func focusedRow(_ item: SavedSpotsMap.Item) -> some View {
        let inPlans = SavedSpotsTrip.plans(containing: item, in: membership)
        let planPhrase = SavedSpotsTrip.membershipPhrase(inPlans)
        let detail = planPhrase ?? item.subtitle
        return VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.s) {
                Group {
                    if let url = item.imageURL {
                        SpotThumbImage(url: url, fallbackURL: item.imageFallbackURL)
                    } else {
                        // 写真の無い場所はピンと同じカメラの印（空の枠にしない）
                        Image(systemName: "camera.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(WebTheme.text3)
                    }
                }
                .frame(width: Self.cardPhotoSize, height: Self.cardPhotoSize)
                .background(WebTheme.surface3)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: JPSpace.xxs) {
                    Text(item.name)
                        .font(JPFont.rowTitle)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    // プランの名前が途中で切れないように、プランに入っている回だけ2行に
                    SpotDistanceLine(distance: SavedSpotsNearest.distance(to: item, from: origin?.coords),
                                     stacks: planPhrase != nil) {
                        if let detail {
                            Text(detail)
                                .foregroundStyle(WebTheme.text3)
                                .lineLimit(1)
                        }
                    }
                    .font(.footnote)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                if item.canOpen {
                    Button { open(item) } label: {
                        // 線の小ボタン（板の副ボタン 44・白 14% の縁）
                        HStack(spacing: JPSpace.xxs) {
                            Text(L("開く", "Open"))
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .jpOutlineButton(.regular)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("「\(item.name)」を開く", "Open \(item.name)"))
                    .accessibilityIdentifier("savedMap.open")
                }
            }
            if !SavedSpotsTrip.canSelect(item) {
                Text(L("旅行プランには入れられない場所です", "This place can't be added to a trip"))
                    .font(.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
        // 入れ物にしてから目印を付ける（付けたままだと中の「開く」の目印まで上書きされる・Mac run 2364）
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("savedMap.card")
    }

    /// 選んだ場所の並び（「1. 伏見稲荷大社、2. 建長寺」・1行）。押すと選んだ順に札を替える（2026-12-11 確かめ役の指摘:
    /// 札は最後に押した場所だけで、何をどの順に選んだかが地図の番号を探さないと分からなかった）
    private var orderRow: some View {
        Button {
            focused = SavedSpotsTrip.nextFocus(after: focused, in: selection)
        } label: {
            HStack(spacing: JPSpace.xxs) {
                Text(SavedSpotsTrip.orderLine(selectedItems))
                    .font(.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("選んだ場所の並び: ", "Selected places: ") + SavedSpotsTrip.orderLine(selectedItems))
        .accessibilityHint(L("押すと次の場所のカードを出します", "Double-tap to show the next place"))
        .accessibilityIdentifier("savedMap.order")
    }

    /// 札の写真の大きさ（案7の模型の 56・行の写真の角は板の 10）
    nonisolated static let cardPhotoSize: CGFloat = 56

    /// 座標の無い場所の一覧へ（札の一番下・押すとシート）
    private var unplacedLink: some View {
        Button { showUnplaced = true } label: {
            HStack(spacing: JPSpace.xxs) {
                Text(L("地図に置けない場所 \(split.unplaced.count)か所",
                       "\(split.unplaced.count) not on the map"))
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .font(.footnote)
            .foregroundStyle(WebTheme.text3)
            .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("savedMap.unplacedLink")
    }

    // MARK: - 旅行プランを作る

    /// 作っている最中か（この画面の印か、プランの書き込み中）。ピン・主ボタンを止める
    private var isBusy: Bool { creating || plans.busy != nil }
    private var canCreate: Bool { !selection.isEmpty && !isBusy }

    /// **写真の無い画面の主ボタン1つ＝真鍮の塗り＋墨の字**（デザインシステム・CLAUDE.md）。
    /// 形は板 WishlistTab「この3か所で旅行プランを作る」（高さは板 Components の主ボタン 50・角は丸）
    private var createButton: some View {
        Button { create() } label: {
            HStack(spacing: 8) {
                if isBusy { ProgressView().tint(WebTheme.accentText) }
                Text(SavedSpotsTrip.createLabel(count: selection.count))
                    .font(.body.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(WebTheme.accentText)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: JPHeight.primaryButton)
            .background(WebTheme.accentFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canCreate)
        .opacity(canCreate ? 1 : 0.5)
        .accessibilityHint(L("日付を入れると、日ごとに並べた下書きができます",
                             "Set dates and get a day-by-day draft."))
        .accessibilityIdentifier("savedMap.createTrip")
    }

    /// 作る流れの日付の段へ（題と日程は下書きで決め、保存は作る流れが1回で送る）
    private func create() {
        guard canCreate, !SavedSpotsTrip.draftPlaces(selectedItems).isEmpty else { return }
        createError = nil
        pendingPlanId = nil
        asksToCreate = true
    }

    // MARK: - 座標の無いもの

    /// - Parameter onOpen: 行を押したとき（地図の画面と、札の下から開くシートで積む先が違う）
    private func unplacedList(onOpen: @escaping (SavedSpotsMap.Item) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("場所が分からないため、地図には出していません。",
                   "These don't have a known location, so they aren't on the map."))
                .font(.caption)
                .foregroundStyle(WebTheme.faint)
                .padding(.bottom, 6)
            ForEach(split.unplaced) { item in
                if item.canOpen {
                    Button { onOpen(item) } label: { unplacedRow(item).viewTypeBoundary() }
                        .buttonStyle(.plain)
                        .accessibilityHint(SavedSpotsMap.openHint(item))
                } else {
                    unplacedRow(item).viewTypeBoundary()
                }
            }
        }
        .padding(.horizontal, 16)
    }

    private func unplacedRow(_ item: SavedSpotsMap.Item) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(2)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(WebTheme.muted2)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if item.canOpen {
                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundStyle(WebTheme.faint)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(SavedSpotsMap.spokenLabel(item))
        .accessibilityIdentifier("savedMap.unplaced")
    }

    // MARK: - 0件

    /// 板 WishlistTab の B1（空）と同じ言い方。行は積んだときの写しなので、開いている間に
    /// 外してもここへは変わらない。一覧が空なら「地図で見る」は出ないので、ふだんは来ない
    /// （空の写しで積まれたときの守り）
    private var emptyArea: some View {
        VStack(spacing: 4) {
            EmptyState(icon: nil, message: L("行きたい場所はまだありません。観光スポットで「行きたい」を押すと、ここの地図に並びます。",
                                  "No places yet. Tap “Want to go” on a photo spot to see it on this map."))
            FindSpotsButton()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    // MARK: - 開く先

    private func open(_ item: SavedSpotsMap.Item) {
        guard item.canOpen else { return }
        openedItem = item
        opened = item.key
    }

    /// 開く先（マップの札のシートと同じ `SavedSpotDestination`）
    private func destination(for key: String) -> some View {
        SavedSpotDestination(item: openedItem?.key == key ? openedItem
                                 : split.pinned.first { $0.key == key } ?? split.unplaced.first { $0.key == key },
                             officialSpots: officialSpots, photos: photos, photosKnown: photosKnown)
    }
}

/// 「行きたい場所」が0件のときの出口（板 WishlistTab の B1「撮影スポットを探す」）。
/// 撮影スポットを名前・近い順で探せるのは地図のタブ（`OfficialPins` の注記——検索の画面には節を足さない）。
/// **写真の無い画面の主ボタン1つ＝真鍮の塗り＋墨の字**（デザインシステム・CLAUDE.md）
struct FindSpotsButton: View {
    /// 会話の「＋」の空の画面（`DMAttachTray`）も同じ言葉
    static var title: String { L("観光スポットを探す", "Find photo spots") }
    static let identifier = "wishlist.findSpots"
    static var hint: String { L("マップのタブを開きます", "Opens the Map tab") }

    var body: some View {
        Button {
            TabRouter.shared.openMap()
        } label: {
            Text(Self.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WebTheme.accentText)
                .padding(.horizontal, 24)
                // v2 Components 01: 主ボタンの高さは 50（写真の無い画面なので真鍮の塗り＋墨）
                .frame(minHeight: JPHeight.primaryButton)
                .background(WebTheme.accentFill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Self.hint)
        .accessibilityIdentifier(Self.identifier)
    }
}

/// 「行きたい場所」の地図のピン。選んでいないときは撮影スポットと同じ印（`SpotMapMarker`）。
///
///     選択中  accent-deep の丸 44pt・白 3pt の縁・黒 1pt の輪・白の**選んだ順の番号**（案7・2026-12-11。前は白のチェック）。
///             **色だけで状態を言わない**（デザインシステム「選択は必ず形も変える」）——丸の形と数字
///     プラン  右上に白い丸 18pt・墨のスーツケース・黒 2pt の縁。地図の上（黒地ではない）なので白。
///             真鍮の小さな丸は未読・件数の合図と紛れる
///
/// 押せる範囲と読み上げは呼ぶ側のボタンが付ける（ここは絵だけ）
struct SavedSpotPin: View {
    let photoURL: URL?
    /// 読めなかったときに一度だけ切り替える先（`SpotMapMarker.fallbackURL`）
    var fallbackURL: URL? = nil
    /// 選んだ順の番号（1 から）。選んでいなければ nil
    let number: Int?
    let inPlan: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let number {
                Text("\(number)")
                    .font(JPFont.mono(15, medium: true))
                    .foregroundStyle(Color.white)
                    .frame(width: 44, height: 44)
                    .background(WebTheme.accentDeep, in: Circle())
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 3))
                    .overlay(Circle().stroke(Color.black, lineWidth: 1))
                    .shadow(color: .black.opacity(0.65), radius: 10, y: 8)
                    .accessibilityHidden(true)
            } else {
                SpotMapMarker(photoURL: photoURL, fallbackURL: fallbackURL)
                    .frame(width: 44, height: 44)
            }
            if inPlan {
                Image(systemName: "suitcase.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(WebTheme.accentText)
                    .frame(width: 18, height: 18)
                    .background(Color.white, in: Circle())
                    .overlay(Circle().strokeBorder(Color.black, lineWidth: 2))
                    .offset(x: 4, y: -4)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: 44, height: 44)
    }
}

extension SavedSpotsMapView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SavedSpotsMapView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("unplacedSheet", D.type { (v: V) in v.unplacedSheet }),
            ("bandedContent", D.type { (v: V) in v.bandedContent }),
            ("content", D.type { (v: V) in v.content }),
            ("map", D.type { (v: V) in v.map }),
            ("pin", D.type { (v: V, a: SavedSpotsMap.Item) in v.pin(a) }),
            ("bottomCard", D.type { (v: V) in v.bottomCard }),
            ("focusedRow", D.type { (v: V, a: SavedSpotsMap.Item) in v.focusedRow(a) }),
            ("orderRow", D.type { (v: V) in v.orderRow }),
            ("unplacedLink", D.type { (v: V) in v.unplacedLink }),
            ("createButton", D.type { (v: V) in v.createButton }),
            ("unplacedList", D.type { (v: V, a: @escaping (SavedSpotsMap.Item) -> Void) in v.unplacedList(onOpen: a) }),
            ("unplacedRow", D.type { (v: V, a: SavedSpotsMap.Item) in v.unplacedRow(a) }),
            ("emptyArea", D.type { (v: V) in v.emptyArea }),
            ("destination", D.type { (v: V, a: String) in v.destination(for: a) }),
        ]
    }
}
