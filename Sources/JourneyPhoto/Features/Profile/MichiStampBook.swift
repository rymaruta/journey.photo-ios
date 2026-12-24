import SwiftUI
import UIKit

/// スタンプ帳の「道の駅」の段（札 #829・2026-12-06 owner 承認の案の頁 v6・案 C）。
///
/// - 入口: スタンプ帳の表紙の下の紙の段（`MichiStampCoverBlock`）。押した数と県の数、最近の4つの枠と「撮る」
/// - 頁: 1つの県が1頁で、その県の全部の駅の枠が先に並ぶ（`MichiPrefecturePage`）。押した所が埋まる。
///   横に送る・見出しの左右の矢印・右上の「全国」でめくる。全国の頁は日本の形に寄せた県のタイル（`MichiNationalPage`）
/// - 色: 紙はスタンプ帳と同じクリームの紙と墨の字（`StampPaper`・`StampInk`）。国の帳面の色や体裁は使わない。
///   真鍮は黒い地の上だけ（全国の頁のタイル、ボタン、知らせの点）。新しく押した枠は、紙の上に真鍮を置かず枠の中を少し明るくする
/// - 本人だけ。共有・保存（書き出し）の道は置かない
/// - 2026-12-13（ひゃんさん「最高で最強にして」）: まだの駅の枠を押すと場所と経路の札（`MichiStationSheet`）。
///   県の駅をすべて押すと見出しに朱の「制覇」の判（`MichiCompleteSeal`）。押した直後の知らせに節目（`MichiMilestone`）
enum MichiBookStart: Hashable, Identifiable {
    case national
    case prefecture(String)

    var id: String {
        switch self {
        case .national: return "national"
        case .prefecture(let name): return name
        }
    }
}

// MARK: - 入口（スタンプ帳の表紙の下）

/// スタンプ帳の表紙の下の「道の駅」の紙の段
struct MichiStampCoverBlock: View {
    @ObservedObject private var store = MichiStampStore.shared
    let open: (MichiBookStart) -> Void
    let take: () -> Void

    private let stations = MichiStations.bundled
    private let columns = Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: 5)

    var body: some View {
        StampPaper(bottom: JPSpace.s) {
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Button { open(store.ledger.latestPrefecture(stations: stations).map(MichiBookStart.prefecture) ?? .national) } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(MichiStampText.section)
                            .font(JPFont.rowTitle)
                        Spacer(minLength: JPSpace.xs)
                        if store.readFailed {
                            // 読めなかったときに「0」を出さない
                            Text("—").font(JPFont.number(JPTypeScale.headline, weight: .semibold, relativeTo: .headline))
                        } else {
                            MichiCounts(stations: store.ledger.known(stations).count,
                                        prefectures: store.ledger.prefectures(stations: stations).count)
                        }
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, JPSpace.xxs)
                    .frame(minHeight: JPHeight.secondaryButton)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("stampBook.michi")
                if store.readFailed {
                    MichiReadFailedBand()
                } else if store.ledger.isEmpty {
                    Text(MichiStampText.coverDetail)
                        .font(JPFont.caption)
                        .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, JPSpace.xxs)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: JPSpace.xs) {
                    ForEach(store.ledger.recent(4)) { record in
                        if let station = stations.station(record.stationId) {
                            Button { open(.prefecture(station.prefecture)) } label: {
                                MichiFrameCell(station: station, record: record, showsNumber: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    MichiTakeTile(action: take)
                }
            }
        }
    }
}

/// 「12駅　3県」。数は SF の等幅数字で大きく、単位は小さく（表紙の数と同じ形）
struct MichiCounts: View {
    let stations: Int
    let prefectures: Int

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: JPSpace.xxs) {
            Text("\(stations)").font(JPFont.number(JPTypeScale.headline, weight: .semibold, relativeTo: .headline))
            Text(L("駅", stations == 1 ? "station" : "stations")).font(JPFont.caption)
                .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
            Text("\(prefectures)").font(JPFont.number(JPTypeScale.headline, weight: .semibold, relativeTo: .headline))
                .padding(.leading, JPSpace.xs)
            Text(StampBookText.prefectureUnit(prefectures)).font(JPFont.caption)
                .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("\(stations)駅、\(prefectures)か所", "\(stations) stations in \(prefectures) prefectures"))
    }
}

/// 「撮る」の枠（入口の段の最後）
private struct MichiTakeTile: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                VStack(spacing: JPSpace.xxs) {
                    Image(systemName: "camera")
                        .font(.system(size: 18, weight: .medium))
                    Text(MichiStampText.take)
                        .font(JPFont.caption.weight(.semibold))
                }
                .foregroundStyle(StampInk.swiftUIColor(StampInk.paper))
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(StampInk.swiftUIColor(StampInk.sumi), in: RoundedRectangle(cornerRadius: 8))
                // 名前の行と高さをそろえる（枠の下の2行分）
                Color.clear.frame(height: MichiFrameCell.nameHeight)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MichiStampText.takeStamp)
        .accessibilityIdentifier("stampBook.michi.take")
    }
}

/// 台帳を読めなかったときの一行（紙の上なので墨の字）
private struct MichiReadFailedBand: View {
    @ObservedObject private var store = MichiStampStore.shared

    var body: some View {
        HStack(spacing: JPSpace.xs) {
            Text(MichiStampText.readFailedTitle)
                .font(JPFont.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(L("もう一度", "Try again")) { store.reload() }
                .font(JPFont.caption.weight(.semibold))
                .frame(minHeight: JPHeight.secondaryButton)
                .accessibilityIdentifier("stampBook.michi.retry")
        }
        .foregroundStyle(StampInk.swiftUIColor(StampInk.sumi))
        .padding(.horizontal, JPSpace.xxs)
    }
}

// MARK: - 1つの枠

/// 台帳の1つの枠。まだの枠は点線の空の枠に薄い番号と明朝の駅の名前、押した枠は切り出したスタンプを
/// 枠からはみ出し気味に、駅ごとに傾きと位置を少し変えて押す（案の頁の決まり）
struct MichiFrameCell: View {
    let station: MichiStation
    let record: MichiStampRecord?
    var showsNumber = true
    /// 新しく押した（枠の中を少し明るくする）
    var fresh = false
    /// 押す動きを付ける（遅らせる秒）。nil なら動かさない
    var landingDelay: Double?
    /// 押す動きが終わった（頁はその駅を動かす一覧から外す。縦に送って戻っても繰り返さない）
    var onLanded: ((String) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sink = false
    @State private var wobble = 0.0
    /// インクの見える割合。**初めの値は `landingDelay` から決める**（動かす枠は 0 から始め、出た一瞬に全部が見えてから消える
    /// ちらつきを出さない・2026-12-06 確かめ役の指摘）
    @State private var reveal: CGFloat

    init(station: MichiStation, record: MichiStampRecord?, showsNumber: Bool = true, fresh: Bool = false,
         landingDelay: Double? = nil, onLanded: ((String) -> Void)? = nil) {
        self.station = station
        self.record = record
        self.showsNumber = showsNumber
        self.fresh = fresh
        self.landingDelay = landingDelay
        self.onLanded = onLanded
        _reveal = State(initialValue: Self.initialReveal(landingDelay: landingDelay, hasRecord: record != nil))
    }

    /// 動かす枠は見えないところから（0）、それ以外は全部見える（1）
    static func initialReveal(landingDelay: Double?, hasRecord: Bool) -> CGFloat {
        landingDelay != nil && hasRecord ? 0 : 1
    }

    /// 名前の2行分の高さ（枠の下）
    nonisolated static let nameHeight: CGFloat = 34

    private static let dash = StampInk.swiftUIColor(0x706046)
    private static let numberInk = StampInk.swiftUIColor(0x605038)
    private static let emptyName = StampInk.swiftUIColor(0x7A6D58)

    var body: some View {
        VStack(spacing: 2) {
            box
            Text(station.name)
                .font(JPFont.display(12, relativeTo: .caption))
                .foregroundStyle(record == nil ? Self.emptyName : StampInk.swiftUIColor(StampInk.sumi))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(1)
                .frame(maxWidth: .infinity, minHeight: Self.nameHeight, alignment: .top)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(record.map { MichiStampText.frameAccessibility(station, day: $0.day) }
                            ?? MichiStampText.emptyFrameAccessibility(station))
        .accessibilityIdentifier("michi.frame.\(station.id)")
        .onAppear { land() }
    }

    private var box: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(fresh ? AnyShapeStyle(RadialGradient(colors: [Color.white.opacity(0.75), Color.white.opacity(0)],
                                                            center: .center, startRadius: 0, endRadius: 40))
                            : AnyShapeStyle(Color.clear))
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Self.dash.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            Circle()
                .strokeBorder(Self.dash.opacity(0.2), lineWidth: 1)
                .background(Circle().fill(Self.dash.opacity(0.035)))
                .scaleEffect(0.6)
                .opacity(record == nil ? 1 : 0.5)
            if showsNumber {
                Text("\(station.number)")
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(Self.numberInk.opacity(0.42))
                    .padding(.leading, 4)
                    .padding(.top, 2)
            }
            if let record {
                MichiStampInk(record: record, station: station)
                    .scaleEffect(1.32)
                    .rotationEffect(.degrees(StampLayout.tilt(station.id) * 0.8 + wobble))
                    .offset(x: Self.jitter(station.id, 0), y: Self.jitter(station.id, 1))
                    // 動きを減らす設定では、いつも全部見せる（すぐ枠に入れる）
                    .mask { InkRevealMask(progress: reduceMotion ? 1 : reveal).fill(Color.black, style: FillStyle(eoFill: true)) }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .scaleEffect(sink ? 0.955 : 1)
        .offset(y: sink ? 1.5 : 0)
    }

    /// 駅ごとに少しずらす（-3〜3pt）
    static func jitter(_ id: String, _ axis: UInt32) -> CGFloat {
        CGFloat(Int((StampLayout.hash(id) >> (axis * 8)) % 7) - 3)
    }

    /// 押した瞬間（案の頁の約 0.6 秒）: 枠が少し沈み、離すとインクが外から内へ現れ、小さく揺れて止まる。
    /// 動きを減らす設定では、動かさずにすぐ枠に入れる
    private func land() {
        guard let delay = landingDelay, record != nil else { return }
        guard !reduceMotion else {
            onLanded?(station.id)
            return
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            withAnimation(.easeOut(duration: 0.1)) { sink = true }
            withAnimation(.timingCurve(0.3, 0.7, 0.3, 1, duration: 0.5).delay(0.1)) { reveal = 1 }
            for (wait, value) in [(0.13, nil), (0.1, -1.4), (0.1, 0.9), (0.1, -0.35), (0.1, 0.0)] as [(Double, Double?)] {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if let value {
                    withAnimation(.easeInOut(duration: 0.1)) { wobble = value }
                } else {
                    withAnimation(.easeOut(duration: 0.13)) { sink = false }
                }
            }
            onLanded?(station.id)
        }
    }
}

/// インクが外から内へ現れる形（四角から丸を抜く。丸が小さくなるほど見える所が増える）
struct InkRevealMask: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = max(0, 1 - progress) * hypot(rect.width, rect.height) / 2
        var path = Path()
        path.addRect(rect)
        if radius > 0 {
            path.addEllipse(in: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: radius * 2, height: radius * 2))
        }
        return path
    }
}

/// 押したスタンプの絵。切り出した絵（無ければ撮った写真）を紙に重ねて（乗算）出す。
/// 絵の無い記録（画面写真の見本）は、地方の朱肉の色で二重の丸と駅の名前の印を描く
struct MichiStampInk: View {
    let record: MichiStampRecord
    let station: MichiStation
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blendMode(.multiply)
            } else {
                MichiSampleMark(name: station.name, prefecture: station.prefecture)
            }
        }
        .task(id: record.stampFile ?? record.photoFile) {
            let url = MichiStampStore.shared.stampURL(record) ?? MichiStampStore.shared.photoURL(record)
            image = await MichiImageLoader.load(url, side: 240)
        }
    }
}

/// 絵の無い記録の印（見本だけ）。実在の図柄は描かない
private struct MichiSampleMark: View {
    let name: String
    let prefecture: String

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let ink = StampInk.swiftUIColor(StampInk.color(prefecture: prefecture))
            ZStack {
                Circle().strokeBorder(ink, lineWidth: side * 0.035)
                Circle().strokeBorder(ink, lineWidth: side * 0.012).padding(side * 0.07)
                Text(name)
                    .font(Font.custom(JPFont.displayName, fixedSize: side * 0.15))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink)
                    .padding(side * 0.18)
            }
            .frame(width: side, height: side)
            .opacity(0.85)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// 端末の絵を、画面の処理の外で縮めて読む
enum MichiImageLoader {
    static func load(_ url: URL?, side: CGFloat) async -> UIImage? {
        guard let url else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
            return image.preparingThumbnail(of: CGSize(width: side * 3, height: side * 3)) ?? image
        }.value
    }
}

// MARK: - 頁（県ごと・全国）

/// 道の駅の頁。全国 → 北海道 → … → 沖縄県の順にめくる
struct MichiStampBookView: View {
    let start: MichiBookStart
    /// 押したばかりの駅（押す動きを付ける）
    var landing: [String] = []
    /// 上に出す知らせ（「2つのスタンプを押しました」）
    var notice: String?
    /// 知らせの2行目に出す節目（「山梨県の21駅をすべて押しました」・2026-12-13）
    var milestone: MichiMilestone?
    /// 聞く画面（シート）の中で開いたときの閉じ方（左上に「閉じる」を置き、シートごと閉じる）
    var close: (() -> Void)?

    @ObservedObject private var store = MichiStampStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    @State private var turn = 0.0
    @State private var turnForward = true
    @State private var opened: MichiStation?
    @State private var shownNotice: String?
    @State private var camera = false
    @State private var library = false
    @State private var landed = 0
    /// 押す動きを付ける駅（初めて開いた頁だけ。動いた駅は外す。めくって戻っても、縦に送って戻っても動かさない）
    @State private var landingIds: Set<String> = []
    /// 新しく押した駅（枠の中を少し明るくする。頁をめくるまで）
    @State private var freshIds: Set<String> = []
    @State private var began = false
    @State private var showsMap = false
    /// 開いている駅の札（まだの駅の枠・次に寄れる駅の行）
    @State private var peeked: MichiStation?
    /// 節目の手ざわり（強い節目は「成功」の振動）
    @State private var celebrated = 0

    private let stations = MichiStations.bundled
    /// 頁の並び（0 が全国）
    private static let pages = [nil] + RegionList.prefectures.map { Optional($0) }
    /// 左の端の、めくりに使わない幅（iPhone の「戻る」の指の操作の幅）
    private static let edgeGuard: CGFloat = 32

    var body: some View {
        ScrollView {
            // 読めなかったときは、0 や「まだ」を正しい数のように見せず、先に断りと「もう一度」を出す
            if store.readFailed {
                ErrorBanner(title: MichiStampText.readFailedTitle, message: MichiStampText.readFailedNote) { store.reload() }
                    .padding(.horizontal, ProfileV2.gutter)
                    .padding(.top, JPSpace.xs)
                    .accessibilityIdentifier("michi.book.readFailed")
            }
            Group {
                if let prefecture = Self.pages[page] {
                    MichiPrefecturePage(prefecture: prefecture, ledger: store.ledger, stations: stations,
                                        number: page, isLast: page == Self.pages.count - 1,
                                        landing: landingIds, order: landing, fresh: freshIds,
                                        sealLanding: sealLanding(prefecture), flip: flip,
                                        open: { opened = $0 }, peek: { peeked = $0 }, landed: { landingIds.remove($0) })
                } else {
                    MichiNationalPage(ledger: store.ledger, stations: stations, readFailed: store.readFailed,
                                      open: { go(to: Self.pages.firstIndex(of: $0) ?? 0) },
                                      peek: { peeked = $0 })
                }
            }
            .rotation3DEffect(.degrees(turn), axis: (x: 0, y: 1, z: 0),
                              anchor: turnForward ? .leading : .trailing, perspective: 0.6)
            .opacity(1 - abs(turn) / 26 * 0.7)
            // 全国の頁はタイルを 44pt 以上にするため、左右を詰める（`MichiNationalPage.pagePadding`）
            .padding(.horizontal, page == 0 ? MichiNationalPage.pagePadding : ProfileV2.gutter)
            .padding(.top, JPSpace.xs)
            .padding(.bottom, JPSpace.m)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let dx = value.translation.width
            // 左の端から右へ払うのは iPhone の「戻る」。めくりには使わない（ぶつけない）
            guard value.startLocation.x > Self.edgeGuard || dx < 0 else { return }
            guard abs(dx) > 40, abs(dx) > abs(value.translation.height) * 1.5 else { return }
            flip(dx < 0 ? 1 : -1)
        })
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .overlay(alignment: .top) {
            if let shownNotice {
                MichiNotice(text: shownNotice, detail: milestone?.text)
                    .padding(.horizontal, JPSpace.xs).padding(.top, JPSpace.xxs)
            }
        }
        .webScreen()
        .navigationTitle(MichiStampText.section)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(close != nil)
        .toolbar {
            if let close {
                ToolbarItem(placement: .cancellationAction) { SheetCloseButton(action: close) }
            }
            if page != 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(MichiStampText.national) { go(to: 0) }
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityIdentifier("michi.national")
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(MichiStampText.map) { showsMap = true }
                        .foregroundStyle(WebTheme.accent)
                        .accessibilityIdentifier("michi.map")
                }
            }
        }
        .navigationDestination(isPresented: $showsMap) { MichiStampMapView() }
        .navigationDestination(item: $opened) { station in MichiStampDetailView(stationId: station.id) }
        .sheet(item: $peeked) { station in
            MichiStationSheet(station: station, take: { takeAfterClosing() })
                .jpSheetDetents([.medium, .large])
        }
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
        .sensoryFeedback(.success, trigger: celebrated)
        .michiStampCapture(camera: $camera, library: $library)
        .onAppear(perform: begin)
        .accessibilityIdentifier("michi.book")
    }

    private func begin() {
        guard !began else { return }
        began = true
        if case .prefecture(let name) = start { page = Self.pages.firstIndex(of: name) ?? 0 }
        landingIds = Set(landing)
        freshIds = Set(landing)
        if !landing.isEmpty { landed += 1 }
        guard let notice else { return }
        shownNotice = notice
        Task { @MainActor in
            // 強い節目（制覇・数の節目）は、スタンプが枠に入ったあとにもう一度「成功」の振動
            if milestone?.isBig == true {
                try? await Task.sleep(nanoseconds: 700_000_000)
                celebrated += 1
            }
            try? await Task.sleep(nanoseconds: milestone == nil ? 4_000_000_000 : 5_000_000_000)
            withAnimation(.easeOut(duration: 0.24)) { shownNotice = nil }
        }
    }

    /// その県の制覇の判を押す動きを付けるか（いま押して、その県をすべて押したとき）
    private func sealLanding(_ prefecture: String) -> Bool {
        switch milestone {
        case .completed(let name, _): return name == prefecture && !landing.isEmpty
        case .allJapan: return !landing.isEmpty && landing.contains { stations.station($0)?.prefecture == prefecture }
        default: return false
        }
    }

    /// 駅の札を閉じてから、撮る画面を開く（2つの画面を同時に出さない）
    private func takeAfterClosing() {
        peeked = nil
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 450_000_000)
            camera = true
        }
    }

    private func flip(_ step: Int) {
        go(to: page + step)
    }

    /// 頁をめくる（紙が背から返る短い動き。動きを減らす設定では止める）
    private func go(to index: Int) {
        guard Self.pages.indices.contains(index), index != page else { return }
        turnForward = index > page
        page = index
        landingIds = []
        freshIds = []
        guard !reduceMotion else { return }
        turn = turnForward ? -26 : 26
        withAnimation(.easeOut(duration: 0.34)) { turn = 0 }
    }

    /// 下の帯: 「スタンプを撮る」と写真から選ぶ、断りの文。知らせはこの帯の上に出る（`keepsToastsAbove()`）
    private var bottomBar: some View {
        VStack(spacing: JPSpace.xs) {
            HStack(spacing: JPSpace.xs) {
                Button { camera = true } label: {
                    // 写真の無い画面の主ボタンは真鍮の塗りに墨（CLAUDE.md の owner の好み）
                    Label(MichiStampText.takeStamp, systemImage: "camera")
                        .jpPillButton(.accent)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("michi.take")
                Button { library = true } label: {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(WebTheme.foreground)
                        .frame(width: JPHeight.primaryButton, height: JPHeight.primaryButton)
                        .overlay(Circle().strokeBorder(WebTheme.line, lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("写真から選ぶ", "Choose a photo"))
                .accessibilityIdentifier("michi.library")
            }
            Text(MichiStampText.disclaimer)
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, ProfileV2.gutter)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
        .background(WebTheme.background)
        // 2026-12-16（頁28 案4）: 押したあとの知らせ（いつもは下から 116）が「スタンプを撮る」に重なっていた。帯の上に出す
        .keepsToastsAbove()
    }
}

/// 頁の上に出す知らせ（案の頁の形: 浮いた地に真鍮の点と白の字）
struct MichiNotice: View {
    let text: String
    /// 2行目の節目（黒い地の上なので真鍮）
    var detail: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Circle().fill(WebTheme.accent).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.foreground)
                if let detail {
                    Text(detail)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("michi.notice.milestone")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.vertical, JPSpace.s)
        .background(WebTheme.surface3, in: RoundedRectangle(cornerRadius: JPRadius.l))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.l).strokeBorder(WebTheme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("michi.notice")
    }
}

/// 県の頁。見出し（前の頁・県の名前と数・次の頁）、全部の駅の枠（5列）、頁の番号
struct MichiPrefecturePage: View {
    let prefecture: String
    let ledger: MichiStampLedger
    let stations: MichiStations
    /// 頁の番号（全国が 0）
    let number: Int
    let isLast: Bool
    /// まだ動かしていない駅
    let landing: Set<String>
    /// 押した順（2つ目は 0.2 秒遅らせる）
    let order: [String]
    let fresh: Set<String>
    /// 制覇の判を押す動きを付ける（いまその県をすべて押した）
    var sealLanding = false
    let flip: (Int) -> Void
    let open: (MichiStation) -> Void
    /// まだの駅の札を開く（2026-12-13。それまで空の枠は押しても何も起きなかった）
    let peek: (MichiStation) -> Void
    let landed: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: 5)

    var body: some View {
        let list = stations.stations(in: prefecture)
        let landingOrder = list.filter { order.contains($0.id) }.map(\.id)
        let have = ledger.count(in: prefecture, stations: stations)
        StampPaper(bottom: JPSpace.xs) {
            VStack(spacing: JPSpace.xs) {
                HStack {
                    turnButton(-1, label: MichiStampText.previousPage, symbol: "chevron.left")
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Text(prefecture)
                            .font(JPFont.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text(MichiStampText.countWithUnit(have, list.count))
                            .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                            .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
                        if !list.isEmpty, have == list.count {
                            MichiCompleteSeal(prefecture: prefecture, landing: sealLanding,
                                              delay: Double(landingOrder.count) * 0.2 + 0.6)
                        }
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 0)
                    turnButton(1, label: MichiStampText.nextPage, symbol: "chevron.right")
                        .disabled(isLast)
                        .opacity(isLast ? 0.3 : 1)
                }
                LazyVGrid(columns: columns, spacing: JPSpace.xs) {
                    ForEach(list) { station in
                        let record = ledger.record(station.id)
                        if record != nil {
                            Button { open(station) } label: {
                                MichiFrameCell(station: station, record: record, fresh: fresh.contains(station.id),
                                               landingDelay: landing.contains(station.id)
                                                   ? landingOrder.firstIndex(of: station.id).map { Double($0) * 0.2 } : nil,
                                               onLanded: landed)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("michi.stamp.\(station.id)")
                        } else {
                            Button { peek(station) } label: { MichiFrameCell(station: station, record: nil) }
                                .buttonStyle(.plain)
                                .accessibilityHint(L("場所と経路を見ます", "Shows where it is and how to get there"))
                                .accessibilityIdentifier("michi.empty.\(station.id)")
                        }
                    }
                }
                Text(MichiStampText.pageNumber(number))
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityIdentifier("michi.page.\(prefecture)")
    }

    private func turnButton(_ step: Int, label: String, symbol: String) -> some View {
        Button { flip(step) } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(StampInk.swiftUIColor(StampInk.sumi))
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 県の駅をすべて押した印（紙の上の朱の判。その県の朱肉の色の二重の縁と明朝の「制覇」）。
/// いま押してその県をすべて押したときは、スタンプが枠に入ったあとに上から押す動き（動きを減らす設定では止める）
struct MichiCompleteSeal: View {
    let prefecture: String
    var landing = false
    var delay = 0.6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Bool

    init(prefecture: String, landing: Bool = false, delay: Double = 0.6) {
        self.prefecture = prefecture
        self.landing = landing
        self.delay = delay
        _shown = State(initialValue: !landing)
    }

    var body: some View {
        let ink = StampInk.swiftUIColor(StampInk.color(prefecture: prefecture))
        Text(MichiStampText.completeSeal)
            .font(JPFont.display(13, relativeTo: .caption))
            .foregroundStyle(ink)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(ink, lineWidth: 1.5))
            .padding(2)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(ink.opacity(0.6), lineWidth: 0.75))
            .rotationEffect(.degrees(-8))
            .scaleEffect(shown ? 1 : 1.8)
            .opacity(shown ? 0.9 : 0)
            .accessibilityLabel(MichiStampText.completeAccessibility(prefecture))
            .accessibilityIdentifier("michi.complete.\(prefecture)")
            .onAppear {
                guard !shown else { return }
                guard !reduceMotion else {
                    shown = true
                    return
                }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.55).delay(delay)) { shown = true }
            }
    }
}
