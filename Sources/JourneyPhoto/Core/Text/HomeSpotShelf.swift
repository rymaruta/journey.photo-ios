import Foundation

/// ホームの「いまの季節のスポット」の段（2026-10-03・戦略ドキュメント「初回起動のあと、写真の少ない
/// ホームに着き『人がいない』印象になる」への直し。板 Main の「THIS SEASON · いまの季節のスポット」）。
///
/// 2026-10-03 判断: **場所の図鑑を主役にする。** 投稿が少ない時期でも、撮影スポットの索引と
/// 作例（Wikimedia Commons・`SpotSample`）で上の段が埋まる。押すと撮影スポットの画面
/// （`OfficialSpotView`）。
///
/// ## 何を出すか
///
/// - 候補は季節の札と同じ（`HomeTopCard.seasonGuides`: 公開済み・いまの季節の案内を持つ）。
///   **写真の有無では絞らない**——作例は本文にしか無く、取る前には分からない
/// - **日替わり**（🔴 owner・2026-10-18「今の季節の撮影スポットが毎日同じにみえる」→「日替わりだね」。
///   2026-09-30 の「ホームのスポットは週替わり」を覆した）。上の季節の札と同じ並びから選ぶ
///   （`HomeDailySpots`: 3つの組と1日ぶんの窓）——**3日続けて同じスポットを出さない**。
///   **除く前に回す**——上の札が替わっても、残りの並びがずれない
/// - **都道府県で散らす**（板の注記「都道府県で散らす」）。1周目は同じ県（国外は国）を飛ばし、
///   足りなければ飛ばした行で埋める
/// - **上の札に出ているスポットと、今日の一問の選択肢（4つ）は除く**（`excluded`）。答えが
///   名前と写真つきで横に並ぶと答えが見える（`HomeTopCard.cards` と同じ理由）。外れの選択肢も
///   写真が並ぶと消去法の手がかりになるので、4つとも除く
///
/// ## 通信を抑える
///
/// 作例は**スポットごとの本文**（`/app/data/spots/<slug>.json`）にしか無い。索引（1,400件）の分を
/// 取りに行かず、**段に出す `count` 件だけ**本文を取る（`OfficialSpotService.fetchBody`・
/// サービスの控えあり）。画面が生きている間は取り直さない（画面の側）。写真は Commons の
/// **小さい縮小版**（`SpotSample.thumbnail(maxWidth:)`・500px）。作例は**いまの季節に撮ったものだけ**（`picture`）。
/// 本文が取れない・季節の合う作例の無い場所は、
/// 索引に載っている代表写真（`OfficialSpot.photo`・通信は増えない）を使い、それも無ければ真鍮のピンだけ
/// （板の注記「写真の無い行は真鍮のピンだけ」）。
///
/// 🔴 **作例は利用者の投稿ではない。** 段の注記で「撮影者はこのアプリの利用者ではない」と言い
/// （docs/spot-samples-commons.md の決まり）、1枚ごとに題・作者・ライセンス・出典を写真のすぐ下に出す。
/// 切り抜かない（縦横比のまま）。人数・投稿数のような数は出さない
enum HomeSpotShelf {

    /// 段に出す数＝本文を取りに行く数の上限
    static let count = 5
    /// 札の写真に使う縮小版の幅（px）。札の写真は幅 240pt
    static let thumbnailWidth = 500

    struct Entry: Identifiable, Equatable {
        let spot: OfficialSpot
        /// いまの季節の案内（台帳の文のまま）
        let guide: String
        var id: String { spot.spotId }

        /// 札の右上の地域（県・国外は国）。板は「岡山」のように短く出す
        var regionLabel: String? {
            let value = (spot.region?.prefecture ?? spot.region?.country)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (value?.isEmpty ?? true) ? nil : value
        }
    }

    struct Shelf: Equatable {
        /// `spring`〜`winter`
        let season: String
        let entries: [Entry]
    }

    /// 今日の段。候補が無ければ nil（**空き地を作らない**——段ごと出さない）
    static func shelf(today: Date, spots: [OfficialSpot], excluding: Set<String> = [],
                      limit: Int = count) -> Shelf? {
        let guides = HomeTopCard.seasonGuides(today: today, spots: spots)
        let rows = guides.rows
        guard !rows.isEmpty, limit > 0 else { return nil }
        // 上の札と同じ並びから、今日の窓を（除く前に回す）
        let picked = HomeDailySpots.shelf(rows, day: HomeTopCard.dayNumber(today), excluding: excluding, limit: limit)
        guard !picked.isEmpty else { return nil }
        return Shelf(season: guides.season, entries: picked.map { Entry(spot: $0.spot, guide: $0.guide) })
    }

    /// ホームに出す段（画面 `HomeTopCardView` が呼ぶ）。
    ///
    /// 🔴 **今日の一問が決着する（取れた・取れなかった）まで出さない**（`quizSettled`・2026-10-03 のレビュー）。
    /// 先に出すと、一問の選択肢の場所が段に並び、一問が届いた瞬間に消える（答えの手がかりが一瞬見え、
    /// 段の並びも入れ替わる）。`choices` は上段の札の並び（`HomeTopCard.cards`・同じ回の計算を渡す）
    static func visibleShelf(today: Date?, spots: [OfficialSpot], choices: [HomeTopCard.Choice],
                             quiz: DailyQuiz?, quizSettled: Bool) -> Shelf? {
        guard quizSettled, let today else { return nil }
        return shelf(today: today, spots: spots,
                     excluding: excluded(by: choices, quizSpots: quiz?.choices.map(\.spotId) ?? []))
    }

    /// 本文を取りに行く slug: **まだ取りに行っていないもの**と、**取れなかったもの**（nil を覚えている）。
    /// 取れなかった場所は、段が作り直されたとき・引っぱって更新したとき（`reloadToken`）に取り直す
    /// （サービスは 404 を長めに覚えるので、本当に無い場所を叩き続けることはない）
    static func slugsToFetch(_ entries: [Entry], bodies: [String: SpotBody?]) -> [String] {
        entries.map(\.spot.slug).filter { slug in
            guard let known = bodies[slug] else { return true }
            return known == nil
        }
    }

    /// 段から除くスポット: 上の札（季節・行きたい場所）に出ているものと、今日の一問の選択肢
    static func excluded(by choices: [HomeTopCard.Choice], quizSpots: [String]) -> Set<String> {
        var ids = Set<String>()
        for choice in choices {
            switch choice {
            case .inSeason(let spot, _, _), .wishlistSeason(let spot, _, _), .swipe(let spot?): ids.insert(spot.spotId)
            default: break
            }
        }
        ids.formUnion(quizSpots.filter { !$0.isEmpty })
        return ids
    }

    // MARK: - 札の写真

    /// 札に出す写真と、その出典
    enum Picture: Equatable {
        /// 本文の作例（Wikimedia Commons）
        case sample(SpotSample)
        /// 索引の代表写真
        case cover(SpotImage)

        /// 表示に使う URL（作例は小さい縮小版）
        var url: URL {
            switch self {
            case .sample(let sample): return sample.thumbnail(maxWidth: HomeSpotShelf.thumbnailWidth)
            case .cover(let image): return image.url
            }
        }

        /// 写真のすぐ下の出典の1行（作例は「題 / 写真: 作者 / ライセンス / Wikimedia Commons」）
        var credit: String {
            switch self {
            case .sample(let sample): return sample.credit
            case .cover(let image): return image.credit
            }
        }

        var linkedCredit: AttributedString {
            switch self {
            case .sample(let sample): return sample.linkedCredit
            case .cover(let image): return image.linkedCredit
            }
        }

        var creditLinks: [CreditLink] {
            switch self {
            case .sample(let sample): return sample.creditLinks
            case .cover(let image): return image.creditLinks
            }
        }

        var accessibilityLabel: String {
            switch self {
            case .sample(let sample): return sample.accessibilityLabel
            case .cover(let image): return L("観光スポットの写真（撮影: \(image.author)）", "Spot photo by \(image.author)")
            }
        }
    }

    /// 札の写真。**いまの季節に撮った作例が先**（その場所で、その季節に撮られた写真）、無ければ索引の
    /// 代表写真、どちらも無ければ nil。`season` は段の季節（`Shelf.season`）。
    /// `broken` は読み込めなかった写真の URL（その1枚を出典ごと隠し、次の候補へ）。
    ///
    /// 2026-10-07 判断: 秋の札に夏・春の作例が出ていた（本番で秋の案内のある191件中114件）。
    /// 作例は撮影日（`SpotSample.takenAt`）の月で季節を見て、**季節の合う作例だけ**を使う。
    /// 撮影日の読めない作例も使わない（季節外れかもしれない）。季節の合う作例が無ければ、作例は出さずに
    /// 代表写真かピンへ落とす（代表写真は撮影日を持たないが、索引の顔として選ばれた1枚なので従来どおり）。
    /// 南半球のスポット（緯度が負）は撮影月の季節を半年ずらして見る（`SpotSample.TakenAt.season`）。
    /// 撮影スポットの画面（`OfficialSpotView`）の作例の帯は、季節を問わず全部を出す（ここだけの絞り込み）
    static func picture(for spot: OfficialSpot, body: SpotBody?, season: String, broken: Set<URL> = []) -> Picture? {
        if let body {
            let southern = (spot.coords?.lat ?? 0) < 0
            for sample in body.samples where sample.takenAt?.season(southern: southern) == season {
                let picture = Picture.sample(sample)
                if !broken.contains(picture.url) { return picture }
            }
        }
        if let cover = spot.photo, !broken.contains(cover.url) { return .cover(cover) }
        return nil
    }

    // MARK: - 言葉

    /// 眉ラベル（「いまの季節は秋」・Web の「いまの季節は〜」と同じ。英語の表示は「THIS SEASON」と季節の名前）。
    /// 知らない季節は季節を付けない（2026-12-02 判断: 日本語の表示に英字の眉を出さない）
    static func eyebrow(_ season: String) -> String {
        guard let label = SpotBodyText.seasonLabel(season) else { return L("いまの季節", "THIS SEASON") }
        return L("いまの季節は\(label)", "THIS SEASON\u{2002}\(label)")
    }

    /// 眉ラベルの読み上げ（英語の表示は大文字の眉を一語ずつ読ませないよう、ふつうの書き方で）
    static func eyebrowSpoken(_ season: String) -> String {
        guard let label = SpotBodyText.seasonLabel(season) else { return L("いまの季節", "This season") }
        return L("いまの季節は\(label)", "This season\u{2002}\(label)")
    }

    static var heading: String { L("いまの季節の観光スポット", "Photo spots for this season") }

    /// 札の「行きたい」の読み上げ名。札が横に並ぶので、**どの場所の「行きたい」か**を名前で添える
    static func wishSpokenLabel(_ spotName: String) -> String {
        L("\(spotName)を行きたいに保存", "Save \(spotName) to Want to go")
    }

    /// 札の「行きたい」の読み上げの値。**塗りの色だけで保存済みを伝えない**（板 04「色だけで状態を言わない」）
    static func wishSpokenValue(saved: Bool) -> String {
        saved ? L("保存済み", "Saved") : L("未保存", "Not saved")
    }

    /// 段の注記。**作例の撮影者はこのアプリの利用者ではない**と添える（docs/spot-samples-commons.md）。
    /// 2026-10-04 判断: 作例の出どころが Commons 以外（Flickr・環境省・県の観光連盟など）にも増えたので、
    /// 出どころの名前は書かず、各写真の下の出典の行に任せる（札ごとに本文を読むので段では決まらない）。
    /// 2026-10-21 判断: 「撮影者はこのアプリの利用者ではありません」は突き放して読めた（run 609 の 10）ので、
    /// 「アプリの外の撮影者の作品」と、同じ事実を角の立たない言い方にした。出典の行はそのまま。
    /// 英語は "borrowed" を使わない（撮影者に直接許しをもらったように読めるため・確かめ役の見直し）
    static var note: String {
        L("写真は各観光スポットで撮られたもので、アプリの外の撮影者の作品をお借りしています。出典は写真の下にあります。",
          "Photos taken at each spot by photographers outside the app. Credits below each photo.")
    }
}
