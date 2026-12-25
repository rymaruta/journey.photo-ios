import SwiftUI

/// 探すの結果（人・撮影スポット・写真・0件）。2026-12-24 に `SearchView.swift` から分けた（札 #1059）。
extension SearchView {

    // MARK: - 結果

    @ViewBuilder
    var results: some View {
        // 人は写真より先に出す（名前で探しているなら、それが目当て）。
        // ブロックした人は出さない（`/users/search` はブロックを知らない）。
        // **写しで落とす**——描くたびに今の集合で絞ると、人のページでブロックした瞬間に
        // 元の行が消え、そのページが閉じる
        let users = model.scope.showsPeople ? dropped.users(model.users) : []
        if !users.isEmpty {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // v2: 結果の節の名前は眉（真鍮＋消える線・黒地の上）
                JPEyebrowLine(L("人", "People"))
                ForEach(users) { user in
                    NavigationLink {
                        UserProfileView(userId: user.userId)
                    } label: {
                        HStack(spacing: 12) {
                            // その人が選んだプロフィールの色の細い輪（札 #772・2026-12-06 判断。Web のユーザー検索の行と同じ。
                            // 出さない色の決まりは人のページと同じ部品 `ProfileColorRing`。行にストーリーの輪は無いので重ならない）
                            FaceImage(profile: user, url: user.avatarURL())
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .profileColorRing(ProfileColorRing.shownColor(user.themeColor, userId: user.userId),
                                                  probe: "search.user.colorRing")
                            Text(user.name)
                                .font(JPFont.bodyEmphasis)
                                .foregroundStyle(WebTheme.text)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(WebTheme.text3)
                                .accessibilityHidden(true)
                        }
                        // v2: 人の行は 64（`JPHeight.tallRow`）
                        .frame(minHeight: JPHeight.tallRow)
                        // `.plain` は字と絵の上だけが当たる——間の空き（Spacer）も押せるように
                        .contentShape(Rectangle())
                        .viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .viewTypeBoundary()
        }

        if model.scope.showsPhotos {
            spotResults.viewTypeBoundary()
            photoResults
        } else if users.isEmpty, Self.showsPeopleNoHit(query: searched, searching: model.isSearching,
                                                       failed: model.usersFailed, tooShort: model.peopleQueryTooShort) {
            // 2026-11-14 判断（前回の点検の「空と0件の形をそろえる」の残り）: 人の0件も空の部品（印・明朝 20 の見出し・
            // 説明・一手）にする。前は灰の本文「見つかりませんでした」だけで、写真の0件（地図への出口）と形が割れていた。
            // 一手は「すべてで探す」——打った語のまま写真・撮影地・観光スポットにも当てる（語を打ち直させない）
            EmptyState(icon: "person.2", title: L("見つかりませんでした", "No results"),
                       message: L("名前か @ユーザー名の一部で探せます", "Search by part of a name or @username"),
                       actionTitle: L("すべてで探す", "Search everything"),
                       actionIdentifier: "search.people.noHit") {
                model.select(scope: .all)
            }
        } else if users.isEmpty, peopleLoadFailed {
            // **「読み込めなかった」と「見つからなかった」を分ける**。2026-11-30 判断: 失敗は共通の帯
            // （文と「もう一度」を合わせる。前は「引き下げて読み直せます」の文の下に「もう一度」があった）。
            // 探している間は押せない（`isSearching`。語ごとの回の番号で古い答えも捨てている）。
            // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・「見つかりませんでした」とも言わない・`DMOfflineStrip.showsFailure`）
            if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                            isBusy: model.isSearching) {
                    Task { await model.search(searched, environment: environment) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
        } else if users.isEmpty {
            // 人だけを探しているとき。**打つ前と見つからなかったを分ける**
            Text(searched.isEmpty
                 ? L("名前を入れると人を探せます", "Type a name to find people")
                 : (model.isSearching ? L("探しています…", "Searching…")
                    : (model.peopleQueryTooShort
                       ? L("英数字は2文字から探せます", "Type at least 2 letters or numbers")
                       : L("見つかりませんでした", "No results"))))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
        }
    }

    /// 人を読み込めなかった（打った語があり、探し終わって失敗した）
    private var peopleLoadFailed: Bool {
        !searched.isEmpty && !model.isSearching && model.usersFailed
    }

    /// 語に当たる撮影スポット（名前・読み・英語名・別名・都道府県・市区町村）。地図の検索と同じ当て方に、別名を足したもの
    ///
    /// 季節・時間帯を選んでいるときは、その季節・時間帯の案内を持つ撮影地に絞る（`ShootingTime`）。
    /// **語が無くても出す**——「秋」だけ選べば、秋の案内のある撮影地が並ぶ（場所の図鑑が主役・戦略の計画6）
    ///
    /// 🔴 **控えを通す（2026-11-13 判断・札 #590「探すの検索が重い」）。** body の中で何度も呼ばれる
    /// （1字ごとに 9〜12 回・Mac の回 1219）。以前は呼ばれるたびに全件（3,899 件）の字をそろえて当て直し、
    /// 1字で 3.8〜7.3 秒、画面が止まっていた。いまは語・絞り込み・索引・別名が同じ間は1回だけ当てる
    /// （`SearchSpotHits`）。**下書きは出さない**（地図の一覧・ホームと同じ。「撮影地ガイド」と名乗らせない）
    var spotHits: [OfficialSpot] {
        spotHitsResult.rows
    }

    /// `spotHits` と、まだ分からない（そろえた索引を作っている最中）か。
    /// **作っている最中は0件と扱わない**（「見つかりませんでした」と言わない・2026-11-13 確かめ役の指摘）
    var spotHitsResult: SearchSpotHits.Hits {
        // 呼ばれた回数と時間を語ごとに数える（UI テストのときだけ・2026-11-13 札 #590）
        PerfRecorder.shared.searchSpotHits { () -> SearchSpotHits.Hits in
            spotHitsMemo.hits(spots: officialSpots, index: spotSearchIndex, query: searched,
                              filter: model.timeFilter, showsSpots: model.scope.showsSpots)
        }
    }

    /// 撮影スポットの節を開いた鍵（語と絞り込みが変わったら畳む）
    private var spotsExpandKey: String {
        "\(searched)|\(model.timeFilter.season?.rawValue ?? "")|\(model.timeFilter.dayPart?.rawValue ?? "")"
    }

    /// **撮影スポットの節**（写真の件数とは混ぜない）。最初は5件、押すと全部
    @ViewBuilder
    private var spotResults: some View {
        let hits = spotHits
        if !hits.isEmpty {
            let expanded = spotsExpandedFor == spotsExpandKey
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                // 季節・時間帯で絞っているときは「冬の案内がある撮影スポット」（`ShootingTime.Filter.spotsHeading`）。
                // v2: 結果の節の名前は眉（真鍮＋消える線）
                JPEyebrowLine(model.timeFilter.spotsHeading(count: hits.count))
                // v2: 行を束ねる札（#0E0E0F・白 8% の縁・角 16）と白 8% の区切り線（共通の `JPCard`）
                JPCard {
                    ForEach(Array((expanded ? hits : Array(hits.prefix(5))).enumerated()), id: \.element.id) { i, spot in
                        if i > 0 { JPCardDivider() }
                        NavigationLink {
                            OfficialSpotView(spot: spot, spots: officialSpots, photos: model.everything,
                                             photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded, photos: model.everything))
                        } label: {
                            spotRow(spot).viewTypeBoundary()
                        }
                        .buttonStyle(.plain)
                        .spotWishFlag(spot, inset: JPSpace.m)
                    }
                }
                if hits.count > 5 {
                    Button {
                        spotsExpandedFor = expanded ? nil : spotsExpandKey
                    } label: {
                        Text(expanded ? L("閉じる", "Show fewer") : L("すべて表示（\(hits.count)か所）", "Show all \(hits.count)"))
                            .font(JPFont.bodyEmphasis)
                            .foregroundStyle(WebTheme.accent)
                            .frame(minHeight: WebTheme.minTapTarget)
                            // `.plain` は字の上だけが当たる——44 の帯ぜんぶを押せるように
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("search.spots")
            // 季節・時間帯で絞っているときは、出ている行に案内の文を添える。分けた置き場の索引だけの行は
            // 文を持たないので、**出ている行だけ**詳細を重ねる（`SpotDetailNeeds`・2026-10-07）
            .task(id: SpotDetailNeeds.key(model.timeFilter.isEmpty ? [] : (expanded ? hits : Array(hits.prefix(5))))) {
                let needs = SpotDetailNeeds.indexOnly(model.timeFilter.isEmpty ? [] : (expanded ? hits : Array(hits.prefix(5))))
                guard !needs.isEmpty else { return }
                let merged = await environment.spots.withDetails(officialSpots, for: needs)
                guard !Task.isCancelled, isOnScreen else { return }
                officialSpots = merged
            }
        }
    }

    private func spotRow(_ spot: OfficialSpot) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.accent)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // v2（Search の板の撮影スポットの行）: 名前は明朝（板 17 → 明朝の下限の 18）
                Text(spot.name)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                Text(Self.spotSubtitle(spot))
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
                // 季節・時間帯で絞っているときは、その案内の文を添える（なぜ並ぶのかを見せる・板 11 の
                // 「THIS SEASON」の札と同じ中身）
                if let guide = ShootingTime.guide(for: spot, filter: model.timeFilter) {
                    Text(guide)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(2)
                }
            }
            .padding(.vertical, JPSpace.s)
            Spacer(minLength: 0)
            SpotWishFlagSpace()
        }
        .padding(.horizontal, JPSpace.m)
        .frame(minHeight: JPHeight.tallRow)
        .contentShape(Rectangle())
    }

    /// 「撮影スポット・山形県 尾花沢市」（海外は国から）。2026-10-11 判断: 呼び名をそろえた（旧「撮影地ガイド」）
    nonisolated static func spotSubtitle(_ spot: OfficialSpot) -> String {
        let r = spot.region
        let place = [r?.country, r?.prefecture, r?.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        let head = L("観光スポット", "Photo spot")
        return place.isEmpty ? head : "\(head)\u{2002}\(place)"
    }

    /// 文の読み取りを重ねて0件と決まったか（まだ外し方を見ていない間だけ）
    var needsRelaxing: Bool {
        guard let reading, !reading.relaxTried, !isReadingSentence else { return false }
        return zeroHitOnTop
    }

    /// 0件の文を絞り込みの上（チップのすぐ下）に出すか（`zeroHitOnTop(...)`）
    var zeroHitOnTop: Bool {
        Self.zeroHitOnTop(discovering: isDiscovering, showsPhotos: model.scope.showsPhotos,
                          hasLoaded: model.hasLoaded, photosEmpty: model.shown.isEmpty,
                          spotsEmpty: spotHits.isEmpty, spotsPending: spotHitsResult.pending,
                          usersEmpty: !model.scope.showsPeople || dropped.users(model.users).isEmpty,
                          loadFailed: model.loadFailed && model.everything.isEmpty)
    }

    /// **0件の文と地図への出口を、絞り込みの上に出すか**（2026-10-21 判断・run 609 の 11b）。
    /// 写真も撮影スポットも人も0件で、読み終えていて、読み込みの失敗ではないとき。
    /// 失敗は「引き下げて読み直せます」を結果の場所に出したまま（0件と言わない）
    /// 撮影スポットがまだ分からない間（`spotsPending`・そろえた索引を作っている最中）は出さない（2026-11-13・札 #590）
    nonisolated static func zeroHitOnTop(discovering: Bool, showsPhotos: Bool, hasLoaded: Bool,
                                         photosEmpty: Bool, spotsEmpty: Bool, spotsPending: Bool = false,
                                         usersEmpty: Bool, loadFailed: Bool) -> Bool {
        !discovering && showsPhotos && hasLoaded && photosEmpty && spotsEmpty && !spotsPending && usersEmpty && !loadFailed
    }

    @ViewBuilder
    private var photoResults: some View {
        if !zeroHitOnTop {
            photoResultsBody
        }
    }

    @ViewBuilder
    private var photoResultsBody: some View {
        // **件数と並び替えは結果の上**（提案の絵）
        HStack {
            // 撮影スポットの節が上に出るので、ここは「写真」と名乗る（スポットまで0件に読ませない）
            Text(searched.isEmpty
                 ? L("検索結果 \(model.shown.count)枚", "\(model.shown.count) results")
                 : L("写真 \(model.shown.count)枚", "Photos: \(model.shown.count)"))
                .font(JPFont.footnote.monospacedDigit())
                .foregroundStyle(WebTheme.text2)
            Spacer()
            Menu {
                ForEach(GallerySort.feedChoices) { option in
                    Button(option.label) { model.select(sort: option) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(model.sort.label)
                    Image(systemName: "chevron.down").font(.caption2)
                }
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .frame(minHeight: WebTheme.minTapTarget)
            }
        }
        .padding(.horizontal, 16)
        .viewTypeBoundary()

        // 季節・時間帯の分け方（撮影日・撮影時刻のどちらで、どこで区切ったか）を隠さない
        if let note = model.timeFilter.note {
            Text(note)
                .font(.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("search.time.note")
        }

        if model.shown.isEmpty && !model.hasLoaded {
            // 最初の読み込みが返るまでは何も言わない（失敗とも0件とも言わない）。
            // v2（Components 06）: 回る印ではなく格子の形の灰の骨格
            JPLoadingState(kind: .grid)
        } else if model.shown.isEmpty {
            emptyPhotoResults.viewTypeBoundary()
        } else {
            SearchGrid(photos: model.shown)
        }
    }

    /// 写真が0件・読み込めなかったときの文と一手
    ///
    /// **「読み込めなかった」と「見つからなかった」を分ける。**
    /// 2026-11-30 判断: 読み込めなかったときは共通の帯（文と「もう一度」を合わせる。前は
    /// 「引き下げて読み直せます」の文の下に「もう一度」があった）。
    /// 0件なら検索語を捨てさせず、地図で同じ目的を続けられる出口を出す。
    @ViewBuilder
    var emptyPhotoResults: some View {
        if model.loadFailed && model.everything.isEmpty {
            // 圏外で読めなかった回は、上の圏外の帯だけ（帯を2本重ねない・0件の文にも落とさない・`DMOfflineStrip.showsFailure`）
            if DMOfflineStrip.showsFailure(offline: connectivity.isOffline) {
                ErrorBanner(title: Labels.Common.loadFailed, message: Labels.Common.checkConnection,
                            isBusy: isReloading) {
                    Task { await reloadAll() }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 24)
            }
        } else {
            VStack(spacing: 18) {
                // 上に撮影スポットが当たっているとき・まだ分からないとき（索引を作っている最中）は
                // 「写真は」と言う（全部0件に読ませない・2026-11-13 札 #590）
                Text(spotHitsResult.isEmpty ? L("見つかりませんでした", "No results")
                     : L("写真は見つかりませんでした", "No photos found"))
                    // 2026-11-16 判断（A10・案の模型）: 0件の見出しは明朝 20（空の部品 `EmptyState` と同じ段）
                    .font(JPFont.stateTitle)
                    .foregroundStyle(WebTheme.text)
                    .multilineTextAlignment(.center)
                // 観光スポットにも当たらないときは、名前と読みの近いものを「もしかして」で（3件まで）
                if spotHitsResult.isEmpty, !spotHitsResult.pending, didYouMean.query == searched, !didYouMean.spots.isEmpty {
                    didYouMeanList(didYouMean.spots).viewTypeBoundary()
                }
                // 打った語を地図へ持っていく（地図で打ち直させない。タグの語は除く）。
                // 2026-11-16 判断（A10・案の模型）: 0件の画面の一手なので**主ボタン**（写真の無い画面＝真鍮の塗りに墨・高さ 50）
                Button { tabRouter.openMap(query: model.scope.mapQuery(for: searched)) } label: {
                    Label(L("地図で撮影地を探す", "Explore shooting places on the map"), systemImage: "map")
                        .jpCapsuleFace(font: .callout.weight(.semibold), text: WebTheme.accentText,
                                       fill: JPPillStyle.accent.fill, border: Color.clear, fullWidth: false,
                                       minHeight: JPHeight.primaryButton, textInset: JPSpace.l)
                        // `.plain` は字と絵の上だけが当たる——塗りの全体を押せるように
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.emptyMap")
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
            // 索引が後から届いたら探し直す（空の索引で出した「候補なし」を残さない・2026-12-22）
            // 観光スポットに当たっている間と、まだ分からない間は計算しない（重い索引を作っても、出す所が無い・2026-12-25）
            .task(id: "\(officialSpots.count)#\(searched)#\(spotHitsResult.isEmpty && !spotHitsResult.pending)") {
                guard spotHitsResult.isEmpty, !spotHitsResult.pending else { return }
                let query = searched, spots = officialSpots
                let work = Task.detached(priority: .userInitiated) { SpotSuggest.closest(query: query, spots: spots) }
                // 語が変わって取り消されたら、裏の計算も止める
                let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled else { return }
                didYouMean = (query, found)
            }
        }
    }

    /// 「もしかして」の行（押すとその観光スポットの頁）。札は撮影スポットの節と同じ `JPCard`
    private func didYouMeanList(_ spots: [OfficialSpot]) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(SpotSuggest.heading)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .accessibilityAddTraits(.isHeader)
            JPCard {
                ForEach(Array(spots.enumerated()), id: \.element.id) { i, spot in
                    if i > 0 { JPCardDivider() }
                    NavigationLink {
                        OfficialSpotView(spot: spot, spots: officialSpots, photos: model.everything,
                                         photosKnown: SpotScreen.photosKnown(loadFailed: model.loadFailed || !model.hasLoaded,
                                                                             photos: model.everything))
                    } label: {
                        spotRow(spot).viewTypeBoundary()
                    }
                    .buttonStyle(.plain)
                    .spotWishFlag(spot, inset: JPSpace.m)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("search.didYouMean")
    }
}

extension SearchView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func resultTypeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SearchView
        typealias D = ViewTypeDepth
        return [
            ("results", D.type { (v: V) in v.results }),
            ("spotResults", D.type { (v: V) in v.spotResults }),
            ("spotRow", D.type { (v: V, a: OfficialSpot) in v.spotRow(a) }),
            ("photoResults", D.type { (v: V) in v.photoResults }),
            ("photoResultsBody", D.type { (v: V) in v.photoResultsBody }),
            ("emptyPhotoResults", D.type { (v: V) in v.emptyPhotoResults }),
            ("didYouMeanList", D.type { (v: V, a: [OfficialSpot]) in v.didYouMeanList(a) }),
        ]
    }
}
