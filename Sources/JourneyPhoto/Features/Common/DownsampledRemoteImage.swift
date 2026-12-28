import SwiftUI
import UIKit
import ImageIO
// Linux では URLSession が別モジュールに居る（iOS では何も起きない）
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 写真を**表示する幅に縮めて**出す（2026-10-03 の品質点検）。
///
/// `RemoteImage`（中身は `AsyncImage`）は元の画像（長い辺 1920px）を**縮めずに展開する**——
/// 1枚あたり約 11MB。旅の一冊はページを `LazyVStack` に並べ、通り過ぎたページの絵も
/// 抱えたままになりやすいので、長い旅を最後までめくると数百 MB 規模になりうる
/// （**実機では測っていない**。見積もりは 1920×1440×4 バイト）。
///
/// ここでは画像の中身を取ってから、ImageIO で**表示に要る画素数まで縮めて**展開する
/// （縮め方は投稿と同じ `ImagePreparer.downsampledImage`——向きを画素に焼く・HDR を SDR に直す）。
/// 取りに行くのは `URLSession.shared`＝`URLCache.shared` で、`AsyncImage` と同じ控えを使う
/// （ログアウトで空にする控えもこれ・`AuthStore.responseCache`）。
///
/// 見た目は `RemoteImage` と同じ（読み込み中は地の灰色の面だけ・失敗の記号・自動で1回だけ読み直す）。
/// 押して読み直す記号は**既定では出さない**——旅の一冊ではページ全体が `NavigationLink` なので、
/// ボタンを置くと押下を奪う（`RemoteImage.allowsManualRetry` の注記と同じ理由）。出してよい所だけ
/// 呼ぶ側が `allowsManualRetry` を true にする（2026-12-21: ホームの写真と発見フィード）
struct DownsampledRemoteImage: View {

    let url: URL?
    var contentMode: ContentMode = .fit
    /// 写真の縦横比（幅 ÷ 高さ）。分かれば渡す——縦長の写真も幅いっぱいに描くので、
    /// 長い辺の画素数を縦横比から決める（`DownsampledImageSize.pixels`）
    var aspectRatio: CGFloat? = nil
    /// 敷き方が `.fill` のとき、枠のどこを残すか（`RemoteImage.alignment` と同じ）
    var alignment: Alignment = .center
    /// 縦横比が分からない写真を `.fill` で敷くとき、**この比（長い辺 ÷ 短い辺）までの形**と
    /// 見込んで読む。nil なら上限で読む（`DownsampledImageSize.pixels(filling:)`）。
    /// 小さな枠（一覧の表紙）で、縦横比を持たない写真を上限の大きさで読まないため
    var assumedRatioLimit: CGFloat? = nil
    /// 読み込みが片付いたときに呼ぶ（出た＝true・出せないと分かった＝false。`RemoteImage.onSettled` と同じ）。
    /// 既定は何もしない
    var onSettled: ((Bool) -> Void)? = nil
    /// 絵が出るときの動き（`RemoteImage` の `AsyncImage` と同じ 0.15 秒の淡い出を、格子で揃えるため）。
    /// 既定は動き無し（今までの呼び出しは変わらない）。控えから出す絵には付けない（戻ったときに瞬かない）
    var appearAnimation: Animation? = nil
    /// 出せないとき・URL の無いときに置く記号（`RemoteImage.placeholderSymbol` と同じ）。人の顔は人の影（`FaceImage`）
    var placeholderSymbol: String = "photo"
    /// 使う控え。既定は写真の控え（`memory`）。人の顔は件数で切る別の控え（`FaceImage.memory`）——
    /// 小さな顔が大きな写真に押し出されない・顔が写真の枠を食わない
    var imageMemory: DecodedImageMemory<UIImage> = DownsampledRemoteImage.memory
    /// 出せないときに、記号の代わりに置く頭文字（人の顔・`FaceImage`）。nil なら記号
    var placeholderInitial: String? = nil
    /// サーバーに「無い」（404）と言われた URL の覚え。渡せば、覚えている URL は取りに行かずにすぐ出せないと決め、
    /// 404 では自動の読み直しを待たない。人の顔だけ（`FaceImage.missing`）
    var missingMemory: MissingImageMemory? = nil
    /// 自動の1回のあと、**押して読み直せる**記号を出すか（`RemoteImage.allowsManualRetry` と同じ・既定は出さない）。
    /// 2026-12-21 判断: ホームと発見フィードの写真が、読めないと記号のまま戻せなかった
    var allowsManualRetry = false
    /// 絵が出たあと、絵の外の余白（`.fit` で敷いたときの左右や上下）を塗る色（`RemoteImage.letterbox` と同じ）。**既定は無し**
    var letterbox: Color? = nil

    /// 縮めて展開した絵の控え（2026-10-28 判断・マイページの送りの重さ）。`@State` の絵は格子のマスが
    /// 画面の外へ出ると捨てられ、戻るたびに取り直し・展開し直していた。URL ごとに1枚、いちばん大きく
    /// 読めた絵を持つ（展開後の大きさで上限 `DecodedImageMemory.defaultCostLimit`・足りなければ古いものから捨てる）
    static let memory = DecodedImageMemory<UIImage>()

    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    /// State が別の URL に再利用されても、前の写真を表示しないための識別子。
    @State private var imageURL: URL?
    /// いま出している絵を読んだときの画素数（長い辺）。これ以上で読めていれば読み直さない
    @State private var loadedPixels = 0
    @State private var failed = false
    /// 敷く枠の大きさ（読む画素数を決めるため）。0 の間は読まない
    @State private var size: CGSize = .zero
    /// 自動で読み直した回数（上限は `RemoteImageRetry.automaticLimit`）
    @State private var automaticRetries = 0
    /// 押して読み直した回数（上限は `RemoteImageRetry.manualLimit`）
    @State private var manualRetries = 0

    var body: some View {
        ZStack {
            WebTheme.surface
            // 控えに在れば、取りに行く前から出す（格子へ戻ったときに灰色の面から出直さない）
            if let image = (imageURL == url ? image : nil) ?? url.flatMap({ imageMemory.entry(for: $0, atLeast: neededPixels ?? DownsampledImageSize.maximum)?.image }) {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                    .background(letterbox ?? Color.clear)
            } else if DownsampledImagePhase.of(hasImage: false, failed: failed || knownMissing, hasURL: url != nil) == .failed {
                // URL の無い写真も記号（読み込み中のままにしない・前の `RemoteImage` と同じ）
                if let placeholderInitial {
                    FaceInitialMark(initial: placeholderInitial)
                } else if Self.offersManualRetry(allowed: allowsManualRetry, manualDone: manualRetries,
                                                 settlesAtOnce: Self.settlesAtOnce(url, missingMemory: missingMemory)) {
                    ImageRetryButton(symbol: placeholderSymbol) {
                        manualRetries += 1
                        failed = false
                    }
                } else {
                    Image(systemName: placeholderSymbol)
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
            }
            // 読み込み中は地の灰色の面だけ（骨組みと同じ色）。2026-12-23 判断（デザインの見直し・札 #1055）: 回る輪をやめた
        }
        .clipped()
        // 枠を測る（読む画素数を決めるため）。0 の間は読まない
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { size = g.size }
                    .onChange(of: g.size) { _, newSize in size = newSize }
            }
        }
        .task(id: LoadKey(url: url, pixels: neededPixels, attempt: automaticRetries, manual: manualRetries)) {
            // 読み込み中の数（AI に頼むの UI テストのときだけ数える・回 1644 の調べ）
            AskCarouselStats.shared.imageStarted()
            defer { AskCarouselStats.shared.imageEnded() }
            await load()
        }
        // 別の写真に替わったら数え直す（前の写真の失敗で、次の写真の読み直しを使い切らない）
        .onChange(of: url) { _, _ in
            image = nil
            imageURL = nil
            loadedPixels = 0
            failed = false
            automaticRetries = 0
            manualRetries = 0
        }
    }

    /// 失敗の段に「押して読み直す」を置くか。読みに行く先が無い・「無い」と分かっている URL には置かない
    /// （読み直しても出ない）。押せる回数は `RemoteImage` と同じ（`RemoteImageRetry.manualLimit`）
    nonisolated static func offersManualRetry(allowed: Bool, manualDone: Int, settlesAtOnce: Bool) -> Bool {
        RemoteImageRetry.step(automaticDone: RemoteImageRetry.automaticLimit, manualDone: manualDone,
                              allowsManualRetry: allowed && !settlesAtOnce) == .offerTap
    }

    /// 前に「無い」と言われた URL（取りに行く前から出せないと決める・`missingMemory`）
    private var knownMissing: Bool {
        guard let url, let missingMemory else { return false }
        return missingMemory.contains(url)
    }

    /// いまの枠で要る長い辺の画素数（敷き方で決め方が違う）
    private var neededPixels: Int? {
        switch contentMode {
        case .fill:
            return DownsampledImageSize.pixels(filling: size, scale: displayScale, aspectRatio: aspectRatio,
                                               assumedRatioLimit: assumedRatioLimit)
        default:
            return DownsampledImageSize.pixels(width: size.width, scale: displayScale, aspectRatio: aspectRatio)
        }
    }

    /// 読みに行かずに、すぐ出せないと決めるか（2026-11-28 判断・確かめ役の指摘）。URL が無いときと、
    /// App Store の見本（`StoreDemo`）の間に見本の置き場でない URL のとき。前の `RemoteImage` は見本で読めない顔に
    /// すぐ人の影を出していたが、ここでは取りに行って断られ、自動の読み直しを待つ間（約 1.2 秒）読み込み中のままだった
    /// `demo` は試験から見本かどうかを渡す口（nil ならいまの起動が見本か）
    static func failsAtOnce(_ url: URL?, demo: Bool? = nil) -> Bool {
        guard let url else { return true }
        guard let demo else { return !StoreDemo.allowsImage(url) }
        return !StoreDemo.allowsImage(url, demo: demo)
    }

    /// 取りに行かずに、すぐ出せないと決めるか（読み込みの頭・`load`）: URL が無い・見本で読めない（`failsAtOnce`）・
    /// サーバーに「無い」と言われて覚えている（`missingMemory`・60秒まで）
    static func settlesAtOnce(_ url: URL?, missingMemory: MissingImageMemory?, demo: Bool? = nil) -> Bool {
        guard let url else { return true }
        if failsAtOnce(url, demo: demo) { return true }
        return missingMemory?.contains(url) == true
    }

    private struct LoadKey: Equatable {
        let url: URL?
        let pixels: Int?
        let attempt: Int
        let manual: Int
    }

    private func load() async {
        // URL の無い写真は読みに行かず、出せないと決める（読み込み中のままにしない・2026-10-28 確かめ役の指摘）。
        // App Store の見本の間に見本の置き場でない URL も同じ（読み直しの 1.2 秒を待たずに記号を出す・`failsAtOnce`）
        guard let url, !Self.settlesAtOnce(url, missingMemory: missingMemory) else {
            if !failed {
                failed = true
                onSettled?(false)
            }
            return
        }
        guard let pixels = neededPixels else { return }
        // 同じ大きさ以上で読めていれば読み直さない（幅が少し縮んだだけの回）
        if imageURL == url, image != nil, loadedPixels >= pixels { return }
        // 控えに足りる大きさで在れば、取りに行かず展開もしない
        if let cached = imageMemory.entry(for: url, atLeast: pixels) {
            image = cached.image
            imageURL = url
            loadedPixels = cached.pixels
            failed = false
            onSettled?(true)
            return
        }
        do {
            // 同じURLの通信と同じ解像度のデコードはセル間で共有する。
            let data = try await GridImageInFlight.shared.data(for: url)
            let decoded = await GridImageDecodeInFlight.shared.image(data: data, for: url, pixels: pixels)
            guard !Task.isCancelled else { return }
            guard let decoded else { throw URLError(.cannotDecodeContentData) }
            imageMemory.store(decoded.image, pixels: pixels, for: url, cost: decoded.cost)
            withAnimation(appearAnimation) {
                image = decoded.image
                imageURL = url
            }
            loadedPixels = pixels
            failed = false
            onSettled?(true)
        } catch {
            // 取り消し（スクロールで外れた・別の写真に替わった）は失敗にしない
            guard !Task.isCancelled else { return }
            // 期限の切れた署名つき URL なら、一覧を取り直す合図を出す（読み直しても 403 のまま。
            // 2026-10-18・札 #294。署名の無い URL・期限内の失敗では何もしない）
            SignedImageExpiry.report(url)
            // 「無い」と言われた（顔写真を入れていない人）。読み直しても無いので、待たずに出せないと決めて覚える
            if let missingMemory, (error as? ImageHTTPStatusError)?.isNotFound == true {
                missingMemory.insert(url)
                failed = true
                onSettled?(false)
                return
            }
            if case .retryAutomatically(let seconds) = RemoteImageRetry.step(automaticDone: automaticRetries,
                                                                               manualDone: 0) {
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled else { return }
                automaticRetries += 1
            } else if image == nil {
                failed = true
                onSettled?(false)
            }
        }
    }
}

/// 読めなかった写真の「もう一度」（`RemoteImage` と `DownsampledRemoteImage` で同じ物を使う）。
/// 2026-12-23 判断（デザインの見直し・札 #1055）: 入る枠では字で「もう一度」を出す。字の入らない小さな枠では、
/// 写真の記号に小さな読み直しの印だけ（押せる幅は 44pt まで。枠に収めて隣を奪わない）
struct ImageRetryButton: View {
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ViewThatFits {
                withWords.viewTypeBoundary()
                symbolOnly
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("画像を読み込めませんでした。もう一度", "Image failed to load. Try again"))
        .accessibilityAddTraits(.isButton)
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = ImageRetryButton
        typealias D = ViewTypeDepth
        return [
            ("ImageRetryButton.body", V.Body.self),
            ("ImageRetryButton.withWords", D.type { (v: V) in v.withWords }),
        ]
    }

    private var withWords: some View {
        VStack(spacing: JPSpace.xs) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(.tertiary)
            Label(Labels.Common.retry, systemImage: "arrow.clockwise")
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.foreground)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(JPSpace.xs)
        .frame(minWidth: WebTheme.minTapTarget, minHeight: WebTheme.minTapTarget)
        .contentShape(Rectangle())
    }

    private var symbolOnly: some View {
        Image(systemName: symbol)
            .font(.title2)
            .foregroundStyle(.tertiary)
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .offset(x: 7, y: 4)
            }
            .frame(maxWidth: WebTheme.minTapTarget, maxHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
    }
}

/// 絵の段のどれを出すか（画面を持たない計算・2026-10-28）。**URL が無ければ写真の記号**
/// ——読みに行く先が無いのに読み込み中のままにしない（前の `RemoteImage` は記号を出していた）
enum DownsampledImagePhase: Equatable {
    case image
    case failed
    case loading

    static func of(hasImage: Bool, failed: Bool, hasURL: Bool) -> DownsampledImagePhase {
        if hasImage { return .image }
        if failed || !hasURL { return .failed }
        return .loading
    }
}

/// 画像の取り寄せで、サーバーが 2xx 以外を返した（`GridImageInFlight`）。
/// 「無い」（404）だけを見分けたい所（人の顔・`MissingImageMemory`）のために番号を持つ
struct ImageHTTPStatusError: Error, Equatable {
    let statusCode: Int
    var isNotFound: Bool { statusCode == 404 }
}

/// サーバーに「無い」（404）と言われた画像の URL を、**少しの間だけ**覚える（2026-12-01 判断）。
///
/// 人の顔は `profiles/<uid>` の決まった URL で取りに行くので、顔写真を入れていない人は毎回 404 になる。
/// 覚えないと、一覧で顔が画面に出るたびに取りに行き、空の丸のあとに頭文字が出る（`FaceImage`）。
///
/// 2026-12-01 確かめ役の指摘で決まりを2つ足した:
/// - **覚えるのは `lifetime`（60秒）まで。** 過ぎたら取りに行き直す。CDN は 404 を約10秒覚えるので、相手が顔写真を
///   入れた直後にもう一度「無い」を覚え直すことがある。期限が無いと、アプリを開き直すまで頭文字のまま残る
/// - **自分の顔は覚えない**（`exempt(path:)`）。初めて顔写真を入れた直後に、自分の顔が頭文字のまま残らないように
///
/// 本人がこの端末で替えたときは `FaceImage.forget` が消す。ログアウトと「控えを空にする」で空にする
final class MissingImageMemory: @unchecked Sendable {
    private var urls: [String: Date] = [:]
    private var exemptPath: String?
    private let lock = NSLock()
    /// 覚える数の上限。超えたら全部忘れる（取りに行き直すだけ）
    let countLimit: Int
    /// 覚えておく秒数
    let lifetime: TimeInterval
    /// いまの時刻（試験から時計を進める口）
    private let now: () -> Date

    nonisolated static let defaultLifetime: TimeInterval = 60

    init(countLimit: Int = 2000, lifetime: TimeInterval = MissingImageMemory.defaultLifetime,
         now: @escaping () -> Date = Date.init) {
        self.countLimit = countLimit
        self.lifetime = lifetime
        self.now = now
    }

    func contains(_ url: URL) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let key = url.absoluteString
        guard let since = urls[key] else { return false }
        if now().timeIntervalSince(since) < lifetime { return true }
        urls[key] = nil
        return false
    }

    func insert(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        if let exemptPath, url.path.hasSuffix(exemptPath) { return }
        if urls.count >= countLimit { urls.removeAll() }
        urls[url.absoluteString] = now()
    }

    func remove(_ url: URL) {
        lock.lock(); defer { lock.unlock() }
        urls[url.absoluteString] = nil
    }

    func removeAll() {
        lock.lock(); defer { lock.unlock() }
        urls.removeAll()
    }

    /// この道で終わる（`URL.path`。`?v=` の有無を問わない）画像は「無い」を覚えない。nil で外す。
    /// 替えたときに、その道の覚えも消す
    func exempt(path: String?) {
        lock.lock(); defer { lock.unlock() }
        exemptPath = path
        guard let path else { return }
        urls = urls.filter { URL(string: $0.key)?.path.hasSuffix(path) != true }
    }
}

/// 縮めて展開した絵の控え（画面を持たない計算・2026-10-28 判断）。
///
/// URL ごとに**いちばん大きく読めた1枚**を持つ。小さな枠で読んだ絵を、大きな枠の求めに返さない
/// （`entry(for:atLeast:)`）。中身は `NSCache`——展開後の大きさ（縦 × 横 × 4 バイト）で上限を見て、
/// メモリが足りなくなれば OS が捨てる。`URLCache` とは別の控えなので、**ログアウト（`AuthStore.settleSignedOut`）と
/// 設定の「控えを空にする」で一緒に空にする**（`removeAll`）
final class DecodedImageMemory<Image> {

    /// 既定の上限（展開後の大きさ）。格子のマス（約 1024px 四方・4MB）で 20 枚ほど。
    /// **実機のメモリで確かめていない**（見積もりだけ・2026-10-28）
    static var defaultCostLimit: Int { 80 * 1024 * 1024 }

    private final class Entry {
        let image: Image
        let pixels: Int
        /// 展開後の大きさ（byte）。UI テストのときだけ、控えに在る合計を `PerfTimeline` の `img.decodedKB` に数える
        /// （OS が捨てたら `deinit` で引く・2026-11-14 札 #594 の下調べ。無効なら何もしない）
        let cost: Int
        init(image: Image, pixels: Int, cost: Int = 0) {
            self.image = image
            self.pixels = pixels
            self.cost = cost
            PerfTimeline.shared.gauge("img.decodedKB", add: cost / 1024)
            PerfTimeline.shared.gauge("img.decodedCount", add: 1)
        }
        deinit {
            PerfTimeline.shared.gauge("img.decodedKB", add: -(cost / 1024))
            PerfTimeline.shared.gauge("img.decodedCount", add: -1)
        }
    }

    private let cache = NSCache<NSString, Entry>()

    /// `countLimit` は持つ枚数の上限（0 は件数で切らない・`NSCache` と同じ）
    init(costLimit: Int = DecodedImageMemory.defaultCostLimit, countLimit: Int = 0) {
        cache.totalCostLimit = costLimit
        cache.countLimit = countLimit
    }

    /// その URL の控え。`atLeast` を渡せば、その画素数（長い辺）以上で読めたものだけ
    func entry(for url: URL, atLeast pixels: Int = 0) -> (image: Image, pixels: Int)? {
        guard let entry = cache.object(forKey: url.absoluteString as NSString), entry.pixels >= pixels else { return nil }
        return (entry.image, entry.pixels)
    }

    /// 控える。**今の控えより小さければ置き換えない**
    func store(_ image: Image, pixels: Int, for url: URL, cost: Int) {
        let key = url.absoluteString as NSString
        if let current = cache.object(forKey: key), current.pixels >= pixels { return }
        cache.setObject(Entry(image: image, pixels: pixels, cost: max(0, cost)), forKey: key, cost: max(0, cost))
    }

    func removeAll() { cache.removeAllObjects() }

    /// その URL の控えを捨てる（投稿の前のプレビューの一時ファイル・閉じたら捨てる・札 #409）
    func remove(_ url: URL) { cache.removeObject(forKey: url.absoluteString as NSString) }
}

/// 縮めて読む画素数（画面を持たない計算）。
enum DownsampledImageSize {
    /// 刻み。**幅が少し変わるたびに読み直さない**ように、この単位で切り上げる
    static let step = 256
    /// 下限（小さな枠でも、ぼやけない程度）
    static let minimum = 256
    /// 上限。元の画像（長い辺 1920px）より大きく読む意味は無い
    static let maximum = 2048

    /// **長い辺**の画素数（ImageIO の `ThumbnailMaxPixelSize` が長い辺で縮めるから）。
    /// 表示する幅 × 画面の倍率から長い辺を出し、`step` で切り上げ、`minimum`〜`maximum` に収める。
    /// **幅がまだ分からない（0 以下）なら nil**——測れるまで読まない
    ///
    /// 🔴 **縦長の写真も幅いっぱいに描く**（旅の一冊のページ）。長い辺＝高さなので、幅の画素だけを
    /// 長い辺に渡すと幅が足りずにぼやける（幅 1,170px が要るのに 960px で読む）。縦横比
    /// （幅 ÷ 高さ）が分かれば、長い辺 = 幅の画素 ÷ 縦横比。分からなければ幅をそのまま長い辺にする
    static func pixels(width: CGFloat, scale: CGFloat, aspectRatio: CGFloat? = nil) -> Int? {
        guard width > 0, scale > 0 else { return nil }
        var longSide = width * scale
        if let aspectRatio, aspectRatio > 0, aspectRatio < 1 { longSide /= aspectRatio }
        let needed = Int(longSide.rounded(.up))
        let stepped = ((needed + step - 1) / step) * step
        return min(maximum, max(minimum, stepped))
    }

    /// 枠いっぱいに**敷き詰める**（`.fill`）ときの長い辺の画素数（撮影地の代表写真の並び）。
    ///
    /// 敷き詰めると、写真は枠の幅と高さの**両方を覆う**まで広がる。枠より横長の写真は
    /// 高さに合わせて広がり、幅は枠からはみ出す——幅の画素だけで読むとぼやける。
    /// 縦横比（幅 ÷ 高さ）が分かれば、広がった後の写真の長い辺を出す。
    /// **縦横比が分からなければ上限で読む**（どの形でもぼやけない。縮める得は無くなる）。
    /// ただし `assumedRatioLimit`（長い辺 ÷ 短い辺）を渡されたら、**その比までの横長・縦長の
    /// どちらでも足りる**大きさで読む（一覧の小さな表紙・台帳の写真は縦横比を持たない）。
    /// 枠の幅か高さがまだ分からない（0 以下）なら nil
    static func pixels(filling box: CGSize, scale: CGFloat, aspectRatio: CGFloat? = nil,
                       assumedRatioLimit: CGFloat? = nil) -> Int? {
        guard box.width > 0, box.height > 0, scale > 0 else { return nil }
        guard let ratio = aspectRatio, ratio > 0 else {
            guard let limit = assumedRatioLimit, limit >= 1 else { return maximum }
            // いちばん横長（limit:1）といちばん縦長（1:limit）の、要る方の大きい方
            let wide = pixels(filling: box, scale: scale, aspectRatio: limit) ?? maximum
            let tall = pixels(filling: box, scale: scale, aspectRatio: 1 / limit) ?? maximum
            return max(wide, tall)
        }
        // 写真が枠を覆うまで広げたときの大きさ（pt）
        let boxRatio = box.width / box.height
        let shown = ratio >= boxRatio
            ? CGSize(width: box.height * ratio, height: box.height)
            : CGSize(width: box.width, height: box.width / ratio)
        let needed = Int((max(shown.width, shown.height) * scale).rounded(.up))
        let stepped = ((needed + step - 1) / step) * step
        return min(maximum, max(minimum, stepped))
    }
}


/// 一覧・旅の本の縮小画像に限定した通信中リクエストの共有。
/// URLCacheは完了済み応答のキャッシュであり、通信中の同時要求を統合する保証はない。
/// 完了後は必ず破棄し、永続的な画像データキャッシュを増やさない。
/// セル単位のキャンセルで他セルの通信を止めない（結果の反映は各セル側でキャンセル判定）。
/// 試験から見本の見張り（`StoreDemo.allowsImage`）を確かめられるように internal（2026-11-23・札 #604）
actor GridImageInFlight {
    static let shared = GridImageInFlight()

    private struct Entry {
        let id: UUID
        let task: Task<Data, Error>
    }
    private var requests: [URL: Entry] = [:]

    func data(for url: URL) async throws -> Data {
        // App Store の見本（`StoreDemo`・札 #604）の間は、見本の置き場でない画像を読まない（本番の他人の写真を1枚も出さない）
        guard StoreDemo.allowsImage(url) else { throw URLError(.badURL) }
        if let running = requests[url] {
            return try await running.task.value
        }
        let id = UUID()
        let task = Task.detached(priority: .userInitiated) {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw ImageHTTPStatusError(statusCode: http.statusCode)
            }
            return data
        }
        requests[url] = Entry(id: id, task: task)
        // 失敗時にも必ず除去し、次回の自動リトライを妨げない。
        defer {
            if requests[url]?.id == id { requests[url] = nil }
        }
        return try await task.value
    }
}


/// 通信の共有とは別に、同じ画像の縮小デコード中タスクを共有する。
/// 完了後はタスクを保持しない。完成した画像の保持・破棄は既存の NSCache が担当。
/// セルのキャンセルが別セルの画像展開を止めないよう detached task を使う。
private actor GridImageDecodeInFlight {
    static let shared = GridImageDecodeInFlight()

    // UIImage はデコード後に変更しない。actor 境界を越える値を明示的に包む。
    struct Decoded: @unchecked Sendable {
        let image: UIImage
        let cost: Int
    }

    private struct Key: Hashable {
        let url: URL
        let pixels: Int
    }

    private var tasks: [Key: Task<Decoded?, Never>] = [:]

    func image(data: Data, for url: URL, pixels: Int) async -> Decoded? {
        let key = Key(url: url, pixels: pixels)
        if let existing = tasks[key] { return await existing.value }

        let task = Task.detached(priority: .userInitiated) { () -> Decoded? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = ImagePreparer.downsampledImage(source: source, maxPixelSize: pixels) else {
                return nil
            }
            return Decoded(image: UIImage(cgImage: cgImage), cost: cgImage.width * cgImage.height * 4)
        }
        tasks[key] = task
        let result = await task.value
        tasks[key] = nil
        return result
    }
}

extension DownsampledRemoteImage {
    /// 縮めて展開した絵を、**格子の控え（`memory`）に入れずに**返す（札 #714・2026-12-08 写真集の棚の表紙と背の絵の元）。
    /// 通信と展開の共有は格子と同じ。大きな表紙で格子の絵を追い出さないため、持つのは呼んだ側の上限つきの控えだけ。読めなければ nil
    static func unkeptImage(_ url: URL, pixels: Int) async -> UIImage? {
        guard let data = try? await GridImageInFlight.shared.data(for: url) else { return nil }
        return await GridImageDecodeInFlight.shared.image(data: data, for: url, pixels: pixels)?.image
    }

    /// 元の写真より先に見せる小さい写真（`SmallPhotoLayer`）が控えに無いとき（`SmallPhoto.find`）に、小さい版の大きさで読んで控える
    /// （詳細から大きく見る画面を開いたときに、もう一度読まない）。読めなければ nil
    static func smallImage(_ url: URL) async -> UIImage? {
        guard let data = try? await GridImageInFlight.shared.data(for: url),
              let decoded = await GridImageDecodeInFlight.shared.image(data: data, for: url, pixels: SmallPhoto.pixels),
              !Task.isCancelled else { return nil }
        memory.store(decoded.image, pixels: SmallPhoto.pixels, for: url, cost: decoded.cost)
        return decoded.image
    }

    /// 縮めて展開した絵の控えを全部空にする（写真と人の顔。顔の「無い」の覚えも。旅の本棚の絵 `BookCoverCache` も）。ログアウト（`AuthStore.settleSignedOut`）と設定の「控えを空にする」
    static func removeAllMemory() {
        memory.removeAll()
        // 旅の本棚の背の細い絵と開く表紙も（前の人の写真をメモリに残さない・2026-12-09）
        BookCoverCache.removeAll()
        FaceImage.memory.removeAll()
        FaceImage.missing.removeAll()
    }
}
