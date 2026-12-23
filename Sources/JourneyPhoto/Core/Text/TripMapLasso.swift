import Foundation

/// **地図を指で囲んで、中の観光スポットを旅行プランの行き先に選ぶ**（2026-12-22・案の頁「行き先を選ぶ」）。
///
/// 旅行プランを作る流れの3つ目の段「地図で囲む」（`TripMapPickView`）の決まり。マップのタブには何も足さない。
///
/// - 指の跡は画面の点で測り（押し間違いか、小さすぎるか）、中か外かは**地図の座標に直した輪**で決める
///   （x が経度、y が緯度の `CGPoint`。直すのは輪の点だけなので、7,000 を越える観光スポットを画面の点に直さなくてよい）
/// - 8 の字に描いた輪は両方の丸の中、二重になぞった輪は重なった所も中（`contains`）
/// - 選べるのは作る流れの上限（`TripPicker.pickMax`）まで。越えるときは、行きたい場所に入れている所、写真のある所、
///   輪の真ん中に近い所の順に選ぶ（`choose`）
/// - 地図に描く点は間引く（`thinned`）。**選ぶときは間引いていない全部から選ぶ**
///
/// 画面も地図の部品も読まないので値で試験する（`TripMapLassoTests`）
enum TripMapLasso {

    /// 地図の1点
    struct Dot: Identifiable, Equatable, Sendable {
        let place: TripDraft.Place
        let coords: Photo.Coords
        /// 「行きたい」の鍵（`SavedSpotKey.official`）
        let wishKey: String
        let hasPhoto: Bool

        var id: String { place.id }
        /// 地図の座標の点（x が経度、y が緯度）
        var point: CGPoint { CGPoint(x: coords.lng, y: coords.lat) }
    }

    /// 地図に置く観光スポット。日本の、公開済みの、座標のある行だけ
    static func dots(_ index: [OfficialSpot]) -> [Dot] {
        index.filter { !$0.isDraft && !$0.isAbroad }.compactMap(dot)
    }

    /// 1か所の点。座標が無ければ nil（一覧の地図 `SpotListMap` は海外の行もここから作る）
    static func dot(_ spot: OfficialSpot) -> Dot? {
        guard let coords = SavedSpotsMap.usable(spot.coords) else { return nil }
        return Dot(place: TripDraft.place(spot: spot), coords: coords,
                   wishKey: SavedSpotKey.official(spot.slug), hasPhoto: spot.hasPhoto)
    }

    // MARK: - 指の跡

    enum Stroke: Equatable {
        /// ほとんど動いていない（点を押した）
        case tap
        /// 動いたが輪が小さい（押し間違い）
        case tooSmall
        case loop
    }

    /// 押したとみなす動きの幅（pt）
    static let tapSlack: CGFloat = 10
    /// 輪とみなす一番小さい幅（pt）。押せる大きさの 44 に合わせる
    static let minLoopSide: CGFloat = 44
    /// 続く点の間の一番短い距離（pt）。これより細かい跡は足さない
    static let minStep: CGFloat = 4

    static func kind(of stroke: [CGPoint]) -> Stroke {
        guard let box = bounds(of: stroke) else { return .tap }
        let side = max(box.width, box.height)
        if side < tapSlack { return .tap }
        return side < minLoopSide || stroke.count < 3 ? .tooSmall : .loop
    }

    /// 指の跡に点を足すか（前の点から `minStep` 以上離れたら足す）
    static func extends(_ stroke: [CGPoint], with point: CGPoint) -> Bool {
        guard let last = stroke.last else { return true }
        return hypot(point.x - last.x, point.y - last.y) >= minStep
    }

    static func bounds(of points: [CGPoint]) -> CGRect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    // MARK: - 中か外か

    /// 点が輪の中か。輪の終わりは始まりとつないで閉じる。
    ///
    /// 輪が点の周りを何周するかを数え、0 でなければ中（非ゼロの規則）。線をまたぐ数の偶数と奇数で決めると、
    /// 二重になぞって重なった所が外になる
    static func contains(_ p: CGPoint, in loop: [CGPoint]) -> Bool {
        guard loop.count >= 3, var a = loop.last else { return false }
        var turns = 0
        for b in loop {
            // 辺の左にあるか（正なら左）
            let side = (b.x - a.x) * (p.y - a.y) - (p.x - a.x) * (b.y - a.y)
            if a.y <= p.y {
                if b.y > p.y, side > 0 { turns += 1 }
            } else if b.y <= p.y, side < 0 {
                turns -= 1
            }
            a = b
        }
        return turns != 0
    }

    /// 輪の中の点（並びは渡された順）。先に輪を囲む四角で落とす
    static func enclosed(_ dots: [Dot], by loop: [CGPoint]) -> [Dot] {
        guard loop.count >= 3, let box = bounds(of: loop) else { return [] }
        return dots.filter { dot in
            let p = dot.point
            return p.x >= box.minX && p.x <= box.maxX && p.y >= box.minY && p.y <= box.maxY && contains(p, in: loop)
        }
    }

    /// 経度を、`center` から ±180° の中に折り返した値（日付変更線の向こう側の点を、枠と続いた数で比べる）
    static func unwrapped(_ longitude: Double, around center: Double) -> Double {
        let gap = longitude - center
        return gap > 180 ? longitude - 360 : gap < -180 ? longitude + 360 : longitude
    }

    /// 地図に見えている範囲の点（日付変更線をまたぐ枠でも数える。海外の国の一覧の地図 `SpotListMap` も使う）
    static func visible(_ dots: [Dot], in frame: MapFraming.Frame) -> [Dot] {
        dots.filter {
            abs($0.coords.lat - frame.latitude) <= frame.latitudeSpan / 2
                && abs(unwrapped($0.coords.lng, around: frame.longitude) - frame.longitude) <= frame.longitudeSpan / 2
        }
    }

    // MARK: - 選ぶ

    struct Choice: Equatable {
        /// 新しく選ぶ点
        let added: [Dot]
        /// 上限で全部は入らなかった
        let isCut: Bool
    }

    /// 囲んだ点から、足す点を決める。もう選んである点はそのまま（数えない）。
    /// `room`（あと何か所選べるか）を越えるときは、行きたい場所に入れている所、写真のある所、`center` に近い所の順
    static func choose(_ inside: [Dot], selected: Set<String>, wished: Set<String>, center: CGPoint, room: Int) -> Choice {
        let fresh = inside.filter { !selected.contains($0.id) }
        guard fresh.count > room else { return Choice(added: fresh, isCut: false) }
        let ranked = fresh
            .map { dot in (dot: dot, rank: rank(dot, wished: wished), far: distance(dot.point, center)) }
            .sorted { ($0.rank, $0.far, $0.dot.id) < ($1.rank, $1.far, $1.dot.id) }
        return Choice(added: ranked.prefix(max(0, room)).map(\.dot), isCut: true)
    }

    /// 先に選ぶ順（0 が先）
    private static func rank(_ dot: Dot, wished: Set<String>) -> Int {
        if wished.contains(dot.wishKey) { return 0 }
        return dot.hasPhoto ? 1 : 2
    }

    /// 経度と緯度の点の間の遠さ（比べるだけ）。経度は緯度の分だけ縮める
    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(a.x - b.x) * cos(Double(b.y) * .pi / 180)
        let dy = Double(a.y - b.y)
        return dx * dx + dy * dy
    }

    // MARK: - 描く点を間引く

    /// 見えている範囲の一辺を割る升の数（1升に1点。多くても 12×12 ほどの点で済む）
    static let cellsPerSide = 10.0

    /// 地図に描く点。見えている範囲（少し外まで）を升に分け、1升に1点。`keep`（選んだ点、外したばかりの点）は必ず描く。
    ///
    /// 升は地図の座標に固定し、大きさは2倍ずつの段にする——少し動かすたびに別の点に入れ替わって見えないように
    /// - Parameter perSide: 一辺を割る升の数の目安（大きい印を置く地図は少なくする）
    static func thinned(_ dots: [Dot], in frame: MapFraming.Frame, keep: Set<String>, wished: Set<String>,
                        perSide: Double = cellsPerSide) -> [Dot] {
        let span = max(frame.latitudeSpan, frame.longitudeSpan)
        guard span > 0, span.isFinite else { return dots.filter { keep.contains($0.id) } }
        let size = pow(2, (log2(span / perSide)).rounded(.up))
        struct Cell: Hashable { let row: Int, column: Int }
        var best: [Cell: (dot: Dot, rank: Int)] = [:]
        var kept: [Dot] = []
        for dot in dots {
            if keep.contains(dot.id) {
                kept.append(dot)
                continue
            }
            let lng = unwrapped(dot.coords.lng, around: frame.longitude)
            // 端で点が急に出ないように、見えている範囲の1割外まで
            guard abs(dot.coords.lat - frame.latitude) <= frame.latitudeSpan * 0.6,
                  abs(lng - frame.longitude) <= frame.longitudeSpan * 0.6 else { continue }
            let cell = Cell(row: Int((dot.coords.lat / size).rounded(.down)), column: Int((lng / size).rounded(.down)))
            let mine = rank(dot, wished: wished)
            if let now = best[cell], (now.rank, now.dot.id) <= (mine, dot.id) { continue }
            best[cell] = (dot: dot, rank: mine)
        }
        return kept + best.values.map(\.dot).sorted { $0.id < $1.id }
    }

    // MARK: - 点を押す

    /// 押した所から一番近い点の番号（指の幅の半分の 22pt 以内）。画面の点に直せなかった点は nil で渡す
    static func nearest(to tap: CGPoint, in points: [CGPoint?], within reach: CGFloat = 22) -> Int? {
        points.indices
            .compactMap { i in points[i].map { (index: i, far: hypot($0.x - tap.x, $0.y - tap.y)) } }
            .filter { $0.far <= reach }
            .min { $0.far < $1.far }?.index
    }

    // MARK: - 地図の始まり

    /// 日本の全部が入る枠（沖縄の先島から北海道まで）
    static let japan = MapFraming.Frame(latitude: 36.2, longitude: 137.2, latitudeSpan: 20, longitudeSpan: 20)

    /// 初めに見せる範囲。選んだ所、無ければ行きたい場所の、いちばん集まっている所。どちらも無ければ日本の全部
    static func startFrame(_ dots: [Dot], selected: Set<String>, wished: Set<String>) -> MapFraming.Frame {
        let chosen = dots.filter { selected.contains($0.id) }
        let base = chosen.isEmpty ? dots.filter { wished.contains($0.wishKey) } : chosen
        guard let frame = MapFraming.frame(for: base.map { (latitude: $0.coords.lat, longitude: $0.coords.lng) }) else { return japan }
        // 1か所だけのときに寄りすぎない（周りを囲めるように、およそ 50km 四方）
        return MapFraming.Frame(latitude: frame.latitude, longitude: frame.longitude,
                                latitudeSpan: max(0.5, frame.latitudeSpan), longitudeSpan: max(0.5, frame.longitudeSpan))
    }

    // MARK: - 言葉

    static var tabTitle: String { L("地図で囲む", "Circle on map") }
    static var drawTitle: String { L("囲む", "Circle") }
    static var moveTitle: String { L("地図を動かす", "Move map") }
    static var clearTitle: String { L("やり直す", "Start over") }
    static var visibleTitle: String { L("見えている範囲の観光スポットを選ぶ", "Pick the photo spots in view") }
    static var loadingLine: String { L("観光スポットを読み込んでいます", "Loading photo spots") }

    /// 「8か所、2日でちょうどよさそう」（日数は作る流れの目安と同じ `TripDraft.suggestedDayCount`）
    static func countLine(_ count: Int) -> String {
        let days = TripDraft.suggestedDayCount(places: count)
        return L("\(count)か所、\(days)日でちょうどよさそう",
                 "\(Plural.count(count, "place")), about right for \(Plural.count(days, "day"))")
    }

    /// 地図の下の小さい1行に出す知らせ
    enum Note: Equatable {
        case tooSmall
        case nothingInside
        case nothingInView
        case cut
        case full
        case added(String)
        case removed(String)

        var text: String {
            switch self {
            case .tooSmall: return L("もう少し大きく囲んでください", "Draw a bigger circle.")
            case .nothingInside:
                return L("囲んだ中に観光スポットはありません", "No photo spots inside that circle.")
            case .nothingInView:
                return L("見えている範囲に観光スポットはありません", "No photo spots in view.")
            case .cut: return L("\(TripPicker.pickMax)か所まで選びました", "Picked up to the \(TripPicker.pickMax)-place limit.")
            case .full:
                return L("選べるのは\(TripPicker.pickMax)か所までです", "You can pick up to \(TripPicker.pickMax) places.")
            case .added(let name): return L("「\(name)」を足しました", "Added \(name)")
            case .removed(let name): return L("「\(name)」を外しました", "Removed \(name)")
            }
        }
    }

    /// 小さい1行。知らせがあればそれ、無ければ次にすること。`hasPicked` はこの地図で選んだ所があるか
    /// （行きたい場所のタブで選んだだけの人には、まず囲み方を言う）
    static func guideLine(hasPicked: Bool, isDrawing: Bool, note: Note?) -> String {
        if let note { return note.text }
        if hasPicked { return L("要らない場所は、押すと外れます", "Tap a spot to leave it out.") }
        return isDrawing ? L("指でぐるっと輪を描いてください", "Draw a circle with your finger.")
            : L("地図を行きたい所に合わせて「囲む」を押してください", "Move the map where you want to go, then tap Circle.")
    }
}
