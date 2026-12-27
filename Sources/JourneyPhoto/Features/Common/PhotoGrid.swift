import SwiftUI

/// 写真の一覧。**等間隔の格子をやめ、強弱のあるリズムで組む**
/// （`EditorialLayout`——大きい1枚 → 2枚 → 2枚 の繰り返し）。
///
/// 角は丸め（18）、題は写真の上に重ねる。Web の「黒地・写真が主役」は
/// そのままに、組みだけ iOS らしくする。
struct PhotoGrid<Destination: View>: View {

    let photos: [Photo]
    /// 先頭の大きい1枚に撮影地・投稿者・いいねを重ねるか（板 12）。
    /// 集約の一覧だけが使う——ホームの一覧は1枚ごとに別の帯を持つ
    var captionsLead = false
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
                    if captionsLead && photo.id == photos.first?.id {
                        PhotoZoomLink(photo: photo, corner: PhotoTile.corner) {
                            destination(photo)
                        } label: {
                            // **札自身の字は消す。** 残すと題の帯の上に
                            // `LeadCaption` が重なり、字が二重に見える
                            PhotoTile(photo: photo, aspect: aspect,
                                      isMultiple: multiple.contains(photo.id),
                                      showsCaption: false)
                                .overlay(alignment: .bottom) { LeadCaption(photo: photo) }
                                .clipShape(RoundedRectangle(cornerRadius: PhotoTile.corner))
                        }
                        .buttonStyle(.plain)
                    } else {
                        link(photo, aspect: aspect, multiple: multiple)
                    }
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

/// 先頭の大きい1枚の字（板 12）。撮影地を大きく、その下に @投稿者、右にいいね。
///
/// **いいねが 0 のときは出さない**（`SearchGrid` と同じ——「まだ誰も押して
/// いない」は探している人に要らず、写真の邪魔になる）。
/// **何も書くものが無い写真には帯を出さない。**
/// 2026-11-12: `TagPhotoGrid`（別のファイル）も先頭の1枚に重ねるので private を外した
struct LeadCaption: View {

    let photo: Photo
    @EnvironmentObject private var likeCounts: LikeCountStore

    var body: some View {
        let headline = CollectionScreen.leadHeadline(photo)
        let author = CollectionScreen.leadAuthor(photo)
        let likes = LiveLikes.base(for: photo, stored: likeCounts.entry(for: photo.id)) ?? 0
        if headline != nil || author != nil || likes > 0 {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    if let headline {
                        Text(headline)
                            .font(JPFont.cardTitle)
                            .foregroundStyle(WebTheme.foreground)
                            .lineLimit(2)
                    }
                    if let author {
                        Text(author)
                            .font(.caption)
                            .foregroundStyle(WebTheme.muted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if likes > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "heart")
                        Text("\(likes)")
                    }
                    // 数は本文と同じ最小の 12pt（11 は眉ラベルだけ）
                    .font(JPFont.mono(12))
                    .foregroundStyle(WebTheme.foreground)
                    .accessibilityElement(children: .combine)
                    // 英語は1つなら単数（「1 likes」にしない）
                    .accessibilityLabel(L("いいね \(likes)", likes == 1 ? "1 like" : "\(likes) likes"))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 48)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.78)],
                               startPoint: .top, endPoint: .bottom)
            )
        }
    }
}

/// 1枚ぶん。
struct PhotoTile: View {

    let photo: Photo
    var aspect: CGFloat = 1
    /// 1つの投稿に2枚以上入っているか（モック2-7 の格子の右上の印）。
    /// **呼ぶ側が並びの中で数えた結果**を受け取る——写真1枚では決められない
    var isMultiple = false
    /// 題と分類の帯を出すか。**上に別の字を重ねる呼び手（先頭の大きい1枚）は
    /// 切る**——両方出すと字が二重に重なる
    var showsCaption = true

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
            .overlay(alignment: .bottomLeading) { caption.viewTypeBoundary() }
            .overlay(alignment: .topTrailing) { multipleMark }
            .accessibilityLabel(PhotoSpoken.label(photo))
    }

    /// 型の境目で切った段と部品の、具体的な型（`GalleryView.typeSegments` に並べて `ScreenTypeStackTests` が深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = PhotoTile
        typealias D = ViewTypeDepth
        return [
            ("PhotoTile.body", V.Body.self),
            ("PhotoTile.caption", D.type { (v: V) in v.caption }),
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

    /// **題も分類も無い写真には帯を出さない。** 空の黒帯が乗るだけで、
    /// 写真が欠けて見える
    @ViewBuilder
    private var caption: some View {
        let title = photo.displayTitle
        let category = photo.category.map { Labels.Category.name($0) } ?? ""
        if showsCaption && (!title.isEmpty || !category.isEmpty) {
            VStack(alignment: .leading, spacing: 3) {
                if !category.isEmpty {
                    // 分類は小さく、字間を開けて上に置く（見出しの上の肩書き＝眉ラベル・11pt）。
                    // 写真の上なので色は白のまま（真鍮は黒い地の上だけ）
                    Text(eyebrow: category)
                        .jpEyebrow()
                        // 小さなタイルで折り返さない（肩書きは1行）
                        .lineLimit(1)
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                if !title.isEmpty {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(WebTheme.foreground)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0), Color.black.opacity(0.75)],
                    startPoint: .top, endPoint: .bottom
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: PhotoTile.corner))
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
