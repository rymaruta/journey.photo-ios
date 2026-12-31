import SwiftUI

/// 本棚の下の「旅した場所」の地図（2026-12-31 owner）。行った県に色をつけ、県を押すとその旅の本が出る。自分だけに見える。
/// 県の数と色は、マイページの旅の記録の一行（`TravelSummaryCard`）と同じ記録から出す
struct TripPlacesMap: View {

    /// 棚の本（白い本を除く）
    let books: [TripBookshelf.Book]
    let summary: ProfileTravelRecord.Summary
    let userId: String?
    let onOpen: (TripBookshelf.Book) -> Void

    @ObservedObject private var photoPrefectures = VisitedPhotoPrefectures.shared
    @State private var stored = VisitedPrefectures()
    @State private var geometry: PrefectureMapGeometry?
    @State private var selected: String?
    /// 点の控え（本が変わったときだけ計算する）
    @State private var pinMemo = DerivedMemo<[TripBookshelf.Book], [CGPoint]>()

    private var record: VisitedPrefectures {
        VisitedMapEntryCard.shown(stored: stored, photoPrefectures: photoPrefectures.prefectures(for: userId))
    }

    var body: some View {
        let visited = Set(zip(RegionList.prefectures, record.counts).filter { $0.1 > 0 }.map(\.0))
        VStack(alignment: .leading, spacing: JPSpace.xs) {
            Text(L("旅した場所", "Places you've been"))
                .font(JPFont.cardTitle)
                .foregroundStyle(WebTheme.foreground)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 14, lineSpacing: JPSpace.xxs) {
                ForEach(TravelSummaryCardModel.items(prefectures: visited.count, countries: summary.countries.count,
                                                     kilometers: summary.kilometers), id: \.id) { item in
                    Text(item.text)
                        .font(JPFont.number(JPTypeScale.footnote, weight: .regular, relativeTo: .footnote))
                        .foregroundStyle(WebTheme.text3)
                }
            }
            if let geometry { map(geometry, visited: visited).padding(.top, JPSpace.xxs) }
            shownBooks
            abroad
        }
        .padding(.horizontal, ProfileV2.gutter)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trips.places")
        .task(id: userId) {
            stored = VisitedMapEntryCard.load(for: userId)
            _ = await OffMain.run { PrefectureMapGeometry.bundled == nil }
            geometry = PrefectureMapGeometry.bundled
        }
        // 行った県の画面で記録を変えて戻ったとき
        .onAppear { stored = VisitedMapEntryCard.load(for: userId) }
    }

    private func map(_ geometry: PrefectureMapGeometry, visited: Set<String>) -> some View {
        let pins = pinMemo.value(for: books) { Self.pins(books, geometry: geometry) }
        return GeometryReader { proxy in
            let scale = proxy.size.width / geometry.size.width
            Canvas { ctx, _ in
                ctx.scaleBy(x: scale, y: scale)
                for piece in geometry.pieces {
                    var path = Path()
                    for polygon in piece.polygons {
                        path.move(to: polygon[0])
                        for point in polygon.dropFirst() { path.addLine(to: point) }
                        path.closeSubpath()
                    }
                    let fill = piece.prefecture == selected ? BrandPalette.accent
                        : visited.contains(piece.prefecture) ? BrandPalette.scale1 : BrandPalette.scale0
                    ctx.fill(path, with: .color(VisitedMapStyle.color(fill)))
                    ctx.stroke(path, with: .color(.black), lineWidth: 0.7 / scale)
                }
                for pin in pins {
                    let radius = 3 / scale
                    let dot = Path { $0.addEllipse(in: CGRect(x: pin.x - radius, y: pin.y - radius, width: radius * 2, height: radius * 2)) }
                    ctx.fill(dot, with: .color(VisitedMapStyle.color(BrandPalette.scale3)))
                    ctx.stroke(dot, with: .color(.black), lineWidth: 1 / scale)
                }
            }
            .contentShape(Rectangle())
            .gesture(SpatialTapGesture().onEnded { tap in
                let point = CGPoint(x: tap.location.x / scale, y: tap.location.y / scale)
                // 小さな県も押せるように、近くの県も拾う
                let hit = geometry.prefecture(at: point, tolerance: WebTheme.minTapTarget / 2 / scale)
                selected = hit.flatMap { visited.contains($0) && $0 != selected ? $0 : nil }
            })
        }
        .aspectRatio(geometry.size.width / geometry.size.height, contentMode: .fit)
        .accessibilityRepresentation {
            ForEach(RegionList.prefectures.filter(visited.contains), id: \.self) { name in
                Button(name) { selected = name }
            }
        }
    }

    /// 選んだ県の旅の本
    @ViewBuilder
    private var shownBooks: some View {
        if let selected {
            let found = Self.books(books, in: selected)
            FlowLayout(spacing: JPSpace.m, lineSpacing: JPSpace.xxs) {
                Text(selected)
                    .font(JPFont.rowTitle)
                    .foregroundStyle(WebTheme.foreground)
                    .frame(minHeight: WebTheme.minTapTarget)
                if found.isEmpty { note(L("この県の本はまだありません", "No books here yet")) }
                ForEach(found) { bookButton($0, title: Self.month($0), detail: L("\($0.photoCount)枚", Plural.count($0.photoCount, "photo"))) }
            }
        } else {
            note(L("色のついた県を押すと、その旅の本が出ます", "Tap a colored prefecture to see its books"))
        }
    }

    /// 海外の旅の本（国ごとに新しい1冊）
    @ViewBuilder
    private var abroad: some View {
        let found = Self.abroad(books)
        if !found.isEmpty {
            Rectangle().fill(WebTheme.hairline).frame(height: JPStroke.hairline)
            FlowLayout(spacing: JPSpace.xl, lineSpacing: JPSpace.xxs) {
                ForEach(found) { bookButton($0, title: $0.country ?? "", detail: Self.month($0)) }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(JPFont.caption)
            .foregroundStyle(WebTheme.text3)
            .frame(minHeight: WebTheme.minTapTarget)
    }

    private func bookButton(_ book: TripBookshelf.Book, title: String, detail: String) -> some View {
        Button { onOpen(book) } label: {
            HStack(spacing: 10) {
                Group {
                    if let cover = book.postedCover {
                        DownsampledRemoteImage(url: cover.gridImageURL, contentMode: .fill,
                                               aspectRatio: cover.aspectRatio.map { CGFloat($0) },
                                               assumedRatioLimit: PhotoFrame.assumedRatioLimit)
                    } else {
                        VisitedMapStyle.color(TripBookshelf.plainColor(book.monthColor))
                    }
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: JPRadius.xs))
                .accessibilityHidden(true)
                Text(title).font(JPFont.body).foregroundStyle(WebTheme.foreground)
                Text(detail).font(JPFont.caption).foregroundStyle(WebTheme.text3)
            }
            .frame(minHeight: WebTheme.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trips.places.book")
    }

    // MARK: - 画面を持たない計算

    nonisolated static func month(_ book: TripBookshelf.Book) -> String {
        L("\(book.year)年\(book.month)月", "\(book.month)/\(book.year)")
    }

    /// その県の本（新しい順）
    nonisolated static func books(_ books: [TripBookshelf.Book], in prefecture: String) -> [TripBookshelf.Book] {
        let short = PrefectureResolver.shortName(prefecture)
        return books.filter { $0.prefecture == short }.sorted { $0.start > $1.start }
    }

    nonisolated static func abroad(_ books: [TripBookshelf.Book]) -> [TripBookshelf.Book] {
        var seen = Set<String>()
        return books.sorted { $0.start > $1.start }.filter { book in
            guard book.prefecture == nil, let country = book.country else { return false }
            return seen.insert(country).inserted
        }
    }

    /// 投稿した旅の写真の場所（近い所は1つにまとめる）。県の形の上に載る点だけ——海外の点は日本の地図に置かない。
    /// 沖縄県は別の枠に描くので置けない
    nonisolated static func pins(_ books: [TripBookshelf.Book], geometry: PrefectureMapGeometry) -> [CGPoint] {
        var seen = Set<String>()
        return books.flatMap { book -> [Photo.Coords] in
            guard case .posted(let trip) = book.source else { return [] }
            return trip.photos.compactMap(\.coords)
        }.filter { seen.insert(String(format: "%.1f,%.1f", $0.lat, $0.lng)).inserted }
        .map { geometry.projection.point(latitude: $0.lat, longitude: $0.lng) }
        .filter { point in
            geometry.prefecture(at: point, tolerance: 10).map { geometry.piece($0)?.inInset == false } ?? false
        }
    }
}
