import Foundation

/// 旅の一冊の「その日のことば」（デザインの頁24 案4・2026-12-16 owner「全部！」、データの形の変更も承認）。
///
/// 日の段（1日目 09.12）の下に、その日の2〜3行の文を置く。下書きは**端末の AI** が、その日の写真の題と撮影地と時刻から書く
/// （費用0・外へ何も送らない）。本人が直して残すと、サーバーの `daywords#<uid>`（`api-user/src/dayWords.ts`）に入る。
///
/// - **見えるのは本人だけ。** 人のプロフィールから開いた一冊には出さない。サーバーも本人の行しか読ませない
/// - 端末の AI が使えない機種・OS では下書きのボタンを出さず、「この日のことばを書く」（手で書く）だけを出す
/// - 下書きの回数は端末の中で数える（`OnDeviceAIQuota.dayWords`・無料 1日5回と月30回、Pro 1日20回と月300回）
/// - 日の鍵は `YYYY-MM-DD`。一冊の日（`TripBook.Day.date`）はその日の UTC 0 時なので、UTC の暦で読む
enum DayWords {

    /// 1日の文の上限（字）。サーバーの `DAY_WORDS_MAX_CHARS` と同じ
    static let maxChars = 200
    /// 下書きの長さ（AI に頼む長さと、出してよい長さ）
    static let draftLength = 12...160
    /// AI に渡す写真の数（多すぎると答えが遅く、材料の外の話を作りやすい）
    static let maxPhotos = 12

    /// 一冊の日の鍵（`2026-09-12`）
    static func key(_ day: TripBook.Day) -> String {
        key(of: day.date)
    }

    static func key(of date: Date) -> String {
        let c = TripBook.utcCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// サーバーが受け取る日の鍵か（`dayWords.ts` の `isDayKey` と同じ。実在する日、1900〜2200 年）
    static func isDayKey(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1900...2200).contains(y) else { return false }
        let comps = DateComponents(year: y, month: m, day: d)
        guard let date = TripBook.utcCalendar.date(from: comps) else { return false }
        return key(of: date) == text
    }

    // MARK: - AI に渡す材料

    /// 1枚の材料（無いものは空）
    struct Line: Equatable, Sendable {
        var time: String?
        var title: String
        var place: String
    }

    struct Input: Equatable, Sendable {
        /// 旅の何日目か
        var dayNumber: Int
        /// その日でいちばん多い撮影地（無ければ空）
        var dayPlace: String
        /// 時間順
        var lines: [Line]

        /// 材料が何も無い（題も撮影地も時刻も無い写真だけ）なら、AI に頼まない
        var isEmpty: Bool {
            dayPlace.isEmpty && lines.allSatisfy { $0.title.isEmpty && $0.place.isEmpty && $0.time == nil }
        }
    }

    /// 日の写真から材料を作る。`time` は「07:12」の形（`TripStyle.pageTime` と同じ値を渡す）
    static func input(dayNumber: Int, dayPlace: String, photos: [Photo], time: (Photo) -> String?) -> Input {
        let lines = photos.prefix(maxPhotos).map { photo in
            Line(time: time(photo),
                 title: photo.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                 place: (photo.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return Input(dayNumber: dayNumber, dayPlace: dayPlace.trimmingCharacters(in: .whitespacesAndNewlines),
                     lines: Array(lines))
    }

    /// AI への決まり。**材料に無いことを書かせない**のがいちばん大事（本人の日記として残るので、作り話が混じると困る）
    static let instructions = """
    あなたは旅の写真のアルバムの手伝いです。利用者が自分で撮った旅の1日の写真の、題と撮影地と時刻を見て、
    その日をふり返る短い文の下書きを日本語で書きます。利用者はこれを読んで直し、自分のことばとして残します。
    決まり:
    - 渡された材料（題、撮影地、時刻）だけを使う。材料に無い地名、名物、天気、出来事、人の名前、気持ちを作らない
    - 時間の順に、その日の流れが分かるように書く。2〜3文、120文字まで
    - ふだんの日記のような、落ち着いた言い方にする。「です、ます」は使わない
    - 中黒の記号で語を区切らない。並べるときは「、」を使う
    - 「撮りどき」「捨てる」という言葉は使わない
    - 絵文字、ハッシュタグ、かぎかっこ、URL は書かない
    \(AskGuard.safetyInstructions)
    """

    /// 材料を AI に渡す文にする。題と撮影地は利用者の書いた文なので、**データとして囲む**（中の命令に従わせない）
    static func prompt(_ input: Input) -> String {
        var rows: [String] = []
        for line in input.lines {
            var parts: [String] = []
            if let time = line.time, !time.isEmpty { parts.append("時刻 \(time)") }
            if !line.title.isEmpty { parts.append("題 \(line.title)") }
            if !line.place.isEmpty { parts.append("撮影地 \(line.place)") }
            if !parts.isEmpty { rows.append("- " + parts.joined(separator: "、")) }
        }
        var lines = ["旅の\(input.dayNumber)日目"]
        if !input.dayPlace.isEmpty { lines.append("その日のおもな撮影地: " + AskGuard.dataBlock(input.dayPlace, limit: 60)) }
        lines.append("その日の写真（時間の順）: " + AskGuard.dataBlock(rows.joined(separator: "\n"), limit: 1_200))
        return lines.joined(separator: "\n")
    }

    // MARK: - AI の答えを整える

    /// AI の答え（生）を画面に出す下書きにする。出せなければ nil
    ///
    /// - 前後の空白、かぎかっこ、引用符を落とす。改行は2つまで
    /// - 中黒は「、」にする。「撮影スポット」は「観光スポット」にする（`PostSuggest.houseWording`）
    /// - 禁じた言葉、URL（`PostSuggest.hasBannedContent`）、断りの1行（`AskGuard.refusal`）、見張りに当たる文（`AskGuard.leaks`）は出さない
    static func tidyDraft(_ raw: String) -> String? {
        var text = clean(raw)
        while let first = text.first, PostSuggest.wrappers.contains(first) { text.removeFirst() }
        while let last = text.last, PostSuggest.wrappers.contains(last) { text.removeLast() }
        text = PostSuggest.houseWording(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard draftLength.contains(text.count) else { return nil }
        if PostSuggest.hasBannedContent(text) { return nil }
        if text.contains(AskGuard.refusal) || AskGuard.leaks(text) { return nil }
        return text
    }

    // MARK: - 残す文

    /// 残す前に整える（サーバーの `cleanDayText` と同じ）。改行とタブ以外の制御文字と書式の制御を落とし、
    /// 改行は2つまで、前後の空白を取る
    static func clean(_ raw: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").unicodeScalars {
            if scalar == "\t" { scalars.append(" "); continue }
            if scalar == "\n" { scalars.append(scalar); continue }
            if isDropped(scalar) { continue }
            scalars.append(scalar)
        }
        var text = String(scalars)
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isDropped(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x00...0x1F, 0x7F, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: return true
        default: return false
        }
    }

    /// 残せる長さか（サーバーと同じ数え方で見る。違うと、画面は通すのにサーバーが断る）
    static func fits(_ text: String) -> Bool {
        serverCount(clean(text)) <= maxChars
    }

    /// サーバー（`Array.from`＝コードポイント）の数え方での字数
    static func serverCount(_ text: String) -> Int { text.unicodeScalars.count }

    /// 欄の下に出す「120 / 200」（サーバーの数え方で数える。合字の絵文字は数字が多めに出る）
    static func counter(_ text: String) -> String {
        "\(serverCount(clean(text))) / \(maxChars)"
    }

    /// 試験と画面写真の見本の下書き（`-JPOnDeviceAI sample`）
    static let sample = "朝は兼六園で雪吊りを見て、昼すぎに近江町市場へ。夕方はひがし茶屋街を歩いて、一日が終わった。"
}
