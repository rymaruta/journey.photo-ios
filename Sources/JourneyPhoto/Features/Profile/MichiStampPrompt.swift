import SwiftUI
import PhotosUI
import UIKit

/// 道の駅のスタンプを「押しますか？」と聞く画面と、駅を選ぶ画面、写真を撮る・選ぶ口（札 #829・案の頁の案 C の流れ）。
///
/// 流れ（押す回数は案の頁の表どおり）:
/// - 投稿から（見開きに2つ）: 投稿する → スタンプ帳に押す（投稿に1回足す）
/// - 1つ読めなかった: … → 読めなかった行 → 候補の駅 → スタンプ帳に押す
/// - 字も場所も無い: … → 読めなかった行 → 県 → 駅 → スタンプ帳に押す（名前でも探せる）
/// - ページから撮る: スタンプを撮る → シャッター → スタンプ帳に押す
/// 「今回は押さない」を選べば何も変わらない。押したら、その県の頁を開いて枠に「ポン」と押す

// MARK: - 投稿のあとに出す受け口（RootView）

/// `RootView` の修飾子の鎖を伸ばさないよう、1つにまとめた受け口。投稿の画面・ほかの案内が閉じてから出す。
/// 30秒待っても出せなければ、知らせ「スタンプが写っています　見る」にする（全画面を割り込ませない・札 #628 と同じ考え）
struct MichiStampPromptHost: ViewModifier {
    @ObservedObject private var center = MichiStampPromptCenter.shared
    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    /// ほかの画面が出ていないか（`PostModalGate.trunkMayShow`）
    let mayShow: @MainActor () -> Bool

    @State private var offer: MichiStampPromptCenter.Offer?

    func body(content: Content) -> some View {
        content
            .onChange(of: center.requests) { _, _ in offerWhenIdle() }
            // 人が替わった（ログアウトを含む）: 前の人の聞く待ちを捨て、台帳をその人のものに替える
            .onChange(of: auth.userId) { _, userId in
                // 出ている聞く画面も閉じる（前の人の写真を次の人に見せない）
                offer = nil
                use(userId)
            }
            .task {
                use(auth.userId)
                // 画面写真の試験だけ: 聞く画面の見本を1回出す（Debug のみ）
                if offer == nil, let sample = PreviewSession.michiPromptSample(ownerId: auth.userId) { offer = sample }
            }
            .sheet(item: $offer) { offer in
                MichiStampReadSheet(offer: offer)
                    .sheetToasts(tabMoves: false, bottom: ToastPlacement.base)
                    .jpSheetDetents([.large])
            }
    }

    private func use(_ userId: String?) {
        center.noteUser(userId)
        if let sample = PreviewSession.michiStampSample {
            MichiStampStore.shared.useSample(sample, userId: userId)
        } else {
            MichiStampStore.shared.use(userId: userId)
        }
    }

    private func offerWhenIdle() {
        let owner = auth.userId
        Task { @MainActor in
            for _ in 0..<30 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard auth.userId == owner else { return }
                if mayShow(), offer == nil {
                    offer = center.consume(for: owner)
                    return
                }
            }
            guard let waiting = center.consume(for: owner), !waiting.items.isEmpty else { return }
            toasts.show(MichiStampText.found(waiting.items.count), kind: .info, actionTitle: L("見る", "View")) {
                guard auth.userId == owner, offer == nil else { return }
                offer = waiting
            }
        }
    }
}

// MARK: - 撮る・選ぶ口

extension View {
    /// 「スタンプを撮る」（カメラ）と「写真から選ぶ」。読んで、写っていれば聞く画面を出す
    func michiStampCapture(camera: Binding<Bool>, library: Binding<Bool>) -> some View {
        modifier(MichiStampCapture(camera: camera, library: library))
    }
}

struct MichiStampCapture: ViewModifier {
    @Binding var camera: Bool
    @Binding var library: Bool

    @EnvironmentObject private var auth: AuthStore
    @ToastSender private var toasts
    @State private var picked: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var offer: MichiStampPromptCenter.Offer?

    func body(content: Content) -> some View {
        content
            .photoSaveNotice(.stamp)
            .fullScreenCover(isPresented: $camera) {
                CameraPicker(savePlace: .stamp) { capture in
                    Task {
                        reading = true
                        // JPEG にするのは画面の処理の外で（約1200万画素・`CameraCapture.jpegData`）
                        let data = await Task.detached(priority: .userInitiated) { capture.jpegData() }.value
                        await read(data.map { ($0, nil, StampMoment.day(capture.capturedAt)) })
                    }
                }
                .ignoresSafeArea()
            }
            // カメラの無い端末（模擬機）は写真から選ぶ
            .onChange(of: camera) { _, wants in
                if wants, !CameraPicker.isAvailable {
                    camera = false
                    library = true
                }
            }
            .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: 1, matching: .images,
                          photoLibrary: .shared())
            .onChange(of: picked) { _, items in
                guard let item = items.first else { return }
                picked = []
                Task {
                    reading = true
                    let data = try? await item.loadTransferable(type: Data.self)
                    // 写真の位置と撮影日は原本から読む（`ImagePreparer`。位置は約1kmに丸めたもの・どこにも送らない）。画面の処理の外で
                    let loaded = await Task.detached(priority: .userInitiated) { () -> (Data, Photo.Coords?, String)? in
                        guard let data, let prepared = try? ImagePreparer.prepare(data: data, fileName: "stamp.jpg") else { return nil }
                        return (prepared.data, prepared.coords, prepared.takenOn ?? StampMoment.day(Date()))
                    }.value
                    await read(loaded)
                }
            }
            .overlay {
                if reading { MichiReadingCard() }
            }
            .sheet(item: $offer) { offer in
                MichiStampReadSheet(offer: offer)
                    .sheetToasts(tabMoves: false, bottom: ToastPlacement.base)
                    .jpSheetDetents([.large])
            }
    }

    /// 読む（写真の画素・位置・撮影日）。読めなかった写真は nil
    private func read(_ loaded: (Data, Photo.Coords?, String)?) async {
        reading = true
        defer { reading = false }
        guard let owner = auth.userId else { return }
        guard let loaded else {
            toasts.show(MichiStampText.readFailed, kind: .failure)
            return
        }
        let result = await MichiStampPromptCenter.shared.read(
            [.init(data: loaded.0, coords: loaded.1, day: loaded.2, photoId: nil)], ownerId: owner, posted: false)
        guard auth.userId == owner else { return }
        if let result, !result.items.isEmpty {
            offer = result
        } else {
            toasts.show(MichiStampText.notFoundInPhoto, kind: .info)
        }
    }
}

/// 読んでいる間の札（案の頁「スタンプを読んでいます」）
private struct MichiReadingCard: View {
    var body: some View {
        VStack(spacing: JPSpace.xs) {
            ProgressView()
                .tint(WebTheme.foreground)
            Text(MichiStampText.reading)
                .font(JPFont.rowTitle)
                .foregroundStyle(WebTheme.foreground)
            Text(MichiStampText.readingNote)
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .multilineTextAlignment(.center)
        }
        .padding(JPSpace.l)
        .frame(maxWidth: 300)
        .background(WebTheme.sheet, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("michi.reading")
    }
}

// MARK: - 押しますか？

/// 「スタンプが2つ写っています　スタンプ帳に押しますか？」。行ごとに読めた駅（読めなければ「読めませんでした」）。
/// 「スタンプ帳に押す」でその県の頁を開いて押す。「今回は押さない」で閉じる（何も変えない）
struct MichiStampReadSheet: View {
    let offer: MichiStampPromptCenter.Offer

    @ObservedObject private var store = MichiStampStore.shared
    @ToastSender private var toasts
    @Environment(\.dismiss) private var dismiss
    /// 行の番号 → 選んだ駅
    @State private var picks: [Int: MichiStation] = [:]
    @State private var choosing: MichiStampPromptCenter.Item?
    @State private var opened: Pressed?
    /// 押せなかったときの文（nil なら出さない）
    @State private var saveFailed: String?

    /// 押したあとに開く頁
    struct Pressed: Hashable, Identifiable {
        let prefecture: String
        let landing: [String]
        let notice: String
        /// 押して届いた節目（制覇・数の節目・はじめての県）
        var milestone: MichiMilestone?
        var id: String { landing.joined(separator: ",") }
    }

    private var finds: [MichiStampFind] { offer.items.map(\.find) }
    private var pressed: Set<String> { Set(store.ledger.records.map(\.stationId)) }
    private var toPress: [(index: Int, station: MichiStation)] {
        MichiStampAsk.pressing(finds, picks: picks, pressed: pressed)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: JPSpace.s) {
                    if let photo = offer.items.first?.photo { MichiFoundPhoto(data: photo, items: offer.items) }
                    VStack(spacing: JPSpace.xxs) {
                        Text(MichiStampText.found(offer.items.count))
                            .font(JPFont.stateTitle)
                            .foregroundStyle(WebTheme.foreground)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(MichiStampText.askPress)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text2)
                    }
                    .padding(.top, JPSpace.xs)
                    VStack(spacing: JPSpace.xs) {
                        ForEach(offer.items) { item in row(item) }
                    }
                    if let saveFailed {
                        ErrorBanner(message: saveFailed) { press() }
                            .accessibilityIdentifier("michi.read.failed")
                    }
                }
                .padding(.horizontal, JPSpace.l)
                .padding(.bottom, JPSpace.m)
            }
            // 主な操作は下に留める（行が多くても親指の届く所・人間工学の1）
            .safeAreaInset(edge: .bottom, spacing: 0) { actions }
            .webScreen()
            .navigationTitle(offer.posted ? MichiStampText.postedTitle : MichiStampText.photoTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
            }
            .navigationDestination(item: $opened) { result in
                MichiStampBookView(start: .prefecture(result.prefecture), landing: result.landing, notice: result.notice,
                                   milestone: result.milestone, close: { dismiss() })
            }
            .sheet(item: $choosing) { item in
                MichiStationPickSheet(candidates: candidates(item), disabled: pressed,
                                      noClue: candidates(item).isEmpty && item.near.isEmpty) { station in
                    picks[item.id] = station
                }
                .jpSheetDetents([.medium, .large])
            }
        }
        .accessibilityIdentifier("michi.read")
    }

    /// 下に留めるボタン: スタンプ帳に押す、今回は押さない
    private var actions: some View {
        VStack(spacing: JPSpace.xs) {
            // 写真のある画面の主ボタンは白（CLAUDE.md の owner の好み）
            Button(action: press) {
                Text(MichiStampText.press)
                    .jpPillButton(.primary)
                    .opacity(toPress.isEmpty ? StampBookEntry.disabledOpacity : 1)
            }
            .buttonStyle(.plain)
            .disabled(toPress.isEmpty)
            .accessibilityIdentifier("michi.read.press")
            Button(action: skip) {
                Text(MichiStampText.skip)
                    .jpOutlineButton(.regular, fullWidth: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("michi.read.skip")
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
        .background(WebTheme.background)
    }

    /// 今回は押さない。投稿のあとなら、聞いた駅を覚えて次からは聞かない（頁から撮れば押せる）
    private func skip() {
        if offer.posted {
            let ids = offer.items.compactMap { picks[$0.id] ?? $0.find.station }.map(\.id)
            store.skip(ids)
        }
        dismiss()
        toasts.show(MichiStampText.unchanged, kind: .info)
    }

    private func candidates(_ item: MichiStampPromptCenter.Item) -> [MichiStation] {
        switch item.find.kind {
        case .unread(let candidates): return candidates
        case .read(let station):
            // 読めた行を選び直す: 読めた駅と、その近くの駅
            return [station] + MichiStampMatcher.candidates(near: [station.coords] + item.near, day: item.day,
                                                            stations: .bundled, excluding: [station.id])
        }
    }

    private func row(_ item: MichiStampPromptCenter.Item) -> some View {
        let station = picks[item.id] ?? item.find.station
        let already = station.map { pressed.contains($0.id) } ?? false
        return Button { choosing = item } label: {
            HStack(spacing: JPSpace.s) {
                MichiThumb(data: item.stamp ?? item.photo, faint: station == nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(station?.inText ?? MichiStampText.unreadTitle)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                    Text(already ? MichiStampText.already
                         : station == nil ? MichiStampText.unreadNote
                         : picks[item.id] != nil ? MichiStampText.picked : station?.placeLine ?? "")
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if station != nil, !already {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text3)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, JPSpace.s)
            .padding(.vertical, JPSpace.xs)
            .frame(minHeight: JPHeight.tallRow)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.field)
                .strokeBorder(station == nil ? WebTheme.accent.opacity(0.5) : WebTheme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("押すと駅を選べます", "Tap to choose the station"))
        .accessibilityIdentifier("michi.read.row.\(item.id)")
    }

    private func press() {
        let today = StampMoment.day(Date())
        let items = toPress.map { pair -> MichiStampStore.Pressing in
            let item = offer.items[pair.index]
            return .init(stationId: pair.station.id, day: item.day ?? today, photoId: item.photoId,
                         stamp: item.stamp, photo: item.photo)
        }
        do {
            let done = try store.press(items)
            saveFailed = nil
            guard let first = done.first.flatMap({ MichiStations.bundled.station($0) }) else { return }
            let notice = done.count > 1 ? MichiStampText.pressedMany(done.count) : MichiStampText.pressedOne(first)
            let milestone = MichiMilestones.after(pressing: done, ledger: store.ledger, stations: MichiStations.bundled)
            opened = Pressed(prefecture: first.prefecture, landing: done, notice: notice, milestone: milestone)
        } catch {
            saveFailed = MichiStampText.writeFailed(error)
        }
    }
}

/// 写真と、読んだスタンプの所の枠（白の縁。写真の上には白しか置かない。枠だけで字は置かない）
private struct MichiFoundPhoto: View {
    /// 先頭の行の写真（枠はその写真の行だけ出す）
    let data: Data
    let items: [MichiStampPromptCenter.Item]
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .overlay {
                        GeometryReader { geo in
                            ForEach(items.filter { $0.source == items.first?.source }) { item in
                                let box = item.find.box
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(Color.white, lineWidth: 2)
                                    .frame(width: box.width * geo.size.width + 12, height: box.height * geo.size.height + 12)
                                    .position(x: box.midX * geo.size.width, y: box.midY * geo.size.height)
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.m))
            } else {
                RoundedRectangle(cornerRadius: JPRadius.m)
                    .fill(WebTheme.surface4)
                    .aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .frame(maxHeight: 260)
        .accessibilityHidden(true)
        .task {
            image = await Task.detached(priority: .userInitiated) { UIImage(data: data) }.value
        }
    }
}

/// 行の左の小さな絵（紙の地に切り抜き）
private struct MichiThumb: View {
    let data: Data?
    var faint = false
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            StampInk.swiftUIColor(StampInk.paper)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blendMode(.multiply)
                    .opacity(faint ? 0.3 : 1)
            }
        }
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
        .accessibilityHidden(true)
        .task {
            guard let data else { return }
            image = await Task.detached(priority: .userInitiated) {
                UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 144, height: 144))
            }.value
        }
    }
}

// MARK: - 駅を選ぶ

/// 「どの道の駅のスタンプですか？」。写真の場所の近くの駅、無ければ名前か県から探す
struct MichiStationPickSheet: View {
    let candidates: [MichiStation]
    /// もう押してある駅（選べない）
    let disabled: Set<String>
    /// 字も場所も無い（説明の一言を替える）
    var noClue = false
    let onPick: (MichiStation) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if candidates.isEmpty {
                    MichiStationSearch(note: noClue ? MichiStampText.noClue : MichiStampText.searchHint,
                                       disabled: disabled, pick: pick)
                } else {
                    ScrollView {
                        VStack(spacing: JPSpace.xs) {
                            Text(MichiStampText.nearPhoto)
                                .font(JPFont.footnote)
                                .foregroundStyle(WebTheme.text2)
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, JPSpace.xs)
                            ForEach(candidates) { station in
                                MichiStationRow(station: station, detail: station.placeLine,
                                                disabled: disabled.contains(station.id)) { pick(station) }
                            }
                            NavigationLink {
                                MichiStationSearch(note: MichiStampText.searchHint, disabled: disabled, pick: pick)
                            } label: {
                                Text(MichiStampText.searchOther)
                                    .jpOutlineButton(.regular, fullWidth: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.top, JPSpace.xs)
                            .accessibilityIdentifier("michi.pick.search")
                        }
                        .padding(.horizontal, JPSpace.l)
                        .padding(.vertical, JPSpace.m)
                    }
                }
            }
            .webScreen()
            .navigationTitle(MichiStampText.whichStation)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton() }
            }
        }
        .accessibilityIdentifier("michi.pick")
    }

    private func pick(_ station: MichiStation) {
        onPick(station)
        dismiss()
    }
}

/// 駅の1行（名前と所在地。もう押してある駅は選べない）
private struct MichiStationRow: View {
    let station: MichiStation
    let detail: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JPSpace.s) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(station.name)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.foreground)
                    Text(disabled ? MichiStampText.already : detail)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text3)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, JPSpace.s)
            .frame(minHeight: 56)
            .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.field))
            .overlay(RoundedRectangle(cornerRadius: JPRadius.field).strokeBorder(WebTheme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
            .opacity(disabled ? StampBookEntry.disabledOpacity : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier("michi.station.\(station.id)")
    }
}

/// 名前で探す・県から選ぶ
struct MichiStationSearch: View {
    let note: String
    let disabled: Set<String>
    let pick: (MichiStation) -> Void

    @State private var query = ""
    @State private var results: [MichiStation] = []

    /// 名前の鍵（初めて使うときに1回だけ作る）
    private static let keyed: [(station: MichiStation, key: String)] =
        MichiStations.bundled.all.map { ($0, MichiStampMatcher.key($0.name)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(note)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                JPTextField(MichiStampText.searchByName, text: $query)
                    .submitLabel(.search)
                    .accessibilityIdentifier("michi.search.field")
                if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    if results.isEmpty {
                        Text(MichiStampText.noResult)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .padding(.vertical, JPSpace.xs)
                    }
                    ForEach(results) { station in
                        MichiStationRow(station: station, detail: station.placeLine,
                                        disabled: disabled.contains(station.id)) { pick(station) }
                    }
                } else {
                    Text(MichiStampText.byPrefecture)
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.text2)
                        .padding(.top, JPSpace.s)
                    JPCard {
                        ForEach(Array(RegionList.prefectures.enumerated()), id: \.element) { index, prefecture in
                            if index > 0 { JPCardDivider() }
                            NavigationLink {
                                MichiPrefectureStations(prefecture: prefecture, disabled: disabled, pick: pick)
                            } label: {
                                JPRowLabel(title: prefecture,
                                           value: MichiStampText.stations(MichiStations.bundled.total(in: prefecture)))
                            }
                            .buttonStyle(JPRowButtonStyle())
                            .accessibilityIdentifier("michi.search.prefecture.\(prefecture)")
                        }
                    }
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.vertical, JPSpace.m)
        }
        .webScreen()
        .navigationTitle(MichiStampText.whichStation)
        .navigationBarTitleDisplayMode(.inline)
        // 打つたびに全部を絞らない: 打った字が変わったときだけ（`.task(id:)` は前の分を取り消す）
        .task(id: query) {
            let key = MichiStampMatcher.key(query)
            guard !key.isEmpty else {
                results = []
                return
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            results = Array(Self.keyed.filter { $0.key.contains(key) }.prefix(50).map(\.station))
        }
    }
}

/// 県の駅の一覧（枠の番号の順）
private struct MichiPrefectureStations: View {
    let prefecture: String
    let disabled: Set<String>
    let pick: (MichiStation) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: JPSpace.xs) {
                Text(MichiStampText.unreadNote)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .padding(.bottom, JPSpace.xs)
                ForEach(MichiStations.bundled.stations(in: prefecture)) { station in
                    MichiStationRow(station: station, detail: station.place, disabled: disabled.contains(station.id)) {
                        pick(station)
                    }
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.vertical, JPSpace.m)
        }
        .webScreen()
        .navigationTitle(MichiStampText.prefectureStations(prefecture))
        .navigationBarTitleDisplayMode(.inline)
    }
}
