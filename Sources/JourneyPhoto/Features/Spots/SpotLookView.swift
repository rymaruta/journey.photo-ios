import SwiftUI
import MapKit

/// 観光スポットの頁の「下見」の札。押すと全画面で開く（押す回数 1）。
/// **座標のあるスポットだけ**に置く（`SpotScreen.officialTiles`）
struct SpotLookEntry: View {

    let spot: OfficialSpot
    let coords: Photo.Coords

    @State private var showing = false

    var body: some View {
        Button {
            // 全画面でかぶせるだけなので、下の頁の声は自分では止まらない
            SpotTalkReader.shared.stop()
            showing = true
        } label: {
            SpotDetailParts.actionLabel(icon: "rotate.3d", title: SpotLook.entryTitle, filled: false, fillsHeight: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(SpotLook.entrySpoken(name: spot.name))
        .accessibilityHint(SpotLook.entryHint)
        .accessibilityIdentifier("spot.official.look")
        .fullScreenCover(isPresented: $showing) {
            SpotLookView(name: spot.name, coords: coords, category: spot.category)
        }
    }
}

/// 「下見」（2026-12-22）。空から見た立体の地図が、その場所のまわりをゆっくり1周する。
///
/// - 触ったら止まり、あとは自分で動かせる。「動きを減らす」の人には、傾けた止まった地図から始める
/// - Apple のマップに地上の写真がある所だけ「空から | 地上から」を出す（無い所では切り替えごと出さない）
/// - 名前と切り替えは下の段（`safeAreaInset`）に置き、Apple の地図のロゴと「リーガル」はその上に出る
/// - 閉じると画面ごと消えるので、動きも問い合わせも止まる（`.task` が取り消す）
struct SpotLookView: View {

    let name: String
    let coords: Photo.Coords
    let category: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var connectivity: Connectivity

    @State private var side: SpotLook.Side = .sky
    @State private var target: SpotLook.Target
    /// 場所と地上の写真を探し終えた。地図はここから回り始める
    @State private var settled = false
    /// 指で触った。「地上から」から戻っても、もう勝手に回さない
    @State private var touched = false
    @State private var ground: SpotLookAround.Found?
    /// 一度でも電波のある状態で開けた（`SpotLook.showsMap`）
    @State private var opened = false

    init(name: String, coords: Photo.Coords, category: String?) {
        self.name = name
        self.coords = coords
        self.category = category
        _target = State(initialValue: SpotLook.roughTarget(coords: coords, category: category))
    }

    private var showsMap: Bool { SpotLook.showsMap(offline: connectivity.isOffline, opened: opened) }

    var body: some View {
        Group {
            if showsMap {
                look.safeAreaInset(edge: .bottom, spacing: 0) { panel }
            } else {
                EmptyState(icon: JPStateIcon.offline, title: JPStateBand.offlineTitle, message: SpotLook.offlineMessage)
                    .frame(maxHeight: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("spotLook.offline")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) { closeButton }
        .background { Color.black.ignoresSafeArea() }
        .task(id: showsMap) { await prepare() }
    }

    /// 名前で探し直して真ん中を決め、その地点に地上の写真があるかを聞く。画面を閉じたら取り消される
    private func prepare() async {
        guard showsMap, !settled else { return }
        opened = true
        if let found = await SpotDirections.match(name: name, coords: coords) {
            guard !Task.isCancelled else { return }
            let place = found.item.placemark
            target = SpotLook.foundTarget(
                coords: Photo.Coords(lat: place.coordinate.latitude, lng: place.coordinate.longitude),
                category: category, measured: (place.region as? CLCircularRegion)?.radius)
        }
        if SpotLook.asksGround(target) {
            let scene = await SpotLookAround.scene(at: target.coords)
            guard !Task.isCancelled else { return }
            ground = scene
        }
        guard !Task.isCancelled else { return }
        settled = true
    }

    // MARK: - 地図と地上の写真

    @ViewBuilder
    private var look: some View {
        if side == .ground, let ground {
            // 空からの地図は組まない（隠れている間に動かさない）
            LookAroundPreview(initialScene: ground.scene)
                .accessibilityLabel(SpotLook.groundSpoken(name: name))
                .accessibilityIdentifier("spotLook.ground")
        } else {
            SpotLookSky(target: target, settled: settled, touched: $touched)
                .accessibilityLabel(SpotLook.skySpoken(name: name))
                .accessibilityIdentifier("spotLook.sky")
        }
    }

    // MARK: - 下の段

    private var panel: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            VStack(alignment: .leading, spacing: JPSpace.xxs) {
                Text(name)
                    .font(JPFont.screenTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(side.hint)
                    .font(JPFont.body)
                    .foregroundStyle(WebTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .jpPhotoTextShadow()
            if ground != nil {
                TravelStorySegment(items: SpotLook.Side.allCases, selection: side, label: \.label,
                                   groupLabel: SpotLook.switchLabel, idPrefix: "spotLook.side", select: { side = $0 })
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.top, JPSpace.xl)
        .padding(.bottom, JPSpace.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // 下へ黒く溶かして、明るい雪や海の上でも字を読めるようにする
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: ground != nil)
    }

    /// 閉じる（メダルやトランクを回す全画面と同じ形・右上）
    private var closeButton: some View {
        Button { dismiss() } label: {
            Image(systemName: "xmark")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .jpGlass(in: Circle())
                .cornerTapArea(.topTrailing)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 12)
        .padding(.top, 8)
        .accessibilityLabel(Labels.Common.close)
        .accessibilityIdentifier("spotLook.close")
    }
}

/// 空から見た立体の地図。回す動きは MapKit に1つだけ渡す（こちらでは毎コマ描き直さない・電池に優しく）
private struct SpotLookSky: View {

    let target: SpotLook.Target
    let settled: Bool
    @Binding var touched: Bool

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @State private var camera: MapCameraPosition
    @State private var spin = Spin()

    /// 動きの頼み。替わるたびに MapKit が新しい動きに入れ替える（`running` が false なら、その場で止める）
    private struct Spin: Equatable, Sendable {
        var count = 0
        var running = false
    }

    private struct SpinKey: Equatable {
        let settled: Bool
        let reduceMotion: Bool
    }

    init(target: SpotLook.Target, settled: Bool, touched: Binding<Bool>) {
        self.target = target
        self.settled = settled
        _touched = touched
        _camera = State(initialValue: Self.position(target))
    }

    /// 「動きを減らす」の人と、UI テスト（`SpotLook.stillArgument`・見本の `PreviewSession.reduceMotion`）
    private var reduceMotion: Bool {
        systemReduceMotion || PreviewSession.reduceMotion
            || SpotLook.isStill(arguments: ProcessInfo.processInfo.arguments)
    }

    var body: some View {
        let spin = self.spin
        Map(position: $camera) { }
            .mapStyle(.imagery(elevation: .realistic))
            .mapControls {
                // 回っている間ずっと出る方位磁針は消す（閉じるボタンと重なる）
                MapCompass().mapControlVisibility(.hidden)
            }
            // 指で動かすと MapKit がこの動きを外す（iOS 17 の決まり）
            .mapCameraKeyframeAnimator(trigger: spin) { start in
                KeyframeTrack(\MapCamera.heading) {
                    LinearKeyframe(spin.running ? SpotLook.heading(after: SpotLook.turnSeconds, from: start.heading)
                                                : start.heading,
                                   duration: spin.running ? SpotLook.turnSeconds : 0.1)
                }
            }
            // 軽く押しただけでも止める（指で動かしたときは下の `positionedByUser`）
            .onTapGesture { stop() }
            .onChange(of: camera.positionedByUser) { _, byUser in
                if byUser { touched = true }
            }
            .onChange(of: target) { _, new in
                // 名前で探し直せたら真ん中へ寄せる。もう自分で動かしている人の地図は動かさない
                guard !touched else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 1)) { camera = Self.position(new) }
            }
            .task(id: SpinKey(settled: settled, reduceMotion: reduceMotion)) { await start() }
    }

    private var canSpin: Bool {
        SpotLook.spins(settled: settled, touched: touched, reduceMotion: reduceMotion,
                       lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    private func start() async {
        guard canSpin else {
            // 回っている間に「動きを減らす」へ替えた人
            halt()
            return
        }
        try? await Task.sleep(for: .seconds(SpotLook.settleSeconds))
        // 待っている間に触った・閉じた
        guard !Task.isCancelled, canSpin else { return }
        spin = Spin(count: spin.count + 1, running: true)
    }

    private func stop() {
        touched = true
        halt()
    }

    private func halt() {
        guard spin.running else { return }
        spin = Spin(count: spin.count + 1, running: false)
    }

    private static func position(_ target: SpotLook.Target) -> MapCameraPosition {
        .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: target.coords.lat, longitude: target.coords.lng),
                          distance: SpotLook.distance(radius: target.radius), heading: 0, pitch: SpotLook.pitch))
    }
}
