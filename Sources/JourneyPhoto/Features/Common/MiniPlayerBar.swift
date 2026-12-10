import SwiftUI

/// 画面の下に出る小さなプレイヤー。**Web の `MiniPlayer` と同じ役目。**
///
/// それまでは `SongRow` が `onDisappear` で止めていた——つまり
/// **曲を鳴らしたまま別の画面へ行けなかった**。Web は移動しても
/// 鳴り続け、下のバーから止められる。アプリだけ止まると、
/// 「写真を見ながら曲を聴く」という同じ体験にならない。
///
/// **出すのは鳴っているときだけ。** 何も鳴っていないのに場所を取らない。
///
/// **全体のバーは指で動かせる**（2026-10-28 owner「再生中の音楽自由に動かせるといいね」）。
/// ホームの「いまの季節のスポット」の説明文の上に重なり、透ける地のせいで下の文字と曲名が
/// 重なって読めなかった。置き場所の決まりは `MiniPlayerPlacement`。
/// 地は後ろの写真がそのまま見える薄い黒（ぼかし無し・`glassTint`）。読ませるのは字の影（下の `bar` の注記）。
/// 曲選びの中のバーはシートの中に据えるので動かさない（下へ引くとシートを閉じる操作とぶつかる）
struct MiniPlayerBar: View {

    /// 「曲を選ぶ」のシートの中のバー（板 23）。曲選びで鳴らした曲なら1行目が
    /// 「曲名 · 試し聴き中」になる。**シートは下の全体のバーを覆う**ので、曲選びは自分のシートの中に
    /// このバーを置く。どちらのバーに出すかは `SongPickerText.showsBar`
    var inSongPicker = false

    @ObservedObject private var player = MusicPreviewPlayer.shared
    @ObservedObject private var placement = MiniPlayerPlacementStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 動かしている間の量（離したら 0 に戻す）
    @State private var dragOffset = CGSize.zero
    /// 指で引いている間か。**取り消された（電話が来た等）ときも戻す**ために
    /// `@GestureState` で持つ（取り消しでは `onEnded` が呼ばれない）
    @GestureState private var dragging = false
    /// 下へ払って画面の外へ送っている間（送り終えたら止める・`dismiss`）
    @State private var dismissing = false
    /// 再生器の高さ（文字の大きさで変わる）。範囲の計算に使う
    @State private var barHeight: CGFloat = MiniPlayerBar.pickerBarHeight

    /// 曲選びの中のバー（v2 SongPicker）
    static let pickerBarHeight: CGFloat = 60
    static let pickerBarRadius: CGFloat = 18
    @MainActor static var pickerBarFill: Color { RaisedTile.fill }

    /// 動かしている間の縮み（持ち上げた感じ）。「動きを減らす」がオンなら縮めない
    static let liftedScale: CGFloat = 0.96
    /// 全体のバーの地（2026-10-29 判断・owner「背景透過させて、後ろの画像とかが見えるようにしたい」#402）。
    /// 1.1.44 の `jpGlass`（黒 55%＋`.ultraThinMaterial`＋白 10% の縁）は、実機では黒 55% にぼかしの曇りが
    /// 重なってほぼ不透明の黒い板に見えた。**ぼかしを外し**、黒の重ねを薄くして後ろの写真の形と色を見せる。
    /// 読みやすさは字の影（`textShadow…`）で持たせる。`jpGlass` 自体は他の部品が使うので変えない。
    /// 黒は 30%: 見本の絵（run 759・760）で 20〜25% は白い写真の上で地が明るい灰になり、白い字が沈んだ。
    /// 30% でも写真の形と色はそのまま見える（ぼかしが無いので）
    static let glassTint: Double = 0.3
    /// 縁の白（髪の毛線）。明るい写真の上でも形が分かる強さ（板の border 白 12%）
    static let glassBorder: Double = 0.12
    /// 曲名・歌手名・停止ボタンの影は2枚（`SeeThroughTextShadow`）。2026-10-29 判断（run 759 の白・模様の見本の絵で、
    /// 黒 60%・半径 3 の1枚では白い写真の上の歌手名がほぼ消え、模様の上の白い字と曲名がぶつかった）:
    /// - 縁: 黒 60%・半径 2（板の「写真の上の字の影は黒 60%」）。字の輪郭を立てる
    /// - 後光: 黒 70%・半径 6。字の後ろだけを暗く沈め、地全体は暗くしない（写真は見えたまま）。
    ///   run 760 の 45%・半径 8 は細い字の周りに薄く広がるだけで、模様の上の白い字と曲名がまだぶつかった
    static let textShadowOpacity: Double = 0.6
    static let textShadowRadius: CGFloat = 2
    static let textGlowOpacity: Double = 0.7
    static let textGlowRadius: CGFloat = 6
    /// 動かす置き場所の座標の名前
    private static let area = "miniPlayer.area"
    /// 動き始めるまでに指が進む距離（pt）。**長押しは要らない。普通に引けば動く。**
    /// 2026-10-28 判断（owner 実機で動かせなかった）: #395 は 0.2 秒の長押しのあとに引く形
    /// （`LongPressGesture.sequenced(before: DragGesture)`）にしたが、owner は普通に引いて動かせなかった
    /// （長押しが済む前に指が動くと長押しが外れ、引きは始まらない）。再生器の上から始めたスクロールで
    /// 誤って動く件は、始まりの距離を標準（10）より少し大きい 12 にして軽減する。
    /// 停止ボタンのタップは 12pt 動かないので引きにならず、そのまま効く
    static let dragStartDistance: CGFloat = 12

    /// 掴んだとき・離したときの縮みと影の出入りの長さ（秒）。2026-12-10 判断（owner 1.4.7「動きが不自然」）:
    /// それまでは `@GestureState` の切り替わりで縮みと影がパッと切り替わっていた。指に付いて動く位置には付けない
    static let liftDuration: Double = 0.18
    /// 離して端へ寄るばね（前の `.spring(response: 0.35, dampingFraction: 0.8)` と同じ硬さ）
    static let settleDuration: Double = 0.35
    static let settleBounce: Double = 0.2

    /// 掴んだ・離したときの縮みと影の動き。「動きを減らす」なら動き無し
    static func liftAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: liftDuration)
    }

    /// 端へ寄る・払って外へ送る動き。`initialVelocity` は指を離した速さ（`MiniPlayerPlacement.springVelocity`）。
    /// 2026-12-10 判断: 前の `.spring` は初速を持てず、速く払っても一度止まってから寄り始めて見えた。
    /// 初速を渡せる `interpolatingSpring` にする（硬さは前と同じ）。「動きを減らす」なら動き無し
    static func settleAnimation(reduceMotion: Bool, initialVelocity: Double = 0) -> Animation? {
        reduceMotion ? nil : .interpolatingSpring(duration: settleDuration, bounce: settleBounce,
                                                  initialVelocity: initialVelocity)
    }

    /// 払って外へ送り終えたとき、止めてよいか。**払った時の曲がまだ鳴っているときだけ**止める
    /// （2026-12-10 判断・確かめ役の指摘）。送っている間に曲が自然に終わって次の曲が始まっていたら、次の曲は止めない
    static func stopsAfterDismiss(flung: Photo.Song?, playingNow: Photo.Song?) -> Bool {
        flung != nil && flung == playingNow
    }

    var body: some View {
        if let song = player.playingSong,
           SongPickerText.showsBar(playingFrom: player.origin, inSongPicker: inSongPicker) {
            if inSongPicker {
                MiniPlayerBarContent(song: song, origin: player.origin, inSongPicker: true, lifted: false)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("mini.player")
            } else {
                floating(song)
            }
        }
    }

    /// 全体のバー。指で動かせて、離すと左右の近い端へ寄る（`MiniPlayerPlacement`）
    private func floating(_ song: Photo.Song) -> some View {
        GeometryReader { proxy in
            let container = proxy.size
            let size = CGSize(width: MiniPlayerPlacement.barWidth(container: container), height: barHeight)
            let base = MiniPlayerPlacement.center(of: placement.spot, container: container, barSize: size)
            // 置いた所（画面全体の座標）。探すの下の欄が重ならないよう読む（`MiniPlayerPlacement.clearance`・2026-11-25）
            let origin = proxy.frame(in: .global).origin
            let resting = CGRect(x: origin.x + base.x - size.width / 2, y: origin.y + base.y - size.height / 2,
                                 width: size.width, height: size.height)
            // 中身は別の型（`MiniPlayerBarContent`）。引いている間は毎フレーム `dragOffset` が変わるが、
            // 中身の入力（曲・持ち上げ中か）は変わらないので、字の影2枚を持つ中身は組み直さない（2026-12-10 判断）
            MiniPlayerBarContent(song: song, origin: player.origin, inSongPicker: false, lifted: dragging)
                .onChange(of: resting, initial: true) { _, frame in
                    if placement.restingFrame != frame { placement.restingFrame = frame }
                }
                .onDisappear { placement.restingFrame = nil }
                .frame(width: size.width)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 }
                // 再生器全体を1つの入れ物にして道しるべを付ける（中の曲の札・停止ボタンは別々に読む）
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("mini.player")
                // 持ち上げた感じ: 少し縮める（影は中身の地の角丸にだけ・引いている間だけ）。
                // 「動きを減らす」なら縮めない
                .scaleEffect(dragging && !reduceMotion ? Self.liftedScale : 1)
                // 縮みと影の出入りにだけ短い動きを付ける（下の `position` は指に付いて動くので付けない）
                .animation(Self.liftAnimation(reduceMotion: reduceMotion), value: dragging)
                // 払って外へ送っている間は押せない（停止の二度押しを防ぐ）
                .allowsHitTesting(!dismissing)
                // 普通に引けば動く（停止ボタンのタップは 12pt 動かないので引きにならず効く）
                .gesture(dragGesture(container: container, size: size, base: base))
                // 動き始めた瞬間に軽く震わせる（掴んだ合図）
                .sensoryFeedback(.impact(weight: .light), trigger: dragging) { old, new in !old && new }
                .position(x: base.x + dragOffset.width, y: base.y + dragOffset.height)
        }
        .coordinateSpace(.named(Self.area))
        // 曲が替わった・バーが出直したら、払って外へ送っていた途中の量を捨てる（2026-12-10 判断・確かめ役の指摘）。
        // 送っている間に曲が自然に終わると、バーが消えて動きの終わり（`dismiss` の completion）が来ないことがある。
        // そのままだと次の曲のバーが画面の外に残る。出直したときにも効くよう `initial: true`（バーが出ていない間は
        // この見張りも無いので、出た時に必ず1回戻す）
        .onChange(of: player.playingSong, initial: true) { _, _ in
            guard dismissing || dragOffset != .zero else { return }
            dismissing = false
            dragOffset = .zero
        }
        // 取り消された（`onEnded` が来ない）ときは元の場所へ戻す。払って外へ送っている間は戻さない
        .onChange(of: dragging) { _, active in
            guard !active, !dismissing, dragOffset != .zero else { return }
            withAnimation(Self.settleAnimation(reduceMotion: reduceMotion)) { dragOffset = .zero }
        }
    }

    private func dragGesture(container: CGSize, size: CGSize, base: CGPoint) -> some Gesture {
        // 長押しせずに引く（2026-10-28 判断・`dragStartDistance`）。動かす間に再生器自身が動くので、
        // 量は動かない枠の座標で測る
        DragGesture(minimumDistance: Self.dragStartDistance, coordinateSpace: .named(Self.area))
            .updating($dragging) { _, state, _ in state = true }
            .onChanged { value in
                guard !dismissing else { return }
                dragOffset = value.translation
            }
            .onEnded { value in
                guard !dismissing else { return }
                let outcome = MiniPlayerPlacement.settle(from: placement.spot,
                                                         translation: value.translation,
                                                         predicted: value.predictedEndTranslation,
                                                         container: container, barSize: size)
                switch outcome {
                case .dismiss:
                    dismiss(value, container: container, size: size)
                case .place(let spot):
                    // 指を離した速さを引き継いで寄せる（一度止まってから動き出さない）
                    let landing = MiniPlayerPlacement.center(of: spot, container: container, barSize: size)
                    let travel = CGSize(width: landing.x - (base.x + value.translation.width),
                                        height: landing.y - (base.y + value.translation.height))
                    let velocity = MiniPlayerPlacement.springVelocity(fingerVelocity: value.velocity, travel: travel)
                    withAnimation(Self.settleAnimation(reduceMotion: reduceMotion, initialVelocity: velocity)) {
                        placement.spot = spot
                        dragOffset = .zero
                    }
                }
            }
    }

    /// 下へ払って消す。停止ボタンと同じ結果。置き場所は覚えたまま（次の曲も同じ所に出る）。
    /// 2026-12-10 判断（owner 1.4.7「動きが不自然」）: 前は `dragOffset = .zero` を動き無しで入れてから止めていたので、
    /// バーが元の場所へ飛んでから消えた。払った向きのまま画面の外まで送ってから止める（`MiniPlayerPlacement.dismissTranslation`）
    private func dismiss(_ value: DragGesture.Value, container: CGSize, size: CGSize) {
        let target = MiniPlayerPlacement.dismissTranslation(from: placement.spot, translation: value.translation,
                                                            predicted: value.predictedEndTranslation,
                                                            container: container, barSize: size)
        let travel = CGSize(width: target.width - value.translation.width,
                            height: target.height - value.translation.height)
        let velocity = MiniPlayerPlacement.springVelocity(fingerVelocity: value.velocity, travel: travel)
        guard let animation = Self.settleAnimation(reduceMotion: reduceMotion, initialVelocity: velocity) else {
            // 「動きを減らす」: 動かさずに止める
            dragOffset = .zero
            player.stop()
            return
        }
        // 払った時の曲を覚える（送っている間に次の曲が始まっていたら、そちらは止めない・`stopsAfterDismiss`）
        let flung = player.playingSong
        dismissing = true
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            dragOffset = target
        } completion: {
            if Self.stopsAfterDismiss(flung: flung, playingNow: player.playingSong) { player.stop() }
            // 消えたあとで元に戻す（次に鳴らしたら覚えた置き場所に出る）
            dragOffset = .zero
            dismissing = false
        }
    }
}

/// 再生器の中身（曲の絵・曲名・歌手名・リンク・停止ボタンと地）。
/// 2026-12-10 判断: 全体のバーを引いている間は `MiniPlayerBar` の `dragOffset` が毎フレーム変わる。中身を同じ型の関数で
/// 作っていたので、毎フレーム中身ごと組み直していた。入力（曲・どこから鳴らしたか・曲選びの中か・持ち上げ中か）が
/// 変わらない間は組み直さないよう、別の型にした
private struct MiniPlayerBarContent: View {
    let song: Photo.Song
    let origin: PlaybackOrigin?
    let inSongPicker: Bool
    /// 指で引いている間（影を出す）
    let lifted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 曲の絵・曲名・歌手名と停止ボタン。
    /// 2026-10-28 判断（owner「再生中の音楽の透明をやめちゃったの？好きだったのに」）: #395 の不透明の面をやめ、透ける地に戻した。
    /// 2026-10-29 判断（owner 背景を透かしたい・#402）: ガラス（黒 55%＋ぼかし）は実機でほぼ黒い板に見えたので、
    /// **ぼかしを外して黒 30%・白 12% の縁**にし、後ろの写真の形と色が見えるようにした（`glassTint`）。
    /// - 下の字（説明文など）が透けて曲名と重なる件（#395 より前の白 10%）は、曲名・歌手名・停止ボタンの
    ///   2枚の影（縁＋後光・`SeeThroughTextShadow`）で字を立てて読ませる。重なって読みにくければ再生器を指で動かせる（`MiniPlayerPlacement`）
    /// - 歌手名は白（曲名との差は字の大きさと太さで付ける）。見本の絵（run 759〜761）で、白 60%（faint）・
    ///   白 72%（muted2）は白い写真・模様の上で灰の地に沈んで読めなかった
    /// - 軽くする: ぼかし（material）は使わない。再生器の外の影は置いている間は付けない
    ///   （引いている間だけ・角丸の形にだけ）。地の下に影があると透け感も濁る
    /// - 曲選びの中のバーは板 SongPicker どおり不透明の面（#17171a の段）のまま
    var body: some View {
        HStack(spacing: 10) {
            if inSongPicker {
                info
            } else {
                // 読み上げ: 曲の札（絵と名前）を1つにまとめ、移動の代わりの操作を付ける。停止ボタンは別に読む
                info
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("再生中の曲", "Now playing"))
                    .accessibilityValue([song.title, song.artist ?? ""].filter { !$0.isEmpty }
                        .joined(separator: L("、", ", ")))
                    .accessibilityHint(L("ドラッグで移動", "Drag to move"))
                    .accessibilityAction(named: L("上へ移す", "Move up")) {
                        move { MiniPlayerPlacement.moved($0, up: true) }
                    }
                    .accessibilityAction(named: L("下へ移す", "Move down")) {
                        move { MiniPlayerPlacement.moved($0, up: false) }
                    }
                    .accessibilityAction(named: L("左の端へ", "Move to left edge")) {
                        move { MiniPlayerPlacement.moved($0, to: .leading) }
                    }
                    .accessibilityAction(named: L("右の端へ", "Move to right edge")) {
                        move { MiniPlayerPlacement.moved($0, to: .trailing) }
                    }
            }
            // 曲の頁へのリンク（2026-11-26・審査 5.2.5）。曲選びの中は黒い面なので真鍮、全体のバーは写真の上なので白
            AppleMusicLink(song: song, ground: inSongPicker ? .dark : .photo, compact: true)
            Button {
                MusicPreviewPlayer.shared.stop()
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.title2)
                    .foregroundStyle(WebTheme.foreground)
                    // 透ける地の上でも丸の形が立つよう、曲名と同じ影（曲選びの中は不透明の面なので付けない）
                    .modifier(SeeThroughTextShadow(active: !inSongPicker))
                    // 押せる範囲は 44pt（見た目はそのまま）
                    .frame(width: WebTheme.minTapTarget, height: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("止める", "Stop"))
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        // 曲選びの中のバーは v2 SongPicker の形（高さ 60・角 18・地 #1A1A1C・縁は白 8%）。
        // 全体のバーも同じ形（角 18）で、地は後ろが見える薄い黒（`glassTint`）
        .frame(minHeight: inSongPicker ? MiniPlayerBar.pickerBarHeight : nil)
        .background { ground }
    }

    /// 地。曲選びの中は不透明の面、全体のバーは後ろの写真が見える薄い黒（ぼかし無し・`glassTint`）
    @ViewBuilder private var ground: some View {
        let shape = RoundedRectangle(cornerRadius: MiniPlayerBar.pickerBarRadius)
        if inSongPicker {
            shape.fill(MiniPlayerBar.pickerBarFill)
                .overlay(shape.strokeBorder(WebTheme.hairline, lineWidth: 1))
        } else {
            shape.fill(Color.black.opacity(MiniPlayerBar.glassTint))
                .overlay { shape.strokeBorder(Color.white.opacity(MiniPlayerBar.glassBorder), lineWidth: 1) }
                // 2026-10-28 判断（再生の重さの担当の手がかり）: #395 は `.shadow(radius: 14)` を再生器の中身ごとに
                // 付けていて、スクロール中に影を描き直していた疑い。影は**角丸の形にだけ**、**引いている間だけ**付ける。
                // 置いている間は影なし（地の下に影があると透け感も濁る）。
                // 出入りは薄く重ねる（2026-12-10 判断・動きは `MiniPlayerBar.liftAnimation`）
                .background {
                    if lifted {
                        shape.fill(Color.black.opacity(0.5))
                            .shadow(color: .black, radius: 18, x: 0, y: 10)
                            .transition(.opacity)
                    }
                }
        }
    }

    private var info: some View {
        HStack(spacing: 10) {
            if let artwork = song.artworkURL {
                RemoteImage(url: artwork)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(SongPickerText.barTitle(song.title, playingFrom: origin, inSongPicker: inSongPicker))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                if let artist = song.artist, !artist.isEmpty {
                    Text(artist)
                        .font(.footnote)
                        .foregroundStyle(inSongPicker ? WebTheme.faint : WebTheme.foreground)
                        .lineLimit(1)
                }
            }
            // 透ける地の上の字を読ませる影（全体のバーだけ。曲選びの中は不透明の面なので要らない）
            .modifier(SeeThroughTextShadow(active: !inSongPicker))
            Spacer(minLength: 0)
        }
        .frame(minHeight: WebTheme.minTapTarget)
    }

    /// 読み上げの「上へ移す」などの操作
    private func move(_ change: (MiniPlayerPlacement.Spot) -> MiniPlayerPlacement.Spot) {
        let store = MiniPlayerPlacementStore.shared
        withAnimation(MiniPlayerBar.settleAnimation(reduceMotion: reduceMotion)) {
            store.spot = change(store.spot)
        }
    }
}

/// 透ける地の上の曲名・歌手名・停止ボタンの影（全体のバーだけ。曲選びの中は不透明の面なので付けない）。
/// 縁（黒 60%・半径 2）と後光（黒 70%・半径 6）の2枚。値は `MiniPlayerBar.textShadow…`・`textGlow…`
private struct SeeThroughTextShadow: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(active ? MiniPlayerBar.textShadowOpacity : 0),
                    radius: MiniPlayerBar.textShadowRadius, x: 0, y: 1)
            .shadow(color: .black.opacity(active ? MiniPlayerBar.textGlowOpacity : 0),
                    radius: MiniPlayerBar.textGlowRadius, x: 0, y: 0)
    }
}
