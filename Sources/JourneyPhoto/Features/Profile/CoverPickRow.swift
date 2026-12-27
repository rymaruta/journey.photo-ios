import SwiftUI

/// プロフィールの編集の「カバーにする写真」（#304・板 50 CoverPick・2026-10-18）。
///
/// 自分の投稿のうち全体に公開している写真から4枚（いいねの多い順／最近）。置き場はカバーのシート（`CoverPickSheet`）。
/// 押すと帯に映す範囲を合わせる画面が開き、決めると編集の見本に入る。ほかの人に見えるのは右上の「保存」のあと
/// （案内の一言はシートの下に1つだけ置く・2026-12-15。前の「上の帯がすぐ替わります」は、合わせる画面を挟むようになって合わなくなっていた）。
/// 眉ラベルは黒地の上なので真鍮。並べ方は選んでいる方を白い塗り（板どおり・ほかの画面の絞り込みと同じ形）。
/// 選んだ1枚は真鍮の輪（黒地の上）と、写真の上の白い印。いいねの数は出さない（競う数にしない）
struct CoverPickRow: View {
    /// 自分の写真
    let photos: DMAttach.Load<Photo>
    /// 写真を読めなかったときの「もう一度」
    let onRetry: () -> Void
    @Binding var sort: CoverCandidates.Sort
    let selectedId: String?
    let disabled: Bool
    let onPick: (Photo) -> Void
    /// 投稿が無い人の「写真を投稿する」。nil なら出さない（`TabRouter.postAction`）
    let onPost: (() -> Void)?

    /// 当たりの一辺（下の高さのシート `CoverPickSheet` の中は 46。縮んで描かれても 44 を割らない・`JPSheetTap`）
    @Environment(\.jpTapTarget) private var tapTarget

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(eyebrow: L("カバーにする写真", "Cover from your posts"))
                    .jpEyebrow()
                    .foregroundStyle(WebTheme.accent)
                Spacer(minLength: 8)
                if let photos = photos.items, !CoverCandidates.cover(photos, sort: sort).isEmpty {
                    sortPicker
                }
            }
            // 読めて並べ方の札が出ても、見出しの高さが変わらない
            .frame(minHeight: isLoading ? tapTarget : nil)
            candidates.viewTypeBoundary()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profileEdit.coverPick")
    }

    @ViewBuilder
    private var candidates: some View {
        switch photos {
        case .loading:
            loadingGrid
        case .failed:
            ProfilePhotosFailedBand(identifier: "profileEdit.coverRetry", retry: onRetry)
        case .loaded(let photos):
            let thumbs = CoverCandidates.cover(photos, sort: sort)
            if thumbs.isEmpty {
                empty
            } else {
                grid(thumbs)
            }
        }
    }

    private var isLoading: Bool {
        if case .loading = photos { return true }
        return false
    }

    /// 読み込み中: 候補の列と同じ形（`grid`）の骨組み。場所は最初から取る（骨組みは 0.3 秒待って出るので、出たときに下を押さない）
    private var loadingGrid: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<CoverCandidates.coverCount, id: \.self) { _ in
                Color.clear.aspectRatio(1, contentMode: .fit)
            }
        }
        .overlay(alignment: .top) {
            JPLoadingState(kind: .photoGrid(count: CoverCandidates.coverCount, spacing: Self.spacing, corner: Self.corner,
                                            columns: CoverCandidates.coverCount))
        }
        .padding(4)
    }

    /// 候補のすき間と角
    private static let spacing: CGFloat = 10
    private static let corner: CGFloat = 10

    private var sortPicker: some View {
        HStack(spacing: 6) {
            ForEach(CoverCandidates.Sort.allCases) { option in
                let on = sort == option
                Button { sort = option } label: {
                    HStack(spacing: 4) {
                        if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                        Text(option.title)
                    }
                    .font(JPFont.caption.weight(.semibold))
                    .foregroundStyle(on ? WebTheme.accentText : WebTheme.muted)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(on ? WebTheme.accentBackground : Color.clear, in: Capsule())
                    .overlay(Capsule().strokeBorder(on ? Color.clear : WebTheme.line, lineWidth: 1))
                    // 見た目は 32、当たりは 44（シートの中は 46）
                    .frame(minHeight: tapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("profileEdit.coverSort.\(option.rawValue)")
            }
        }
    }

    private func grid(_ thumbs: [Photo]) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(Array(thumbs.enumerated()), id: \.element.id) { index, photo in
                let on = selectedId == photo.id
                Button { onPick(photo) } label: {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay { RemoteImage(url: photo.gridImageURL) }
                        .clipShape(RoundedRectangle(cornerRadius: Self.corner))
                        .overlay(alignment: .topTrailing) {
                            if on {
                                // 写真の上なので白
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(WebTheme.accentText)
                                    .frame(width: 20, height: 20)
                                    .background(Color.white, in: Circle())
                                    .padding(4)
                            }
                        }
                        // 選んでいる1枚は真鍮の輪（黒地の上・2pt の隙間）
                        .overlay(RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(on ? WebTheme.accent : .clear, lineWidth: 2)
                            .padding(-4))
                        .frame(minHeight: tapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(disabled)
                .accessibilityLabel(L("\(sort.title)の\(index + 1)枚目をカバーにする",
                                      "Use photo \(index + 1) (\(sort.title)) as cover"))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("profileEdit.coverPick.\(index)")
            }
        }
        .padding(4)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("写真を投稿すると、いいねの多いものと最近のものがここに並びます。",
                   "Once you post photos, your most liked and most recent ones show up here."))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .fixedSize(horizontal: false, vertical: true)
            // 写真の無い画面の主ボタン＝真鍮の塗りに墨（owner の好み）
            if let onPost {
                Button(action: onPost) {
                    Text(L("写真を投稿する", "Post a photo"))
                        .font(JPFont.body.weight(.semibold))
                        .foregroundStyle(WebTheme.accentText)
                        .padding(.horizontal, 16)
                        .frame(minHeight: tapTarget)
                        .background(WebTheme.accentFill, in: Capsule())
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WebTheme.card, in: RoundedRectangle(cornerRadius: JPRadius.m))
    }
}
