import Foundation

/// 撮影スポットの台帳の1件——Web の `content/spots.json` から
/// アプリ向けに薄く落とした**索引**（`app/data/spots.json`）の形。
///
/// **台帳そのものではない。** 見どころ・季節・アクセスといった本文は
/// 索引に載らない（v1 のアプリは索引しか読まない）。載っているのは
/// 地図に置く・名前で探す・画面の頭を出すのに要るぶんだけ。
///
/// 🔴 **`stage` が `published` でない行は「運営の下書き」。** 2026-09-25 時点で
/// 台帳の全件（1,417件）が `review`——機械が1日で書いた下書きで、人が
/// 1件も確かめていない。画面では**「公式」と呼ばない**（`SpotScreen.eyebrow` /
/// `reviewNotice`）。Swift の型名に `Official` と付いているのは Web の
/// 「公式撮影地ガイド」の入れ物を指す名前で、**利用者に見える語ではない**。
///
/// 写真との紐づけは `Photo.spotId` だけ（`DerivedSpot` の撮影地の集まりとは
/// 別の軸）。知らない項目は読み飛ばし、壊れた行は `LenientOfficialSpotList` が
/// 1件だけ落とす。
struct OfficialSpot: Decodable, Identifiable, Equatable {
    /// 台帳の鍵（`sp_` + 12桁の16進）。名前から作らない
    let spotId: String
    /// URL に出る綴り（`/spots/<slug>`）。「行きたい」の鍵もこれから作る（`SavedSpotKey`）
    let slug: String
    let name: String
    let nameEn: String?
    /// 読み（ひらがな）。名前で探すときに当てる
    let reading: String?
    let region: Region?
    /// 公開してよい座標（写真と同じ約1km精度）。**無い行は地図に置けない**
    let coords: Photo.Coords?
    let category: String?
    /// 概要。**書かれたものだけ**（自動生成しない）
    var summary: String?
    /// `review`（運営未確認の下書き）か `published`（公開済み＝人が確かめたか、AI 照合）。
    /// **`published` だけで「運営が確かめた」と言わない**——本文の印（`SpotBody.check`）で出し分ける
    let stage: String
    /// 下書きを書いた日（`YYYY-MM-DD`）。**確認日ではない**
    var draftedAt: String?
    /// 人が確かめた日。`published` の行だけが持つ
    var verifiedAt: String?
    /// スポットの写真（Wikimedia Commons・2026-09-26〜）。**owner が写真を確かめた
    /// 公開済みの行だけ**が持つ。壊れていても行ごと落とさない（`LenientSpotImage`）
    var image: LenientSpotImage?
    /// 季節の案内（2026-09-29〜 索引に載る。Web の `spotFeed.ts`）。**公開済みの行だけ**が持つ。
    /// 壊れた1件・知らない季節・空の文は落とし、**行ごとは落とさない**（`LenientSeasonalGuide`）。
    /// `var` で既定 nil なのは、載っていない古い索引・控えも読めるようにするため
    var seasonalGuide: LenientSeasonalGuide? = nil
    /// 時間帯の案内（夜明け・朝・日中・夕方の斜光・日没後・夜）。
    ///
    /// 2026-10-03 には索引に載っておらず、読む口だけ先に置いた（本文・台帳と同じ名前・
    /// 同じ形 `[{time, text}]`）。**2026-10-07 の実データでは索引に載っている**
    /// （公開済み 1079件中 315件）。載っていない行・古い索引は nil で、時間帯で絞ると
    /// その撮影地は出ない（`ShootingTime.spots`）
    var timeOfDayGuide: LenientTimeOfDayGuide? = nil
    /// その場所の時刻帯（IANA 名・例 "America/New_York"）。**台帳に書いた行だけ**サイトが載せる
    /// （`lib/data/spotFeed.ts`・2026-10-07）。光の時刻はこれを国より先に使う（`SunTimes.timeZone(named:country:)`）。
    /// アメリカ・カナダ・オーストラリアのように時刻帯が複数ある国は、これが無いと時計を決められない。
    /// 古い索引には無い。読めない名前は国の表に落とす
    var timeZone: String? = nil

    // MARK: 分けた置き場の索引（`/app/data/spot-feed/index.json`・2026-10-07）

    /// 索引の「季節の案内がある季節」（**種類だけ・文は詳細**）。索引の鍵は `seasons`
    var seasonKinds: LenientStringList? = nil
    /// 索引の「時間帯の案内がある時間帯」（種類だけ）。索引の鍵は `times`
    var timeKinds: LenientStringList? = nil
    /// 索引の「写真が詳細にある」
    var hasImage: LenientFlag? = nil
    /// 索引の「その写真の縦横比」（幅 ÷ 高さ・索引の鍵は `ar`・2026-12-27〜）。写真の住所が届く前に、頁の頭の枠の高さを決める。
    /// 古い索引には無い（nil）
    var photoRatio: LenientPhotoRatio? = nil
    /// 索引の「頁に代表写真か作例がある」（Web の `spotPageHasEditorialPhotos`・利用者の写真は数えない・2026-11-29）。
    /// 写真の無い観光スポットへの誘い（`FirstPhotoInvite`）が読む。古い索引・古い置き場の行には無い（nil）
    var pagePhotos: LenientFlag? = nil
    /// 索引の別名（`spot-search.json` と同じもの）。古い置き場の行には無い
    var aliases: LenientStringList? = nil
    /// 索引の見どころ（`sakura`・`koyo`・`snow`・札 #797）。季節の案内の文から作る印で、配る側が載せたら読む。
    /// **今の索引には無い**（2026-12-02）。無い行は、詳細を重ねた後の季節の案内の文から読む（`SpotSight.sights(of:)`）
    var sightKinds: LenientStringList? = nil
    /// 索引の「どれくらい知られた所か」（1〜9、大きいほど知られている。Wikipedia の言語版の数から配る側が作る・2026-12-23〜）。
    /// 「AI に聞く」の並びだけが使う。点の付かない行と、古い索引の行には無い（nil）
    var fame: LenientFame? = nil
    /// 詳細の区分（`/app/data/spot-feed/<shard>.json`）。**サービスが付ける**（JSON の鍵ではない）
    var shard: String? = nil
    /// **索引だけで読み、まだ詳細を重ねていない行。** 写真・概要・季節/時間帯の文・時刻帯が無い。
    /// 要る画面は `OfficialSpotService.withDetails` で詳細を重ねる（サービスが付ける）
    var isIndexOnly: Bool = false
    /// 索引だけの行に詳細を重ねた行か（`merged(with:)` が付ける）。一覧の並びの印（`listHasPhoto`）が、重ねる前後で変わらないために持つ
    private(set) var wasIndexOnly: Bool = false

    private enum CodingKeys: String, CodingKey {
        case spotId, slug, name, nameEn, reading, region, coords, category, summary, stage,
             draftedAt, verifiedAt, image, seasonalGuide, timeOfDayGuide, timeZone, hasImage, pagePhotos, aliases, fame
        case seasonKinds = "seasons"
        case timeKinds = "times"
        case sightKinds = "sights"
        case photoRatio = "ar"
    }

    /// 季節の案内がある季節（台帳の綴り）。**絞り込み・候補選びはこちらを使う**——
    /// 索引だけの行でも答えられる（文は `seasons`、詳細を重ねてから）
    var seasonKeys: [String] {
        isIndexOnly ? (seasonKinds?.value ?? []).filter { SpotBodyText.seasonOrder.contains($0) } : seasons.map(\.season)
    }

    /// この季節の案内があるか。**`seasonKeys.contains(season)` と同じ答えを、配列を作らずに返す**
    /// （2026-11-07 判断・札 #435 / #429。ホームの季節の札と段が 2,853 件を何度も走査し、行ごとに配列を作って
    /// 解析の直後に 0.4〜1 秒メインスレッドを止めていた——Mac の積みで `seasonKeys.getter` を確認）。
    /// 索引だけの行は台帳の綴りの季節だけを数える（`seasonKeys` の `filter` と同じ）
    func hasSeason(_ season: String) -> Bool {
        if isIndexOnly {
            return SpotBodyText.seasonOrder.contains(season) && (seasonKinds?.value ?? []).contains(season)
        }
        return seasons.contains { $0.season == season }
    }

    /// 時間帯の案内がある時間帯（台帳の綴り）。`seasonKeys` と同じ理由
    var timeKeys: [String] {
        isIndexOnly ? (timeKinds?.value ?? []).filter { SpotBodyText.timeOrder.contains($0) } : times.map(\.time)
    }

    /// 写真があるか。**候補選びはこちらを使う**（索引だけの行は写真そのものを持たない）
    var hasPhoto: Bool {
        isIndexOnly ? hasImage?.value == true : photo != nil
    }

    /// 索引の行に詳細の行を重ねる。**詳細は同じ `spotId` のときだけ**使う。
    ///
    /// 🔴 **名前・座標・地域・stage・slug などは索引の値を残す**（2026-10-07 のレビュー）。索引と区分は
    /// 別のファイルで、CDN の入れ替わりの途中や控えの区分では食い違いうる——地図のピン・下書きの印・
    /// 「行きたい」の鍵が詳細の側で入れ替わらないように、詳細からは**索引に無いもの**だけを足す
    /// （写真・概要・季節/時間帯の文・時刻帯・日付）
    func merged(with detail: OfficialSpot) -> OfficialSpot {
        guard detail.spotId == spotId else { return self }
        var row = self
        row.summary = detail.summary
        row.image = detail.image
        row.seasonalGuide = detail.seasonalGuide
        row.timeOfDayGuide = detail.timeOfDayGuide
        row.timeZone = detail.timeZone
        row.draftedAt = detail.draftedAt
        row.verifiedAt = detail.verifiedAt
        row.wasIndexOnly = isIndexOnly || wasIndexOnly
        row.isIndexOnly = false
        return row
    }

    /// 一覧の並びに使う「写真があるか」。**詳細を重ねても答えが変わらない**（札 #1057）。
    /// 索引の印（`hasImage`）があればそれだけで決める。詳細を重ねたあとの `photo` は、作者やライセンスが欠けると nil になり、
    /// `hasPhoto` で並べると、詳細を読むたびに行が入れ替わって、流している一覧の中身が動いた。印が無い行は古い置き場で、写真が最初から載っている
    ///
    /// 印が無い**索引だけの行**は、詳細を重ねる前も後も false に固定する（重ねたあとの `photo` で答えを変えない）
    var listHasPhoto: Bool {
        if let flag = hasImage?.value { return flag }
        return isIndexOnly || wasIndexOnly ? false : photo != nil
    }

    /// 一覧の並びに使う「この季節の案内があるか」。`listHasPhoto` と同じ理由で、索引の季節の印（`seasonKinds`）があればそれだけで決める
    /// （`hasSeason` は詳細を重ねると、落とした案内の分だけ答えが変わる）
    func listHasSeason(_ season: String) -> Bool {
        if let kinds = seasonKinds?.value { return kinds.contains(season) }
        return isIndexOnly || wasIndexOnly ? false : hasSeason(season)
    }

    /// 出してよい写真。作者とライセンスが揃っていて、https の画像だけ
    var photo: SpotImage? { image?.value }

    /// 写真の縦横比（幅 ÷ 高さ）。索引の値を先に使う（詳細が届く前と後で答えを変えない）。分からなければ nil
    var knownPhotoRatio: Double? { photoRatio?.value ?? photo?.ratio }

    /// 出してよい季節の案内（`SpotBody` の本文と同じ決まりで落としたもの）
    var seasons: [SpotBody.Seasonal] { seasonalGuide?.value ?? [] }

    /// 出してよい時間帯の案内（その行に載っていなければ空・`timeOfDayGuide` の注記）
    var times: [SpotBody.TimeOfDay] { timeOfDayGuide?.value ?? [] }

    struct Region: Decodable, Equatable {
        let prefecture: String?
        let city: String?
        /// 国名（日本語表記・例「フランス」）。**日本の外の行だけ**サイトが載せる
        /// （`lib/data/spotFeed.ts`・2026-09-29）。古い索引には無い
        var country: String? = nil
    }

    var id: String { spotId }

    /// **確かめたと言えるのは `published` だけ。** 知らない値も下書きに倒す
    var isDraft: Bool { stage != "published" }

    /// 日本の外の観光スポットか（国はサイトが日本の外の行だけに載せる。「日本」と書かれていても日本の行として扱う）
    var isAbroad: Bool { countryAbroad != nil }

    /// 日本の外の観光スポットの国の名前。日本の行と、国の無い行は nil
    var countryAbroad: String? {
        guard let country = region?.country?.trimmingCharacters(in: .whitespaces), !country.isEmpty,
              country != "日本" else { return nil }
        return country
    }

    /// 47都道府県のどれかに数える県（日本の行だけ・国の欄が空か「日本」の行）。スタンプ帳、県の件数、結びの表も、これで決める。
    /// 2026-12-23 判断（札 #1057）: **国が日本の外の行は、県の欄が47の名前と同じでも県に数えない**。
    /// 県の欄だけを見ると、海外の行が「47都道府県」の県の一覧と件数に混ざる。海外は国の段に置く
    var japanPrefecture: String? {
        guard !isAbroad, let p = region?.prefecture, RegionList.prefectures.contains(p) else { return nil }
        return p
    }

    /// 「[都道府県] · [市区町村]」。どちらも無ければ nil（空の行を置かない）
    var regionLabel: String? {
        let parts = [region?.prefecture, region?.city]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\u{2002}")
    }
}

/// スポットの写真。**作者とライセンスは必ず一緒に出す**（CC BY・CC BY-SA の条件）
struct SpotImage: Equatable {
    let url: URL
    let author: String
    let license: String
    /// 出典のページ（Commons のファイルのページ）
    let pageUrl: URL?
    /// ライセンスの文面（Web と同じ欄名 `licenseUrl`）。CC BY・CC BY-SA は
    /// 作者・**ライセンスの URI**・出典の表示が条件。パブリックドメインなどは無い
    var licenseUrl: URL? = nil
    /// 小さな縮小版（短い辺 約240px の JPEG・Web の索引の `image.thumbUrl`・2026-10-08〜）。
    /// **縮小版を作れた行だけ**サイトが載せる。無い・読めない値は nil（行も写真も落とさない）
    var thumbUrl: URL? = nil
    /// 写真の縦横比（幅 ÷ 高さ・Web の詳細の `image.ar`・2026-12-27〜）。無い・使えない値は nil（写真は落とさない）
    var ratio: Double? = nil

    /// 小さな枠（〜100pt・地図のピン・一覧の丸・行の頭）に出す画像。**縮小版があればそれ、
    /// 無ければ元の画像**。元の画像は平均 約148KB で、40pt の丸には大きすぎる。
    /// 大きな枠（スポットの画面の頭・ホームの札・今日の一問・地図の札の頭）は `url` のまま
    var smallURL: URL { thumbUrl ?? url }

    /// 縮小版が読めなかったときに切り替える先（元の画像）。縮小版の無い行は nil——元の画像を
    /// 二度読まない（`SpotThumbImage`）。Web が索引を先に出し、縮小版のファイルが CDN に
    /// 届く前の間がありうる
    var smallFallbackURL: URL? {
        guard let thumbUrl, thumbUrl != url else { return nil }
        return url
    }

    /// 出典の1行の文字（画面は `linkedCredit` でこの文字にリンクを付けて出す）
    var credit: String { "\(creditAuthor) / \(license)" }

    /// 出典の1行の前半（「写真: 作者」）
    var creditAuthor: String { L("写真: \(author)", "Photo: \(author)") }

    /// 狭い札の下の出典の字。開ける先があれば作者だけ（ライセンスは押した先のメニュー）、無ければ作者とライセンス
    var compactCredit: String { creditLinks.isEmpty ? credit : creditAuthor }

    /// 出典の1行を、**文字は `credit` と同じまま**、部分にリンクを付けて返す:
    /// 「写真: 作者」→ 出典のページ（`pageUrl`）・「ライセンス」→ 文面（`licenseUrl`）。
    ///
    /// Web（`SpotGuideClient`）は「写真: 作者 / ライセンス（文面へ）/ Wikimedia Commons
    /// （出典のページへ）」で、出典へのリンクは末尾の「Wikimedia Commons」に付く。
    /// アプリは**画面の文字を変えない**ため末尾の語は足さず、出典のページへの
    /// リンクを作者の側に付ける（リンク先の2つは Web と同じ）
    var linkedCredit: AttributedString {
        var head = AttributedString(creditAuthor)
        head.link = pageUrl
        var tail = AttributedString(license)
        tail.link = licenseUrl
        return head + AttributedString(" / ") + tail
    }

    /// 出典の1行から開ける先（並びは文字の並びと同じ: 出典のページ → ライセンスの文面）。
    /// URL の無いものは除く（両方無ければ空＝押せない1行・`CreditLink` の注記）
    var creditLinks: [CreditLink] {
        (pageUrl.map { [CreditLink.commonsPage($0)] } ?? [])
            + (licenseUrl.map { [CreditLink.license(license, url: $0)] } ?? [])
    }
}

/// 写真の欄を**決して投げずに**読む入れ物。写真が壊れていても、スポットの行は
/// 落とさない（写真はおまけで、場所の情報が本体）。条件を満たさなければ `value` は nil:
///   - 画像の URL が https
///   - 作者とライセンスが空でない（表示が使う条件。欠けていれば出さない）
struct LenientSpotImage: Decodable, Equatable {
    let value: SpotImage?

    private struct Raw: Decodable {
        let url: String?
        let author: String?
        let license: String?
        let pageUrl: String?
        let licenseUrl: String?
    }

    /// 縮小版と縦横比の欄だけ別に読む。**型の違う・壊れた値でも `Raw` ごと落とさない**ため
    /// （`Raw` に入れると、型違いの1つで写真そのものが消える）
    private struct Extras: Decodable {
        let thumbUrl: Lenient<String>?
        let ar: LenientPhotoRatio?
    }

    init(from decoder: Decoder) throws {
        guard let raw = try? Raw(from: decoder) else { value = nil; return }
        let author = raw.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let license = raw.license?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let s = raw.url, let url = URL(string: s), url.scheme == "https",
              !author.isEmpty, !license.isEmpty else { value = nil; return }
        let page = Self.httpsURL(raw.pageUrl)
        let extras = try? Extras(from: decoder)
        value = SpotImage(url: url, author: author, license: license, pageUrl: page,
                          licenseUrl: Self.httpsURL(raw.licenseUrl), thumbUrl: Self.thumbURL(extras?.thumbUrl?.value),
                          ratio: extras?.ar?.value)
    }

    /// 縮小版の URL。**https の絶対 URL だけ**（元の画像と同じ線）。http・相対・空は nil で、
    /// 呼ぶ側は元の画像に落ちる（`SpotImage.smallURL`）
    static func thumbURL(_ raw: String?) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              let url = URL(string: s), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// 出典のページ・ライセンスの文面の URL。**http は https に上げる**（Web の
    /// `spotCoverImage` と同じ扱い。台帳には `http://creativecommons.org/…` が141件ある）。
    /// 空・https/http 以外は nil（押せないリンクを出さない）
    static func httpsURL(_ raw: String?) -> URL? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst("http://".count) }
        guard let url = URL(string: s), url.scheme == "https", url.host != nil else { return nil }
        return url
    }
}

/// 文字の一覧を**決して投げずに**読む入れ物（索引の季節・時間帯の種類と別名）。
/// 文字でない・空の項目は落とす。行ごとは落とさない（`LenientSpotImage` と同じ理由）
struct LenientStringList: Decodable, Equatable {
    let value: [String]

    init(_ value: [String]) { self.value = value }

    init(from decoder: Decoder) throws {
        let rows = (try? [Lenient<String>](from: decoder)) ?? []
        value = rows.compactMap(\.value)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

/// 真偽を**決して投げずに**読む入れ物（索引の `hasImage`）。真偽でなければ false
struct LenientFlag: Decodable, Equatable {
    let value: Bool

    init(_ value: Bool) { self.value = value }

    init(from decoder: Decoder) throws {
        value = (try? Bool(from: decoder)) ?? false
    }
}

/// 写真の縦横比（幅 ÷ 高さ）を**決して投げずに**読む入れ物。数でない・0・負・数の限りの無い値と、
/// 写真としてありえない細長さ（`allowed` の外）は nil にする（枠が潰れたり、際限なく伸びたりしないように）。
/// 2026-12-27 の実データは 0.45〜3.49
struct LenientPhotoRatio: Decodable, Equatable {
    let value: Double?

    static let allowed: ClosedRange<Double> = 0.2...5

    init(_ value: Double?) { self.value = value.flatMap { Self.allowed.contains($0) ? $0 : nil } }

    init(from decoder: Decoder) throws { self.init(try? Double(from: decoder)) }
}

/// 知られ具合を**決して投げずに**読む入れ物（索引の `fame`）。整数でなければ 0、範囲の外は 0〜9 に収める
struct LenientFame: Decodable, Equatable {
    let value: Int

    init(_ value: Int) { self.value = min(max(value, 0), 9) }

    init(from decoder: Decoder) throws { self.init((try? Int(from: decoder)) ?? 0) }
}

/// 季節の案内の欄を**決して投げずに**読む入れ物（`LenientSpotImage` と同じ理由）。
/// 本文（`SpotBody.seasonalGuide`）と同じく、知らない季節・空の文の項目は落とす
struct LenientSeasonalGuide: Decodable, Equatable {
    let value: [SpotBody.Seasonal]

    init(_ value: [SpotBody.Seasonal]) { self.value = value }

    init(from decoder: Decoder) throws {
        let rows = (try? [Lenient<SpotBody.Seasonal>](from: decoder)) ?? []
        value = rows.compactMap(\.value).filter {
            SpotBodyText.seasonOrder.contains($0.season)
                && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// 時間帯の案内の欄を**決して投げずに**読む入れ物（`LenientSeasonalGuide` と同じ理由・同じ形）。
/// 本文（`SpotBody.timeOfDayGuide`）と同じく、知らない時間帯・空の文の項目は落とす
struct LenientTimeOfDayGuide: Decodable, Equatable {
    let value: [SpotBody.TimeOfDay]

    init(_ value: [SpotBody.TimeOfDay]) { self.value = value }

    init(from decoder: Decoder) throws {
        let rows = (try? [Lenient<SpotBody.TimeOfDay>](from: decoder)) ?? []
        value = rows.compactMap(\.value).filter {
            SpotBodyText.timeOrder.contains($0.time)
                && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// 1件ずつ復号して、**読めなかった行だけを落とす**入れ物
/// （`LenientPhotoList` と同じ理由・同じ形）。
///
/// **同じ `spotId` の2行目以降も落とす（先勝ち）。** 画面は `spotId` を
/// `Identifiable` の鍵に並べる（近くの撮影スポットの `ForEach(id: \.spot.id)`）
/// ので、重なると同じ札が2つ並ぶ。落とした数は `dropped` に入れる。
///
/// 加えて、**鍵になる3つ（`spotId`・`slug`・`name`）が空の行も落とす**。
/// 型は合っていても、空の `slug` は「行きたい」の鍵を `SPOT-` だけにし、
/// 空の名前は札に何も出さない——Web 側の門（`reviewBlockers`）が塞いでいる
/// 形だが、索引を読む側でも受け止める。
struct LenientOfficialSpotList: Decodable {

    let spots: [OfficialSpot]
    /// 落とした行の数。**黙って捨てない**ために数えておく
    let dropped: Int

    init(from decoder: Decoder) throws {
        let rows = try [Row](from: decoder)
        var seen = Set<String>()
        spots = rows.compactMap(\.spot).filter { seen.insert($0.spotId).inserted }
        dropped = rows.count - spots.count
    }

    private struct Row: Decodable {
        let spot: OfficialSpot?
        init(from decoder: Decoder) throws {
            guard let decoded = try? OfficialSpot(from: decoder) else {
                spot = nil
                return
            }
            let keys = [decoded.spotId, decoded.slug, decoded.name]
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            spot = keys.allSatisfy { !$0.isEmpty } ? decoded : nil
        }
    }
}
