import SwiftUI
import UIKit
import MapKit

/// 経路の画面を開く頼み（「経路」を押した所 → `spotRoute(_:)`）
struct SpotRouteRequest: Identifiable {
    let id = UUID()
    let target: SpotRoute.Target
    /// もう分かっている Apple の地点（地図で押した地点）。あれば名前で探し直さない
    var found: SpotDirections.Found?

    init(_ target: SpotRoute.Target, found: SpotDirections.Found? = nil) {
        self.target = target
        self.found = found
    }

    /// 観光スポット。座標の無い行は nil（「経路」を出していない）
    /// - Parameter timeZone: 索引に時刻帯の無い行で、本文から分かったもの
    init?(spot: OfficialSpot, timeZone: String? = nil) {
        guard let coords = spot.coords else { return nil }
        self.init(SpotRoute.Target(name: spot.name, coords: coords, country: TripTravel.country(of: spot),
                                   timeZone: spot.timeZone ?? timeZone, slug: spot.slug))
    }
}

extension View {
    /// 「経路」から経路の画面を全画面で開く。観光スポットへの「経路」はどこから押しても同じ画面
    func spotRoute(_ request: Binding<SpotRouteRequest?>, onDismiss: (() -> Void)? = nil) -> some View {
        fullScreenCover(item: request, onDismiss: onDismiss) { SpotRouteView(request: $0) }
    }
}

/// 経路の画面（2026-12-23）。上に地図、下に車、電車など、歩きの時間と着く時刻。案内だけを Apple のマップに渡す。
/// 決まりは `SpotRoute`、問い合わせは `SpotRouteModel`
struct SpotRouteView: View {

    @StateObject private var model: SpotRouteModel
    @StateObject private var location = CurrentLocation()
    @EnvironmentObject private var connectivity: Connectivity
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize

    init(request: SpotRouteRequest) {
        _model = StateObject(wrappedValue: SpotRouteModel(
            target: request.target, found: request.found,
            fixture: SpotRouteFixture.current.map { SpotRouteFixture.sample($0, target: request.target) }))
    }

    var body: some View {
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let mapHeight = geo.size.height * mapShare(geo.size.height) + top
            VStack(spacing: 0) {
                SpotRouteMap(model: model, canvas: SpotRouteFrame.Canvas(width: geo.size.width, height: mapHeight, safeTop: top))
                    .frame(height: mapHeight)
                panel
                    .viewTypeBoundary()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(WebTheme.background)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background { WebTheme.background.ignoresSafeArea() }
        .overlay(alignment: .topLeading) { closeButton.viewTypeBoundary() }
        .onAppear {
            // 全画面でかぶせるだけなので、下の頁の「見どころを聞く」の声は自分では止まらない
            SpotTalkReader.shared.stop()
            if model.fixture == nil { location.locateIfAllowed() }
            sync()
            model.appear()
        }
        .onDisappear { model.disappear() }
        .onChange(of: location.state) { _, _ in sync() }
        .onChange(of: location.access) { _, access in
            // 設定で許可して戻ってきた。前に取れた位置が残っていても、古いことがあるので取り直す
            if access == .allowed, model.origin == nil { location.relocateIfAllowed() }
            refreshStale()
            sync()
        }
        .onChange(of: connectivity.isOffline) { _, _ in sync() }
        // 開いたまま置いて戻ってきた: 古い時間を出し続けない
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshStale()
            sync()
        }
        .accessibilityElement(children: .contain)
        // VoiceOver の「戻る」（2本指の Z）でも閉じられる
        .accessibilityAction(.escape) { dismiss() }
        .accessibilityIdentifier("spotRoute")
    }

    /// 時間が古ければ、許可済みのときだけ位置を取り直す。**許可は尋ねない**（尋ねるのは「現在地を使う」を押したときだけ）。
    /// 許可が無くなっていれば、続けて呼ぶ `sync()` で、モデルが古い時間を忘れて「現在地を使う」に戻る
    private func refreshStale() {
        if model.isStale(now: Date()) { location.relocateIfAllowed() }
    }

    private func sync() {
        model.update(place: SpotRoute.place(access: location.access, state: location.state), offline: connectivity.isOffline)
    }

    /// 地図の高さの割合。低い画面と大きな文字では、下の文字に広く譲る
    private func mapShare(_ height: CGFloat) -> CGFloat {
        if typeSize.isAccessibilitySize { return 0.28 }
        return height < 700 ? 0.42 : 0.47
    }

    /// 閉じる（全画面なので左上のガラスの ×）
    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .jpGlass(in: Circle())
                .cornerTapArea(.topLeading)
        }
        .buttonStyle(.plain)
        .padding(.leading, JPSpace.gutter)
        .padding(.top, JPSpace.xs)
        .accessibilityLabel(Labels.Common.close)
        .accessibilityIdentifier("spotRoute.close")
    }

    // MARK: - 下の段

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: JPSpace.l) {
                switch model.stage {
                case .locating, .times:
                    tiles.viewTypeBoundary()
                    // 着く時刻を1分ごとに直す
                    TimelineView(.everyMinute) { _ in times(now: model.now()).viewTypeBoundary() }
                case .checking:
                    EmptyView()
                case .needsLocation, .locationFailed, .offline, .far:
                    if let words = SpotRoute.words(model.stage) { wordsView(words) }
                }
            }
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, JPSpace.l)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons.viewTypeBoundary() }
    }

    // MARK: - 3つの札

    /// 大きな文字では縦に積む（3つ並べると「1時間12分」が入らない）
    @ViewBuilder
    private var tiles: some View {
        Group {
            if typeSize >= .xxLarge {
                VStack(spacing: JPSpace.xs) { ForEach(SpotRoute.modes, id: \.self) { tile($0).viewTypeBoundary() } }
            } else {
                HStack(spacing: JPSpace.xs) { ForEach(SpotRoute.modes, id: \.self) { tile($0).viewTypeBoundary() } }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("行き方", "Ways to get there"))
    }

    private func tile(_ mode: SpotRoute.Mode) -> some View {
        let picked = model.selected == mode
        let time = model.tile(mode)
        return Button { model.pick(mode) } label: {
            Group {
                if typeSize >= .xxLarge {
                    // 1行に入らない大きさの字では、名前の下に時間を置く（「1時間12分」を「…」で切らない）
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: JPSpace.s) {
                            tileName(mode)
                            Spacer(minLength: JPSpace.xs)
                            ZStack(alignment: .trailing) {
                                // いちばん長い時間の幅をいつも取る。出ている字だけで測ると、時間が届いた途端に
                                // 1行から2段に替わり、下の札がずれる
                                timeText(SpotRoute.duration(SpotRoute.widestSeconds), picked: picked).viewTypeBoundary().opacity(0)
                                tileTime(time, picked: picked).viewTypeBoundary()
                            }
                        }
                        VStack(alignment: .leading, spacing: JPSpace.xxs) {
                            HStack(spacing: JPSpace.s) { tileName(mode) }
                            tileTime(time, picked: picked, lines: 2).viewTypeBoundary()
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, JPSpace.m)
                    .padding(.vertical, JPSpace.s)
                } else {
                    VStack(spacing: JPSpace.xxs) {
                        Image(systemName: mode.symbol)
                            .font(.system(size: SpotDetailParts.actionIconSize))
                            .frame(height: 22)
                        Text(SpotRoute.label(mode)).font(JPFont.caption)
                        tileTime(time, picked: picked).viewTypeBoundary()
                    }
                    .padding(.vertical, JPSpace.s)
                }
            }
            .foregroundStyle(picked ? WebTheme.accentText : WebTheme.foreground)
            .frame(maxWidth: .infinity, minHeight: JPHeight.tallRow)
            // 写真の無い画面なので、選んだ札は真鍮の塗りに墨（色だけにせず、字も太くする）
            .background(picked ? WebTheme.accentFill : WebTheme.surface, in: RoundedRectangle(cornerRadius: JPRadius.m))
            .contentShape(RoundedRectangle(cornerRadius: JPRadius.m))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SpotRoute.spoken(mode, tile: time))
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("spotRoute.mode.\(mode.rawValue)")
    }

    /// 縦に積む札の、印と名前
    @ViewBuilder
    private func tileName(_ mode: SpotRoute.Mode) -> some View {
        Image(systemName: mode.symbol)
        Text(SpotRoute.label(mode)).font(JPFont.body)
    }

    /// 骨組みも「—」も時間と同じ字の高さ（札の大きさが動かない）
    private func tileTime(_ time: SpotRoute.Tile, picked: Bool, lines: Int = 1) -> some View {
        let text: String
        var pending = false
        switch time {
        case .time(let s): text = SpotRoute.duration(s)
        case .none: text = "—"
        case .pending:
            text = SpotRoute.duration(3600)
            pending = true
        }
        return timeText(text, picked: picked, lines: lines)
            .opacity(pending ? 0 : 1)
            .background { if pending { bone(picked: picked) } }
    }

    private func timeText(_ text: String, picked: Bool, lines: Int = 1) -> some View {
        Text(text)
            .font(JPFont.number(JPTypeScale.body, weight: picked ? .bold : .semibold, relativeTo: .subheadline))
            .lineLimit(lines)
            .minimumScaleFactor(WebTheme.minimumScale(forTextSize: JPTypeScale.body))
    }

    private func bone(picked: Bool) -> some View {
        RoundedRectangle(cornerRadius: JPRadius.xs)
            .fill(picked ? WebTheme.accentText.opacity(0.18) : Color.white.opacity(0.10))
    }

    // MARK: - 着く時刻と、その下の行

    @ViewBuilder
    private func times(now: Date) -> some View {
        if let mode = model.selected, let seconds = model.results.seconds(mode) {
            let zone = model.zone
            let band = SpotRoute.band(model.target, zone: zone, now: now)
            let arrival = SpotRoute.arrival(band: band, zone: zone, now: now, seconds: seconds)
            VStack(alignment: .leading, spacing: JPSpace.m) {
                wordsView(SpotRoute.Words(headline: arrival.headline, detail: arrival.detail))
                Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: JPSpace.s) {
                    if let leave = SpotRoute.leaveBy(band: band, now: now, seconds: seconds, mode: mode) {
                        row(leave, symbol: "sunset")
                    }
                    if mode == .transit {
                        row(SpotRoute.transitNote, symbol: "tram")
                    } else if let line = model.line {
                        row(SpotRoute.roadLine(meters: line.meters), symbol: "road.lanes")
                    } else if model.failed.contains(mode) {
                        row(SpotRoute.lineFailedNote, symbol: "exclamationmark.circle")
                        // 許可が無くなっている間は、押しても聞けない
                        if model.lost == nil { retryButton }
                    }
                    if model.usesRoughTarget {
                        row(SpotRoute.roughTargetNote, symbol: "mappin.circle")
                    }
                    if location.isApproximate { row(SpotRoute.roughOriginNote, symbol: "location.circle") }
                }
            }
        } else if let trouble = model.trouble, let mode = model.selected {
            VStack(alignment: .leading, spacing: JPSpace.s) {
                wordsView(SpotRoute.words(trouble, mode: mode))
                if trouble == .failed { retryButton }
            }
        } else {
            // 調べている間: 見出しと説明の骨組み
            VStack(alignment: .leading, spacing: JPSpace.xs) {
                Text(SpotArrival.headline("00:00")).font(JPFont.number(20, weight: .semibold, relativeTo: .title3))
                    .opacity(0).background { bone(picked: false) }
                Text(SpotRoute.roadLine(meters: 58_000)).font(JPFont.body).opacity(0).background { bone(picked: false) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("時間を調べています", "Loading times"))
        }
    }

    private func wordsView(_ words: SpotRoute.Words) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            Text(words.headline)
                .font(JPFont.number(20, weight: .semibold, relativeTo: .title3))
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("spotRoute.headline")
            if let detail = words.detail {
                Text(detail)
                    .font(JPFont.body)
                    .lineSpacing(3)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func row(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
                .foregroundStyle(WebTheme.foreground)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(WebTheme.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
        }
        .font(JPFont.body)
        .accessibilityElement(children: .combine)
    }

    private var retryButton: some View {
        Button { model.retry() } label: { Text(Labels.Common.retry).jpOutlineButton(.regular) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("spotRoute.retry")
    }

    // MARK: - 下のボタン

    /// 主ボタンは1つ（写真の無い画面なので真鍮）。現在地が要るときだけ、その下に「Apple のマップで開く」を線で足す
    private var buttons: some View {
        VStack(spacing: JPSpace.s) {
            switch model.stage {
            case .needsLocation(let denied):
                main(denied ? SpotRoute.openSettings : SpotRoute.useLocation, id: "spotRoute.useLocation") {
                    // 断っている人は、ここで `locate` しておくと、設定から戻ったときにそのまま取りにいく
                    location.locate()
                    if denied, let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                mapsButton(SpotRoute.openMaps, main: false)
            case .locationFailed:
                main(Labels.Common.retry, id: "spotRoute.retry") { location.locate() }
                mapsButton(SpotRoute.openMaps, main: false)
            case .checking, .locating, .offline, .far, .times:
                mapsButton(SpotRoute.mapsTitle(model.stage, mode: model.selected, trouble: model.trouble), main: true)
            }
        }
        .padding(.horizontal, JPSpace.gutter)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
        .background(WebTheme.background, ignoresSafeAreaEdges: .bottom)
    }

    private func main(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).jpPillButton(.main(onPhoto: false)) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }

    private func mapsButton(_ title: String, main: Bool) -> some View {
        Button { model.openMaps() } label: {
            Text(model.isOpening ? SpotRoute.openingMaps : title)
                .jpPillButton(main ? .main(onPhoto: false) : .outline, height: JPHeight.primaryButton)
        }
        .buttonStyle(.plain)
        .disabled(model.isOpening)
        .accessibilityHint(L("Apple のマップで開きます", "Opens in Apple Maps"))
        .accessibilityIdentifier("spotRoute.maps")
    }
}

extension SpotRouteView {
    /// 段と部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）。部品を足したらここにも足す
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = SpotRouteView
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("closeButton", D.type { (v: V) in v.closeButton }),
            ("panel", D.type { (v: V) in v.panel }),
            ("tiles", D.type { (v: V) in v.tiles }),
            ("tile", D.type { (v: V, a: SpotRoute.Mode) in v.tile(a) }),
            ("tileName", D.type { (v: V, a: SpotRoute.Mode) in v.tileName(a) }),
            ("tileTime", D.type { (v: V, a: SpotRoute.Tile, b: Bool) in v.tileTime(a, picked: b) }),
            ("timeText", D.type { (v: V, a: String, b: Bool) in v.timeText(a, picked: b) }),
            ("bone", D.type { (v: V, a: Bool) in v.bone(picked: a) }),
            ("times", D.type { (v: V, a: Date) in v.times(now: a) }),
            ("wordsView", D.type { (v: V, a: SpotRoute.Words) in v.wordsView(a) }),
            ("row", D.type { (v: V, a: String, b: String) in v.row(a, symbol: b) }),
            ("retryButton", D.type { (v: V) in v.retryButton }),
            ("buttons", D.type { (v: V) in v.buttons }),
            ("main", D.type { (v: V, a: String, b: String, c: @escaping () -> Void) in v.main(a, id: b, action: c) }),
            ("mapsButton", D.type { (v: V, a: String, b: Bool) in v.mapsButton(a, main: b) }),
        ]
    }
}
