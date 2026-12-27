import SwiftUI
import UIKit

/// 元の写真を読み終えるまで先に見せる、一覧の小さい写真（`RemoteImage.smallPhoto`）。
///
/// 2026-12-27 判断: 写真の詳細と大きく見る画面は元の写真（長い辺 1920px）だけを読み、一覧で見えていた写真とは
/// URL が別なので、開くたびに灰色の面から始まっていた。一覧で読んだ絵の控えをそのまま引いて、最初の描画から出す
struct SmallPhoto: Equatable {
    let url: URL
    /// 元の写真の URL。ホームの大きい枠と発見の写真は、一覧でもこちらを縮めて控えている（控えを引くだけで、ここからは読まない）
    let original: URL
    /// 元の写真の縦横比（幅 ÷ 高さ）。分かれば、小さい写真をこの形ちょうどに敷く
    let aspectRatio: CGFloat?

    /// 小さい写真が無い、元の写真と同じ URL（`thumbSrc` も `src256` も無い写真）なら作らない（同じ物を2度読まない）
    init?(url: URL?, original: URL?, aspectRatio: CGFloat? = nil) {
        guard let url, let original, url != original else { return nil }
        self.url = url
        self.original = original
        self.aspectRatio = aspectRatio
    }

    /// 控えに無いときに読む画素数（長い辺）。小さい版の大きさ（`ImagePreparer.thumbnailMaxPixelSize`）で足りる。
    /// 敷く枠は大きいが、その画素数では頼まない（小さい版より大きくは読めない）
    static let pixels = ImagePreparer.thumbnailMaxPixelSize
    /// 元の写真が出てから、下の小さい写真を外すまでの秒数。元の写真の 0.15 秒の淡い出が終わるのを待つ
    static let removalDelay: Double = 0.6
    /// 小さい写真と元の写真の縦横比の違いを、丸めのずれと見なす幅（512px に縮めると短い辺が最大 0.5px ずれる）
    static let ratioTolerance: CGFloat = 0.01

    /// 元の写真と同じ形か。**切り抜かれた小さい写真は出さない**——元の写真に替わる瞬間に絵が動いて見える。
    /// 小さい版は Web もアプリも縦横比のまま 512px に収めて作るので、ふつうは同じ。元の形が分からなければ信じる
    static func matches(size: CGSize, original: CGFloat?) -> Bool {
        guard size.width > 0, size.height > 0 else { return false }
        guard let original, original > 0 else { return true }
        return abs(size.width / size.height / original - 1) <= ratioTolerance
    }

    /// 小さい写真を敷いておくか。`finished` は、元の写真を出し終えた URL
    static func isLaid(_ small: SmallPhoto?, original: URL, finished: URL?) -> Bool {
        small != nil && finished != original
    }

    /// 元の写真を読めなかったときの記号や「もう一度」を出すか。**小さい写真が見えていれば出さない**
    /// （写真の上に物を置かない）。`shown` は、いま見えている小さい写真の URL
    static func showsFailureMark(_ small: SmallPhoto?, shown: URL?) -> Bool {
        guard let small else { return true }
        return shown != small.url
    }

    /// 控えの絵を、小さい版 → 元の写真の URL の順に、**大きさを問わずに**引く。敷く枠の画素数で引くと、一覧の大きさで
    /// 読んだ控えには当たらない。`usable` は出してよい絵か（形が違う絵は飛ばして次を見る）
    func kept<Image>(in memory: DecodedImageMemory<Image>, usable: (Image) -> Bool) -> Image? {
        for url in [url, original] {
            if let image = memory.entry(for: url)?.image, usable(image) { return image }
        }
        return nil
    }

    /// 控えに在ればそれを返し、**無いときだけ**小さい版を `fetch` で読む
    @MainActor
    func find<Image>(in memory: DecodedImageMemory<Image>, usable: (Image) -> Bool,
                     fetch: (URL) async -> Image?) async -> Image? {
        if let image = kept(in: memory, usable: usable) { return image }
        guard let image = await fetch(url), usable(image) else { return nil }
        return image
    }
}

extension Photo {
    /// 元の写真（`detailImageURL`）を読み終えるまで先に見せる、一覧の写真（`gridImageURL`）
    var smallPhoto: SmallPhoto? {
        SmallPhoto(url: gridImageURL, original: detailImageURL, aspectRatio: aspectRatio.map { CGFloat($0) })
    }
}

/// 小さい写真を敷く1枚。元の写真が出終わったら `RemoteImage` がこの部品ごと外すので、読んだ絵も残らない
struct SmallPhotoLayer: View {
    let small: SmallPhoto
    let contentMode: ContentMode
    let alignment: Alignment
    /// 元の写真を読み直した回数。増えたら、まだ出ていない小さい写真も読み直す
    let attempt: Int
    /// 敷いた大きさ（`RemoteImage.onLayout` と同じ口）。大きく見る画面が、動かせる範囲をこの間も写真の大きさで決める
    let onLayout: ((CGSize) -> Void)?
    let onShown: () -> Void

    /// 控えの絵も持っておく（見せている間に OS が控えを捨てても消えない）
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image = image ?? small.kept(in: DownsampledRemoteImage.memory, usable: usable) {
                // 元の写真と同じ敷き方（`RemoteImage.loaded`）。形が分かっていれば元の写真の形ちょうどに敷く
                Image(uiImage: image).resizable()
                    .aspectRatio(small.aspectRatio ?? image.size.width / image.size.height, contentMode: contentMode)
                    .background { if let onLayout { ImageLayoutReader(onLayout: onLayout) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            }
        }
        // 読み上げは元の写真と画面のラベルが言う（替わる間に2枚と数えない）
        .accessibilityHidden(true)
        .task(id: attempt) { await load() }
    }

    private func load() async {
        guard image == nil else { return }
        guard let found = await small.find(in: DownsampledRemoteImage.memory, usable: usable,
                                           fetch: { await DownsampledRemoteImage.smallImage($0) }),
              !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.15)) { image = found }
        onShown()
    }

    private func usable(_ image: UIImage) -> Bool {
        SmallPhoto.matches(size: image.size, original: small.aspectRatio)
    }
}

/// 敷いた絵の大きさを知らせる（元の写真と小さい写真で同じ物を使う）。`aspectRatio` の直後、`frame` の前の背景に置く
struct ImageLayoutReader: View {
    let onLayout: (CGSize) -> Void

    var body: some View {
        GeometryReader { g in
            Color.clear
                .onAppear { onLayout(g.size) }
                .onChange(of: g.size) { _, size in onLayout(size) }
        }
    }
}
