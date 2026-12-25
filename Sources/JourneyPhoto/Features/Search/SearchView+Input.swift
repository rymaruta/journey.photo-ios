import SwiftUI

/// 探すの入力（欄・候補・送る・文の読み取り）。2026-12-24 に `SearchView.swift` から分けた（札 #1059・見た目と動きは変えない）。
/// 別ファイルから使う部品は `private` を外してある（Swift の `private` は別ファイルの拡張から読めない）。
extension SearchView {

    /// 送った言葉を最近の検索に覚える（空・覚えている言葉のままなら並びを上げるだけ）。
    /// 送っていない欄の字は覚えない（2026-11-20 札 #662: 打ちかけで欄を離れた字を残さない）
    private func rememberQuery(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        // 文を読み替えて欄に入れた語（「京都」）は覚えない。覚えるのは打った文（`readSentence`）
        if let reading, reading.text == trimmed { return }
        recentWords = RecentSearchesStore().remember(trimmed, userId: auth.userId)
    }

    /// 探すの最近の検索（AI に頼んだ文を除く・札 #678）。AI に頼んだ文は答えの控えにある文で見分ける
    static func recentSearchWords(userId: String?) -> [String] {
        RecentSearchesStore().searchWords(userId: userId, asked: Set(AskHistoryStore().all(userId: userId).keys))
    }

    /// 最近の言葉を押した: その言葉で探し、語を並べた文なら言葉の表で読む（AI は呼ばない）。いちばん上へ上げる
    private func pickRecent(_ word: String) {
        query = word
        fieldFocused = false
        suggesting = false
        apply(SearchSubmit.plan(.recent, text: word, scope: model.scope, searched: searched))
    }

    /// キーボードの「検索」: 語を並べた文を言葉の表で読む（「こう読みました」）とキーボードを閉じるだけ。**AI は呼ばない**
    private func submitFromKeyboard() {
        fieldFocused = false
        suggesting = false
        apply(SearchSubmit.plan(.keyboard, text: query, scope: model.scope, searched: searched))
    }

    /// `SearchSubmit` の決めたことを画面に当てる（探す字、最近の検索に覚える、言葉の表で読む）
    private func apply(_ plan: SearchSubmit.Plan) {
        guard let next = plan.searched else { return }
        searched = next
        if plan.remembers { rememberQuery(next) }
        if plan.readsSentence { readSentence(next) }
        startSearch(next)
    }

    /// 欄の字を打った・消した（`JPTextField` の字の受け口）。
    /// **欄の字・送った字・人の検索を同じ回で替える**（2026-12-13 軽量化・札 #899）。前は欄の字が替わって1回、
    /// `onChange` で送った字を替えて1回、人の検索の `Task` が一覧を替えて1回と、1字ごとに画面を3回組んでいた
    private var queryField: Binding<String> {
        Binding(get: { query }, set: { text in
            guard text != query else { return }
            query = text
            apply(SearchSubmit.plan(.typed, text: text, scope: model.scope, searched: searched))
        })
    }

    /// 送った字で人を探し始める。**同じ語ではもう一度始めない**——`apply` がその場で始めたあと、
    /// `onChange(of: searched)` からもう一度呼ばれる（直に `searched` を替える道はこちらだけで始まる）
    private func startSearch(_ text: String) {
        guard model.lastSearchedQuery != text else { return }
        // 読み取りで入れた字のままでなければ、読み取りを捨てる（打ち直して送った・×で消した）
        if let current = reading, !SearchSentence.keepsReading(current, afterQueryChange: text) {
            reading = nil
        }
        model.startSearch(text, environment: environment)
    }

    /// 結果のいちばん上の「✦ AI に頼む」の1行（札 #675・案1 の模型 `.askrow`: 真鍮 8% の地、真鍮の字、角 12、高さ 52 以上）。
    /// 押すと AI の画面へ、打った字を欄に入れた形で移る。押すまで AI は呼ばない
    var askRow: some View {
        Button {
            // 2026-11-21 判断（札 #678）: AI の画面へ渡した字は探すの最近の検索に残さない（覚えていたら外す）。
            // 外すのはこの1行を押したときだけ（文の形では見分けない）
            recentWords = RecentSearchesStore().remove(query, userId: auth.userId)
            fieldFocused = false
            TabRouter.shared.openAsk(text: query)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "sparkle")
                    .font(.system(size: 18))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AskEntry.askRowTitle)
                        .font(JPFont.footnote.weight(.semibold))
                    Text(AskEntry.askRowDetail(query.trimmingCharacters(in: .whitespacesAndNewlines)))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(WebTheme.accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(WebTheme.accentSoft, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, JPSpace.gutter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AskEntry.askRowTitle + L("、", ", ") + query)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("search.askRow")
    }

    /// 欄の字と送った字をそろえる（読み取りの字を入れた・札を外した・タグを選んだ）
    func setSearched(_ text: String) {
        query = text
        searched = text
    }

    /// 欄の見本の字（2026-11-21 判断・札 #675: 探すだけの欄に戻したので、見本の字の入れ替えはやめた）
    private var fieldPrompt: String {
        model.scope.prompt
    }

    /// 打った文を今の絞り込みに読み替える（札 #623・2026-11-15 判断）。**1語だけの語は読まない**
    /// （今の字の検索のまま・`SearchSentence.looksLikeSentence`）。端末の AI か言葉の表で読み、外へは何も送らない。
    /// 読んでいる間に欄を打ち替えたら、その読み取りは使わない
    private func readSentence(_ raw: String) {
        readingTask?.cancel()
        let sentence = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SearchSentence.looksLikeSentence(sentence) else {
            isReadingSentence = false
            return
        }
        isReadingSentence = true
        readingTask = Task { @MainActor in
            // 2026-11-20 判断（札 #652）: 語を並べた文は**言葉の表だけ**で読む。端末の AI で読むと、回数を数えずに AI を使う
            // ことになる（CLAUDE.md「AI の機能には必ず回数の上限を付ける」）。AI に回すのは頼みと質問の形だけ（`AskQuery.form`）
            // 写真の検索なので、月（「11月」）は季節の札にするだけでなく字の語にも残す（2026-11-23 判断）
            let result = SearchSentence.readByTable(sentence, monthAsText: true)
            guard !Task.isCancelled else { return }
            isReadingSentence = false
            guard searched.trimmingCharacters(in: .whitespacesAndNewlines) == sentence, result.changesSearch else { return }
            reading = result
            model.apply(reading: result)
            setSearched(result.text ?? "")
        }
    }

    /// 「こう読みました」の札を外す。字の語は欄から消し、季節・時間帯はそのチップを外す
    private func removeReading(_ chip: SearchSentence.Chip) {
        switch chip.kind {
        case .text:
            // 先に読み取りから字を外す（欄を空にしても、季節・時間帯の札は残す）
            reading?.text = nil
            setSearched("")
        case .season: model.select(season: model.timeFilter.season)
        case .dayPart: model.select(dayPart: model.timeFilter.dayPart)
        }
    }

    /// 0件で自動で外した札を戻す（元の条件に戻る。もう一度は自動で外さない）
    private func restoreReading(_ chip: SearchSentence.Chip) {
        guard var current = reading else { return }
        let back = SearchSentence.restoring(chip.kind, reading: current, query: searched, filter: model.timeFilter)
        current.dropped = nil
        reading = current
        model.set(timeFilter: back.filter)
        setSearched(back.query)
    }

    /// 重ねて0件になったら、1つ外していちばん多く残る形を見せる（`SearchSentence.relaxation`・2026-11-15 判断）。
    /// 0件と決まった（写真も観光スポットも読み終えて0件）ときに1回だけ
    private func relaxIfZeroHit() {
        guard let before = reading, !before.relaxTried else { return }
        // 🔴 回 1384 の記録: 先に `relaxTried` を立ててから `relaxation` を呼び、そこで弾かれて（数は 季節 5、時間帯 36、
        // 地名 55）外さなかった。外し方を選ぶのと印を立てるのを `SearchSentence.relax` 1つにまとめた
        let (current, kind) = SearchSentence.relax(before, query: searched, filter: model.timeFilter) { q, f in
            resultCount(query: q, filter: f)
        }
        reading = current
        if PreviewSession.searchReadingProbe {
            let counts = [SearchSentence.Chip.Kind.season, .dayPart, .text].map { k -> String in
                let next = SearchSentence.removing(k, query: searched, filter: model.timeFilter)
                return "\(k.rawValue):\(resultCount(query: next.query, filter: next.filter))"
            }
            relaxProbe += " relax(query=\(searched) season=\(model.timeFilter.season?.rawValue ?? "-")"
                + " dayPart=\(model.timeFilter.dayPart?.rawValue ?? "-") counts=\(counts.joined(separator: ","))"
                + " index=\(spotSearchIndex != nil) spots=\(officialSpots.count) kind=\(kind?.rawValue ?? "nil"))"
        }
        guard let kind else { return }
        let next = SearchSentence.removing(kind, query: searched, filter: model.timeFilter)
        model.set(timeFilter: next.filter)
        setSearched(next.query)
    }

    /// 語と季節・時間帯を替えたときの写真と観光スポットの数（画面の結果と同じ当て方）
    private func resultCount(query q: String, filter f: ShootingTime.Filter) -> Int {
        let photos = model.scope.showsPhotos ? model.count(query: q, filter: f) : 0
        guard model.scope.showsSpots else { return photos }
        let published = officialSpots.filter { !$0.isDraft }
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [OfficialSpot]
        if trimmed.isEmpty {
            matched = published
        } else if let index = spotSearchIndex {
            matched = index.matchPositions(query: trimmed).map { index.spots[$0] }.filter { !$0.isDraft }
        } else {
            matched = []
        }
        return photos + ShootingTime.spots(matched, filter: f).count
    }

    /// 「こう読みました」の段（札 #623 の案2の模型どおり: 眉 → 外せる札 → 欄の無い条件の1行 → この iPhone の中で読んだ）
    var readingSection: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPEyebrowLine(L("こう読みました", "Read as"))
            if isReadingSentence {
                HStack(spacing: JPSpace.xs) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(WebTheme.text3)
                    Text(L("読み取っています", "Reading your search"))
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                }
                .frame(minHeight: PillChip.height)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("search.reading.busy")
            } else if let reading {
                let chips = SearchSentence.chips(for: reading, query: searched, filter: model.timeFilter)
                if !chips.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chips) { chip in
                                if chip.isDropped {
                                    // 0件で自動で外した札: 薄く残し、押すと戻る（2026-11-15 判断）
                                    PillChip(title: chip.label, selected: false) {
                                        restoreReading(chip)
                                    }
                                    .opacity(0.5)
                                    .accessibilityLabel(chip.spoken)
                                    .accessibilityIdentifier("search.reading.\(chip.kind.rawValue).dropped")
                                } else {
                                    PillChip(title: chip.label, selected: true, removable: true) {
                                        removeReading(chip)
                                    }
                                    .accessibilityLabel(chip.spoken)
                                    .accessibilityIdentifier("search.reading.\(chip.kind.rawValue)")
                                }
                            }
                        }
                    }
                    .padding(.vertical, -PillChip.tapSlack)
                }
                if let note = SearchSentence.note(for: reading, chips: chips) {
                    Text(note)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("search.reading.note")
                }
            }
            if PreviewSession.searchReadingProbe {
                Text(".")
                    .font(.caption2)
                    .foregroundStyle(Color.clear)
                    .accessibilityIdentifier("search.reading.probe")
                    .accessibilityValue("needs=\(needsRelaxing) zero=\(zeroHitOnTop) tried=\(reading?.relaxTried ?? false)"
                                        + " busy=\(isReadingSentence) pending=\(spotHitsResult.pending)"
                                        + " photos=\(model.shown.count) spotsHit=\(spotHits.count) loaded=\(model.hasLoaded)"
                                        + " log=\(relaxProbe)")
            }
            // どちらで読んでも端末の中だけ（外へは送らない）
            Label(L("この iPhone の中で読み取りました", "Read on this iPhone"), systemImage: "iphone")
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
        }
        .padding(.horizontal, JPSpace.gutter)
    }

    // MARK: - 探す口

    /// 探す口（板 11: 高さ44・角丸12・地 白8%・縁 白6%・虫眼鏡 白60%）。
    /// **並び替えの印は置かない**（板に無い）。並び替えは結果の上の札から
    var searchField: some View {
        HStack(spacing: 10) {
            // 2026-11-21 判断（札 #675）: 探すだけの欄に戻したので、左は虫めがね（✦ は上の帯の「AI に頼む」へ）
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17))
                .foregroundStyle(WebTheme.text3)
                .accessibilityHidden(true)
            JPTextField(fieldPrompt, text: queryField)
                .focused($fieldFocused)
                .textFieldStyle(.plain)
                // 押せる高さは 44 以上（Mac の回 1798: 字の欄の高さ 22 のままだった。枠は 44 でも、欄そのものの当たりは字の高さだった）
                .frame(maxWidth: .infinity, minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
                // 板の 16（`.callout`）
                .font(.callout)
                .foregroundStyle(WebTheme.foreground)
                // 実機の絵の道しるべ（`ScreenshotTests` が「11b」で探している名前。付いていなかった）
                .accessibilityIdentifier("search.field")
                // キーボードの「検索」は語を並べた文を季節・時間帯のチップと字の語に読み替える（札 #623）。AI は呼ばない
                .submitLabel(.search)
                .onSubmit { submitFromKeyboard() }
                .accessibilityLabel(model.scope.prompt)
                .viewTypeBoundary()
                .onChange(of: fieldFocused) { _, focused in
                    // 欄を離れただけでは覚えない（打ちかけの字が最近の検索に残る・`SearchSubmit.Plan.remembers`）。
                    // 欄を押したら候補を出す（下りるときは閉じない・`suggesting`）
                    if focused { suggesting = true }
                }
                // 人が替わったら、その人の言葉を読み直す（前の人の言葉を並べない）
                .onChange(of: auth.userId) { old, id in
                    if SearchSubmit.forgetsTyping(leaving: old) { forgetTyping() }
                    recentWords = Self.recentSearchWords(userId: id)
                    refreshPlaceMemory()
                }
                .onAppear { recentWords = Self.recentSearchWords(userId: auth.userId) }
            if !query.isEmpty {
                Button {
                    query = ""
                    apply(SearchSubmit.plan(.cleared, text: "", scope: model.scope, searched: searched))
                } label: {
                    // 押せる幅は 44pt（地図の探す口の「×」と同じ）
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(WebTheme.text3)
                        .webTappable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("消す", "Clear"))
                .accessibilityIdentifier("search.clear")
            }
        }
        // 枠のどこを押しても打てる（虫めがねの上・欄の左右の余白も。消す「×」は自分のボタンが先に受ける）
        .contentShape(Rectangle())
        .onTapGesture { fieldFocused = true }
        // 地・縁・高さは撮影スポットの一覧の探す欄と同じ（`jpSearchBoxFace`・札 #524 で切り出した）
        .jpSearchBoxFace()
        // 2026-12-02（札 #797・案A）: 欄を押している間は右に「キャンセル」。字を消して最初の画面に戻る
        .modifier(SearchCancelSlot(focused: suggesting) { cancelSearch() })
        .padding(.horizontal, JPSpace.gutter)
    }

    /// 前の人の字・結果・絞り込みを片づける（別の人が使う・2026-12-25）。残すと、次の人の画面に前の人の語と結果が出たままで、
    /// 次の人の最近の検索にも入った
    private func forgetTyping() {
        readingTask?.cancel()
        isReadingSentence = false
        reading = nil
        model.clearFilters()
        cancelSearch()
    }

    /// 「キャンセル」: 字を消し、焦点を外して最初の画面へ（送っていた字の結果も外す）
    private func cancelSearch() {
        query = ""
        apply(SearchSubmit.plan(.cleared, text: "", scope: model.scope, searched: searched))
        fieldFocused = false
        suggesting = false
    }

    /// 欄を押している間の候補（札 #797・`SearchSuggestionsView`）
    var suggestionsPanel: some View {
        let typed = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // 2026-12-21 判断: 索引が読めない・空の回は段を作れない。骨組みを出したまま終えない
        let indexState = SearchSuggestionsView.spotIndexState(hasIndex: suggestIndex != nil,
                                                              hasSpots: !officialSpots.isEmpty, load: spotIndexLoad)
        return SearchSuggestionsView(
            query: query,
            // 今の字で作り終えた候補だけ（前の字の候補を出さない・作っている間は「ありません」と言わない）
            result: suggestionsFor == query ? suggestions
                : (typed && indexState != .empty ? nil : SearchSuggestions.Result()),
            people: typed && SearchViewModel.isSearchablePeopleQuery(query) ? dropped.users(model.users) : [],
            peopleSearching: typed && model.isSearching,
            picks: PlaceTilePicker.pick(month: month, counts: placeViews),
            counts: placeCounts.prefectures,
            abroad: placeCounts.abroad,
            sights: placeCounts.seasonTiles(month: month),
            recentSpots: recentSpots,
            recentWords: RecentSearchesStore.shows(query: query, words: recentWords) ? recentWords : [],
            open: openDestination,
            onRecentWord: { pickRecent($0) },
            onRemoveWord: { recentWords = RecentSearchesStore().remove($0, userId: auth.userId) },
            // 2026-11-21 判断（札 #678）: 探すの言葉だけを消す。AI の会話は AI の画面で消す
            onRemoveAllWords: {
                RecentSearchesStore().removeAll(userId: auth.userId)
                recentWords = []
            },
            onPhotos: { submitFromKeyboard() },
            onTag: { tag in
                fieldFocused = false
                suggesting = false
                model.select(scope: .tags)
                setSearched(tag)
            },
            onPeople: {
                model.select(scope: .people)
                submitFromKeyboard()
            },
            spotsFailed: indexState == .failed,
            spotsRetrying: spotIndexRetrying,
            onRetrySpots: retrySpotIndex)
    }

    /// 打つ・送る・読み取りで替わるものの配線（文で探して0件なら1つ外す、打つたびに探す、送った字で探す）
    func withTypingObservers(_ content: some View) -> some View {
        content
        // 文で探して重ねた条件が0件と決まったら、1つ外して見せる（札 #623・2026-11-15 判断）
        .onChange(of: needsRelaxing) { _, needed in
            if PreviewSession.searchReadingProbe { relaxProbe += " onChange(needed=\(needed))" }
            if needed { relaxIfZeroHit() }
        }
        // 2026-11-21 判断（札 #675）: 打つたびに探す（AI は呼ばない・`SearchSubmit`）
        .onChange(of: query) { _, newValue in
            apply(SearchSubmit.plan(.typed, text: newValue, scope: model.scope, searched: searched))
        }
        // 結果は送った字で探す（写真は手元で絞り、人は 300ms 待ってから探す）
        .onChange(of: searched) { _, newValue in
            startSearch(newValue)
        }
    }
}

/// 欄の右の「キャンセル」（欄を押している間だけ・案A の模型 `.p-cancel`）。当たりは 44
private struct SearchCancelSlot: ViewModifier {
    let focused: Bool
    let cancel: () -> Void

    func body(content: Content) -> some View {
        HStack(spacing: JPSpace.xs) {
            content
            if focused {
                Button(action: cancel) {
                    Text(L("キャンセル", "Cancel"))
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityIdentifier("search.cancel")
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }
}
