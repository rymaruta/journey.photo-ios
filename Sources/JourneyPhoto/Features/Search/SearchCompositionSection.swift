import SwiftUI

/// 探すの「構図のガイド」の段（頁29 案4・2026-12-16 owner「4,5も欲しいね」）。
///
/// 前は構図の一覧（37種）の入口が設定と観光スポットの頁の中にしか無かった（決まり「直感的で簡単に」の
/// 「設定の中にしか入口が無い機能を作らない」に合わない）。探すの頭のチップ「構図」からここへ飛び、
/// 作例の写真にガイド線を重ねた札4枚と「37種をすべて見る」を出す。札を押すとその構図の説明（作例、自分の写真に重ねる）。
/// 中身はアプリに入っている作例だけなので、読み込みも通信も無く、段はいつも出せる
struct SearchCompositionSection: View {

    /// 札に出す構図。いちばん使われる定番から、形の違うものを4つ
    nonisolated static let featured: [CompositionKind] = [.thirds, .diagonals, .hinomaru, .symmetry]
    /// 札の写真の大きさ（作例と同じ縦3:4）
    nonisolated static let photoSize = CGSize(width: 120, height: 160)

    var body: some View {
        VStack(alignment: .leading, spacing: JPSpace.s) {
            JPSectionHeading(eyebrow: L("構図", "COMPOSITION"), spoken: L("構図", "Composition"),
                             title: L("構図のガイド", "Composition guides")) {
                NavigationLink { CompositionCatalogView() } label: {
                    MoreLink(text: L("37種をすべて見る", "See all 37"))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("search.composition.all")
            }
            .padding(.horizontal, JPSpace.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: JPSpace.xs) {
                    ForEach(Self.featured) { kind in
                        NavigationLink { CompositionExplanationView(kind: kind) } label: { card(kind) }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(kind.name)
                            .accessibilityHint(CompositionExample.scene(for: kind))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("search.composition.\(kind.rawValue)")
                    }
                }
                .padding(.horizontal, JPSpace.gutter)
            }
        }
    }

    private func card(_ kind: CompositionKind) -> some View {
        VStack(alignment: .leading, spacing: JPSpace.xxs) {
            CompositionExamplePhoto(kind: kind, size: Self.photoSize)
            Text(kind.name)
                .font(JPFont.bodyEmphasis)
                .foregroundStyle(WebTheme.text)
                .lineLimit(1)
                .padding(.top, 4)
            Text(CompositionExample.scene(for: kind))
                .font(JPFont.footnote)
                .foregroundStyle(WebTheme.text2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.photoSize.width, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// 作例の写真にガイド線を重ねた絵（探すの構図の札）。作例の無い構図は線だけの絵
struct CompositionExamplePhoto: View {
    let kind: CompositionKind
    let size: CGSize

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack {
            if let image = CompositionExampleThumbs.image(for: kind, size: size, scale: displayScale) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.white.opacity(0.06)
            }
            CompositionOverlay(kind: kind, lineOpacity: 0.7, shadowed: true)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: JPRadius.s))
        .overlay(RoundedRectangle(cornerRadius: JPRadius.s).strokeBorder(WebTheme.hairline, lineWidth: JPStroke.hairline))
        .accessibilityHidden(true)
    }
}
