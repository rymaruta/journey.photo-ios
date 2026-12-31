import Foundation

/// 撮影地の突き合わせ。**Web と同じ規則・同じ向き**。
///
/// 🔴 **向きが要る。** アプリは対称に見ていた
/// （`location.contains(needle) || needle.contains(location)`）が、
/// Web は 2026 年に**その対称版を名指しで捨てている**
/// （`lib/utils/related.ts` の `photoIsInLocation`）:
///
///     ページ「フィンランド」            ← 写真「ヘルシンキ, フィンランド」  ○
///     ページ「ヘルシンキ, フィンランド」← 写真「フィンランド」              ✗
///
/// 対称のままだと**広い場所の写真が狭いページに載る**。Web の実測では
/// `/location/ロヴァニエミ,-フィンランド` が7枚を並べていた（実際に
/// ロヴァニエミで撮ったのは1枚）。
///
/// アプリでも run 55 の実機の絵に出ていた:
///
///  - 「フランス ヴェルサイユ」のスポットが **3枚**（実際は2枚＋
///    撮影地が「フランス」の1枚）
///  - その「フランス」が **1km 以内の近くのスポット**として並んでいた
///  - 「探す」の札は **2枚**、開いた先は **3枚**（数が食い違う）
///
/// **集めるときは向きを見る**（`photoIsIn`）。写真ページの回遊のような
/// 「近くの写真を出す」用途だけが対称でよい（`same`）——Web の
/// `sameLocation` と同じ住み分け。
enum LocationMatch {

    /// Web の `normalizeLocation`: 前後を落とし・小文字にし・**空白を全部抜く**
    static func normalized(_ value: String?) -> String {
        (value ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    /// **その写真は、この見出しのページに載るか。**
    /// 条件は「写真の撮影地が、見出しと同じか**より細かい**」。
    ///
    /// 1文字は通さない（Web と同じ）——`「都」`のような欠片が
    /// 全部の地名に当たってしまう。
    static func photoIsIn(_ photoLocation: String?, _ pageLabel: String?) -> Bool {
        let photo = normalized(photoLocation)
        let page = normalized(pageLabel)
        guard photo.count >= 2, page.count >= 2 else { return false }
        return photo == page || contains(photoLocation, pageLabel)
    }

    /// **同じ場所とみなせるか**（向きを見ない）。回遊の導線用。
    /// 集約には使わない——`photoIsIn` を使う
    static func same(_ a: String?, _ b: String?) -> Bool {
        let na = normalized(a)
        let nb = normalized(b)
        guard na.count >= 2, nb.count >= 2 else { return false }
        return na == nb || contains(a, b) || contains(b, a)
    }

    // MARK: - 「名前として含む」（2026-09-30・Web の `locationContains` と同じ規則）
    //
    // 🔴 以前は字の包含（`photo.contains(page)`）だった。蔵王キツネ村の撮影地は
    // 「蔵王キツネ村, 南蔵王七ヶ宿線, **福岡**八宮, 白石市, 宮城県, …」で、
    // 宮城県白石市の大字「福岡八宮」の中の「福岡」に当たり、**「福岡」の撮影地に
    // 載っていた**。語（「,」「、」空白・括弧で区切った欠片）の中で、前後が
    // 語の端か行政区分の字（都道府県市区町村郡）のときだけ「名前として含む」とする:
    //
    //     「宮城県」の中の「宮城」   ○   「東京都 渋谷区」の中の「東京」 ○
    //     「福岡八宮」の中の「福岡」 ✗   「東京都」の中の「京都」       ✗

    private static let adminSuffix: Set<Character> = ["都", "道", "府", "県", "市", "区", "町", "村", "郡"]

    /// 撮影地を語に割る（「,」「、」空白・括弧で区切る。小文字にそろえる）
    private static func tokens(_ value: String?) -> [[Character]] {
        let separators = CharacterSet(charactersIn: ",、，()（）").union(.whitespacesAndNewlines)
        return (value ?? "").lowercased()
            .components(separatedBy: separators)
            .filter { !$0.isEmpty }
            .map(Array.init)
    }

    /// 語 `t` の中に名前 `l` が**名前として**入っているか
    private static func nameInToken(_ t: [Character], _ l: [Character]) -> Bool {
        guard !l.isEmpty, l.count <= t.count else { return false }
        for k in 0...(t.count - l.count) where Array(t[k..<(k + l.count)]) == l {
            let end = k + l.count
            let before = k == 0 || adminSuffix.contains(t[k - 1])
            let after = end == t.count || adminSuffix.contains(t[end]) || adminSuffix.contains(l[l.count - 1])
            if before && after { return true }
        }
        return false
    }

    /// 字 `text` の中に `name` が**名前として**入っているか（前後が端か行政区分の字）。
    /// 「東京都」の中の「京都」は ✗、「京都府」の中の「京都」は ○。
    /// `boundaries` は行政区分の字に加えて切れ目とみなす字（海外の「州」「地方」など）。
    /// 揃え方（小文字・空白など）は呼び手がそろえてから渡す
    static func nameIn(_ text: String, _ name: String, boundaries: [String] = []) -> Bool {
        guard !boundaries.isEmpty else { return nameInToken(Array(text), Array(name)) }
        let t = Array(text), l = Array(name)
        guard !l.isEmpty, l.count <= t.count else { return false }
        let marks = boundaries.map(Array.init)
        func endsWithMark(_ upTo: Int) -> Bool {
            marks.contains { m in m.count <= upTo && Array(t[(upTo - m.count)..<upTo]) == m }
        }
        func startsWithMark(_ from: Int) -> Bool {
            marks.contains { m in from + m.count <= t.count && Array(t[from..<(from + m.count)]) == m }
        }
        for k in 0...(t.count - l.count) where Array(t[k..<(k + l.count)]) == l {
            let end = k + l.count
            let before = k == 0 || adminSuffix.contains(t[k - 1]) || endsWithMark(k)
            let after = end == t.count || adminSuffix.contains(t[end]) || adminSuffix.contains(l[l.count - 1])
                || startsWithMark(end)
            if before && after { return true }
        }
        return false
    }

    /// **地図・撮影地の検索の当て方**（2026-10-07 判断）。字の部分一致（打ちかけの「Toky」・
    /// 「東京駅」の中の「東京」も当たる。Web の地図 `mapFilter.ts` の `matchesMapQuery` と同じ）だが、
    /// **行政区分の字で終わる長い名前の途中**に当たったものだけは数えない:
    ///
    ///     「東京都中央区」の中の「京都」 ✗（前に「東」があり、語は「区」で終わる）
    ///     「東京駅」の中の「東京」       ○   「富士山」の中の「富士」 ○
    ///     「東京都渋谷区」の中の「渋谷」 ○（直前が行政区分の字「都」）
    ///
    /// 語の区切りは `tokens` と同じ（「,」「、」空白・括弧）。揃え方は呼び手がそろえてから渡す
    static func looselyContains(_ text: String, _ needle: String) -> Bool {
        let t = Array(text), l = Array(needle)
        guard !l.isEmpty, l.count <= t.count else { return false }
        let separators = CharacterSet(charactersIn: ",、，()（）").union(.whitespacesAndNewlines)
        func isSeparator(_ c: Character) -> Bool {
            c.unicodeScalars.allSatisfy { separators.contains($0) }
        }
        for k in 0...(t.count - l.count) where Array(t[k..<(k + l.count)]) == l {
            // 語の頭から当たっていれば数える
            if k == 0 || isSeparator(t[k - 1]) { return true }
            // 直前が行政区分の字なら、そこで名前が切れているので数える（`nameIn` の「前」と同じ規則）。
            // 「東京都渋谷区」の「渋谷」・「香川県観音寺市」の「観音寺」（2026-10-09 まで外れていた）
            if adminSuffix.contains(t[k - 1]) { return true }
            // 語の途中なら、その語が行政区分の字で終わるときだけ外す
            var end = k + l.count
            while end < t.count, !isSeparator(t[end]) { end += 1 }
            if !adminSuffix.contains(t[end - 1]) { return true }
        }
        return false
    }

    /// `inner` の語の並びの中に、`outer` の語が**同じ順で**名前として入っているか（Web の `locationContains`）。
    ///
    /// 2026-12-30: 間に町名、郡、州が挟まってもよく、`outer` の「日本」と郵便番号は見ない。住所のまま保存した
    /// 「富士吉田市, 山梨県, 403-8601, 日本」と、短くした「富士吉田市（山梨県）」を互いに載せるため
    private static func contains(_ inner: String?, _ outer: String?) -> Bool {
        guard normalized(inner).count >= 2, normalized(outer).count >= 2 else { return false }
        let it = tokens(inner)
        let all = tokens(outer)
        let named = all.filter { !isJapanOrPostalToken($0) }
        let ot = named.isEmpty ? all : named
        guard !ot.isEmpty, ot.count <= it.count else { return false }
        var i = 0
        return ot.allSatisfy { o in
            while i < it.count, it[i] != o, !nameInToken(it[i], o) { i += 1 }
            i += 1
            return i <= it.count
        }
    }

    /// 見出しでは見ない語（Web の `/^(日本|japan|〒?\d{3}-\d{4})$/`）
    private static func isJapanOrPostalToken(_ token: [Character]) -> Bool {
        // 千枚の写真で何十万回も通るので、正規表現は使わない
        if token == ["日", "本"] || token == ["j", "a", "p", "a", "n"] { return true }
        let code = token.first == "〒" ? token.dropFirst() : token[...]
        return code.count == 8 && code.enumerated().allSatisfy { $0 == 3 ? $1 == "-" : ("0"..."9").contains($1) }
    }
}

// MARK: - 画面に出す撮影地（2026-10-11 判断）
//
// 撮影地は場所の検索（Nominatim の `display_name`）をそのまま保存しているので、
// 「蔵王キツネ村, 南蔵王七ヶ宿線, 福岡八宮, 白石市, 宮城県, 989-0733, 日本」のように
// 郵便番号・通り・国まで入る。写真の詳細の1行と「撮影スポット」の見出しで切れていた
// （画面写真 20-写真の詳細・20b-写真から撮影地へ）。
//
// **出すときだけ縮める。** 保存した値・サーバーへ送る値・突き合わせ（`photoIsIn`・
// スラッグ・地図の検索）は元の文字のまま——縮めた名前で引くと別の場所に当たる。
extension LocationMatch {

    /// 画面に出す撮影地。
    ///
    ///     「蔵王キツネ村, 南蔵王七ヶ宿線, 福岡八宮, 白石市, 宮城県, 989-0733, 日本」
    ///         → 「蔵王キツネ村（宮城県白石市）」
    ///     「Tokyo Tower, 4, Shibakoen 4-chome, Shibakoen, Minato, Tokyo, 105-0011, Japan」
    ///         → 「Tokyo Tower (Minato, Tokyo)」
    ///     「Louvre, Paris, France」→「Louvre (Paris, France)」
    ///     「金沢」「パリ, フランス」→ そのまま（人が打った短い地名は触らない）
    ///
    /// - 先頭の欠片（場所の名前）は必ず残す
    /// - 日本: 都道府県と、その手前でいちばん近い市区町村（郡は飛ばす）。国（日本）は出さない
    /// - 海外: 名前と国。欠片が「名前・街・国」の3つだけなら街も残す。
    ///   **長い住所から街は当てない**——Nominatim の並びは国ごとに違い（区・郡・州・地方…）、
    ///   当て推量で州や通りを「街」として出すより、国だけの方が嘘が無い
    /// - 郵便番号・番地（数字だけの欠片）は落とす
    /// - 「名前（市 県）」と短く保存した字も、同じ書き方（「名前（県市）」）で出す。前に長い住所で保存した写真と並んでも字が割れない
    static func display(_ raw: String?) -> String {
        guard let (name, area) = bracketed(raw) ?? address(raw) else { return (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let region = regionLine(area.filter { !isJapan($0) }) else { return name }
        return hasJapaneseScript(name + region) ? "\(name)（\(region)）" : "\(name) (\(region))"
    }

    /// どこの、を1行に。日本は大きい方から続けて「山梨県富士吉田市」、海外は「パリ、フランス」、英語は "Fujiyoshida, Yamanashi"
    static func regionLine(_ area: [String]) -> String? {
        guard let last = area.last else { return nil }
        if RegionList.prefectures.contains(last) { return area.reversed().joined() }
        return area.joined(separator: hasJapaneseScript(last) ? "、" : ", ")
    }

    /// 撮影地の欄に入れる字。「富士吉田市（山梨県）」「パリ（フランス）」"Fujiyoshida, Yamanashi"（サーバーの `placeLabel` と同じ形）。
    ///
    /// 🔴 「山梨県富士吉田市」と続けない。撮影地のページは区切りごとに同じ順で照らす（`photoIsIn`・Web の `photoIsInLocation`）ので、
    /// 続けた1語は、保存ずみの「富士吉田市, 山梨県, 日本」とまとまらない
    static func fieldText(_ name: String, area: [String]) -> String {
        // 市と県が同じ名前（"Kyoto, Kyoto"）は1度だけ
        let area = area.reduce(into: [String]()) { if $1 != name, !$0.contains($1) { $0.append($1) } }
        if area.isEmpty { return name }
        return hasJapaneseScript(name + area.joined()) ? "\(name)（\(area.joined(separator: " "))）"
            : ([name] + area).joined(separator: ", ")
    }

    /// 場所の検索の長い答え（「富士吉田市, 山梨県, 403-8601, 日本」）を、欄に入れる字にする。施設にも、どこの、を添える
    /// （名前だけだと、市と県の撮影地のページから外れ、別の所の「中央公園」と混ざり、訪れた国にも数えない）。
    /// もう短い字（"Louvre Museum, Paris, France"）と、人が打った字はそのまま返す
    static func fieldText(answer: String) -> String {
        guard let (name, area) = answerParts(answer) else { return answer }
        let parts = commaPieces(answer)
        // 今のサーバーの英語の字は、名前と、どこの3つまで
        let isLong = parts.count > 4 || parts.contains(where: isPostalOrNumber) || parts.last.map(isJapan) == true
            || hasJapaneseScript(answer)
        return isLong ? fieldText(name, area: area) : answer
    }

    /// 場所の検索の長い答えの、名前と、どこの。県が書けず国も分からなくなる所（「九州, 日本」"Yamanashi Prefecture, Japan"）には、
    /// サーバーと同じく日本を添える（無いと、訪れた国に数えない）
    static func answerParts(_ answer: String) -> (name: String, area: [String])? {
        guard let (name, area) = address(answer) else { return nil }
        guard area.isEmpty, let last = commaPieces(answer).last, isJapan(last), VisitedCountries.country(in: name) == nil else { return (name, area) }
        return (name, [last])
    }

    private static func commaPieces(_ raw: String?) -> [String] {
        (raw ?? "").components(separatedBy: CharacterSet(charactersIn: ",，、"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 「新倉山浅間公園（富士吉田市 山梨県）」「パリ（フランス）」を、名前と、どこの（小さい順）に分ける。
    /// 括弧の中の最後が県か国（「九州（日本）」も）のときだけ（「オペラ・ガルニエ（パリ）」は nil）
    static func bracketed(_ raw: String?) -> (name: String, area: [String])? {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasSuffix("）"), let open = text.lastIndex(of: "（") else { return nil }
        let name = text[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
        var area: [String] = []
        for part in text[text.index(after: open)...].dropLast().split(whereSeparator: { ",，、".contains($0) }) {
            let words = part.split { " \u{3000}".contains($0) }.map(String.init)
            for (i, word) in words.enumerated() {
                // 空白の入った海外の街の名前（「Palo Alto アメリカ合衆国」）は割らない
                if i > 0, !hasJapaneseScript(word), !hasJapaneseScript(words[i - 1]) { area[area.count - 1] += " " + word } else { area.append(word) }
            }
        }
        guard !name.isEmpty, let last = area.last, RegionList.prefectures.contains(last) || isJapan(last)
                || (!isAdministrative(last) && VisitedCountries.writtenCountry(in: last) != nil) else { return nil }
        return (name, area)
    }

    /// 撮影地を区切りごとに分ける。「富士吉田市（山梨県）」「パリ（フランス）」も、2つに分ける
    static func pieces(_ raw: String?) -> [String] {
        guard let (name, area) = bracketed(raw) else { return commaPieces(raw) }
        return commaPieces(name) + area
    }

    /// 場所の検索の答えを、名前と、どこの（小さい順）に分ける。答えの形でなければ nil
    static func address(_ raw: String?) -> (name: String, area: [String])? {
        let parts = commaPieces(raw)
        guard let last = parts.last, parts.count >= 2 else { return nil }
        let hasPostal = parts.contains(where: isPostalOrNumber)
        let endsInJapan = isJapan(last)
        // 人が打った「パリ, フランス」「金沢, 石川」「宮城県, 白石市, 蔵王キツネ村」は触らない。
        // **場所の検索の答えの形のときだけ縮める**（2026-10-11 レビュー）: 郵便番号がある・
        // 国（日本）で終わる・3つ以上で**先頭が行政区分ではない**（検索の答えは小さい順で、
        // 先頭が場所の名前。大きい順に打った文字は先頭が県や市になる）
        let startsWithName = !isAdministrative(parts[0])
        guard hasPostal || endsInJapan || (parts.count >= 3 && startsWithName) else { return nil }
        let kept = parts.filter { !isPostalOrNumber($0) }
        guard let name = kept.first else { return nil }
        let rest = Array(kept.dropFirst())

        // 日本（和文）: 都道府県＋市区町村
        if let prefIndex = rest.firstIndex(where: RegionList.prefectures.contains) {
            let pref = rest[prefIndex]
            if name == pref { return (name, []) }
            let city = rest[..<prefIndex].reversed().first { part in
                // 県と同じ字は二度出さない
                guard let tail = part.last, part != name, part != pref else { return false }
                return "市区町村".contains(tail)
            }
            return (name, [city, pref].compactMap { $0 })
        }
        let country = rest.last
        // 日本（英文）: "Miyagi Prefecture" / "Tokyo" と、その手前の市区町村。短く保存した字は県で終わる（"…, Fujiyoshida, Yamanashi"）
        let endsInPrefecture = country.map(isEnglishPrefectureName) == true
        if endsInJapan || endsInPrefecture {
            let body = endsInPrefecture ? rest[...] : rest.dropLast()
            guard let prefIndex = endsInPrefecture ? body.indices.last : body.lastIndex(where: isEnglishPrefecture) else {
                return (name, [])
            }
            let pref = shortEnglishPrefecture(body[prefIndex])
            let city = body[body.startIndex..<prefIndex].reversed().first { !isEnglishDistrict($0) }
            // **街と県が同じ名前なら1度だけ**（"Kyoto, Kyoto Prefecture" →「Kyoto」・2026-10-11 レビュー）
            var region: [String] = []
            for part in [city.map(shortEnglishPrefecture), pref].compactMap({ $0 })
            where part != name && !region.contains(part) {
                region.append(part)
            }
            return (name, region)
        }
        // 海外: 名前＋（街）＋国
        var region: [String] = []
        if rest.count == 2 { region.append(rest[0]) }
        if let country { region.append(country) }
        return (name, region.filter { $0 != name })
    }

    /// SNS共有カード専用。日本の検索住所ではスポット名・番地・通りを表示せず、
    /// 「神奈川県（横浜市）」のように行政区分だけを残す。
    /// 海外や自由入力など確実に判定できない場合は既存の表示用短縮処理を使う。
    static func shareCardDisplay(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = pieces(raw)
        guard let prefIndex = parts.lastIndex(where: RegionList.prefectures.contains) else {
            return display(raw)
        }
        let pref = parts[prefIndex]
        // Nominatim の日本語住所は細かい地名から都道府県へ並ぶ。
        // 県より手前の最後の市区町村を使い、スポット・道路名は捨てる。
        let city = parts[..<prefIndex].reversed().first { part in
            guard part != pref, let suffix = part.last else { return false }
            return "市区町村".contains(suffix)
        }
        return city.map { "\(pref)（\($0)）" } ?? pref
    }

    /// SNS 共有カードの撮影地の2行（1行目＝大きい単位、2行目＝小さい単位）。
    struct ShareCardPlace: Equatable {
        let primary: String
        let secondary: String?

        /// 描く行。2行目は括弧で包む: 日本語の字（かな・漢字）が入れば全角「（ヴェルサイユ）」、
        /// ラテン文字などだけなら半角「(Versailles)」（括弧と中身の間に空白は入れない・2026-11-04 判断）
        var lines: [String] {
            guard let secondary else { return [primary] }
            return [primary, ShareCardPlace.bracketed(secondary)]
        }

        static func bracketed(_ text: String) -> String {
            LocationMatch.hasJapaneseScript(text) ? "（\(text)）" : "(\(text))"
        }
    }

    /// SNS 共有カードの撮影地を「大きい単位／（小さい単位）」の2行に分ける（2026-11-04 owner）。
    ///
    /// 撮影地の文字の出どころは3つ（実データ: Web の photos.json の 30 件・サーバーの geocodeSearch.ts）:
    /// - 場所の検索で選んだ Nominatim の `display_name`。小さい順→国（「蔵王キツネ村, …, 白石市, 宮城県, 989-0733, 日本」
    ///   「ヴェルサイユ, Versailles, Yvelines, イル＝ド＝フランス地域圏, フランス・メトロポリテーヌ, 78000, フランス」）
    /// - 座標からの自動入力（`placeNameFromReverse`）。「市区町村, 県・州, 国」の3つ（「山中湖村, 山梨県, 日本」）
    /// - 人が打った文字（「山中湖」「パリ, フランス」「香川県 観音寺市 高屋神社」「オペラ・ガルニエ（パリ）」）
    ///
    /// 決め方:
    /// - 日本: 1行目＝都道府県、2行目＝市区町村（`shareCardDisplay` と同じ選び方。郡は飛ばす）。
    ///   県より手前（小さい順）に無ければ後ろ（人が大きい順に打った形）から。空白で区切って打った
    ///   「香川県 観音寺市 高屋神社」も同じ。英文（"…, Shiroishi, Miyagi Prefecture, …, Japan"）は県名を短くして同じ形
    /// - 海外: 1行目＝国（郵便番号・番地を除いた最後の欠片）、2行目＝いちばん小さい地名（最初の欠片）。
    ///   **文字だけでは「都市か施設か」を見分けられない**（Nominatim の種類は保存していない）。
    ///   施設を選んだ住所（「エッフェル塔, 5, …, パリ, …, フランス」）では2行目が施設の名前になる。
    ///   州・地方・「フランス本土」のような区分を都市として当てる方がずっと外れやすいので、最初の欠片にした
    /// - 1行だけ: 欠片が1つ（「山中湖」「Paris」「オペラ・ガルニエ（パリ）」「フランス ヴェルサイユ」）、
    ///   先頭が行政区分の英文など大きい順に打った形、県の無い「…, 日本」（「富士山」）
    static func shareCardPlace(_ raw: String?) -> ShareCardPlace? {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = pieces(raw)
        let kept = parts.filter { !isPostalOrNumber($0) }
        guard let first = kept.first, let last = kept.last else { return nil }

        // 日本（和文）。1つの欠片なら空白で区切った語・「県（市）」の形も見る
        var pieces = kept
        if kept.count == 1 {
            if let open = first.firstIndex(of: "（"), first.hasSuffix("）") {
                let head = String(first[..<open])
                let inner = String(first[first.index(after: open)..<first.index(before: first.endIndex)])
                if RegionList.prefectures.contains(head), !inner.isEmpty {
                    return ShareCardPlace(primary: head, secondary: inner)
                }
            }
            pieces = first.components(separatedBy: CharacterSet(charactersIn: " 　")).filter { !$0.isEmpty }
        }
        if let prefIndex = pieces.lastIndex(where: RegionList.prefectures.contains) {
            let pref = pieces[prefIndex]
            func isCity(_ part: String) -> Bool {
                guard part != pref, let tail = part.last else { return false }
                return "市区町村".contains(tail)
            }
            let city = pieces[..<prefIndex].reversed().first(where: isCity)
                ?? pieces[(prefIndex + 1)...].first(where: isCity)
            return ShareCardPlace(primary: pref, secondary: city)
        }
        guard kept.count >= 2 else { return ShareCardPlace(primary: first, secondary: nil) }
        // 日本（英文）。短く保存した字は県で終わる（"Arakurayama Sengen Park, Fujiyoshida, Yamanashi"）
        let endsInPrefecture = isEnglishPrefectureName(last)
        if isJapan(last) || endsInPrefecture {
            let body = endsInPrefecture ? kept[...] : kept.dropLast()
            guard let prefIndex = endsInPrefecture ? body.indices.last : body.lastIndex(where: isEnglishPrefecture) else {
                return ShareCardPlace(primary: first, secondary: nil)
            }
            let pref = shortEnglishPrefecture(body[prefIndex])
            // 県と同じ名の市（"Kyoto, Kyoto Prefecture"）は飛ばして、その次に小さい区を出す
            // （"…, Higashiyama Ward, Kyoto, Kyoto Prefecture, …" → Kyoto／(Higashiyama)）
            func short(_ part: String) -> String {
                for suffix in [" Ward", " City"] where part.hasSuffix(suffix) {
                    return String(part.dropLast(suffix.count))
                }
                return shortEnglishPrefecture(part)
            }
            let city = body[body.startIndex..<prefIndex].reversed()
                .filter { !isEnglishDistrict($0) && $0 != body[prefIndex] }
                .map(short)
                .first { $0 != pref }
            return ShareCardPlace(primary: pref, secondary: city)
        }
        // 大きい順に打った形（先頭が行政区分）は分けない
        guard !isAdministrative(first) else { return ShareCardPlace(primary: trimmed, secondary: nil) }
        // 海外: 国＋いちばん小さい地名
        return ShareCardPlace(primary: last, secondary: first == last ? nil : first)
    }

    /// 郵便番号・番地（数字と「-」「〒」と空白だけの欠片）
    static func isPostalOrNumber(_ part: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789-−〒 ")
        return part.unicodeScalars.contains { CharacterSet.decimalDigits.contains($0) }
            && part.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// 行政区分の欠片か（都道府県・市区町村郡で終わる和文・英文の県・国の日本）。
    /// 先頭がこれなら、人が大きい順に打った文字とみなして縮めない
    static func isAdministrative(_ part: String) -> Bool {
        if RegionList.prefectures.contains(part) || isEnglishPrefecture(part) || isJapan(part) { return true }
        guard hasJapaneseScript(part), let tail = part.last else { return false }
        return "都道府県市区町村郡".contains(tail)
    }

    static func isJapan(_ part: String) -> Bool {
        part == "日本" || part.caseInsensitiveCompare("Japan") == .orderedSame
    }

    /// 英文の都道府県（"Miyagi Prefecture"・"Tokyo"・"Hokkaido"・"Osaka"・"Kyoto"）
    static func isEnglishPrefecture(_ part: String) -> Bool {
        part.hasSuffix(" Prefecture") || ["Tokyo", "Hokkaido", "Osaka", "Kyoto"].contains(part)
    }

    /// 47都道府県の英語名そのもの（"Yamanashi"）。同じ名の市や町もあるので、住所の最後の欠片にだけ使う
    static func isEnglishPrefectureName(_ part: String) -> Bool { ShareCardMap.englishPrefectures.contains(part) }

    static func shortEnglishPrefecture(_ part: String) -> String {
        part.hasSuffix(" Prefecture") ? String(part.dropLast(" Prefecture".count)) : part
    }

    /// 英文の郡（市区町村の代わりに出さない）
    private static func isEnglishDistrict(_ part: String) -> Bool {
        part.hasSuffix(" District") || part.hasSuffix("-gun") || part.hasSuffix(" County")
    }

    /// 和文の字（かな・漢字）が入るか（雑誌の撮影地の並び `MagazineCard.placeLine` も使う）
    static func hasJapaneseScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x3040...0x30FF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value)
                || (0x3400...0x4DBF).contains(s.value)
        }
    }
}
