import SwiftUI

/// 撮影地を候補から選ぶ。
///
/// **地名をタグに書かせない。** 実データではタグ4種が撮影地の語と同じで、
/// 撮影地欄へ移すと `/location/*` の集約ページが厚くなる（＝検索に出る面が
/// 増える）。打った文字から候補を出して、選ばせる方へ寄せる。
///
/// 候補には座標が付いてくる（サーバー側で約1kmに丸め済み）。地名を選ぶと
/// 座標も一緒に入るので、地図にも載る。
struct PlaceSearchField: View {

    @Binding var location: String
    @Binding var coords: Photo.Coords?
    /// 写真の位置（あれば）。**近くの撮影スポットを先に出すためだけ**に使い、送らない
    var near: Photo.Coords? = nil
    /// 撮影スポットの候補を出すか。**投稿画面だけ**。
    ///
    /// 🔴 写真の編集画面では出さない。開いた写真の座標は、撮った位置（EXIF）と地名から引いた
    /// おおよその座標（サーバーの `geoApprox`）の区別が付かず（`Photo` は読んでいない）、
    /// スポットを選ぶと名前と座標が食い違うか、ピンが消えた
    var offersSpots = false
    /// 台帳の撮影スポットの候補を選んだときのスポット（投稿画面だけ・2026-10-14）。保存で `spotId` を付ける。
    /// **選んだ名前から書き換えたら外す**（`UploadSpotTarget.keepsPicked`）。nil の画面（写真の編集）は持たない
    var pickedSpot: Binding<UploadSpotTarget?>? = nil
    /// 「写真の近くの場所」のチップで選んだ場所（投稿画面だけ・`PendingPhoto.pickedNearby`）
    var pickedNearby: Binding<NearbyPlace?>? = nil
    /// 欄に枠を付けるか（投稿画面）。**タイトル・説明と同じ枠**（`jpFieldBox`）にして、押せる欄だと分かるようにする
    /// （2026-10-21・撮影地の欄だけ枠が無く、地の上の灰の字に見えた・run 609 の 42・43）。
    /// 写真の編集も付ける（2026-11-14・前回の点検の残り。板 EditPhoto の撮影地も枠の欄）
    var boxed = false
    /// 枠付きの欄の UI テストの名前（投稿画面は `upload.place`。ストーリーの撮影地は `story.place.field`）
    var fieldIdentifier = "upload.place"
    /// 開いたらすぐ打てるようにする（ストーリーの撮影地のシート・2026-11-14 判断）。投稿画面は欄が並ぶので当てない
    var autoFocus = false
    /// 候補を選んだ（撮影スポット・地名のどちらも）。選んだ名前を渡す。ストーリーの撮影地は**押したら決めて閉じる**
    /// （2026-11-14 判断: 前は字を最後まで打って「決める」を押していた）。nil の画面（投稿・写真の編集）は欄に入れるだけ
    var onPick: ((String) -> Void)? = nil
    /// 欄の外の候補のチップで選んだもの（投稿を書く画面・2026-11-16 判断 A11・`UploadPlaceStatus.Chip`）。
    /// 入ったら欄の候補と**同じ道**で入れて（`pick(spot:)`・`pick(name:)`）、nil に戻す。
    /// 欄の外で `location` だけ書き換えると、選んだ地名の印（`pickedLabel`）が無いので座標を捨てる
    var externalPick: Binding<UploadPlaceStatus.Chip?>? = nil
    /// 増えたら欄に字を打てるようにする（「変える」・2026-11-16 判断 A11）
    var focusRequests = 0
    /// 欄の下に、打った字に合う写真の候補の札が出ているか（投稿画面・2026-12-26）。出ている間は、この欄の候補を重ねない。
    /// 合う札が無くなれば、今までの地名の検索に戻る
    var showsCards = false

    @EnvironmentObject private var environment: AppEnvironment
    @State private var suggestions: [DiscoveryService.Place] = []
    /// 撮影スポットの候補（`PlaceSpotSuggestions`）。**地名検索より先に**出す
    @State private var spotSuggestions: [OfficialSpot] = []
    /// 撮影スポットの索引。欄に入ったときに1回読む（控えがあれば通信しない）。取れなければ出さないだけ
    @State private var spotIndex: [OfficialSpot]?
    /// 撮影スポットの別名（slug → 別名）。取れなければ空（名前と読みだけで当てる）
    @State private var spotAliases: [String: [String]] = [:]
    @State private var searchTask: Task<Void, Never>?
    @State private var isSearching = false
    /// 地名の候補を引けなかった語（候補が0件とは分けて言う・2026-12-12）。nil なら失敗していない
    @State private var failedQuery: String?
    /// **打っている人がいるときだけ候補を出す。**
    /// 撮影地は写真の座標から自動でも入る（`UploadViewModel.fillPlaceName`）。
    /// 入った瞬間に `.onChange` が走ると、頼んでいない検索が飛び、
    /// **勝手に候補が開く**（選んだ覚えのない地名が並ぶ）
    @FocusState private var focused: Bool
    /// 候補から選んだときの地名。**手で直されたら座標を捨てるため**に覚える。
    ///
    /// 覚えていないと、「パリ」を選んでから文字を「ロンドン」に直した回に
    /// **パリの座標がロンドンとして保存される**。しかもサーバーは
    /// 明示的な座標を「正確」と見て `geoApprox` を外すので
    /// （`photoUpdate.ts`）、間違った場所に確定で刺さる。
    @State private var pickedLabel: String?

    var body: some View {
        Group {
            placeField
                .focused($focused)
                .onChange(of: location) { _, value in schedule(value) }
                .onChange(of: focused) { _, isFocused in
                    guard isFocused else {
                        spotSuggestions = []
                        return
                    }
                    Task { await loadSpotsAndSuggest() }
                }
                .onAppear { if autoFocus { focused = true } }
                .onChange(of: focusRequests) { _, _ in focused = true }
                .onChange(of: externalPick?.wrappedValue) { _, chip in
                    guard let chip else { return }
                    externalPick?.wrappedValue = nil
                    switch chip {
                    case .spot(let spot): pick(spot: spot)
                    case .nearby(let place): pick(nearby: place)
                    case .recent(let name): pick(name: name)
                    }
                }

            // 撮影スポット（公開済み）の候補。名前と座標を入れ、投稿画面では紐付け（`pickedSpot`）も入れる
            ForEach(showsCards ? [] : spotSuggestions) { spot in
                Button {
                    pick(spot: spot)
                } label: {
                    // 当たりは地名の候補（下）と同じ形（`PlaceSuggestionRow`）
                    Label(spot.regionLabel.map { "\(spot.name)\u{2002}\($0)" } ?? spot.name,
                          systemImage: "mappin.and.ellipse")
                        .font(.caption)
                        .modifier(PlaceSuggestionRow())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L("観光スポット \(spot.name)\(spot.regionLabel.map { "、" + $0 } ?? "")",
                                      "Photo spot \(spot.name)\(spot.regionLabel.map { ", " + $0 } ?? "")"))
            }

            ForEach(showsCards ? [] : suggestions) { place in
                Button {
                    // **`location` より先に覚える。** あとにすると
                    // `.onChange(of: location)` が「選んだ地名ではない」と
                    // 読んで、選んだそばから座標を捨てることがある
                    pickedLabel = place.label
                    // 地名を選び直したら撮影スポットの紐付けは外す
                    pickedSpot?.wrappedValue = nil
                    coords = place.coords
                    location = place.label
                    suggestions = []
                    spotSuggestions = []
                    onPick?(place.label)
                } label: {
                    // **当たりを行の幅いっぱい・縦 44pt に**（`PlaceSuggestionRow`）
                    Label(place.label, systemImage: "mappin.circle")
                        .font(.caption)
                        .modifier(PlaceSuggestionRow())
                }
                .buttonStyle(.borderless)
            }
            // 地名の候補の出どころ（2026-11-26・審査 5.2）。候補はサーバーが OpenStreetMap（Nominatim）から引いている
            if !suggestions.isEmpty, !showsCards {
                Text(PlaceSearchCredit.text)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityIdentifier("place.osmCredit")
            }

            if showsCards {
                EmptyView()
            } else if isSearching {
                Text(L("探しています…", "Searching…")).font(.caption).foregroundStyle(WebTheme.text3)
            } else if let failedQuery {
                HStack(spacing: JPSpace.xs) {
                    Text(L("地名の候補を読み込めませんでした", "Couldn\u{2019}t load place suggestions"))
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RetryButton(compact: true) {
                        searchTask?.cancel()
                        searchTask = Task { await searchPlaces(failedQuery) }
                    }
                }
                .accessibilityIdentifier("place.searchFailed")
            }
        }
    }

    /// 撮影スポットを選ぶ（欄の候補・欄の外のチップのどちらも）
    private func pick(spot: OfficialSpot) {
        pickedLabel = spot.name
        // 🔴 **位置のある写真は、写真の座標のまま。** スポットの座標（約1kmに丸めた値・
        // 3km 先のこともある）で撮った位置を置き換えて「正確」として送っていた。
        // スポットの座標を使うのは位置の無い写真だけ（`UploadViewModel.append` と同じ決まり）
        // 位置のある写真では**前に選んだ地名の座標も捨てる**（残すと名前はスポット、
        // 座標は前の地名のまま「正確」として送られた）。近いスポットは写真の座標そのもの・
        // 遠いスポットはスポットの座標（2026-10-07・`coordsAfterPicking`）
        coords = PlaceSpotSuggestions.coordsAfterPicking(spot, photoPosition: near)
        // 紐付けも入れる（**`location` より先に**——あとにすると `schedule` が書き換えと読んで外す）
        pickedSpot?.wrappedValue = UploadSpotTarget(spot)
        location = spot.name
        spotSuggestions = []
        suggestions = []
        onPick?(spot.name)
    }

    /// 写真の近くの場所を選ぶ（欄の外のチップ・2026-12-14・`PhotoPlaceHints`）。座標は観光スポットと同じ決まり
    /// （写真から近ければ写真の座標のまま、遠ければその場所の約1kmに丸めた座標）。観光スポットの紐付けは外す
    private func pick(nearby place: NearbyPlace) {
        pickedLabel = place.name
        coords = PlaceCoordsRule.coordsForPickedSpot(place.coordsToSend, photo: near)
        pickedSpot?.wrappedValue = nil
        pickedNearby?.wrappedValue = place
        location = place.name
        spotSuggestions = []
        suggestions = []
        onPick?(place.name)
    }

    /// 最近使った撮影地を選ぶ（欄の外のチップ・2026-11-16 判断 A11）。名前だけ（座標は持たない——前に選んだ場所の
    /// 座標を、別の写真に「正確」として付けない。書いた地名と同じ扱いで、サーバーが地名からおおよその位置を引く）
    private func pick(name: String) {
        pickedLabel = name
        coords = nil
        pickedSpot?.wrappedValue = nil
        location = name
        spotSuggestions = []
        suggestions = []
        onPick?(name)
    }

    /// 撮影地を打つ欄。投稿画面（`boxed`）はタイトル・説明と同じ枠に入れる
    @ViewBuilder
    private var placeField: some View {
        let field = JPTextField(L("撮影地（例: 高屋神社、香川）", "Place (e.g. Takaya Shrine, Kagawa)"), text: $location)
        if boxed {
            field
                .font(.subheadline)
                .accessibilityLabel(L("撮影地", "Place"))
                // UI テストが名指しで打つ（`CriticalFlowTests`・2026-10-22）
                .accessibilityIdentifier(fieldIdentifier)
                .jpFieldBox()
        } else {
            field
        }
    }

    /// **打つたびに投げない。** 最後の打鍵から少し待つ（検索と同じ間合い）。
    private func schedule(_ value: String) {
        searchTask?.cancel()
        // **選んだ地名から離れたら座標を捨てる。** 残すと、別の地名に
        // 前の座標が付いたまま保存される（しかも「正確」として扱われる）
        if !PlacePick.keepsCoords(typed: value, pickedLabel: pickedLabel) {
            pickedLabel = nil
            coords = nil
        }
        // **選んだ撮影スポットの名前から書き換えたら紐付けを外す**（2026-10-14）
        if let pickedSpot, !UploadSpotTarget.keepsPicked(pickedSpot.wrappedValue, typed: value) {
            pickedSpot.wrappedValue = nil
        }
        // 自分で入れた値（自動補完・候補の選択）では探しに行かない。
        // **選んだ直後も探さない**——選んだ名前で探し直して、候補がまた開いていた
        // 打ち直したら、前の語で引けなかった知らせは外す
        failedQuery = nil
        guard focused, value != pickedLabel else {
            suggestions = []
            spotSuggestions = []
            return
        }
        suggestSpots(for: value)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            suggestions = []
            return
        }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            // 打った字に合う札が出ていれば、探しに行かない
            guard !Task.isCancelled, !showsCards else { return }
            await searchPlaces(trimmed)
        }
    }

    /// 地名の候補を引く。引けなかったら、候補が無いのと分けて一行で知らせる（「もう一度試す」で引き直す）
    private func searchPlaces(_ query: String) async {
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await environment.discovery.searchPlaces(query)
            guard !Task.isCancelled else { return }
            failedQuery = nil
            // 選んだ直後に自分の候補を出し直さない
            suggestions = found.filter { $0.label != location }
        } catch {
            guard !Task.isCancelled else { return }
            suggestions = []
            failedQuery = query
        }
    }

    /// 撮影スポットの候補を出し直す（索引が読めていれば。端末の中だけで引く）
    private func suggestSpots(for value: String) {
        guard offersSpots, let spotIndex else { return }
        spotSuggestions = PlaceSpotSuggestions.suggestions(query: value, near: near, index: spotIndex,
                                                           aliases: spotAliases)
            .filter { $0.name != location }
    }

    private func loadSpotsAndSuggest() async {
        guard offersSpots else { return }
        if spotIndex == nil {
            spotIndex = try? await environment.spots.fetchIndex()
        }
        // 索引が取れた時点で一度出す（別名の通信を待って候補を遅らせない）。別名が届いたら出し直す。
        // **選んだ名前のままなら出し直さない**（`schedule` と同じ条件——選んだあとに届いた索引・別名で
        // 候補がまた開いていた・4dbf88f のレビュー）
        if focused, location != pickedLabel { suggestSpots(for: location) }
        guard spotAliases.isEmpty else { return }
        spotAliases = await environment.spots.fetchAliases()
        guard focused, location != pickedLabel else { return }
        suggestSpots(for: location)
    }
}

/// 撮影地の候補の1行の当たり（2026-11-15 判断・人間工学の点検）。
///
/// 前は字の行（12pt）を上下 3pt 広げただけで、当たりは縦 22pt・候補は 22pt おきに並んでいた（決まりは 44pt）。
/// 字と印の大きさはそのまま、**行の当たりを縦 44pt（`WebTheme.minTapTarget`）・幅いっぱい**にする。
/// 当たりを広げたまま、並べる高さだけ上下 `outset` ずつ詰める: 置き場（投稿画面・ストーリーの撮影地）は
/// 行の間が 6pt の縦の並びなので、隣の行の当たりとちょうど接して重ならず、行は 44pt おきに並ぶ
/// （写真の編集はフォームの1行ずつなので、行の高さ 44 の中に当たりが収まる）。
/// `PlaceSuggestionHitTests` が、行の真ん中から上下 21pt を押して自分の行が選ばれるかを見る
struct PlaceSuggestionRow: ViewModifier {
    /// 当たりの縦の大きさ
    static let hitHeight: CGFloat = WebTheme.minTapTarget
    /// 並べる高さを上下で詰める量（置き場の行の間 6pt の半分）
    static let outset: CGFloat = 3

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, minHeight: Self.hitHeight, alignment: .leading)
            .contentShape(Rectangle())
            .padding(.vertical, -Self.outset)
    }
}
