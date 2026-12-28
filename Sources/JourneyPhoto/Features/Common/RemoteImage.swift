import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 写真を出す。読み込み中と失敗をはっきり分ける。
///
/// **失敗を「ただの空白」にしない。** Web 側は水和のあとサムネイルが消える
/// 不具合を踏んでいて（CLAUDE.md の `24f9df2c`）、無言で消えると
/// 「そういう写真」に見えてしまい原因に気づけない。
struct RemoteImage: View {

    let url: URL?
    var contentMode: ContentMode = .fill
    /// 枠からはみ出したぶんを、どちら側に残すか。
    ///
    /// **切り抜きの中心は写真ごとに違う**（`Photo.focalPoint`。owner が
    /// Web で掴んで動かせる）。既定の中央のままだと、動かした写真が
    /// アプリでだけ別の切り抜きで出る。
    var alignment: Alignment = .center
    /// 読み込みが片付いたときに呼ぶ（出た＝true・出せないと分かった＝false）。
    /// ストーリーが「絵が出る前から秒数を減らす」のを防ぐためのもの。
    /// 既定は何もしない（他の呼び出しは変わらない）
    var onSettled: ((Bool) -> Void)? = nil
    /// 絵が敷かれた大きさ（縦横比のまま `contentMode` で敷いたもの）。**絵の縦横比を知る口**
    /// ——ストーリーの上にデータで置いた文字は絵の矩形に対する割合で置く（`StoryTextLayer`）。
    /// 既定は何もしない
    var onLayout: ((CGSize) -> Void)? = nil
    /// 出せないときに置く記号。
    ///
    /// **人のアイコンに「壊れた写真」の記号を出さない。** アバターを
    /// 設定していない人は珍しくないのに、丸の中に写真の記号が出て
    /// 「読み込みに失敗した」ように見えていた（実機の絵・run 40）。
    /// 人を指す場所では人型を置く——顔は `FaceImage` を使う（印は `personSymbol` の1つ）。
    var placeholderSymbol: String = "photo"
    /// 顔写真の無い人のうち、**名前の頭文字を出せない人**（名前を知らない・退会した）の印（人の影）。
    /// 顔を出す所はすべて `FaceImage` を通す（名前が分かれば頭文字・2026-12-01）。
    ///
    /// 2026-11-13 判断（デザインの点検「顔写真の無い人の印が画面で違う」）: 人のページ・マイページ・お知らせ・
    /// フォロー一覧は既定の「写真」の印（風景）、DM は `person.fill`、ストーリー・写真の詳細などは
    /// `person.crop.circle.fill`（丸の中に丸の人）と3通りに割れていた。丸く切り抜く顔の中に丸の印を置くと
    /// 二重の丸になるので、DM の人の影 `person.fill` にそろえる
    nonisolated static let personSymbol = "person.fill"
    /// 自動の1回のあと、**押して読み直せる**記号を出すか。**既定は出さない。**
    ///
    /// 🔴 ボタンは周りの操作を奪う——ストーリーでは左右送りの押下を、一覧・旅の本では
    /// `NavigationLink` を取ってしまう（2026-10-02 のレビュー）。周りに押す操作が無い所だけで
    /// 呼ぶ側が true にする
    var allowsManualRetry = false
    /// 元の写真を読み終えるまで先に見せる小さい写真（`SmallPhoto`・2026-12-27）。**既定は無し**（灰色の面から）。
    /// 元の写真が出終わったら外す。読めなかったときは、記号に替えずこの写真を残す
    var smallPhoto: SmallPhoto? = nil
    /// 絵が出たあと、絵の外の余白（`.fit` で敷いたときの左右や上下）を塗る色。**既定は無し**（読み込み中と同じ灰色の面のまま）
    var letterbox: Color? = nil
    /// 絵そのものの角の丸み（`.fit` で枠より小さく敷いた絵・会話の写真）。**既定は無し**（枠の側で丸める）
    var photoRadius: CGFloat? = nil

    /// 読み直した回数。**`AsyncImage` の `.id` に使う**——替えると作り直されて、もう一度読む
    @State private var attempt = 0
    /// 自動で読み直した回数・押して読み直した回数（上限は `RemoteImageRetry`）
    @State private var automaticRetries = 0
    @State private var manualRetries = 0
    /// 元の写真を出し終えた URL（小さい写真をもう敷かない）
    @State private var finishedURL: URL?
    /// いま見えている小さい写真の URL（読めなかったときに記号を出さない）
    @State private var shownSmallURL: URL?

    var body: some View {
        ZStack {
            WebTheme.surface
            // App Store の見本（`StoreDemo`・札 #604）の見本の画像は、通信せずに同梱の写真から描く
            // （`AsyncImage` は見本の答え手を通らない・`StoreDemo.localImageData` の注記・Mac run 1736）
            if let local = StoreDemoImages.image(for: url) {
                loaded(Image(uiImage: local)).viewTypeBoundary()
            // 見本の間は、見本の置き場でない画像を読まない（URL の無い写真と同じ姿）
            } else if let url = StoreDemo.allowsImage(url) ? url : nil {
                smallPhotoLayer(original: url)
                AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.15))) { phase in
                    switch phase {
                    case .success(let image):
                        loaded(image).viewTypeBoundary()
                    case .failure:
                        failure(RemoteImageRetry.step(automaticDone: automaticRetries, manualDone: manualRetries,
                                              allowsManualRetry: allowsManualRetry))
                            .viewTypeBoundary()
                            // **期限の切れた署名つき URL なら、一覧を取り直す合図を出す**（2026-10-18・札 #294）。
                            // 同じ URL を読み直しても 403 のままなので、新しい URL をもらうしかない。
                            // 署名の無い URL・期限内の失敗では何もしない（`SignedImageExpiry`）
                            .onAppear { SignedImageExpiry.report(url) }
                    case .empty:
                        // 読み込み中は地の灰色の面だけ（回る輪は出さない・2026-12-23 判断・札 #1055）。小さい写真があれば下に見えている
                        Color.clear
                            // 読み直しに戻ったら、小さい写真をまた敷く
                            .onAppear { if finishedURL == url { finishedURL = nil } }
                    @unknown default:
                        placeholder
                    }
                }
                .id(attempt)
            } else {
                placeholder
            }
        }
        .clipped()
        // 別の写真に替わったら数え直す（前の写真の失敗で、次の写真の読み直しを使い切らない）
        .onChange(of: url) { _, _ in
            attempt = 0
            automaticRetries = 0
            manualRetries = 0
        }
    }

    /// 元の写真が出終わるまで下に敷く小さい写真（渡されていなければ何も置かない）
    @ViewBuilder
    private func smallPhotoLayer(original: URL) -> some View {
        if let smallPhoto, SmallPhoto.isLaid(smallPhoto, original: original, finished: finishedURL) {
            layer(for: smallPhoto)
                .id(smallPhoto.url)
        }
    }

    /// 敷き方と測る口は元の写真と同じものを渡す（試験から渡した物を確かめられるように internal）
    func layer(for small: SmallPhoto) -> SmallPhotoLayer {
        SmallPhotoLayer(small: small, contentMode: contentMode, alignment: alignment, attempt: attempt,
                        onLayout: onLayout, onShown: { shownSmallURL = small.url })
    }

    /// 縦横比のまま敷いた絵（`photoRadius` があれば絵の角を丸める）
    @ViewBuilder
    private func fitted(_ image: Image) -> some View {
        if let photoRadius {
            image.resizable().aspectRatio(contentMode: contentMode)
                .clipShape(RoundedRectangle(cornerRadius: photoRadius))
        } else {
            image.resizable().aspectRatio(contentMode: contentMode)
        }
    }

    /// 読めた絵を敷く。**寄せるのは写真だけ。** `ZStack` ごと寄せると、
    /// 失敗の記号まで隅に寄って、44〜56pt の枠では切れて見えなくなる
    private func loaded(_ image: Image) -> some View {
        fitted(image)
            .background {
                if let onLayout { ImageLayoutReader(onLayout: onLayout) }
                // 淡い出が終わったら、下の小さい写真を外す（メモリに2枚残さない）
                if smallPhoto != nil {
                    Color.clear.task(id: url) {
                        try? await Task.sleep(nanoseconds: UInt64(SmallPhoto.removalDelay * 1_000_000_000))
                        guard !Task.isCancelled else { return }
                        finishedURL = url
                        shownSmallURL = nil
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .background(letterbox ?? Color.clear)
            .onAppear { onSettled?(true) }
    }

    /// 読めなかったときの段。**一度だけ自動で読み直し、それでも駄目なら押して読み直せる**
    /// （2026-10-02）。圏外の一瞬・スクロールで取り消された読み込みで、記号のまま残っていた
    @ViewBuilder
    private func failure(_ step: RemoteImageRetry.Step) -> some View {
        switch step {
        case .retryAutomatically(let seconds):
            // まだ諦めていない。**読み込み中に見せる**（`onSettled` もまだ呼ばない——
            // ストーリーは読み直しの結果を待つ）
            Color.clear
                .task {
                    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                    guard !Task.isCancelled else { return }
                    automaticRetries += 1
                    attempt += 1
                }
        case .offerTap, .giveUp:
            Group {
                if !showsFailureMark {
                    // 小さい写真を残す（写真の上に記号や「もう一度」を重ねない）
                    Color.clear
                } else if step == .offerTap {
                    ImageRetryButton(symbol: placeholderSymbol) {
                        manualRetries += 1
                        attempt += 1
                    }
                } else {
                    placeholder
                }
            }
            .onAppear { onSettled?(false) }
        }
    }

    private var showsFailureMark: Bool { SmallPhoto.showsFailureMark(smallPhoto, shown: shownSmallURL) }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = RemoteImage
        typealias D = ViewTypeDepth
        return [
            ("RemoteImage.body", V.Body.self),
            ("RemoteImage.loaded", D.type { (v: V, i: Image) in v.loaded(i) }),
            ("RemoteImage.failure", D.type { (v: V, s: RemoteImageRetry.Step) in v.failure(s) }),
        ]
    }

    private var placeholder: some View {
        Image(systemName: placeholderSymbol)
            .font(.title2)
            .foregroundStyle(.tertiary)
            // 飾り。読み上げの邪魔をしない
            .accessibilityHidden(true)
    }
}

/// **人の顔**（アイコン）。顔写真が無い・読めない人は**名前の頭文字**（`FaceInitial`）、名前を知らない人と
/// 退会した人（`url` も名前も渡さない）は人の影（`RemoteImage.personSymbol`）。
///
/// 2026-12-01 判断（owner「推奨でお願い」・案の頁の案A）: 頭文字を出すのは、**写真を出せないと決まったときだけ**。
/// - URL が無い（顔写真が無いと分かっている）: すぐ頭文字
/// - サーバーが「無い」（404）と言った: すぐ頭文字にして URL を60秒覚える（その間は取りに行かずに頭文字・`missing`。自分の顔は覚えない）
/// - 通信の失敗: 自動で1回読み直したあと頭文字（写真の部品と同じ）
/// - **読み込み中は何も置かない**（地の色だけ。輪も頭文字も出さない）——写真のある人に頭文字を一瞬出してから
///   写真に替えると、ちらつくため。控えに在る顔は最初から写真で出る
///
/// 顔を出す所はどこもこの部品にする（2026-11-13・画面ごとに印が割れていた件）。大きさ・丸く切る・地の色は呼ぶ側
///
/// 2026-11-28 判断（札 #594 の2回目）: 顔は**アプリを開いている間だけ、URL ごとにメモリに覚える**（`memory`）。
/// 前は `RemoteImage`（中身は `AsyncImage`）で、サーバーの顔の画像が `Cache-Control: no-store` なので `URLCache` に残らず、
/// 一覧・DM・コメントで顔が画面に出るたびに通信し直して展開し直していた。読み込みと縮めて展開するのは写真の格子と同じ部品
/// （`DownsampledRemoteImage`）で、控えだけ別にする（件数で切る・写真に押し出されない）。
/// 相手が顔を替えて **URL が変われば**、新しい URL として取りに行く。**URL が同じまま中身だけ替わったときは、
/// 次にアプリを開いたときに映る**（それまでは前の顔のまま）。ログアウトと設定の「控えを空にする」で空にする
struct FaceImage: View {
    let url: URL?
    /// 写真を出せないときに置く頭文字（`FaceInitial.of`）。nil なら人の影
    let initial: String?

    /// `name` は表示名、`username` は @ユーザー名（**サーバーの欄のまま**渡す。画面の言い換え「ユーザー」などは渡さない）。
    /// 退会した人は名前を渡さない（人の影のまま）
    init(url: URL?, name: String? = nil, username: String? = nil) {
        self.url = url
        self.initial = FaceInitial.of(displayName: name, username: username)
    }

    /// 顔の控え。顔は小さい（縮めて 256〜512px・1枚 0.25〜1MB）ので、枚数で 200 まで・大きさで 32MB まで
    static let memory = DecodedImageMemory<UIImage>(costLimit: memoryCostLimit, countLimit: memoryCountLimit)
    nonisolated static let memoryCountLimit = 200
    nonisolated static let memoryCostLimit = 32 * 1024 * 1024
    /// 顔の画像は四角に近い。縦横比を持たないので、この比までの形と見込んで読む（`DownsampledRemoteImage.assumedRatioLimit`）
    nonisolated static let assumedRatioLimit: CGFloat = 1.5

    /// 本人がこの端末で顔を替えた（`ProfileEditView`）。**その人の顔の控えを捨てる**（2026-11-28 判断・確かめ役の指摘）。
    /// 多くの画面は `?v=` の無い決まった URL（`profiles/<uid>`）で顔を出し、サーバーは同じ URL のまま中身を上書きするので、
    /// 捨てないとアプリを開き直すまで前の顔が残る。`?v=` 付きの形は、替える前の印（`oldToken`）の分を捨てる
    static func forget(userId: String, oldToken: String?) {
        let urls = [UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: nil),
                    oldToken.flatMap { UserProfile.profileAssetURL(userId: userId, suffix: nil, cacheBust: $0) }]
        for url in urls.compactMap({ $0 }) {
            memory.remove(url)
            missing.remove(url)
        }
    }

    /// サーバーに「無い」と言われた顔の URL（顔写真を入れていない人・`MissingImageMemory`・60秒まで）
    nonisolated static let missing = MissingImageMemory()

    /// ログインしている人を知らせる（`AuthStore.state`）。**自分の顔は「無い」を覚えない**
    /// （2026-12-01 確かめ役の指摘: 初めて顔写真を入れた直後に CDN がまだ 404 を返し、自分の顔が頭文字のまま残った）
    nonisolated static func setOwner(userId: String?) {
        // 道だけで決める（`AppConfig` を読まない。ログインの切り替えは設定を読む前の試験でも起きる）。
        // `URL.path` は %の形を戻した道なので、ID もそのまま
        missing.exempt(path: userId.map { "/profiles/\($0)" })
    }

    var body: some View {
        DownsampledRemoteImage(url: url, contentMode: .fill, assumedRatioLimit: Self.assumedRatioLimit,
                               // `RemoteImage` の `AsyncImage` と同じ 0.15 秒の淡い出（控えから出す顔には付かない）
                               appearAnimation: .easeOut(duration: 0.15),
                               placeholderSymbol: RemoteImage.personSymbol, imageMemory: Self.memory,
                               placeholderInitial: initial, missingMemory: Self.missing)
    }
}

/// 読めなかった写真を**何回まで読み直すか**（画面を持たない計算）。
///
/// **通信を増やしすぎない。** 一覧の格子で圏外になると、全部のマスが一斉に失敗する。
/// 自動の読み直しは1枚につき1回だけ（少し待ってから）、その先は人が押したときだけ・
/// 押せるのも `manualLimit` 回まで。数えるのは写真（URL）ごと——替われば数え直す
enum RemoteImageRetry {
    /// 自動で読み直す回数
    static let automaticLimit = 1
    /// 自動で読み直す前に待つ秒数（圏外の一瞬・取り消された読み込みが戻るのを待つ）
    static let automaticDelay: Double = 1.2
    /// 押して読み直せる回数。使い切ったら記号だけを置く
    static let manualLimit = 3

    enum Step: Equatable {
        /// 少し待って自動で読み直す
        case retryAutomatically(afterSeconds: Double)
        /// 押すと読み直せる記号を置く
        case offerTap
        /// 読み直さない（記号だけ）
        case giveUp
    }

    /// 失敗したときに次にすること。`automaticDone`・`manualDone` はその写真で読み直した回数。
    /// `allowsManualRetry` が false（既定）なら、自動の1回のあとは記号だけ
    static func step(automaticDone: Int, manualDone: Int, allowsManualRetry: Bool = false) -> Step {
        if automaticDone < automaticLimit { return .retryAutomatically(afterSeconds: automaticDelay) }
        if allowsManualRetry, manualDone < manualLimit { return .offerTap }
        return .giveUp
    }

    /// 1枚の写真を読みに行く回数の上限（最初の1回＋自動＋押した分）
    static var maxLoads: Int { 1 + automaticLimit + manualLimit }
}

/// App Store の見本（`StoreDemo`・札 #604）の見本の画像を、展開した形で控える（`RemoteImage` が body のたびに展開しない）。
/// 見本でなければいつも nil（何も控えない）
enum StoreDemoImages {
    // 見本の写真は 16 枚だけなので、全部を持っても小さい（見本でなければ空のまま）
    nonisolated(unsafe) private static var cache: [URL: UIImage] = [:]
    private static let lock = NSLock()

    static func image(for url: URL?) -> UIImage? {
        guard let url, StoreDemo.isOn else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let hit = cache[url] { return hit }
        guard let data = StoreDemo.localImageData(for: url), let image = UIImage(data: data) else { return nil }
        cache[url] = image
        return image
    }
}
