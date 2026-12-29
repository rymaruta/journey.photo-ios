import Foundation

/// 写真の編集画面の状態（**純**。画面・Core Image に触らない）。
///
/// 履歴は `PhotoEditHistory`（#138 のエンジン）をそのまま持ち、ここは
/// 「どちらの形で、どの札、どの板を開いているか」「つまみの位置 ↔ レシピの値」「押して元の写真と比べる」だけを足す。
/// 画面（`PhotoEditView`）はこれを `@State` に持つ。
struct PhotoEditScreen: Equatable {

    // くわしくの札（`Tab`）、行（`Item`）、つまみの項目（`Adjustment`）、専用の板（`Board`）は `PhotoEditTools.swift`、
    // かんたんの札（`SimpleTab`）は `PhotoEditMode.swift`

    static let adjustmentSliderRange: ClosedRange<Double> = -100...100
    static let strengthSliderRange: ClosedRange<Double> = 0...100

    private(set) var history: PhotoEditHistory
    /// 画面の形（「かんたん」「くわしく」）。変えるのは `switchMode`
    private(set) var mode: PhotoEditMode
    /// 開いている札。替えたら専用の板は閉じる
    var tab: Tab = .film {
        didSet {
            // 開いている札をもう一度押しても、「…」の中身は閉じる
            more = nil
            guard tab != oldValue else { return }
            board = nil
            leaveTools()
        }
    }
    /// 「…」で開いている物と、貼る物の選び方（`PhotoEditScreen+More.swift`）
    var more: More?
    var paste = PasteEdit()
    /// 「範囲」の札の今（`PhotoEditScreen+Regions.swift`）
    var regionEdit = RegionEdit()
    /// 開いている専用の板（nil なら行の列）。道具の段の中で行の列の代わりに開き、左上の「‹」で戻る
    /// （デザインの頁28 案1・2026-12-16）。どちらも同じ高さ（`PhotoEditView.panelHeight`）なので、写真の大きさは変わらない
    private(set) var board: Board?
    /// 「かんたん」の「明るさと色」で選んでいるつまみ
    var simpleAdjustment: Adjustment = .exposure
    /// トーンカーブで動かしている線（明るさ・赤・緑・青）
    var curveChannel: PhotoCurves.Channel = .master
    /// 色ごとの調整で選んでいる色
    var mixerBand: PhotoColorBand = .red
    /// 色ごとの調整で動かしている1本（色相・彩度・明るさ）。2026-12-16（デザインの頁28 案1）に3本を並べるのをやめ、
    /// 切り替えて1本だけ出す形にした（道具の段を同じ高さに収めるため）
    var mixerPart: MixerPart = .hue
    /// 細かい所を開いてある項目（周辺光量、粒子、シャープ、ノイズ軽減）。開くと、すぐ下に `Adjustment.children` の行が並ぶ
    private(set) var openDetails: Set<Adjustment> = []

    /// `mode` は最後に使った形（`PhotoEditModePreference`）を画面が渡す
    init(original: PhotoRecipe = .identity, mode: PhotoEditMode = .detailed) {
        history = PhotoEditHistory(original: original)
        self.mode = mode
        // 前に細かい所を直してあれば、開いた姿で始める
        openDetails = Set(Adjustment.allCases.filter { hasChangedDetails($0) })
    }

    /// 今見せているレシピ。比べている間は**元の写真（無編集）**（`press` の注記）
    var displayed: PhotoRecipe { showsBeforeLabel ? .identity : history.current }
    /// 編集中のレシピ（つまみの途中を含む）
    var current: PhotoRecipe { history.current }

    // MARK: - かんたん / くわしく（2026-12-29）

    /// 形を切り替える。**レシピも履歴も変えない。** フィルムと切り抜きの札はそのまま、
    /// ほかは「明るさと色」と「明るさ」を行き来する
    mutating func switchMode(to next: PhotoEditMode) {
        guard next != mode else { return }
        mode = next
        tab = simpleTab.tab
        board = nil
        leaveTools()
        showsClipping = false
    }

    /// 写真の上で使う道具（白い所を選ぶ、範囲を探す）をやめる
    mutating func leaveTools() {
        whitePick = .off
        regionEdit.left()
    }

    /// 「かんたん」で開いている札
    var simpleTab: SimpleTab {
        get { SimpleTab(tab) }
        set { tab = newValue.tab }
    }

    /// 「かんたん」の道具（4つのつまみ、フィルム、切り抜き）では直せない所を変えてあるか
    var hasDetailedChanges: Bool {
        let r = current.sanitized, look = currentLook
        return Adjustment.allCases.contains {
            !Adjustment.simple.contains($0) && $0.isChanged(in: r) && $0.matters(in: look)
        } || !r.curves.isIdentity || !r.mixer.isIdentity || !r.grading.isIdentity || r.geometry.hasPerspective
            || r.regions.contains(where: \.changesPicture)
    }

    /// 切り替えの「くわしく」に真鍮の点を付けるか
    var marksDetailed: Bool { mode == .simple && hasDetailedChanges }

    /// 切り替えの読み上げ
    func modeAccessibilityLabel(_ target: PhotoEditMode) -> String {
        guard target == .detailed, marksDetailed else { return target.label }
        return L("\(target.label)、こちらで直した所があります", "\(target.label), has edits")
    }

    // MARK: - フィルム

    /// 選んでいるプリセットの id（なしは nil）
    var selectedPresetId: String? { current.preset?.id }

    /// プリセットを選ぶ（nil は「なし」）。**同じものを押し直しても手を増やさない。**
    /// 調整のつまみの値は残す（プリセットの上に足す作り・`PhotoRecipe`）
    mutating func selectPreset(_ id: String?) {
        guard id != selectedPresetId else { return }
        endActionCompare()
        var next = current
        next.preset = id.map { PhotoRecipe.PresetChoice(id: $0, strength: PhotoPresets.startStrength(id: $0)) }
        history.apply(next)
    }

    /// 「おまかせ」を選ぶ（`look` はこの写真から決めたもの・`PhotoAutoLook`）。強さは 100 から（もとが控えめなため）。
    /// ほかの写真から写した「おまかせ」が入っているときは、押すとこの写真の色に決め直す
    mutating func selectAuto(_ look: PhotoLook) {
        let choice = PhotoRecipe.PresetChoice(id: PhotoRecipe.PresetChoice.autoId, strength: 1, look: look.sanitized)
        guard current.preset?.id != choice.id || current.preset?.look != choice.look else { return }
        choose(choice)
    }

    /// 自分のフィルムを選ぶ。つまみの値はふつうのフィルムと同じく残す。
    /// **今の色がそのフィルムと同じとき**は、つまみを 0 に戻す（色は変わらない）。
    /// **そのフィルムに溶かしたつまみがまだ残っているとき**（`PhotoRecipe.savedDials` の控えで見る）も、
    /// 同じ直しを二重にかけないように 0 に戻す。この編集の中で残したフィルムなら全部のつまみを戻して残した色そのものに、
    /// 開き直した後なら溶かした項目だけを戻す
    mutating func selectOwnFilm(_ film: OwnPhotoFilm) {
        guard selectedPresetId != film.id else { return }
        let rest = withoutDials(of: film)
        let hasLeftovers = rest.sliders != current.sanitized.sliders
        if currentLook == film.look.sanitized || (hasLeftovers && savedHere.contains(film.id)) {
            edit(PhotoRecipe(preset: film.choice).withPlace(of: current), done: true)
        } else {
            choose(film.choice, over: rest)
        }
    }

    /// このフィルムに溶かしたつまみ、トーンカーブ、色ごとを 0 に戻したレシピ（控えが無ければ今のまま）。
    /// 0 に戻した項目は、どの控えからも外す（この後に動かすのは新しい直し）
    private func withoutDials(of film: OwnPhotoFilm) -> PhotoRecipe {
        let now = current.sanitized
        guard let dials = now.savedDials[film.id] else { return now }
        var next = Self.clearing(dials, in: now)
        next.savedDials = now.savedDials.mapValues { Self.clearing(dials, in: $0) }.filter { $0.value.hasDials }
        return next
    }

    /// `dials` で動かしてある項目を、`recipe` で 0 に戻したもの
    private static func clearing(_ dials: PhotoRecipe, in recipe: PhotoRecipe) -> PhotoRecipe {
        var next = recipe
        for item in Adjustment.allCases where item.isChanged(in: dials) { next = item.setting(0, in: next) }
        for channel in PhotoCurves.Channel.allCases where !dials.curves[channel].isIdentity {
            next.curves[channel] = .identity
        }
        for band in PhotoColorBand.allCases where !dials.mixer[band].isZero { next.mixer[band] = .zero }
        for tone in PhotoColorGrading.Tone.allCases where !dials.grading[tone].isZero { next.grading[tone] = .zero }
        if dials.grading.balance != 0 { next.grading.balance = 0 }
        return next
    }

    /// この編集の中で残したフィルムの id
    private var savedHere: Set<String> = []

    /// 今の色をこのフィルムに残した（同じ色がもうあって、それを見せたときも）。溶かしたつまみをレシピに控える
    mutating func didSave(as film: OwnPhotoFilm) {
        savedHere.insert(film.id)
        var dials = current.sanitized.withoutSavedDials.withoutPlace
        dials.preset = nil
        if dials.hasDials { history.noteSaved(dials, as: film.id) }
    }

    private mutating func choose(_ choice: PhotoRecipe.PresetChoice, over base: PhotoRecipe? = nil) {
        endActionCompare()
        var next = base ?? current
        next.preset = choice
        history.apply(next)
    }

    /// 今の色を1つの見た目に溶かしたもの（フィルムは強さをかけ、つまみを足す。切り抜き、回転、範囲は入らない）。
    /// 「今の色を残す」で残すのはこれ
    var currentLook: PhotoLook { PhotoRecipePlan.resolve(current) }

    /// 「今の色を残す」を押せるか（色を変えていなければ残す物が無い）
    var canSaveFilm: Bool { !currentLook.isIdentity }

    /// 強さのつまみ（0…100）。プリセットが無ければ nil（つまみを出さない）
    var strengthSlider: Double? {
        current.preset.map { ($0.strength * 100).rounded() }
    }

    /// 強さのつまみを動かしている途中（手は増やさない。離したら `endDrag`）
    mutating func dragStrength(_ slider: Double) {
        guard var preset = current.preset else { return }
        endActionCompare()
        preset.strength = PhotoRecipe.clamp(slider, Self.strengthSliderRange).rounded() / 100
        var next = current
        next.preset = preset
        history.preview(next)
    }

    // MARK: - 専用の板

    /// 板を開く。今の札に無い板と、「かんたん」では開かない
    mutating func open(_ next: Board) {
        guard mode == .detailed, tab.items.contains(.board(next)) else { return }
        board = next
        whitePick = .off
    }

    mutating func closeBoard() { board = nil }

    // MARK: - つまみ1本の項目

    /// 項目 `adjustment` のつまみの位置
    func slider(_ adjustment: Adjustment) -> Double { adjustment.sliderValue(in: current).rounded() }

    /// 動かしている途中（手は増やさない。離したら `endDrag`）
    mutating func drag(_ adjustment: Adjustment, slider: Double) {
        endActionCompare()
        history.preview(adjustment.setting(adjustment.recipeValue(slider: slider), in: current))
    }

    /// 0に戻す（1手として。取り消せる）
    mutating func reset(_ adjustment: Adjustment) {
        guard adjustment.isChanged(in: current) else { return }
        endActionCompare()
        history.apply(adjustment.setting(0, in: current))
    }

    /// 指を離した。動かした分を1手にする
    mutating func endDrag() {
        history.commit()
        regionEdit.ended()
    }

    /// 直しを1つ入れる。動かしている途中なら `done` は false（手は増やさない。離したら `endDrag`）
    mutating func edit(_ next: PhotoRecipe, done: Bool) {
        endActionCompare()
        if done { history.apply(next) } else { history.preview(next) }
    }

    // MARK: - トーンカーブ

    /// 今の線（5点。横の位置は決まっていて、縦だけ動かす・`PhotoToneCurve.xs`）
    var curve: PhotoToneCurve { current.sanitized.curves[curveChannel] }

    /// 点 `index` を高さ `y`（0…1）へ。**両端の点も動かせる**（黒を持ち上げる・白を下げるのも曲線の役目）。
    /// 隣の点を追い越さない（`PhotoToneCurve` が上り坂に揃える）
    mutating func dragCurve(point index: Int, y: Double) {
        guard PhotoToneCurve.xs.indices.contains(index), y.isFinite else { return }
        endActionCompare()
        var ys = curve.ys
        ys[index] = min(max(y, 0), 1)
        var next = current
        next.curves[curveChannel] = PhotoToneCurve(ys: ys)
        history.preview(next.sanitized)
    }

    /// 今の線をまっすぐに戻す（1手）
    mutating func resetCurve() {
        guard !curve.isIdentity else { return }
        endActionCompare()
        var next = current
        next.curves[curveChannel] = .identity
        history.apply(next.sanitized)
    }

    // MARK: - 色ごとの調整

    /// 選んでいる色のつまみの位置（−100…+100）
    func mixerSlider(_ part: MixerPart) -> Double {
        (part.value(in: current.sanitized.mixer[mixerBand]) * 100).rounded()
    }

    mutating func dragMixer(_ part: MixerPart, slider: Double) {
        endActionCompare()
        let value = PhotoRecipe.clamp(slider, Self.adjustmentSliderRange).rounded() / 100
        var next = current
        next.mixer[mixerBand] = part.setting(value, in: next.mixer[mixerBand])
        history.preview(next.sanitized)
    }

    /// 選んでいる色の3本を 0 に戻す（1手）
    mutating func resetMixerBand() {
        guard !current.sanitized.mixer[mixerBand].isZero else { return }
        endActionCompare()
        var next = current
        next.mixer[mixerBand] = .zero
        history.apply(next.sanitized)
    }

    /// 変えてある色か（色の丸に真鍮の点を付ける）
    func isMixerBandChanged(_ band: PhotoColorBand) -> Bool {
        !current.sanitized.mixer[band].isZero
    }

    // MARK: - 光の分布（白飛びと黒つぶれ）

    /// 白く飛んだ所と黒くつぶれた所を、写真の上に色で示しているか（「くわしく」だけ）
    private(set) var showsClipping = false

    mutating func toggleClipping() {
        guard mode == .detailed else { return }
        showsClipping.toggle()
    }

    // MARK: - 白い所を選ぶ

    /// 白い所を選ぶ道具の今
    enum WhitePick: Equatable {
        case off
        /// 写真を押すのを待っている
        case waiting
        /// 押した所では合わせられなかった（暗すぎる、白く飛んでいる）。続けてほかの所を押せる
        case missed

        var isOn: Bool { self != .off }

        /// 行の文
        var label: String {
            switch self {
            case .off: return Item.whitePicker.label
            case .waiting: return L("写真の白い所を押してください", "Tap something white in the photo")
            case .missed: return L("ここでは合わせられません。別の白い所を押してください", "That spot won't work. Tap another white area.")
            }
        }
    }

    private(set) var whitePick = WhitePick.off
    /// 何回目に押したか。計算は画面の外なので、後から押した分だけを受け取る
    private var whitePickCount = 0

    mutating func toggleWhitePicker() {
        guard mode == .detailed, tab == .color else { return }
        endActionCompare()
        whitePick = whitePick.isOn ? .off : .waiting
    }

    /// 写真を押した。計算の結果を受け取るときの番号を返す（道具を閉じていれば nil）
    mutating func beganWhitePick() -> Int? {
        guard whitePick.isOn else { return nil }
        whitePickCount += 1
        return whitePickCount
    }

    /// 計算が終わった。`answer` は写真全体に当てる色温度と色かぶり（nil なら合わせられない）。
    /// つまみには、フィルムに入っている分を引いた値を入れる（1手）。入れたら道具を閉じ、true を返す
    mutating func finishedWhitePick(_ answer: PhotoWhiteBalance.Answer?, count: Int) -> Bool {
        guard whitePick.isOn, count == whitePickCount else { return false }
        guard let answer else {
            whitePick = .missed
            return false
        }
        whitePick = .off
        endActionCompare()
        var base = current
        base.temperature = 0
        base.tint = 0
        let film = PhotoRecipePlan.resolve(base)
        history.preview(Adjustment.temperature.setting(((answer.temperature - film.temperature) * 100).rounded() / 100, in: current))
        history.preview(Adjustment.tint.setting(((answer.tint - film.tint) * 100).rounded() / 100, in: current))
        history.commit()
        return true
    }

    static var whitePickedMessage: String { L("写真の色を合わせました", "Colors adjusted") }

    // MARK: - 影と光の色

    /// 今の色（フィルムに入っている分は入れない。つまみと同じ）
    var grading: PhotoColorGrading { current.sanitized.grading }

    /// 輪を動かしている途中（離したら `endDrag`）
    mutating func dragGrading(_ tone: PhotoColorGrading.Tone, to tint: PhotoColorGrading.Tint) {
        endActionCompare()
        var next = current
        next.grading[tone] = tint
        history.preview(next)
    }

    /// 釣り合いのつまみ（−100…+100）
    var gradingBalanceSlider: Double { (grading.balance * 100).rounded() }

    mutating func dragGradingBalance(_ slider: Double) {
        endActionCompare()
        var next = current
        next.grading.balance = PhotoRecipe.clamp(slider, Self.adjustmentSliderRange).rounded() / 100
        history.preview(next)
    }

    var canResetGrading: Bool { grading != .identity }

    /// 3つの輪と釣り合いを全部元に戻す（1手）
    mutating func resetGrading() {
        guard canResetGrading else { return }
        endActionCompare()
        var next = current
        next.grading = .identity
        history.apply(next)
    }

    // MARK: - 細かい所を開く

    /// 今の札に並べる行。閉じている細かい所は外す
    var rows: [Item] {
        tab.items.filter { item in
            guard case .adjustment(let a) = item, let parent = a.parent else { return true }
            return openDetails.contains(parent)
        }
    }

    mutating func toggleDetails(_ adjustment: Adjustment) {
        guard !adjustment.children.isEmpty else { return }
        openDetails.formSymmetricDifference([adjustment])
    }

    /// 細かい所を変えてあるか（閉じていても分かるように、印を真鍮にする）
    func hasChangedDetails(_ adjustment: Adjustment) -> Bool {
        adjustment.children.contains { $0.isChanged(in: current) }
    }

    // MARK: - 切り抜き・回転

    /// 写真の大きさ（画素。向きを直した後）。切り抜きの枠の比を決めるのに使う。読み終えたら画面が入れる
    var imageSize: PixelSize?

    struct PixelSize: Equatable {
        var width: Double
        var height: Double
    }

    var geometry: PhotoGeometry { current.sanitized.geometry }

    /// 回して傾きを直した枠の大きさ（写真の大きさが分からなければ nil）
    var cropFrameSize: (width: Double, height: Double)? {
        guard let imageSize else { return nil }
        return PhotoGeometryPlan.frameSize(width: imageSize.width, height: imageSize.height, geometry: geometry)
    }

    /// 選んでいる縦横比の、画素での比（自由なら nil）
    private var cropRatio: Double? {
        guard let frame = cropFrameSize else { return nil }
        return PhotoGeometryPlan.ratio(geometry.aspect, frameWidth: frame.width, frameHeight: frame.height)
    }

    /// 縦横比を選ぶ（1手）。今の枠の真ん中のまま、その比で一番大きい枠にする。自由は枠を残す
    mutating func selectAspect(_ aspect: PhotoCropAspect) {
        endActionCompare()
        var next = current.sanitized
        next.geometry.aspect = aspect
        if let frame = cropFrameSize,
           let ratio = PhotoGeometryPlan.ratio(aspect, frameWidth: frame.width, frameHeight: frame.height) {
            let crop = next.geometry.crop ?? .full
            next.geometry.crop = PhotoGeometryPlan.fitted(ratio: ratio, frameWidth: frame.width, frameHeight: frame.height,
                                                          centerX: crop.x + crop.width / 2,
                                                          centerY: crop.y + crop.height / 2)
        }
        history.apply(next.sanitized)
    }

    /// 縦と横を入れ替える（4:5 ⇄ 5:4。1:1・自由・元の比率では何もしない）
    var canSwapAspect: Bool { geometry.aspect.swapped != geometry.aspect }

    mutating func swapAspect() {
        guard canSwapAspect else { return }
        selectAspect(geometry.aspect.swapped)
    }

    /// 右へ 90° 回す（1手）。切り抜きの枠も一緒に回す。比は縦横が入れ替わる
    mutating func turnClockwise() {
        endActionCompare()
        var next = current.sanitized
        next.geometry = next.geometry.turnedClockwise
        history.apply(next.sanitized)
    }

    /// 左右反転（1手）。切り抜きの枠と、傾きと遠近の直しの向きも一緒に返す
    /// （2026-12-29 まで傾きの向きを返しておらず、まっすぐに直した写真を反転すると倍に傾いた）
    mutating func flipHorizontally() {
        endActionCompare()
        var next = current.sanitized
        next.geometry = next.geometry.flippedHorizontally
        history.apply(next.sanitized)
    }

    /// 傾きの補正のつまみ（−45…+45 度。0.1 度刻み）
    var straightenSlider: Double { (geometry.straighten * 10).rounded() / 10 }

    /// 傾きを動かしている途中（離したら `endDrag`）。比を選んでいれば、枠を新しい土台の比に合わせ直す
    mutating func dragStraighten(_ degrees: Double) {
        endActionCompare()
        var next = current.sanitized
        next.geometry.straighten = (PhotoRecipe.clamp(degrees, PhotoGeometry.straightenRange) * 10).rounded() / 10
        history.preview(refitted(next))
    }

    /// 遠近の直しのつまみ（「くわしく」だけ・2026-12-29）
    enum Perspective: String, CaseIterable, Identifiable {
        case vertical, horizontal

        var id: String { rawValue }

        var label: String {
            switch self {
            case .vertical: return L("縦の遠近", "Vertical")
            case .horizontal: return L("横の遠近", "Horizontal")
            }
        }

        /// 読み上げの名前（どちらへ動かすと何が起きるか）
        var spokenLabel: String {
            switch self {
            case .vertical: return L("縦の遠近。プラスで上が広がります", "Vertical perspective. Higher widens the top")
            case .horizontal: return L("横の遠近。プラスで右が広がります", "Horizontal perspective. Higher widens the right")
            }
        }

        var path: WritableKeyPath<PhotoGeometry, Double> { self == .vertical ? \.vertical : \.horizontal }
    }

    func perspectiveSlider(_ kind: Perspective) -> Double { (geometry[keyPath: kind.path] * 100).rounded() }

    /// 遠近を動かしている途中（離したら `endDrag`）
    mutating func dragPerspective(_ kind: Perspective, slider: Double) {
        endActionCompare()
        var next = current.sanitized
        next.geometry[keyPath: kind.path] = PhotoRecipe.clamp(slider, Self.adjustmentSliderRange).rounded() / 100
        history.preview(refitted(next))
    }

    /// 枠ごと動かす（`dx`・`dy` は枠の割合）
    mutating func moveCrop(from start: PhotoCropRect, dx: Double, dy: Double) {
        endActionCompare()
        var next = current.sanitized
        next.geometry.crop = PhotoGeometryPlan.moved(start, dx: dx, dy: dy)
        history.preview(next.sanitized)
    }

    /// 隅を引っぱる（`start` は引き始めの枠。選んだ比を保つ）
    mutating func dragCropCorner(_ corner: PhotoGeometryPlan.Corner, from start: PhotoCropRect, dx: Double, dy: Double) {
        guard let frame = cropFrameSize else { return }
        endActionCompare()
        var next = current.sanitized
        next.geometry.crop = PhotoGeometryPlan.dragged(start, corner: corner, dx: dx, dy: dy, ratio: cropRatio,
                                                       frameWidth: frame.width, frameHeight: frame.height)
        history.preview(next.sanitized)
    }

    /// 元に戻せる形の変更があるか
    var canResetGeometry: Bool { !geometry.isIdentity || geometry.aspect != .free }

    /// 切り抜き・回転・傾きを全部元に戻す（1手）
    mutating func resetGeometry() {
        guard canResetGeometry else { return }
        endActionCompare()
        var next = current
        next.geometry = .identity
        history.apply(next.sanitized)
    }

    /// 傾きを変えたあと、選んでいる比の枠を新しい土台に合わせ直す（比が崩れないように）
    private func refitted(_ recipe: PhotoRecipe) -> PhotoRecipe {
        var next = recipe
        guard let imageSize, let crop = next.geometry.crop else { return next.sanitized }
        let frame = PhotoGeometryPlan.frameSize(width: imageSize.width, height: imageSize.height, geometry: next.geometry)
        guard let ratio = PhotoGeometryPlan.ratio(next.geometry.aspect, frameWidth: frame.width, frameHeight: frame.height) else {
            return next.sanitized
        }
        let fitted = PhotoGeometryPlan.fitted(ratio: ratio, frameWidth: frame.width, frameHeight: frame.height,
                                              centerX: crop.x + crop.width / 2, centerY: crop.y + crop.height / 2)
        // 大きさは今の枠より大きくしない（引き締めた枠を傾きのたびに広げない）
        let scale = min(1, crop.width / fitted.width, crop.height / fitted.height)
        next.geometry.crop = PhotoCropRect(x: crop.x + crop.width / 2 - fitted.width * scale / 2,
                                           y: crop.y + crop.height / 2 - fitted.height * scale / 2,
                                           width: fitted.width * scale, height: fitted.height * scale).sanitized
        return next.sanitized
    }

    /// 描いてもらうレシピ。切り抜きの札では枠の外も見せる（切り抜く前の写真に枠を重ねる）。ほかの札では切った姿
    var previewRecipe: PhotoRecipe { tab == .crop ? current.withoutCrop : current }

    /// 見本を描く頼み1つ。色で示す範囲も一緒に渡し、動かしている途中の絵と印がずれないようにする
    struct PreviewJob: Equatable, Sendable {
        var recipe: PhotoRecipe
        /// 薄い色で示す範囲（`tintedRegion`。書き出しには入らない）
        var tint: PhotoRegion?
    }

    var previewJob: PreviewJob { PreviewJob(recipe: previewRecipe, tint: tintedRegion) }

    // MARK: - 写真に保存（2026-12-14）

    /// 保存の印の読み上げ
    static var saveButtonLabel: String { L("写真に保存", "Save to Photos") }

    /// 保存の結果の一言（写真の上に出す）
    static func saveMessage(for outcome: ComposeGuide.SaveOutcome) -> String {
        switch outcome {
        case .saved: return L("編集した写真を保存しました", "Saved the edited photo")
        case .denied, .restricted: return ComposeGuide.message(for: outcome)
        case .failed: return L("保存できませんでした。もう一度お試しください", "Couldn't save. Please try again.")
        }
    }

    // MARK: - 自分のフィルムの言葉

    static var saveFilmLabel: String { L("今の色を残す", "Save look") }

    static func saveFilmMessage(_ outcome: OwnFilmStore.SaveOutcome) -> String {
        switch outcome {
        case .saved(let film): return L("今の色を「\(film.name)」として残しました", "Saved this look as “\(film.name)”")
        case .full: return L("残せるのは\(OwnPhotoFilms.limit)個までです。使わないフィルムを長押しして削除してください",
                             "You can keep up to \(OwnPhotoFilms.limit) films. Touch and hold one you don't use to delete it.")
        case .failed: return L("残せませんでした。もう一度お試しください", "Couldn't save the look. Please try again.")
        }
    }

    /// 同じ色がもうあったとき（増やさない）
    static func sameFilmMessage(_ name: String) -> String {
        L("この色は「\(name)」に残してあります", "This look is already saved as “\(name)”")
    }

    static var filmChangeFailed: String { L("変えられませんでした。もう一度お試しください", "Couldn't make the change. Please try again.") }

    /// 傾きの文字（+1.5° / 0° / −2.0°）。負の符号はマイナス記号
    static func degreesText(_ degrees: Double) -> String {
        let d = (PhotoRecipe.clamp(degrees, PhotoGeometry.straightenRange) * 10).rounded() / 10
        if d == 0 { return "0°" }
        let body = String(format: "%.1f°", abs(d))
        return d > 0 ? "+" + body : "−" + body
    }

    /// つまみの値の文字（+12 / 0 / −5）。負の符号は文字のハイフンではなくマイナス記号
    static func valueText(_ slider: Double) -> String {
        let n = Int(PhotoRecipe.clamp(slider, adjustmentSliderRange).rounded())
        if n > 0 { return "+\(n)" }
        if n < 0 { return "−\(-n)" }
        return "0"
    }

    // MARK: - 取り消し・やり直し

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }
    mutating func undo() {
        endActionCompare()
        history.undo()
    }
    mutating func redo() {
        endActionCompare()
        history.redo()
    }

    /// `index` 番目の手まで戻る、進む（`steps` の `id`）
    mutating func goToStep(_ index: Int) {
        endActionCompare()
        history.go(to: index)
    }

    // MARK: - 長押しで編集前と比べる（owner 2026-10-02: 比べ方は長押し）

    /// 写真を長押しと認めるまでの時間（秒）。測るのは指を受ける部品（`PhotoEditTouchCatcher`）で、
    /// ただのタップで写真がちらつかないための待ち
    static let holdDelay: TimeInterval = 0.25

    /// 指の出来事。写真の長押しと、写真の下の「元の写真」で同じものを送る。**離すまで元の写真を出し続け、離したら必ず戻す**
    ///
    /// **2026-10-02 判断（owner の Before/After）: 出すのは元の写真（無編集）。** この編集を始めたときの姿
    /// （`PhotoEditHistory.original`）ではない
    enum Press: Equatable {
        case hold
        case ended
    }

    /// 写真の下の「元の写真」（押している間だけ元の写真）
    static var originalButtonLabel: String { L("元の写真", "Original") }

    mutating func press(_ event: Press) {
        comparingByAction = false
        history.setComparing(event == .hold)
    }

    /// 「編集前」の札を出すか（長押しと認めてから、指を離すまで。読み上げの操作で切り替えた間も）
    var showsBeforeLabel: Bool { history.isComparing }

    // MARK: - 読み上げの操作で編集前と比べる（2026-10-17 判断）

    // VoiceOver では長押しが届かず、編集前を見る道が無かった。
    // 写真の読み上げに操作「編集前を見る」を足し、**押すたびに切り替える**（離す合図が来ないので、
    // 押している間だけ、という形は取れない）。指の長押しの作りは変えない。
    // 切り替えたまま編集すると、写真が編集前のまま動かず「効いていない」と取り違えるので、
    // **編集したら編集後へ戻す**（`endActionCompare`）。長押しの最中のつまみ（二本指）は今までどおり

    /// 読み上げの操作で編集前を出しているか（長押しの比べとは分けて持つ）
    private(set) var comparingByAction = false

    /// 読み上げの操作「編集前を見る」「編集後に戻す」
    mutating func toggleCompare() {
        let next = !history.isComparing
        history.setComparing(next)
        comparingByAction = next
    }

    /// 写真の読み上げの操作の名前（今の向きの逆を言う）
    var compareActionName: String {
        showsBeforeLabel ? L("編集後に戻す", "Show the edited photo")
                         : L("編集前を見る", "Show the original")
    }

    /// 切り替えた後に読み上げる一言
    var compareAnnouncement: String {
        showsBeforeLabel ? L("編集前の写真を表示しています", "Showing the original photo")
                         : L("編集後の写真を表示しています", "Showing the edited photo")
    }

    /// 編集した。読み上げの操作で出していた編集前を戻す（長押しの比べは触らない）
    private mutating func endActionCompare() {
        guard comparingByAction else { return }
        comparingByAction = false
        history.setComparing(false)
    }

    // MARK: - 写真の欄に何を出すか（2026-10-03）

    enum PhotoShown: Equatable {
        /// 編集後の絵（`PhotoEditPreview.edited`）
        case edited
        /// 元の写真（無編集）
        case before
        /// 帯の編集済みサムネを仮に出す（編集後の最初の絵が届くまで）
        case placeholder
        /// 編集後の絵を描けなかった。元の写真を出し、描けなかったことを添える
        case beforeRenderFailed
        case spinner
        case failed
    }

    /// 写真の欄に何を出すか。
    ///
    /// 🔴 **編集済みの写真で開き直したとき、編集後の最初の絵が届くまで元の写真を札なしで出さない。**
    /// 以前は `edited ?? before` で、元の写真（無編集）が「編集前」の札なしで出て、編集が消えたように見えた。
    /// 今のレシピが無編集でないあいだは、帯の編集済みサムネ（あれば・長い辺 360px なので仮）か、スピナー。
    /// 長押しの間は元の写真（`showsBeforeLabel`）。
    ///
    /// `renderFailed`: 編集後の絵を描けなかった（まだ1枚も描けていない）。スピナーを回し続けず、
    /// 元の写真に「描けなかった」を添えて出す（2026-10-03）
    func photoShown(hasEdited: Bool, hasBefore: Bool, hasPlaceholder: Bool, failed: Bool,
                    renderFailed: Bool = false) -> PhotoShown {
        if showsBeforeLabel {
            if hasBefore { return .before }
            return failed ? .failed : .spinner
        }
        if hasEdited { return .edited }
        if failed { return .failed }
        if renderFailed { return hasBefore ? .beforeRenderFailed : .failed }
        if !current.isIdentity { return hasPlaceholder ? .placeholder : .spinner }
        return hasBefore ? .before : .spinner
    }

    // MARK: - 閉じる

    /// 「キャンセル」で確かめるか（編集前から変わっている）
    var asksBeforeDiscard: Bool { history.hasChanges }

    /// 「キャンセル」で返すレシピ。編集前のまま、この間に残したフィルムの控え（`PhotoRecipe.savedDials`）だけを足したもの
    var cancelled: PhotoRecipe { history.original }

    /// 「完了」で返すレシピ。動かしている途中の値も含めて確定したもの
    var finished: PhotoRecipe {
        var copy = history
        copy.commit()
        return copy.current
    }
}

/// 編集画面の見本を出す順番（純・2026-10-03）。描くのは `PhotoEditPreview`。
///
/// 1. **枠の大きさが取れるまで待つ**——最初の `onAppear` で枠が 0 のことがあり、以前は決め打ちの
///    1200px で読んでいた（大きい画面では粗く、小さい画面では無駄に重い）
/// 2. 画面用の写真と編集前の絵を読んで**先に出す**
/// 3. プリセットの見本は**後から**描く（読んだ写真を縮めて・原本を二度デコードしない）。
///    以前は見本9枚を描き終えるまで写真も出なかった
///
/// 画面を閉じたら（`disappeared`）取り消す。開き直しで枠が来たら始め直す（`run` で前の回の結果を捨てる）
struct PhotoEditLoadSteps: Equatable {

    enum Phase: Equatable {
        case waitingForSize
        case loadingPhoto(pixels: Int)
        case drawingThumbs
        case done
        case failed
        case cancelled
    }

    private(set) var phase: Phase = .waitingForSize
    /// 何回目に始めたか。描き終えた結果はこれが同じときだけ入れる
    private(set) var run = 0

    /// 枠の大きさが来た。**読み始めてよければ**写真を読む長い辺の画素数を返す
    /// （大きさが 0・壊れた値なら nil のまま待つ。始めるのは待っている間・取り消した後だけ）
    mutating func sized(box: CGSize, scale: Double) -> Int? {
        switch phase {
        case .waitingForSize, .cancelled: break
        default: return nil
        }
        guard let pixels = PhotoRenderer.previewPixelSize(box: box, scale: scale) else { return nil }
        run += 1
        phase = .loadingPhoto(pixels: pixels)
        return pixels
    }

    /// 写真を読み終えた（`ok`: 読めた）。見本を描き始めてよいか
    mutating func photoLoaded(_ ok: Bool, run: Int) -> Bool {
        guard run == self.run, case .loadingPhoto = phase else { return false }
        phase = ok ? .drawingThumbs : .failed
        return ok
    }

    /// 見本を1枚描き終えた。入れてよいか（取り消した・始め直した回のものは捨てる）
    func acceptsThumb(run: Int) -> Bool {
        run == self.run && phase == .drawingThumbs
    }

    mutating func thumbsDrawn(run: Int) {
        guard acceptsThumb(run: run) else { return }
        phase = .done
    }

    /// 描き終えたあとに見本が増えた（自分のフィルムを残した）。描き直しを始めてよいか
    /// （描いている途中なら、今の回が続けて描く）
    mutating func moreThumbs() -> Bool {
        guard phase == .done else { return false }
        phase = .drawingThumbs
        return true
    }

    /// 画面を閉じた。描き終えていなければ取り消す
    mutating func disappeared() {
        switch phase {
        case .done, .failed: return
        default: phase = .cancelled
        }
    }
}

/// 投稿画面の帯のサムネに付ける札（見本 3）。フィルムを選んでいればその名前
/// （「おまかせ」と「自分のフィルム」も）、調整だけなら「調整」、無編集なら付けない。
///
/// 2026-10-02 判断: 強さ 0 のプリセットは「選んでいるが効いていない」ので名前を出さない
/// （調整も無ければ無編集＝札なし）
enum PhotoEditBadge {
    static func text(for recipe: PhotoRecipe) -> String? {
        let r = recipe.sanitized
        guard !r.isIdentity else { return nil }
        if let choice = r.preset, choice.strength > 0, choice.resolvedLook?.isIdentity == false {
            return choice.name
        }
        return L("調整", "Adjusted")
    }
}

/// 投稿画面と編集の決まり（純）。
enum UploadEditRules {

    /// 送るときに書き出すか。**無編集なら書き出さない**——整えた `prepared` をそのまま送る
    /// （書き出すと JPEG をもう一度焼くぶん画質が落ち、時間もかかる）
    static func needsExport(_ recipe: PhotoRecipe) -> Bool {
        !recipe.isIdentity
    }

    /// 編集画面を開いてよいか。
    ///
    /// 🔴 **2026-10-02 判断: 再試行の鍵（staged）を控えている写真は編集させない。**
    /// 本体は置けたが保存が通ったか分からない写真で、前の保存が実は通っていた場合、
    /// 編集し直して新しい画像（新しい鍵）で送ると**同じ写真が2枚**になる（#136 の二重投稿の守り）。
    /// 公開範囲の錠（`UploadViewModel.visibilityLocked`）と同じ考え: まず「投稿する」を押し直して
    /// 前の送信の結末を確かめてもらう（届いていれば投稿済みとして外れる）。
    /// 送っている間も開かせない（送信は1枚ごとにその時点の写真を読む）
    static func canEdit(isStaged: Bool, isWorking: Bool) -> Bool {
        !isStaged && !isWorking
    }

    static let editLockMessage = L("前の送信が届いているかもしれません。先に、投稿をもう一度送ってください。",
                                   "Your last attempt may have gone through, so this photo can't be edited. Tap Post again first.")

    /// 編集した写真を書き出せなかったときの知らせ。**抜け道を添える**——書き出しが毎回落ちる写真でも、
    /// 編集を「なし」に戻せば整えた元の写真で送れる
    static func exportFailureMessage(_ reason: String?) -> String {
        let head = reason ?? L("編集した写真を書き出せませんでした", "Couldn't export the edited photo")
        return head + L("。編集を「なし」に戻すと元の写真で送れます",
                        ". Set the edit back to None to post the original photo.")
    }

    /// 送り始める前に編集した写真を書き出している進み（2026-10-03）。`index` は 1 から
    struct ExportProgress: Equatable {
        let index: Int
        let total: Int

        /// 投稿ボタンに出す短い文（送信中の「3/5」と同じ書き方）
        var label: String { L("書き出し中 \(index)/\(total)", "Exporting \(index)/\(total)") }
        /// 読み上げ
        var accessibilityLabel: String {
            L("編集した写真を書き出し中 \(index) / \(total)枚目", "Exporting edited photo \(index) of \(total)")
        }
    }

    /// 共有から外した写真があれば、そのことを知らせに足す（編集前の絵を黙って SNS に渡さない）
    static func withShareSkipped(_ summary: String?, skipped: Int) -> String? {
        guard skipped > 0 else { return summary }
        // 1.1.83（資料①）: 外すのはカードに使う先頭の1枚だけ（`UploadViewModel.cardLeadId`）。作れなければカードは出さない
        let note = L("編集した写真を共有カード用に用意できなかったため、カードは出していません（投稿は済んでいます）",
                     "The edited photo couldn't be prepared for the share card, so no card was made (the post itself went through).")
        guard let summary else { return note }
        return summary + L("　", " ") + note
    }

    /// 控えている鍵（`staged`）をやり直しに使ってよいか。**置いたときと同じ見た目のときだけ。**
    ///
    /// 編集の錠（`canEdit`）があるので、ふつうは同じになる。それでも違ったら（錠をすり抜けた）、
    /// 前の鍵の画像は今の編集と違う絵なので使わない——置き直す（古い鍵は片付けに回す）
    static func reusesStaged(stagedWith: PhotoRecipe?, current: PhotoRecipe) -> Bool {
        let before = stagedWith ?? .identity
        if before.isIdentity && current.isIdentity { return true }
        return before.sanitized.withoutSavedDials == current.sanitized.withoutSavedDials
    }
}

/// 描画を「最新だけ」にする順番待ち（純）。
///
/// つまみを動かすと、描き終わる前に次の値が来る。全部を順に描くと遅れが積もるので、
/// **描いている間に来た値は最後の1つだけ残し、途中の値は描かずに捨てる。**
/// 描き終えた絵は出してよい（表示中の絵より必ず新しい）
struct LatestOnlyQueue<Job: Equatable>: Equatable {
    private(set) var running: Job?
    private(set) var pending: Job?

    init() {}

    /// 新しい仕事。空いていれば今すぐ始めるものを返す。描いている最中なら待たせ（前の待ちは捨てる）、nil
    mutating func submit(_ job: Job) -> Job? {
        guard running != nil else {
            running = job
            return job
        }
        pending = job
        return nil
    }

    /// 描き終えた。次に始めるもの（待っていた最新）を返す
    mutating func finish() -> Job? {
        running = nil
        guard let next = pending else { return nil }
        pending = nil
        running = next
        return next
    }
}
