import Foundation

/// 行った県マップの**画面の文言**（札 #503・提案書 第2版 04 節の言葉）。画面を持たない層に置き、
/// 禁止語・読み上げの形を Linux の `swift test` で見張る。
///
/// 言葉の決まり: 「行った県」「回数」「記録する」「外す」。**使わない**: 撮りどき・捨てる・注目スポット・
/// この場所・ガイドを見る・撮影地ガイド。写真から導く県は「撮影地」で言う。
/// 「あなたの記録」と言い、地図の数が事実とは限らない（自己申告）ことを画面でも隠さない
enum VisitedMapText {

    // MARK: - 見出し・数

    static var title: String { L("行った県", "Prefectures visited") }

    /// 「31 / 47」（2026-12-02 札 #794: 読み上げ・旅の記録の札・スタンプ帳の「3 / 68」と同じく、/ の前後に空き）
    static func ratio(_ visited: Int) -> String { "\(visited) / \(VisitedPrefectures.total)" }

    /// 入口の札の読み上げ（「行った県、31 / 47、スタンプ 12」）。スタンプの数が無ければ言わない
    static func entryAccessibility(_ visited: Int, stamps: Int? = nil) -> String {
        let base = L("行った県、\(visited) / 47", "Prefectures visited, \(visited) of 47")
        guard let stamps else { return base }
        return L("\(base)、\(stampCount(stamps))", "\(base), \(stampCount(stamps))")
    }

    /// 周の行。1周もそろっていなければ nil（行った県の数がそのまま進み具合）
    /// 例「2周そろった　3周目 12 / 47」「1 周そろった」（進行中が0県なら周目を出さない）
    static func roundsLine(completed: Int, inProgress: (round: Int, done: Int)) -> String? {
        guard completed >= 1 else { return nil }
        let done = L("\(completed)周そろった", completed == 1 ? "1 round complete" : "\(completed) rounds complete")
        guard inProgress.done > 0 else { return done }
        let next = L("\(inProgress.round)周目 \(ratio(inProgress.done))", "Round \(inProgress.round): \(ratio(inProgress.done))")
        return "\(done)\u{2002}\(next)"
    }

    /// 内訳「写真で 13 県（メダルと同じ数え方）　自分で足した 34 県」。
    /// 2026-11-29 判断（札 #763）: 写真の県はメダルと同じ数え方。確かめ役の指摘で「バッジ「都道府県」と同じ」を
    /// 「メダルと同じ数え方」にした（数が同じだと言い切らない。足した県はバッジの数を変えない）
    static func breakdown(fromPhotos: Int, byHand: Int) -> String {
        L("写真で\(fromPhotos)県（メダルと同じ数え方）\u{2002}自分で足した\(byHand)県",
          "\(fromPhotos) from photos (counted like the medal)\u{2002}\(byHand) added by you")
    }

    // MARK: - 県の読み上げ・数が変わったとき

    /// 「東京都、5 回」「東京都、1 回、写真から」「東京都、未」
    static func prefectureAccessibility(_ name: String, count: Int, fromPhotos: Bool = false) -> String {
        guard count > 0 else { return L("\(name)、未", "\(name), not yet") }
        let base = L("\(name)、\(visitCountSpoken(count))", "\(name), \(visitCountSpoken(count))")
        return fromPhotos ? L("\(base)、写真から", "\(base), from photos") : base
    }

    /// 数が変わったあとの読み上げ「東京都、6 回。行った県 31」
    static func changeAnnouncement(_ name: String, count: Int, visited: Int) -> String {
        if count == 0 { return L("\(name)の記録を外しました。行った県 \(visited)", "Removed \(name). Visited \(visited)") }
        return L("\(name)、\(visitCountSpoken(count))。行った県 \(visited)", "\(name), \(visitCountSpoken(count)). Visited \(visited)")
    }

    /// 県の読み上げの操作（2026-11-29 判断（札 #763）。既定の操作は札を開く、ほかに「1 回足す」「1 回減らす」）
    static var tapHint: String { L("ダブルタップで詳しく見る", "Double-tap for details") }

    static var removeOne: String { L("1回減らす", "Remove one visit") }

    // MARK: - 札（県）

    /// 回数の字。3 回以上は「3+回」（2026-11-20 owner「3回の時点で3＋でいいよ、意味は3回以上」）
    static func visitCount(_ n: Int) -> String {
        n > VisitedPrefectures.displayCap ? L("\(VisitedPrefectures.countText(n))回", "\(VisitedPrefectures.countText(n)) times")
                                         : L("\(n)回", n == 1 ? "1 time" : "\(n) times")
    }
    /// 回数の読み上げは、3 回以上でも本当の数で読む（「東京都、7 回」）。2026-11-20 判断: 画面の字は「3+」にまとめるが、
    /// 読み上げで数が変わらないと、押して足したこと（6 → 7）が耳では分からなくなるため
    static func visitCountSpoken(_ n: Int) -> String { L("\(n)回", n == 1 ? "1 time" : "\(n) times") }

    static var recentDates: String { L("最近の日付", "Recent dates") }
    static var noDates: String { L("まだ記録がありません", "No record yet") }

    static var addVisit: String { L("1回足す", "Add one visit") }
    static var removeVisit: String { L("1回減らす（0回で記録を外す）", "Remove one visit (at 0 the record is cleared)") }

    /// 札の「− 1 回」「＋ 1 回」（板「集めるものを減らす」案1の県の札）
    static var minusOne: String { L("−1回", "−1") }
    static var plusOne: String { L("＋1回", "+1") }
    /// 写真の県は 1 回より下げない（「− 1 回」を押せない理由）
    static var photoFloorNote: String {
        L("写真で塗った県は、1回より減らせません。", "Prefectures from your photos stay at 1 or more.")
    }

    /// 札の頭の数「行った 2 回」「写真 5 枚」
    static func visitedLine(_ count: Int) -> String {
        count > VisitedPrefectures.displayCap
            ? L("行った\(VisitedPrefectures.countText(count))回", "Visited \(VisitedPrefectures.countText(count)) times")
            : L("行った\(count)回", count == 1 ? "Visited once" : "Visited \(count) times")
    }
    static func photoCountLine(_ count: Int) -> String { L("写真\(count)枚", count == 1 ? "1 photo" : "\(count) photos") }

    // MARK: - スタンプ（2026-11-29 判断（札 #763）: スタンプ帳への入口は行った県の中）

    static var stamps: String { L("スタンプ", "Stamps") }
    /// 札のスタンプの数「3 / 68」（分母が分からなければ「3」）
    static func stampRatio(_ have: Int, total: Int?) -> String {
        total.map { "\(have) / \($0)" } ?? "\(have)"
    }
    static func stampRatioSpoken(_ have: Int, total: Int?) -> String {
        total.map { L("スタンプ、\($0)か所のうち\(have)か所", "Stamps, \(have) of \($0)") }
            ?? L("スタンプ、\(have)か所", "Stamps, \(have)")
    }
    static var noStampsHere: String {
        L("この県のスタンプはまだありません。観光スポットで撮ると押されます。",
          "No stamps here yet. Take a photo at a sightseeing spot to get one.")
    }
    /// 札のスタンプの節が読めなかった（地図と回数はそのまま使える）
    static var stampsUnavailable: String {
        L("スタンプを読み込めませんでした。", "Couldn\u{2019}t load your stamps.")
    }
    /// 入口の札の右「スタンプ 12」
    static func stampCount(_ count: Int) -> String { L("スタンプ \(count)", count == 1 ? "1 stamp" : "\(count) stamps") }

    // MARK: - 取り消し・同じ日

    static var undo: String { L("取り消す", "Undo") }
    static var undoStep: String { L("ひとつ戻す", "Step back") }
    /// 知らせの字。`spoken` が真なら読み上げの文（回数は本当の数。画面の字は「3+回」・2026-11-21 判断 バグ調べ:
    /// 知らせの帯を VoiceOver で触ると「3 たす 回」と読み、足したかどうかが耳で分からなかった）
    static func recorded(_ name: String, count: Int, spoken: Bool = false) -> String {
        let n = spoken ? visitCountSpoken(count) : visitCount(count)
        return L("\(name)を記録しました（\(n)）", "Recorded \(name) (\(n))")
    }

    static func reduced(_ name: String, count: Int, spoken: Bool = false) -> String {
        let n = spoken ? visitCountSpoken(count) : visitCount(count)
        return count == 0 ? L("\(name)の記録を外しました", "Cleared \(name)")
                          : L("\(name)を1回減らしました（\(n)）", "Removed one for \(name) (\(n))")
    }

    static var recordedAllToast: String { L("47県を記録しました", "Recorded all 47") }
    static var clearedAllToast: String { L("記録をすべて外しました", "Cleared all records") }

    static func limitReached(_ name: String) -> String {
        L("\(name)は\(VisitedPrefectures.maxCount)回までです", "\(name) is limited to \(VisitedPrefectures.maxCount)")
    }

    static var cancel: String { L("やめる", "Cancel") }

    // MARK: - 近くの県・一覧

    static var nearby: String { L("近くの県", "Nearby") }
    static var showList: String { L("一覧", "List") }
    static var showMap: String { L("地図", "Map") }

    // MARK: - 凡例

    static var legendNone: String { L("未", "Not yet") }
    static var legendZero: String { L("0回", "0×") }
    /// 凡例の「3回以上」の段。2026-11-20 owner 判断: 字を短く「3+回」と書く（ほかの段の「1回」「2回」と単位をそろえる）。
    /// 読み上げは凡例全体の `accessibilityLabel` が「3回以上」と読む（「3 たす」と読ませない）
    static var legendThreePlus: String { L("3+回", "3+") }
    static func legendTimes(_ n: Int) -> String { L("\(n)回", "\(n)×") }

    // MARK: - 状態

    static var loadingPhotos: String { L("写真の県を読み込んでいます", "Loading prefectures from your photos") }
    static var emptyTitle: String { L("まだ塗られた県はありません", "No prefectures yet") }
    static var emptyBody: String {
        L("写真を投稿すると、撮った県が塗られます。地図を押して、行った県を足すこともできます。",
          "Post a photo and the prefecture where you took it is filled in. You can also tap the map to add places you\u{2019}ve been.")
    }
    /// 記録の日（"2026-11-08" → 「2026年11月8日」）。読めなければそのまま
    static func dayText(_ day: String) -> String {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return day }
        return L("\(parts[0])年\(parts[1])月\(parts[2])日", "\(parts[1])/\(parts[2])/\(parts[0])")
    }
    static var editDay: String { L("日付を直す", "Change date") }
    static var doneEditingDay: String { L("閉じる", "Done") }
    static var postPhoto: String { L("写真を投稿する", "Post a photo") }
    /// 写真の県が読めなかった（失敗・圏外）。自分で足した県は端末の中なので出したまま
    static var failedPhotosTitle: String {
        L("写真の県を読み込めませんでした", "Couldn\u{2019}t load prefectures from your photos")
    }
    static var failedPhotosMessage: String {
        L("自分で足した県だけを出しています。", "Showing only the ones you added.")
    }
    /// 読み直しに失敗したが、前に読めた写真の県を塗ったまま（札 #763 確かめ役 9）
    static var failedPhotosSavedMessage: String {
        L("前に読めた写真の県を出しています。", "Showing the prefectures from your photos loaded earlier.")
    }
    /// 地図の形が読めなかった（同梱のファイルなので通常は起きない）
    static var mapUnavailable: String {
        L("地図を出せませんでした。一覧から見られます。", "Couldn\u{2019}t show the map. You can use the list.")
    }
    static var retry: String { L("もう一度", "Try again") }
    static var allVisited47: String { L("47県ぜんぶ行った", "I’ve been to all 47") }
    static var allVisitedConfirmTitle: String { L("47県を記録しますか", "Record all 47?") }
    static var allVisitedConfirmBody: String {
        L("まだ記録のない県を、今日の日付で1回ずつ記録します。あとから1つずつ外せます。",
          "Prefectures without a record get one visit dated today. You can clear them one by one later.")
    }
    static var clearAll: String { L("記録をすべて外す", "Clear all records") }
    static var clearAllConfirmTitle: String { L("記録をすべて外しますか", "Clear all records?") }
    static var clearAllConfirmBody: String {
        L("写真は消えません。写真で塗った県は残ります。「ひとつ戻す」で戻せます。",
          "Your photos are not deleted. Prefectures from your photos stay. You can step back.")
    }
    static var confirm: String { L("記録する", "Record") }
    static var clearConfirm: String { L("すべて外す", "Clear all") }

    // MARK: - 設定の表示（変えられない）

    static var privateNote: String {
        L("あなただけの記録です。ほかの人には見えません。この記録はバッジの数を変えません。",
          "Only you can see this. This record doesn\u{2019}t change your badge count.")
    }

    // MARK: - 祝い

    static func celebrationEyebrow(_ celebration: VisitedPrefectures.Celebration) -> String {
        switch celebration {
        // 2026-12-18 判断（札 #572）: 前は「47都道府県 / 47 PREFECTURES」で、バッジの縁の刻印（PREFECTURES）と
        // 同じ言葉だった。地図の記録の祝いだと分かる言葉にする（バッジは写真の撮影地で数えるため別物）
        case .allVisited: return L("行った県の地図", "VISITED MAP")
        case .roundCompleted(let n): return L("\(n)周目", "ROUND \(n)")
        }
    }

    static func celebrationTitle(_ celebration: VisitedPrefectures.Celebration) -> String {
        switch celebration {
        case .allVisited: return L("47県、そろいました", "All 47, done")
        case .roundCompleted(let n): return L("\(n)周、そろいました", "Round \(n), done")
        }
    }

    static func celebrationBody(_ celebration: VisitedPrefectures.Celebration) -> String {
        switch celebration {
        case .allVisited: return L("ここまでの旅の記録です。回数を足していくと、地図の色が変わります。",
                                   "Here is your record so far. Adding visits changes the colors on the map.")
        case .roundCompleted: return L("すべての県が、また1回ずつ増えました。", "Every prefecture has gained another visit.")
        }
    }

    static var close: String { L("閉じる", "Close") }

    // MARK: - 拡大

    static var zoomIn: String { L("拡大", "Zoom in") }
    static var zoomOut: String { L("縮小", "Zoom out") }
    static var mapAccessibility: String { L("行った県の地図", "Map of prefectures visited") }

    /// 沖縄の挿入図の名前
    static var okinawaInset: String { L("沖縄県", "Okinawa") }

    // MARK: - バッジからの入口

    static var openFromBadge: String { L("行った県の地図を見る", "See your prefecture map") }

    /// バッジ「都道府県」の詳しい画面の一行（2026-11-29 判断（札 #763））。何で数えているかと、次の段までの数。
    /// 「写真の撮影地で 13 県。銀まで、あと 17 県です。」。いちばん上の段なら数だけ
    static func badgeNote(count: Int, nextTier: String?, remaining: Int?) -> String {
        let base = L("写真の撮影地で\(count)県。", "\(count) prefectures from where your photos were taken.")
        guard let nextTier, let remaining, remaining > 0 else { return base }
        return L("\(base)\(nextTier)まで、あと\(remaining)県です。",
                 "\(base) \(remaining) more for \(nextTier).")
    }

    /// 禁止語（試験が全文言を走査する）
    static let forbiddenWords = ["撮りどき", "捨てる", "注目スポット", "撮影地ガイド", "ガイドを見る", "この場所"]
}
