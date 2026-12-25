import SwiftUI
import UIKit

/// マイページの BGM の行（見出しの中・ひとことの下）。
///
/// **2026-12-10 判断（owner「曲の枠は少し小さすぎる。全体のバランス考えて。ユーザが設定してるということは、
/// みんなに知って欲しい意図あると思う」）: 行の高さを 44 にし、曲名と歌手名を2段にした。**
/// 2026-12-02（札 #794・案 A）に札をやめて1行にした形は変えない（枠も下のリンクも足さない）。
/// 下の旅の記録の札（数字の大きい札）と並べても弱く見えない大きさにする。
/// 「[ジャケット 44] 曲名（上）歌手名（下） …… Apple Music で聴く ↗」
/// - ジャケット: 44×44（押せる高さ 44 とそろえる）。曲の `artwork` を `SongArtwork` で読む
///   （ストーリーの曲の札と同じ読み方・同じ控え。新しい通信先は無い）。
///   角は曲を選ぶ画面の 48・角 8（`SongPickerView.artworkRadius`）と同じ割合（辺の 1/6）。
///   読んでいる間・読めない・入っていないときは、同じ大きさの ♪ の四角（`SongStickerPainter.fallbackNote` の決まり）。
///   先に同じ枠を置くので、読み終えても形は飛ばない
/// - 再生の印: ジャケットの中央に、ガラスの丸 22（`jpGlass`）と白の ▶ 10（再生中は ⏸）。
///   **ジャケットは写真なので、上に置く印は白**（真鍮は置かない）
/// - 試聴の進み（再生中だけ）: ジャケットの外を 1pt 空けて回る線。下地は真鍮 28% の 1pt、進みは真鍮 2pt・端は丸め・
///   12 時から時計回り（`JacketEdge`）。**縁の外は黒地なので真鍮でよい**。「動きを減らす」がオンなら 1 秒ごとに飛び飛びで進める
///   2026-12-24 判断（owner「再生機はみ出してる」）: 線は 44 の枠の中に収める。再生中だけジャケットを 38 に縮め、空いた所に線を引く。
///   前は枠の外へ 3pt 出ていて、左が画面の端の線より飛び出し、2曲以上ではスクロールの枠で切れていた
/// - 曲名は 15pt semibold の白（1行・…）、その下に歌手名 13pt の text-3（1行・…）。字の段は行の真ん中
/// - 右の「Apple Music で聴く ↗」（審査の決まり 5.2.5・`AppleMusicLink`）は行の真ん中の高さ
/// - 大きな文字の設定では、リンクを曲の下の行へ送る（曲名を潰さない）
///
/// 行の高さは 44pt で、押せる範囲（行の左側のジャケット・曲名・歌手名ぜんぶ）と同じ。広げる余白は要らない。
/// 左右の端は見出しと同じ `ProfileV2.gutter` で、下の旅の記録の札の外側の端とそろう
///
/// **再生器の見張りはこの行の中だけ。** 画面に持たせると、再生・一時停止の
/// たびにマイページ全体（格子まで）が描き直される。進みも `@Published` にせず、
/// 鳴っている間だけこの行の `TimelineView` が読みに行く
///
/// **2026-10-28 判断（owner「音楽再生しながらスクロールすると重い」）: 見えていない間は時計を止める。**
/// 見えているか（`onAppear`/`onDisappear` と、スクロールの見えている枠に掛かっているか）で止める
///
/// 人のプロフィール（`UserProfileView`）には BGM の行が無い（2026-12-05 に確かめた）。出すときはこの行を使う
///
/// 2026-12-14: 2曲以上ある人は、この行を横に並べたカルーセル（`ProfileBgmCarousel`）で出す。行そのものは変えない
struct ProfileBgmLine: View {

    let song: Photo.Song
    /// カルーセルの中で何曲目か（読み上げ用・「5曲中1曲目」）。1曲だけなら nil
    var position: String? = nil

    @ObservedObject private var player = MusicPreviewPlayer.shared

    /// 行の高さ（押せる高さ 44 と同じ）
    nonisolated static let rowHeight: CGFloat = WebTheme.minTapTarget
    /// ジャケットの辺（行の高さと同じ 44）と角（曲を選ぶ画面の 48・角 8 と同じ割合）
    nonisolated static let artworkSide: CGFloat = rowHeight
    nonisolated static var artworkRadius: CGFloat {
        artworkSide * SongPickerView.artworkRadius / SongPickerView.artworkSize
    }
    /// ジャケットの上の再生の印: ガラスの丸の辺と、▶ ⏸ の大きさ
    nonisolated static let badgeSide: CGFloat = 22
    nonisolated static let playIconSize: CGFloat = 10
    /// 再生中の下地の線の太さ（1px）と濃さ（真鍮 28%）
    nonisolated static let ringLineWidth: CGFloat = JPStroke.hairline
    nonisolated static let ringTrackOpacity: Double = 0.28
    /// 再生中の進みの太さ（2pt）
    nonisolated static let progressLineWidth: CGFloat = JPStroke.emphasis
    /// 進みの線とジャケットの間（黒地の 1pt）
    nonisolated static let progressGap: CGFloat = 1
    /// 描くジャケットの辺。再生中は、進みの線（間 1＋線 2）が 44 の枠に収まるだけ縮める
    nonisolated static func shownArtworkSide(playing: Bool) -> CGFloat {
        playing ? artworkSide - (progressGap + progressLineWidth) * 2 : artworkSide
    }
    /// 描くジャケットの角（辺に対する割合は変えない）
    nonisolated static func shownArtworkRadius(playing: Bool) -> CGFloat {
        artworkRadius * shownArtworkSide(playing: playing) / artworkSide
    }
    /// ジャケットと曲名の間（板の曲の札の gap 12）と、曲名と歌手名の段の間（板の曲の札の gap 2）。
    /// owner に見せた案 A の模型は 300px 幅に縮めた絵なので字と間が小さく見えるが、実寸は板の曲の札（曲名 15・歌手名 13・間 12）
    nonisolated static let artworkSpacing: CGFloat = JPSpace.s
    nonisolated static let textSpacing: CGFloat = 2
    /// 進みを読み直す間隔（秒）。ふだんは 0.1 秒、「動きを減らす」がオンなら 1 秒ごとに飛び飛び
    nonisolated static let progressInterval: Double = 0.1
    nonisolated static let reducedProgressInterval: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 画面に出ているか（`onAppear`〜`onDisappear`）。別の札・次の画面へ移ると false
    @State private var appeared = false
    /// スクロールの見えている枠に掛かっているか。**境目をまたいだときだけ**書き換わる（送るたびではない）
    @State private var inViewport = true
    /// 読んだジャケットと、どの URL の絵か（曲が替わった直後に前の曲の絵を出さない・`SongStickerPainter.Art`）
    @State private var loadedArtwork: SongStickerPainter.LoadedArtwork?
    /// フル尺の再生器を開いている
    @State private var showFullLength = false

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // 大きな文字: リンクは曲の下の行（右に寄せたまま）。間はリンクの当たりの上の広げ幅と同じにして、
                // 曲の再生のボタンと当たりを重ねない
                VStack(alignment: .trailing, spacing: AppleMusicLink.verticalSlack) {
                    playButton
                    HStack(spacing: JPSpace.s) {
                        fullLengthButton
                        AppleMusicLink(song: song, compact: song.youtubeId != nil)
                    }
                    // どちらも折り返さない字なので、2つ並べても画面の幅（いちばん狭い 320 で 288）を超えない段で止める
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                }
            } else {
                HStack(spacing: JPSpace.s) {
                    playButton
                    fullLengthButton
                        .layoutPriority(1)
                    // フル尺があるときは、リンクを「Apple Music ↗」に縮めて曲名の幅を残す
                    AppleMusicLink(song: song, compact: song.youtubeId != nil)
                        .layoutPriority(1)
                }
            }
        }
        .sheet(isPresented: $showFullLength) {
            if let id = song.youtubeId {
                NavigationStack {
                    ProfileSongFullLengthPlayer(song: song, videoID: id)
                }
                .jpSheetDetents([.medium, .large])
            }
        }
    }

    /// 「▶ フル尺」（持ち主が YouTube の動画を付けた曲だけ・2026-12-16 owner）。押すと見える再生器で選んだ位置から流す。
    /// 字は Apple Music のリンクと同じ形（caption の semibold・真鍮・押せる高さ 44）で、行を増やさない
    @ViewBuilder
    private var fullLengthButton: some View {
        if song.youtubeId != nil {
            Button {
                showFullLength = true
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(L("フル尺", "Full song"))
                        .font(JPFont.caption.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(WebTheme.accent)
                .fixedSize()
                .frame(minWidth: WebTheme.minTapTarget)
                .contentShape(VerticalSlackShape(slack: AppleMusicLink.verticalSlack))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("フル尺で聴く", "Listen to the full song"))
            .accessibilityHint(L("YouTube の再生器で、選んだ位置から流します", "Plays from the chosen point in the YouTube player"))
            .accessibilityIdentifier("mypage.bgm.fullLength")
        }
    }

    /// ジャケット・曲名・歌手名をまとめた再生のボタン（押せる高さ 44）
    private var playButton: some View {
        let playing = player.isPlaying(song.previewURL)
        return Button {
            // 持ち主が選んだ流し始め（好きな部分）から鳴らす（2026-12-16 owner）
            player.toggle(song.previewURL, song: song, from: Double(song.startSec ?? 0))
        } label: {
            HStack(spacing: Self.artworkSpacing) {
                jacket(playing: playing)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Self.textSpacing) {
                    Text(song.title)
                        .font(JPFont.bodyEmphasis)
                        .foregroundStyle(WebTheme.text)
                        .lineLimit(1)
                    if let artist = ProfileSongLine.artist(song) {
                        Text(artist)
                            .font(JPFont.footnote)
                            .foregroundStyle(WebTheme.text3)
                            .lineLimit(1)
                    }
                }
            }
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProfileSongLine.accessibilityLabel(song, position: position))
        .accessibilityValue(playing ? L("再生中", "Playing") : "")
        .accessibilityHint(playing ? L("止める", "Stop") : L("30秒の試聴を再生", "Plays a 30-second preview"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mypage.bgm")
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        // 値は「見えているか」の真偽だけ——送るたびに枠は変わるが、書き換えるのは境目をまたいだときだけ。
        // 縦（マイページ）と横（曲のカルーセル・2026-12-14）の両方の見えている枠で見る
        // （軸を決めずに読むと、いちばん近いカルーセルの枠だけを見て、縦に送って隠れても時計が止まらない）
        .onGeometryChange(for: Bool.self) { proxy in
            Self.isInViewport(size: proxy.size, visibleBounds: proxy.bounds(of: .scrollView(axis: .vertical)))
                && Self.isInViewport(size: proxy.size, visibleBounds: proxy.bounds(of: .scrollView(axis: .horizontal)))
        } action: { inViewport = $0 }
        // ジャケットは曲の `artwork` が替わったときだけ読む（控えにあればすぐ出す）
        .task(id: song.artwork) { await loadArtwork() }
    }

    /// 44×44 のジャケットと、上の ▶ ⏸。再生中は縁の外に試聴の進み
    private func jacket(playing: Bool) -> some View {
        let side = Self.shownArtworkSide(playing: playing)
        return ZStack {
            if let image = shownArtwork {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                // 読んでいる間・読めない・入っていない: 同じ大きさの ♪ の四角（ストーリーの曲の札と同じ決まり）
                WebTheme.surface7
                Text(SongStickerPainter.fallbackNote)
                    .font(.system(size: side * SongStickerPainter.fallbackNoteScale, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(SongStickerPainter.fallbackNoteOpacity))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: Self.shownArtworkRadius(playing: playing)))
        // 枠はいつも 44（再生しても曲名の位置は動かない）
        .frame(width: Self.artworkSide, height: Self.artworkSide)
        .overlay {
            // ジャケットは写真なので、印は白（ガラスの丸の上）
            Image(systemName: ProfileSongLine.playSymbol(isPlaying: playing))
                .font(.system(size: Self.playIconSize, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: Self.badgeSide, height: Self.badgeSide)
                .jpGlass(in: Circle())
        }
        .overlay {
            if playing { progressEdge }
        }
    }

    /// 今の曲の絵（この曲の URL で読んだ絵か、控えにある絵）。無ければ nil ＝ ♪ の四角
    private var shownArtwork: UIImage? {
        SongStickerPainter.Art(song: song, loaded: loadedArtwork).artwork ?? SongArtwork.cached(song)
    }

    private func loadArtwork() async {
        guard let url = song.artwork else { loadedArtwork = nil; return }
        if let hit = SongArtwork.cached(song) {
            loadedArtwork = .init(url: url, image: hit)
            return
        }
        guard let image = await SongArtwork.load(song), !Task.isCancelled else { return }
        loadedArtwork = .init(url: url, image: image)
    }

    /// 再生中の進みの線。鳴っている間だけ `TimelineView` で進みを読み直す（止まっている間は読みに行かない）
    private var progressEdge: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? Self.reducedProgressInterval
                                                              : Self.progressInterval,
                                paused: Self.progressTicksPerSecond(playing: true, appeared: appeared,
                                                                    inViewport: inViewport,
                                                                    reduceMotion: reduceMotion) == 0)) { _ in
            edge(progress: player.previewProgress(for: song.previewURL, from: Double(song.startSec ?? 0)))
        }
    }

    /// 進みの輪を1秒に何回描き直すか（画面を持たない計算・単体テスト用）。
    /// 鳴っていない・画面に出ていない・スクロールの枠の外なら 0（時計を止める）
    nonisolated static func progressTicksPerSecond(playing: Bool, appeared: Bool, inViewport: Bool,
                                                   reduceMotion: Bool) -> Double {
        guard playing, appeared, inViewport else { return 0 }
        return 1 / (reduceMotion ? reducedProgressInterval : progressInterval)
    }

    /// 行がスクロールの見えている枠に掛かっているか。`visibleBounds` は見えている枠を行の座標で
    /// 表したもの（`GeometryProxy.bounds(of: .scrollView(axis:))`）。スクロールの中に無い（nil）なら出ている扱い。
    /// 1pt でも掛かれば出ている（入ってきた瞬間から進みを動かす）
    nonisolated static func isInViewport(size: CGSize, visibleBounds: CGRect?) -> Bool {
        guard let visible = visibleBounds else { return true }
        return visible.maxY > 0 && visible.minY < size.height
            && visible.maxX > 0 && visible.minX < size.width
    }

    /// ジャケットの外を回る線（下地の真鍮 28% と、進みの真鍮 2pt）。線の外側が 44 の枠の縁にそろう
    private func edge(progress: Double) -> some View {
        let shape = JacketEdge(cornerRadius: Self.shownArtworkRadius(playing: true)
                               + Self.progressGap + Self.progressLineWidth / 2)
        return ZStack {
            shape
                .stroke(ProfileSongLine.brass.opacity(Self.ringTrackOpacity), lineWidth: Self.ringLineWidth)
            shape
                .trim(from: 0, to: progress)
                .stroke(ProfileSongLine.brass,
                        style: StrokeStyle(lineWidth: Self.progressLineWidth, lineCap: .round))
        }
        .padding(Self.progressLineWidth / 2)
        .allowsHitTesting(false)
        // 進みは飛び飛びでよい（間隔ごとに描き直すだけ。アニメーションを付けない）
        .animation(nil, value: progress)
    }
}

/// ジャケットの縁を回る角丸の四角。**12 時（上の辺の真ん中）から時計回り**に描く
/// （`trim` の 0 を 12 時にするため。`RoundedRectangle` の線は 12 時から始まらない）
struct JacketEdge: Shape {
    var cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = max(0, min(cornerRadius, rect.width / 2, rect.height / 2))
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        // SwiftUI の座標は下向きなので、`clockwise: false` が画面では時計回り
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addArc(center: CGPoint(x: rect.maxX - r, y: rect.minY + r), radius: r,
                    startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addArc(center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r,
                    startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addArc(center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                    startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addArc(center: CGPoint(x: rect.minX + r, y: rect.minY + r), radius: r,
                    startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// マイページの曲の行の言葉と印（画面を持たない計算・単体テスト用）
enum ProfileSongLine {

    /// デザインシステムの真鍮アクセント（BrandPalette.accent = #C9A66B）。
    /// 黒地のアイコン・合図に使う既定色。独自の金色を増やさない。
    static let brass = WebTheme.accent

    /// 曲名の右の歌手名。空なら nil（曲名だけを出す）
    static func artist(_ song: Photo.Song) -> String? {
        guard let artist = song.artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty
        else { return nil }
        return artist
    }

    /// 再生の丸の印。鳴っている間は一時停止、止まっている間は再生
    static func playSymbol(isPlaying: Bool) -> String {
        isPlaying ? "pause.fill" : "play.fill"
    }

    /// 読み上げ（曲名と歌手名。カルーセルの中なら何曲目かも）
    static func accessibilityLabel(_ song: Photo.Song, position: String? = nil) -> String {
        let name = SongSticker.text(for: song) ?? song.title
        guard let position else { return L("BGM \(name)", "Profile song \(name)") }
        return L("BGM \(position) \(name)", "Profile song, \(position), \(name)")
    }
}
