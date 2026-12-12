# App Store の掲載情報（1.3 の版で審査に出し直す分）

App Store Connect に入れる文面。**2026-11-15 に 1.1.91 で書き、2026-11-22 に 1.1.118 で見直し、2026-12-02 に main 3af9e8f（1.3.9 の後）の中身で書き直した**（札 #604）。
貼る順と押す所は App Store の Artifact（https://claude.ai/artifact/DViFKiSAyfKaQiW1ayZ1TT）にも絵で置いてある。

- **説明、キーワード、新機能の説明、プロモーション用テキストは、`asc-submit.yml`（`Tools/asc-submit.py`）がこのファイルから読んで、申請用の版に入れる**（2026-12-02）。
  読むのは ```` ```asc:<欄>:<言語> ```` の囲みだけ（例 `asc:description:ja`）。文はここにだけ置き、台本に写さない。
  囲みの外（「入ったら足す行」など）は読まない。字数の上限を超えた囲みや、足りない囲みがあると、何も書かずに止まる
- 配信中は 1.0.87（2026-10-11）。1.3.3 は 2.1(b)（定期購入を版と一緒に出していなかった）で差し戻された。次の版で定期購入と一緒に出し直す
- 書き方の決まり: アプリの芯（旅も SNS も連絡も、これ一本）の輪の順（見つける → 計画する → 撮る → 載せる → 話す）。
  中黒で区切らない（箇条の頭は「–」、文の中は「、」）。「撮りどき」「捨てる」は使わない。公式の頁は「観光スポット」
- **アプリに無い機能を書かない。** 書いた機能は 3af9e8f のコード（画面の文 `L("…")`、`AskLimits`、`TripAILimits`、`PaywallView`）と
  `WhatsNew.json`（1.1.72〜1.1.99）で在ることを確かめた。機能を外したら、ここからも外す。main に入っていない物は「入ったら足す行」に分けて置く
- **AI の書き方:** 使っている AI、サービス、地域の名前は書かない。サーバーの AI は「サーバーに送り、委託先の AI で処理」と書く
  （送る前の同意の画面 `AIServerConsentSheet` と同じ言い方。CLAUDE.md「AI はアプリの作りやセキュリティのことを答えない」）。
  回数に上限があることは書く（`AskLimits`、`TripAILimits` の数）。2026-12-02 に端末の AI の名前も外した
- **手入れの要る事実は書かない**（CLAUDE.md・2026-12-01 owner）。期限つきの事実やその年だけの催しは書かない。
  観光スポットの数は、本番の索引（`/app/data/spot-feed/index.json`）の数を切り下げて「〜か所以上」と書く。
  2026-12-02 の索引: 5,534 か所（日本 3,460、海外 2,074、海外は 60 の国と地域）→「5,000か所以上」「3,000か所以上」「2,000か所以上」「60以上の国と地域」
- 字数は Python の `len()`（文字数）で数える。上限（説明 4,000、キーワード 100、新機能の説明 4,000、プロモーション用テキスト 170）は
  `Tools/test_asc_submit.py` が確かめる
- **名前、サブタイトル、キーワード、画面写真は、新しい版を審査に出すときしか変えられない。** プロモーション用テキストはいつでも変えられる

---

## 基本

| 項目 | 値 | 決めた理由 |
|---|---|---|
| App 名（30字以内） | `Journey Photo 旅の写真と観光スポット`（25字） | **2026-11-22 決定**（札 #604 のコメント）。SNS の面（みんなの旅の写真）と検索の入口（観光スポット）を名前の中で両立。今の掲載名「Journey Photo — 旅の写真」から続いて見える |
| App 名（英語） | `Journey Photo: Travel Spots`（27字） | **2026-11-22 決定**。英語で探す人の語（travel、spots）を入れる |
| サブタイトル（30字以内） | `旅を見つけて、撮って、みんなと話す`（17字） | **2026-11-22 決定**。芯の輪（見つける、撮る、話す）をそのまま言う。名前に無い「話す」で連絡の面を出す |
| サブタイトル（英語） | `Find, shoot and share trips`（27字） | |
| ホーム画面の名前 | `Journey Photo`（変えない） | `APP_DISPLAY_NAME` |
| Bundle ID | `com.journeyphoto.JourneyPhoto` | |
| プライマリ言語 | 日本語（英語も入れる） | |
| カテゴリ | 主: 写真/ビデオ、第2: ソーシャルネットワーキング | 推奨。使い方の中心が投稿、ストーリー、メッセージになった。旅行の検索語は名前とキーワードで取れる。迷うなら今のまま（第2: 旅行）でも審査には響かない |
| 年齢区分 | 質問票の結果に従う（`docs/APP_REVIEW.md` の答え）。UGC とメッセージは「あり」 | |
| 価格 | 無料（App 内課金: Journey Photo Pro 月額 500円、年額 5,000円） | |
| サポート URL | `https://journey-photo.com/privacy` | 末尾の「お問い合わせ」にメールがある。`/support` と `/contact` は 404（2026-11-15 に確かめた） |
| マーケティング URL | `https://journey-photo.com` | |
| プライバシーポリシー URL | `https://journey-photo.com/privacy` | 2026-11-15 版でアプリ 1.1.91 の取り方に合わせた（journey.photo-web #650） |
| 利用規約（EULA の欄か説明文） | `https://journey-photo.com/terms` | 定期購入の審査 3.1.2 で要る。説明文の末尾にも入れた |
| 著作権 | `2026 Journey Photo` | |

**名前、サブタイトル、キーワードで同じ語を二度使わない。** App Store は3つを合わせて検索に使う。
名前とサブタイトルは `asc-submit.py` では入れない（版ではなく「App 情報」の欄。App Store Connect で入れる）。

## プロモーション用テキスト（170字以内、審査なしで変えられる）

2026-11-29（owner 承認「推奨で」の案1）のまま。2026-12-02 の見直しでも変えない（数は今の索引 5,534 か所でも「5,000か所以上」で合っている）。
観光スポットの数、作例と日の出と日の入りで行き先を決める、作例を重ねて撮る、みんなに見せて話す、の順。

日本語（102字）:

```asc:promotionalText:ja
観光スポット5,000か所以上。作例の写真と、日の出と日の入りの時刻を見て、行き先を決められます。作例をカメラに薄く重ねれば、同じ構図で撮れます（無料）。撮った写真はみんなに見せて、メッセージで話せます。
```

英語（162字。2026-12-02 に最後を「Share and chat.」に縮めた）:

```asc:promotionalText:en-US
5,000+ sightseeing spots. Pick a place by example photos and sunrise and sunset times. Overlay an example on your camera for the same shot (free). Share and chat.
```

## 説明（4000字以内）

2026-12-02 に直した所（11-22 の文から）:
- 節の順を芯の輪に合わせた（見つける → 旅行プランを立てる（AI を含む）→ 撮る、載せる → ストーリー → 話す → 旅を残す）。前は AI の節が先頭だった
- 観光スポットの数を「5,000か所以上」に。海外は地域と国からたどれる（11-29 から）
- 旅行プランの AI: 「直したいことを書く」（今のアプリに無い）を外し、「もっとゆっくり」「雨なら」のボタンに替えた
- 旅のスタンプ帳、撮った県が塗られる行った県、トランクの羅針盤、持っている部品が出たら硬貨が戻る、を足した
- 端末の AI の名前を外した。「台帳」「頁」を「観光スポット」「ページ」に
- 英語は 4,000 字に収めるため、細かい行（撮影地マップ、今日の一問、今週のお題、作例の出典、プランの下書きなど）を入れていない

日本語（3,179字）:

```asc:description:ja
旅先で出会った一瞬を載せて、みんなの写真から次の行き先を見つける。旅の計画も、写真の投稿も、仲間との連絡も、Journey Photo ひとつで。
見るだけなら、ログインは要りません。

■ みんなの写真から見つける
– ホームは1本の並び。フォロー中の人の新しい写真、選ばれた写真、いいねの多い写真が続き、3日以内の新しい投稿も混ざります
– ホームの上に、週ごとに替わる「今週のお題」。「参加する」でお題のタグを入れて投稿できます
– 観光スポットは5,000か所以上。日本の47都道府県で3,000か所以上、海外の60以上の国と地域で2,000か所以上
– 観光スポットの一覧は、日本は地方と県から、海外は地域と国からたどれます。名前で絞ることもできます
– 探すで「京都 紅葉 夜」のように打つと、季節や時間帯で絞り込みます
– 探すの「AI に頼む」で、旅のことを文で頼めます（ログインして1日3回、月10回まで。Pro なら1日20回、月300回）
– 作例写真には、作者と出典を表示しています
– 日の出と日の入り、ゴールデンアワーとブルーアワーの時刻、太陽の方角
– ホームで観光スポットを左右にスワイプして、行きたい場所へ。ページには今月の「行きたい」の数が出ます
– 撮影地マップで、旅先の近くの写真を探せます
– 毎日の今日の一問「この写真はどこ？」

■ 旅行プランを立てる
– 「来月、金沢に1泊2日。紅葉」のように書くだけで、AI が観光スポットから日ごとの日程を作ります
– AI は観光スポットと行きたい場所から選んで並べ、並べた理由を1行添えます。無い場所は作りません
– 「もっとゆっくり」「雨なら」を押すと、すぐ組み直します。元に戻せます
– 対応する iPhone では端末の中の AI で組み、文を外に送りません。それ以外の iPhone では、Pro なら頼みの内容と日程をサーバーに送り、委託先の AI で組みます
– AI で作るのは、ログインして1日5回、月30回まで。Pro なら1日20回、月300回
– 観光スポットや行きたい場所から、日付を選んでそのまま入れられます
– 場所を足す画面で探して、押すだけで日程へ
– ≡ を押さえたまま動かすと、順番や日を入れ替えられます
– 場所と場所の間に移動の目安。押すと Apple のマップで経路が開きます
– 招待リンクで仲間を誘って、日程を一緒に直し、プランの中で話せます
– メッセージで送り合った写真や観光スポットから、プランの下書きも作れます

■ 撮る、載せる
– 旅の写真も、日常の好きな一枚も、気軽に投稿できます
– 作例を重ねて撮るカメラ（だれでも無料）と、作例つきの構図の一覧
– 対応する iPhone では、題や説明やタグの候補を端末の AI が出します。写真は外に送りません
– 投稿する前に、写真の詳細、ホーム、マイページでの見え方をプレビューできます
– 投稿したあとも色を編集でき、編集中は元の写真と見比べられます。下書きはいくつでも残せます
– 投稿したら、すぐ SNS に載せられるカード。額装、フィルム、縦書きなどの形から選べます
– 見せたい写真は、プロフィールの先頭にピン留め
– 写真ファイルに埋め込まれた位置情報は端末の中で取り除いてから送り、撮影地は約1kmに丸めて保存します

■ ストーリー
– 写真と、60秒までの動画。ストーリーの「＋」で最近の写真と動画が並び、最初のマスがカメラです
– ズーム、フラッシュ、タイマー、動画の切り取り、フィルター、手描き
– 曲のスタンプ（30秒の試聴）、投票、場所のスタンプ
– ストーリーを開いて、絵文字ですぐ反応。返信はメッセージに残ります
– ハイライトで残したり、親しい友達だけに見せたりできます

■ 話す
– いいね、コメント（返信もできます）、フォロー、保存。返信やメンションは通知で届きます
– フォローしている人と、1対1のメッセージ
– 写真や観光スポットを送れます。届いた観光スポットは、すぐ行きたい場所に
– 相手が承認するまでは3通までで、リンクは送れません。写真は相手自身の写真だけ送れます
– 送ったメッセージは取り消せます。会話からその場で通報、ブロックもできます
– プロフィールの QR コードとリンクで、会った人とすぐつながれます

■ 旅を残す
– 旅のスタンプ帳：観光スポットで撮ると、スタンプが押されます。あなたにだけ見えます
– 行った県：写真を投稿すると、撮った県が日本地図に塗られます。地図を押して足すこともできます
– 写真へのアクセスを許可すると、過去の旅が一冊ずつマイページの本棚に並びます。調べるのは端末の中だけで、写真も位置もどこにも送りません
– ホームの「まだ載せていない旅」から、旅の写真を左右にスワイプして選べます
– 旅の一冊と、招待リンクで仲間と写真を集める共同アルバム
– 自分の旅の1枚を、搭乗券や切手の形にしてストーリーへ

■ 旅のトランク
– 投稿のお礼に届く旅のラベルを、自分のトランクに貼っていけます。ふたの羅針盤は、行きたい場所の方角を指します
– 公開で投稿すると硬貨がもらえ、カプセルの機械に入れるとトランクの部品が出てきます。持っている部品が出たら、硬貨が戻ります。硬貨と部品は購入できません

■ すれちがい乗車券（任意、初期設定はオフ）
– オンにした人だけ、近くにいる Journey Photo の利用者と、選んだ公開写真1枚とひとことを Bluetooth で交換します。位置や連絡先は送りません
– カードはその場で届きます。夕方にまとめて受け取ることもできます

■ Journey Photo Pro（任意、自動更新の定期購入）
– AI に頼む、旅行プランを作る：それぞれ1日20回、月300回まで（無料は、AI に頼むが1日3回と月10回、旅行プランが1日5回と月30回）。端末の AI が使えない iPhone でも、サーバーの AI で答えます
– 光と天気の知らせ：行きたい場所が「明日の朝、晴れて朝焼け」なら前の晩に
– 電波なしで使える旅：地図、作例、光の時刻を端末に
– Pro マーク
– 特別な乗車券：真鍮、漆、革などの券面
– 旅のトランクをもっと：特別なトランク6型、好きなデザインを2投稿ごとに、手持ち150枚（無料は30枚）
– 月額500円、年額5,000円。無料の試用はありません
– お支払いは購入の確定時に Apple ID に請求されます。期間が終わる24時間前までに解約しない限り、自動で更新されます。解約と管理は App Store のアカウント設定から行えます。ファミリー共有には対応していません
– 作例を重ねて撮るカメラは、Pro でなくても使えます
利用規約: https://journey-photo.com/terms
プライバシーポリシー: https://journey-photo.com/privacy

■ 安心して使うために
– アカウントが無くても、写真、検索、地図、観光スポットを見られます。投稿、いいね、コメント、フォロー、メッセージには、メールアドレス、Apple、Google のどれかでの登録が必要です
– 写真、コメント、ストーリー、メッセージ、旅行プランの会話、プロフィールは通報でき、相手をブロックできます。ブロックは設定からいつでも解除できます
– 検索エンジンにプロフィールを出さない設定があります
– アカウントはアプリ内から削除できます
– 設定の「意見を送る」から、運営に声を届けられます
```

英語（3,899字）:

```asc:description:en-US
Share moments from your trips and find your next destination in everyone's photos. Plan trips, post and keep in touch with travel friends, all in one app. No account is needed to browse.

FIND IDEAS IN EVERYONE'S PHOTOS
- Home: new photos from people you follow, then featured and popular ones
- 5,000+ sightseeing spots: 3,000+ in all 47 prefectures of Japan and 2,000+ in 60+ countries and regions. Browse by region or country
- Search with a phrase like "Kyoto autumn night", or Ask AI in Search
- Sunrise, sunset, golden hour and blue hour times, and the sun's direction
- Swipe through spots on Home and save them to "Want to go"

PLAN TRIPS
- Write one line like "Kanazawa, 2 days, autumn" and AI plans each day from real spots, never made-up places
- Rework it with "Slower pace" or "If it rains", and undo anytime
- Runs on device where supported; otherwise, with Pro, on our servers via an AI provider
- With an account, Ask AI 3 times a day and 10 a month, and AI plans 5 a day and 30 a month
- Add spots on the day you choose, and drag ≡ to reorder places and days
- Travel times between places; tap to open the route in Apple Maps
- Invite friends by link to edit and chat in the plan

SHOOT AND POST
- Post travel shots or any everyday photo you love
- A camera that overlays sample compositions, free for everyone
- On-device AI suggests a title and tags where supported. Preview your post before you share it
- Edit colors after posting. Keep as many drafts as you like
- Share cards right after you post, with Mat, Film, Vertical and more
- Photo location data is removed on your device; places are rounded to about 1 km

STORIES
- Photos and videos up to 60 seconds
- Song stickers (30-second previews), polls and place stickers
- React with an emoji; replies stay in Messages
- Highlights and Close friends

TALK
- Likes, comments with replies, follows and saves
- Chat one to one with people you follow
- Send photos and spots
- Before someone accepts, up to 3 messages, no links, and only the recipient's own photos
- Unsend messages. Report or block from a conversation

KEEP YOUR TRIPS
- Travel stamp book: shoot at a sightseeing spot to get its stamp. Only you can see it
- Post a photo and its prefecture is filled in on your map of Japan
- Allow photo access and your past trips line up as books on My Page. Photos are checked only on your device
- Trip books and shared albums

TRAVEL TRUNK
- Stick the travel labels you get for posting on your own trunk. The compass on the lid points to places you want to go
- Earn coins by posting publicly and get trunk parts from the capsule machine. A part you already have returns your coin. Coins and parts cannot be bought

PASS TICKETS (OPTIONAL, OFF BY DEFAULT)
- If you turn it on, swap a ticket card (one public photo and a short note) with Journey Photo users nearby over Bluetooth. No location or contacts are sent

JOURNEY PHOTO PRO (OPTIONAL, AUTO-RENEWABLE SUBSCRIPTION)
- Ask AI and AI trip plans: 20 a day and 300 a month each, on any iPhone
- Light and weather alerts for places you want to go
- Offline trips
- A Pro mark
- Special Pass ticket designs
- More from your Travel trunk: 6 special trunks, your own label design every 2 posts, room for 150 labels (30 for free)
- 500 yen per month or 5,000 yen per year. No free trial. Payment is charged to your Apple ID at confirmation of purchase and renews automatically unless canceled at least 24 hours before the end of the period. Manage or cancel in your App Store account settings. Family Sharing is not supported
Terms of Use: https://journey-photo.com/terms
Privacy Policy: https://journey-photo.com/privacy

FEEL SAFE
- Browse without an account. Posting, likes, comments, follows and messages need an account (email, Apple or Google)
- Report posts, messages and profiles, and block people. Unblock anytime in Settings
- Hide your profile from search engines
- Delete your account in the app
```

## キーワード（100字以内、カンマ区切り、空白なし）

名前とサブタイトルにある語（Journey、Photo、旅、写真、観光、スポット、見つけ、撮って、みんな、話す）は入れない。
他社のアプリ名や商標（インスタなど）は入れない（審査 2.3.7）。

2026-12-02 に直した所: 日本語は「共有」「おでかけ」「映え」「夕日」「風景」を外して「SNS」「AI」「スタンプ」を足した（余りを残すため 94 字に）（芯の「国産の SNS」と、AI の旅行プラン、旅のスタンプ帳）。
英語は「dm」を外して「ai」と「social」を足した。

日本語（94字）:

```asc:keywords:ja
旅行,旅行プラン,しおり,絶景,撮影,撮影地,フォトスポット,桜,紅葉,夜景,星空,ゴールデンアワー,カメラ,地図,SNS,AI,スタンプ,ストーリー,メッセージ,DM,行った県,海外旅行
```

英語（99字。journey、photo、travel、spots、find、shoot、share、trips は名前とサブタイトルにある）:

```asc:keywords:en-US
japan,sightseeing,itinerary,ai,golden hour,sunrise,sunset,sakura,autumn,landscape,camera,map,social
```

## このバージョンの最新情報（新機能の説明。1.0.87 の人が読む）

App Store に出ているのは 1.0.87 なので、1.0.87 から今までに増えた、利用者に分かる変わりを8行で書く（2026-12-02）。
11-29 に owner が承認した 1.3.3 の文（12行）から、大きなものを残してまとめ、1.3.3 のあとに main に入ったもの
（名前の頭文字の丸 #789、海外の地域と国からたどる一覧 #785、画面をまたぐ言葉と書き方のそろえ、ストーリーの細かな直し）を足した。

日本語（347字）:

```asc:whatsNew:ja
1.0.87 からの大きな更新です。
– Apple や Google のアカウントでログインできます。登録は、メールに届く確認コードで済みます
– 観光スポットは5,000か所以上に。海外は地域から国へたどれます
– AI で旅行プラン：行き先を書くだけで日程を組みます。「もっとゆっくり」「雨なら」を押すと、すぐ組み直します
– 旅のスタンプ帳と行った県の地図に、行った所の記録がたまります
– 旅のトランクとすれちがい乗車券：投稿で硬貨がもらえ、旅先ですれちがった人から写真の乗車券が届きます
– 作例を重ねて撮るカメラは、だれでも無料です
– アイコンが無い人は、名前の頭文字の丸で出ます
– 言葉や日付の書き方を画面ごとにそろえ、ストーリーやメッセージの細かな使いやすさを見直しました
```

英語（705字）:

```asc:whatsNew:en-US
A big update since 1.0.87.
- Sign in with your Apple or Google account. Sign up with a confirmation code sent to your email
- 5,000+ sightseeing spots. Browse spots abroad by area and country
- AI trip plans: write a destination and get your days planned. Tap "Slower pace" or "If it rains" to rework it right away
- Your travel stamp book and map of prefectures visited fill up as you travel
- Travel trunk and Pass tickets: earn coins by posting, and get photo tickets from people you pass on your travels
- The composition-overlay camera is free for everyone
- Without an avatar, your initial shows in a circle
- Consistent wording and dates across screens, and many small fixes to Stories and Messages
```

### 入ったら足す行（まだ main に入っていない。台本は読まない）

それぞれ main に入ったら、上の囲みに足し、右の列の行を外す（8行のまま）。日本語と英語を同じ行の数にそろえる
（`Tools/test_asc_submit.py` が見る）。審査に出す前に、入ったものだけ動かす。

| 入ったら足す行（日本語） | 英語 | 札と枝 | 外す行 |
|---|---|---|---|
| – 写真を押すと、その場所から広がって開き、閉じると元の場所へ戻ります | - Photos open from where you tap them and shrink back when you close | `claude/photo-zoom-open` | 「作例を重ねて撮るカメラは、だれでも無料です」（プロモーション用テキストと説明に書いてある） |
| – マイページ：開いてすぐ自分の写真が並びます。旅の記録は1行にまとめました | - My Page shows your photos right away, with your travel stats in one line | #794、`claude/mypage-plan-a-794` | 「アイコンが無い人は…」（ログインの行の後ろに「アイコンが無い人は、名前の頭文字の丸で出ます」を付ける） |
| – 写真の読み込みが止まって投稿できないことがあったのを直しました。読めた写真で投稿できます | - Fixed posts getting stuck while photos load. You can post with the photos that loaded | #793 の元の直し、`claude/upload-post-stuck` | 「旅のトランクとすれちがい乗車券…」（スタンプ帳の行を「旅のスタンプ帳、行った県の地図、旅のトランク、すれちがい乗車券で、旅の記録がたまります」に） |
| – 探す：47都道府県の写真から選んで、観光スポットにすぐ着けます | - Search: pick from photos of all 47 prefectures to reach a spot fast | #797（まだ作っていない） | 「観光スポットは5,000か所以上に…」（足す行の後ろに「観光スポットは5,000か所以上」を付ける） |

言葉のそろえの続き（`claude/web-words-ios`）は、最後の行に入っているので足さない。

## 画面写真

**今の Apple の決まり（2026-11-23 に札 #604 で確かめ直した）:**
iPhone だけのアプリ（`TARGETED_DEVICE_FAMILY: "1"`）は、**6.9インチ**（Dynamic Island 搭載 iPhone の大型ディスプレイ）の1組に加えて、
**「iPhone with Dynamic Island (medium display)」が最低1枚要る**（日本語の App Store Connect では「Dynamic Island 搭載 iPhone（中型ディスプレイ）」）。
1枚から10枚、PNG か JPEG（透過なし）。

| 枠（App Store Connect の名前） | 受け付ける寸法（縦・先が望ましい） | 置き場 |
|---|---|---|
| Dynamic Island 搭載 iPhone（大型ディスプレイ）＝ 6.9インチ | **1320×2868**、1290×2796、1260×2736 | 直下 |
| Dynamic Island 搭載 iPhone（中型ディスプレイ） | **1206×2622**、1179×2556 | `medium/` |

**撮る機種は名前で決め打ちしない**（2026-11-23 run 1740: ランナーの Xcode 27.2 に iPhone 17 Pro Max も 16 Pro Max も無く止まった）。
`store-screenshots.py --device large|medium` が、入っている iPhone の機種（`simctl list devicetypes`）の画面写真の寸法を、
機種の情報（`profile.plist` の mainScreenWidth・Height・Scale）か、出せなければ1回起動して撮った1枚で測り、
受け付ける寸法そのものの機種を選ぶ（寸法は表の先のものを先に、同じ寸法なら新しい機種）。その機種のシミュレータが無ければ作る。
選んだ機種と寸法は job のログと README に出る。どの機種も合わなければ赤（縮めて合わせない）。

**合成しない。シミュレータの実際の画面をそのまま出す**（2026-11-23 owner「ちゃんと実機通りのスクショかも見ないといけない。イメージで作るのはダメ」）。
前は黒地に真鍮の小見出しと明朝の見出しを足し、画面を縮めて置いていたが、やめた。`Tools/store-screenshots.py` は、枠の寸法がそのまま出る機種で
撮った画面を、**同じ8枚を2組**（`FRAMES`）そのまま書き出すだけ。材料の寸法が受け付ける寸法のどれでもなければ、その枚は作らず赤にする
（縮めて合わせない）。1組の中で寸法がそろっていなくても赤。
状態のバーは撮る前に Apple の決まった形（9:41、Wi-Fi と電波と電池が満タン・`Tools/store-status-bar.sh`）にする。

### 並び（2026-11-15 に決めた。芯の輪の順。検索結果に出るのは最初の3枚。2026-11-23 に AI に頼むを2枚目に足して8枚）

| 順 | 出す名前 | 画面 | 材料（`ScreenshotTests` の絵の名前） |
|---|---|---|---|
| 1 | `01-ホーム` | ホーム（みんなの写真の1本の並び） | `10-ホーム` |
| 2 | `02-AI に頼む` | AI に頼む（問いと答え、観光スポットの札） | `90-ストア・AI に頼む（答え）` |
| 3 | `03-観光スポット` | 観光スポットの頁（作例と光の時刻） | `70-ストア・撮影スポット（伏見稲荷大社）` |
| 4 | `04-旅行プラン` | 旅行プラン（日程と移動の目安） | `66c-旅行プラン（仲間と共有・日程）` |
| 5 | `05-投稿` | 投稿（写真の編集の入口） | `42-投稿（写真の編集の入口）` |
| 6 | `06-ストーリー` | ストーリー（曲の札） | `62a-ストーリーの曲の札` |
| 7 | `07-メッセージ` | メッセージ（会話） | `86m4-メッセージ（会話）` |
| 8 | `08-写真の詳細` | 写真の詳細 | `20-写真の詳細` |
| 審査用 | `review-Pro の案内` | Pro の案内（課金の審査に出す。並びには入れない） | `81-Pro の案内` |

### 1.3 で出し直すときの撮り直し（2026-12-02）

1.3.3 の絵（11-29 ごろ）のあとに、言葉のそろえ（main に入った分と `claude/web-words-ios`）、名前の頭文字の顔（#789）、
ストーリーの細かな直しが入ったので、8枚と審査用の1枚を全部撮り直す。撮る順:

1. 先に入れる: `claude/web-words-ios`（全部の画面の言葉）、`claude/upload-post-stuck`（05-投稿の画面）、
   できれば #774（状態のバーが 9:41 にならない）と #776（見本の表示でタブが固まる）
2. #797（探すの作り替え）をこの版に入れるなら、そのあと（02-AI に頼むは探すの中）。入れないなら待たない
3. `claude/photo-zoom-open` と #794（マイページ）は8枚に写らないので待たない

**写真の権利（CLAUDE.md「他人の写真は、その人のもの」・絶対）。** ストア用の絵には、**本番の他の利用者の写真と、他の作者の作例を1枚も入れない**。
目で見て選ぶ形にはせず、仕組みで守る（2026-11-23・札 #604・owner「写真ないので見本でお願い」）:

- 材料は**見本の表示**（起動の引数 `-JPStoreDemo YES`・Debug のみ・`Sources/JourneyPhoto/Core/Networking/StoreDemo.swift`）で撮る。
  画面は今のアプリのまま（見本用の別の画面は作らない）で、通信の向こう側だけを端末の中で答える
- **画像はアプリに入っている構図の作例写真だけ**（`Assets.xcassets` の `composition-ai-*`）。出典と許諾は
  `Tools/composition-examples/photo-sources.json`（使うものはどれも CC0。クレジット不要・商用可）。人は後ろ姿か小さな人影だけ
- **見本の間はネットワークから何も読まない。** アプリの全部の URLSession の要求を見本の答え手（`PreviewBackendProtocol`）が引き受け、
  知らない置き場は断る。画像の入口（`DownsampledRemoteImage`・`RemoteImage`・`AsyncImage(url:)`）も見本の置き場の URL しか読まない。
  単体テスト `StoreDemoTests` が、URLSession を作る所と `AsyncImage(url:)` の全部が見張りを通ることを見る
- 文は作った見本。利用者名は実在の人を思わせない作った名前。写真に付ける場所の名前は、その写真の出典に書かれた実際の場所と合うものだけ
  （例: ブルックリン橋の写真にブルックリン橋）。場所の分からない写真は場所名なしの投稿。観光スポットの頁は、その場所の写真がある
  4か所（伏見稲荷大社、金閣寺、新倉山浅間公園、八坂の塔）だけ
- **見た目は実機と同じ。** 見本の表示で変えるのはデータだけで、画面の部品は本物と同じに描く。作例の出典の行も、同梱の写真の本当の
  作者と許諾（CC0）と Commons の頁で出る。AI に頼むの回数の1行も本物と同じに出る。画面の側で見本の表示を見てよいのは、画像を読む道と
  見本の曲名だけ（単体テスト `StoreDemoTests.testScreensLookTheSameInDemo` が見張る）
- 絵を撮る試験は `Tools/store-screenshots.py` の `STORE_TESTS`（`ScreenshotTests/testStoreDemo…` の8本）。どれも `launchStoreDemo` で起動し、
  本番の向き先（`-JPSiteBaseURL` など）と実在の利用者（`-JPPreviewUserId`）を渡さない。`storeShots` の回は最初の段
  （「App Store 用の絵は見本の表示で撮る」・`store-screenshots.py --check-demo`）でこれを確かめ、外れていれば赤で止まる

### 作り方（2026-11-22 から CI で作る。札 #604）

Mac の CI（`ios-testflight.yml`）を `storeShots: true`、`submit: false` で流す:

```
gh api -X POST repos/rymaruta/journey.photo-ios/actions/workflows/ios-testflight.yml/dispatches \
  -f ref=main -f 'inputs[submit]=false' -f 'inputs[storeShots]=true' -f 'inputs[screens]=none'
```

- 流すのは材料を撮る UI テスト8本と起動の見張りだけ（`Tools/store-screenshots.py` の `STORE_TESTS`）を、大型の機種と中型の機種で1回ずつ。
  単体テスト、Archive、署名は流さない。
  `screens` の値は使わない（`none` でよい）。`submit: true` と一緒にすると最初の段で止まる
- 出来た絵は**非公開の S3** の `<run 番号>/store.tar`（画面写真と同じ置き場、**3日で自動で消える**）。公開の枝、成果物、ログには置かない
- 取り出し: `bash Tools/fetch-shots.sh <run 番号>` → scratchpad の `shots/<run 番号>/store/` に
  - 直下: 大型ディスプレイ（6.9インチ・1320×2868）の8枚（`01-ホーム.png` 〜 `08-写真の詳細.png`）と、審査用の `review-Pro の案内.png`
  - `medium/`: 中型ディスプレイ（1206×2622 か 1179×2556。選んだ機種の寸法）の同じ8枚
  - `README.md`: 合成なし（シミュレータの実際の画面）、機種名、iOS の版、枠の名前（App Store Connect の欄の名前）と寸法
- App Store Connect では、直下の8枚を「Dynamic Island 搭載 iPhone（大型ディスプレイ）」、`medium/` の8枚を
  「Dynamic Island 搭載 iPhone（中型ディスプレイ）」に上げる。上げ終わったら `bash Tools/fetch-shots.sh <run 番号> --delete`（手元と S3 からすぐ消す）
- 材料が1枚でも足りないと、その回は赤になる（足りない絵の名前が job のログに出る）

## レビュー用の追記

`docs/APP_REVIEW.md` を見ること。審査メモの文面、審査用アカウントの作り方、ガイドライン別の対応、
App のプライバシーの答え、年齢区分の答えが書いてある。

## App Store Connect に画面写真を上げる（2026-11-23 から CI で。札 #604）

上の「作り方」の storeShots の回で、作った絵を**その場から** App Store Connect に入れ替える（iPhone の Web では画面写真を足せない・消せない）。
S3 から取り直さないので、AWS の権限は今のまま（CI の役割は置くことだけ）。S3 には今までどおり置く（絵を見るため）。

- 入れ替えるのは `ascLocales` で渡した言語だけ（既定 `ja`。英語の頁も同じ絵なら `ja,en-US`）。ほかの言語は消さない・作らない。版に無い言語は作らずに止まる
- 相手にするのは、指定の版で**状態が「提出の準備中」（PREPARE_FOR_SUBMISSION）のものだけ**。配信中・審査中の版なら赤で止まる（変える直前にも読み直す）
- 渡した言語で、6.9インチ（`APP_IPHONE_67`・1320×2868／1290×2796／1260×2736）に大型の絵、6.3インチ（`APP_IPHONE_61`・Dynamic Island の中型・1206×2622／1179×2556）に中型の絵を 01 から順に入れ、
  6.5インチ（`APP_IPHONE_65`）以前の古い iPhone の組は、大型と中型がそろって COMPLETE になってから空にする。どの組に入れるかはフォルダの名前でなく PNG の寸法で決める。
  組ごとに全部 COMPLETE でなければその場で止まり、止まっても最後に今の組の中身を出す。iPad の組・メタデータ・審査への提出には触らない。
  寸法と組の対応は `Tools/asc-screenshots.py` の頭

1. 先に App Store Connect で出す版（例 1.1.119）を作っておく（「提出の準備中」になる）
2. **下見**（App Store Connect は何も変えない。消す絵と上げる絵の名前が「App Store Connect に画面写真を入れ替える」の段のログに出る）:

   ```
   gh api -X POST repos/rymaruta/journey.photo-ios/actions/workflows/ios-testflight.yml/dispatches \
     -f ref=main -f 'inputs[submit]=false' -f 'inputs[storeShots]=true' -f 'inputs[screens]=none' \
     -f 'inputs[ascVersion]=1.1.119' -f 'inputs[ascLocales]=ja,en-US' -f 'inputs[ascApply]=false'
   ```

3. 下見のログと S3 の絵（`bash Tools/fetch-shots.sh <run 番号>`）でよければ **入れ替え**（同じ inputs で `ascApply=true`。絵はその回で撮り直す）:

   ```
   gh api -X POST repos/rymaruta/journey.photo-ios/actions/workflows/ios-testflight.yml/dispatches \
     -f ref=main -f 'inputs[submit]=false' -f 'inputs[storeShots]=true' -f 'inputs[screens]=none' \
     -f 'inputs[ascVersion]=1.1.119' -f 'inputs[ascLocales]=ja,en-US' -f 'inputs[ascApply]=true'
   ```

   最後に「入れ替えたあとの組」に各言語・各組の枚数と状態が出る。全部 COMPLETE で 01 からの順でなければ赤
4. 終わったら `bash Tools/fetch-shots.sh <run 番号> --delete`

- storeShots で上げる回は30分を超えうる（大型と中型の UI テスト＋上げる段）。上げる回だけの例外（CLAUDE.md の「Mac のテストは毎回30分以内」の外）
- `ascVersion` は `storeShots=true` の回でだけ使える（ほかの回なら最初の段で止まる）。UI テストが落ちて絵がそろわない回は上げない
- 鍵は TestFlight と同じ `APP_STORE_CONNECT_*`（画面写真を変えるには App Manager 以上の役割の鍵が要る。足りなければ下見の最初の読みで 401/403 になる）
