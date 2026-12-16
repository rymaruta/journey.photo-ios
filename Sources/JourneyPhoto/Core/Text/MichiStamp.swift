import Foundation

/// スタンプ帳の「道の駅」の段（札 #829・2026-12-06 owner「これお願い」で案の頁 v6 の案 C）。
/// 案の頁（模型。実際の画面ではない）: 札 #829 のコメントの案の頁
///
/// **紙の手帳に押した本物のスタンプを、投稿した写真から切り出して台帳の枠に押す。** 画面を持たない層
/// （Linux の `swift test` で確かめられる）。
///
/// 2026-12-06 判断（札 #829 の本文とコメント）:
/// - 駅の表はアプリに入れて配る（`michi-stations.json`・作り方は `Tools/generate-michi-stations.py`）。サーバー・DB・費用は増やさない
/// - 字を読むのは端末の中（Vision・費用0円・写真を外へ送らない・`MichiStampReader`）。読んだ字・写真の位置・日付で駅を決める（`MichiStampMatcher`）
/// - 切り出した絵と記録は**本人の端末だけ**（`MichiStampStore`）。公開・共有・保存（書き出し）の道は作らない
/// - 「道の駅」の字は段の名前と説明の文だけに使う。シンボルマークは使わない。「公式」に見える書き方をしない
/// - スタンプ帳の観光スポットの段（`StampBook`）とは別の物。硬貨・部品・Pro・順位には結ばない

// MARK: - 駅

/// 1つの駅（同梱の表の1行）
struct MichiStation: Equatable, Hashable, Identifiable, Sendable {
    /// Wikidata の Q の番号か、県と名前から作った鍵（押した記録が持つ）
    let id: String
    /// 県（`RegionList.prefectures` の綴り）
    let prefecture: String
    /// 駅の名前（「富士吉田」。「道の駅」は付けない）
    let name: String
    /// 所在地の市区町村（「南都留郡富士河口湖町」）
    let place: String
    let coords: Photo.Coords
    /// 登録年月（`YYYY-MM`）。読めなければ nil
    let since: String?
    /// 位置がおおよそ（Wikidata に無く、所在地の役所の位置で代えた駅）
    let approximate: Bool
    /// その県の一覧の何番目か（1から・台帳の枠の番号）
    let number: Int

    /// 文の中と知らせで使う呼び方（「道の駅 富士吉田」・案の頁の決まり）
    var inText: String { L("道の駅 \(name)", "\(name) roadside station") }
    /// 県と所在地（「山梨県 富士吉田市」）
    var placeLine: String { "\(prefecture) \(place)" }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// 全国の駅の表
struct MichiStations: Sendable {
    let all: [MichiStation]
    /// 一覧の日付（「令和8年9月4日」）。出典に書く
    let listAsOf: String?

    private let byId: [String: MichiStation]
    private let byPrefecture: [String: [MichiStation]]

    init(all: [MichiStation], listAsOf: String? = nil) {
        self.all = all
        self.listAsOf = listAsOf
        var byId: [String: MichiStation] = [:]
        var byPrefecture: [String: [MichiStation]] = [:]
        for station in all {
            byId[station.id] = station
            byPrefecture[station.prefecture, default: []].append(station)
        }
        self.byId = byId
        self.byPrefecture = byPrefecture
    }

    static let empty = MichiStations(all: [])

    func station(_ id: String) -> MichiStation? { byId[id] }

    /// その県の駅（一覧の順＝枠の番号の順）
    func stations(in prefecture: String) -> [MichiStation] { byPrefecture[prefecture] ?? [] }

    func total(in prefecture: String) -> Int { byPrefecture[prefecture]?.count ?? 0 }

    /// `{"source": {"listAsOf": …}, "stations": [[id, 県の番号, 名前, 所在地, 緯度, 経度, 登録年月, おおよそ], …]}` を読む。
    /// 形の合わない行は落とす
    static func parse(_ data: Data) -> MichiStations {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["stations"] as? [[Any]] else { return .empty }
        var numbers: [String: Int] = [:]
        let stations: [MichiStation] = rows.compactMap { row in
            guard row.count == 8, let id = row[0] as? String, !id.isEmpty,
                  let index = (row[1] as? NSNumber)?.intValue, RegionList.prefectures.indices.contains(index - 1),
                  let name = row[2] as? String, !name.isEmpty, let place = row[3] as? String,
                  let lat = (row[4] as? NSNumber)?.doubleValue, let lng = (row[5] as? NSNumber)?.doubleValue
            else { return nil }
            let prefecture = RegionList.prefectures[index - 1]
            numbers[prefecture, default: 0] += 1
            return MichiStation(id: id, prefecture: prefecture, name: name, place: place,
                                coords: Photo.Coords(lat: lat, lng: lng), since: row[6] as? String,
                                approximate: (row[7] as? NSNumber)?.intValue == 1, number: numbers[prefecture] ?? 1)
        }
        let source = root["source"] as? [String: Any]
        return MichiStations(all: stations, listAsOf: source?["listAsOf"] as? String)
    }

    /// アプリに同梱した表（初めて使うときに1回だけ読む）
    static let bundled: MichiStations = {
        guard let url = Bundle.main.url(forResource: "michi-stations", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return .empty }
        return parse(data)
    }()
}

// MARK: - 押した記録

/// 押した1つ（端末だけに置く）
struct MichiStampRecord: Codable, Equatable, Identifiable, Sendable {
    var stationId: String
    /// 押した日（`YYYY-MM-DD`）。写真の撮影日、無ければ押した日
    var day: String?
    var pressedAt: Date
    /// 投稿した自分の写真の id（ページから撮ったときは nil）
    var photoId: String?
    /// 切り出したスタンプの絵（置き場の中のファイル名）。無ければ写真のまま
    var stampFile: String?
    /// 撮った写真（縮めたもの・開いた画面で大きく出す）
    var photoFile: String?

    var id: String { stationId }
}

/// 台帳（押した記録の束）。**1つの駅に1つだけ**——同じ駅をもう一度押しても、前の記録を残す
/// （新しい写真にしたいときは、開いた画面の「写真を替える」）
struct MichiStampLedger: Codable, Equatable, Sendable {
    var version = 1
    var records: [MichiStampRecord] = []

    func record(_ stationId: String) -> MichiStampRecord? { records.first { $0.stationId == stationId } }

    func has(_ stationId: String) -> Bool { records.contains { $0.stationId == stationId } }

    var isEmpty: Bool { records.isEmpty }

    /// 押す。もう押してある駅は押さず false
    @discardableResult
    mutating func press(_ record: MichiStampRecord) -> Bool {
        guard !has(record.stationId) else { return false }
        records.append(record)
        return true
    }

    /// 駅を直す。先の駅がもう押してあれば直さず false
    @discardableResult
    mutating func move(_ stationId: String, to target: String) -> Bool {
        guard stationId != target, !has(target), let index = records.firstIndex(where: { $0.stationId == stationId })
        else { return false }
        records[index].stationId = target
        return true
    }

    /// 外す。外した記録を返す（絵のファイルを消すため）
    @discardableResult
    mutating func remove(_ stationId: String) -> MichiStampRecord? {
        guard let index = records.firstIndex(where: { $0.stationId == stationId }) else { return nil }
        return records.remove(at: index)
    }

    /// その県で押した数
    func count(in prefecture: String, stations: MichiStations) -> Int {
        records.filter { stations.station($0.stationId)?.prefecture == prefecture }.count
    }

    /// 押した県（北から）
    func prefectures(stations: MichiStations) -> [String] {
        let have = Set(records.compactMap { stations.station($0.stationId)?.prefecture })
        return RegionList.prefectures.filter { have.contains($0) }
    }

    /// 表にある駅の記録だけ（表を作り直して消えた駅は数えない）
    func known(_ stations: MichiStations) -> [MichiStampRecord] {
        records.filter { stations.station($0.stationId) != nil }
    }

    /// 最近押したもの（新しい順）
    func recent(_ count: Int) -> [MichiStampRecord] {
        Array(records.sorted { $0.pressedAt > $1.pressedAt }.prefix(count))
    }

    /// 台帳を開く頁: 最後に押した駅の県。まだ無ければ nil（全国の頁）
    func latestPrefecture(stations: MichiStations) -> String? {
        recent(1).first.flatMap { stations.station($0.stationId)?.prefecture }
    }
}

// MARK: - 写真の字から駅を決める

/// 写真の中で読めた1行（Vision の答え）。`box` は写真の中の位置（0〜1・左上が原点）
struct MichiOCRLine: Equatable, Sendable {
    /// 読みの候補（よい順）
    var texts: [String]
    var box: CGRect
}

/// 写真の中の1つのスタンプ
struct MichiStampFind: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// 字で駅が決まった
        case read(MichiStation)
        /// 読めなかった（「道の駅」の字はあるが駅の名前が読めない、同じ名前の駅が複数で決められない）。
        /// 候補は写真の位置と日付から（無ければ空＝県や名前から探す）
        case unread(candidates: [MichiStation])
    }

    let kind: Kind
    /// 写真の中の字の所（0〜1・左上が原点）。切り出しの元
    let box: CGRect

    var station: MichiStation? {
        if case .read(let station) = kind { return station }
        return nil
    }
}

/// 読んだ字・写真の位置・日付から駅を決める（2026-12-06 判断・案の頁「文字の読み取りについて」）。
///
/// 決め方:
/// 1. 字を整える（全角半角・空白・「道の駅」・かっこ・ヶ）。駅の名前がその行に含まれていれば、その駅
///    （いちばん長い名前を採る。「三笠」より「スタープラザ芦別」）。2字の名前は、行がほぼその名前だけのときに限る
/// 2. 同じ名前の駅が複数（「おおの」は岩手と大分）なら、写真の位置（と同じ日の写真の位置）にいちばん近い駅。
///    位置が無い・近くないときは決めず、候補として聞く
/// 3. 写真の日付より後に登録された駅は候補にしない（登録年月）
/// 4. ただの看板の写真で聞かないよう、字だけで決めるのは「道の駅」の字がある・写真の位置が駅の近く・名前が長く行のほとんど、のどれかのとき
/// 5. 「道の駅」の字があるのに駅の名前が読めない所は「読めませんでした」にし、近くの駅を候補に出す
enum MichiStampMatcher {

    /// 駅に近いとみなす距離（km・写真の位置は約1kmに丸めてある）
    static let nearKm = 3.0
    /// 同じ名前の駅を位置で決めてよい距離（km）
    static let resolveKm = 60.0
    /// 読めなかったときの候補の範囲と数
    static let candidateKm = 30.0
    static let candidateLimit = 5

    /// 突き合わせの鍵
    static func key(_ text: String) -> String {
        var s = text.precomposedStringWithCompatibilityMapping.lowercased()
        s = s.replacingOccurrences(of: "道の駅", with: "")
        // 外す字: 空白、かっこ、中黒（U+30FB・U+FF65）、句読点
        let drop = Set(" \t\n\u{3000}「」『』()（）\u{30FB}\u{FF65}.。、,\"'")
        s = String(s.filter { !drop.contains($0) })
        return s.replacingOccurrences(of: "ヶ", with: "ケ").replacingOccurrences(of: "ヵ", with: "カ")
    }

    /// 行に「道の駅」の字があるか（全角半角の揺れも見る）
    static func mentionsMichi(_ text: String) -> Bool {
        text.precomposedStringWithCompatibilityMapping.contains("道の駅")
    }

    /// その日にもう登録されていた駅か（日付が分からなければ true）
    static func opened(_ station: MichiStation, by day: String?) -> Bool {
        guard let since = station.since, let day, day.count >= 7 else { return true }
        return since <= String(day.prefix(7))
    }

    static func km(_ a: Photo.Coords, _ b: Photo.Coords) -> Double { TripAICandidates.km(a, b) }

    /// いちばん近い位置までの距離
    static func distance(_ station: MichiStation, near: [Photo.Coords]) -> Double? {
        near.map { km($0, station.coords) }.min()
    }

    /// 写真の位置の近くの駅（近い順・日付で絞る）
    static func candidates(near: [Photo.Coords], day: String?, stations: MichiStations,
                           excluding: Set<String> = []) -> [MichiStation] {
        guard !near.isEmpty else { return [] }
        return stations.all
            .filter { !excluding.contains($0.id) && opened($0, by: day) }
            .compactMap { station in distance(station, near: near).map { (station, $0) } }
            .filter { $0.1 <= candidateKm }
            .sorted { $0.1 < $1.1 }
            .prefix(candidateLimit)
            .map(\.0)
    }

    /// 写真の中のスタンプを見つける。何も無ければ空（投稿のあとに聞かない）
    /// - Parameters:
    ///   - near: 写真の位置。先頭が写真そのもの、続けて同じ日の写真の位置（家でまとめて撮ったとき）
    ///   - day: 写真の撮影日（`YYYY-MM-DD`）
    static func find(lines: [MichiOCRLine], stations: MichiStations, near: [Photo.Coords],
                     day: String?) -> [MichiStampFind] {
        let open = stations.all.filter { opened($0, by: day) }
        let keyed = open.map { (station: $0, key: key($0.name)) }.filter { $0.key.count >= 2 }
        let michiAnywhere = lines.contains { $0.texts.contains(where: mentionsMichi) }
        var reads: [(station: MichiStation, box: CGRect)] = []
        var unread: [(box: CGRect, candidates: [MichiStation])] = []
        var matchedLines = Set<Int>()

        for (index, line) in lines.enumerated() {
            guard let hit = bestMatch(line, keyed: keyed) else { continue }
            let mentions = line.texts.contains(where: mentionsMichi)
            var chosen: MichiStation?
            var ambiguous: [MichiStation] = []
            if hit.stations.count == 1 {
                chosen = hit.stations[0]
            } else {
                let ranked = hit.stations
                    .map { ($0, distance($0, near: near) ?? .infinity) }
                    .sorted { $0.1 < $1.1 }
                if ranked[0].1 <= resolveKm, ranked[0].1 < ranked[1].1 {
                    chosen = ranked[0].0
                } else {
                    ambiguous = ranked.map(\.0)
                }
            }
            if let station = chosen {
                let atStation = (distance(station, near: Array(near.prefix(1))) ?? .infinity) <= nearKm
                let longAndWhole = hit.key.count >= 5 && hit.key.count * 10 >= hit.lineKey.count * 7
                guard mentions || michiAnywhere || atStation || longAndWhole else { continue }
                matchedLines.insert(index)
                if let same = reads.firstIndex(where: { $0.station.id == station.id }) {
                    reads[same].box = reads[same].box.union(line.box)
                } else {
                    reads.append((station, line.box))
                }
            } else if !ambiguous.isEmpty, mentions || michiAnywhere {
                matchedLines.insert(index)
                unread.append((line.box, ambiguous))
            }
        }

        // 「道の駅」の字はあるのに駅が決まらなかった行（決まったスタンプの近くの行は、そのスタンプの一部とみなす）
        let readIds = Set(reads.map(\.station.id))
        for (index, line) in lines.enumerated() where !matchedLines.contains(index) {
            guard line.texts.contains(where: mentionsMichi) else { continue }
            let zone = stampZone(line.box)
            if reads.contains(where: { stampZone($0.box).intersects(line.box) || zone.intersects($0.box) }) { continue }
            if let same = unread.firstIndex(where: { stampZone($0.box).intersects(line.box) }) {
                unread[same].box = unread[same].box.union(line.box)
                continue
            }
            unread.append((line.box, candidates(near: near, day: day, stations: stations, excluding: readIds)))
        }

        let finds = reads.map { MichiStampFind(kind: .read($0.station), box: $0.box) }
            + unread.map { MichiStampFind(kind: .unread(candidates: $0.candidates), box: $0.box) }
        // 写真の中の並び（上から、同じ高さなら左から）
        return finds.sorted { a, b in
            abs(a.box.midY - b.box.midY) > 0.08 ? a.box.midY < b.box.midY : a.box.midX < b.box.midX
        }
    }

    /// 速い下読み（縮めた画像）の行に、スタンプらしい行があるか。無ければ精度の高い読み取りをしない
    /// （投稿のたびに全部の写真を大きく読まない・2026-12-06 確かめ役の指摘）。「道の駅」「駅」の字か、駅の名前らしい行
    static func worthReading(_ lines: [MichiOCRLine], stations: MichiStations) -> Bool {
        guard !lines.isEmpty else { return false }
        if lines.contains(where: { $0.texts.contains { mentionsMichi($0) || $0.contains("駅") } }) { return true }
        let keyed = stations.all.map { (station: $0, key: key($0.name)) }.filter { $0.key.count >= 2 }
        return lines.contains { bestMatch($0, keyed: keyed) != nil }
    }

    private struct Hit {
        let stations: [MichiStation]
        let key: String
        let lineKey: String
    }

    /// 1行に含まれる、いちばん長い名前の駅（同じ長さの駅は全部）。読みの候補のどれかで当たればよい
    private static func bestMatch(_ line: MichiOCRLine, keyed: [(station: MichiStation, key: String)]) -> Hit? {
        var best: Hit?
        for text in line.texts {
            let lineKey = key(text)
            guard lineKey.count >= 2 else { continue }
            let mentions = mentionsMichi(text)
            var hits = keyed.filter { item in
                guard lineKey.contains(item.key) else { return false }
                // 2字の名前（「三笠」「はが」）は、行がほぼその名前だけ（「道の駅」を除いて4字まで）のときに限る
                return item.key.count >= 3 || lineKey.count <= 4 || (mentions && lineKey.count <= 6)
            }
            if hits.isEmpty, lineKey.count >= 3 {
                // 字の一部しか読めなかった（「富士吉」）: 名前の6割以上が読めていれば、その名前の駅
                hits = keyed.filter { $0.key.contains(lineKey) && lineKey.count * 10 >= $0.key.count * 6 }
            }
            guard let longest = hits.map(\.key.count).max() else { continue }
            let top = hits.filter { $0.key.count == longest }
            if best == nil || longest > best!.key.count {
                best = Hit(stations: top.map(\.station), key: top[0].key, lineKey: lineKey)
            }
        }
        return best
    }

    /// 字の所から見たスタンプの広さ（字の高さの約3つ分を周りに広げる）。同じスタンプの行かを見るのに使う
    static func stampZone(_ box: CGRect) -> CGRect {
        let pad = max(box.height * 3, box.width * 0.4)
        return box.insetBy(dx: -pad, dy: -pad)
    }

    /// 切り出す四角（画素）。字の所を中心に、スタンプの丸や四角が入る正方形にする（2026-12-06 判断:
    /// 駅の名前の字は印の幅の5〜7割を占めることが多いので、字の幅の 1.6 倍・高さの 4 倍の大きい方。写真の外には出さない）
    static func cropRect(_ box: CGRect, imageSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let w = box.width * imageSize.width
        let h = box.height * imageSize.height
        let side = min(max(w * 1.6, h * 4, 48), imageSize.width, imageSize.height).rounded(.down)
        let cx = box.midX * imageSize.width
        let cy = box.midY * imageSize.height
        let x = min(max((cx - side / 2).rounded(), 0), imageSize.width - side)
        let y = min(max((cy - side / 2).rounded(), 0), imageSize.height - side)
        return CGRect(x: x, y: y, width: side, height: side)
    }
}

// MARK: - 聞くもの

/// 投稿のあとに聞くか、何を聞くか、何を押すか（2026-12-06 判断）。
///
/// - **もう押してある駅は聞かない**（同じ駅を2回押さない。新しい写真にしたいときは開いた画面の「写真を替える」）
/// - 同じ駅が何枚もの写真に写っていたら、最初の1つだけ聞く
/// - 聞くものが1つも無ければ、何も出さない（ふだんの投稿は今と同じ手数）
enum MichiStampAsk {

    /// 聞くスタンプ（写真の番号と、その写真の中の番号）
    static func askable(_ perPhoto: [[MichiStampFind]], pressed: Set<String>) -> [(photo: Int, find: Int)] {
        var seen = pressed
        var out: [(photo: Int, find: Int)] = []
        for (photo, finds) in perPhoto.enumerated() {
            for (index, find) in finds.enumerated() {
                if let station = find.station {
                    guard !seen.contains(station.id) else { continue }
                    seen.insert(station.id)
                }
                out.append((photo, index))
            }
        }
        return out
    }

    /// 投稿のあとに聞くか: 字で決まった駅が1つでもあるとき。「読めませんでした」だけの回は聞かない
    /// （頁から撮ったときは、撮ったのは押したいからなので聞く）
    static func asksAfterPost(_ finds: [MichiStampFind]) -> Bool {
        finds.contains { $0.station != nil }
    }

    /// 押す駅（聞いたスタンプの並び。読めて決まった駅か、選んだ駅）。決まらない行・もう押してある駅・同じ駅の2つ目は飛ばす
    /// - Parameters:
    ///   - finds: 聞いたスタンプ
    ///   - picks: 行の番号 → 選んだ駅（読めなかった行で選んだもの、読めた行で選び直したもの）
    static func pressing(_ finds: [MichiStampFind], picks: [Int: MichiStation], pressed: Set<String>)
        -> [(index: Int, station: MichiStation)] {
        var seen = pressed
        var out: [(index: Int, station: MichiStation)] = []
        for (index, find) in finds.enumerated() {
            guard let station = picks[index] ?? find.station, !seen.contains(station.id) else { continue }
            seen.insert(station.id)
            out.append((index, station))
        }
        return out
    }
}

// MARK: - 画面写真の試験の見本

/// UI テストの見本の台帳（`PreviewSession.michiStampSample`・Debug のときだけ使う）。
/// 駅は同梱の表から県と番号で引く（名前を写さない）。日付は例。絵は持たない
enum MichiStampSamples {
    /// 県・番号・押した日
    private static let rows: [(String, Int, String)] = [
        ("山梨県", 1, "2026-11-03"), ("山梨県", 4, "2026-11-03"), ("山梨県", 9, "2026-08-14"),
        ("山梨県", 13, "2026-05-02"), ("静岡県", 2, "2026-05-03"), ("長野県", 5, "2025-09-21"),
        ("北海道", 1, "2025-08-12"),
    ]

    static func ledger(stations: MichiStations) -> MichiStampLedger {
        var ledger = MichiStampLedger()
        for (offset, row) in rows.enumerated() {
            guard let station = stations.stations(in: row.0).first(where: { $0.number == row.1 }) else { continue }
            // 新しいものほど後に押した（最後に押したのは山梨県の1番）
            ledger.press(MichiStampRecord(stationId: station.id, day: row.2,
                                          pressedAt: Date(timeIntervalSince1970: 1_790_000_000 - Double(offset) * 86_400),
                                          photoId: nil, stampFile: nil, photoFile: nil))
        }
        return ledger
    }
}

// MARK: - 言葉

/// 道の駅の段の言葉（中黒で区切らない・2026-11-12 owner。「台帳」とは言わない・案の頁の決まり）
enum MichiStampText {
    /// 段の名前（スタンプ帳の中の紙の段・台帳の頁の上の題）
    static var section: String { L("道の駅", "Roadside stations") }
    static var national: String { L("全国", "All Japan") }
    /// 「3 / 21」。区切りの空白は細い空白（U+2009）。県の頁の見出しと全国のタイル（北海道の「12 / 128」が幅 44 に収まる）でそろえる
    /// 全国の「7 / 1,234」は桁を区切る（板の書き方・`PassExchange.grouped`。2026-12-06 判断: 画面写真で「1234」だった）
    static func count(_ have: Int, _ total: Int) -> String {
        "\(PassExchange.grouped(have))\u{2009}/\u{2009}\(PassExchange.grouped(total))"
    }
    /// 「3 / 21 駅」（英語は「3 / 21」。単位の後ろに空白を残さない）
    static func countWithUnit(_ have: Int, _ total: Int) -> String {
        L("\(count(have, total)) 駅", count(have, total))
    }
    static var prefectureList: String { L("県の一覧", "Prefectures") }
    static var map: String { L("地図", "Map") }
    static var mapTitle: String { L("行った道の駅", "Stations you visited") }
    static func visitedCount(_ count: Int) -> String { L("行った \(count)", "Visited \(count)") }
    static func notYetCount(_ count: Int) -> String { L("まだ \(count)", "Not yet \(count)") }
    static var mapEmpty: String {
        L("まだ行った道の駅はありません。スタンプを押すと、ここに点が立ちます",
          "No stations yet. Stamps you add show up here as dots")
    }
    static func stations(_ count: Int) -> String { L("\(count)駅", count == 1 ? "1 station" : "\(count) stations") }
    static func prefectures(_ count: Int) -> String { L("\(count)県", count == 1 ? "1 prefecture" : "\(count) prefectures") }
    /// 入口の紙の段の説明
    static var coverDetail: String {
        L("道の駅で押したスタンプを撮って投稿すると、ここに入ります", "Post a photo of a station stamp and it goes here")
    }
    static var take: String { L("撮る", "Take") }
    static var takeStamp: String { L("スタンプを撮る", "Photograph a stamp") }
    /// 各頁の下に置く断り（「公式」に見せない・案の頁の決まり）
    static var disclaimer: String {
        L("スタンプ帳はあなたにだけ見えます。\n国土交通省、全国道の駅連絡会とは関係ありません。",
          "Only you can see your stamp book.\nNot affiliated with MLIT or the national roadside station council.")
    }
    /// 全国の頁の下の出典
    static func credit(listAsOf: String?) -> String {
        let date = listAsOf.map { L("（\($0)現在）", " (as of \($0))") } ?? ""
        return L("駅の一覧: 国土交通省『道の駅』一覧\(date)を加工して作成。位置: Wikidata（CC0）",
                 "Station list: adapted from the MLIT roadside station list\(date). Locations: Wikidata (CC0)")
    }
    static var emptyHint: String {
        L("スタンプが写った写真を投稿するか撮ると、駅の枠に押されます。",
          "Post or take a photo of a stamp and it fills that station\u{2019}s frame.")
    }
    static var visited: String { L("行った県", "Visited") }
    static var notYet: String { L("まだの県", "Not yet") }
    static var previousPage: String { L("前のページ", "Previous page") }
    static var nextPage: String { L("次のページ", "Next page") }
    static func pageNumber(_ n: Int) -> String { "\(n)" }

    // 投稿のあとに聞く
    static func found(_ count: Int) -> String {
        L("スタンプが\(count)つ写っています", count == 1 ? "There\u{2019}s a stamp in your photo" : "There are \(count) stamps in your photos")
    }
    static var askPress: String { L("スタンプ帳に押しますか？", "Add to your stamp book?") }
    static var press: String { L("スタンプ帳に押す", "Add to stamp book") }
    static var skip: String { L("今回は押さない", "Not this time") }
    static var reading: String { L("スタンプを読んでいます", "Reading the stamps") }
    static var readingNote: String { L("iPhone の中で読むので、写真は送りません", "Read on your iPhone. Your photo isn\u{2019}t sent anywhere") }
    static var unreadTitle: String { L("読めませんでした", "Couldn\u{2019}t read it") }
    static var unreadNote: String { L("押した駅を選んでください", "Choose the station") }
    static var picked: String { L("選んだ駅", "You chose this") }
    static var already: String { L("もう押してあります", "Already in your book") }
    static var postedTitle: String { L("投稿しました", "Posted") }
    static var photoTitle: String { L("写っているスタンプ", "Stamps in your photo") }
    static var whichStation: String { L("どの道の駅のスタンプですか？", "Which station is this stamp from?") }
    static var nearPhoto: String { L("写真の場所の近くの駅です", "Stations near where you took the photo") }
    static var searchOther: String { L("ほかの道の駅を探す", "Find another station") }
    static var searchByName: String { L("駅の名前で探す", "Search by station name") }
    static var noClue: String { L("字が読めず、写真に場所の記録もありません", "We couldn\u{2019}t read it and the photo has no location") }
    static var searchHint: String { L("駅の名前か、県から探せます", "Search by name or choose a prefecture") }
    static var byPrefecture: String { L("県から選ぶ", "Choose a prefecture") }
    static func prefectureStations(_ prefecture: String) -> String { L("\(prefecture)の道の駅", "Stations in \(prefecture)") }
    static var noResult: String { L("その名前の駅は見つかりませんでした", "No station with that name") }
    static func pressedMany(_ count: Int) -> String {
        L("\(count)つのスタンプを押しました", "Added \(count) stamps")
    }
    static func pressedOne(_ station: MichiStation) -> String {
        L("\(station.inText)に押しました", "Added \(station.inText)")
    }
    static var unchanged: String { L("スタンプ帳は変えていません", "Your stamp book wasn\u{2019}t changed") }
    static var saveFailed: String {
        L("スタンプ帳に書けませんでした。iPhone の空きを確かめて、もう一度お試しください",
          "Couldn\u{2019}t save to your stamp book. Check your iPhone storage and try again.")
    }
    static var readFailed: String {
        L("写真を読めませんでした。別の写真でお試しください", "Couldn\u{2019}t read that photo. Try another one.")
    }
    /// 書けなかったときの文。帳を読めないから書かなかったのに「iPhone の空き」と言わない
    static func writeFailed(_ error: Error) -> String {
        if case MichiStampStore.StoreError.unreadableLedger = error {
            return L("スタンプ帳を読めないため、押せませんでした。スタンプ帳を開いて「もう一度」をお試しください",
                     "Couldn\u{2019}t stamp because your stamp book couldn\u{2019}t be loaded. Open the stamp book and try again.")
        }
        return saveFailed
    }
    /// 端末のスタンプ帳を読めなかったとき（数を「0」と見せない）。読めない間は書かないので、帳は消えていない
    static var readFailedTitle: String { L("道の駅のスタンプを読めませんでした", "Couldn\u{2019}t load your station stamps") }
    static var readFailedNote: String {
        L("押したスタンプは消えていません。もう一度お試しください", "Your stamps haven\u{2019}t been lost. Please try again.")
    }
    static var notFoundInPhoto: String {
        L("スタンプが見つかりませんでした。スタンプの所を大きく撮ってください",
          "No stamp found. Try a closer photo of the stamp.")
    }
    static var openBook: String { L("スタンプ帳を見る", "Open stamp book") }
    static var close: String { L("閉じる", "Close") }

    // 開いた画面
    static var placeLabel: String { L("場所", "Location") }
    static var pressedDay: String { L("押した日", "Stamped on") }
    static var dayPhotos: String { L("この日の旅の写真", "Your photos from this day") }
    static var noDayPhotos: String { L("この日の写真はまだありません", "No photos from this day yet") }
    static var dayPhotosFailed: String { L("この日の写真を読めませんでした", "Couldn\u{2019}t load photos from this day") }
    static var replacePhoto: String { L("写真を替える", "Replace photo") }
    static var fixStation: String { L("駅を直す", "Change station") }
    static var removeStamp: String { L("スタンプ帳から外す", "Remove from stamp book") }
    static var removeConfirm: String { L("このスタンプを外しますか？", "Remove this stamp?") }
    static var removeAction: String { L("外す", "Remove") }
    static var cancel: String { L("キャンセル", "Cancel") }
    static var removed: String { L("スタンプ帳から外しました", "Removed from your stamp book") }
    static var moved: String { L("駅を直しました", "Station changed") }
    static var replaced: String { L("写真を替えました", "Photo replaced") }
    static var approximate: String { L("位置はおおよそです", "Approximate location") }

    // 制覇・記録・次に寄れる駅・駅の札（2026-12-13）
    /// 県の駅をすべて押した印（紙の上の朱の判と、全国のタイル）
    static var completeSeal: String { L("制覇", "Complete") }
    static func completeAccessibility(_ prefecture: String) -> String {
        L("\(prefecture)の駅をすべて押しました", "All stations in \(prefecture) stamped")
    }
    static var records: String { L("記録", "Your record") }
    static var thisYear: String { L("今年", "This year") }
    static var bestDay: String { L("いちばん多く回った日", "Busiest day") }
    static var topPrefecture: String { L("いちばん押した県", "Top prefecture") }
    static var firstDay: String { L("はじめて押した日", "First stamp") }
    static var completedPrefectures: String { L("すべて押した県", "Prefectures completed") }
    static var nextStations: String { L("次に寄れる道の駅", "Stations to visit next") }
    static var fromHere: String { L("いまいる所から近い順", "Closest to where you are") }
    static func fromStation(_ station: MichiStation) -> String {
        L("最後に押した\(station.inText)から近い順", "Closest to \(station.inText), your latest stamp")
    }
    static var noneNearby: String { L("近くのまだの駅はありません", "No stations left nearby") }
    static var pressedLabel: String { L("押しました", "Stamped") }
    static var notPressed: String { L("まだ押していません", "Not stamped yet") }
    /// 「2015年4月に登録」。読めない値は nil
    static func since(_ raw: String?) -> String? {
        guard let raw, raw.count == 7, let year = Int(raw.prefix(4)), let month = Int(raw.suffix(2)), (1...12).contains(month)
        else { return nil }
        return L("\(year)年\(month)月に登録", "Registered \(TakenDay.monthName(month)) \(year)")
    }
    static var directions: String { L("経路", "Directions") }
    static var opening: String { L("開いています…", "Opening…") }
    static func directionsAccessibility(_ station: MichiStation) -> String {
        L("\(station.inText)への経路", "Directions to \(station.inText)")
    }
    static var opensInMaps: String { L("Apple のマップで開きます", "Opens in Apple Maps") }
    static func away(_ text: String) -> String { L("ここから \(text)", "\(text) away") }
    static var unknownDay: String { L("日付なし", "No date") }

    // 枠の読み上げ
    static func frameAccessibility(_ station: MichiStation, day: String?) -> String {
        if let label = TakenDay.label(day) {
            return L("\(station.number)、\(station.name)、\(label)に押しました", "\(station.number), \(station.name), stamped \(label)")
        }
        return L("\(station.number)、\(station.name)、押しました", "\(station.number), \(station.name), stamped")
    }
    static func emptyFrameAccessibility(_ station: MichiStation) -> String {
        L("\(station.number)、\(station.name)、まだ", "\(station.number), \(station.name), not yet")
    }
    static func tileAccessibility(_ prefecture: String, have: Int, total: Int) -> String {
        L("\(prefecture)、\(total)駅のうち\(have)駅", "\(prefecture), \(have) of \(total) stations")
    }
}
