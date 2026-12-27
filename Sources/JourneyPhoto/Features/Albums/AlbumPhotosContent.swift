import SwiftUI

/// アルバムの字（一覧、招待の画面、自分のアルバムで同じ）
enum AlbumText {
    static func title(_ title: String) -> String {
        title.isEmpty ? L("無題のアルバム", "Untitled album") : title
    }

    /// 英語は1人なら単数（「1 members」にしない）
    static func members(_ count: Int, language: String = Locale.preferredAppLanguage) -> String {
        L("\(count)人", count == 1 ? "1 member" : "\(count) members", language: language)
    }

    /// 人数と枚数。**枚数は全部を読めたときだけ**（続きが残っている間に数を出すと、実際より少ない数になる）
    static func counts(members count: Int, photos: Int?, language: String = Locale.preferredAppLanguage) -> String {
        guard let photos else { return members(count, language: language) }
        return members(count, language: language) + "\u{2002}"
            + L("\(photos)枚", photos == 1 ? "1 photo" : "\(photos) photos", language: language)
    }
}

/// アルバムの中身（板 v2 Invite）: 上半分に写真の組み絵（大1・小2）、黒地に眉と明朝の題・人数と枚数、
/// 「このアルバムの写真」の4列の格子。招待の画面（`InviteView`）と自分のアルバム（`OwnAlbumView`）で同じ1つ。
/// 流す箱（`ScrollView`）と下の帯は、置く画面が持つ。
///
/// 2026-10-14 判断: 板は格子を4枚目で「＋83」に畳むが、**全部の写真を4列で並べる**——畳むと
/// 5枚目からを開く口が無くなる（以前の一覧は全部の行を開けた）。参加している人の顔の重ねは
/// 応答に人の一覧が無いので出さない
struct AlbumPhotosContent: View {

    /// 見ている人とアルバムの間柄。題の上の眉に出す
    enum Standing: Equatable {
        case invited, joined, own

        func eyebrow(language: String = Locale.preferredAppLanguage) -> String {
            switch self {
            case .invited: return L("共同アルバムに招待されています", "SHARED ALBUM\u{2002}YOU'RE INVITED", language: language)
            // 一覧（`AlbumsView`）の節の見出しと同じ言葉
            case .joined: return L("参加しているアルバム", "ALBUM YOU JOINED", language: language)
            case .own: return L("作ったアルバム", "YOUR ALBUM", language: language)
            }
        }
    }

    let standing: Standing
    let title: String
    let members: Int
    /// 並べる写真（見せない写真は、置く画面が落としてから渡す）
    let photos: [Photo]
    /// 題の下に出す枚数（続きが残っていて分からなければ nil）
    let photoCount: Int?
    /// 格子の最後の写真が見えた（続きの頁を読む）
    var onEnd: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mosaic
            heading
            gridSection
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(eyebrow: standing.eyebrow())
                .jpEyebrow()
                .foregroundStyle(WebTheme.accent)
                .accessibilityHidden(true)
            Text(AlbumText.title(title))
                .font(JPFont.photoTitle)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            Text(AlbumText.counts(members: members, photos: photoCount))
                .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                .foregroundStyle(WebTheme.text2)
        }
        .padding(.horizontal, JPSpace.l)
        .padding(.top, photos.isEmpty ? JPSpace.m : -JPSpace.xs)
    }

    @ViewBuilder
    private var gridSection: some View {
        if photos.isEmpty && standing == .own {
            // 自分のアルバム: 何が無いか → どうすれば埋まるか（押せる一手は下の帯の「最初の写真を足す」）
            EmptyState(title: L("まだ写真がありません", "No photos yet"),
                       message: L("写真を足すと、参加した人も見られます。", "Add photos and everyone who joined can see them."))
                .frame(maxWidth: .infinity)
                .padding(.top, JPSpace.xl)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("このアルバムの写真", "Photos in this album"))
                    .font(JPFont.footnote.weight(.semibold))
                    .foregroundStyle(WebTheme.text2)
                    .accessibilityAddTraits(.isHeader)
                if photos.isEmpty {
                    Text(L("まだ写真がありません", "No photos yet"))
                        .font(JPFont.body)
                        .foregroundStyle(WebTheme.text2)
                } else {
                    grid
                }
            }
            .padding(.horizontal, JPSpace.l)
            .padding(.top, 22)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: ProfileV2.gridSpacing), count: 4),
                  spacing: ProfileV2.gridSpacing) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                cell(photo, index: index)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.field))
    }

    private func cell(_ photo: Photo, index: Int) -> some View {
        NavigationLink {
            // **公開の一覧から来たのではない**（個別ページは無いかもしれない）
            PhotoDetailView(photo: photo, fromPublicFeed: false, context: photos)
        } label: {
            PhotoFrame(photo: photo, corner: 0)
                .background(WebTheme.card)
        }
        .buttonStyle(.plain)
        // 招待の応答は題を返さないので、何枚目かを読む
        .accessibilityLabel(photo.displayTitle.isEmpty
                            ? L("\(index + 1)枚目", "Photo \(index + 1)") : photo.displayTitle)
        .accessibilityIdentifier("album.photo")
        .onAppear { if index == photos.count - 1 { onEnd?() } }
    }

    /// 上半分の組み絵（板 v2 Invite: 高さ 380・左に大きい1枚、右に2枚・すき間 2・下 140pt を黒へ）。
    /// 写真が無ければ置かない（灰色の空き地を作らない）
    @ViewBuilder
    private var mosaic: some View {
        if let first = photos.first {
            HStack(spacing: ProfileV2.gridSpacing) {
                mosaicTile(first)
                if photos.count > 1 {
                    VStack(spacing: ProfileV2.gridSpacing) {
                        mosaicTile(photos[1])
                        if photos.count > 2 { mosaicTile(photos[2]) }
                    }
                    .frame(width: Self.mosaicSideWidth)
                }
            }
            .frame(height: Self.mosaicHeight)
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [WebTheme.background.opacity(0), WebTheme.background],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                    .allowsHitTesting(false)
            }
            .clipped()
            // 飾り。写真は下の格子から開く
            .accessibilityHidden(true)
        }
    }

    private func mosaicTile(_ photo: Photo) -> some View {
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay { RemoteImage(url: photo.gridImageURL, alignment: photo.gridAlignment) }
            .background(WebTheme.card)
            .clipped()
    }

    /// 板 v2 Invite: 組み絵の高さ 380・右の列の幅（2fr:1fr の 1fr ≒ 390 の 1/3）
    nonisolated static let mosaicHeight: CGFloat = 380
    nonisolated static let mosaicSideWidth: CGFloat = 128

    /// 部品ごとの具体的な型（`ScreenTypeStackTests` が入れ子の深さを測る）
    static func typeSegments() -> [(name: String, type: Any.Type)] {
        typealias V = AlbumPhotosContent
        typealias D = ViewTypeDepth
        return [
            ("body", V.Body.self),
            ("heading", D.type { (v: V) in v.heading }),
            ("gridSection", D.type { (v: V) in v.gridSection }),
            ("grid", D.type { (v: V) in v.grid }),
            ("mosaic", D.type { (v: V) in v.mosaic }),
        ]
    }
}

/// 🔴 ブロック・通報した写真を落とすための控えを、**画面に戻ったときに取り直す**
/// ——その場で絞ると、詳細でブロックした瞬間に押した元の行が消えて詳細が閉じる。
/// 戻るスワイプ途中の `onAppear` では取り直さない（`FrontConfirm`）
private struct AlbumModeration: ViewModifier {
    @Binding var dropped: ModerationSnapshot
    @EnvironmentObject private var hidden: ModerationStore
    @State private var front = FrontConfirm()
    @State private var frontSettle: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .onAppear {
                switch front.appear() {
                case .first:
                    dropped = hidden.snapshot
                case .returning:
                    frontSettle?.cancel()
                    frontSettle = Task {
                        try? await Task.sleep(nanoseconds: FrontConfirm.settleNanoseconds)
                        guard !Task.isCancelled, front.confirm() else { return }
                        dropped = hidden.snapshot
                    }
                }
            }
            .onDisappear {
                frontSettle?.cancel()
                frontSettle = nil
                front.disappear()
            }
    }
}

extension View {
    /// アルバムの写真の画面（招待・自分のアルバム）で、見せない写真の控えを持つ
    func albumModeration(_ dropped: Binding<ModerationSnapshot>) -> some View {
        modifier(AlbumModeration(dropped: dropped))
    }
}
