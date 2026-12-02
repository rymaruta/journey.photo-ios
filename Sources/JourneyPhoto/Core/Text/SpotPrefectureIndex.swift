import Foundation

/// 観光スポットの見出しで閉じた一覧（全国・海外・`OfficialSpotIndexView`）の段と、索引の読み込みの段階（札 #524・2026-11-11）。
///
/// 県の決め方・一覧の行・名前と別名での絞り方は、地図の「リスト」と同じ `RegionList.sections`（写しを作らない）。
/// ここで足すのは、全国の並び（県を北から → 国（地域の順）→ 海外（その他）→ 分けられないもの）と、上の跳ぶチップだけ。
///
/// 2026-12-02（札 #797・案A）: 探すの「撮影スポット」の段（地方のチップと県の札・地図）をやめたので、段の札・地図の区分・
/// 表紙の決め方は消した。県の札は「場所から探す」の札（アプリに持つ写真・`PlaceCover`）に替わった。
///
/// 画面を持たない層に置いてあるので、Linux の `swift test` で確かめられる。
enum SpotPrefectureIndex {

    /// 読み込みの段階（段の「読み込み中・失敗・空」を分ける）
    enum Load: Equatable {
        case loading
        case ready
        case failed
    }

    /// 索引を読んだ結果。**取り消された回は nil**（段階を変えない）。失敗は spots が nil で `.failed`。
    /// 探すは最初の読み込み・「もう一度試す」・引き下げの3か所からこれを通す（`SearchView.loadSpotIndex`）
    // 2026-11-25（Swift 6）: 呼んだ側のアクタの上で走る（`isolation`）。画面が渡す閉包を別の糸へ送らない
    static func loaded(isolation: isolated (any Actor)? = #isolation,
                       _ fetch: () async throws -> [OfficialSpot]) async -> (spots: [OfficialSpot]?, load: Load)? {
        do {
            let spots = try await fetch()
            return (spots, .ready)
        } catch {
            if Task.isCancelled || error is CancellationError { return nil }
            return (nil, .failed)
        }
    }

    /// 一覧の段（全国の並び・観光スポットの行だけ）。**写真は県に振り分けない**（行は場所の札の行 `PlaceSpotRow` で、
    /// 写真の枚数を出さない）。県の決め方・絞り方は `RegionList.sections` のまま
    static func listSections(spots: [OfficialSpot], query: String, aliases: [String: [String]],
                             from center: Photo.Coords?) -> [RegionList.Section] {
        nationalSections(RegionList.sections(photos: [], spots: spots, query: query, aliases: aliases, from: center))
    }

    /// 全国の一覧の並び。**撮影スポットの行のある段だけ**（写真だけの段は出さない）。
    /// 県は北から、国は地域順（ヨーロッパ・北米・オセアニア・中南米・中東アフリカ・アジア。`WorldRegions`）で、地域の中は人気の順、
    /// 海外（その他）・分けられないものは最後
    static func nationalSections(_ sections: [RegionList.Section]) -> [RegionList.Section] {
        func rank(_ key: RegionList.Key) -> (Int, Int, String) {
            switch key {
            case .prefecture(let name): return (0, RegionList.prefectures.firstIndex(of: name) ?? Int.max, "")
            case .country(let name): return (1, WorldRegions.order(of: name), name)
            case .abroad: return (2, 0, "")
            case .unknown: return (3, 0, "")
            }
        }
        return sections
            .filter { !$0.spots.isEmpty }
            .sorted { rank($0.key) < rank($1.key) }
    }

    /// 全国の一覧の上の「跳ぶ」チップ: 地方（段のある地方だけ・北から）と、海外の地域（段のある地域だけ・ヨーロッパから）。
    /// 地域の表に無い国があるときだけ、最後に「海外」
    /// `target` はその地方で最初に出る段の id（`RegionList.Section.id`）
    struct Jump: Identifiable, Equatable {
        let id: String
        let title: String
        let target: String
        /// 跳ぶ先の見出しの字（読み上げの値・UI テストが着いたかを見る）
        let targetTitle: String
    }

    static func jumps(_ national: [RegionList.Section]) -> [Jump] {
        var out: [Jump] = []
        for region in PrefectureRegions.all {
            let names = Set(region.prefectures)
            if let first = national.first(where: { section in
                if case .prefecture(let name) = section.key { return names.contains(name) }
                return false
            }) {
                out.append(Jump(id: region.name, title: PrefectureRegions.displayName(region),
                                target: first.id, targetTitle: first.title))
            }
        }
        // 海外は地域ごとのチップ（ヨーロッパを先に・アジアは後ろ）。地域の表に無い国・国の分からない段は「海外」にまとめる
        for area in WorldRegions.all {
            let names = Set(area.countries)
            if let first = national.first(where: { section in
                if case .country(let name) = section.key { return names.contains(name) }
                return false
            }) {
                out.append(Jump(id: "world:" + area.name, title: L(area.name, area.english),
                                target: first.id, targetTitle: first.title))
            }
        }
        if let other = national.first(where: { section in
            switch section.key {
            case .country(let name): return WorldRegions.area(of: name) == nil
            case .abroad: return true
            default: return false
            }
        }) {
            out.append(Jump(id: "abroad", title: L("海外", "Outside Japan"), target: other.id, targetTitle: other.title))
        }
        return out
    }

}
