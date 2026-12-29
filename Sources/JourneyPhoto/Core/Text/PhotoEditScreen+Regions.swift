import Foundation

/// 「くわしく」の「範囲」の札の状態（**純**・2026-12-29）。一部分だけ直す範囲を足し、選び、動かす。
/// 範囲そのものはレシピ（`PhotoRecipe.regions`）が持ち、ここは選んでいる番号と、色で示すかだけを持つ
extension PhotoEditScreen {

    struct RegionEdit: Equatable {
        /// 選んでいる範囲（`regions` の番号。取り消しで減ったら最後の1つ・`selectedRegionIndex`）
        var selected = 0
        /// 探している途中の範囲と、何回目に探したか（後から始めた分だけを受け取る）
        var search: PhotoRegion.Kind?
        var searchCount = 0
        /// 足せなかったときの一言（次に何かするまで道具の段に出す）
        var notice: String?
        var tint = Tint.off
        /// 何回目に示したか（時間で消すとき、後から示した分を消さない）
        var flashCount = 0
        /// つまみを動かしている（写真の上の線と点を隠して、直した絵を見せる）
        var isSliding = false

        /// 選んでいる範囲を薄い色で示すか
        enum Tint: Equatable {
            case off
            /// 選んだ直後。`flashSeconds` で消す
            case flash
            /// 指で動かしている間。離したら消す
            case touching
        }

        mutating func flash() {
            tint = .flash
            flashCount += 1
        }

        /// 指を離した
        mutating func ended() {
            isSliding = false
            if tint == .touching { tint = .off }
        }

        /// ほかの札へ移った。探している途中の答えは受け取らない
        mutating func left() {
            search = nil
            notice = nil
            tint = .off
            isSliding = false
        }
    }

    /// 選んだ直後に色で示す長さ（秒）
    static let regionFlashSeconds = 0.9

    // MARK: - 並びと選び

    var regions: [PhotoRegion] { current.sanitized.regions }

    var selectedRegionIndex: Int? {
        regions.isEmpty ? nil : min(max(regionEdit.selected, 0), regions.count - 1)
    }

    var selectedRegion: PhotoRegion? { selectedRegionIndex.map { regions[$0] } }

    /// 足せる種類。4つまで。人と空は写真に1つなので、もうあれば出さない
    var addableRegions: [PhotoRegion.Kind] {
        let now = regions
        guard now.count < PhotoRegion.limit else { return [] }
        return PhotoRegion.Kind.allCases.filter { kind in !kind.isFound || !now.contains { $0.kind == kind } }
    }

    /// 画面に出す名前。同じ種類が2つ以上あれば番号を付ける（「丸 2」）
    func regionLabel(_ index: Int) -> String { Self.regionLabel(index, in: regions) }

    static func regionLabel(_ index: Int, in now: [PhotoRegion]) -> String {
        guard now.indices.contains(index) else { return "" }
        let same = now.indices.filter { now[$0].kind == now[index].kind }
        guard same.count > 1, let number = same.firstIndex(of: index) else { return now[index].kind.label }
        return "\(now[index].kind.label) \(number + 1)"
    }

    mutating func selectRegion(_ index: Int) {
        guard regions.indices.contains(index) else { return }
        regionEdit.selected = index
        regionEdit.notice = nil
        regionEdit.flash()
    }

    /// 時間が来たので、色で示すのをやめる（その間に選び直していれば何もしない）
    mutating func finishRegionFlash(_ count: Int) {
        guard regionEdit.tint == .flash, regionEdit.flashCount == count else { return }
        regionEdit.tint = .off
    }

    /// 見本に薄い色で示す範囲（示さないときは nil）
    var tintedRegion: PhotoRegion? {
        guard tab == .region, regionEdit.tint != .off, !showsBeforeLabel else { return nil }
        return selectedRegion
    }

    // MARK: - 足す、消す

    /// 元の写真と見えている写真を行き来する地図（写真を読み終えるまでは nil）
    var regionMap: PhotoFrameMap? {
        imageSize.flatMap { PhotoFrameMap(width: $0.width, height: $0.height, geometry: geometry) }
    }

    /// 「まっすぐ」「丸」を足す（1手）。見えている写真の真ん中あたりに置く
    mutating func addRegion(_ kind: PhotoRegion.Kind) {
        guard !kind.isFound, addableRegions.contains(kind), let map = regionMap else { return }
        append(PhotoRegionHandles.added(kind, map: map))
    }

    /// 「人」「空」を探し始める。計算の結果を受け取るときの番号を返す。探している途中なら前の分はやめる
    mutating func beganRegionSearch(_ kind: PhotoRegion.Kind) -> Int? {
        guard mode == .detailed, tab == .region, kind.isFound, addableRegions.contains(kind), regionEdit.search != kind else { return nil }
        regionEdit.search = kind
        regionEdit.searchCount += 1
        regionEdit.notice = nil
        return regionEdit.searchCount
    }

    /// 探し終えた。見つかったら足し（1手）、見つからなければ一言だけ出す。後から探し直した、札を替えた後なら捨てる
    mutating func finishedRegionSearch(_ answer: PhotoRegionSearch, count: Int) {
        guard let kind = regionEdit.search, count == regionEdit.searchCount else { return }
        regionEdit.search = nil
        // 探している間に、残りの数が埋まった、取り消しで同じ範囲が戻った
        guard addableRegions.contains(kind) else { return }
        regionEdit.notice = answer.message(kind)
        if case .found(let matte) = answer {
            append(PhotoRegion(kind: kind, feather: PhotoRegion.startFeather(kind), matte: matte))
        }
    }

    private mutating func append(_ region: PhotoRegion) {
        var next = current.sanitized
        next.regions.append(region)
        edit(next, done: true)
        regionEdit.selected = next.regions.count - 1
        regionEdit.notice = nil
        regionEdit.flash()
    }

    /// 選んでいる範囲を消す（1手。取り消せるので確かめない）
    mutating func removeRegion() {
        guard let index = selectedRegionIndex else { return }
        var next = current.sanitized
        next.regions.remove(at: index)
        edit(next, done: true)
        regionEdit.tint = .off
    }

    // MARK: - 直す

    /// 範囲で直せる項目（写真全体のつまみと同じ名前、同じ幅）
    static let regionAdjustments: [Adjustment] = [.exposure, .contrast, .highlights, .shadows, .temperature, .saturation, .clarity]

    func regionSlider(_ adjustment: Adjustment) -> Double {
        selectedRegion.map { adjustment.sliderValue(in: $0.recipe).rounded() } ?? 0
    }

    mutating func dragRegion(_ adjustment: Adjustment, slider: Double) {
        regionEdit.isSliding = true
        regionEdit.tint = .off
        change(done: false) { $0.recipe = adjustment.setting(adjustment.recipeValue(slider: slider), in: $0.recipe) }
    }

    mutating func resetRegion(_ adjustment: Adjustment) {
        guard regionSlider(adjustment) != 0 else { return }
        change(done: true) { $0.recipe = adjustment.setting(0, in: $0.recipe) }
    }

    /// ぼかしの幅（0…100）
    var regionFeatherSlider: Double { ((selectedRegion?.feather ?? 0) * 100).rounded() }

    /// ぼかしの幅を動かしている間は、効く所が分かるように色で示す
    mutating func dragRegionFeather(_ slider: Double) {
        regionEdit.tint = .touching
        change(done: false) { $0.feather = PhotoRecipe.clamp(slider, Self.strengthSliderRange).rounded() / 100 }
    }

    /// 選んだ所と外を入れ替える（1手）
    mutating func invertRegion() {
        change(done: true) { $0.inverted.toggle() }
        regionEdit.flash()
    }

    private mutating func change(done: Bool, _ body: (inout PhotoRegion) -> Void) {
        guard let index = selectedRegionIndex else { return }
        var next = current.sanitized
        body(&next.regions[index])
        edit(next, done: done)
        regionEdit.notice = nil
    }

    // MARK: - 写真の上で動かす

    /// 写真の上に線と点を出すか（「…」を開いている間は、写真だけを見せる）
    var showsRegionHandles: Bool {
        tab == .region && more == nil && !showsBeforeLabel && !regionEdit.isSliding && selectedRegion?.kind.isFound == false
    }

    /// 点を引いている途中（離したら `endDrag`）。`from` と `to` は見えている写真の割合
    mutating func dragRegionHandle(_ handle: PhotoRegionHandles.Handle, start: PhotoRegion,
                                   from: PhotoRegionHandles.Point, to: PhotoRegionHandles.Point) {
        guard let map = regionMap else { return }
        regionEdit.tint = .touching
        change(done: false) { $0 = PhotoRegionHandles.dragged(start, handle, from: from, to: to, map: map).keepingEdits(of: $0) }
    }

    /// 読み上げの操作で動かす（1手）。`dx`・`dy` は見えている写真の割合
    mutating func nudgeRegion(dx: Double, dy: Double) {
        guard let map = regionMap, let region = selectedRegion else { return }
        let from = PhotoRegionHandles.center(region, map)
        dragRegionHandle(.center, start: region, from: from, to: (from.x + dx, from.y + dy))
        endDrag()
    }

    /// 読み上げの操作で、丸を大きく・小さく、まっすぐを傾ける（1手）
    mutating func resizeRegion(up: Bool) {
        change(done: true) { region in
            if region.kind == .linear { region.angle += up ? .pi / 18 : -.pi / 18 } else { region.radius *= up ? 1.2 : 1 / 1.2 }
        }
        regionEdit.flash()
    }
}
