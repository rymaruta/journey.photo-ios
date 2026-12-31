import Foundation

/// 使い方の頁（Web の `/help`・札 #517）の中身を、「AI に頼む」が引けるように端末に持つ（札 #652）。
///
/// 中身は Web の台帳（journey.photo-web `lib/data/helpPages.ts`、本番の iPhone のアプリ 1.1.83 のコードを読んで
/// 書かれた公開の頁）の題と3行のまま。**公開の頁にある文だけ**で、作りの資料や設定は入れない。
/// 2026-11-20 判断: すれちがい乗車券の3行目（Bluetooth で読めるもの）は、仕組みと守りの話なので AI には渡さない
/// （頁そのものは公開のまま。AI が「セキュリティの弱点」の答えに使わないように外した）。
///
/// 札から頁は開かない（入口は設定の1か所だけ・`HelpLink`、`HelpEntryTests`）。答えの文と「引いたもの」の札で見せる。
struct AskHelpPage: Equatable {
    let slug: String
    let title: String
    let lines: [String]
    /// 当てる言葉（題のほかに。1つ当たれば出す）
    let keywords: [String]
    /// 添えの言葉（1つだけでは出さない。当てる言葉と一緒に当たると点が増える）
    var hints: [String] = []
}

enum AskHelpPages {

    static let all: [AskHelpPage] = [
        AskHelpPage(slug: "stories", title: "ストーリーの使い方", lines: [
            "下の「投稿」から「ストーリーを投稿」を選びます。ストーリーは24時間で消え、フォロワーに届き、見た人が分かります。",
            "写真や動画に、文字、スタンプ、曲、撮影地を重ねられます。写真の右の丸の「文字」と「追加」から選びます。上の「フォロワーへ」を押すと、見せる相手を「フォロワー」か「親しい友達」から選べます。返信を受け取るかと、24時間後も自分用に残すかも、そこで決められます。",
            "見るときは、ホームのいちばん上の丸いアイコンを押します。押さえている間は止まり、左側を押すと前へ、右側を押すと次へ進みます。",
        ], keywords: ["ストーリー", "story", "stories"], hints: ["音楽", "スタンプ", "24時間", "music"]),
        AskHelpPage(slug: "post", title: "写真の投稿のしかた", lines: [
            "下の「投稿」を押して「写真を投稿」を選び、写真に撮影地やタグを付けて残します。",
            "公開範囲で、誰に見せるかを選べます。「全体に公開」の写真はウェブサイトにも載り、検索から見つけてもらえます。",
            "途中で閉じるときに「下書きに保存」を選ぶと、この iPhone の中にだけ残り、あとで続きから直せます。",
        ], keywords: ["投稿", "下書き", "post", "upload", "draft"], hints: ["載せ", "アップ", "タグ", "撮影した場所", "撮影場所", "撮影地", "つける", "付ける"]),
        AskHelpPage(slug: "want-to-go", title: "行きたい場所の使い方", lines: [
            "観光スポットや撮影地のページで「行きたい」を押すと、行きたい場所に入ります。",
            "入れた場所は、マイページの右上の「保存」を押した先の「行きたい場所」に並び、「地図で見る」で地図に置けます。",
            "旅行プランには、行きたい場所の一覧か、それぞれの場所のページから入れられます。",
        ], keywords: ["行きたい場所", "行きたいに入れ", "お気に入り", "保存した場所", "want to go"], hints: ["行きたい", "保存", "save"]),
        AskHelpPage(slug: "tourist-spots", title: "観光スポットのページの見方", lines: [
            "観光スポットのページには、季節ごとの景色や時間帯の案内と、そこで撮られたみんなの写真がまとまっています。探すやマップから開けます。",
            "写真のあるページでは、「写真を重ねて撮る」で、写真をカメラに重ねて同じ構図で撮れます。",
            "「行きたい」で行きたい場所に入れたり、「旅行プランに入れる」で旅の予定に足したり、「経路」で行き方を見たりできます。",
        ], keywords: ["観光スポットのページ", "旅行プランに入れる", "spot page"], hints: ["観光スポット", "作例", "経路"]),
        AskHelpPage(slug: "messages", title: "メッセージの使い方", lines: [
            "右上の吹き出しの印から受信箱を開き、見出しの右の鉛筆の印で、フォローしている人を選んで送ります。相手のプロフィールの「メッセージ」からも始められます。",
            "新しい会話では、相手が返信か承認をするまで、送れるのは3通までで、リンクは送れません。相手があなたをフォローしていないときは、相手の「リクエスト」に入ります。",
            "会話の右上の「…」から、通報、ブロック、会話の削除ができます。会話を削除しても、相手の画面には残ります。",
        ], keywords: ["メッセージ", "dm", "リクエスト", "message"], hints: ["送り方"]),
        AskHelpPage(slug: "albums", title: "共同アルバムの使い方", lines: [
            "右上の ≡ から「共同アルバム」を開き、「アルバムを作る」で作ります。「招待リンクを作る」で、旅の仲間にリンクを送ります。",
            "リンクを開いて「このアルバムに参加する」を押した人は、投稿の画面で行き先にこのアルバムを選んで、写真を足せます。",
            "招待リンクには期限があり、作り直すと前のリンクは使えなくなります。アルバムを消しても、写真そのものは消えません。",
        ], keywords: ["アルバム", "album"], hints: ["共同", "招待"]),
        AskHelpPage(slug: "safety", title: "ブロック、通報、公開範囲の使い方", lines: [
            "写真は投稿するときに、公開範囲を「全体に公開」「フォロワーのみ」「親しい友達」から選べます。ウェブサイトに載り、検索から見つかるのは「全体に公開」の写真だけです。",
            "困った人や写真は、プロフィールや写真の右上の「…」から通報とブロックができます。ブロックすると、おたがいの投稿、ストーリー、通知が見えなくなります。",
            "ブロックした人は、右上の ≡ から 設定、見せる相手、ブロックした人 の順に開いて解除できます。",
        ], keywords: ["ブロック", "通報", "公開範囲", "親しい友達", "block", "report"]),
        AskHelpPage(slug: "trunk", title: "旅のトランクと硬貨の使い方", lines: [
            "公開の写真を1件投稿するごとに、旅のラベルが1枚と硬貨が1枚届きます（1日3件まで）。ラベルはトランクに貼れます。",
            "右上の ≡ から 旅のトランク を開き、「カプセルの機械」に硬貨を1枚入れると、トランクの部品が1つ出てきます。",
            "持っている部品が出たときは、使った硬貨が戻ります。残りが12点以下になると、持っていない部品だけが出ます。",
        ], keywords: ["トランク", "硬貨", "trunk"], hints: ["コイン", "coin", "ラベル", "カプセル", "部品"]),
        AskHelpPage(slug: "pass", title: "すれちがい乗車券の使い方", lines: [
            "旅先で近くにいたアプリの人と、乗車券にした写真1枚がカードになって交換されます。届いたカードは「すれちがい帳」に残ります。",
            "右上の ≡ から 設定、プライバシー、すれちがい乗車券 の順に開き、「すれちがう」をオンにして、全体に公開している写真から1枚を選びます。",
        ], keywords: ["すれちが", "乗車券", "pass"], hints: ["カード"]),
        // 2026-12-01 判断: よく聞かれるのに頁が無かった6つを足した（アプリの今の画面を読んで書いた。使い方だけで、作りや仕組みは書かない）
        AskHelpPage(slug: "profile", title: "プロフィールの使い方", lines: [
            "下の「マイページ」を開き、名前の右の「編集」を押すと、表示名、ユーザー名、自己紹介、居住地、リンクを変えられます。",
            "アイコンと表紙の写真も、プロフィールの編集から選び直せます。",
            "自分が投稿した写真は、マイページに並び、地図でも見返せます。",
        ], keywords: ["プロフィール", "自己紹介", "表示名", "ユーザー名", "profile"], hints: ["アイコン", "表紙", "編集", "名前"]),
        AskHelpPage(slug: "notifications", title: "通知の使い方", lines: [
            "いいね、コメント、フォロー、ストーリーへの返信は、ホームの右上のベルを押すと「お知らせ」で見られます。",
            "アプリを開いていないときも受け取るには、右上の ≡ から 設定、通知 の順に開き、「プッシュ通知を受け取る」をオンにします。",
            "それでも届かないときは、iPhone の設定アプリの「通知」で、このアプリの通知を許可してください。",
        ], keywords: ["通知", "お知らせ", "プッシュ", "notification", "notifications"], hints: ["ベル", "届かない"]),
        AskHelpPage(slug: "delete-account", title: "退会のしかた", lines: [
            "右上の ≡ から 設定 を開き、いちばん下の「アカウントの削除」を押します。消えるものを確かめてから削除します。",
            "削除すると、投稿した写真、プロフィール、フォローやいいねが消え、元に戻せません。",
            "Pro の定期購入は、退会しても止まりません。App Store で解約してください。",
        ], keywords: ["退会", "アカウントの削除", "アカウントを削除", "アカウント削除", "delete account", "delete my account"],
           hints: ["アカウント", "解約", "やめたい"]),
        AskHelpPage(slug: "pro", title: "Pro の使い方", lines: [
            "右上の ≡ から 設定 を開くと、Pro でできることと料金を見られます。",
            "Pro では、AI に頼むと旅行プランを作る回数が増え、名前の横に Pro マークが付きます。",
            "Pro は App Store でいつでも解約できます。機種を替えたときは「購入を復元」で戻せます。",
        ], keywords: ["pro", "定期購入", "サブスク", "subscription"], hints: ["プロ", "有料", "料金", "解約", "購入を復元"]),
        AskHelpPage(slug: "map", title: "マップの使い方", lines: [
            "下の「マップ」を開くと、みんなの写真と観光スポットが、撮られた場所のピンで並びます。ピンを押すと、その場所の写真や観光スポットのページを開けます。",
            "上の欄に撮影地や観光スポットの名前を入れると、ピンを絞れます。「風景」「建築」など写真の種類を入れると、その種類の写真に絞れます。地図を動かしたら「このエリアを検索」で、その範囲に絞れます。",
            "「近くの写真」を押すと、今いる場所の近くで撮られた写真を見られます。下の「リストで見る」を押すと、観光スポットを近い順や県ごとの一覧で見られます。",
        ], keywords: ["マップ", "地図", "ピン", "map"], hints: ["近くの写真", "このエリアを検索"]),
        AskHelpPage(slug: "compose-camera", title: "写真を重ねて撮る使い方", lines: [
            "写真のある観光スポットのページで「写真を重ねて撮る」を押すと、カメラに写真が薄く重なります。",
            "重なった写真と、地平線の線に合わせて構えると、同じ構図で撮れます。重ねた写真の濃さは変えられます。",
            "カメラが開かないときは、iPhone の設定アプリで、このアプリのカメラを許可してください。構図の説明は、設定の「旅と写真」の「構図一覧」で見られます。",
        ], keywords: ["重ねて撮る", "作例", "構図", "composition"], hints: ["重ねて", "カメラ"]),
        // 2026-12-23 判断: 公開の範囲と、旅行プランを一緒に使う質問に出す頁が無かった（アプリの今の画面の文から書いた）
        AskHelpPage(slug: "photo-place", title: "写真の場所の見え方", lines: [
            "投稿の画面の「地図に位置を載せる」がオンなら、写真の位置は約1kmに丸めて地図に載ります。オフにすると、写真の位置は送らず、撮影地も自動では入りません。",
            "撮影地の欄に書いた地名は、その写真を見られる人に見えます。知られたくない地名は消して、空のまま投稿できます。",
            "公開範囲を「フォロワーのみ」か「親しい友達」にすると、写真を見られる人を絞れます。ウェブサイトに載るのは「全体に公開」の写真だけです。",
        ], keywords: ["位置情報", "身バレ"]),
        AskHelpPage(slug: "trip-plans", title: "旅行プランの使い方", lines: [
            "右上の ≡ から「旅行プラン」を開くと、作ったプランが並びます。開くと、行く所や順番、日付、メモを変えられます。",
            "プランの「誘う」から招待のリンクを送れます。参加した仲間も日程を変えられて、プランの中で話せます。",
            "リンクを受け取った人は、アプリが無くても Web で見て参加できます。",
        ], keywords: ["旅程の共有", "プランの共有"]),
    ]

    /// 合うとみる点数。題と当てる言葉は2点、添えの言葉は1点（添えの言葉1つでは出さない）
    static let threshold = 2

    /// 質問に合う頁（点の多い順に2つまで。同じ点なら並びの順）。
    /// 2026-12-01 判断: 言葉は2字以上だけを、語として当てる（英字は単語の境目、片仮名の語は前後が片仮名でない所）。
    /// 前は字の一部で当てて、「コインロッカー」で硬貨の頁、「京都に行きたい」で行きたい場所の頁を出していた
    static func matching(_ question: String) -> [AskHelpPage] {
        let text = SearchSentence.fold(question).lowercased()
        let asked = AskQuery.asksAboutPrivacy(text) ? "photo-place" : AskQuery.asksAboutTripPlans(text) ? "trip-plans" : nil
        let scored = all.enumerated().map { i, page -> (page: AskHelpPage, score: Int, order: Int) in
            // 言葉ではなく、質問の形で決まる頁
            if page.slug == asked { return (page, 100, i) }
            let strong = (page.keywords + [page.title]).filter { containsWord(text, $0) }.count
            let weak = page.hints.filter { containsWord(text, $0) }.count
            return (page, strong * 2 + weak, i)
        }
        return scored.filter { $0.score >= threshold }
            .sorted { ($0.score, -$0.order) > ($1.score, -$1.order) }
            .prefix(2).map(\.page)
    }

    /// 語として含むか（2字以上の語だけ）
    static func containsWord(_ text: String, _ raw: String) -> Bool {
        let word = SearchSentence.fold(raw).lowercased()
        guard word.count >= 2 else { return false }
        let escaped = NSRegularExpression.escapedPattern(for: word)
        if word.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return text.range(of: "(?<![a-z0-9])\(escaped)(?![a-z0-9])", options: .regularExpression) != nil
        }
        if word.unicodeScalars.allSatisfy({ SearchSentence.isKatakana($0) || $0 == "ー" }) {
            return text.range(of: "(?<![ァ-ヶー])\(escaped)(?![ァ-ヶー])", options: .regularExpression) != nil
        }
        return text.contains(word)
    }

    /// AI に渡す行（頁の題と3行）
    static func lines(_ pages: [AskHelpPage]) -> String {
        guard !pages.isEmpty else { return L("合う使い方のページはありませんでした。", "No matching help page.") }
        return pages.map { p in "【\(p.title)】\n" + p.lines.joined(separator: "\n") }.joined(separator: "\n\n")
    }
}
