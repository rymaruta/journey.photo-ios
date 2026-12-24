import Foundation

/// 観光スポットの「行く前に」（`SpotBody.visit`・Web の `lib/data/spotVisitFactsCore.ts` の `SpotVisitFactsView`）。
///
/// 施設、自治体、観光協会の公式の頁で読んだ事実（時間、料金、行き方、駐車場、撮影の決まり、見頃）。
/// 🔴 **出典（https の URL、題、読んだ日）と文のそろわない行は読まない。** 出典の無い事実を画面に置かない（`SpotBody` と同じ）。
/// 壊れた1行はその1行だけ落とし、1行も残らなければ `nil`（節ごと出さない）。
struct SpotVisit: Decodable, Equatable {

    struct Fact: Equatable {
        let text: String
        let url: URL
        let title: String
        /// 公式の頁を読んだ日（`YYYY-MM-DD`）
        let readAt: String
    }

    /// 画面の1行のまとまり（左に名前、右に文）。**この並びで出す**
    enum Kind: String, CaseIterable {
        case hours, fees, access, parking, photo, season
    }

    struct Group: Equatable, Identifiable {
        let kind: Kind
        let facts: [Fact]
        var id: Kind { kind }
    }

    /// 事実のあるまとまりだけ（空のまとまりは入らない）
    let groups: [Group]

    /// 事実を読んだ公式の頁（同じ頁は1回だけ、画面に出る順）
    var sources: [Fact] {
        var seen = Set<URL>()
        return groups.flatMap(\.facts).filter { seen.insert($0.url).inserted }
    }

    /// 確かめた日。頁ごとに違うときは**いちばん古い日**（新しい方を言うと、古い行まで最近確かめたように読める）
    var checkedDay: String? { groups.flatMap(\.facts).map(\.readAt).min() }

    /// 同じサイトの頁へのリンクが、もう並んでいるか。並んでいれば「公式サイト」のリンクを重ねない。
    /// 出典が観光協会だけの所では false（施設の公式サイトへの道を残す）
    func links(to site: URL) -> Bool {
        func bare(_ url: URL) -> String? {
            guard let host = url.host?.lowercased() else { return nil }
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        guard let host = bare(site) else { return false }
        return sources.contains { bare($0.url) == host }
    }

    /// 1行の生の形。`subject` は見頃の対象（「桜」）
    private struct Raw: Decodable {
        let text: String
        let url: String
        let title: String
        let readAt: String
        let subject: String?
    }

    private enum Keys: String, CodingKey { case hours, fees, access, parking, photoRules, bestSeasons }
    private enum RuleKeys: String, CodingKey { case tripod, selfieStick, drone, notes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        func list(_ key: Keys) -> [Raw] {
            ((try? c.decode([Lenient<Raw>].self, forKey: key)) ?? []).compactMap(\.value)
        }
        var photo: [Fact] = []
        if let rules = try? c.nestedContainer(keyedBy: RuleKeys.self, forKey: .photoRules) {
            func rule(_ key: RuleKeys, _ name: String, _ words: [String]) -> Fact? {
                (try? rules.decode(Raw.self, forKey: key)).flatMap { Self.fact($0, name: name, words: words) }
            }
            photo = [rule(.tripod, "三脚", ["三脚"]),
                     rule(.selfieStick, "自撮り棒", ["自撮り棒", "セルフィースティック"]),
                     rule(.drone, "ドローン", ["ドローン", "無人航空機"])].compactMap { $0 }
            photo += ((try? rules.decode([Lenient<Raw>].self, forKey: .notes)) ?? [])
                .compactMap(\.value).compactMap { Self.fact($0) }
        }
        let byKind: [Kind: [Fact]] = [
            .hours: list(.hours).compactMap { Self.fact($0) },
            .fees: list(.fees).compactMap { Self.fact($0) },
            .access: list(.access).compactMap { Self.fact($0) },
            .parking: [(try? c.decode(Raw.self, forKey: .parking)).flatMap { Self.fact($0) }].compactMap { $0 },
            .photo: photo,
            .season: list(.bestSeasons).compactMap { raw in
                let name = raw.subject?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return Self.fact(raw, name: name, words: name.split(separator: "・").map(String.init))
            },
        ]
        groups = Kind.allCases.compactMap { kind in
            guard let facts = byKind[kind], !facts.isEmpty else { return nil }
            return Group(kind: kind, facts: facts)
        }
    }

    /// 出典のそろった行だけを返す。**何の話かが文だけで分からないとき**（「伸ばす長さは1mまで」）は、頭に `name` を付ける
    private static func fact(_ raw: Raw, name: String = "", words: [String] = []) -> Fact? {
        let text = raw.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = raw.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !title.isEmpty, TakenDay.ymd(raw.readAt) != nil,
              let url = URL(string: raw.url), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        let named = name.isEmpty || words.contains { text.contains($0) }
        return Fact(text: named ? text : "\(name): \(text)", url: url, title: title, readAt: String(raw.readAt.prefix(10)))
    }
}

/// 「行く前に」の言い方
enum SpotVisitText {

    static var title: String { L("行く前に", "Before you go") }

    /// 左の名前。狭い柱に入る短い字
    static func label(_ kind: SpotVisit.Kind) -> String {
        switch kind {
        case .hours: return L("時間", "Hours")
        case .fees: return L("料金", "Fees")
        case .access: return L("行き方", "Access")
        case .parking: return L("駐車場", "Parking")
        case .photo: return L("撮影", "Photos")
        case .season: return L("見頃", "Season")
        }
    }

    /// 札の下の1行。確かめた日と、変わることがあること。日付が読めなければ nil
    static func checkedNote(_ visit: SpotVisit) -> String? {
        guard let (y, m, d) = TakenDay.ymd(visit.checkedDay) else { return nil }
        return L("公式サイトで\(y)年\(m)月\(d)日に確かめた内容です。変わることがあるので、行く前にもう一度ご覧ください。",
                 "Checked on the official site on \(TakenDay.monthName(m)) \(d), \(y). Details can change, so please look again before you go.")
    }
}
