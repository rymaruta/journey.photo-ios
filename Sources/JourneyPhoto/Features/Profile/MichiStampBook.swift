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
        .accessibilityLabel(L("\(stations)駅、\(prefectures)県", "\(stations) stations in \(prefectures) prefectures"))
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
            Text(L("道の駅のスタンプを読めませんでした", "Couldn\u{2019}t load your station stamps"))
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

    private let stations = MichiStations.bundled
    /// 頁の並び（0 が全国）
    private static let pages = [nil] + RegionList.prefectures.map { Optional($0) }
    /// 左の端の、めくりに使わない幅（iPhone の「戻る」の指の操作の幅）
    private static let edgeGuard: CGFloat = 32

    var body: some View {
        ScrollView {
            Group {
                if let prefecture = Self.pages[page] {
                    MichiPrefecturePage(prefecture: prefecture, ledger: store.ledger, stations: stations,
                                        number: page, isLast: page == Self.pages.count - 1,
                                        landing: landingIds, order: landing, fresh: freshIds, flip: flip,
                                        open: { opened = $0 }, landed: { landingIds.remove($0) })
                } else {
                    MichiNationalPage(ledger: store.ledger, stations: stations) { prefecture in
                        go(to: Self.pages.firstIndex(of: prefecture) ?? 0)
                    }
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
            if let shownNotice { MichiNotice(text: shownNotice).padding(.horizontal, JPSpace.xs).padding(.top, JPSpace.xxs) }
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
        .sensoryFeedback(.impact(weight: .light), trigger: landed)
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
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            withAnimation(.easeOut(duration: 0.24)) { shownNotice = nil }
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

    /// 下の帯: 「スタンプを撮る」と写真から選ぶ、断りの文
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
    }
}

/// 頁の上に出す知らせ（案の頁の形: 浮いた地に真鍮の点と白の字）
struct MichiNotice: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(WebTheme.accent).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(text)
                .font(JPFont.body)
                .foregroundStyle(WebTheme.foreground)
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
    let flip: (Int) -> Void
    let open: (MichiStation) -> Void
    let landed: (String) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: JPSpace.xs), count: 5)

    var body: some View {
        let list = stations.stations(in: prefecture)
        let landingOrder = list.filter { order.contains($0.id) }.map(\.id)
        StampPaper(bottom: JPSpace.xs) {
            VStack(spacing: JPSpace.xs) {
                HStack {
                    turnButton(-1, label: MichiStampText.previousPage, symbol: "chevron.left")
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: JPSpace.xs) {
                        Text(prefecture)
                            .font(JPFont.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text(MichiStampText.countWithUnit(ledger.count(in: prefecture, stations: stations), list.count))
                            .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                            .foregroundStyle(StampInk.swiftUIColor(StampInk.sumiSoft))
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
                            MichiFrameCell(station: station, record: nil)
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

/// 全国の頁: 日本の形に寄せた県のタイル（沖縄は左上に離す）。行った県は真鍮の縁と埋まり具合の棒
struct MichiNationalPage: View {
    let ledger: MichiStampLedger
    let stations: MichiStations
    let open: (String) -> Void

    /// 県 → [列, 行]（8列 × 12行・案の頁の並び）
    static let tiles: [String: (Int, Int)] = [
        "沖縄県": (0, 0), "北海道": (7, 0), "青森県": (7, 1), "秋田県": (6, 2), "岩手県": (7, 2), "石川県": (4, 3),
        "新潟県": (5, 3), "山形県": (6, 3), "宮城県": (7, 3), "福井県": (3, 4), "富山県": (4, 4), "長野県": (5, 4),
        "群馬県": (6, 4), "福島県": (7, 4), "島根県": (0, 5), "鳥取県": (1, 5), "兵庫県": (2, 5), "京都府": (3, 5),
        "岐阜県": (4, 5), "山梨県": (5, 5), "埼玉県": (6, 5), "栃木県": (7, 5), "山口県": (0, 6), "広島県": (1, 6),
        "岡山県": (2, 6), "大阪府": (3, 6), "滋賀県": (4, 6), "静岡県": (5, 6), "東京都": (6, 6), "茨城県": (7, 6),
        "愛媛県": (0, 7), "香川県": (1, 7), "徳島県": (2, 7), "奈良県": (3, 7), "愛知県": (4, 7), "神奈川県": (6, 7),
        "千葉県": (7, 7), "福岡県": (0, 8), "高知県": (1, 8), "和歌山県": (2, 8), "三重県": (3, 8), "佐賀県": (0, 9),
        "大分県": (1, 9), "長崎県": (0, 10), "熊本県": (1, 10), "宮崎県": (2, 10), "鹿児島県": (1, 11),
    ]
    /// タイルの高さと間。縦は中心どうしが 50pt（48 + 2）。横は 8 列なので幅いっぱいでも 50pt に届かない——
    /// 押し損ねても入れるよう、下に県の一覧（行）を置く（2026-12-06 確かめ役の指摘）
    static let tileHeight: CGFloat = 48
    static let gap: CGFloat = 2
    static let columnGap: CGFloat = 1
    /// 全国の頁の左右の余白（タイルを幅 375 の画面でも 44pt 以上にする）。字の段は内側に `textInset` を足す
    static let pagePadding: CGFloat = 4
    static let textInset: CGFloat = 12

    /// 1つのタイルの幅（頁の幅から）
    static func tileWidth(pageWidth: CGFloat) -> CGFloat {
        (pageWidth - pagePadding * 2 - columnGap * 7) / 8
    }

    /// 地方ごとの地の色（案の頁: 隣の地方と交互に少しだけ変えて、まとまりを見せる）
    static func regionFill(_ prefecture: String) -> Color {
        let index = PrefectureAreas.area(of: prefecture).flatMap { PrefectureAreas.all.firstIndex(of: $0) } ?? 0
        return StampInk.swiftUIColor(index % 2 == 0 ? 0x1B1B1F : 0x141417)
    }

    /// タイルの短い名前（「県」「府」「都」を外す。北海道はそのまま）
    static func shortName(_ prefecture: String) -> String {
        // 「道」で終わる北海道はそのまま（「県」「府」「都」だけを外す）
        guard let last = prefecture.last, "県府都".contains(last) else { return prefecture }
        return String(prefecture.dropLast())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(MichiStampText.national)
                    .font(JPFont.cardTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text(MichiStampText.countWithUnit(ledger.known(stations).count, stations.all.count))
                    .font(JPFont.mono(JPTypeScale.footnote, relativeTo: .footnote))
                    .foregroundStyle(WebTheme.text2)
            }
            .padding(.horizontal, Self.textInset)
            if ledger.isEmpty {
                Text(MichiStampText.emptyHint)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Self.textInset)
                    .accessibilityIdentifier("michi.empty")
            }
            HStack(spacing: JPSpace.m) {
                legend(MichiStampText.visited, fill: Self.onFill, border: WebTheme.accent.opacity(0.6))
                legend(MichiStampText.notYet, fill: StampInk.swiftUIColor(0x1C1C1F), border: .clear)
            }
            .padding(.horizontal, Self.textInset)
            GeometryReader { geo in
                let width = (geo.size.width - Self.columnGap * 7) / 8
                ZStack(alignment: .topLeading) {
                    ForEach(RegionList.prefectures, id: \.self) { prefecture in
                        if let position = Self.tiles[prefecture] {
                            tile(prefecture)
                                .frame(width: width, height: Self.tileHeight)
                                .offset(x: CGFloat(position.0) * (width + Self.columnGap),
                                        y: CGFloat(position.1) * (Self.tileHeight + Self.gap))
                        }
                    }
                }
            }
            .frame(height: Self.tileHeight * 12 + Self.gap * 11)
            // タイルの字は 12pt で固定の幅に収める（大きな文字の設定では下の行の一覧で読む）
            .dynamicTypeSize(...DynamicTypeSize.large)
            // 押し損ねても入れる、県の一覧（行の形）
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(MichiStampText.prefectureList)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityAddTraits(.isHeader)
                JPCard {
                    ForEach(Array(RegionList.prefectures.enumerated()), id: \.element) { index, prefecture in
                        if index > 0 { JPCardDivider() }
                        Button { open(prefecture) } label: {
                            JPRowLabel(title: prefecture,
                                       value: MichiStampText.countWithUnit(ledger.count(in: prefecture, stations: stations),
                                                                           stations.total(in: prefecture)))
                        }
                        .buttonStyle(JPRowButtonStyle())
                        .accessibilityIdentifier("michi.row.\(prefecture)")
                    }
                }
            }
            .padding(.top, JPSpace.s)
            Text(MichiStampText.credit(listAsOf: stations.listAsOf))
                .font(JPFont.caption)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Self.textInset)
                .accessibilityIdentifier("michi.credit")
        }
        .accessibilityIdentifier("michi.national.page")
    }

    private static let onFill = StampInk.swiftUIColor(0x2A241A)

    private func legend(_ text: String, fill: Color, border: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 4).fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(border, lineWidth: 1))
                .frame(width: 16, height: 16)
            Text(text).font(JPFont.caption).foregroundStyle(WebTheme.text2)
        }
        .accessibilityElement(children: .combine)
    }

    private func tile(_ prefecture: String) -> some View {
        let have = ledger.count(in: prefecture, stations: stations)
        let total = stations.total(in: prefecture)
        let on = have > 0
        return Button { open(prefecture) } label: {
            VStack(spacing: 0) {
                Text(Self.shortName(prefecture))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? WebTheme.foreground : WebTheme.text3)
                // 区切りは県の頁の見出しと同じ（細い空白の「12 / 128」）。北海道でも幅 44 に収まる
                Text(on ? MichiStampText.count(have, total) : "\(total)")
                    .font(JPFont.mono(12, relativeTo: .caption))
                    .foregroundStyle(on ? WebTheme.accent : WebTheme.text3)
                    .fixedSize()
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(on ? Self.onFill : Self.regionFill(prefecture), in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .bottomLeading) {
                if on, total > 0 {
                    GeometryReader { geo in
                        Rectangle().fill(WebTheme.accent)
                            .frame(width: max(geo.size.width * 0.08, geo.size.width * CGFloat(have) / CGFloat(total)), height: 4)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(on ? WebTheme.accent.opacity(0.6) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(MichiStampText.tileAccessibility(prefecture, have: have, total: total))
        .accessibilityIdentifier("michi.tile.\(prefecture)")
    }
}
