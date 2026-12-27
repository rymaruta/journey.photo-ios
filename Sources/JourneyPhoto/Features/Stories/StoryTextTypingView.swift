import SwiftUI

/// **写真の上で直接打つ画面**（Instagram と同じ形・`StoryTextEditing`）。
///
/// owner・2026-09-30「文字などの入力の UI や機能にまだ納得いってない・使いづらい」
/// （打つまでの手数・写真の上で打てない・下の欄がごちゃごちゃ・動かす消す直すが面倒、の4つ全部）。
///
///  - 開いたらすぐキーボード。文字は**真ん中に、仕上がりと同じ書体・色・見た目・大きさ**で出る
///    （大きさは焼き込みと同じ式・`StoryTextEditing.typingFontSize`）
///  - **キーボードの上は1列だけ**（かんたん版・owner 2026-10-02「めっちゃいい」）:
///    「Aa 明朝」の書体ボタン（押すたびに次の書体）・背景ボタン（無し → 帯 → 縁取り）・
///    色の丸5つ（板 v2: 白・黒・真鍮・空色・珊瑚。「ほかの色」で12色と好きな色の列に替わる）・
///    消す（ゴミ箱・危険の赤）。回し方と色の寄せ方は `StorySimpleRules`
///  - 上の段は板 v2 `StoryComposerText` どおり「キャンセル／題／完了」の3つ（2026-10-16。真ん中の題は 2026-12-21 に「文字とスタンプ」から、打っている物の名前に替えた）。
///    キャンセルは打ち始める前に戻す（呼ぶ側が `StoryTextEditing.cancel` を通す）
///  - 揃えのボタンは板 v2 に無い。2026-10-16 判断: 消さずに今の場所（上の段の左）に残し、
///    「キャンセル」の右に置く。押すたびに次へ
///  - 大きさは**右の縦のつまみ**（板 v2: 上に「大」・下に「小」）
///  - 「完了」か、文字の外を押すと確定。**空なら置かない**（呼ぶ側が `StoryTextEditing.finish` を通す）
///
/// 写真の上に置くのは白だけ（デザインシステム「黒塗りの真鍮」: 写真の上に真鍮を置かない）。
/// 押せる所は 44pt。
struct StoryTextTypingView: View {

    @Binding var overlay: TextOverlay
    /// 画面上の写真の短い辺（pt）。**焼き込みと同じ大きさで見せる**ため。分からなければ 0
    let photoShortSide: Double
    /// 写真の枠（打ち始めた瞬間・キーボードが出る前）と、その中に埋めて敷いた写真の場所。
    /// **仕上がりがはみ出すかは、札の置き場所と回しを入れてこの枠と比べる**（打つ画面の空きではない）。
    /// 測れていなければ 0（打つ画面の大きさで代える）
    let canvas: CGSize
    let photo: CGRect
    /// 打ち終えたらほかの写真にも入れるか。nil なら出さない（写真が1枚・置いてある文字を直すとき）
    var allShots: Binding<Bool>? = nil
    /// ゴミ箱。**打っている札を消す**（呼ぶ側が空にして `onDone` と同じ片付けを通す）
    var onDelete: () -> Void
    /// 「キャンセル」。**打ち始める前に戻す**（新しく足した札なら消す・直していた札は直す前に戻す。
    /// 戻すのは呼ぶ側・`StoryTextEditing.cancel`）
    var onCancel: () -> Void
    var onDone: () -> Void

    @FocusState private var focused: Bool
    /// 色の丸5つの代わりに、12色と好きな色の列（`OverlayInkRow`）を出している
    @State private var showAllInks = false

    var body: some View {
        GeometryReader { geometry in
            let fontSize = StoryTextEditing.typingFontSize(overlay, photoShortSide: photoShortSide,
                                                           fallbackWidth: Double(geometry.size.width))
            ZStack {
                // 写真を暗くする（打っている文字だけを見せる）。**押すと確定**
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { onDone() }
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, 8)
                        .padding(.top, 2)
                    // **打つ欄は折り返さない**（置いたあとの `StoryCanvas` も焼き込みも折り返さない。
                    // 欄の幅で折り返すと、完了した途端に1行の長い帯になって写真からはみ出した・
                    // 4ffb74f のレビュー）。写真の幅（高さ）を超える文字は**縮めて見せて、そう伝える**
                    // ——横に流すとキャレットが画面の外へ出て追えず、流す指でキーボードも閉じた
                    // （92a38d7 のレビュー）
                    GeometryReader { area in
                        // はみ出しの断りは**仕上がり×写真の枠（置き場所・回し込み）**で決める。
                        // 枠が測れていなければ断らない（キーボードで縮んだ打つ画面で代えると断りすぎる）
                        let overflow = overlay.isEmpty || canvas.width <= 0 || canvas.height <= 0
                            ? StoryTextEditing.Overflow()
                            : StoryTextEditing.overflow(content: finishedSize(fontSize: fontSize),
                                                        center: overlay.center(in: photo),
                                                        rotation: overlay.rotation, canvas: canvas)
                        let noticeShown = overflow.any
                        let available = CGSize(width: max(0, area.size.width - Self.sideInset * 2),
                                               height: max(0, area.size.height - 24 - (noticeShown ? Self.noticeHeight : 0)))
                        let space = CGSize(width: area.size.width,
                                           height: max(0, area.size.height - (noticeShown ? Self.noticeHeight : 0)))
                        // 寄せる枠は**右の縦のつまみの内側**（右に寄せた行末がつまみの下に潜らない）
                        let pinArea = CGSize(width: max(0, space.width - Self.sideInset * 2), height: space.height)
                        let lastLine = TextOverlayRenderer.naturalSize(overlay, text: StoryTextEditing.lastLine(overlay),
                                                                       fontSize: fontSize).width
                        let layout = StoryTextEditing.typingLayout(
                            overlay: overlay, typing: typingSize(fontSize: fontSize), lastLineWidth: Double(lastLine),
                            padding: overlay.style == .banner ? fontSize * 0.35 : 0,
                            available: available, area: pinArea)
                        // 縦だけ端に寄せる（下＝打っている最終行）。横は真ん中に置いてからキャレットの側へずらす
                        let vertical: (alignment: Alignment, anchor: UnitPoint) = layout.pinBottom
                            ? (.bottom, .bottom) : (.center, .center)
                        ZStack {
                            // 欄の外の空いた所を押しても確定する（暗幕の上を覆うので、暗幕の
                            // 「押すと確定」が届かない）。**欄の後ろに敷く**——前だと欄にピントが入らない
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { onDone() }
                                .accessibilityHidden(true)
                            // 縮めても空きに収まらないときは、キャレット（最終行の末尾）が見える所まで横にずらし、
                            // 縦は下（打っている最終行）に寄せる
                            field(fontSize: fontSize)
                                .scaleEffect(layout.scale, anchor: vertical.anchor)
                                // **大きさを決め打ちにした枠で寄せる**。上限だけの枠（maxWidth: .infinity）は
                                // 中身が大きいと中身の大きさになり、寄せ方が効かずに真ん中へ置かれ、長い文字が
                                // 画面から丸ごと消えた（ea8fa74 のレビュー）
                                .frame(width: pinArea.width, height: pinArea.height, alignment: vertical.alignment)
                                .offset(x: layout.offsetX)
                                // 寄せる枠をつまみの内側に置く（外へはみ出した分は下の clipped が切る）
                                .frame(width: space.width, height: space.height)
                                // 見本の位置: 断り書きの分だけ上に寄せる（字の下端に重ねない）
                                .padding(.bottom, noticeShown ? Self.noticeHeight : 0)
                        }
                        .frame(width: area.size.width, height: area.size.height)
                        // 収まり切らない分を、上のバーと下の列の上に描かない。**当たり判定も枠に閉じる**
                        // （`clipped` は見た目だけを切る——切れた所が「完了」の上にかぶって指を取りうる）
                        .clipped()
                        .contentShape(Rectangle())
                        .overlay(alignment: .bottom) {
                            if overflow.any {
                                Text(Self.notice(overflow))
                                    .jpSystemFont(12, relativeTo: .caption)
                                    // 大きな文字でも1行に収める（帯の高さ `noticeHeight` ぶんだけ字を上に寄せている）
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.6), in: Capsule())
                            }
                        }
                    }
                    if let allShots { allShotsButton(allShots) }
                    if overlay.kind.hasTypography {
                        paletteRow
                            .padding(.bottom, 8)
                    }
                }

                if overlay.kind.hasTypography {
                    // 板 v2: 右に縦のつまみ（右端から 22 の所）
                    sizeSlider
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.trailing, 12)
                }
            }
        }
        // 画面が差し込まれた後に1拍おいてから（同じ更新でひとことの欄のピントが外れる）
        .task { focused = true }
        // 欄のピントの出入り（UI テストのときだけ・札 #522。「完了」の後にピントが外れたかを `kb.*` と並べて見る）
        .onChange(of: focused) { _, now in StoryComposeProbe.shared.note("typing.focus", "\(now)") }
        // **VoiceOver では打つ画面だけを読む**（後ろの「ストーリーに投稿」や他の札に移れた・
        // 4ffb74f のレビュー）。2本指の Z でも確定して閉じる
        // 入れ物を1つの読み上げの単位にしてから付ける（子それぞれに配られると、1つの要素に閉じ込められる）
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onDone() }
    }

    /// 右の縦のつまみと重ねない左右の逃げ（真ん中に置くので左右とも同じだけ）
    static let sideInset: Double = 56
    /// 断り書きの帯の高さ（字の下端に重ねないよう、その分だけ上に寄せる）
    static let noticeHeight: Double = 28

    static func notice(_ overflow: StoryTextEditing.Overflow) -> String {
        switch (overflow.width, overflow.height) {
        case (true, true): return L("写真の幅と高さを超えています。はみ出た部分は切れます",
                                    "Larger than the photo. The overflow will be cut off")
        case (false, true): return L("写真の高さを超えています。はみ出た部分は切れます",
                                     "Taller than the photo. The overflow will be cut off")
        default: return L("写真の幅を超えています。はみ出た部分は切れます",
                          "Wider than the photo. The overflow will be cut off")
        }
    }

    /// 欄に見えている大きさ（最後の空の行・見本の文字まで数える・帯の余白込み）
    private func typingSize(fontSize: Double) -> CGSize {
        let text = StoryTextEditing.typingMeasureText(overlay, placeholder: L("文字を入力", "Type something"))
        var size = TextOverlayRenderer.naturalSize(overlay, text: text, fontSize: fontSize)
        // 打てる欄は測った幅に少し足して渡している（`typingFieldWidth`）。その分も数える
        if overlay.kind.isEditable,
           let width = StoryTextEditing.typingFieldWidth(measured: Double(size.width), fontSize: fontSize) {
            size.width = CGFloat(width)
        }
        return padded(size, fontSize: fontSize)
    }

    /// 仕上がり（置いたあと・焼き込み）の大きさ。焼き込みと同じ測り方
    private func finishedSize(fontSize: Double) -> CGSize {
        padded(TextOverlayRenderer.naturalSize(overlay, fontSize: fontSize), fontSize: fontSize)
    }

    private func padded(_ text: CGSize, fontSize: Double) -> CGSize {
        let banner = overlay.style == .banner
        return CGSize(width: text.width + (banner ? fontSize * 0.7 : 0),
                      height: text.height + (banner ? fontSize * 0.35 : 0))
    }

    // MARK: - 上のバー

    /// 上の段の真ん中の題。打っている物の名前だけを出す（自由な文字は「文字」、札はその種類の名前「撮影地」「曲」「タグ」）。
    /// 名前はスタンプの一覧のチップと同じ（`TextOverlay.Kind.toolLabel`）。
    /// 2026-12-21 判断（owner「表示おかしいとこ、全部シンプルに直して」）: 前は何を打っていても「文字とスタンプ」で、
    /// 「文字を書く」から開いたのに題がスタンプも言っていた
    nonisolated static func title(for kind: TextOverlay.Kind) -> String {
        kind.toolLabel
    }

    /// 板 v2 `StoryComposerText` の上の段: 左「キャンセル」・真ん中の題（`title(for:)`）・右「完了」（どれも 17pt）。
    /// 写真の上なので字は白（板「黒塗りの真鍮」: 写真の上に真鍮を置かない）
    private var topBar: some View {
        ZStack {
            Text(Self.title(for: overlay.kind))
                .jpSystemFont(Self.barFontSize, weight: .semibold, relativeTo: .body)
                .foregroundStyle(.white)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 0) {
                barButton(L("キャンセル", "Cancel"), weight: .regular, action: onCancel)
                    .accessibilityIdentifier("story.typing.cancel")
                // 揃え（改行できる自由な文字だけ）。押すたびに 中央 → 左 → 右。
                // 板 v2 に無いので、今の場所（左上）のまま「キャンセル」の右に残す（2026-10-16 判断）
                if overlay.kind.allowsNewlines {
                    roundButton(symbol: overlay.align.symbol, label: overlay.align.label) {
                        overlay = StoryTextEditing.nextAlign(overlay)
                    }
                }
                Spacer(minLength: 0)
                barButton(L("完了", "Done"), weight: .bold, action: onDone)
                    .accessibilityIdentifier("story.typing.done")
            }
        }
        // 文字の大きさの設定に付いていき、作る画面のほかの飾りと同じ所で止める（2026-12-27）
        .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
    }

    /// 上の段の字のボタン（板 v2: 17pt・左右 8・高さ 44）
    nonisolated static let barFontSize: CGFloat = 17

    private func barButton(_ title: String, weight: Font.Weight, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .jpSystemFont(Self.barFontSize, weight: weight, relativeTo: .body)
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(minHeight: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func roundButton(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// 「すべてに入れる」（押すたびに入り切り）。写真の上なので白い字に黒の地
    private func allShotsButton(_ on: Binding<Bool>) -> some View {
        Button { on.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: on.wrappedValue ? "checkmark.circle.fill" : "circle")
                Text(L("すべてに入れる", "Add to all"))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Color.black.opacity(0.6), in: Capsule())
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(L("選んだ写真すべてに、同じ文字を入れます", "Adds the same text to every photo"))
        .accessibilityAddTraits(on.wrappedValue ? .isSelected : [])
        .accessibilityIdentifier("story.typing.allShots")
    }

    // MARK: - 打つ欄（仕上がりと同じ見た目）

    private func field(fontSize: Double) -> some View {
        HStack(spacing: fontSize * 0.2) {
            // 札の印（📍 # ♪）。**置いたあと（`drawnText`）と同じく頭に付ける**——打っている間だけ
            // 印が無いと、帯の幅と見た目が完了した後と違った（4ffb74f のレビュー）
            if let symbol = overlay.kind.symbol {
                Text(symbol)
                    .font(StoryCanvas.font(overlay.face, size: fontSize))
                    .foregroundStyle(StoryCanvas.color(hex: overlay.drawnHex))
                    .accessibilityHidden(true)
                    // 欄が枠より広いとき、印に回る幅が 0 になって「…」に潰れないように（e634a70 のレビュー）
                    .fixedSize()
            }
            input(fontSize: fontSize)
        }
        .padding(.horizontal, overlay.style == .banner ? fontSize * 0.35 : 0)
        .padding(.vertical, overlay.style == .banner ? fontSize * 0.175 : 0)
        .background(overlay.style == .banner ? Color.black.opacity(0.65) : Color.clear)
        .shadow(radius: overlay.style == .light ? 6 : 0)
        // 暗い文字は、暗くした写真の上で見えない。**打っている間だけ**明るい下敷きを敷く
        // （`StoryTextEditing.typingNeedsLightPlate`。置いたあとの見た目は変えない）
        .background {
            if StoryTextEditing.typingNeedsLightPlate(overlay) {
                RoundedRectangle(cornerRadius: CGFloat(max(8, fontSize * 0.3)))
                    .fill(Color.white.opacity(0.8))
                    .padding(-CGFloat(max(6, fontSize * 0.25)))
                    .accessibilityHidden(true)
            }
        }
        // **欄（と下敷き）を押したらキーボードを出し直す。** ピントを入れるのは開いたときの1回だけで、
        // 色選びなどでキーボードが閉じると戻る口が無かった（欄の外を押すと確定して閉じる）。
        // 欄そのものの押し方（キャレットの位置決め）を邪魔しないよう、同時に効かせる
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { if overlay.kind.isEditable { focused = true } })
    }

    /// 打つ欄。**時刻・日付は直せない**（端末から採った値）ので、同じ見た目の文字を出し、
    /// 書体・色・大きさだけを直す（キーボードは出ない）
    @ViewBuilder
    private func input(fontSize: Double) -> some View {
        if overlay.kind.isEditable {
            editableInput(fontSize: fontSize)
        } else {
            Self.edged(Text(overlay.text)
                .font(StoryCanvas.font(overlay.face, size: fontSize))
                .foregroundStyle(StoryCanvas.color(hex: overlay.drawnHex)),
                       style: overlay.style, fontSize: fontSize)
                .fixedSize()
                .accessibilityLabel(overlay.displayText)
        }
    }

    private func editableInput(fontSize: Double) -> some View {
        let input = TextField(L("文字を入力", "Type something"), text: Binding(
            get: { overlay.text },
            set: { overlay.text = TextOverlay.cleaned($0, kind: overlay.kind) }
        ), axis: overlay.kind.allowsNewlines ? .vertical : .horizontal)
        .focused($focused)
        // 書体・色・揃えは焼き込みと同じもの（`StoryCanvas.font` / `color` / `alignment`）
        .font(StoryCanvas.font(overlay.face, size: fontSize))
        .foregroundStyle(StoryCanvas.color(hex: overlay.drawnHex))
        .multilineTextAlignment(StoryCanvas.alignment(overlay.align))
        // キャレットの色。明るい下敷きの上では白が見えないので黒
        .tint(StoryTextEditing.typingNeedsLightPlate(overlay) ? .black : .white)
        // 縁（黒の見た目＝白い縁・縁取り＝黒い縁）。打つ欄には縁の写しを敷けないので、
        // ぼかし無しの影を4方向に重ねて近い見た目にする（置いたあとは `StoryCanvas.edged` の本物）
        // 1行の欄（撮影地・タグ・曲）は Return で確定して閉じる（キーボードだけ閉じて画面が残った）。
        // 改行できる欄では Return は改行なので、ここは呼ばれない
        .onSubmit { onDone() }
        // **幅は測って渡す＝改行した所だけで行が分かれる**（置いたあとと同じ）。高さは渡した幅での
        // 欄の高さ。`fixedSize()` で欄に任せると、縦に伸びる欄は実機で幅 0 になり何も描かれなかった
        // （`StoryTextEditing.typingFieldWidth`）
        let measured = TextOverlayRenderer.naturalSize(
            overlay, text: StoryTextEditing.typingFieldText(overlay, placeholder: L("文字を入力", "Type something")),
            fontSize: fontSize).width
        return Self.edged(input, style: overlay.style, fontSize: fontSize)
            .frame(width: StoryTextEditing.typingFieldWidth(measured: Double(measured), fontSize: fontSize)
                .map { CGFloat($0) })
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(L("文字", "Text"))
    }

    /// 打つ欄の縁（ぼかし無しの影を4方向に重ねる）。縁の色と幅は置いたあとと同じ
    /// （`TextOverlay.Style.edgeOffset`・黒の見た目は白・縁取りは黒）
    static func edged<V: View>(_ content: V, style: TextOverlay.Style, fontSize: Double) -> some View {
        let width = style.edgeOffset(fontSize: fontSize) ?? 0
        let color: Color = width > 0 ? (style == .dark ? .white : .black) : .clear
        return content
            .shadow(color: color, radius: 0, x: width, y: 0)
            .shadow(color: color, radius: 0, x: -width, y: 0)
            .shadow(color: color, radius: 0, x: 0, y: width)
            .shadow(color: color, radius: 0, x: 0, y: -width)
    }

    // MARK: - キーボードの上の1列（書体・背景・色・消す）

    private var paletteRow: some View {
        HStack(spacing: 4) {
            faceButton
            // 背景は自由な文字だけ（札は帯で固定・前の「見た目」ボタンと同じ条件）
            if overlay.kind.forcedStyle == nil {
                backdropButton
            }
            if showAllInks {
                // 12色と好きな色（前の色の列そのまま）。左の「‹」で5つの丸へ戻る
                Button { showAllInks = false } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("5つの色に戻る", "Back to five colors"))
                OverlayInkRow(overlay: $overlay)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(StorySimpleRules.inks(for: overlay)) { ink in
                            inkDot(ink)
                        }
                        moreInksButton
                    }
                }
            }
            deleteButton
        }
        .padding(.horizontal, 8)
    }

    /// 「Aa 明朝」。押すたびに 明朝 → ゴシック → 手書き風 → …（`StorySimpleRules.nextFace`）
    private var faceButton: some View {
        Button {
            overlay = StorySimpleRules.nextFace(overlay)
        } label: {
            HStack(spacing: 4) {
                Text("Aa")
                    .font(StoryCanvas.font(overlay.face, size: 16))
                Text(overlay.face.label)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .fixedSize()
            .padding(.horizontal, 12)
            // v2 StoryComposerText のチップ（32・白 12% の地・縁なし）。当たりは 44
            .frame(minHeight: Self.chipHeight)
            .background(Color.white.opacity(Self.chipFill), in: Capsule())
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("書体: \(overlay.face.label)", "Font: \(overlay.face.label)"))
        .accessibilityHint(L("押すと書体が変わります", "Tap to change the font"))
    }

    /// 背景（無し → 帯 → 縁取り）。いまの段を「A」の見本で見せる
    private var backdropButton: some View {
        let backdrop = StorySimpleRules.backdrop(of: overlay.style)
        return Button {
            overlay = StorySimpleRules.nextBackdrop(overlay)
        } label: {
            Text("A")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(backdrop == .banner ? Color.black.opacity(0.65) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.white.opacity(backdrop == .none ? 0.7 : 1),
                                  style: StrokeStyle(lineWidth: backdrop == .outline ? 2.5 : 1.5,
                                                     dash: backdrop == .none ? [3, 2] : [])))
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("背景: \(backdrop.label)", "Background: \(backdrop.label)"))
        .accessibilityHint(L("押すと背景が変わります", "Tap to change the background"))
    }

    private func inkDot(_ ink: TextOverlay.Ink) -> some View {
        let selected = StorySimpleRules.isSelected(ink, in: overlay)
        return Button {
            overlay = StorySimpleRules.choose(ink, for: overlay)
        } label: {
            // v2: 30 の丸・縁は白 50%。選んだ色は白の縁に、外側へ黒 60% の 3 と白の 2 の輪（板の box-shadow）
            Circle()
                .fill(StoryCanvas.color(ink))
                .frame(width: Self.swatchSize, height: Self.swatchSize)
                .overlay(Circle().strokeBorder(Color.white.opacity(selected ? 1 : 0.5), lineWidth: 2))
                .overlay(Circle().strokeBorder(Color.black.opacity(selected ? 0.6 : 0), lineWidth: 3).padding(-3))
                .overlay(Circle().strokeBorder(Color.white.opacity(selected ? 1 : 0), lineWidth: 2).padding(-5))
                // 見た目の丸は 30、押せる所は 44×44（入らなければ横に流す）
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("文字の色 \(ink.label)", "Text color \(ink.label)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 「ほかの色」（12色と好きな色の列へ）。5つ以外を選んでいるときは輪で知らせる
    private var moreInksButton: some View {
        let other = !StorySimpleRules.inks(for: overlay).contains { StorySimpleRules.isSelected($0, in: overlay) }
        return Button { showAllInks = true } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Self.swatchSize, height: Self.swatchSize)
                .overlay(Circle().strokeBorder(Color.white.opacity(other ? 1 : 0.5), lineWidth: other ? 3 : 2))
                // 見た目の丸は 30、押せる所は 44×44（入らなければ横に流す）
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("ほかの色", "More colors"))
    }

    /// v2 StoryComposerText の寸法（チップ 32・白 12%・色の丸 30）
    nonisolated static let chipHeight: CGFloat = 32
    static let chipFill = 0.12
    nonisolated static let swatchSize: CGFloat = 30

    /// 消す（ゴミ箱・危険の赤 `WebTheme.danger`）
    private var deleteButton: some View {
        Button(action: onDelete) {
            Image(systemName: "trash")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WebTheme.danger)
                .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("この文字を消す", "Delete this text"))
    }

    // MARK: - 大きさ（右の縦のつまみ・板 v2）

    /// 板 v2: 縦 200 のつまみの上に「大」、下に「小」（12pt）
    nonisolated static let sliderLength: CGFloat = 200

    private var sizeSlider: some View {
        VStack(spacing: 6) {
            sizeMark(L("大", "L"))
            // 横のつまみを回して縦に使う（長さを決めてから回し、回したあとの枠で並べる）。
            // -90° 回すので右端（大きい方）が上に来る
            Slider(value: Binding(
                get: { overlay.size },
                set: { overlay.size = TextOverlay.clampSize($0) }
            ), in: TextOverlay.minSize...TextOverlay.maxSize)
            .tint(.white)
            .frame(width: Self.sliderLength)
            .rotationEffect(.degrees(-90))
            .frame(width: WebTheme.minTapTarget, height: Self.sliderLength)
            .accessibilityLabel(L("文字の大きさ", "Text size"))
            sizeMark(L("小", "S"))
        }
    }

    private func sizeMark(_ text: String) -> some View {
        Text(text)
            .jpSystemFont(12, weight: .semibold, relativeTo: .caption)
            .dynamicTypeSize(...StoryViewerView.chromeTypeLimit)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 2)
            .accessibilityHidden(true)
    }
}
