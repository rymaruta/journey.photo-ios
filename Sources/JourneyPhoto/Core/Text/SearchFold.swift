import Foundation

/// **探すの言葉の揺れをそろえる**（最高の案「新しい案」2・2026-12-21 ひゃんさん「まかせる」）。
///
/// 探すは大文字小文字と全角半角しかそろえていなかった。観光スポットの読みはひらがなで持つ（`OfficialSpot.reading`）ので、
/// 「キヨミズデラ」と打つと読みに当たらず、「霞ヶ浦」と「霞ケ浦」も別の字として外れていた。0件の画面の一手は
/// 「地図で撮影地を探す」だけで、地図も同じ語で探すので、そこでも0件になっていた。
///
/// - カタカナはひらがなにそろえる（読みはひらがな）。半角カナは先に全角にしておくこと（NFKC か `widthInsensitive`）
/// - 「ヶ」「ヵ」（小さいケ・カ）は「け」「か」に。地名の「ヶ」と「ケ」が揺れる（霞ヶ浦と霞ケ浦、関ヶ原と関ケ原）
/// - 長音「ー」と濁点はそのまま（意味が変わる）
enum SearchFold {

    /// カタカナをひらがなに、「ヶ」「ヵ」を「け」「か」に（ほかの字はそのまま）
    static func kana(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        out.reserveCapacity(text.unicodeScalars.count)
        for u in text.unicodeScalars {
            switch u.value {
            case 0x30F6, 0x3096: out.append("け")   // ヶ・ゖ
            case 0x30F5, 0x3095: out.append("か")   // ヵ・ゕ
            case 0x30A1...0x30F4:                   // ァ〜ヴ → ぁ〜ゔ
                out.append(Unicode.Scalar(u.value - 0x60) ?? u)
            case 0x30FD, 0x30FE:                    // ヽヾ → ゝゞ
                out.append(Unicode.Scalar(u.value - 0x60) ?? u)
            default:
                out.append(u)
            }
        }
        return String(out)
    }

    /// 写真を当てる字（`PhotoQuery.match`・`SearchScope`・地図の撮影地）: 大文字小文字、全角半角、かな、ヶ。
    /// 先に NFKC を通す（半角の「ｽﾞ」を「ズ」1字にしてから、ひらがなにそろえる）
    static func loose(_ text: String) -> String {
        kana(text.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil))
    }

    /// 空白を外した形（「清水 寺」で「清水寺」に当てる）
    static func compact(_ text: String) -> String {
        text.filter { !$0.isWhitespace }
    }
}

/// **0件のときの「もしかして」**（最高の案「新しい案」2）。観光スポットの名前と読みから、打った語に近いものを3件まで。
///
/// 近さは2字ずつの組（バイグラム）の重なり（ダイス係数）。打ち間違い1字（「金閣時」→ 金閣寺）や、送り仮名の揺れくらいなら当たり、
/// まったく別の語は出さない（`threshold`）。名前に語が丸ごと入っている行は、探すの本体がもう当てているので、ここには来ない。
enum SpotSuggest {

    static let limit = 3
    /// これより遠いものは出さない（0〜1・1 が同じ）
    static let threshold = 0.5

    /// 近い順（同じ近さなら渡された順）。語が2字に届かなければ空
    static func closest(query: String, spots: [OfficialSpot], limit: Int = limit) -> [OfficialSpot] {
        let needle = bigrams(OfficialSpotIndex.spotName(query))
        guard !needle.isEmpty, limit > 0, !spots.isEmpty else { return [] }
        let meant = Self.meant(query: query, spots: spots, limit: limit)
        // 次の字が打たれて取り消された回は、続きを数えない
        if Task.isCancelled { return [] }
        var scored: [(score: Double, index: Int)] = []
        for (i, spot) in spots.enumerated() {
            if i % 512 == 0, Task.isCancelled { return [] }
            let best = [spot.name, spot.reading].compactMap { $0 }
                .map { dice(needle, bigrams(OfficialSpotIndex.spotName($0))) }
                .max() ?? 0
            if best >= threshold { scored.append((best, i)) }
        }
        let near = scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .prefix(limit).map { spots[$0.index] }
        return Array((meant + near.filter { n in !meant.contains { $0.spotId == n.spotId } }).prefix(limit))
    }

    /// 画面で覚える答え。語が変わったら前の答えは出さない（`spots(for:)`）
    struct Found: Equatable {
        var query = ""
        var spots: [OfficialSpot] = []

        func spots(for query: String) -> [OfficialSpot] { query == self.query ? spots : [] }
    }

    /// 欄に打っている途中の画面で、探し始めるまで待つ間（続けて打っている間は数えない）
    static let typingPause: Duration = .milliseconds(300)

    /// `closest` を主スレッドの外で数える。語が変わって取り消された回は nil（裏の計算も止める）
    static func find(query: String, spots: [OfficialSpot], after pause: Duration = .zero) async -> Found? {
        if pause > .zero { try? await Task.sleep(for: pause) }
        guard !Task.isCancelled else { return nil }
        let work = Task.detached(priority: .userInitiated) { closest(query: query, spots: spots) }
        let found = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        return Task.isCancelled ? nil : Found(query: query, spots: found)
    }

    /// 1つに決まる打ち間違い（`AskTypo`。「AI に聞く」と同じ決まり）なら、その所か、その種類の所（「鍾乳胴」→ 鍾乳洞）
    private static func meant(query: String, spots: [OfficialSpot], limit: Int) -> [OfficialSpot] {
        let spots = spots.filter { !$0.isDraft }
        guard let index = AskSpotIndexCache.index(for: spots, isCancelled: { Task.isCancelled }), !Task.isCancelled,
              let target = AskTypo.target(of: query, index: index) else { return [] }
        let hits: [OfficialSpot]
        switch target.kind {
        case .spots(let rows): hits = rows.map { spots[$0] }
        case .topic(let topic): hits = spots.filter { AskSearch.isAbout(topic, $0) && !$0.isAbroad }
        case .prefecture(let place): hits = spots.filter(place.contains)
        }
        // よく知られた所から（同じなら台帳の順）
        return hits.enumerated().sorted { (-($0.element.fame?.value ?? 0), $0.offset) < (-($1.element.fame?.value ?? 0), $1.offset) }
            .prefix(limit).map(\.element)
    }

    /// 2字ずつの組（重なりを数えるので多重集合）
    static func bigrams(_ text: String) -> [String: Int] {
        let chars = Array(text)
        guard chars.count >= 2 else { return [:] }
        var out: [String: Int] = [:]
        for i in 0..<(chars.count - 1) { out[String(chars[i...i + 1]), default: 0] += 1 }
        return out
    }

    /// ダイス係数（2 × 重なり ÷ 両方の数）
    static func dice(_ a: [String: Int], _ b: [String: Int]) -> Double {
        let total = a.values.reduce(0, +) + b.values.reduce(0, +)
        guard total > 0 else { return 0 }
        let shared = a.reduce(0) { sum, pair in sum + min(pair.value, b[pair.key] ?? 0) }
        return 2 * Double(shared) / Double(total)
    }

    /// 「もしかして」の字
    static var heading: String { L("もしかして", "Did you mean") }
}
