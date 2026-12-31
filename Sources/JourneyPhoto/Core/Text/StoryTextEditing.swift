import Foundation

/// ストーリーの文字を**写真の上で直接打つ**ときの決まり（`StoryTextTypingView`）。
///
/// owner・2026-09-30「文字などの入力の UI や機能にまだ納得いってない・使いづらい」。
/// 以前は「文字と札」に入る → 「文字」を押す → 下の欄を押す、の3段で、打つ欄は写真の下にあった。
/// いまは**「Aa」を押すとすぐキーボードが出て、写真の上の真ん中に大きく打つ**（Instagram と同じ形）。
///
///  - 新しい文字は空で始める。**打ち終えて空なら置かない**（見えない物を焼き込まない）
///  - 置いた文字を押すと、同じ画面で打ち直す（時刻・日付・スタンプは打ち直せない＝開かない）
///  - 見た目（白・黒・帯・縁取り）と揃えは、押すたびに次へ回す（1つのボタンに畳む）
enum StoryTextEditing {

    /// 新しい文字を置く位置（真ん中より少し上。真ん中だと写真の主役に重なりやすい）
    static let newTextY = 0.35

    /// 1枚に置ける数を超えたときの知らせ。作る画面（`StoryComposerView`）と並び（`StickerTray`）で同じ文
    /// （2026-11-30 判断: 呼び名は道具の札と同じ「文字とスタンプ」にそろえた。前は「文字と札」で、英語も2通りあった）
    static var fullMessage: String {
        L("文字とスタンプは1枚に\(TextOverlay.maxCount)個までです", "Up to \(TextOverlay.maxCount) items per photo")
    }

    /// 新しい自由な文字（空・明朝）。**1枚の上限（`TextOverlay.maxCount`）に達していれば nil**
    static func newText(in overlays: [TextOverlay]) -> TextOverlay? {
        guard overlays.count < TextOverlay.maxCount else { return nil }
        return TextOverlay(text: "", x: 0.5, y: newTextY, kind: .text, face: .mincho)
    }

    /// 押したときに打つ画面を開く札か。**スタンプ以外は開く**——時刻・日付は文字を直せないが、
    /// 書体・色・大きさは打つ画面で直す（以前の下の操作欄の役目。「文字と札」モードと一緒に外した）。
    /// スタンプは絵文字なので直すものが無い（つまむ・回す・ゴミ箱で扱う）
    static func opensTyping(_ overlay: TextOverlay) -> Bool {
        overlay.kind.hasTypography
    }

    /// 打つ画面で、打っている文字の後ろに**明るい下敷き**を敷くか。
    /// 打つ画面は写真を黒で暗くするので、暗い文字（黒の見た目・暗い色の縁取り）は
    /// 背景に溶けて**打っても何も出ていないように見えた**（2026-09-30・owner
    /// 「文字入力してるけど出てこない」。黒の見た目の白い縁は字の大きさの 1.5% しか無い）。
    /// 暗くした写真（ほぼ黒）に対する読みやすさの比が 3 に届かない色だけ敷く。
    /// 帯は黒い地に明るい字なので要らない。**置いたあと・焼き込みは変えない**（打っている間だけ）
    static func typingNeedsLightPlate(_ overlay: TextOverlay) -> Bool {
        guard overlay.style != .banner, overlay.kind.hasTypography else { return false }
        return BrandPalette.contrast(overlay.drawnHex, 0x000000) < 3
    }

    /// 打ち終えた。**空になった札は取り除く**（新しく足した札も、打ち直して消した札も）
    static func finish(_ overlays: [TextOverlay], id: UUID) -> [TextOverlay] {
        overlays.filter { $0.id != id || !$0.isEmpty }
    }

    /// 打つ画面の「キャンセル」（板 v2 `StoryComposerText` の上の段の左）。**打ち始める前に戻す**:
    /// `original` が nil（この画面を開くときに新しく足した札）なら取り除き、
    /// あれば打つ前の札（文字・書体・色・背景・大きさ・揃え）に戻す。
    /// 2026-10-16 判断: 戻したあとは呼ぶ側が「完了」と同じ片付け（`finish`・曲の札の外し）を通す
    static func cancel(_ overlays: [TextOverlay], id: UUID, original: TextOverlay?) -> [TextOverlay] {
        guard let original else { return overlays.filter { $0.id != id } }
        return overlays.map { $0.id == id ? original : $0 }
    }

    // MARK: - 三分割の線（2026-12-21）

    /// 写真に三分割の線（`ThirdsGridLines`）を出すか。owner「文字書くときとかなど写真にグリッドでたほうがいいね」。
    /// **置き場所を決めるのは指で動かす時**なので、出すのは動かしている間だけ:
    ///  - 文字・札・スタンプを指で動かしている間（`draggingOverlay`）
    ///  - 投票の札を指で動かしている間（`draggingVote`）
    ///  - どちらも**2本指が入って相殺された回は出さない**（ゴミ箱と真ん中の線と同じ条件）
    /// 文字を打つ間は出さない（2026-12-21 のレビュー）: 打つ画面の黒 55% の幕の下でほとんど見えず、打っている文字は
    /// 置いた位置ではなく画面の真ん中に出るので、置き場所の目安にもならない。ひとことの欄を打つ間も出さない
    /// （ひとことは決まった所に出て置き場所を選ばない）。
    /// 書き出しはデータから描き直すので、出していても線は焼き込まれない（`ThirdsGrid` の注記）
    static func showsThirdsGrid(draggingOverlay: Bool, dragSpoiled: Bool,
                                draggingVote: Bool, voteDragSpoiled: Bool) -> Bool {
        (draggingOverlay && !dragSpoiled) || (draggingVote && !voteDragSpoiled)
    }

    // MARK: - 置いた直後の案内（板 v2「指で動かす · 2本指で回す」）

    /// 案内の文言（本文 12pt 以上で出す）
    static var placeHint: String { L("指で動かす、2本指で回す", "Drag to move, twist with two fingers to rotate") }

    /// 端末に1回だけの印（UserDefaults）
    static let placeHintShownKey = "story.placeHintShown"

    /// 案内を出すか。**文字を置いた（打ち終えて札が残った）直後で、この端末でまだ出していないときだけ**
    static func shouldShowPlaceHint(placed: Bool, defaults: UserDefaults = .standard) -> Bool {
        placed && !defaults.bool(forKey: placeHintShownKey)
    }

    /// 出した印を付ける（出した時点で付ける——押して消さずに閉じても二度は出さない）
    static func markPlaceHintShown(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: placeHintShownKey)
    }

    // MARK: - 書いた文を残す・ほかの写真にも入れる（2026-12-22）

    /// 写真に焼き込む文字を、文として1本に繋ぐ（`photoText`）。**自由な文字だけ**——撮影地・曲・時刻・タグの札は
    /// 文ではない。投稿として残したときの題と、見る人の読み上げに使う（見る画面には描かない）。
    /// 改行は空白に、長さはひとことと同じ 200（サーバーと同じ UTF-16）。無ければ nil
    static func photoText(_ overlays: [TextOverlay]) -> String? {
        let parts = overlays.filter { $0.kind == .text }
            .map { $0.text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ") }
            .filter { !$0.isEmpty }
        let joined = PostLimits.clamp(parts.joined(separator: " "), limit: PostLimits.storyCaption)
        return joined.isEmpty ? nil : joined
    }

    /// 「すべてに入れる」を出すか。何枚かあって、新しく足した自由な文字を打っているときだけ
    /// （置いてある文字を直すときに出すと、直すたびにほかの写真へ増える）
    static func offersAllShots(shotCount: Int, isNew: Bool, kind: TextOverlay.Kind?) -> Bool {
        shotCount > 1 && isNew && kind == .text
    }

    /// ほかの写真に入れる写し。置き場所は同じ割合。大きさは写真の短い辺に対する割合なので、
    /// **画面で同じ大きさに見えるように**短い辺の比で直す（横長の写真だけ字が大きくならない）
    static func copy(_ overlay: TextOverlay, fromShortSide: Double, toShortSide: Double) -> TextOverlay {
        var same = TextOverlay(text: overlay.text, x: overlay.x, y: overlay.y, size: overlay.size, style: overlay.style,
                               kind: overlay.kind, face: overlay.face, ink: overlay.ink, rotation: overlay.rotation)
        same.customHex = overlay.customHex
        same.align = overlay.align
        guard fromShortSide > 0, toShortSide > 0 else { return same }
        return same.scaled(by: fromShortSide / toShortSide)
    }

    /// ほかの写真に入れたとき、上限で入らなかった写真があった知らせ
    static var copyFullMessage: String {
        L("文字とスタンプがいっぱいの写真には入れられませんでした", "Some photos were full, so the text wasn't added to them")
    }

    // MARK: - 前の版の「ひとこと」の欄（下書き・直しに戻した投稿に残っているときだけ）

    /// 欄を描くか。**書いてあるか、打っているときだけ**（空のまま打つのをやめたら消える・2026-10-29 owner
    /// 「ひとことを書くに何も入力しなかった場合も残っちゃうの嫌だな」）。
    /// 2026-12-22: 新しくひとことを書く入口は無い（文字の1つにまとめた）。前の版の下書きに在るひとことは、
    /// 見た目も送り方も変えずに出し、押せば直せる
    static func showsCaptionField(caption: String, focused: Bool) -> Bool {
        !caption.isEmpty || focused
    }

    /// 写真の何も無い所を押したときにすること（札・投票の上では札が先に取るので、ここには来ない）
    enum PhotoTap: Equatable {
        /// 投票の欄を閉じるだけ（前からの動き）
        case closeVote
        /// 前の版のひとことを打ち終える
        case endCaption
        /// 写真の上に文字を書き始める（右の「文字」と同じ。まだ文字の無い写真だけ）
        case startText
        /// 何もしない（置いてある文字は、文字そのものを押して直す）
        case none
    }

    /// 写真を押したときの動き。2026-10-29 判断: 開いている欄を閉じるのが先（押した指で2つのことを起こさない）、
    /// **書いてあるときは打ち始めない**（写真を触るたびにキーボードが出るのは煩い。足すのは右の「文字」）
    static func photoTap(hasText: Bool, captionFocused: Bool, voteOpen: Bool) -> PhotoTap {
        if voteOpen { return .closeVote }
        if captionFocused { return .endCaption }
        return hasText ? .none : .startText
    }

    /// この1枚にもう文字があるか（前の版のひとことは全部の写真に出るので、在ればどの写真も「ある」）
    static func hasText(caption: String, overlays: [TextOverlay]) -> Bool {
        !caption.isEmpty || overlays.contains { $0.kind == .text }
    }

    /// 2本指の操作（つまむ・回す）を離した直後に、1回押しを無視する長さ（秒）
    static let photoTapAfterTwoFingers: TimeInterval = 0.35

    /// 写真の1回押しを受けるか。**2本指で操作している間と、離した直後は受けない**——指を離す順で
    /// 1回押しに見え、写真を大きくしただけでキーボードが出るのを防ぐ（2026-10-29 のレビュー）
    static func acceptsPhotoTap(twoFingerActive: Bool, twoFingerEndedAt: Date?, now: Date = Date()) -> Bool {
        guard !twoFingerActive else { return false }
        guard let ended = twoFingerEndedAt else { return true }
        return now.timeIntervalSince(ended) >= photoTapAfterTwoFingers
    }

    /// 入口の案内の文言（写真の上・白・本文 13pt）
    static var textHint: String { L("写真を押すと、文字を書けます", "Tap the photo to add text") }

    /// 入口の案内を出しておく秒数（読んだら消える。押しても消える）
    static let textHintSeconds: Double = 4

    /// 端末に1回だけの印（UserDefaults）。前の案内「ひとことを書けます」を見た人には出さない（押す所は同じ）
    static let textHintShownKey = "story.captionHintShown"

    /// 入口の案内を出すか。**文字がまだ無く、この端末でまだ出していないときだけ**（2026-10-29 判断:
    /// 毎回出すと、また写真の上に何か残る、になる。見つからない人には右の「文字」がある）
    static func shouldShowTextHint(hasText: Bool, defaults: UserDefaults = .standard) -> Bool {
        !hasText && !defaults.bool(forKey: textHintShownKey)
    }

    /// 出した印を付ける（出した時点で付ける）
    static func markTextHintShown(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: textHintShownKey)
    }

    /// 揃えを次へ（中央 → 左 → 右 → 中央）。**改行できる自由な文字だけ**
    static func nextAlign(_ overlay: TextOverlay) -> TextOverlay {
        guard overlay.kind.allowsNewlines else { return overlay }
        var next = overlay
        switch overlay.align {
        case .center: next.align = .leading
        case .leading: next.align = .trailing
        case .trailing: next.align = .center
        }
        return next
    }

    /// 画面上の写真の短い辺（pt）。写真は枠いっぱいに**埋めて**敷く（`TextOverlay.filledRect`）ので、
    /// 置いたあとの文字（`StoryCanvas`）と同じ基準になる。写真の大きさが分からなければ枠を写真とみなす。
    /// 枠が測れていなければ 0（呼ぶ側が画面の幅で代える）
    static func photoShortSide(canvas: CGSize, image: CGSize?) -> Double {
        guard canvas.width > 0, canvas.height > 0 else { return 0 }
        let rect = TextOverlay.filledRect(image: image ?? canvas, in: canvas)
        return Double(min(rect.width, rect.height))
    }

    /// 打つ画面で見せる文字の大きさ（pt）。**焼き込みと同じ式**（写真の短い辺 × 割合・`TextOverlay.fontSize`）
    /// に、画面上の写真の短い辺を入れる。分からない（0）ときは画面の幅の割合で代える
    static func typingFontSize(_ overlay: TextOverlay, photoShortSide: Double, fallbackWidth: Double) -> Double {
        let side = photoShortSide > 0 ? photoShortSide : fallbackWidth
        return max(1, side * overlay.size)
    }

    /// 打つ画面で縮めて見せる下限（これより小さいと字もキャレットも掴めない）
    static let minFitScale = 0.35

    /// 打つ画面で文字を縮めて見せる倍率（`minFitScale`〜1）。**文字そのものの大きさは変えない**。
    /// `available` は打つ画面の空き（右の縦のつまみを避けた幅・キーボードの上の高さ）で、
    /// **写真の枠ではない**——写真からはみ出すかは `overflow` で別に見る（同じ物差しにすると、
    /// 写真に収まる11〜14字の一言でも「写真の幅を超えています」と出た・ab63fb0 のレビュー）。
    /// 横に流さないのは、キャレットが画面の外へ出て追えなかったから（92a38d7 のレビュー）
    static func fitScale(content: CGSize, available: CGSize, minimum: Double = minFitScale) -> Double {
        guard content.width.isFinite, content.height.isFinite,
              available.width > 0, available.height > 0 else { return 1 }
        var scale = 1.0
        if content.width > available.width { scale = min(scale, Double(available.width / content.width)) }
        if content.height > available.height { scale = min(scale, Double(available.height / content.height)) }
        return max(minimum, scale)
    }

    /// 仕上がりが画面（写真の枠）からはみ出す向き。置いたあと・焼き込みは折り返さず、
    /// 枠の外は切れる。打つ画面はこれで断り書きを出す
    struct Overflow: Equatable {
        var width = false
        var height = false
        var any: Bool { width || height }
    }

    /// 札の**置き場所（中心）と回しを入れて**、仕上がりが枠からはみ出すか。大きさだけで比べると、
    /// 端に寄せた札は収まる大きさでも切れるのに断らず、縦に回した長い札は収まるのに断った
    /// （9702932 のレビュー）。`content` は回す前の大きさ
    static func overflow(content: CGSize, center: CGPoint, rotation: Double, canvas: CGSize) -> Overflow {
        guard canvas.width > 0, canvas.height > 0, content.width > 0, content.height > 0 else { return Overflow() }
        let c = abs(cos(rotation)), s = abs(sin(rotation))
        let w = Double(content.width) * c + Double(content.height) * s
        let h = Double(content.width) * s + Double(content.height) * c
        let x = Double(center.x), y = Double(center.y)
        let tolerance = 0.5
        return Overflow(width: x - w / 2 < -tolerance || x + w / 2 > Double(canvas.width) + tolerance,
                        height: y - h / 2 < -tolerance || y + h / 2 > Double(canvas.height) + tolerance)
    }

    /// 打つ画面の並べ方（縮み・横のずらし・下寄せ）
    struct TypingLayout: Equatable {
        var scale: Double
        /// 真ん中に置いた位置から横にずらす量（pt・縮めた後の見た目の座標）。**キャレット（最終行の末尾）が
        /// 枠に入るように**ずらす。端に寄せる形では、寄るのが欄全体の端でキャレットではないので、
        /// 前の行が長いと打っている行が丸ごと外に出た（fb7acab のレビュー）
        var offsetX: Double
        /// 縮めても縦に収まらないとき、下（いま打っている最終行）を見せる
        var pinBottom: Bool
    }

    /// 打つ画面の並べ方を決める。`typing`（欄に見えている大きさ・帯の余白込み）を打つ画面の空き
    /// `available` に縮めて収める。縮めても枠 `area` の幅を超えるときは、揃えの側を見せつつ
    /// **キャレット（最終行の末尾）が枠に入るよう**横にずらす。
    ///  - `lastLineWidth`: 最終行の幅（帯の余白を除く）。`padding`: 帯の左右の余白（無ければ 0）
    /// **はみ出しの断り（`overflow`）は別の物差し**（仕上がり×写真の枠）なので、ここでは決めない
    static func typingLayout(overlay: TextOverlay, typing: CGSize, lastLineWidth: Double, padding: Double = 0,
                             available: CGSize, area: CGSize) -> TypingLayout {
        let scale = fitScale(content: typing, available: available)
        let width = Double(typing.width) * scale
        let frame = Double(area.width)
        let pinBottom = Double(typing.height) * scale > Double(area.height) + 0.5
        guard width > frame + 0.5 else { return TypingLayout(scale: scale, offsetX: 0, pinBottom: pinBottom) }
        // 縮めた欄の左端を x、枠の左端を 0 とする。真ん中に置いたときの左端
        let centered = (frame - width) / 2
        // キャレットの位置（欄の左端から）。改行の無い文字・1行の札は行の末尾＝欄の右端
        let multiline = overlay.kind.allowsNewlines && overlay.text.contains("\n")
        let align: TextOverlay.Align = multiline ? overlay.align : .trailing
        let caret: Double
        let preferred: Double
        switch align {
        case .leading:
            caret = (padding + lastLineWidth) * scale
            preferred = 0
        case .center:
            caret = (width + lastLineWidth * scale) / 2
            preferred = centered
        case .trailing:
            caret = width - padding * scale
            preferred = frame - width
        }
        // 揃えの側を見せる位置から始め、キャレットが枠の外なら入る所までずらす
        let left = min(max(preferred, -caret), frame - caret)
        return TypingLayout(scale: scale, offsetX: left - centered, pinBottom: pinBottom)
    }

    /// 最終行（キャレットのいる行）の文字。札は印ごと（1行しか無いので同じ）
    static func lastLine(_ overlay: TextOverlay) -> String {
        overlay.displayText.components(separatedBy: "\n").last ?? ""
    }

    /// 打つ画面で大きさを測る文字。**欄に見えている行を全部数える**——置いたあとの `drawnText` は
    /// 最後の改行を落とすので、「港⏎」の直後に欄は2行なのに1行で測り、縮め足りなかった。
    /// 空なら入力の見本で測る（**空白や改行だけは空とみなさない**＝欄にはその行がある）
    static func typingMeasureText(_ overlay: TextOverlay, placeholder: String) -> String {
        guard !overlay.text.isEmpty else { return TextOverlay.display(text: placeholder, kind: overlay.kind) }
        let shown = overlay.displayText
        // 最後の空の行は、測る文字の側では字が無いと数えられないので、空白を1つ置く
        return shown.hasSuffix("\n") ? shown + " " : shown
    }

    /// 打つ欄（`TextField`）そのものの幅を決める文字。**印（📍 # ♪）は数えない**（印は欄の外に並べる）。
    /// 空なら入力の見本。最後の空の行は `typingMeasureText` と同じく空白を1つ置いて数える
    static func typingFieldText(_ overlay: TextOverlay, placeholder: String) -> String {
        guard !overlay.text.isEmpty else { return placeholder }
        return overlay.text.hasSuffix("\n") ? overlay.text + " " : overlay.text
    }

    /// 打つ欄の幅。**欄の「自然な幅」には頼らず、測った幅を渡す**——縦に伸びる欄
    /// （`axis: .vertical`）に `fixedSize()` を付けると、実機では幅が 0 になり、打った字も
    /// 見本も描かれなかった（2026-09-30 の owner の画面「打ったのに出てこない」）。
    /// 測りと欄の中の組み方の差（内側の余白が左右 5pt ずつ付く組み方もある）・キャレットの分だけ足す
    /// （足りないと全部の行が末尾の1字で折り返す）。**測れなければ nil**＝幅を渡さない
    /// （0 を渡すと、直したかった「何も描かれない」に戻る）
    static func typingFieldWidth(measured: Double, fontSize: Double) -> Double? {
        guard measured.isFinite, fontSize.isFinite else { return nil }
        return max(0, measured) + max(14, fontSize * 0.3)
    }

    // MARK: - 指で直接動かす（「文字と札」に入らずに・2026-09-30）

    /// 画面に置かれた札の場所（画面の座標）。指の下の札を探すのに使う
    struct Placed: Equatable {
        let id: UUID
        let center: CGPoint
        /// 回す前の大きさ（帯の余白込み）
        let size: CGSize
        /// 回し（ラジアン）
        let rotation: Double
    }

    /// 2本指の操作で、指の下の札を探す余白（pt）。小さな札でも指の間に挟めるように少し広げる
    static let pinchSlop = 24.0

    /// `point` の下にある札。**まず指の真下（余白なし・上に重なっている方を先に）**、無ければ余白の
    /// 内側で中心がいちばん近い札。余白だけで上から当てると、あとから置いた札の余白が下の札の真上を
    /// 覆って違う札が動き、大きな帯の余白が写真の拡大を奪った（81cbd07 のレビュー）
    static func overlay(at point: CGPoint, in placed: [Placed], slop: Double = pinchSlop) -> UUID? {
        func local(_ item: Placed) -> (x: Double, y: Double) {
            let dx = Double(point.x - item.center.x), dy = Double(point.y - item.center.y)
            let c = cos(-item.rotation), s = sin(-item.rotation)
            return (dx * c - dy * s, dx * s + dy * c)
        }
        func inside(_ item: Placed, margin: Double) -> Bool {
            let p = local(item)
            return abs(p.x) <= Double(item.size.width) / 2 + margin && abs(p.y) <= Double(item.size.height) / 2 + margin
        }
        if let hit = placed.reversed().first(where: { inside($0, margin: 0) }) { return hit.id }
        return placed.filter { inside($0, margin: slop) }
            .min { a, b in
                let pa = local(a), pb = local(b)
                return pa.x * pa.x + pa.y * pa.y < pb.x * pb.x + pb.y * pb.y
            }?.id
    }

    /// 2本指の操作（回す・つまむ）が効く相手
    enum GestureTarget: Equatable {
        case overlay(UUID)
        case photo
    }

    /// 2本指の操作の相手を決める。順は: もう片方の操作の相手（回すとつまむは同じ相手に・認識の時刻の
    /// ずれで札は大きく写真は回った）→ **はっきり運んでいた札**（`carried`・24pt 以上。指を置いただけ・
    /// 少し触れただけの札は入らないので、写真を回す指が別の札に触れても取られない・1c00a67 のレビュー）
    /// → 2本の指の間の札 → 写真。
    /// 運んでいた札を指の間より後にすると、小さな札を運んで回すと指の間が外れ、近くの別の札が回った
    /// （c2554fa のレビュー）。「選んだ札」は、札を選ぶ「文字と札」モードを外したので無い
    static func gestureTarget(other: GestureTarget?, under: () -> UUID?, carried: UUID?) -> GestureTarget {
        if let other { return other }
        if let id = carried ?? under() { return .overlay(id) }
        return .photo
    }

    /// 1本指で運んでいた札を「はっきり運んでいた」とみなす移動量（pt）。指を置いただけ・少し
    /// 触れただけの札に2本指を取られない
    static let carryDistance = 24.0

    static func isCarried(_ offset: CGSize) -> Bool {
        let w = Double(offset.width), h = Double(offset.height)
        return w * w + h * h >= carryDistance * carryDistance
    }

    /// 真ん中の目安に吸い付く距離（pt）
    static let snapDistance = 8.0

    /// 動かしている札の中心を、画面の真ん中の縦・横の線に吸い付ける。吸い付いた向きを返す（線を出す）
    static func snap(_ point: CGPoint, canvas: CGSize, distance: Double = snapDistance)
        -> (point: CGPoint, vertical: Bool, horizontal: Bool) {
        guard canvas.width > 0, canvas.height > 0 else { return (point, false, false) }
        var result = point
        let midX = canvas.width / 2, midY = canvas.height / 2
        let vertical = abs(Double(point.x - midX)) <= distance
        let horizontal = abs(Double(point.y - midY)) <= distance
        if vertical { result.x = midX }
        if horizontal { result.y = midY }
        return (result, vertical, horizontal)
    }

    /// ゴミ箱の中心（画面の下の真ん中・左下の写真の並びより上）と、指が入ったとみなす半径
    static let trashBottomInset = 120.0
    static let trashRadius = 44.0

    static func trashCenter(canvas: CGSize) -> CGPoint {
        CGPoint(x: canvas.width / 2, y: max(0, canvas.height - trashBottomInset))
    }

    /// 動かしている指がゴミ箱の上にあるか（**札の中心ではなく指の位置**で見る——大きな札を
    /// ゴミ箱まで運ぶのに、札の中心まで重ねさせない）
    static func isOverTrash(_ finger: CGPoint, canvas: CGSize) -> Bool {
        guard canvas.width > 0, canvas.height > 0 else { return false }
        let c = trashCenter(canvas: canvas)
        let dx = Double(finger.x - c.x), dy = Double(finger.y - c.y)
        return dx * dx + dy * dy <= trashRadius * trashRadius
    }

    /// ゴミ箱が効くか。**指がいったんゴミ箱の外にいたことがある回だけ**（`armed`）——下の真ん中に
    /// 置いた札を少しずらしただけで消えた（81cbd07 のレビュー）
    static func trashArmed(wasArmed: Bool, finger: CGPoint, canvas: CGSize) -> Bool {
        wasArmed || !isOverTrash(finger, canvas: canvas)
    }
}
