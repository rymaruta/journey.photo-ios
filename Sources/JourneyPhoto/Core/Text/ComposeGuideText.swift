import Foundation

/// 「作例を重ねて撮る」（板 ComposeGuide・2026-10-09。2026-10-17 から全員無料）の、画面を持たない決まり。
///
/// 画面は `Features/Spots/ComposeGuideView.swift`。ここは Linux でも試験で見張れる計算だけを置く:
/// 作例の濃さの範囲・作例の順（切り替え）・上の札の文・案内の札の文・距離と方角。
///
/// 🔴 **ありもしない数を出さない。** 板の案内の札は「あと [3] m 北へ。地平線を下の線に合わせる」だが、
/// 距離が出せるのは**作例に撮った位置があり、いまの位置も分かるとき**だけ。どちらかが無ければ
/// 距離の文は出さず「地平線を下の線に合わせる」だけにする。
/// 2026-10-09 時点で作例（`SpotSample`・サーバーの `SpotSample`）は撮った位置を持っていない
/// （本文 JSON の `samples` に緯度経度が無い）ので、画面はいつも後者になる。
/// 撮影地（スポット）の座標は「作例を撮った位置」ではないので代わりに使わない。
enum ComposeGuide {

    // MARK: - 作例の濃さ

    /// スライダーの範囲（板の `overlay`: 0〜1）。0〜100%を選べる
    static let opacityRange: ClosedRange<Double> = 0...1.0
    /// 開いたときの濃さ（板: 0.35〜0.45 の間）
    static let defaultOpacity = 0.4

    /// 範囲の内側に収める。数でない値（NaN）は既定に戻す
    static func clampedOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultOpacity }
        return min(max(value, opacityRange.lowerBound), opacityRange.upperBound)
    }

    /// 濃さの読み上げの値（「40%」）。0〜0.8 を百分率で
    static func opacityPercent(_ value: Double) -> String {
        "\(Int((clampedOpacity(value) * 100).rounded()))%"
    }

    // MARK: - 作例の順

    /// 次の作例（最後の次は最初へ戻る）。作例が無ければ 0
    static func next(after index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (normalized(index, count: count) + 1) % count
    }

    /// 前の作例（最初の前は最後へ）
    static func previous(before index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return (normalized(index, count: count) + count - 1) % count
    }

    /// 範囲の外の番号（作例が減った・壊れて隠れた）を内側へ戻す
    static func normalized(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(index, 0), count - 1)
    }

    /// 左右に払ったときの行き先。**左へ払う＝次・右へ払う＝前**（写真の送りと同じ向き）。
    /// 短い払いは切り替えない（濃さのスライダーや撮影の指と紛れないように）
    static func swiped(index: Int, count: Int, translationWidth: Double,
                       threshold: Double = ComposeGuide.swipeThreshold) -> Int {
        guard count > 1, abs(translationWidth) >= threshold else { return normalized(index, count: count) }
        return translationWidth < 0 ? next(after: index, count: count) : previous(before: index, count: count)
    }

    /// 払いとみなす横の長さ（pt）
    static let swipeThreshold = 60.0

    // MARK: - 上の札

    /// 板: 「[撮影地の名前] · 写真 [2] / [6]」（2026-12-07 判断: 「作例」は中の言葉なので「写真」・札 #844）。番号は 1 から
    static func counter(spotName: String, index: Int, count: Int) -> String {
        let shown = count > 0 ? normalized(index, count: count) + 1 : 0
        return L("\(spotName)\u{2002}写真 \(shown) / \(count)", "\(spotName)\u{2002}Photo \(shown) / \(count)")
    }

    /// 上の札の読み上げ（「鍋ヶ滝、写真2枚目、全6枚」）
    static func counterAccessibility(spotName: String, index: Int, count: Int) -> String {
        let shown = count > 0 ? normalized(index, count: count) + 1 : 0
        return L("\(spotName)、写真\(shown)枚目、全\(count)枚",
                 "\(spotName), photo \(shown) of \(count)")
    }

    // MARK: - 重ねる写真の呼び名

    /// 左下のサムネ（重ねる写真を隠す・出す）の読み上げの名前。
    /// 2026-12-07 判断（札 #844）: 重ねる写真の呼び名を1つにそろえる。観光スポットの写真は、狭い切り替えのボタンだけ
    /// 「スポットの写真」、読み上げと説明は「観光スポットの写真」（CLAUDE.md の場所の呼び名）。写真ライブラリから
    /// 選んだ写真を重ねているときは、観光スポットの写真ではないので「選んだ写真」と言う
    static func overlayName(_ source: ReferenceOverlayState.Source) -> String {
        switch source {
        case .samples: return L("観光スポットの写真", "Spot photo")
        case .library: return L("選んだ写真", "Your chosen photo")
        }
    }

    /// サムネを押したときに何が起きるか（読み上げの説明）
    static func overlayToggleHint(_ source: ReferenceOverlayState.Source, hidden: Bool) -> String {
        switch (source, hidden) {
        case (.samples, true): return L("観光スポットの写真を重ねます", "Shows the spot photo")
        case (.samples, false): return L("観光スポットの写真を隠します", "Hides the spot photo")
        case (.library, true): return L("選んだ写真を重ねます", "Shows your chosen photo")
        case (.library, false): return L("選んだ写真を隠します", "Hides your chosen photo")
        }
    }

    /// サムネを押したあとの知らせ（読み上げ）
    static func overlayToggleAnnouncement(_ source: ReferenceOverlayState.Source, hidden: Bool) -> String {
        switch (source, hidden) {
        case (.samples, true): return L("観光スポットの写真を隠しました", "Spot photo hidden")
        case (.samples, false): return L("観光スポットの写真を重ねました", "Spot photo shown")
        case (.library, true): return L("選んだ写真を隠しました", "Your chosen photo hidden")
        case (.library, false): return L("選んだ写真を重ねました", "Your chosen photo shown")
        }
    }

    // MARK: - 案内の札

    /// 着いたとみなす距離（m）。これより近ければ「あと何 m」は言わない（GPS の揺れの内側）
    static let arrivedMeters = 2.0
    /// 案内する距離の上限（m）。これより遠ければ現地に居ないので、歩く案内はしない
    static let guidedMaxMeters = 1_000.0

    /// 構図の一言（板の後半）。距離が出せないときはこれだけを出す
    static var horizonTip: String {
        L("地平線を下の線に合わせる", "Line up the horizon with the lower line")
    }

    /// 案内の札の文。
    ///
    /// - 撮った位置（`target`）・いまの位置（`current`）のどちらかが無い → 「地平線を下の線に合わせる」
    /// - 着いている（2 m 未満）・遠すぎる（1 km 超）→ 同じく一言だけ
    /// - それ以外 → 「あと 3 m 北へ。地平線を下の線に合わせる」
    static func hint(current: Photo.Coords?, target: Photo.Coords?) -> String {
        guard let move = movement(current: current, target: target) else { return horizonTip }
        return L("あと \(move.distance) \(move.direction.ja)へ。\(horizonTip)",
                 "\(move.distance) to the \(move.direction.en). \(horizonTip)")
    }

    /// 案内の札の文（2026-10-10・構図を選べるようになってから）。構図の一言（`CompositionKind.tip`）を使い、
    /// 歩く案内が出せるときだけ前に「あと 3 m 北へ。」を付ける。構図が「なし」で歩く案内も無ければ nil（札を出さない）
    static func hint(current: Photo.Coords?, target: Photo.Coords?, tip: String?) -> String? {
        let move = movement(current: current, target: target)
        switch (move, tip) {
        case (nil, nil): return nil
        case (nil, let tip?): return tip
        case (let move?, nil):
            return L("あと \(move.distance) \(move.direction.ja)へ", "\(move.distance) to the \(move.direction.en)")
        case (let move?, let tip?):
            return L("あと \(move.distance) \(move.direction.ja)へ。\(tip)", "\(move.distance) to the \(move.direction.en). \(tip)")
        }
    }

    // MARK: - 撮る向き

    /// 撮る回転角（`ComposeCamera.capture`）。端末の向きの係（`AVCaptureDevice.RotationCoordinator` の
    /// `videoRotationAngleForHorizonLevelCapture`）の値をそのまま使う。係が無い（組み立て前）・数でないときは縦（90°）。
    /// 2026-10-10: 以前は 90° 決め打ちで、横に持って撮った写真が横倒しのまま残る疑いがあった
    static func captureAngle(coordinator: Double?) -> Double {
        guard let coordinator, coordinator.isFinite else { return 90 }
        return coordinator
    }

    // MARK: - 撮れる範囲の枠

    /// 撮れる範囲の縦横比（撮影の場は `.photo`＝4:3 の写真。縦持ちの画面では 3:4）
    static let frameAspect = 3.0 / 4

    /// 映像の枠（3:4）の大きさ。空いている面（`width`×`height`）にいちばん大きく収める。
    /// 余った上下（または左右）は黒い地のまま（2026-10-10 owner の決定）
    static func viewfinderSize(width: Double, height: Double) -> (width: Double, height: Double) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return (0, 0) }
        if width / height <= frameAspect {
            return (width, width / frameAspect)
        }
        return (height * frameAspect, height)
    }

    /// 歩く案内（距離の文と方角）。出せないときは nil
    struct Movement: Equatable {
        /// 「3 m」「1.2 km」
        let distance: String
        let direction: Compass
        /// 北から時計回りの角度（矢印を回すのに使う）
        let bearing: Double
    }

    static func movement(current: Photo.Coords?, target: Photo.Coords?) -> Movement? {
        guard let current, let target, valid(current), valid(target) else { return nil }
        let meters = distanceMeters(from: current, to: target)
        guard meters.isFinite, meters >= arrivedMeters, meters <= guidedMaxMeters else { return nil }
        let bearing = bearingDegrees(from: current, to: target)
        return Movement(distance: distanceLabel(meters: meters), direction: Compass(bearing: bearing), bearing: bearing)
    }

    /// 距離の書き方: 1 km 未満は 1 m 単位（「3 m」）、それ以上は 0.1 km 単位（「1.2 km」）
    static func distanceLabel(meters: Double) -> String {
        if meters < 999.5 { return "\(Int(meters.rounded())) m" }
        return String(format: "%.1f km", meters / 1000)
    }

    /// 2点間の距離（m）。式は `TravelDistance.kilometers`（Web の `haversineKm`）と同じ
    static func distanceMeters(from: Photo.Coords, to: Photo.Coords) -> Double {
        TravelDistance.kilometers(from: from, to: to) * 1000
    }

    /// `from` から見た `to` の方角（北から時計回り・0〜360）
    static func bearingDegrees(from: Photo.Coords, to: Photo.Coords) -> Double {
        let lat1 = from.lat * .pi / 180, lat2 = to.lat * .pi / 180
        let dLng = (to.lng - from.lng) * .pi / 180
        let y = sin(dLng) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        let degrees = atan2(y, x) * 180 / .pi
        return (degrees + 360).truncatingRemainder(dividingBy: 360)
    }

    /// 8方位
    enum Compass: Int, CaseIterable, Equatable {
        case north, northEast, east, southEast, south, southWest, west, northWest

        /// 角度から（各方位の両側 22.5° ずつ）
        init(bearing: Double) {
            let b = bearing.isFinite ? (bearing.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) : 0
            self = Compass(rawValue: Int((b + 22.5) / 45) % 8) ?? .north
        }

        var ja: String { ["北", "北東", "東", "南東", "南", "南西", "西", "北西"][rawValue] }
        var en: String {
            ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][rawValue]
        }
    }

    private static func valid(_ c: Photo.Coords) -> Bool {
        c.lat.isFinite && c.lng.isFinite && abs(c.lat) <= 90 && abs(c.lng) <= 180
    }

    // MARK: - 入口

    /// 入口を出すか。**作例が1枚も無いスポットでは出さない**
    static func showsEntry(sampleCount: Int) -> Bool { sampleCount > 0 }

    /// 撮る画面を開いたときの作例（2026-10-10）。**作例の帯で押した1枚から始める**
    /// （owner の報告「1枚目しか重ねられない」・TestFlight 1.0.84）。入口のボタンは `nil`＝1枚目。
    ///
    /// 押した1枚は**出典のページ（`sourceUrl`）で探す**——番号で渡すと、開くまでのあいだに読めなかった
    /// 作例が帯から隠れて、別の1枚から始まる。見つからなければ 1枚目
    static func startIndex(of sourceUrl: URL?, in samples: [SpotSample]) -> Int {
        guard let sourceUrl, let i = samples.firstIndex(where: { $0.sourceUrl == sourceUrl }) else { return 0 }
        return i
    }

    /// 撮る画面を開く頼み（`fullScreenCover(item:)` に渡す）。開くたびに別の頼みにする
    /// （同じ1枚を続けて開いても作り直す）。
    ///
    /// 2026-10-10 判断: **開いた時点の作例の並びを持つ。** 撮る画面を開いている間も裏の帯は読み込みを
    /// 続け、読めなかった1枚は帯から隠れる（`OfficialSpotView.brokenSamples`）。今の並びをそのまま
    /// 渡すと、撮る画面の番号はそのままで並びだけ縮み、見ている作例が別の1枚にずれる
    struct Launch: Identifiable, Equatable {
        let id = UUID()
        /// 撮る画面に渡す作例（開いた時点で固定）
        let samples: [SpotSample]
        /// 始める作例の番号（`samples` の中）
        let start: Int

        /// - Parameters:
        ///   - sample: 始める作例の出典のページ（帯で押した1枚）。入口のボタンは nil＝1枚目
        ///   - samples: いま帯に出している作例
        init(sample: URL?, samples: [SpotSample]) {
            self.samples = samples
            self.start = ComposeGuide.startIndex(of: sample, in: samples)
        }
    }

    // 2026-10-17 判断（owner）: **「作例・構図を重ねて撮る」は全員無料。** 入口を押したときの行き先
    // （Pro なら撮る画面・そうでなければ Pro の案内・確かめられなければ知らせ）は外した。
    // 開く前にサーバーへ何も聞かない（`ComposeGuideLauncher.open`）——圏外でも、ログインしていなくても撮れる。
    // ログインが要るのは撮った1枚を投稿するときだけで、投稿画面（`UploadView`）がログインを求める。
    // 写真への保存（`ComposeCamera.save`）は端末の中だけで済む

    // MARK: - 撮ったあと

    /// 写真の保存の結果（知らせの文）
    enum SaveOutcome: Equatable {
        case saved
        /// 写真への追加が許可されていない
        case denied
        /// 端末の制限（スクリーンタイムなど）で足せない。設定の「写真」では変えられない
        case restricted
        case failed
    }

    static func message(for outcome: SaveOutcome) -> String {
        switch outcome {
        case .saved: return L("保存しました", "Saved to Photos")
        case .denied: return L("写真に保存できません", "Can't save to Photos")
        case .restricted: return L("この iPhone では、写真への保存が制限されています", "Saving to Photos is restricted on this iPhone")
        case .failed: return L("保存できませんでした", "Couldn't save the photo")
        }
    }

    // MARK: - カメラが使えないとき

    /// カメラの使える・使えないの段（`AVAuthorizationStatus` と、端末にカメラがあるか から決める）
    enum CameraState: Equatable {
        /// まだ確かめている（許可を尋ねている）
        case preparing
        case ready
        /// 許可されていない（設定アプリへ誘導する）
        case denied
        /// 保護者の設定などで使えない（設定アプリでは変えられないことがある）
        case restricted
        /// この端末にカメラが無い（シミュレータ）・開けなかった
        case unavailable
    }

    /// カメラが使えないときの見出しと説明。使えるときは nil
    static func blockedText(_ state: CameraState) -> (title: String, detail: String)? {
        switch state {
        case .preparing, .ready:
            return nil
        case .denied:
            return (L("カメラの使用が許可されていません", "Camera access is off"),
                    L("写真を重ねて撮るには、設定アプリでカメラを許可してください。",
                      "To shoot with a photo overlay, allow camera access in Settings."))
        case .restricted:
            return (L("カメラを使えません", "Camera unavailable"),
                    L("この端末の設定（スクリーンタイムなど）でカメラが制限されています。",
                      "The camera is restricted on this device (for example, by Screen Time)."))
        case .unavailable:
            return (L("カメラを使えません", "Camera unavailable"),
                    L("この端末ではカメラを開けませんでした。", "Couldn't open the camera on this device."))
        }
    }

    /// 設定アプリへの誘導を出すか（許可を断ったときだけ。制限・カメラ無しは設定で直らない）
    static func offersSettings(_ state: CameraState) -> Bool { state == .denied }
}

/// 参考写真の選択と変形。写真を選ぶ操作をキャンセルした場合はこの状態を変更しない。
/// 画像そのものは画面のメモリだけに持ち、保存・アップロードには渡さない。
struct ReferenceOverlayState: Equatable {
    enum Source: Equatable { case samples, library }

    var source: Source = .samples
    var hidden = false
    var mirrored = false
    var scale = 1.0
    /// 指で動かした量。**枠の幅と高さに対する割合**（pt で持つと、枠が縮んだときに映像とずれる）
    var offsetX = 0.0
    var offsetY = 0.0

    static let scaleRange = 0.5...4.0

    mutating func useLibrary() {
        source = .library
        hidden = false
        resetPosition()
    }

    mutating func useSamples() {
        source = .samples
        hidden = false
    }

    mutating func resetPosition() {
        scale = 1
        offsetX = 0
        offsetY = 0
    }

    mutating func setScale(_ value: Double) {
        guard value.isFinite else { return }
        scale = min(max(value, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
    }

    /// 枠の上で指が動いた分を足す
    mutating func moveBy(_ translation: CGSize, in frame: CGSize) {
        guard frame.width > 0, frame.height > 0 else { return }
        let x = Double(translation.width / frame.width), y = Double(translation.height / frame.height)
        guard x.isFinite, y.isFinite else { return }
        offsetX += x
        offsetY += y
    }

    /// 写真の真ん中を枠のどこに置くか（`dragging` は動かしている途中の指の分）
    func center(in frame: CGSize, dragging: CGSize = .zero) -> CGPoint {
        CGPoint(x: frame.width * CGFloat(0.5 + offsetX) + dragging.width,
                y: frame.height * CGFloat(0.5 + offsetY) + dragging.height)
    }
}

/// 画面写真の試験（`ScreenshotTests`）だけが、カメラの無いシミュレータでも構図の線を出すための鍵（2026-10-09）。
///
/// 2026-10-17: 撮る画面は全員無料になったので、Pro の確かめを飛ばす役目は無くなった（開くのに鍵は要らない）。
/// 残る役目は、映像が出ていなくても線を描くこと（`ComposeGuideView.showsLines`）だけ。
/// **Release では必ず false**（`#if DEBUG`・`PreviewSession` と同じ決まり）。`-JPComposeGuidePreview YES` で渡す
enum ComposeGuideAccess {
    static let defaultsKey = "JPComposeGuidePreview"

    static var previewUnlocked: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: defaultsKey)
        #else
        return false
        #endif
    }
}
