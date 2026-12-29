import SwiftUI
import UIKit

/// 「くわしく」の「範囲」の札の中身（2026-12-29・承認済みの見本 editpro）。上に範囲の札、下に選んでいる範囲のつまみ。
/// 場所と大きさは写真の上の点で動かす（`PhotoRegionOverlay`）。状態は `PhotoEditScreen+Regions.swift`（純）
struct PhotoEditRegionPanel: View {
    @Binding var screen: PhotoEditScreen
    @ObservedObject var preview: PhotoEditPreview

    var body: some View {
        VStack(spacing: 0) {
            chips.viewTypeBoundary()
            if screen.showsClipping { PhotoClippingLegend() }
            if let message { messageLine(message).viewTypeBoundary() }
            if screen.selectedRegion != nil {
                list.viewTypeBoundary()
            } else {
                Spacer(minLength: 0)
            }
        }
        // 縦に流す列は与えただけ伸びるので、高さを決める（写真の大きさを変えない・`PhotoEditToolPanel.rows` と同じ）
        .frame(height: PhotoEditView.panelHeight)
        // 選んだ直後に示した色を、少ししたら消す
        .task(id: screen.regionEdit.flashCount) {
            let count = screen.regionEdit.flashCount
            guard screen.regionEdit.tint == .flash else { return }
            try? await Task.sleep(nanoseconds: UInt64(PhotoEditScreen.regionFlashSeconds * 1_000_000_000))
            if !Task.isCancelled { screen.finishRegionFlash(count) }
        }
    }

    /// 探している、足せなかった、まだ何も選んでいない
    private var message: String? {
        if let kind = screen.regionEdit.search { return PhotoRegionSearch.searching(kind) }
        if let notice = screen.regionEdit.notice { return notice }
        return screen.regions.isEmpty ? L("直したい所を選んでください", "Choose an area to edit") : nil
    }

    private func messageLine(_ text: String) -> some View {
        Text(text)
            .jpSystemFont(13, relativeTo: .footnote)
            .foregroundStyle(screen.regionEdit.notice == nil ? PhotoEditView.idle : WebTheme.foreground)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, JPSpace.gutter)
            .padding(.vertical, 6)
            .fixedSize(horizontal: false, vertical: true)
            .dynamicTypeSize(...PhotoEditView.typeLimit)
            .accessibilityIdentifier("photoEdit.region.message")
    }

    // MARK: - 範囲の札

    private var chips: some View {
        let addable = screen.addableRegions
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(screen.regions.indices), id: \.self) { index in
                    chosenChip(index).viewTypeBoundary()
                }
                if !screen.regions.isEmpty, !addable.isEmpty {
                    Rectangle().fill(PhotoEditView.track).frame(width: 1, height: 28).padding(.horizontal, 6)
                }
                ForEach(addable) { kind in
                    addChip(kind).viewTypeBoundary()
                }
            }
            .padding(.horizontal, 10)
        }
        // 大きくできない横の並び（`PhotoEditView.typeLimit`）。名前は長押しで大きく見せる
        .dynamicTypeSize(...PhotoEditView.typeLimit)
    }

    fileprivate func chosenChip(_ index: Int) -> some View {
        let selected = screen.selectedRegionIndex == index
        let label = screen.regionLabel(index)
        let changed = screen.regions.indices.contains(index) && screen.regions[index].changesPicture
        return Button {
            screen.selectRegion(index)
        } label: {
            chipFace(symbol: screen.regions.indices.contains(index) ? screen.regions[index].kind.symbol : "circle", name: label,
                     color: selected ? WebTheme.accent : PhotoEditView.idle)
                .background(selected ? PhotoEditView.selectedFill : Color.clear, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(changed ? L("\(label)の範囲、変えてあります", "\(label) area, adjusted") : L("\(label)の範囲", "\(label) area"))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.region.\(index)")
    }

    fileprivate func addChip(_ kind: PhotoRegion.Kind) -> some View {
        let searching = screen.regionEdit.search == kind
        return Button {
            add(kind)
        } label: {
            chipFace(symbol: searching ? nil : kind.symbol, name: "＋" + kind.label, color: WebTheme.foreground)
        }
        .buttonStyle(.plain)
        // 写真を読み終えるまでは、置く所が決まらない
        .disabled(screen.imageSize == nil)
        .accessibilityLabel(L("\(kind.label)の範囲を足す", "Add \(kind.label.lowercased()) area"))
        .accessibilityValue(searching ? PhotoRegionSearch.searching(kind) : "")
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("photoEdit.region.add.\(kind.rawValue)")
    }

    /// 印の下に名前（`symbol` が nil なら探している途中の合図）
    private func chipFace(symbol: String?, name: String, color: Color) -> some View {
        VStack(spacing: 3) {
            ZStack {
                if let symbol {
                    Image(systemName: symbol).jpSystemFont(18, weight: .medium, relativeTo: .body)
                } else {
                    ProgressView().tint(WebTheme.accent)
                }
            }
            .frame(height: 24)
            Text(name)
                .jpSystemFont(12, relativeTo: .caption)
                .lineLimit(1)
                .fixedSize()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .frame(minWidth: 52, minHeight: 48)
        .contentShape(Rectangle())
    }

    private func add(_ kind: PhotoRegion.Kind) {
        guard kind.isFound else {
            screen.addRegion(kind)
            return
        }
        guard let count = screen.beganRegionSearch(kind) else { return }
        Task { @MainActor in
            let answer = await preview.findRegion(kind)
            let waited = screen.regionEdit.search == kind && screen.regionEdit.searchCount == count
            screen.finishedRegionSearch(answer, count: count)
            guard waited else { return }
            UIAccessibility.post(notification: .announcement,
                                 argument: answer.message(kind) ?? L("\(kind.label)を選びました", "Selected \(kind.label.lowercased())"))
        }
    }

    // MARK: - 選んでいる範囲のつまみ

    private var list: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                ForEach(PhotoEditScreen.regionAdjustments) { adjustment in
                    row(adjustment).viewTypeBoundary()
                }
                featherRow.viewTypeBoundary()
                actions.viewTypeBoundary()
            }
            .padding(.bottom, JPSpace.xs)
        }
        // 範囲を選び直したら、列の頭から、別のつまみとして始める（動かしている途中の値を次に引き継がない）
        .id(screen.selectedRegionIndex)
    }

    private var regionName: String { screen.selectedRegionIndex.map(screen.regionLabel) ?? "" }

    private func row(_ adjustment: PhotoEditScreen.Adjustment) -> some View {
        let value = screen.regionSlider(adjustment)
        return PhotoEditSliderRow(title: adjustment.label, value: value, range: adjustment.sliderRange,
                                  valueText: PhotoEditScreen.valueText(value), isChanged: value != 0,
                                  spokenTitle: L("\(regionName)の\(adjustment.label)", "\(regionName) \(adjustment.label)"),
                                  identifier: "photoEdit.region.\(adjustment.rawValue)",
                                  onChange: { screen.dragRegion(adjustment, slider: $0) }, onEnd: { screen.endDrag() },
                                  onReset: { screen.resetRegion(adjustment) })
    }

    private var featherRow: some View {
        let value = screen.regionFeatherSlider
        let start = screen.selectedRegion.map { PhotoRegion.startFeather($0.kind) * 100 } ?? 0
        return PhotoEditSliderRow(title: L("ぼかしの幅", "Feather"), value: value, range: PhotoEditScreen.strengthSliderRange,
                                  valueText: "\(Int(value))", isChanged: value != start,
                                  spokenTitle: L("\(regionName)のぼかしの幅", "\(regionName) feather"),
                                  identifier: "photoEdit.region.feather",
                                  onChange: { screen.dragRegionFeather($0) }, onEnd: { screen.endDrag() })
    }

    /// 入れ替えと消す。横に並ばない幅と字の大きさでは縦に積む
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: JPSpace.s) {
                invertButton
                Spacer(minLength: 0)
                removeButton
            }
            VStack(alignment: .leading, spacing: 0) {
                invertButton
                removeButton
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, JPSpace.gutter - 4)
    }

    private var invertButton: some View {
        PhotoEditResetButton(enabled: true, title: L("選んだ所と外を入れ替え", "Invert area"),
                             accessibilityLabel: L("選んだ所と外を入れ替え", "Invert area")) { screen.invertRegion() }
            .accessibilityValue(screen.selectedRegion?.inverted == true ? L("入れ替えてあります", "Inverted") : "")
            .accessibilityIdentifier("photoEdit.region.invert")
    }

    private var removeButton: some View {
        PhotoEditResetButton(enabled: true, title: L("この範囲を消す", "Delete area"),
                             accessibilityLabel: L("\(regionName)の範囲を消す", "Delete \(regionName) area")) { screen.removeRegion() }
            .accessibilityIdentifier("photoEdit.region.remove")
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        return [("RegionPanel", Self.Body.self), ("RegionPanel.chips", D.type { (v: Self) in v.chips }),
                ("RegionPanel.chosenChip", D.type { (v: Self) in v.chosenChip(0) }),
                ("RegionPanel.addChip", D.type { (v: Self) in v.addChip(.sky) }),
                ("RegionPanel.message", D.type { (v: Self) in v.messageLine("") }),
                ("RegionPanel.list", D.type { (v: Self) in v.list }), ("RegionPanel.actions", D.type { (v: Self) in v.actions })]
    }
}

/// 写真の上で範囲を動かす線と点（2026-12-29）。まっすぐと丸だけ（人と空は場所を動かせない）。計算は `PhotoRegionHandles`（純）。
///
/// - 真ん中の点で場所、もう1つの点で大きさ（丸）か傾き（まっすぐ）。点の当たりは 44pt。ほかの所の指は下の写真が受ける
///   （長押しで元の写真、2本指で拡大）
/// - **写真の欄の外には、線も点も当たりも出さない。** 拡大した写真は欄より大きいので、そのままだと上のバーや札に重なり、
///   「完了」を押した指を取ってしまう
/// - 写真の上なので白だけ。元の写真を見せている間と、つまみを動かしている間は隠す
struct PhotoRegionOverlay: View {
    @Binding var screen: PhotoEditScreen
    /// 見えている写真の所（拡大と移動の後）と、写真の欄の大きさ
    let photo: CGRect
    let box: CGSize

    /// 引き始めの範囲と点。引いている間は、引き始めからの動きで決める
    private struct Grab {
        let handle: PhotoRegionHandles.Handle
        let region: PhotoRegion
        let from: PhotoRegionHandles.Point
        /// 縁の点を置いた側
        let side: Int?
        /// 点を動かし始めたか
        var moves = false
    }
    @State private var grab: Grab?
    /// 着信などで取り消されると `onEnded` が届かないので、触れているかを別に持つ（`PhotoColorWheelView` と同じ）
    @GestureState private var touching = false

    private static let dotSize: CGFloat = 18

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            if let region = screen.selectedRegion, let map = screen.regionMap {
                lines(region, map).viewTypeBoundary()
                handles(region, map).viewTypeBoundary()
            }
        }
        .clipped()
        .opacity(screen.showsRegionHandles ? 1 : 0)
        .onChange(of: touching) { _, now in if !now { finish() } }
        .onDisappear(perform: finish)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(screen.selectedRegionIndex.map { L("\(screen.regionLabel($0))の範囲の場所", "\(screen.regionLabel($0)) area position") } ?? "")
        .accessibilityActions { moves }
        .accessibilityIdentifier("photoEdit.region.handles")
        .accessibilityHidden(!screen.showsRegionHandles)
    }

    /// 読み上げでは点を引けないので、少しずつ動かす操作を付ける
    @ViewBuilder
    private var moves: some View {
        let isLinear = screen.selectedRegion?.kind == .linear
        Button(L("上へ動かす", "Move up")) { screen.nudgeRegion(dx: 0, dy: -0.05) }
        Button(L("下へ動かす", "Move down")) { screen.nudgeRegion(dx: 0, dy: 0.05) }
        Button(L("左へ動かす", "Move left")) { screen.nudgeRegion(dx: -0.05, dy: 0) }
        Button(L("右へ動かす", "Move right")) { screen.nudgeRegion(dx: 0.05, dy: 0) }
        Button(isLinear ? L("右に傾ける", "Rotate clockwise") : L("大きくする", "Make larger")) { screen.resizeRegion(up: true) }
        Button(isLinear ? L("左に傾ける", "Rotate counterclockwise") : L("小さくする", "Make smaller")) { screen.resizeRegion(up: false) }
    }

    private func lines(_ region: PhotoRegion, _ map: PhotoFrameMap) -> some View {
        let all = PhotoRegionHandles.lines(region, map)
        return ZStack {
            path(all.filter { !$0.isSoftEdge }).stroke(Color.white, lineWidth: 2.5)
            path(all.filter(\.isSoftEdge)).stroke(Color.white, style: StrokeStyle(lineWidth: 1.5, dash: [8, 7]))
        }
        // 白い空の上でも線が見えるように
        .shadow(color: Color.black.opacity(0.55), radius: 1.5)
        .frame(width: photo.width, height: photo.height)
        .clipped()
        .position(x: photo.midX, y: photo.midY)
        .allowsHitTesting(false)
    }

    private func path(_ lines: [PhotoRegionHandles.Line]) -> Path {
        Path { path in
            for line in lines {
                for (i, p) in line.points.enumerated() {
                    let at = CGPoint(x: photo.width * CGFloat(p.x), y: photo.height * CGFloat(p.y))
                    if i == 0 { path.move(to: at) } else { path.addLine(to: at) }
                }
            }
        }
    }

    private func onBox(_ point: PhotoRegionHandles.Point) -> CGPoint {
        CGPoint(x: photo.minX + photo.width * CGFloat(point.x), y: photo.minY + photo.height * CGFloat(point.y))
    }

    /// 2つの点。指は1つの見えない面で受け、触れた所でどちらの点かを決める（`PhotoRegionHandles.spots`）
    private func handles(_ region: PhotoRegion, _ map: PhotoFrameMap) -> some View {
        let side = grab.map(\.side) ?? PhotoRegionHandles.edgeSide(region, map)
        let center = PhotoRegionHandles.center(region, map), edge = side.map { PhotoRegionHandles.edge(region, map, side: $0) }
        let spots = PhotoRegionHandles.spots(center: onBox(center), edge: edge.map(onBox), box: box, target: WebTheme.minTapTarget)
        return ZStack(alignment: .topLeading) {
            ForEach(spots, id: \.handle) { spot in
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.4), lineWidth: 1))
                    .frame(width: Self.dotSize, height: Self.dotSize)
                    .position(x: spot.dot.x, y: spot.dot.y)
            }
            .allowsHitTesting(false)
            Color.clear
                .contentShape(Path { path in for spot in spots { path.addRect(spot.hit) } })
                .highPriorityGesture(drag { touch in
                    PhotoRegionHandles.handle(at: touch, in: spots).map { handle in
                        Grab(handle: handle, region: region, from: handle == .edge ? edge ?? center : center, side: side)
                    }
                })
                .allowsHitTesting(screen.showsRegionHandles)
        }
    }

    private func drag(_ grabbed: @escaping (CGPoint) -> Grab?) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard photo.width > 0, photo.height > 0, var now = grab ?? grabbed(value.startLocation) else { return }
                let move = value.translation
                // 少しのずれは押しただけと見る（`PhotoColorWheelView` と同じ）
                now.moves = now.moves || hypot(move.width, move.height) > PhotoRegionHandles.dragStart
                grab = now
                guard now.moves else { return }
                let to = (x: now.from.x + Double(move.width / photo.width), y: now.from.y + Double(move.height / photo.height))
                screen.dragRegionHandle(now.handle, start: now.region, from: now.from, to: to)
            }
            .onEnded { _ in finish() }
    }

    private func finish() {
        guard let done = grab else { return }
        grab = nil
        if done.moves { screen.endDrag() }
    }

    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias D = ViewTypeDepth
        guard let map = PhotoFrameMap(width: 2, height: 2, geometry: .identity) else { return [] }
        return [("RegionOverlay", Self.Body.self),
                ("RegionOverlay.lines", D.type { (v: Self) in v.lines(PhotoRegion(kind: .radial), map) }),
                ("RegionOverlay.handles", D.type { (v: Self) in v.handles(PhotoRegion(kind: .radial), map) })]
    }
}
