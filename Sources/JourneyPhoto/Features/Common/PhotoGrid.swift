import SwiftUI

/// 写真の一覧。**等間隔の格子をやめ、強弱のあるリズムで組む**
/// （`EditorialLayout`——大きい1枚 → 2枚 → 2枚 の繰り返し）。
///
/// 角は丸め（18）。題や撮影地は写真に重ねない（2026-12-28 owner・開いた先で読める）。Web の「黒地・写真が主役」は
/// そのままに、組みだけ iOS らしくする。
struct PhotoGrid<Destination: View>: View {

    let photos: [Photo]
    @ViewBuilder let destination: (Photo) -> Destination

    /// 段どうし・段の中の隙間
    private let gap = PhotoGridBones.gap

    var body: some View {
        // 1つの投稿に2枚以上入っている写真。**この並びの中で数える**
        // ——兄弟が見えていないのに「複数枚」と出さない。
        // 2026-10-28 判断: **描くたびに1回だけ数える。** 計算型のプロパティにしていたので、
        // 札1枚ごとに並び全部を数え直していた（写真 n 枚で n 回 × n）
        let multiple = PhotoGroups.multiPhotoIds(photos)
        // 2026-10-28 判断: **`LazyVStack` で組む**（画面に入る段だけを作る）。`VStack` は並び全部の札と
        // 写真の読み込みを一度に作っていた。札は横いっぱいに広がる（`Color.clear` の縦横比）ので、
        // 幅いっぱいに取る `LazyVStack` でも組み上がりは同じ
        LazyVStack(spacing: gap) {
            ForEach(EditorialLayout.rows(photos)) { row in
                let aspect = CGFloat(EditorialLayout.aspect(for: row))
                switch row {
                case .hero(let photo):
                    link(photo, aspect: aspect, multiple: multiple)
                case .pair(let first, let second):
                    if let second {
                        HStack(spacing: gap) {
                            link(first, aspect: aspect, multiple: multiple)
                            link(second, aspect: aspect, multiple: multiple)
                        }
                    } else {
                        // **相方が無い段は1枚で横いっぱい。**
                        // 半分だけ写真がある段を作らない
                        link(first, aspect: aspect, multiple: multiple)
                    }
                }
            }
        }
        .padding(.horizontal, gap)
        // 押した札から写真の詳細が広がる（`PhotoZoom`）
        .photoZoomScope(photos)
    }

    private func link(_ photo: Photo, aspect: CGFloat, multiple: Set<String>) -> some View {
        PhotoZoomLink(photo: photo, corner: PhotoTile.corner) {
            destination(photo)
        } label: {
            PhotoTile(photo: photo, aspect: aspect, isMultiple: multiple.contains(photo.id))
        }
        .buttonStyle(.plain)
    }
}

/// 写真の一覧を待つ間の骨組み（2026-12-27 札 #1099）。`PhotoGrid` と同じ段、同じ高さなので、写真に替わっても下が動かない。
/// 場所は初めから取り、灰は 0.3 秒たってから出す（一瞬で読めた回にちらつかせない・`JPLoadingState` の決まり）
struct PhotoGridBones: View {
    /// 並びそうな写真（段の数と形を決めるだけで、中身は出さない）
    let photos: [Photo]

    /// 段どうし・段の中の隙間（`PhotoGrid` も使う）
    nonisolated static let gap: CGFloat = 10

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(EditorialLayout.rows(photos)) { row in
                let aspect = CGFloat(EditorialLayout.aspect(for: row))
                if case .pair(_, .some) = row {
                    HStack(spacing: Self.gap) {
                        bone(aspect)
                        bone(aspect)
                    }
                } else {
                    bone(aspect)
                }
            }
        }
        .padding(.horizontal, Self.gap)
        .revealsLate()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("読み込み中", "Loading"))
    }

    private func bone(_ aspect: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: PhotoTile.corner)
            .fill(WebTheme.surface4)
            .aspectRatio(aspect, contentMode: .fit)
    }
}

/// 場所は初めから取ったまま、0.3 秒（`JPLoadingState.revealDelay`）たってから見せる
private struct LateReveal: ViewModifier {
    @State private var revealed = false

    func body(content: Content) -> some View {
        content
            .opacity(revealed ? 1 : 0)
            .task {
                try? await Task.sleep(for: JPLoadingState.revealDelay)
                revealed = true
            }
    }
}

extension View {
    /// 骨組みを 0.3 秒たってから見せる（高さは初めから変えない）
    func revealsLate() -> some View { modifier(LateReveal()) }
}

/// 1枚ぶん。
struct PhotoTile: View {

    let photo: Photo
    var aspect: CGFloat = 1
    /// 1つの投稿に2枚以上入っているか（モック2-7 の格子の右上の印）。
    /// **呼ぶ側が並びの中で数えた結果**を受け取る——写真1枚では決められない
    var isMultiple = false
    /// 角の丸み。iOS の今の作法に寄せて大きめ
    static let corner: CGFloat = 18

    var body: some View {
        // **枠の形は「空の四角」で決める。**
        //
        // 写真そのものに `.aspectRatio(_, contentMode: .fill)` を掛けると、
        // 枠を決める側が居ないので**写真がセルからはみ出して隣に重なる**
        // （実機の絵で確認。staging には写真が無く、空の格子では
        //  一度も見えなかった壊れ方）。**先に場所を取り**、
        // そこへ写真を流し込んでから切り抜く。
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                       aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                       alignment: photo.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit,
                                       appearAnimation: .easeOut(duration: 0.15))
            }
            .clipShape(RoundedRectangle(cornerRadius: Self.corner))
            .overlay(RoundedRectangle(cornerRadius: Self.corner)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .overlay(alignment: .topTrailing) { multipleMark }
            .accessibilityLabel(PhotoSpoken.label(photo))
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoTile
        return [
            ("PhotoTile.body", V.Body.self),
        ]
    }

    /// 複数枚の印。**束ねた写真が2枚以上この並びに在るときだけ**
    @ViewBuilder
    private var multipleMark: some View {
        if isMultiple {
            Image(systemName: "square.on.square")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white)
                .shadow(radius: 3)
                .padding(10)
                .accessibilityLabel(L("複数枚の投稿", "Multiple photos"))
        }
    }
}

/// 決まった縦横比の枠に写真を流し込む（一覧以外の小さい格子で使う）。
///
/// **写真そのものに `.aspectRatio(_, contentMode: .fill)` を掛けない。**
/// 枠を決める側が居ないので、写真がセルからはみ出して隣に重なる。
///
/// 2026-10-28 判断（owner 実機「マイページの投稿を上下に送ると重い」）: 中身は**マスの大きさ×画面の倍率まで
/// 縮めて**展開する（`DownsampledRemoteImage`）。`RemoteImage`（`AsyncImage`）は元の大きさで展開し
/// （縮小版の無い古い写真は 1920px・1枚約 11MB）、マスが画面の外へ出るたびに絵を捨てて、戻ると展開し直していた。
/// 縮めた絵は控え（`DownsampledRemoteImage.memory`）に残るので、戻っても取り直さない。
/// 地の色・切り抜き（`gridAlignment`）・読み込み中の輪・失敗の記号・自動で1回の読み直し・期限切れの
/// 署名の合図（`SignedImageExpiry.report`）・出るときの 0.15 秒の淡い出は今までと同じ
struct PhotoFrame: View {

    let photo: Photo
    var aspect: CGFloat = 1
    var corner: CGFloat = 12

    /// 縦横比の分からない写真は、この比（長い辺 ÷ 短い辺）までの形と見込んで読む（上限の 2048px で読まない）
    nonisolated static let assumedRatioLimit: CGFloat = 2

    var body: some View {
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                DownsampledRemoteImage(url: photo.gridImageURL, contentMode: .fill,
                                       aspectRatio: photo.aspectRatio.map { CGFloat($0) },
                                       alignment: photo.gridAlignment,
                                       assumedRatioLimit: Self.assumedRatioLimit,
                                       appearAnimation: .easeOut(duration: 0.15))
            }
            .clipShape(RoundedRectangle(cornerRadius: corner))
            .contentShape(RoundedRectangle(cornerRadius: corner))
    }
}
