import SwiftUI

/// 撮影スポットの小さな写真（〜100pt の丸・行の頭）。**縮小版を先に読み、読めなければ一度だけ
/// 元の画像に切り替える**（2026-10-08 のレビュー）。
///
/// Web が索引を先に出して縮小版のファイルが CDN に届く前の間・縮小版の1枚だけ 404 の回に、
/// 小さな丸が空のまま残らないため。元の画像は読める。
///
/// 縮小版の無い行は元の画像だけを読む（二度読みしない）。見た目は中の `RemoteImage` /
/// `DownsampledRemoteImage` のまま（地の色・読み込み中の輪・失敗の記号）。切り替えの決め方は
/// 画面を持たない `SpotThumbFallback`（試験はこちらで見る）
struct SpotThumbImage: View {

    private let source: SpotThumbFallback
    /// 縮めて読むときの見込みの縦横比。未指定でも小さなスポット画像は縮小して読む
    private let assumedRatioLimit: CGFloat?
    /// 敷き方。小さな四角は `.fill`、写真を切らずに見せる大きな札は `.fit`（`SpotWholePhoto`）
    private let contentMode: ContentMode
    /// 写真の縦横比（分かれば読む大きさを合わせる）
    private let aspectRatio: CGFloat?
    /// `.fit` で空いた所の色（`DownsampledRemoteImage.letterbox`）
    private let letterbox: Color?
    @State private var state: SpotThumbFallback

    /// `url` を先に読み、読めなければ `fallbackURL`（無ければ切り替えない）
    init(url: URL, fallbackURL: URL?, assumedRatioLimit: CGFloat? = nil,
         contentMode: ContentMode = .fill, aspectRatio: CGFloat? = nil, letterbox: Color? = nil) {
        let source = SpotThumbFallback(primary: url, fallback: fallbackURL)
        self.source = source
        self.assumedRatioLimit = assumedRatioLimit
        self.contentMode = contentMode
        self.aspectRatio = aspectRatio
        self.letterbox = letterbox
        _state = State(initialValue: source)
    }

    /// スポットの写真から（縮小版 → 元の画像）
    init(image: SpotImage, assumedRatioLimit: CGFloat? = nil, contentMode: ContentMode = .fill,
         aspectRatio: CGFloat? = nil, letterbox: Color? = nil) {
        self.init(url: image.smallURL, fallbackURL: image.smallFallbackURL, assumedRatioLimit: assumedRatioLimit,
                  contentMode: contentMode, aspectRatio: aspectRatio, letterbox: letterbox)
    }

    var body: some View {
        thumbnail(for: state.current)
            // 同じ枠に別のスポットが来たら（一覧の使い回し）最初から
            .onChange(of: source) { _, next in state = next }
    }

    private func thumbnail(for requestedURL: URL) -> some View {
        DownsampledRemoteImage(url: requestedURL, contentMode: contentMode, aspectRatio: aspectRatio,
                               assumedRatioLimit: assumedRatioLimit ?? 2,
                               onSettled: { ok in settled(ok, for: requestedURL) }, letterbox: letterbox)
            .id(requestedURL)
    }

    private func settled(_ ok: Bool, for requestedURL: URL) {
        guard !ok, requestedURL == state.current else { return }
        var next = state
        if next.failed() { state = next }
    }
}

/// 観光スポットの小さな写真の枠に何を出すか（2026-12-27 札 #1099: 行、札、候補で同じ決まりにした）
enum SpotThumbContent: Equatable {
    case photo(SpotImage)
    /// 写真はあるが、詳細（写真の住所）がまだ届いていない。無地の枠で待つ（カメラの印から写真へ替わって見えないように）
    case waiting
    /// 写真の無い観光スポット。カメラの印
    case none

    init(_ spot: OfficialSpot) {
        if let photo = spot.photo {
            self = .photo(photo)
        } else {
            self = spot.hasPhoto ? .waiting : .none
        }
    }
}

/// 上の決まりの中身だけ。大きさ、地、角は呼ぶ側が付ける
struct SpotThumbFace: View {
    let spot: OfficialSpot
    /// 写真の無いときの印
    var symbol = "camera"
    var symbolFont: Font = .system(size: 20)

    var body: some View {
        switch SpotThumbContent(spot) {
        case .photo(let image):
            SpotThumbImage(image: image)
        case .waiting:
            Color.clear
        case .none:
            Image(systemName: symbol)
                .font(symbolFont)
                .foregroundStyle(WebTheme.text3)
        }
    }
}

/// 観光スポットの行と札の写真の四角（角 10・飾り）。`height` が無ければ正方形。中身の決まりは `SpotThumbContent`
struct SpotThumbTile: View {
    let spot: OfficialSpot
    let side: CGFloat
    var height: CGFloat? = nil

    var body: some View {
        SpotThumbFace(spot: spot)
            .frame(width: side, height: height ?? side)
            .background(WebTheme.surface3)
            .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
            .accessibilityHidden(true)
    }
}

/// 小さな写真の読み先の決め方（画面を持たない）。**切り替えは一度だけ**——元の画像も
/// 読めなければそのまま失敗の記号を出す（行き来しない）
struct SpotThumbFallback: Equatable {
    let primary: URL
    /// 先が読めなかったときの読み先。先と同じなら nil（同じものを二度読まない）
    let fallback: URL?
    private(set) var switched = false

    init(primary: URL, fallback: URL?) {
        self.primary = primary
        self.fallback = fallback == primary ? nil : fallback
    }

    init(_ image: SpotImage) {
        self.init(primary: image.smallURL, fallback: image.smallFallbackURL)
    }

    /// いま読む先
    var current: URL { switched ? (fallback ?? primary) : primary }

    /// 読めなかった。**切り替えたら true**（2度目以降・切り替え先の無いときは false）
    mutating func failed() -> Bool {
        guard !switched, fallback != nil else { return false }
        switched = true
        return true
    }
}
