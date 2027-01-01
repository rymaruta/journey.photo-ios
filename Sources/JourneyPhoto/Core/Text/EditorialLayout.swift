import Foundation

/// 写真の一覧の組み方。**写真を切らずに、枠のほうを写真の形に合わせる**。
///
/// 前は「大きく1枚（16:9）→ 2枚（正方形）→ 2枚」の決まった枠に切って入れていて、公開中の新しい 60 枚で
/// 1枚あたり平均 28% が見えていなかった。同じ 60 枚は全部が `width` と `height` を持つ（2026-12-28 に数えた）ので、
/// `Photo.aspectRatio` から段を決める。読み込む前に分かる値なので、写真が届いても並びは動かない。
///
/// **順番は変えない。先頭から順に決まる**——続きを読み足しても、前に並んだ段の組み合わせは変わらない
/// （変わるのは、まだ相方を待っている最後の段だけ。続きを読むホームは、その1枚を取っておく・`HomeFeed.holdingBackWaitingTile`）。
///
/// 縦横比の無い写真だけは、今までどおり決まった枠（1枚なら 3:2、並べるなら正方形）に切って入れる。
enum EditorialLayout {

    /// 1つの段。段の幅は画面で決まるので、ここには幅の割合と比だけを持つ
    struct Row: Identifiable, Equatable {
        let photos: [Photo]
        /// それぞれの枠の縦横比（幅 ÷ 高さ）。`photos` と同じ数
        let ratios: [Double]
        /// 段の幅（すき間を除く）÷ 高さ。比の合計より大きいときは、高さを抑えて左に寄せた段（右が空く）
        let aspect: Double

        /// 先頭の写真で決める。相方が後から届いても同じ段のまま（作り直さない）
        var id: String { photos.first?.id ?? "" }

        /// 1枚だけの大きい段か（大きい絵 `detailImageURL` で読む）
        var isLarge: Bool { photos.count == 1 }

        /// 並べ方だけ（写真の中身は要らない・`PhotoRowLayout`）
        var shape: Shape { Shape(ratios: ratios, aspect: aspect) }

        /// 段の高さ
        func height(width: Double, gap: Double) -> Double { shape.height(width: width, gap: gap) }
    }

    /// 段の並べ方。投稿した写真にも、端末の写真（`pickRows`）にも使う
    struct Shape: Equatable {
        let ratios: [Double]
        let aspect: Double

        func height(width: Double, gap: Double) -> Double {
            guard aspect > 0 else { return 0 }
            return max(width - gap * Double(ratios.count - 1), 0) / aspect
        }
    }

    /// 端末の写真の段（載せる写真を選ぶ画面・`TripDraftSectionView`）
    struct PickRow: Identifiable, Equatable {
        let ids: [String]
        let shape: Shape
        var id: String { ids.first ?? "" }
    }

    // MARK: - ホーム

    /// ホームの組み: **大きく1枚 → 2枚 の繰り返し**。大きい段に縦長が来たら、次の写真と並べる
    static func homeRows(_ photos: [Photo]) -> [Row] {
        var rows: [Row] = []
        var rest = photos[...]
        while let first = rest.first {
            let big = rows.count.isMultiple(of: 2)
            let standsAlone = big && soloRatio(first) >= 1
            if !standsAlone, let second = rest.dropFirst().first,
               fits([pairedRatio(first), pairedRatio(second)], maxSum: homeMaxSum, minShare: homeMinShare) {
                rows.append(row([first, second], minAspect: minAspect))
                rest = rest.dropFirst(2)
            } else {
                rows.append(row([first], minAspect: minAspect))
                rest = rest.dropFirst()
            }
        }
        return rows
    }

    /// ホームの組みで、最後の1枚が**相方を待っているか**（次の写真が届くと2枚の段に組み直される）
    static func lastWaitsForPartner(_ photos: [Photo]) -> Bool {
        let rows = homeRows(photos)
        guard let last = rows.last, let photo = last.photos.first, last.photos.count == 1 else { return false }
        let standsAlone = (rows.count - 1).isMultiple(of: 2) && soloRatio(photo) >= 1
        return !standsAlone
    }

    // MARK: - 一覧（いいね、検索の結果、タグ、撮影地 など）

    /// 一覧の組み: **先頭が横長なら大きく1枚。あとは高さが約 175 以下になるまで詰めて、1段に2枚か3枚**
    static func listRows(_ photos: [Photo]) -> [Row] {
        var rows: [Row] = []
        var rest = photos[...]
        if let lead = rest.first, soloRatio(lead) >= 1 {
            rows.append(row([lead], minAspect: listSoloMinAspect))
            rest = rest.dropFirst()
        }
        while !rest.isEmpty {
            let picked = Array(rest.prefix(listCount(rest.prefix(listMaxPerRow).map(pairedRatio)[...], .regular, maxSum: listMaxSum)))
            rest = rest.dropFirst(picked.count)
            rows.append(row(picked, minAspect: picked.count == 1 ? listSoloMinAspect : minAspect))
        }
        return rows
    }

    /// 一覧の次の段に入れる枚数（`ratios` は残りの写真の比・先頭から）。1枚は必ず入れる
    private static func listCount(_ ratios: ArraySlice<Double>, _ density: Density, maxSum: Double) -> Int {
        var count = min(1, ratios.count)
        while count < min(density.perRow, ratios.count), ratios.prefix(count).reduce(0, +) < density.stopSum,
              fits(Array(ratios.prefix(count + 1)), maxSum: maxSum, minShare: listMinShare) {
            count += 1
        }
        return count
    }

    /// 載せる写真を選ぶ画面の組み: 一覧と同じ詰め方で、大きな1枚は置かない。1枚だけの段も背を抑えて左に寄せる
    /// （何十枚もある旅で、下の場所まで長く送らせない）。比の分からない写真は正方形の枠
    static func pickRows(_ ids: [String], ratios: [String: Double]) -> [PickRow] {
        var rest = ids[...]
        return evenShapes(ids.map { ratios[$0].flatMap { $0 > 0 ? $0 : nil } ?? 1 }, .regular).map { shape in
            defer { rest = rest.dropFirst(shape.ratios.count) }
            return PickRow(ids: Array(rest.prefix(shape.ratios.count)), shape: shape)
        }
    }

    // MARK: - 小さめの格子（マイページ、保存、グループのアルバム など）

    /// 1段の詰め方
    struct Density: Equatable {
        /// 1段の枚数の上限
        let perRow: Int
        /// 比の合計がここまで来たら次の段へ
        let stopSum: Double
        let maxSum: Double
        /// 満ちない段も、比の合計がこれだけある段と同じ高さに抑える（左に寄せる）
        let fillSum: Double

        static let regular = Density(perRow: listMaxPerRow, stopSum: listTargetSum, maxSum: listMaxSum, fillSum: listTargetSum)
        /// 小さい並び（1段に4枚まで）
        static let compact = Density(perRow: 4, stopSum: 6, maxSum: 8, fillSum: 3)
    }

    /// 小さめの格子の1段。先頭の段には、写真でない札（下書き）を1つ置ける
    struct EvenRow: Identifiable, Equatable {
        let photos: [Photo]
        let shape: Shape
        let hasLead: Bool

        var id: String { hasLead ? "lead" : photos.first?.id ?? "" }
        /// 1枚で幅いっぱいの横長か（大きい絵で読む）
        var isLarge: Bool { photos.count == 1 && !hasLead && shape.ratios[0] == shape.aspect }
    }

    /// 小さめの格子の組み: **並べた順に左から右へ。1段の高さをそろえ、大きな1枚は置かない**（2026-12-31）。
    /// 比の分からない写真は正方形の枠
    /// - Parameter lead: 先頭の札の縦横比
    static func evenRows(_ photos: [Photo], lead: Double? = nil, density: Density = .regular) -> [EvenRow] {
        var rest = photos[...]
        let shapes = evenShapes((lead.map { [$0] } ?? []) + photos.map(pairedRatio), density, firstMaxSum: lead.map { _ in leadMaxSum })
        return shapes.enumerated().map { index, shape in
            let hasLead = lead != nil && index == 0
            let count = shape.ratios.count - (hasLead ? 1 : 0)
            defer { rest = rest.dropFirst(count) }
            return EvenRow(photos: Array(rest.prefix(count)), shape: shape, hasLead: hasLead)
        }
    }

    /// 比の並びを、順番のまま段に分ける。細長い1枚だけの段は、押せる幅が残る所まで背を高くする
    static func evenShapes(_ ratios: [Double], _ density: Density, firstMaxSum: Double? = nil) -> [Shape] {
        var shapes: [Shape] = []
        var rest = ratios[...]
        while !rest.isEmpty {
            let maxSum = shapes.isEmpty ? firstMaxSum ?? density.maxSum : density.maxSum
            let row = Array(rest.prefix(listCount(rest.prefix(density.perRow), density, maxSum: maxSum)))
            rest = rest.dropFirst(row.count)
            let sum = row.reduce(0, +)
            let slim = max((row.min() ?? 1) / listMinShare, minAspect)
            shapes.append(Shape(ratios: row, aspect: max(sum, min(density.fillSum, slim))))
        }
        return shapes
    }

    /// `expected` を一覧の組みで並べた高さに、下を帯の分だけ空けて収まる写真（空いた所に状態の帯を置く）
    static func leading(_ photos: [Photo], leavingLastRowOf expected: [Photo]) -> [Photo] {
        let room = listHeight(listRows(expected)) - bandRoom
        var fitted: [Row] = []
        for next in listRows(photos) {
            guard listHeight(fitted + [next]) <= room else { break }
            fitted.append(next)
        }
        return fitted.flatMap(\.photos)
    }

    /// 段の幅を1とした、段とすき間の高さの合計（角の丸い一覧の寸法: 幅 370、すき間 10）
    static func listHeight(_ rows: [Row]) -> Double {
        let width = 370.0, gap = 10.0
        let heights = rows.map { $0.height(width: width, gap: gap) }
        return (heights.reduce(0, +) + gap * Double(max(rows.count - 1, 0))) / width
    }

    // MARK: - 決まり

    /// 段の高さは幅の 1.25 倍まで（縦長が1枚だけ残っても、写真の全体が画面に入る）
    static let minAspect = 0.8
    /// ホームで並べる2枚の比の合計の上限と、狭いほうの幅の割合の下限。横に細長い写真と並べると、段が低くなりすぎて
    /// いいねの丸と印が入らない。そのときは並べずに1枚ずつ見せる
    static let homeMaxSum = 3.8
    static let homeMinShare = 0.2
    /// 一覧の段が満ちる比の合計（幅 390 で高さ約 175）
    static let listTargetSum = 2.2
    static let listMaxPerRow = 3
    static let listMaxSum = 4.4
    static let listMinShare = 0.12
    /// 下書きの札がある段の比の合計の上限（札の字と件数が入る幅を残す）
    static let leadMaxSum = 3.2
    /// 一覧で1枚だけの段の高さは、幅の 0.8 倍まで（横長と正方形は幅いっぱい）
    static let listSoloMinAspect = 1.25
    /// 状態の帯を置く高さ（段の幅を1とした割合）
    static let bandRoom = 0.37

    private static func row(_ photos: [Photo], minAspect: Double) -> Row {
        let ratios = photos.count == 1 ? photos.map(soloRatio) : photos.map(pairedRatio)
        let sum = ratios.reduce(0, +)
        // 横長と正方形の1枚は、いつも幅いっぱい
        let fills = photos.count == 1 && sum >= 1
        return Row(photos: photos, ratios: ratios, aspect: fills ? sum : max(sum, minAspect))
    }

    /// 1枚だけの段での比。縦横比が無ければ 3:2 の枠
    private static func soloRatio(_ photo: Photo) -> Double { photo.aspectRatio ?? 1.5 }

    /// 並べる段での比。縦横比が無ければ正方形の枠
    private static func pairedRatio(_ photo: Photo) -> Double { photo.aspectRatio ?? 1 }

    private static func fits(_ ratios: [Double], maxSum: Double, minShare: Double) -> Bool {
        let sum = ratios.reduce(0, +)
        guard sum > 0, sum <= maxSum, let narrowest = ratios.min() else { return false }
        return narrowest / sum >= minShare
    }
}
