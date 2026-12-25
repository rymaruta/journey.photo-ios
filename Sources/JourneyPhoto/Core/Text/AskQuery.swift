import Foundation

/// 探すの欄に打った字を、**今の字の検索**のままにするか、**AI の答え**にするかを決める（札 #652・案 A）。
///
/// 欄は1つのまま（2026-11-20 owner 承認・Artifact「AI に頼む」8版）:
/// - 「京都」「夕日」のような語、「京都 紅葉 夜」のように語を並べただけの文は、今の字の検索と
///   「こう読みました」（札 #623・言葉の表）のまま。**AI を呼ばず、回数も使わない**
/// - 頼みや質問の形（「教えて」「どこ」「作って」「近くで」「〜には」「？」など）は AI の答え（回数を1回使う）
///
/// 2026-11-20 判断: Artifact は「季節、時間帯、県、近さが読めたとき」も答えの形にする案だった。そのまま作ると
/// 「夕日」の1語で1日3回の回数を使ってしまう（今の文で探すは回数を数えていなかった）。語を並べただけの文は
/// 言葉の表で読めば足りるので、**頼みと質問の形だけ**を AI に回す。「京都 紅葉 夜」の「こう読みました」は
/// 答えの形の一部（読み取りの札）として残る。
///
/// 画面を持たない層なので Linux の `swift test` で確かめる（`AskQueryTests`）。
enum AskQuery {

    enum Form: Equatable {
        /// 今の字の検索（と、語を並べた文なら言葉の表の読み取り）
        case words
        /// AI の答え
        case ask
    }

    /// 頼みと質問の言葉（畳んだ字に当てる）
    static let askMarkers: [String] = [
        "教えて", "おしえて", "ください", "下さい", "ちょうだい",
        "どこ", "どう", "どれ", "どんな", "どの", "何", "なに", "なん", "いつ", "だれ", "誰", "なぜ", "どうして",
        "作って", "つくって", "組んで", "立てて", "探して", "さがして", "調べて", "選んで", "決めて",
        "知りたい", "行きたい", "いきたい", "見たい", "撮りたい", "したい",
        "おすすめ", "オススメ", "お勧め", "お薦め", "おススメ",
        "近く", "近所", "この辺", "周り",
        "コツ", "こつ", "方法", "やり方", "仕方", "しかた", "撮り方", "使い方", "付け方", "つけ方",
        "持ち物", "持っていけば", "持って行けば", "服装",
        "ですか", "ますか", "でしょう", "だろう",
    ]

    /// 文の終わりで質問と分かる形（「金沢で雨の日に行ける所は」「ストーリーに曲を付けるには」）
    static let askEndings: [String] = ["は", "には", "って", "か", "の", "？", "?"]

    /// 英語の質問の頭
    static let englishLeads: [String] = [
        "how ", "what ", "where ", "when ", "which ", "why ", "who ", "can ", "could ", "should ", "is ", "are ",
        "do ", "does ", "recommend", "suggest", "plan ", "tell ", "show me", "find ", "best ", "help ",
    ]

    /// AI の答えにするか
    static func form(_ raw: String, scope: SearchScope = .all) -> Form {
        guard scope != .people else { return .words }
        let text = SearchSentence.fold(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3, !text.hasPrefix("@"), !text.hasPrefix("#") else { return .words }
        let lower = text.lowercased()
        if text.contains("？") || text.contains("?") { return .ask }
        if englishLeads.contains(where: { lower.hasPrefix($0) }) || lower.contains("near me") || lower.contains("nearby") {
            return .ask
        }
        if askMarkers.contains(where: { text.contains($0) }) { return .ask }
        // 終わりの「は」「には」「って」「か」は、ひらがなでない字（漢字、片仮名）を含む文だけ（「わかは」のような語は外す）
        let hasKanjiOrKana = text.unicodeScalars.contains { SearchSentence.isKanji($0) || SearchSentence.isKatakana($0) }
        if hasKanjiOrKana, text.count >= 4, askEndings.contains(where: { text.hasSuffix($0) }) {
            // 「京都の」「夕日の」は語のかけら。終わりの「の」は質問の形（「〜あるの」）だけ
            if text.hasSuffix("の") { return text.hasSuffix("あるの") || text.hasSuffix("いいの") ? .ask : .words }
            return .ask
        }
        return .words
    }

    // MARK: - 頼みの中身（アプリが選ぶための型）

    /// 頼みから読む「何を」。**選ぶのはアプリ**（AI は場所を作らない・Artifact「仕組み」）
    struct Intent: Equatable {
        /// 現在地から近い所（「近くで」「この辺」）
        var near = false
        /// 旅行プランを作ってほしい（「1泊2日の旅行プランを作って」）
        var plan = false
        /// 使い方の質問（「ストーリーに曲を付けるには」）
        var howTo = false
        /// 観光スポットを探している（「おすすめ」「〜所」「〜スポット」、季節や時間帯や地名が読めた）
        var spots = false
    }

    /// 現在地や名前の近くを言う言葉。**表はここだけ**（2026-12-23 判断: 探す条件の側にも別の表があり、「この付近で」「駅のそばで」で
    /// 近さを使うのに現在地を取らなかった）。当てるときは `nearRanges` か `mentionsNear` を通す
    static let nearWords = ["近く", "近所", "この辺", "このへん", "周り", "まわり", "周辺", "近辺", "そば", "付近", "near me", "nearby", "around here"]

    /// 近くの言葉がある所（畳んだ小文字の字で）。ひらがなの「まわり」「そば」は「〜のまわり」「〜のそば」「このまわり」と、
    /// 「駅まわり」「兼六園そば」だけ（「見てまわりたい」「おいしいそば」「ひまわり」は近くではない）。
    /// 名前のすぐ後ろの「そば」は、食べる話（「深大寺そばはどこで食べられる？」）なら近くではない。
    /// `after`: 観光スポットの名前が終わる所
    /// `sentence`: 文の全部（`chars` は、ほかの言葉に使った字を空けてあることがある）
    static func nearRanges(in chars: [Character], after nameEnds: Set<Int> = [], sentence: String? = nil, inPlace: Bool = false) -> [Range<Int>] {
        nearPhrases(in: sentence.map(Array.init) ?? chars, after: nameEnds, inPlace: inPlace).map(\.range) + nearWords.flatMap { word -> [Range<Int>] in
            AskConditions.ranges(of: Array(word), in: chars).filter { r in
                let after = String(chars[r.upperBound...].prefix(3))
                if word == "周り" { return !["た", "ま", "方"].contains { after.hasPrefix($0) } }
                guard word == "まわり" || word == "そば" else { return true }
                let before = r.lowerBound > 0 ? chars[r.lowerBound - 1] : " "
                guard before == "の" || before == "こ" || before == "駅" || nameEnds.contains(r.lowerBound) else { return false }
                if word == "そば", nameEnds.contains(r.lowerBound),
                   (sentence ?? String(chars)).range(of: "食べ|食う|うまい|旨い|おいしい|美味し|名物|店|屋", options: .regularExpression) != nil { return false }
                if word == "まわり" { return !["たい", "ます", "方"].contains { after.hasPrefix($0) } }
                // 食べるそば。「〜のそばを歩きたい」は近く
                if after.hasPrefix("を") { return ["を歩", "を散", "を通", "を巡", "を回"].contains { after.hasPrefix($0) } }
                return !["屋", "が食", "が有", "の花", "がおい", "が美味"].contains { after.hasPrefix($0) }
            }
        }
    }

    /// 現在地を言う言葉（「いまいるところ」「現在地」「ここ」「私がいる場所」「家」）。「鹿がいるところから近い」のいるところは違う
    private static let herePattern = "((今|いま)(い|居)る(ところ|とこ|所|場所|位置)|((?<![\\p{L}ー])|(私|わたし|僕|ぼく|俺|自分)(が|の))(い|居)る(ところ|とこ|所|場所)|現在(地|位置)|(今|いま)の(場所|位置)|ここ|(?<![\\p{L}ー])(家|自宅|うち)(?=から))"
    /// 歩いて行ける近さ。「行ける」か、分と範囲が書かれているときだけ。
    /// 2026-12-23 判断: 前は「徒歩で」だけでも近くと読み、「徒歩で入れる洞窟」「徒歩で京都を観光」「尾瀬は徒歩で何時間」を現在地から3kmに絞っていた。
    /// 「歩いて行ける島」は、海を渡れる島のこと
    private static let walkPattern = "((歩いて|あるいて|徒歩で|歩きで)(すぐ)?\\s*(行け|いけ|着け)(?!な|(る|ます)\\s*(無人|小)?(島|しま))|(歩|ある)ける(距離|範囲)|徒歩圏内?"
        + "|徒歩(約|およそ)?[0-9一二三四五六七八九十]+分((以内|圏内?)|(くらい|ぐらい|ほど|程度)?(?=の|で(行|い|着)|に(あ|何|な))))"
    /// 歩いて行けるかだけを聞く形（「歩いて行ける？」「徒歩で行けますか」）。後ろに探す物が無いので、近くの所を探していない
    private static let walkQuestionEnd = "^(る|ます)?(の|ん)?(です)?(か|かな|かしら)?(ね)?[\\s?？。]*$"
    /// 歩いて行けるか、何分かを聞く言い方（「清水寺は歩いて行ける？」「徒歩でどのくらい？」）。アクセスの質問
    static let walkAccessPattern = "(歩いて|あるいて|徒歩で|歩きで|すぐ)も?\\s*((行|い|着)け(る|ます)(の|ん)?(です)?(か|かな|かしら)?ね?[\\s?？。]*$|(何|なん)(分|時間)|(どの|どれ)(くらい|ぐらい))"

    /// 前に出した所へ歩いて行けるかだけの短い質問か（「歩いて行ける？」「徒歩で何分？」「徒歩での行き方」）
    static func asksOnlyWalk(_ text: String) -> Bool {
        text.range(of: "^\\s*(駅から)?(\(walkAccessPattern)|徒歩での行き(方|かた))[^、。]{0,6}$", options: .regularExpression) != nil
    }

    /// 前に出した所が近いかだけの短い質問か（「ここから近い？」「家から近いのはどれ？」）。「ここから近い温泉は？」は、探している
    static func asksOnlyNear(_ text: String) -> Bool {
        text.range(of: "^\\s*(ここ|家|うち|自宅|現在地)から(一番|いちばん|最も)?\\s*(近い|ちかい|遠い|とおい)(の|のは|のって)?、?(どれ|どこ)?(です|でしょう)?(か|の|かな)?[\\s?？。]*$", options: .regularExpression) != nil
    }

    /// 言葉の表に収まらない、現在地からの近さの言い方（「いまいるところから近い」「歩いて行けそうな」「すぐ行ける」）。`walks`: 歩いて行ける近さ。
    /// 起点が書かれていれば、現在地の近くではない（「駅から歩いて行ける所」）。起点が観光スポットの名前なら、その所の近く。
    /// 名前があって、起点になっていなければ（「兼六園は徒歩で行ける？」）、その所への行き方の質問。
    /// `inPlace`: 地名が書かれている（「京都で歩いて行けるお寺」）。歩く近さと「すぐ」は、現在地からとは限らないので読まない
    static func nearPhrases(in chars: [Character], after nameEnds: Set<Int> = [], inPlace: Bool = false) -> [(range: Range<Int>, walks: Bool)] {
        let text = String(chars)
        func all(_ pattern: String) -> [Range<Int>] {
            var out: [Range<Int>] = []
            var at = text.startIndex
            while at < text.endIndex, let r = text.range(of: pattern, options: .regularExpression, range: at..<text.endIndex), !r.isEmpty {
                let start = text.distance(from: text.startIndex, to: r.lowerBound)
                out.append(start..<(start + text.distance(from: r.lowerBound, to: r.upperBound)))
                at = r.upperBound
            }
            return out
        }
        let most = "(一番|いちばん|最も|もっとも)"
        let here = all(herePattern + "(から|に|の)?[、\\s]*\(most)?[、\\s]*(近い|ちかい|近く|ちかく|近場|近所|(から|で)?\\s*(すぐ|\(walkPattern)|行け|いけ))")
            + all("現在(地|位置)(?=(の|で|に)(?!(設定|使|許可|表示|出|オフ|オン|取|変|共有|公開|登録|更新)))")
        /// 「駅から」「空港から」「金沢から」のように、起点が現在地でないか
        func startsElsewhere(_ r: Range<Int>) -> Bool {
            if here.contains(where: { $0.overlaps(r) || $0.upperBound == r.lowerBound }) { return false }
            let before = String(chars[..<r.lowerBound])
            // 「頂上まで歩いて行ける山」「子どもでも歩いて行ける滝」「潮が引くと歩いて行ける所」「車を降りてすぐ行ける所」は、所の特徴
            if before.range(of: "(まで|までは|(子ども|こども|子供|誰|だれ|初心者|お年寄り|高齢者|老人)でも|とき|時|ときに|時に|頃|ころ|引くと|引けば|すると|(降り|おり|渡っ|着い|出)て)[、\\s]*$", options: .regularExpression) != nil { return true }
            if let from = before.range(of: "(から|より)(は|も|なら)?[、\\s]*$", options: .regularExpression) {
                return !nameEnds.contains(before.distance(from: before.startIndex, to: from.lowerBound))
            }
            return before.range(of: "(駅|停|港|ホテル|宿|旅館|インター|ic)[^、。]{0,8}から[^、。]{0,6}$|駅(近|チカ)[^。]{0,4}$", options: .regularExpression) != nil
        }
        func onlyAsks(_ r: Range<Int>) -> Bool {
            // 「どこか歩いて行ける？」は、所を探している
            String(chars[r.upperBound...]).range(of: walkQuestionEnd, options: .regularExpression) != nil
                && String(chars[..<r.lowerBound]).range(of: "(どこか?|いい所|いいところ|ここから)[、\\s]*$", options: .regularExpression) == nil
        }
        let walks = all(walkPattern).filter { !startsElsewhere($0) && !onlyAsks($0) }
        let quick = all("(?<!もう)すぐに?\\s*(行け|いけ)(る|そう)").filter { !startsElsewhere($0) && !onlyAsks($0) }
        // 「海に一番近い駅」「海が一番近い温泉」「見頃が一番近い桜」「本州で最も近い島」は、現在地からではない
        let notPlace = "(?!\\s*(駅|空港|港|バス|インター|コンビニ|時期|うち|内|将来|日|国|海外|外国))"
        let nearest = all("(?<![にらりが]|[州道県島国]で)\(most)\\s*(近い|ちかい)\(notPlace)") + all("^\\s*(近い|ちかい)(?=\\p{Han}|\\p{Katakana}|ところ|\\s)\(notPlace)")
        let around = all("(?<![ぁ-んー&&[^の]])ちかく(?=の|で|に(?!な)|は|なら|だと|[\\s、。?？]|$)")
            // 「大阪の近場でおすすめ」「京都の最寄りの温泉」は、その町の話
            + (inPlace ? [] : all("(近場|ここらへん|ここら辺|ここいら)(?!な)|最寄り?の(?!\\s*(駅|バス|停|インター|空港|港|駐車|コンビニ|トイレ))"))
        let byFoot = (walks.map { ($0, true) } + quick.map { ($0, false) }).filter { r, _ in
            if !nameEnds.isEmpty {
                let before = String(chars[..<r.lowerBound])
                guard let from = before.range(of: "から(も|は)?[、\\s]*$", options: .regularExpression) else { return false }
                return nameEnds.contains(before.distance(from: before.startIndex, to: from.lowerBound))
            }
            return !inPlace || here.contains { $0.overlaps(r) || $0.upperBound == r.lowerBound }
        }
        return byFoot + (nameEnds.isEmpty ? here + nearest + around : around).map { ($0, false) }
    }

    static func mentionsNear(_ text: String) -> Bool { !nearRanges(in: Array(text)).isEmpty }

    static let planWords = ["プラン", "旅程", "日程", "泊", "日帰り", "itinerary", "trip plan", "day trip"]
    static let howToWords = [
        "使い方", "やり方", "方法", "仕方", "しかた", "付け方", "つけ方", "には", "できる", "どうやって", "どこから",
        "ストーリー", "投稿", "メッセージ", "dm", "アルバム", "すれちが", "乗車券", "トランク", "硬貨", "行きたい場所",
        "公開範囲", "ブロック", "通報", "下書き", "how do i", "how to", "how can i",
    ]
    static let adviceWords = ["コツ", "こつ", "撮り方", "方法", "やり方", "設定", "持ち物", "持って", "服装", "tips", "how to shoot", "what to pack"]
    static let spotWords = ["場所", "スポット", "名所", "観光", "絶景", "景色", "見どころ", "みどころ", "行ける", "撮れる", "撮影地"]
    /// 「所」「ところ」と英語の語は、語として当てる（2026-12-01 判断）。前は「所要時間」「観光案内所」「今のところ」
    /// 「review」でも観光スポットを探す頼みと読み、関係ない札を出していた
    static let spotPatterns = [
        placeCharacter,
        "(?<!今の|この|その)ところ",
        "\\b(places?|spots?|where|sightseeing|views?)\\b",
    ]

    static let placeCharacter = "(?<![案内務役究住台便長短近])所(?![要持属得在有])"

    // MARK: - アプリの使い方の質問

    /// アプリの機能の言葉。場所を探す言葉が無ければ、見たいものの言葉（花、家族、人気）が入っていても使い方の質問
    static let appWords = ["ストーリー", "投稿", "メッセージ", "アルバム", "すれちが", "乗車券", "トランク", "硬貨", "公開範囲", "非公開に", "全体に公開",
                           "公開をやめ", "公開を止め", "公開にし", "公開にす", "通報", "下書き", "通知", "フォロー", "フォロワー", "いいねを", "いいねが", "いいねし",
                           "プロフィール", "アカウント", "ログイン", "退会", "ブックマーク", "お気に入りに入れ", "お気に入りから", "行きたいに入れ", "行きたいに追加"]
    /// 写真などをアプリで扱う言い方（「花の写真にタグを付けるには」「夕日の写真を保存するには」）。「写真を撮るには」は入れない
    static let appPattern = "(写真|動画|画像|プラン|観光スポット|行きたい場所|地図|マップ|アイコン|コメント|タグ|リンク)[^、。,？?]{0,8}(付け|つけ|保存|消|削除|共有|シェア|招待|送|載せ|並べ替|編集|直す|直し|変え|変更|追加|登録|入れ|隠|戻)"

    /// アプリの使い方の質問か（2026-12-23 判断）。「共同アルバムに家族を招待するには？」を、家族で行ける所を探す質問と読んで、
    /// 使い方の頁の代わりに動物園の札を出していた。
    /// 「〜には」「できる」だけでは決めない（「金沢には何がある？」「鹿に会うには？」は観光スポットを探している）
    static func asksHowToUse(_ raw: String) -> Bool {
        let typed = SearchSentence.fold(raw).lowercased()
        if asksAboutPrivacy(typed) || asksAboutTripPlans(typed) { return true }
        // 「お気に入りに入れた温泉ってどこで見れるの？」「保存した場所はどこ？」は、アプリの中の置き場所
        if typed.range(of: savedPlacePattern, options: .regularExpression) != nil { return true }
        // 「撮影した場所をつけるやり方」の場所は、写真の欄の名前
        let text = typed.replacingOccurrences(of: photoPlacePattern, with: "撮影地", options: .regularExpression)
        // 「撮影場所を変えて紅葉を探したい」は、観光スポットを探している
        let namesPhotoPlace = typed.range(of: photoPlacePattern, options: .regularExpression) != nil
            && typed.range(of: "探|さがし|見たい|みたい|撮りたい|とりたい", options: .regularExpression) == nil
        // 機能の名前と、写真の欄の名前にある「場所」「観光スポット」「撮影地」は、場所を探す言葉に数えない
        var rest = text
        if namesPhotoPlace || text.range(of: appPattern, options: .regularExpression) != nil {
            for name in ["行きたい場所", "観光スポットのページ", "撮影地"] { rest = rest.replacingOccurrences(of: name, with: "") }
        }
        // 「行きたいに入れた滝を消すやり方」の行きたいは、機能の名前
        rest = rest.replacingOccurrences(of: "行きたい(?=に(入れ|追加|登録))", with: "", options: .regularExpression)
        guard !mentionsSpot(rest), !rest.contains("行きたい") else { return false }
        func hit(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let inApp = hit(whereInAppPattern)
        // 「京都で写真を投稿するならどこがいい？」は場所を探している。「下書きはどこ？」「どこで設定する？」は使い方
        if text.contains("どこ"), !inApp { return false }
        let how = ["には", "使い方", "やり方", "方法", "手順", "仕方", "しかた", "どうやって"].contains { text.contains($0) }
            || hit("(付け|つけ|消し|変え|替え|直し|載せ|送り|作り|開き|入れ|戻し|外し|隠し|保存し|共有し|設定し|投稿し)(方|かた)")
        if !how, !inApp, wantsSubjectToPost(text) { return false }
        if appWords.contains(where: text.contains) || AskHelpPages.containsWord(text, "dm") { return true }
        guard how || inApp || ["したい", "できる", "できます", "how "].contains(where: text.contains) else { return false }
        return namesPhotoPlace || hit(appPattern) || !AskHelpPages.matching(raw).isEmpty
    }

    /// 写真や自分のことが、だれに、どこまで見えるかの質問（「家の近くで撮った写真のせたら住所ばれない？」「写真の場所を隠したい」）。
    /// 2026-12-23 判断: 「近く」「場所」を読んで現在地を取りに行き、近くの観光スポットを出していた。
    /// 「あまり知られていない場所」「武将が隠れた場所」「だれでも見られる夜景」は、観光スポットを探している
    static func asksAboutPrivacy(_ raw: String) -> Bool {
        let text = SearchSentence.fold(raw).lowercased()
        func hit(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        let mine = "(住所|住んで(い)?る(所|ところ|場所|町|街)|自宅|(?<![\\p{L}ー])(家|うち)|居場所|位置情報|個人情報|本名|名前|顔|学校|職場|身元|身バレ)"
        let place = "(撮影地|撮影場所|撮影した場所|撮った場所|とった場所|位置|場所|地名|gps)"
        let post = "(写真|投稿|ストーリー|画像|動画|アカウント|プロフィール|アルバム|載せ|のせ|アップ|あげ[たるて])"
        // 「呼ばれる」「選ばれた」「がんばれ」「えらばれ」のばれは、知られることではない
        let leak = "(?<![呼選結学並運飛遊及叫尊喜忍転滅んよす])(?<!えら|なら(?=ばれ(て|る|た))|はこ|まな|[^も]し)ばれ|バレ(?![ーエンリルッ])|特定(され|できちゃ|できる(の|か|[?？]|$))|(知|し)られ(たくな|ちゃ|る(か|の|こと|？|\\?|$)|ま(す|せん)|ない(か|よね|？|\\?|$))|(分|わ)かっちゃ|(分|わ)かってしま|(?<!木)漏れ(?!日)|(?<!こ)もれ(る|ない|ちゃ)"
        let hide = "隠(し|す|せ|したい)|かく(し(たい|て|とく)|す(に|方|こと|？|\\?|$)|せ[るま])|伏せ(た|て|る)|ぼか(し|す|せ)|(見|み)せたくな|(見|み)られたくな|(出|だ)し(たくな|ちゃ)"
        if hit("身バレ|身ばれ|鍵(アカ|垢)|プライバシー|ストーカー(?!城)") { return true }
        if hit("\(mine)[^。]{0,14}(\(leak))") || hit("(\(leak))[^。]{0,8}\(mine)") { return true }
        if hit("(\(mine)|\(place))(の(名前|情報|所))?(だけ|とか)?(を|は|って|も|が)?(人に|他人に|だれにも|誰にも|みんなに)?(\(hide))"), !seeksScenery(text, after: hide) { return true }
        if hit("\(post)[^。]{0,16}\(place)[^。]{0,8}(\(leak))") { return true }
        // 「写真に位置情報って残る？」「位置情報を消したい」
        if hit("(位置情報|gps)[^。]{0,8}(残|消|切|オフ|オン|付(い|く|け)|つ(い|く|け)|載|入って|送ら|(分|わ)か|見え|公開)") { return true }
        // だれに見えるか
        if hit("\(post)[^。]{0,14}(誰|だれ|知らない人|他人|全員|みんな|会社の人|親|友達|友だち)(に|が|でも|にも|まで|から)[^。]{0,6}((見|み)(え|られ|れ)(る|ます|ちゃ|たくな)|(見|み)られ?たくな)[^。]{0,4}([?？]|の|か|な|$)"),
           !hit("(見|み)(え|られ|れ)る[^。?？]{0,4}(所|ところ|場所|スポット|夜景|景色|絶景)") { return true }
        return hit("(知らない人|他人|他の人|ほかの人|会社の人|親|誰にも|だれにも)[^。]{0,6}(見|み)(せたくな|られたくな)")
            || (hit("(フォロワー|友達|友だち|親しい友達|家族|自分|仲間)(だけ|のみ)(に|が|で)[^。]{0,8}((見|み)せ(たい|る|れ|られ)|公開|共有|(見|み)(られ|れ|え)るように)") && !seeksScenery(text, after: "(見|み)せ"))
    }

    /// 写真や投稿ではなく、見に行く景色や所を探しているか（「家族だけに見せたい絶景スポット」「顔が隠せる撮影スポット」）。
    /// 「夜景の写真を友達だけに見せたい」「滝の場所を隠したい」は、写真のこと。`phrase`（見せる、隠す）の後ろだけを見る
    private static func seeksScenery(_ text: String, after phrase: String) -> Bool {
        if text.range(of: "(写真|画像|動画)(?!が?(撮れ|撮り|映え|スポット))|投稿|ストーリー|アカウント|プロフィール|アルバム|アップ|公開|共有|撮った|とった|撮影した|載せ|のせ", options: .regularExpression) != nil { return false }
        guard let r = text.range(of: phrase, options: .regularExpression) else { return false }
        let text = String(text[r.upperBound...])
        return text.range(of: "スポット|名所|絶景|景色|(?<![住場])\(placeCharacter)", options: .regularExpression) != nil || namesScenery(text)
    }

    /// 見たいもの（紅葉、夜景、滝）が書かれているか
    private static func namesScenery(_ text: String) -> Bool {
        let chars = Array(text)
        return (AskTopic.subjects + AskTopic.seasonal).contains { t in
            t.words.contains { w in AskConditions.ranges(of: Array(AskSpotIndex.key(w)), in: chars).contains { AskSpotIndex.startsWord(chars, $0) } }
        }
    }

    /// 旅行プランの使い方の質問（「旅行の計画って友だちと一緒に編集できますか？」「旅程を共有するには？」）。
    /// 「旅行の計画を立てたい、京都でおすすめは？」「友だちと行く旅行プランを作って」は、場所や旅行プランを求めている
    static func asksAboutTripPlans(_ raw: String) -> Bool {
        let text = SearchSentence.fold(raw).lowercased()
        func hit(_ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        guard hit("(旅行|旅)の?(プラン|計画|予定|日程|しおり)|旅程|行程表|(作った|保存した|前の|この)(プラン|日程|しおり)"),
              !hit("おすすめ|オススメ|お勧め|見たい|行きたい|教えて(?=.{0,4}(所|場所))|どこがいい|どこに行") else { return false }
        let handle = "(編集|共有|シェア|招待|保存|削除|消(す|し|せ|え)|直(す|し|せ)|書き直|並べ替|並び替|印刷|pdf|コピー|書き出|送(る|り|れ|っ)|見せ|(後|あと)から(足|変)|追加|カレンダー)"
        // 「一緒に作れる？」。「一緒に行く旅行のプランを作れる？」は、作ってほしい
        let together = "((一緒に|いっしょに|共同で|みんなで|2人で|二人で|複数人で)(作れ|つくれ|作る(に|こと)|立てられ|組め|いじれ|触れ|変えられ|見られ|見れ))"
        let asks = "できる|できます|できない|れる|れます|せる|せます|える|えます|には|方法|やり方|しかた|仕方|手順|どうやって|どうすれば|どう(見|み)る|どこ(から|で|[?？]|$)|(し|消し|直し|送り|見せ|変え|並べ)(方|かた)|したい"
        // 「旅行の計画中です。みんなで見られる紅葉スポットは？」は、前置きのあとで所を探している
        if hit("(旅行|旅)の?(計画|予定|日程)"), !hit("には|方法|やり方|しかた|仕方|手順|どうやって|どうすれば|(編集|共有|追加|保存|削除|招待|変更)(を|も)?でき"), namesScenery(text) { return false }
        return hit("\(handle)|\(together)") && hit(asks)
    }

    /// 写真に付ける撮影地のこと（「撮影した場所をつける」「撮影場所の変え方」）。「夕日を撮影した場所を教えて」は、場所を探している
    static let photoPlacePattern = "(撮影した|撮った|とった)(場所|所|ところ)(?=(を|も|の)?(後から|あとから|後で|あとで)?(付け|つけ|入れ|変え|替え|直|編集|登録|消|追加|設定))"
        + "|撮影(場所|スポット|地)(?=(を|も|の)?(後から|あとから|後で|あとで)?(付け|つけ|入れ|変え|替え|直|編集|登録|消|追加|設定))"

    /// 入れた物、保存した物をどこで見るか。「保存されている町並みはどこで見られる？」「写真で見た滝はどこ？」は観光スポットを探している。
    /// 2026-12-23 判断: 「〜に入れた」「〜に登録した」は、アプリの入れ物に入れたときだけ（「世界遺産に登録したお寺はどこ？」は探している）。
    /// 「お気に入り」「保存した」は、文の頭か「私の」のあとだけ（「地元の人のお気に入りの滝」「昔の町並みを保存した所」は探している）
    static let savedPlacePattern: String = {
        let box = "((お気に入り|行きたい|保存|旅行)?リスト(?<!遺産リスト)|お気に入り|ブックマーク|行きたい(場所|所|ところ)?|アルバム|地図|マップ|アプリ)"
        let mine = "^\\s*((私|わたし|僕|自分)[がの]|(この)?アプリ(で|に)|前に|昨日|この前)?\\s*"
        let built = "町並|街並|町屋|町家|民家|建|古い|昔|城|鎧|村|集落|sl|蒸気|列車|電車|船|遺"
        let things = "(\(box)(に|へ)(入れ(てる|ている|てある|た(?!い|く))|追加した|登録した|保存した)|いいねした|\(mine)(保存した|保存済み)(?![^?？]*(\(built)))|下書き|通知|お知らせ"
            + "|\(mine)(共同)?(お気に入り|ブックマーク|アルバム)(?!に|[^?？]*(撮れ|撮る|映え)))"
        return things + "[^、。?？]{0,14}(どこ(で|から|に)、?\\s*(見|みれ|みられ|確認|開|ひら|探|さが|あ[るり]|在|入って|出て|残)|どうやって(見|みる|開|確認))"
            + "|(\(things)[^、。?？]{0,8})(は|って)、?\\s*どこ(ですか|なの)?[?？。\\s]*$"
    }()

    /// アプリの中の場所を聞く「どこ」（「投稿した写真はどこ？」「公開範囲はどこで変える？」）
    static let whereInAppPattern = "(ストーリー|投稿|メッセージ|アルバム|乗車券|トランク|硬貨|公開範囲|下書き|通知|フォロー|フォロワー|プロフィール|アカウント|ログイン|退会|ブロック|写真|タグ|アイコン|コメント"
        + "|設定|保存|変更|編集|削除|画面|ボタン|一覧|メニュー)(する|した|の)?(は|って|が)?、?どこ(?!(で|から|なら)?(撮|写せ|がいい|が良))"
        + "|どこ(から|で|に|を)[^、。,？?]{0,8}(設定|変え|変更|確認|消|編集|削除|保存|開|押|オン|オフ|切り替|投稿す|投稿で|招待|作れ|作る)"

    /// ストーリーや投稿に使う景色を探しているか（「ストーリー映えする紅葉は？」「プロフィールの写真に使える海は？」）。「ストーリーに使える曲は？」は使い方
    private static func wantsSubjectToPost(_ text: String) -> Bool {
        let app = "(ストーリー|投稿|プロフィール|アイコン|アルバム)[^、。,？?]{0,6}"
        if text.range(of: app + "(映え|ばえ)(?!な)", options: .regularExpression) != nil { return true }
        guard let r = text.range(of: app + "(に使え|に使いたい|に合う|に向く|に向いた|にぴったり|するなら|したくなる)", options: .regularExpression) else { return false }
        return namesScenery(String(text[r.upperBound...]))
    }

    /// 観光スポットを探す言葉があるか（畳んだ小文字の字に当てる）
    static func mentionsSpot(_ text: String) -> Bool {
        spotWords.contains { text.contains($0) }
            || spotPatterns.contains { text.range(of: $0, options: .regularExpression) != nil }
    }

    /// 旅の計画の言い方（2026-11-24 判断・owner「メジャーなところで旅行プラン組みたいのに組めなかった」）。
    /// 前は「プラン」「旅程」「泊」などに「作」「組」が無いと旅行プランの AI へ行かず、「京都旅行のプラン」「東京 3日間」
    /// 「大阪のモデルコース」「京都を回るルート」は観光スポットの答えになり、旅行プランができなかった（`TripAIPlanRouteTests`）
    static let tripWords = ["旅行", "旅", "観光", "trip"]
    static let routeWords = ["プラン", "計画", "コース", "ルート", "日程", "行程", "回り方", "まわり方", "巡り方", "めぐり方",
                             "回る", "まわる", "巡る", "めぐる", "回りたい", "巡りたい"]
    /// 料金や使い方の質問（「Pro プラン」「旅行プランの共有のやり方」）は旅の計画にしない
    static let notTripWords = ["pro", "無料プラン", "有料", "料金", "値段", "使い方", "やり方", "方法", "仕方", "どうやって",
                               "共有", "削除", "消し", "招待"]

    static func asksForTrip(_ folded: String) -> Bool {
        guard !notTripWords.contains(where: folded.contains) else { return false }
        if ["モデルコース", "旅程", "行程", "itinerary"].contains(where: folded.contains) { return true }
        if tripWords.contains(where: folded.contains) && routeWords.contains(where: folded.contains) { return true }
        // 日数の言い方（「3日間」「2泊3日」「日帰り」。日付の「11月3日」は読まない・`TripAIDays.parse`）
        return TripAIDays.parse(folded) != nil
    }

    /// 頼みの中身を読む（`reading` は言葉の表の読み取り）
    static func intent(_ raw: String, reading: SearchSentence.Reading) -> Intent {
        let text = SearchSentence.fold(raw).lowercased()
        var intent = Intent()
        // 公開の範囲と、旅行プランの使い方（旅行プランは作らない、近くも探さない）
        if asksAboutPrivacy(text) || asksAboutTripPlans(text) {
            intent.howTo = true
            return intent
        }
        intent.near = mentionsNear(text)
        let planned = planWords.contains { text.contains($0) }
        intent.plan = planned && (text.contains("作") || text.contains("組") || text.contains("立て") || text.contains("plan")
                                  || text.contains("泊") || text.contains("日帰り")
                                  // 2026-11-21 判断（札 #675 の答えの形）: 「2日の旅行プランにして」（次に頼めること、版3の例）も旅行プランの頼み
                                  || text.contains("プランにし") || text.contains("プランにす"))
            || asksForTrip(text)
        let spotish = mentionsSpot(text) || text.contains("おすすめ") || text.contains("オススメ")
        // 撮り方や持ち物の相談（「夕日を撮るコツは」）は、場所の言葉が無ければ観光スポットを探していない
        let advice = adviceWords.contains { text.contains($0) }
        let readable = reading.season != nil || reading.dayPart != nil
            || (reading.text.map { RegionList.prefecture(named: $0) != nil || RegionList.prefectures.contains($0) } ?? false)
        intent.spots = intent.near || intent.plan || spotish || (readable && !advice)
        // 使い方: 機能の名前か「〜には」「方法」があり、観光スポットを探していない
        intent.howTo = !intent.spots && howToWords.contains { text.contains($0) }
        return intent
    }

    /// 前の答えの札の中から選ぶ頼み（「この中で朝に向く所は？」・次に頼めること `AskNextAsks`）。
    /// 2026-12-01 判断: 前は台帳全体から選び直し、前の答えに無い所を出していた
    static func narrowsToShown(_ raw: String) -> Bool {
        let text = SearchSentence.fold(raw).lowercased()
        return ["この中で", "この中から", "この中の", "このうち", "これらの中", "among these", "of these"].contains { text.contains($0) }
    }

    // MARK: - 欄の見本の字

    /// 見本の字の頭（「AI に聞いてみる: 」）。読み上げでは欄の名前「AI に聞く、または探す」を別に読む
    static var promptHead: String { L("AI に聞いてみる: ", "Ask AI: ") }

    /// 欄の読み上げの名前（Artifact「読み上げ」）
    static var fieldLabel: String { L("AI に聞く、または探す", "Ask AI or search") }

    /// 4秒ごとに入れ替える見本（季節で替える・冬は「雪景色がきれいな所」）
    static func examples(month: Int) -> [String] {
        let seasonal: String
        switch month {
        case 12, 1, 2: seasonal = L("雪景色がきれいな所は？", "Where can I see beautiful snow?")
        case 3, 4, 5: seasonal = L("今週末、桜が見頃の所は？", "Where are cherry blossoms at their best this weekend?")
        case 6, 7, 8: seasonal = L("夏に涼しく撮れる所は？", "Where can I shoot somewhere cool in summer?")
        default: seasonal = L("今週末、紅葉が見頃の所は？", "Where are autumn leaves at their best this weekend?")
        }
        // 2026-11-20 判断: 見本はそのまま打っても AI の答えになる頼みの形にする（「〜所」だけでは今の検索になる）。
        // `AskQueryTests` が全部の月の見本を `form == .ask` で見張る
        return [
            L("近くで夕日がきれいな所は？", "Where are nearby places with great sunsets?"),
            seasonal,
            L("おすすめの観光スポットを教えて", "Recommend some tourist spots"),
            L("金沢に1泊2日の旅行プランを作って", "Make a 2-day trip plan for Kanazawa"),
        ]
    }

    /// 見本の字（`index` 番目。動きを減らす設定では 0 で止める）
    static func prompt(index: Int, month: Int) -> String {
        let list = examples(month: month)
        return promptHead + list[((index % list.count) + list.count) % list.count]
    }

    /// 見本を入れ替える間（秒）
    static let rotateSeconds: UInt64 = 4

    /// 打った文の長さの上限（サーバーの `TRIP_AI_MAX_REQUEST` と同じ 200 字）
    static let maxLength = 200

    // MARK: - 途中の字では AI を呼ばない（2026-11-20 判断・札 #662）

    /// 2026-11-20 判断（owner「文字打つだけでAI使われると結構すぐ上限きてしんどい」）: 打っている途中の字
    /// （「おすすめの」「京都で」）は、送信のボタンを押しても AI を呼ばない。回数も使わない。
    /// 1.1.107 の実機で「おすすめの」が「おすすめ」を印に頼みと読まれ、途中の字で1回使っていた。
    ///
    /// 決め方: 終わりが助詞（の、を、で、に、と、が）で、その前が短い（6字まで）語のかけら。
    /// 前が「いい」「ある」「見たい」のような言い切り（い、る、た、う、か、す、ね、よ で終わる）なら続きを待たない（「どこがいいの」）。
    /// 終わりの「は」は質問の形（「桜の名所は」）にもなるので、前が4字までで、場所の言葉も季節や県も読めないときだけ
    static let continuingParticles: [Character] = ["の", "を", "で", "に", "と", "が"]
    static let predicateEnds: Set<Character> = ["い", "る", "た", "う", "か", "す", "ね", "よ"]

    static func isUnfinished(_ raw: String) -> Bool {
        let text = SearchSentence.fold(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = text.last else { return false }
        let stem = String(text.dropLast()).trimmingCharacters(in: .whitespaces)
        guard let stemLast = stem.last else { return true }
        if continuingParticles.contains(last) {
            return stem.count <= 6 && !predicateEnds.contains(stemLast)
        }
        if last == "は" {
            guard stem.count <= 4, !predicateEnds.contains(stemLast) else { return false }
            let reading = SearchSentence.readByTable(stem)
            let hasContent = mentionsSpot(stem.lowercased()) || reading.season != nil || reading.dayPart != nil
                || RegionList.prefecture(named: stem) != nil || RegionList.prefectures.contains(stem)
            return !hasContent
        }
        return false
    }

    /// 途中の字のときに欄の下に出す1行
    static var keepTypingLine: String { L("続けて打つと AI に聞けます", "Keep typing to ask AI") }

    static func clipped(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > maxLength ? String(t.prefix(maxLength)) : t
    }
}
