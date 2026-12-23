import SwiftUI

/// マイページの曲の「フル尺」（YouTube・2026-12-16 owner「今のもできるし、フル尺もできる」）。
///
/// - `ProfileSongFullLengthEditor`: プロフィールの編集の曲のメニューから開く。動画のリンクを貼り、
///   フル尺の中の好きな位置を流し始めにする
/// - `ProfileSongFullLengthPlayer`: マイページの曲の行の「フル尺」から開く。選んだ位置から流す
///
/// 30秒の試聴（`previewUrl`・`startSec`）はそのまま。フル尺は足すだけ
struct ProfileSongFullLengthEditor: View {

    let song: Photo.Song
    let onDone: (Photo.Song) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var model = YouTubePlayerModel()
    @State private var videoID: String?
    /// 流し始め（秒・nil は頭から）
    @State private var start: Int?
    /// 貼った文から動画が読めなかった
    @State private var pasteFailed = false
    /// つまみを動かしている間の位置（離したら動画をそこへ動かす）
    @State private var scrub: Double?
    /// プレーヤーの高さ（幅の 16:9・最低 200。測るまでは 200）
    @State private var playerHeight: CGFloat = YouTubePlayerView.minimumSide

    init(song: Photo.Song, onDone: @escaping (Photo.Song) -> Void) {
        self.song = song
        self.onDone = onDone
        _videoID = State(initialValue: song.youtubeId)
        _start = State(initialValue: song.youtubeStart)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: JPSpace.l) {
                    songHeader
                    if let videoID {
                        playerArea(videoID)
                    } else {
                        linkArea
                    }
                }
                .padding(.horizontal, JPSpace.m)
                .padding(.vertical, JPSpace.l)
            }
            if videoID != nil {
                Button {
                    onDone(song.withYouTube(id: videoID, start: start))
                    dismiss()
                } label: {
                    Text(L("保存する", "Save")).jpPillButton(.main(onPhoto: false))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, JPSpace.m)
                .padding(.vertical, JPSpace.s)
                .accessibilityIdentifier("fullLength.done")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WebTheme.background)
        .foregroundStyle(WebTheme.text)
        .webScreen()
        .navigationTitle(L("フル尺を付ける", "Add full song"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(Labels.Common.cancel) { dismiss() }
            }
        }
        // 試聴が鳴っていたら止める（2つの音を重ねない）
        .onAppear { MusicPreviewPlayer.shared.stop() }
    }

    private var songHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(song.title)
                .font(JPFont.bodyEmphasis)
                .lineLimit(2)
            if let artist = song.artist, !artist.isEmpty {
                Text(artist)
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text3)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - リンクを付ける

    private var linkArea: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            Text(L("YouTube で曲の動画を開き、「共有」から「コピー」して、ここに貼ってください。",
                   "Open the song's video in YouTube, tap Share, then Copy, and paste it here."))
                .font(JPFont.body)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let url = YouTubeLink.searchURL(title: song.title, artist: song.artist) {
                Button {
                    openURL(url)
                } label: {
                    HStack(spacing: 4) {
                        Text(L("YouTube でこの曲を探す", "Find this song on YouTube"))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("fullLength.search")
            }
            PasteButton(payloadType: String.self) { strings in
                applyPaste(strings.first ?? "")
            }
            .accessibilityIdentifier("fullLength.paste")
            if pasteFailed {
                Text(L("YouTube のリンクが見つかりませんでした。動画の「共有」から「コピー」したものを貼ってください。",
                       "No YouTube link found. Paste the link you copied from the video's Share menu."))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("fullLength.pasteFailed")
            }
            Text(L("ページでは、YouTube のプレーヤーで選んだ位置から流れます。30秒の試聴はそのまま残ります。",
                   "On your page, the YouTube player starts from the point you choose. The 30-second preview stays as it is."))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func applyPaste(_ text: String) {
        guard let parsed = YouTubeLink.parse(text) else {
            pasteFailed = true
            return
        }
        pasteFailed = false
        videoID = parsed.id
        // リンクに位置が付いていれば（「共有」の「開始位置」）、それを流し始めにする
        start = parsed.start
    }

    // MARK: - 流し始めを選ぶ

    private func playerArea(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            GeometryReader { proxy in
                YouTubePlayerView(videoID: id, start: start, model: model) { openURL($0) }
                    .frame(width: proxy.size.width, height: YouTubePlayerView.height(forWidth: proxy.size.width))
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            }
            .frame(height: playerHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                let height = YouTubePlayerView.height(forWidth: width)
                if height != playerHeight { playerHeight = height }
            }
            .accessibilityIdentifier("fullLength.player")

            if case .failed(let code) = model.phase {
                failure(code: code, id: id)
            } else {
                scrubber
                Button {
                    start = YouTubeLink.clampStart(scrub ?? model.current)
                } label: {
                    Text(L("いまの位置を流し始めにする", "Start from here"))
                        .jpPillButton(.outline)
                }
                .buttonStyle(.plain)
                .disabled(model.duration <= 0)
                .accessibilityIdentifier("fullLength.setStart")
                HStack {
                    Text(L("流し始め", "Starts"))
                        .foregroundStyle(WebTheme.text3)
                    Text(YouTubeLink.startLabel(start))
                        .font(JPFont.footnote.monospacedDigit())
                        .accessibilityIdentifier("fullLength.startLabel")
                    Spacer()
                    if (start ?? 0) > 0 {
                        Button(L("頭からにする", "From the start")) {
                            start = nil
                            model.seek(to: 0)
                        }
                        .foregroundStyle(WebTheme.accent)
                        .buttonStyle(.plain)
                        .frame(minHeight: WebTheme.minTapTarget)
                    }
                }
                .font(JPFont.footnote)
            }

            Button {
                videoID = nil
                start = nil
                model.reset()
            } label: {
                Text(L("別の動画にする", "Use another video"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("fullLength.change")

            if song.youtubeId != nil {
                Button {
                    onDone(song.withYouTube(id: nil, start: nil))
                    dismiss()
                } label: {
                    Text(L("フル尺を外す", "Remove full song"))
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.danger)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("fullLength.remove")
            }
        }
    }

    private var scrubber: some View {
        let total = max(1, model.duration)
        let shown = min(total, scrub ?? model.current)
        return VStack(spacing: 2) {
            Slider(value: Binding(get: { shown }, set: { scrub = $0 }), in: 0...total, onEditingChanged: { editing in
                if !editing, let scrub {
                    model.seek(to: scrub)
                    self.scrub = nil
                }
            })
            .tint(WebTheme.accent)
            .disabled(model.duration <= 0)
            .accessibilityLabel(L("動画の位置", "Position in the video"))
            .accessibilityValue(YouTubeLink.timeLabel(Int(shown)))
            HStack {
                Text(YouTubeLink.timeLabel(Int(shown)))
                Spacer()
                Text(model.duration > 0 ? YouTubeLink.timeLabel(Int(model.duration)) : "—")
            }
            .font(JPFont.caption.monospacedDigit())
            .foregroundStyle(WebTheme.text3)
        }
    }

    private func failure(code: Int, id: String) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(YouTubePlayerModel.failureText(code: code))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            if let url = YouTubeLink.watchURL(id: id, start: start) {
                Button {
                    openURL(url)
                } label: {
                    Text(L("YouTube で開く", "Open in YouTube"))
                        .font(JPFont.footnote.weight(.semibold))
                        .foregroundStyle(WebTheme.accent)
                        .frame(minHeight: WebTheme.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityIdentifier("fullLength.failed")
    }
}

/// マイページの曲の行の「フル尺」から開くプレーヤー。選んだ位置から流す
struct ProfileSongFullLengthPlayer: View {

    let song: Photo.Song
    let videoID: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var model = YouTubePlayerModel()
    @State private var playerHeight: CGFloat = YouTubePlayerView.minimumSide

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(JPFont.bodyEmphasis)
                    .lineLimit(2)
                if let artist = song.artist, !artist.isEmpty {
                    Text(artist)
                        .font(JPFont.footnote)
                        .foregroundStyle(WebTheme.text3)
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            GeometryReader { proxy in
                YouTubePlayerView(videoID: videoID, start: song.youtubeStart, model: model) { openURL($0) }
                    .frame(width: proxy.size.width, height: YouTubePlayerView.height(forWidth: proxy.size.width))
                    .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            }
            .frame(height: playerHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                let height = YouTubePlayerView.height(forWidth: width)
                if height != playerHeight { playerHeight = height }
            }
            .accessibilityIdentifier("fullLength.player")
            if case .failed(let code) = model.phase {
                Text(YouTubePlayerModel.failureText(code: code))
                    .font(JPFont.footnote)
                    .foregroundStyle(WebTheme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let url = YouTubeLink.watchURL(id: videoID, start: song.youtubeStart) {
                Button {
                    openURL(url)
                } label: {
                    HStack(spacing: 3) {
                        Text(L("YouTube で開く", "Open in YouTube"))
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(WebTheme.accent)
                    .frame(minHeight: WebTheme.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(WebTheme.background)
        .foregroundStyle(WebTheme.text)
        .webScreen()
        .navigationTitle(L("フル尺を聴く", "Play full song"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(Labels.Common.close) { dismiss() }
            }
        }
        .onAppear { MusicPreviewPlayer.shared.stop() }
    }
}
