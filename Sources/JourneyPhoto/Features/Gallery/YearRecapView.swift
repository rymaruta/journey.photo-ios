import SwiftUI

/// 今年の旅のまとめ（2026-12-12 案「次のおすすめ6案」の1・デザインの板 頁20 の YearRecap）。
///
/// ホームの札「2026年の旅」から開く。見出し（行った県と国、距離）→ 写真、旅、行った県の数 →
/// いちばん「いいね」が集まった1枚 → 毎月の1枚（月が少なければ季節ごとの1枚） → 「ストーリーに載せる」「画像を保存」。
/// 押す回数: 札 → ストーリーに載せる の2回で作る画面が開く。写っている写真は全部自分の、全体に公開した写真（`YearRecap`）
struct YearRecapView: View {

    let summary: YearRecap.Summary
    /// 公開一覧（写真の詳細の個別ページの有無を決める・`LikedPhotos.fromPublicFeed`）
    var publicPhotos: [Photo] = []

    @ToastSender private var toasts
    @EnvironmentObject private var auth: AuthStore
    @State private var rendered: Data?
    /// いま動いている操作と、写真を読めずに止まった操作
    @State private var progress = YearRecapProgress()
    @State private var storySeed: StoryComposerSeed?

    typealias Action = YearRecapProgress.Action

    private var lead: Photo? { summary.best ?? summary.seasons.last?.photo }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.m) {
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    JPEyebrowLine(summary.eyebrow, spoken: L("\(summary.year)年の旅", "Your \(summary.year) in travel"))
                    Text("\(summary.headline.0)\n\(summary.headline.1)")
                        .font(JPFont.screenTitle)
                        .foregroundStyle(WebTheme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                statsRow
                if let best = summary.best { bestPhoto(best) }
                if summary.showsMonths { monthsGrid } else if !summary.seasons.isEmpty { seasonsRow }
                actions
            }
            .padding(.horizontal, JPSpace.m)
            .padding(.vertical, JPSpace.m)
        }
        .background(Color.black)
        .navigationTitle(summary.eyebrow)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $storySeed) { seed in
            NavigationStack { StoryComposerView(seed: seed) }
        }
        .accessibilityIdentifier("yearRecap")
        // 縦に送る画面なので、知らせは下に固定する（中身の終わりに置くと、画面の外に隠れた）
        .photoSaveNotice(.recap, edge: .bottom)
    }

    private var statsRow: some View {
        HStack(alignment: .top, spacing: JPSpace.xs) {
            ForEach(summary.stats, id: \.label) { stat in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(stat.value)
                            .font(JPFont.figureLarge)
                            .foregroundStyle(WebTheme.text)
                        if !stat.unit.isEmpty {
                            Text(stat.unit)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.text3)
                        }
                    }
                    Text(stat.label)
                        .font(JPFont.caption)
                        .foregroundStyle(WebTheme.text2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, JPSpace.s)
        .padding(.horizontal, 14)
        .background(WebTheme.raised, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WebTheme.border, lineWidth: 1))
    }

    private func bestPhoto(_ photo: Photo) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(L("いちばん「いいね」が集まった1枚", "Your most liked photo"))
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text)
            NavigationLink {
                PhotoDetailView(photo: photo, fromPublicFeed: LikedPhotos.fromPublicFeed(publicPhotos)(photo), context: [photo])
            } label: {
                // 写真は切らずに全体、撮影地といいねは写真の下（2026-12-28 owner）。高さは写真の形から初めに決まる
                VStack(alignment: .leading, spacing: JPSpace.xs) {
                    SpotHeroFrame(ratio: photo.aspectRatio) {
                        RemoteImage(url: photo.detailImageURL ?? photo.gridImageURL, contentMode: .fit,
                                    letterbox: WebTheme.background)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    bestFooter(photo)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(PhotoSpoken.label(photo))
            .accessibilityValue(L("いいね \(photo.likes ?? 0)件", photo.likes == 1 ? "1 like" : "\(photo.likes ?? 0) likes"))
        }
    }

    private func bestFooter(_ photo: Photo) -> some View {
        HStack {
            if let place = photo.location, !place.isEmpty {
                Label(place, systemImage: "mappin")
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .lineLimit(1)
            }
            Spacer(minLength: JPSpace.xs)
            // いいねのハートは白（いいねの色は白で揃える）
            Label("\(photo.likes ?? 0)", systemImage: "heart.fill")
                .font(JPFont.meta)
        }
        .foregroundStyle(WebTheme.text)
    }

    private var seasonsRow: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(L("季節ごとの1枚", "One photo per season"))
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text)
            HStack(spacing: 6) {
                ForEach(summary.seasons, id: \.season) { pick in
                    NavigationLink {
                        PhotoDetailView(photo: pick.photo, fromPublicFeed: LikedPhotos.fromPublicFeed(publicPhotos)(pick.photo),
                                        context: summary.seasons.map(\.photo))
                    } label: {
                        VStack(spacing: JPSpace.xxs) {
                            Color.clear
                                .frame(height: 72)
                                .overlay { RemoteImage(url: pick.photo.gridImageURL, alignment: pick.photo.gridAlignment) }
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(pick.season.label)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.text2)
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: summary.seasons.count < 4 ? 90 : .infinity)
                    .accessibilityLabel(L("\(pick.season.label)の1枚", "\(pick.season.label) photo"))
                }
            }
        }
    }

    private var monthsGrid: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(L("毎月の1枚", "One photo a month"))
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: 4), spacing: 10) {
                ForEach(summary.months) { pick in
                    NavigationLink {
                        PhotoDetailView(photo: pick.photo, fromPublicFeed: LikedPhotos.fromPublicFeed(publicPhotos)(pick.photo),
                                        context: summary.months.map(\.photo))
                    } label: {
                        VStack(spacing: JPSpace.xxs) {
                            Color.clear
                                .aspectRatio(1, contentMode: .fit)
                                .overlay { RemoteImage(url: pick.photo.gridImageURL, alignment: pick.photo.gridAlignment) }
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(pick.label)
                                .font(JPFont.caption)
                                .foregroundStyle(WebTheme.text2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("\(pick.label)の1枚", "\(pick.label) photo"))
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("yearRecap.months")
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            HStack(spacing: 10) {
                Button { Task { await run(.story) } } label: {
                    label(SendSheetLayout.storyLabel, for: .story)
                }
                .jpPillButton(.primary)
                .accessibilityIdentifier("yearRecap.story")
                Button { Task { await run(.save) } } label: {
                    label(L("画像を保存", "Save image"), for: .save)
                }
                .jpPillButton(.outline)
                .accessibilityIdentifier("yearRecap.save")
            }
            .disabled(progress.working != nil)
            if let failed = progress.failed {
                JPFailureBand(title: YearRecapProgress.title(failed),
                              reason: L("写真を読み込めませんでした。通信を確かめてください", "Couldn't load the photos. Check your connection."),
                              isBusy: progress.working != nil, identifier: "yearRecap.failed") {
                    Task { await run(failed) }
                }
            }
        }
        .padding(.top, JPSpace.xxs)
    }

    private func label(_ text: String, for action: Action) -> some View {
        ZStack {
            Text(text).opacity(progress.working == action ? 0 : 1)
            if progress.working == action { ProgressView().tint(action == .story ? .black : .white) }
        }
        .frame(maxWidth: .infinity)
    }

    /// 絵を作り（1度だけ）、ストーリーの作る画面を開くか、端末の写真に保存する
    private func run(_ action: Action) async {
        guard progress.begin(action) else { return }
        defer { progress.end() }
        let made = await renderedData()
        progress.prepared(made != nil)
        guard let data = made else { return }
        switch action {
        case .story:
            storySeed = StoryComposerSeed(photo: data, text: "")
        case .save:
            let outcome = await PhotoSaveCenter.shared.save([.photo(data)], key: "recap", from: .recap)
            switch outcome {
            case .saved:
                toasts.show(L("写真に保存しました", "Saved to Photos"))
            case .denied:
                break
            case .restricted:
                toasts.show(ComposeGuide.message(for: outcome), kind: .failure)
            case .failed:
                toasts.show(L("保存できませんでした。もう一度お試しください", "Couldn't save. Please try again."), kind: .failure,
                            actionTitle: L("もう一度", "Try again")) {
                    Task { await run(.save) }
                }
            }
        }
    }

    private func renderedData() async -> Data? {
        if let rendered { return rendered }
        // まとめは自分の写真から作るが、絵に描く前に持ち主をもう一度確かめる（人の写真を自分の物に入れない）
        guard let lead, PhotoOwnership.isMine(photo: lead, me: auth.userId) else { return nil }
        let lines = YearRecapStoryCard.Lines(summary)
        async let bestData: Data? = Self.load(lead.detailImageURL ?? lead.gridImageURL)
        var loaded: [Data?] = []
        for pick in summary.seasons {
            loaded.append(PhotoOwnership.isMine(photo: pick.photo, me: auth.userId) ? await Self.load(pick.photo.gridImageURL) : nil)
        }
        let seasons = loaded
        guard let best = await bestData else { return nil }
        let data = await Task.detached(priority: .userInitiated) {
            YearRecapStoryCard.render(lines, best: best, seasons: seasons)
        }.value
        rendered = data
        return data
    }

    private static func load(_ url: URL?) async -> Data? {
        guard let url else { return nil }
        return await TripBookCardRenderer.coverData(url)
    }
}

/// 今年の旅の2つの操作の進み具合（2026-12-27 判断、札 #1099）。止まった操作を覚え、「もう一度」は同じ操作をやり直す
struct YearRecapProgress: Equatable {
    enum Action: Equatable { case story, save }

    private(set) var working: Action?
    private(set) var failed: Action?

    /// 始める。動いている間は断る。同じ操作のやり直しの間は失敗の帯を残し、下の中身を動かさない
    mutating func begin(_ action: Action) -> Bool {
        guard working == nil else { return false }
        working = action
        if failed != action { failed = nil }
        return true
    }

    /// 絵を作れたか
    mutating func prepared(_ ok: Bool) { failed = ok ? nil : working }

    mutating func end() { working = nil }

    static func title(_ action: Action) -> String {
        switch action {
        case .story: return L("ストーリーを作れませんでした", "Couldn't make the story")
        case .save: return L("画像を保存できませんでした", "Couldn't save the image")
        }
    }
}
