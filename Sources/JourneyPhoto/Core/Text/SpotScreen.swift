import Foundation

/// 撮影スポット詳細（モック5）の、**画面から出せる決まりごと**。
///
/// ## なぜ出すのか
///
/// 🔴 **この画面は実機の絵で確かめられない。** 台帳が0件なので、
/// いま出す地点が1つも無い（`docs/MOCK_PARITY.md`）。巡回で撮ろうとして
/// 2回失敗もしている。だから**せめて中身の決まりだけは動かして確かめる**
/// ——`Shims/` の模型では `View` の中を動かせないので、ここに置いたぶんだけが
/// Linux の `swift test` で確かめられる（`StoryQueue` と同じ判断）。
enum SpotScreen {

    /// 観光スポットの頁の頭に置くもの
    enum Hero: Equatable {
        case photo
        /// 写真はあるが、詳細（写真の住所）がまだ届いていない。写真と同じ高さの枠で待つ
        case waiting
        case map
    }

    /// 頭に何を置くか。2026-12-25 判断（札 #776 の調べ）: 索引だけの行は写真の住所を持たないので、写真のある場所でも
    /// 詳細が届くまで地図を作り、届いたら捨てて写真に替えていた（地図が一瞬出て、下の並びも跳ねる）。
    /// `detailGaveUp`: 詳細が取れなかった、または待つ上限（`heroWaitSeconds`）を過ぎた。そのときは地図にする
    static func hero(_ spot: OfficialSpot, detailGaveUp: Bool) -> Hero {
        if spot.photo != nil { return .photo }
        return spot.isIndexOnly && spot.hasPhoto && !detailGaveUp ? .waiting : .map
    }

    /// 写真の住所を待つ上限（秒）。過ぎたら地図を出す（届けば写真に替わる）
    static let heroWaitSeconds: Double = 4

    /// 頭の写真の枠の形。頁を開いた時に決めて、その頁を開いている間は変えない（詳細や新しい索引が後から届いても、
    /// 下の字とボタンを動かさない）
    struct HeroShape: Equatable {
        /// 観光スポットか写真の id
        let id: String
        /// 写真の縦横比（幅 ÷ 高さ）。分からないまま開いたら nil（`heroFallbackRatio` の枠）
        let ratio: Double?
    }

    /// 決めてある形があればそれ、無ければ今分かっている形（別の場所の形は使わない）
    static func heroShape(pinned: HeroShape?, spot: OfficialSpot) -> HeroShape {
        heroShape(pinned: pinned, now: HeroShape(id: spot.spotId, ratio: spot.knownPhotoRatio))
    }

    /// 同じ写真なら決めてある形、違う写真なら今の形（旅の一冊の表紙も同じ決まり・`TripBookCover`）
    static func heroShape(pinned: HeroShape?, now: HeroShape) -> HeroShape {
        if let pinned, pinned.id == now.id { return pinned }
        return now
    }

    /// 頭の写真の枠の高さの上限。縦長の写真はこの高さに全体を収め、左右を黒く空ける
    static let heroMaxHeight: Double = 460
    /// 縦横比の分からない写真の枠（3 対 2）
    static let heroFallbackRatio: Double = 1.5

    /// 絵の大きさから縦横比（幅 ÷ 高さ）。絵が無い、つぶれた大きさなら nil
    static func ratio(of size: CGSize?) -> Double? {
        guard let size, size.width > 0, size.height > 0 else { return nil }
        return Double(size.width) / Double(size.height)
    }

    /// 頭の写真の枠の高さの決まり（頁ごと）
    enum HeroFit: Equatable {
        /// 写真1枚の頁: 上限 460
        case single
        /// 何枚かを払って見る頁: 上限 460、下限は 3 対 2（先頭が細長い写真でも、払った先の写真を小さくしない）
        case pager
        /// 旅の一冊の表紙: 上限は 3 対 4（幅いっぱいの縦の写真）。どの幅の iPhone でも、3 対 4 の写真の左右に黒い帯を出さない
        case bookCover
    }

    /// 頭の写真の枠の高さ。幅は画面いっぱい、高さは写真の形どおり（2026-12-27 owner 承認: 切らずに全体を見せる）
    static func heroHeight(width: Double, ratio: Double?, fit: HeroFit = .single) -> Double {
        guard width.isFinite, width > 0 else { return 0 }
        let whole = width / (LenientPhotoRatio(ratio).value ?? heroFallbackRatio)
        switch fit {
        case .single: return min(heroMaxHeight, whole)
        case .pager: return min(heroMaxHeight, max(width / heroFallbackRatio, whole))
        case .bookCover: return min(width * 4 / 3, whole)
        }
    }

    /// 頭の写真を上のバーの裏へ伸ばす量（旅の一冊の表紙・板 TripBook）。バーの2倍に届かない平たい写真は、
    /// 伸ばすとほとんどがバーに隠れるので、バーの下から見せる
    static func heroRise(height: Double, barHeight: Double) -> Double {
        height >= barHeight * 2 ? max(0, barHeight) : 0
    }

    /// 「1 / 10」（写真の下の行・板 SpotsMore）。**数えた数だけ**（紐づいた公開写真の枚数そのもの）。
    ///
    /// **並びの外を指さない。** 絞り込みで写真が減った回に
    /// 「5/3」と出さないため、いまの位置は枚数で止める。
    static func pagerLabel(page: Int, count: Int) -> String? {
        guard count > 0 else { return nil }
        let shown = min(max(page + 1, 1), count)
        return "\(shown) / \(count)"
    }

    /// シェアで配る文（モック5-6）。
    ///
    /// **公開スポットはサイトのページ（`/spots/<スラッグ>`）を入れる**（`pageURL`）。
    /// 以前は「ページがまだ無い」ので入れていなかったが、Web の main に
    /// `app/spots/[slug]` ができた（2026-09）。**下書きはページが建たない**
    /// （Web の `BUILD_DRAFT_SPOTS = false`）ので、呼ぶ側は `pageURL` で
    /// 公開のときだけ渡す。名前・地域・地図のリンクはそのまま。
    static func shareText(name: String, region: String?, mapURL: URL?, pageURL: URL? = nil) -> String {
        var parts = [name.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }
        if let region = region?.trimmingCharacters(in: .whitespaces), !region.isEmpty {
            parts.append(region)
        }
        if let pageURL { parts.append(pageURL.absoluteString) }
        if let mapURL { parts.append(mapURL.absoluteString) }
        return parts.joined(separator: "\n")
    }

    /// 撮影スポットのサイトのページ。**公開（`published`）のときだけ**。
    /// 形は Web と同じ `<サイト>/spots/<スラッグ>`（`trailingSlash` なし）。
    /// 下書き・スラッグ無しは nil——開けないリンクを配らない
    static func pageURL(slug: String, isDraft: Bool, siteBase: URL) -> URL? {
        let slug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isDraft, !slug.isEmpty else { return nil }
        return siteBase.appendingPathComponent("spots").appendingPathComponent(slug)
    }

    /// 写真から作った撮影地（`DerivedSpot`）のサイトのページ（`<サイト>/location/<スラッグ>`）。
    ///
    /// 🔴 **公開の写真が1枚以上ある撮影地のときだけ**（2026-10-07・全国の戦略「共有のリンクを
    /// 検索に強いページへ戻す」）。Web は公開の一覧（`photos.json`）から1枚以上ある撮影地の
    /// ページを建てる（写真1枚の `/location/福岡` も 200・無い撮影地は 404 を確かめた）。
    /// 自分の下書き（`published == false`）や公開範囲を絞った写真（`audience` あり）は
    /// 公開の一覧に載らないので、それだけの撮影地にリンクを付けると**開けないリンクを配る**。
    /// スラッグは呼ぶ側が `LocationSlug.make`（Web の `slugify(_, "location")` と同じ）で作ったもの
    static func locationPageURL(slug: String, photos: [Photo], siteBase: URL) -> URL? {
        let slug = slug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty, photos.contains(where: isOnPublicSite) else { return nil }
        return siteBase.appendingPathComponent("location").appendingPathComponent(slug)
    }

    /// 静的サイトの公開の一覧に載る写真か（下書きでも、公開範囲を絞った写真でもない）
    static func isOnPublicSite(_ photo: Photo) -> Bool {
        guard photo.published != false else { return false }
        let audience = photo.audience?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return audience.isEmpty
    }

    /// 端末の地図アプリへの行き先。**座標があるときだけ**
    /// （無い地点に「地図で見る」を出さない）。
    static func mapURL(name: String, coords: Photo.Coords?) -> URL? {
        guard let coords else { return nil }
        var components = URLComponents(string: "https://maps.apple.com/")
        components?.queryItems = [
            URLQueryItem(name: "ll", value: "\(coords.lat),\(coords.lng)"),
            URLQueryItem(name: "q", value: name),
        ]
        return components?.url
    }

    // MARK: - 台帳の撮影スポット（モック13・`OfficialSpotView`）

    /// 撮影スポットの頁の行動の札（名前の下の3つ）。
    enum OfficialAction: Hashable {
        /// 行きたい（♥）
        case wish
        /// 旅行プランに入れる（`TripAddSheet`・2026-11-10 札 #521）
        case trip
        /// アプリの中の地図でこのスポットを開く（`OfficialSpotMapView`）。**札の行の下の段**（`officialMapActions`）
        case map
        /// 下見（空から見た立体の地図・`SpotLookView`・2026-12-22）。「地図で見る」の右
        case look
        /// 経路（今いる場所からの時間と道すじ・`SpotRouteView`）
        case directions
    }

    /// 並べる札。**座標が無ければ「地図で見る」「経路」を出さない**（無い地点に押せる札を置かない）。
    ///
    /// 2026-10-11 判断（owner「おすすめで」）:
    ///  - 「地図で見る」は**アプリの中の地図**へ。以前はここだけ Apple のマップへ飛んでいた
    ///    （マイページ・探すの「地図で見る」はアプリの中の地図）。同じ語で行き先が割れていた
    ///  - 外の地図へ出るのは「経路」として別に1つ（頁に経路が無かった）。地図のタブの札
    ///    （`PhotoMapView.officialCard`）の「経路」と同じ語・同じ挙動
    ///  - **シェアは右上の1つだけ**。板 SpotDetail は右上と札の行の両方に置いているが、同じ操作が
    ///    1画面に2つあった（owner の指摘）。右上は板の「写真の上」の型（戻る・シェア）なので残し、
    ///    札の行のシェアの枠に「経路」を入れた
    ///
    /// 2026-11-10（札 #521）: 「旅行プランに入れる」を足した。札が4つになると字が切れるので、
    /// 「地図で見る」は札の行の下の段へ寄せた（`officialMapActions`）
    static func officialActions(hasCoords: Bool) -> [OfficialAction] {
        hasCoords ? [.wish, .trip, .directions] : [.wish, .trip]
    }

    /// 札の行の下の段（座標があるときだけ）。
    ///
    /// 2026-12-22 判断: 「下見」は上の札の行に足さず、「地図で見る」と半分ずつ並べる。上に4つ並べると、390 の画面でも
    /// 札1つが 84pt しかなく「旅行プランに入れる」が入らない（全部が縦に積まれて頁が 200pt ほど長くなる）。
    /// どちらも場所を地図で見る操作なので同じ段に置き、頁の長さも変わらない
    static func officialMapActions(hasCoords: Bool) -> [OfficialAction] {
        hasCoords ? [.map, .look] : []
    }

    /// 小見出し（モックの "PHOTO SPOT"）。
    ///
    /// 🔴 **下書きを「公式」と名乗らない。** 索引の全件が運営未確認の下書き
    /// （機械が1日で書いた・2026-09-25）なので、`published` になるまで
    /// 小見出しの段階でそう言う（`isDraft`）
    static func eyebrow(review: Bool) -> String {
        review ? L("下書き\u{2002}未確認", "DRAFT\u{2002}UNREVIEWED") : L("観光スポット", "PHOTO SPOT")
    }

    /// 観光スポットの頁の節（見出しの眉を持つもの）
    enum Section: CaseIterable {
        case about, visit, guide, examples
    }

    /// 節の見出しの眉（字）と、その読み上げ。2026-12-02 判断（owner「言葉を揃えるをしよう」）: 日本語の表示は Web と同じ日本語の眉
    /// （「概要」は読み上げで使っていた言い方で、Web もこれにした）。
    /// 2026-12-07 判断（札 #844）: 作例の節の眉は「写真」。「作例」は中の言葉で、Web も外した（journey.photo-web #860）。英語の表示は英字の大文字の眉
    static func sectionEyebrow(_ section: Section) -> (text: String, spoken: String) {
        switch section {
        case .about: return (L("概要", "ABOUT"), L("概要", "About"))
        case .visit: return (L("案内", "VISIT"), L("案内", "Visit"))
        case .guide: return (L("撮り方", "GUIDE"), L("撮り方", "Guide"))
        case .examples: return (L("写真", "PHOTOS"), L("写真", "Photos"))
        }
    }

    /// 下書きの注意文。**下書きでなければ nil**（帯ごと出さない）。
    ///
    /// **日付は文に組み込んで返す**——生の値を `Text` に渡さない（4.6d の趣旨）。
    /// 時刻まで入った値が来ても日付までに切り、読めない値なら括弧ごと落とす
    static func reviewNotice(review: Bool, draftedAt: String?) -> String? {
        guard review else { return nil }
        guard let (y, m, d) = TakenDay.ymd(draftedAt) else {
            return L("運営の下書きです。まだ確認していません", "Unreviewed draft by our team")
        }
        let day = String(format: "%04d-%02d-%02d", y, m, d)
        return L("運営の下書きです。まだ確認していません（下書き作成 \(day)）",
                 "Unreviewed draft by our team (drafted \(day))")
    }

    /// 「[都道府県] · [市区町村] · N枚の写真」。地域が無ければ枚数だけ
    /// （N は `Photo.spotId` で紐づいた公開写真を数えた値）
    /// `photoCount` が nil なら枚数を言わない（写真の一覧を持たない画面から開いたとき。0 と言うと事実と違う）。
    /// **0 枚なら数を出さず、最初の1枚への誘い**（`firstPhotoInvite`・2026-10-21・run 609 の 13e・70 で
    /// 「0枚の写真」と出ていた。0 は実績にならず、空っぽの場所に読ませる）
    static func subtitle(region: String?, photoCount: Int?) -> String {
        var parts: [String] = []
        if let region = region?.trimmingCharacters(in: .whitespaces), !region.isEmpty {
            parts.append(region)
        }
        if let photoCount {
            parts.append(photoCount == 0
                         ? firstPhotoInvite
                         : L("\(photoCount)枚の写真", photoCount == 1 ? "1 photo" : "\(photoCount) photos"))
        }
        return parts.joined(separator: "\u{2002}")
    }

    /// 上の行がなりうる、いちばん長い文（場所を取るためだけに使う）。写真の一覧を持たない頁（`hasList` が false）には枚数が付かない
    static func longestSubtitle(region: String?, hasList: Bool) -> String {
        subtitle(region: region, photoCount: hasList ? 0 : nil)
    }

    /// 写真がまだ0枚の撮影スポットに添える誘い（数の代わり）。地図の一覧の行・スポットの見出しで同じ言葉
    static var firstPhotoInvite: String { L("最初の1枚はあなたから", "Be the first to post here") }

    /// `OfficialSpotView` の `photosKnown` に渡す値。**写真の一覧が取れなかった回だけ false**
    /// ——取れなかったのに空を渡すと「この場所の写真（0）まだありません」と言っていた
    /// （`StoryViewerView` が `photosKnown: false` を渡すのと同じ理由）。
    /// 取れていて空なら本当に0件なので true のまま
    static func photosKnown(loadFailed: Bool, photos: [Photo]) -> Bool {
        !(loadFailed && photos.isEmpty)
    }
}
