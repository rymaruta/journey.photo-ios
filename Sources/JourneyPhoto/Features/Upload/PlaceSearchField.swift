import SwiftUI

/// 撮影地を候補から選ぶ。
///
/// **地名をタグに書かせない。** 実データではタグ4種が撮影地の語と同じで、
/// 撮影地欄へ移すと `/location/*` の集約ページが厚くなる（＝検索に出る面が
/// 増える）。打った文字から候補を出して、選ばせる方へ寄せる。
///
/// 候補は3つから集める（並べ方は `PlaceChoices`）: 観光スポット（端末の中）、地名（サーバー、OpenStreetMap）、
/// Apple の地図の地点（`NearbyPlaceFinder.search`）。外へ渡すのは打った字と、Apple の地図には約1kmに丸めた写真の位置だけ。
/// 候補の座標は約1kmに丸めてある。選ぶと一緒に入るので、地図にも載る。
struct PlaceSearchField: View {

    @Binding var location: String
    @Binding var coords: Photo.Coords?
    /// 写真の位置（あれば）。近い候補を先に出すために使う
    var near: Photo.Coords? = nil
    /// `near` が撮った位置か。写真の編集では、地名から引いたおおよその位置と見分けが付かないので false。
    /// そのときは観光スポットを選ぶと、いつもその所の位置が入る（名前と位置が食い違わない）
    var nearIsTaken = true
    /// 台帳の撮影スポットの候補を選んだときのスポット（投稿画面・2026-10-14）。保存で `spotId` を付ける。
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
    @State private var choices = PlaceChoices()
    /// 「もっと見る」を押した
    @State private var showsAll = false
    /// 撮影スポットの索引。欄に入ったときに1回読む（控えがあれば通信しない）。取れなければ出さないだけ
    @State private var spotIndex: [OfficialSpot]?
    /// 打った字に当てる形にそろえた索引（別名つき。別名を取れなければ名前と読みだけ）
    @State private var preparedSpots: OfficialSpotIndex.Prepared?
    @State private var searchTask: Task<Void, Never>?
    @State private var isSearching = false
    /// 候補を引けなかった語（候補が0件とは分けて言う・2026-12-12）。nil なら失敗していない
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
                    // 打った字の候補は、キーボードを下げても残す（下まで送って見られるように）
                    if isFocused { Task { await loadSpots() } } else if location.isEmpty { choices = PlaceChoices() }
                }
                .onAppear { if autoFocus { focused = true } }
                // 欄が消えたら引かない（投稿を日常に替えたとき、打った字をあとから送らない）
                .onDisappear {
                    searchTask?.cancel()
                    isSearching = false
                }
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

            ForEach(shown) { choice in
                Button {
                    pick(choice)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(choice.name).font(JPFont.body).foregroundStyle(WebTheme.text)
                            if let region = choice.region {
                                Text(region).font(JPFont.caption).foregroundStyle(WebTheme.text2)
                            }
                        }
                    } icon: {
                        Image(systemName: choice.spot == nil ? "mappin.circle" : "mappin.and.ellipse")
                    }
                    .modifier(PlaceSuggestionRow())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(spoken(choice))
            }
            if !showsCards, !showsAll, choices.rows.count > PlaceChoices.firstCount {
                Button { showsAll = true } label: {
                    Text(PhotoLikers.more).font(JPFont.footnote).modifier(PlaceSuggestionRow())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("place.more")
            }
            // 地名の候補の出どころ（2026-11-26・審査 5.2）
            if shown.contains(where: { $0.source == .place }) {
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
                    Text(L("撮影地の候補を読み込めませんでした", "Couldn\u{2019}t load place suggestions"))
                        .font(.caption)
                        .foregroundStyle(WebTheme.text3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    RetryButton(compact: true) {
                        searchTask?.cancel()
                        searchTask = Task { await search(failedQuery) }
                    }
                }
                .accessibilityIdentifier("place.searchFailed")
            }
        }
    }

    /// いま見せる行。写真の候補の札が出ている間は重ねない
    private var shown: ArraySlice<PlaceChoice> {
        showsCards ? [] : choices.rows.prefix(showsAll ? .max : PlaceChoices.firstCount)
    }

    private func spoken(_ choice: PlaceChoice) -> String {
        let name = choice.spot == nil ? choice.name : L("観光スポット \(choice.name)", "Photo spot \(choice.name)")
        return name + (choice.region.map { L("、\($0)", ", \($0)") } ?? "")
    }

    private func pick(_ choice: PlaceChoice) {
        if let spot = choice.spot { pick(spot: spot) } else { fill(choice.label, coords: choice.coords) }
    }

    /// 撮影スポットを選ぶ（欄の候補・欄の外のチップのどちらも）。
    /// 近くで撮った写真は写真の座標のまま、遠い写真や位置の無い写真はスポットの座標（`coordsAfterPicking`）
    private func pick(spot: OfficialSpot) {
        fill(spot.name, coords: PlaceSpotSuggestions.coordsAfterPicking(spot, photoPosition: nearIsTaken ? near : nil),
             spot: UploadSpotTarget(spot))
    }

    /// 写真の近くの場所を選ぶ（欄の外のチップ・2026-12-14・`PhotoPlaceHints`）。座標は観光スポットと同じ決まり
    private func pick(nearby place: NearbyPlace) {
        pickedNearby?.wrappedValue = place
        fill(place.label, coords: PlaceCoordsRule.coordsForPickedSpot(place.coordsToSend, photo: near))
    }

    /// 最近使った撮影地を選ぶ（欄の外のチップ・2026-11-16 判断 A11）。名前だけ（座標は持たない——前に選んだ場所の
    /// 座標を、別の写真に「正確」として付けない。書いた地名と同じ扱いで、サーバーが地名からおおよその位置を引く）
    private func pick(name: String) { fill(name, coords: nil) }

    /// 選んだ所を入れて、候補を閉じる。🔴 **`location` は最後に入れる**——先に入れると `schedule` が
    /// 書き換えと読んで、選んだそばから座標と紐付けを捨てる
    private func fill(_ name: String, coords: Photo.Coords?, spot: UploadSpotTarget? = nil) {
        searchTask?.cancel()
        searchTask = nil
        isSearching = false
        pickedLabel = name
        pickedSpot?.wrappedValue = spot
        self.coords = coords
        location = name
        choices = PlaceChoices()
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
        isSearching = false
        guard focused, value != pickedLabel else {
            choices = PlaceChoices()
            return
        }
        suggest(value)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            // 打った字に合う札が出ていれば、探しに行かない
            guard !Task.isCancelled, !showsCards else { return }
            await search(trimmed)
        }
    }

    /// 地名の検索と Apple の地図に聞く。どちらも引けないか、1つも出せないときは一行で知らせる（「もう一度試す」で引き直す）
    private func search(_ query: String) async {
        failedQuery = nil
        isSearching = true
        let discovery = environment.discovery, near = near
        let failures = await PlaceChoices.gather([
            { try? await discovery.searchPlaces(query).map(PlaceChoice.init(place:)) },
            { await NearbyPlaceFinder.search(query, near: near) },
        ], show: { choices.add($0) })
        guard !Task.isCancelled else { return }
        isSearching = false
        if failures == 2 || (failures > 0 && choices.rows.isEmpty) { failedQuery = query }
    }

    /// 端末の中で引ける候補を出し直す。欄が空なら、写真の近くの観光スポット
    private func suggest(_ value: String) {
        showsAll = false
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            choices = PlaceChoices(nearby: PlaceSpotSuggestions.suggestions(query: "", near: near, index: spotIndex ?? [],
                                                                            limit: PlaceChoices.firstCount))
        } else {
            choices.start(text, near: near, index: preparedSpots, awaitsMore: text.count >= 2)
        }
    }

    /// 観光スポットの索引と別名を読み、当てる形にそろえる（重いので画面の処理の外で）。
    /// 選んだ名前のままなら、候補を開き直さない
    private func loadSpots() async {
        if spotIndex == nil { spotIndex = try? await environment.spots.fetchIndex() }
        guard let spotIndex else { return }
        if focused, location.isEmpty { suggest("") }
        if preparedSpots == nil {
            let aliases = await environment.spots.fetchAliases()
            let prepared = await OffMain.run { OfficialSpotIndex.Prepared(spotIndex, aliases: aliases) }
            preparedSpots = prepared
            // もう打ち始めていたら、出ている行の下に足す
            if focused, searchTask != nil, location != pickedLabel { choices.addSpots(prepared) }
        }
        guard focused, !location.isEmpty, location != pickedLabel, choices.rows.isEmpty else { return }
        choices.start(location, near: near, index: preparedSpots, awaitsMore: false)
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
