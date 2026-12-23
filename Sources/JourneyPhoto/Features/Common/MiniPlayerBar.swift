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
    @Environment(\.dynamicTypeSize) private var typeSize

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

    /// リンクの当たり（44pt）を上へずらす量。リンクは帯の下の行にあるので、上下に同じだけ広げると下の 2〜3pt が帯の外へ出て押せない
    static let linkHitLift: CGFloat = 4

    /// Apple Music のリンクを、歌手名の右ではなく下の行に置くか。大きな文字では歌手名が2字ほどしか残らないため
    nonisolated static func stacksLink(_ size: DynamicTypeSize) -> Bool { size >= .xxLarge }

    /// 掴んだとき・離したときの縮みと影の出入りの長さ（秒）。2026-12-10 判断（owner 1.4.7「動きが不自然」）:
    /// それまでは縮みと影がパッと切り替わっていた。指に付いて動く位置には付けない
    static let liftDuration: Double = 0.18
    /// 離して端へ寄る・払って外へ送るばね（UIKit の `usingSpringWithDamping`。止まりきるまでの長さと減衰の割合）。
    /// 2026-12-10 判断（2回目）: 動かすのを UIKit の描く層に移したので、前の SwiftUI の
    /// `.interpolatingSpring(duration: 0.35, bounce: 0.2)` と同じ手ざわり（弾み 0.2 ＝ 減衰 0.8・0.4 秒ほどで止まる）にした
    static let settleDuration: Double = 0.4
    static let settleDamping: Double = 0.8

    /// 掴んだ・離したときの影の出入りの動き（縮みは UIKit 側で同じ長さ）。「動きを減らす」なら動き無し
    static func liftAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: liftDuration)
    }

    /// 払って外へ送り終えたとき、止めてよいか。**払った時の曲がまだ鳴っているときだけ**止める
    /// （2026-12-10 判断・確かめ役の指摘）。送っている間に曲が自然に終わって次の曲が始まっていたら、次の曲は止めない
    static func stopsAfterDismiss(flung: Photo.Song?, playingNow: Photo.Song?) -> Bool {
        flung != nil && flung == playingNow
    }

    var body: some View {
        let _ = MiniPlayerDragProbe.note(.bar)
        if let song = player.playingSong,
           SongPickerText.showsBar(playingFrom: player.origin, inSongPicker: inSongPicker) {
            if inSongPicker {
                MiniPlayerBarContent(song: song, origin: player.origin, inSongPicker: true, lifted: false)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("mini.player")
            } else {
                floating(MiniPlayerFloatingFace(song: song, origin: player.origin, lifted: false,
                                                reduceMotion: reduceMotion, typeSize: typeSize))
            }
        }
    }

    /// 全体のバー。指で動かせて、離すと左右の近い端へ寄る（`MiniPlayerPlacement`）。
    /// 2026-12-10 判断（owner 1.4.8「まだ滑らかに移動ができてない」・2回目）: **引いている間は SwiftUI の値を書かない。**
    /// 指は UIKit のパンで受け、描く層の位置だけを動かす（`MiniPlayerDragHost`・`MiniPlayerDrag` の注記）。
    /// ここ（置いた所・範囲・下の欄へ知らせる置いた枠）が組み直されるのは、置き場所・高さ・曲が変わったときだけ
    private func floating(_ face: MiniPlayerFloatingFace) -> some View {
        GeometryReader { proxy in
            let container = proxy.size
            let size = CGSize(width: MiniPlayerPlacement.barWidth(container: container), height: barHeight)
            let base = MiniPlayerPlacement.center(of: placement.spot, container: container, barSize: size)
            // 置いた所（画面全体の座標）。探すの下の欄が重ならないよう読む（`MiniPlayerPlacement.clearance`・2026-11-25）
            let origin = proxy.frame(in: .global).origin
            let resting = CGRect(x: origin.x + base.x - size.width / 2, y: origin.y + base.y - size.height / 2,
                                 width: size.width, height: size.height)
            dragHost(face, layout: MiniPlayerDragLayout(spot: placement.spot, container: container,
                                                        barSize: size, base: base))
                .onChange(of: resting, initial: true) { _, frame in
                    if placement.restingFrame != frame { placement.restingFrame = frame }
                }
                .onDisappear { placement.restingFrame = nil }
                .frame(width: size.width)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 }
                .position(x: base.x, y: base.y)
        }
    }

    /// 指で動かす器。UIKit の無い所（Linux の型検査）では、動かさずに置くだけ
    @ViewBuilder
    private func dragHost(_ face: MiniPlayerFloatingFace, layout: MiniPlayerDragLayout) -> some View {
        #if os(iOS)
        MiniPlayerDragHost(face: face, layout: layout)
        #else
        face
        #endif
    }
}

/// 全体のバーの置き場所（SwiftUI が決めて、指で動かす器へ渡す）
struct MiniPlayerDragLayout: Equatable {
    var spot: MiniPlayerPlacement.Spot
    /// 再生器を置く枠の大きさ
    var container: CGSize
    var barSize: CGSize
    /// 置いた所の中心（枠の中の座標）
    var base: CGPoint
}

/// 全体のバーの見た目（指で動かす器 `MiniPlayerDragHost` の中に置く）。
/// 入力（曲・どこから鳴らしたか・持ち上げ中か）が変わらない間は、器は中身を入れ替えない（`Equatable`）
struct MiniPlayerFloatingFace: View, Equatable {
    let song: Photo.Song
    let origin: PlaybackOrigin?
    /// 指で引いている間（影を出す）
    var lifted: Bool
    /// 「動きを減らす」（器は SwiftUI の環境の外から中身を作り直すので、値で渡す）
    let reduceMotion: Bool
    /// 文字の大きさ。器の中の SwiftUI に渡し（`body`）、変わったら器に中身を入れ替えて高さを測り直させる
    let typeSize: DynamicTypeSize

    var body: some View {
        let _ = MiniPlayerDragProbe.note(.face)
        MiniPlayerBarContent(song: song, origin: origin, inSongPicker: false, lifted: lifted)
            // 器の中の SwiftUI には外の文字の大きさが届かないことがある（最初の高さを測り違える・確かめ役の指摘）。値で渡す
            .dynamicTypeSize(typeSize)
            // 影の出入りにだけ短い動きを付ける（位置は UIKit の描く層で動かす）
            .animation(MiniPlayerBar.liftAnimation(reduceMotion: reduceMotion), value: lifted)
            // 再生器全体を1つの入れ物にして道しるべを付ける（中の曲の札・停止ボタンは別々に読む）
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("mini.player")
    }
}

/// UI テストの事実取り（`PreviewSession.miniPlayerProbe`・Debug のみ）。引いた1回の間に、指の位置を受けた回数と、
/// 再生器の `body`（外の `MiniPlayerBar`・器の中の `MiniPlayerFloatingFace`・中身の `MiniPlayerBarContent`）を
/// 組み直した回数を数える。値は離したときに1回だけ、見えない要素 `mini.player.probe` に出す（数えるたびに出すと、それ自体が描き直しになる）
@MainActor
enum MiniPlayerDragProbe {
    enum Part { case bar, face, content }

    static let identifier = "mini.player.probe"
    static let isOn = PreviewSession.miniPlayerProbe
    private(set) static var bar = 0
    private(set) static var face = 0
    private(set) static var content = 0

    static func note(_ part: Part) {
        guard isOn else { return }
        switch part {
        case .bar: bar += 1
        case .face: face += 1
        case .content: content += 1
        }
    }

    /// 引き始めに 0 へ戻す
    static func reset() {
        bar = 0
        face = 0
        content = 0
    }

    /// 出す値（UI テストが `measured` の行に写す）
    static func summary(fingerUpdates: Int) -> String {
        "finger=\(fingerUpdates) bar=\(bar) face=\(face) content=\(content)"
    }
}

/// 再生器の中身（曲の絵・曲名・歌手名・リンク・停止ボタンと地）。
/// 曲選びの中のバーと全体のバー（`MiniPlayerFloatingFace`）が同じ中身を使う
private struct MiniPlayerBarContent: View {
    let song: Photo.Song
    let origin: PlaybackOrigin?
    let inSongPicker: Bool
    /// 指で引いている間（影を出す）
    let lifted: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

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
        let _ = MiniPlayerDragProbe.note(.content)
        HStack(spacing: 10) {
            info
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

    /// 曲の絵、曲名、その下に歌手名と Apple Music のリンク。
    ///
    /// 2026-12-23 判断（札 #1055 の行12・板 MiniPlayer）: リンクを曲名の右から下の行へ移した。前は字の幅が 71pt しか残らず、
    /// 曲名が4字ほどで切れた。今は止めるボタンの手前までを曲名が使う（10字ほど）。歌手名が無くても、リンクは同じ所に残る
    private var info: some View {
        HStack(spacing: 10) {
            if let artwork = song.artworkURL {
                RemoteImage(url: artwork)
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(!inSongPicker)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(SongPickerText.barTitle(song.title, playingFrom: origin, inSongPicker: inSongPicker))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(WebTheme.foreground)
                    .lineLimit(1)
                    .modifier(SeeThroughTextShadow(active: !inSongPicker))
                    .accessibilityHidden(!inSongPicker)
                if MiniPlayerBar.stacksLink(typeSize) {
                    artistName
                    link
                } else {
                    HStack(spacing: JPSpace.xs) {
                        artistName
                        Spacer(minLength: 0)
                        link
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: WebTheme.minTapTarget)
        .background {
            if !inSongPicker { spokenSong }
        }
    }

    @ViewBuilder private var artistName: some View {
        if let artist = song.artist, !artist.isEmpty {
            Text(artist)
                .font(.footnote)
                .foregroundStyle(inSongPicker ? WebTheme.faint : WebTheme.foreground)
                .lineLimit(1)
                // 透ける地の上の字を読ませる影（全体のバーだけ。曲選びの中は不透明の面なので要らない）
                .modifier(SeeThroughTextShadow(active: !inSongPicker))
                .accessibilityHidden(!inSongPicker)
        }
    }

    /// 曲の頁へのリンク（2026-11-26・審査 5.2.5）。曲選びの中は黒い面なので真鍮、全体のバーは写真の上なので白。
    /// 帯の幅は決まっているので、大きな文字でも帯からはみ出さない段で止める
    private var link: some View {
        AppleMusicLink(song: song, ground: inSongPicker ? .dark : .photo, compact: true, hitLift: MiniPlayerBar.linkHitLift)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// 読み上げ: 曲の札（絵と名前）を1つにまとめ、移動の代わりの操作を付ける。リンクと停止ボタンは別に読む。
    /// リンクが札の中にあるので、札ごと1つにすると押せなくなる。見えない面を字の後ろに敷いて、そちらを読ませる
    private var spokenSong: some View {
        Color.clear
            .accessibilityElement()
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

    /// 読み上げの「上へ移す」などの操作。動きは付けない（指で動かす器が、見えている所から寄せる・`MiniPlayerDragHost`。
    /// ここで `withAnimation` を付けると、SwiftUI の置き場所の動きと器の寄せが二重になる）
    private func move(_ change: (MiniPlayerPlacement.Spot) -> MiniPlayerPlacement.Spot) {
        let store = MiniPlayerPlacementStore.shared
        store.spot = change(store.spot)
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

/// 画面の下に置いた帯を、下の再生器と重なる間だけ再生器の上へ積む（探すの欄 `SearchBottomField`、「見どころを聞く」の帯
/// `SpotTalkBand`）。量の決まりは `MiniPlayerPlacement.clearance`
private struct StaysAboveMiniPlayer: ViewModifier {
    @ObservedObject private var placement = MiniPlayerPlacementStore.shared
    /// 持ち上げる前の帯の所（画面全体の座標）
    @State private var resting: CGRect = .zero

    func body(content: Content) -> some View {
        let lift = MiniPlayerPlacement.clearance(field: resting, player: placement.restingFrame)
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                // 測った所は持ち上げた後なので、持ち上げた分を戻して控える
                let unlifted = frame.offsetBy(dx: 0, dy: lift)
                if resting != unlifted { resting = unlifted }
            }
            .padding(.bottom, lift)
            .animation(.easeOut(duration: 0.2), value: lift)
    }
}

extension View {
    /// 下の再生器と重なる間だけ、その上へ積む（`StaysAboveMiniPlayer`）
    func staysAboveMiniPlayer() -> some View { modifier(StaysAboveMiniPlayer()) }
}
