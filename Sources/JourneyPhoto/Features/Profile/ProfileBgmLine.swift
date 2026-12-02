import SwiftUI

/// マイページの BGM の1行（見出しの中・ひとことの下）。
///
/// **2026-12-02 判断（札 #794・owner「マイページは確かにこのかんじいいね！」の案 A）: 札をやめて1行にした。**
/// 「(▶) 曲名 歌手名 …… Apple Music で聴く ↗」。ジャケット 48 と枠（2026-10-24・10-28 の形）は外した——
/// 枠と下のリンクで約 90pt を取り、写真の格子を最初の画面の下へ押し下げていた。
/// - 左の再生の輪: 見た目 22pt の真鍮の輪（1px）＋真鍮の ▶（9pt）。模型の ♫ の位置に置く（押せば鳴ると形で分かる。
///   ♫ だけだと再生のボタンが無くなる）。**押せる範囲は行の左側（輪・曲名・歌手名）ぜんぶで、高さ 44**
/// - 曲名は 13pt semibold の白、歌手名は 13pt の text-3。長ければ歌手名から「…」で切る
/// - 右の「Apple Music で聴く ↗」（審査の決まり 5.2.5・`AppleMusicLink`）。押せる範囲は 44
/// - 大きな文字の設定では、リンクを曲の下の行へ送る（曲名を潰さない）
/// - 再生中: ⏸ にし、輪が 30 秒の試聴の進みに合わせて満ちる（下地の輪は真鍮 28%・進みは真鍮 2pt・
///   端は丸め・12時から時計回り）。「動きを減らす」がオンなら 1 秒ごとに飛び飛びで進める
/// - 色はすべて真鍮 `WebTheme.accent`（新しい色を作らない）
///
/// 行の見た目の高さは 28pt で、押せる範囲は**範囲の形だけ** 44pt へ広げる（負の余白で並びを動かさない・
/// 2026-10-21 判断と同じ）。上下の行（ひとこと・旅の記録の札）とは間を空けてあり、押す範囲は重ならない
///
/// **再生器の見張りはこの行の中だけ。** 画面に持たせると、再生・一時停止の
/// たびにマイページ全体（格子まで）が描き直される。進みも `@Published` にせず、
/// 鳴っている間だけこの行の `TimelineView` が読みに行く
///
/// **2026-10-28 判断（owner「音楽再生しながらスクロールすると重い」）: 見えていない間は時計を止める。**
/// 見えているか（`onAppear`/`onDisappear` と、スクロールの見えている枠に掛かっているか）で止める
struct ProfileBgmLine: View {

    let song: Photo.Song

    @ObservedObject private var player = MusicPreviewPlayer.shared

    /// 行の見た目の高さ（模型の1行）と、押せる範囲を 44 にする上下の広げ幅
    nonisolated static let rowHeight: CGFloat = 28
    nonisolated static var tapSlack: CGFloat { max(0, (WebTheme.minTapTarget - rowHeight) / 2) }
    /// 再生の輪の見た目の辺と、▶ ⏸ の大きさ
    nonisolated static let ringSide: CGFloat = 22
    nonisolated static let playIconSize: CGFloat = 9
    /// 止まっているときの輪・再生中の下地の輪の太さ（1px）
    nonisolated static let ringLineWidth: CGFloat = JPStroke.hairline
    /// 再生中の進みの太さ（2pt）
    nonisolated static let progressLineWidth: CGFloat = JPStroke.emphasis
    /// 再生中の下地の輪の濃さ（真鍮 28%）
    nonisolated static let ringTrackOpacity: Double = 0.28
    /// 輪・曲名・歌手名の間（模型の gap 6）
    nonisolated static let spacing: CGFloat = 6
    /// 進みを読み直す間隔（秒）。ふだんは 0.1 秒、「動きを減らす」がオンなら 1 秒ごとに飛び飛び
    nonisolated static let progressInterval: Double = 0.1
    nonisolated static let reducedProgressInterval: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// 画面に出ているか（`onAppear`〜`onDisappear`）。別の札・次の画面へ移ると false
    @State private var appeared = false
    /// スクロールの見えている枠に掛かっているか。**境目をまたいだときだけ**書き換わる（送るたびではない）
    @State private var inViewport = true

    var body: some View {
        if typeSize.isAccessibilitySize {
            // 大きな文字: リンクは曲の下の行（右に寄せたまま）
            VStack(alignment: .trailing, spacing: JPSpace.xs) {
                playButton
                AppleMusicLink(song: song)
            }
        } else {
            HStack(spacing: JPSpace.s) {
                playButton
                AppleMusicLink(song: song)
                    .layoutPriority(1)
            }
        }
    }

    /// 輪・曲名・歌手名をまとめた再生のボタン（押せる高さ 44）
    private var playButton: some View {
        let playing = player.isPlaying(song.previewURL)
        return Button {
            player.toggle(song.previewURL, song: song)
        } label: {
            HStack(spacing: Self.spacing) {
                playRing(playing: playing)
                    .accessibilityHidden(true)
                Text(song.title)
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text)
                    .lineLimit(1)
                    .layoutPriority(1)
                if let artist = ProfileSongLine.artist(song) {
                    Text(artist)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
            .contentShape(Rectangle().inset(by: -Self.tapSlack))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ProfileSongLine.accessibilityLabel(song))
        .accessibilityValue(playing ? L("再生中", "Playing") : "")
        .accessibilityHint(playing ? L("止める", "Stop") : L("30秒の試聴を再生", "Plays a 30-second preview"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("mypage.bgm")
        .onAppear { appeared = true }
        .onDisappear { appeared = false }
        // 値は「見えているか」の真偽だけ——送るたびに枠は変わるが、書き換えるのは境目をまたいだときだけ
        .onGeometryChange(for: Bool.self) { proxy in
            Self.isInViewport(size: proxy.size, visibleBounds: proxy.bounds(of: .scrollView))
        } action: { inViewport = $0 }
    }

    /// 見た目 22pt の真鍮の輪と ▶ ⏸。鳴っている間だけ `TimelineView` で進みを読み直す
    /// （止まっている間は読みに行かない）
    @ViewBuilder
    private func playRing(playing: Bool) -> some View {
        if playing {
            TimelineView(.animation(minimumInterval: reduceMotion ? Self.reducedProgressInterval
                                                                  : Self.progressInterval,
                                    paused: Self.progressTicksPerSecond(playing: true, appeared: appeared,
                                                                        inViewport: inViewport,
                                                                        reduceMotion: reduceMotion) == 0)) { _ in
                ring(playing: true, progress: player.previewProgress(for: song.previewURL))
            }
        } else {
            ring(playing: false, progress: 0)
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
    /// 表したもの（`GeometryProxy.bounds(of: .scrollView)`）。スクロールの中に無い（nil）なら出ている扱い。
    /// 1pt でも掛かれば出ている（入ってきた瞬間から進みを動かす）
    nonisolated static func isInViewport(size: CGSize, visibleBounds: CGRect?) -> Bool {
        guard let visible = visibleBounds else { return true }
        return visible.maxY > 0 && visible.minY < size.height
            && visible.maxX > 0 && visible.minX < size.width
    }

    private func ring(playing: Bool, progress: Double) -> some View {
        ZStack {
            Circle()
                .strokeBorder(ProfileSongLine.brass.opacity(playing ? Self.ringTrackOpacity : 1),
                              lineWidth: Self.ringLineWidth)
            if playing {
                // 12時から時計回り（-90°）。2pt の線が輪の内側に収まるよう 1pt 内へ寄せる
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(ProfileSongLine.brass,
                            style: StrokeStyle(lineWidth: Self.progressLineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(Self.progressLineWidth / 2)
            }
            Image(systemName: ProfileSongLine.playSymbol(isPlaying: playing))
                .font(.system(size: Self.playIconSize, weight: .semibold))
                .foregroundStyle(ProfileSongLine.brass)
        }
        .frame(width: Self.ringSide, height: Self.ringSide)
        // 進みは飛び飛びでよい（間隔ごとに描き直すだけ。アニメーションを付けない）
        .animation(nil, value: progress)
    }
}

/// マイページの曲の行の言葉と印（画面を持たない計算・単体テスト用）
enum ProfileSongLine {

    /// デザインシステムの真鍮アクセント（BrandPalette.accent = #C9A66B）。
    /// 黒地のアイコン・合図に使う既定色。独自の金色を増やさない。
    static let brass = WebTheme.accent

    /// ジャケットの URL。**https だけ**（サーバーも https の決まった配信元しか保存しない）。
    /// 空・壊れた値・http は nil。いまはストーリーの曲のステッカー（`SongStickerView`）が使う
    /// （マイページの行は 2026-12-02 にジャケットを外した）
    static func artworkURL(_ song: Photo.Song) -> URL? {
        guard let raw = song.artwork?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host?.isEmpty == false
        else { return nil }
        return url
    }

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

    /// 読み上げ（曲名と歌手名）
    static func accessibilityLabel(_ song: Photo.Song) -> String {
        let name = SongSticker.text(for: song) ?? song.title
        return L("BGM \(name)", "Profile song \(name)")
    }
}
