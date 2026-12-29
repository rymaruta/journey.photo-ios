import SwiftUI
import UIKit
import Photos

/// 「旅の写真からまとめて」の流れ（投稿の選択の3つ目の行から全画面で開く）。
///
/// 写真へのアクセスの説明 → 見つかった旅の一覧 → 旅の写真を日ごとに選ぶ → 投稿画面。
/// **投稿画面はこの流れが閉じきってから呼び手（`RootView`）が開く**——ふだんの投稿と
/// 同じシートで開けば、閉じたあとのマイページの読み直し（`postSheetClosed`）や
/// 書きかけの確認がそのまま効く。
struct LibraryTripFlowView: View {

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model: LibraryTripModel

    /// 開いたらすぐ選ぶ画面へ進む旅（端末の写真の一冊から来たとき・`DeviceTrips.matching`）
    let opening: LibraryTrip?
    /// 選んだ写真を整えたもの（読めたぶん・旅の並び）。渡してから閉じる
    let onDone: ([ImagePreparer.Prepared], LibraryTrip) -> Void
    /// 旅が見つからなかったときの「1枚ずつ投稿する」。呼び手に知らせてから閉じる（投稿の画面は閉じきってから
    /// 呼び手が開く・2026-11-12）。無ければその一手を出さない
    let onPostSingly: (() -> Void)?

    /// - Parameter preloaded: 棚が読んだ写真の要約（`DeviceTripShelfStore.shots`）。渡せばライブラリを読み直さない
    init(opening: LibraryTrip? = nil, preloaded: [LibraryShot]? = nil,
         onPostSingly: (() -> Void)? = nil,
         onDone: @escaping ([ImagePreparer.Prepared], LibraryTrip) -> Void) {
        self.opening = opening
        self.onDone = onDone
        self.onPostSingly = onPostSingly
        _model = StateObject(wrappedValue: LibraryTripModel(preloaded: preloaded))
    }

    var body: some View {
        NavigationStack {
            Group {
                if PhotoLibrary.canRead(model.status) {
                    LibraryTripListView(model: model, opening: opening, onDone: { photos, trip in
                        // **渡してから閉じる。** 呼び手は「流れが開いている間だけ受ける」
                        // （`TripImportHandoff.received`）。投稿画面は閉じきってから呼び手が開く
                        onDone(photos, trip)
                        dismiss()
                    }, onPostSingly: onPostSingly.map { post in
                        {
                            post()
                            dismiss()
                        }
                    })
                } else {
                    // 2026-11-25 判断（審査 5.1.1(iv) の差し戻し・札 #604）: まだ聞いていなければ、**開いたらすぐ iOS の
                    // 許可の画面を出す**。前は自前の説明に「写真へのアクセスを許可」と「あとで」を置き、審査で
                    // 「進むボタンを『許可』と呼ばない・あとで閉じて先送りさせない」と差し戻された。説明の文は
                    // iOS の確認の後ろに残す（何に使うかは読める）。断られたら「設定を開く」だけを出す
                    LibraryTripIntroView(status: model.status)
                        .task {
                            if PhotoAccessAsk.asksOnAppear(model.status) { await model.requestAccess() }
                        }
                }
            }
            // 設定アプリで許可して戻ってきたら見直す
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { model.refreshStatus() }
            }
            .toolbar {
                // 閉じるはほかのシートと同じ左上の「閉じる」（2026-11-13 owner 承認・#187。前は × の印）
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
            }
        }
    }
}

/// 流れ全体で持つもの（許可・見つけた旅・投稿済みの日・引いた地名）
@MainActor
final class LibraryTripModel: ObservableObject {

    @Published private(set) var status: PHAuthorizationStatus = PhotoLibrary.status
    @Published private(set) var trips: [LibraryTrip] = []
    /// 読んでいる最中（輪を出す）
    @Published private(set) var isLoading = false
    /// 一度読み終えた（0件の言葉を出してよい）
    @Published private(set) var loaded = false
    /// 自分の投稿の撮影日（`YYYY-MM-DD`）と撮影地（`LibraryTrips.postedDays` の突き合わせ）
    @Published private(set) var posted: [LibraryTrips.PostedShot] = []
    /// 旅の表紙の寸法（鍵は写真の id）。先頭の大きな写真を切らずに出すため、一覧を出す前にまとめて引く（あとから高さを変えない）
    @Published private(set) var coverSizes: [String: TripBookReading.PixelSize] = [:]
    /// 引いた地名。鍵は `LibraryTrips.lookupKey`。**流れをまたいで控える**（`knownNames`）
    @Published private(set) var names: [String: String] = [:]
    /// 選び足しの画面を出している（二度押しで画面が重ならないように）
    @Published private(set) var isPickingMore = false

    /// 引けた地名（流れをまたいで使う）
    private static var knownNames: [String: String] = [:]
    /// 地名と一緒に分かった土地の時間帯（鍵は `LibraryTrips.lookupKey`）。旅の日を
    /// 撮った土地の暦で切り直すのに使う（`LibraryTrips.applyingZones`）。流れをまたいで控える
    private static var knownZones: [String: TimeZone] = [:]
    /// 引けなかった座標と、その時刻。**`LibraryTrips.nameRetryAfter` の間は引き直さない**
    /// （断られた直後に開き直すたびに Apple の地図へ問い合わせない）。流れをまたいで控える
    private static var failedAt: [String: Date] = [:]

    /// 地名の控えを消す（サインアウト・退会。`AuthStore.settleSignedOut`）
    static func forgetPlaceNames() {
        knownNames = [:]
        knownZones = [:]
        failedAt = [:]
    }

    /// 端末の一冊が**もう引いた**地名と時間帯を、この流れの控えに写す。
    ///
    /// 🔴 **写さないと、同じ場所を Apple の地図にもう一度聞く**（2026-10-17）。棚は一冊につき1回と
    /// 約束しているのに、「この旅の写真を投稿する」が流れの側で知らないので聞き直し、答えが返るまで
    /// 日の切り方が目安のまま残る。時間帯が分かっているときだけ写す——地名だけ覚えると、
    /// この流れは「もう知っている」と見なして時間帯を引きに行かなくなる。
    /// 流れが先に覚えていた分は上書きしない
    func adoptDevicePlace(of trip: LibraryTrip, names shelfNames: [String: String], zones: [String: String]) {
        guard let center = trip.center else { return }
        let key = LibraryTrips.lookupKey(center)
        guard Self.knownZones[key] == nil, let id = zones[trip.id], let zone = TimeZone(identifier: id) else { return }
        Self.knownZones[key] = zone
        if Self.knownNames[key] == nil {
            let name = shelfNames[trip.id]?.trimmingCharacters(in: .whitespaces) ?? ""
            if !name.isEmpty { Self.knownNames[key] = name }
        }
        if let name = Self.knownNames[key] { names[key] = name }
    }

    /// 棚が読んだ写真の要約（最初の1回だけ使う。選び足しの後は読み直す）
    private var preloaded: [LibraryShot]?

    init(preloaded: [LibraryShot]? = nil) {
        names = Self.knownNames
        self.preloaded = preloaded.flatMap { $0.isEmpty ? nil : $0 }
    }

    func requestAccess() async {
        status = await PhotoLibrary.requestAccess()
        // 許したら、マイページの端末の写真の一冊も後ろで読み始める（2026-10-16）
        DeviceTripShelfStore.shared.startIfAllowed()
    }

    /// 設定アプリから戻ったときに見直す
    func refreshStatus() {
        status = PhotoLibrary.status
    }

    /// ライブラリを読んで旅を探す。**一度だけ**（一覧へ戻るたびに読み直さない）
    // 自分の投稿は旅を探すのと並べて読む（`async let`・別の仕事）ので @Sendable（2026-11-25 Swift 6）
    func load(myPhotos: @escaping @Sendable () async -> [Photo]) async {
        guard !loaded, !isLoading, PhotoLibrary.canRead(status) else { return }
        isLoading = true
        async let posted = myPhotos()
        let found = await Self.findTrips(preloaded)
        coverSizes = await Self.coverSizes(of: found)
        trips = found
        preloaded = nil
        self.posted = LibraryTrips.postedShots(of: await posted)
        isLoading = false
        loaded = true
    }

    /// 一部だけ許可した人が写真を選び足したあと、探し直す（投稿済みの日はそのまま）
    func addMorePhotos() async {
        // **印を立ててから出す**（二度押しで選び足しの画面が重なっていた）
        guard !isLoading, !isPickingMore else { return }
        isPickingMore = true
        let presented = await PhotoLibrary.presentLimitedPicker()
        isPickingMore = false
        // 出せなかったら何もしない（黙って探し直さない）
        guard presented else { return }
        isLoading = true
        let found = await Self.findTrips()
        coverSizes = await Self.coverSizes(of: found)
        trips = found
        isLoading = false
    }

    private static func coverSizes(of trips: [LibraryTrip]) async -> [String: TripBookReading.PixelSize] {
        await PhotoLibrary.sizes(for: trips.compactMap { $0.cover?.id })
    }

    private static func findTrips(_ preloaded: [LibraryShot]? = nil) async -> [LibraryTrip] {
        let shots: [LibraryShot]
        if let preloaded { shots = preloaded } else { shots = await PhotoLibrary.shots() }
        // 探すのも画面の処理の外で（数万枚を升に分ける）
        let found = await Task.detached(priority: .userInitiated) { LibraryTrips.find(shots) }.value
        // 前に引いて分かった土地の時間帯で日を切り直す（分からない旅は経度の目安のまま）
        return LibraryTrips.applyingZones(found, zones: knownZones)
    }

    /// 地名（無い・まだ引いていなければ nil）
    func name(for coords: Photo.Coords?) -> String? {
        guard let coords else { return nil }
        return names[LibraryTrips.lookupKey(coords)]
    }

    /// 撮った土地の時間帯（端末の一冊から写したもの・この流れで引いたもの）。無ければ nil
    func zone(for coords: Photo.Coords?) -> TimeZone? {
        guard let coords else { return nil }
        return Self.knownZones[LibraryTrips.lookupKey(coords)]
    }

    /// 地名を**1つずつ順に**引く（Apple の地名引きは短い間に何度も呼ぶと断られる）。
    /// 引けなかった座標は、時刻を控えて `LibraryTrips.nameRetryAfter` の間は引き直さない
    func resolveNames(_ points: [Photo.Coords?]) async {
        var tried: Set<String> = []
        for case let coords? in points {
            let key = LibraryTrips.lookupKey(coords)
            guard names[key] == nil, tried.insert(key).inserted,
                  LibraryTrips.shouldLookUpName(failedAt: Self.failedAt[key], now: Date()) else { continue }
            if Task.isCancelled { return }
            let place = await PhotoLibrary.place(near: coords)
            if let zone = place.timeZone {
                Self.knownZones[key] = zone
                // 撮った土地の時間帯が分かった: その旅の日を切り直す（2026-10-07 判断）。
                // **分かっている時間帯を全部渡す**——旅の代表点の時間帯が日の代表点より先
                trips = LibraryTrips.applyingZones(trips, zones: Self.knownZones)
            }
            if let name = place.name {
                names[key] = name
                Self.knownNames[key] = name
                Self.failedAt[key] = nil
            } else {
                Self.failedAt[key] = Date()
            }
        }
    }
}

/// 写真へのアクセスの説明（許可がまだ決まっていない・断られたとき）。
/// **写真の無い画面**なので主ボタンは真鍮の塗りに墨。
///
/// 2026-11-12 判断（案「投稿まわりのデザイン」04）: 上に真鍮の眉「端末の写真から」、説明の3点は 15 の text-2。
/// 断られたときは、何が起きているかを危険の色の一言（13・丸に！）で言う（灰の注記にしない）
struct LibraryTripIntroView: View {

    @Environment(\.openURL) private var openURL

    let status: PHAuthorizationStatus

    private var refused: Bool { status == .denied || status == .restricted }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(eyebrow: L("端末の写真から", "From your photos"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                Text(L("撮りためた旅を、まとめて残す", "Keep the trips you've shot, all at once"))
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                // 2026-12-10 判断（長い説明の移し先）: 棚の札と同じ3点（`DeviceTripText`）を使い、細かい点はポリシーへ
                VStack(alignment: .leading, spacing: 18) {
                    point("iphone", DeviceTripText.introPrivacy)
                    point("location", DeviceTripText.introPlaceNames)
                    point("photo.on.rectangle", DeviceTripText.introLimited)
                }
                MoreInfoLink(DeviceTripText.introMoreInfo)
                if refused {
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Image(systemName: "exclamationmark.circle")
                            .accessibilityHidden(true)
                        Text(L("写真へのアクセスが許可されていません。設定アプリの「写真」で許可できます。",
                               "Photo access is off. You can allow it under Photos in the Settings app."))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("libraryTrips.refused")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 断られたあとだけ、設定のアプリへの案内を出す（審査 5.1.1(iv) でも認められている形）。
        // まだ聞いていない間はボタンを置かない（開いたらすぐ iOS の確認が出る・`PhotoAccessAsk`）
        .safeAreaInset(edge: .bottom) {
            if refused {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text(L("設定を開く", "Open Settings"))
                        .jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("libraryTrips.openSettings")
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .webScreen()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func point(_ systemImage: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 18))
                // 真鍮は眉ラベルとオンだけ（板）。印は白
                .foregroundStyle(WebTheme.foreground)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 写真の許可をいつ尋ねるか（2026-11-25・審査 5.1.1(iv) の差し戻し・札 #604）。
///
/// 自前の説明の画面に「許可」「あとで」を置かない。**まだ聞いていなければ、画面が開いたらすぐ iOS の確認を出す**。
/// 一度決まった（許した・一部だけ・断った）ら、もう尋ねない（断られたら設定のアプリへの案内だけ）
enum PhotoAccessAsk {
    static func asksOnAppear(_ status: PHAuthorizationStatus) -> Bool { status == .notDetermined }
}
