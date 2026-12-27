import SwiftUI

/// 地図から開く写真のシートの格子（3列・すき間 2・角なし。板 MapPlacePhotos）。
/// 「近くの写真」（`NearbyPhotosSheet`）と、写真のピンの一覧（`PinPhotosSheet`）で同じ部品
struct SheetPhotoGrid: View {

    struct Item: Identifiable {
        let photo: Photo
        /// 写真の左下のガラスの札（近くの写真の距離）。無ければ置かない
        var chip: String?
        /// 札の読み上げ
        var spokenChip: String?

        var id: String { photo.id }

        /// マスの読み上げ（題、無ければ撮影地。札があれば続ける）
        var spokenLabel: String {
            let title = photo.displayTitle.isEmpty ? (photo.location.map { LocationMatch.display($0) } ?? L("写真", "Photo"))
                                                   : photo.displayTitle
            return spokenChip.map { title + L("、", ", ") + $0 } ?? title
        }
    }

    let items: [Item]

    nonisolated static let spacing: CGFloat = 2
    nonisolated static let columnCount = 3

    var body: some View {
        // 写真の詳細の前後の写真。マスごとに作り直さず、1回だけ作って渡す
        let context = items.map(\.photo)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: Self.columnCount),
                  spacing: Self.spacing) {
            ForEach(items) { item in
                NavigationLink {
                    PhotoDetailView(photo: item.photo, context: context)
                } label: {
                    cell(item)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// 格子の1枚（正方形・角なし）。札は写真の上なので白の字（真鍮は置かない）
    private func cell(_ item: Item) -> some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                DownsampledRemoteImage(url: item.photo.gridImageURL, contentMode: .fill,
                                       aspectRatio: item.photo.aspectRatio.map { CGFloat($0) },
                                       alignment: item.photo.gridAlignment,
                                       assumedRatioLimit: PhotoFrame.assumedRatioLimit)
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if let chip = item.chip {
                    Text(chip)
                        .font(JPFont.meta)
                        .foregroundStyle(WebTheme.foreground)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 20)
                        .jpGlass(in: Capsule())
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.spokenLabel)
            .accessibilityAddTraits(.isButton)
    }
}

/// 格子の上の1行（左に件数、右に注記）
struct SheetPhotoHeading: View {
    let title: String
    var note: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(JPFont.footnote.weight(.semibold))
                .foregroundStyle(WebTheme.text)
            Spacer(minLength: 8)
            if let note {
                Text(note)
                    .font(JPFont.caption)
                    .foregroundStyle(WebTheme.text3)
            }
        }
        .padding(.horizontal, JPSpace.m)
        .padding(.top, JPSpace.s)
        .padding(.bottom, JPSpace.xs)
    }
}

/// 地図の写真のピンと、季節の前線の1か所から開く写真の一覧。
/// 2026-12-27 判断（札 #1099）: 系統の List（灰の区切り、44 の小さな写真と題）をやめ、「近くの写真」と同じ黒い地、
/// 見出しの行、3列の格子にそろえた
struct PinPhotosSheet: View {
    let pin: MapPin

    /// 見出し（場所の名前。撮影地の文字列を持たないピンは、仮の語を場所の名前として出さない）
    nonisolated static func title(_ pin: MapPin) -> String {
        pin.hasPlaceName ? LocationMatch.display(pin.title) : L("場所の名前なし", "No place name")
    }

    var body: some View {
        NavigationStack {
            visiblePhotos
                .webScreen()
                .jpSheetHeader(Self.title(pin), closeIdentifier: "map.pinPhotos.close")
        }
        .sheetToasts(tabMoves: false)
    }

    /// シートの中の詳細でブロックして戻ったら、ここでも落とす（`VisiblePhotos`）
    var visiblePhotos: VisiblePhotos<some View> {
        VisiblePhotos(photos: pin.photos) { photos in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if photos.isEmpty {
                        EmptyState(icon: nil, message: LikedPhotos.nothingShownMessage)
                    } else {
                        SheetPhotoHeading(title: L("写真\(photos.count)枚", PhotoMapViewModel.photoCountLabel(photos.count)))
                        SheetPhotoGrid(items: photos.map { SheetPhotoGrid.Item(photo: $0) })
                    }
                }
                .padding(.bottom, JPSpace.xl)
            }
        }
    }
}
