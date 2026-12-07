# GitHub Actions で TestFlight に上げる

owner の選択（2026-09-21）:「Actions にしよう！」

`codemagic.yaml` も残してあります（どちらでも回せます）。

---

## ⚠️ 最初に: リポジトリを **public** にする

macOS ランナーは **private だと分数が10倍**で課金され、枠は owner の
アカウント共通です。`photo-gallery` のデプロイ（毎回18分）が何回分も消え、
CLAUDE.md が書いている「枠切れ＝何も出せなくなる」状態に直行します
（2026-08 に実際に20日間止まっています）。

**public なら標準ランナーは無料**（分数を消費しません）。

- GitHub → `journey.photo-ios` → **Settings** → 最下部 **Danger Zone** →
  **Change repository visibility** → **Public**

このリポジトリに秘密はありません（Cognito の ID などは公開識別子で、
アプリのバイナリからも読めるもの）。**Secrets は公開されません**。

> public にしたくない場合は Codemagic を使ってください（`docs/NO_MAC.md`）。
> そちらは無料枠が別勘定で、photo-gallery の枠に影響しません。

## 手順1: App Store Connect の API キー

<https://appstoreconnect.apple.com/access/integrations/api> →
**チームキー** → **＋** → 名前 `GitHubActions` / アクセス **App Manager**

控えるもの（`.p8` は一度しか落とせません）:

| もの | Secrets の名前 |
|---|---|
| Issuer ID | `APP_STORE_CONNECT_ISSUER_ID` |
| Key ID | `APP_STORE_CONNECT_KEY_ID` |
| `AuthKey_XXXX.p8` の**中身**（全文・`-----BEGIN` から `-----END` まで） | `APP_STORE_CONNECT_PRIVATE_KEY` |

## 手順2: 署名用の秘密鍵（`CERTIFICATE_PRIVATE_KEY`）

**これが無いと、実行のたびに新しい配布証明書が作られます**——Apple の上限
（配布証明書は2枚）にすぐ当たり、そこから先は毎回落ちます。

RSA の鍵を1つ作って Secrets に入れます。Mac は要りません:

```bash
ssh-keygen -t rsa -b 2048 -m PEM -f jp-signing-key -q -N ""
cat jp-signing-key   # この全文を Secrets へ
```

手元に端末が無ければ、この会話で「署名用の鍵を作って」と言ってください
（私が作ってファイルで渡します。**チャットには貼りません**）。

## 手順3: Secrets を入れる

GitHub → `journey.photo-ios` → **Settings** → **Secrets and variables** →
**Actions** → **New repository secret** で4つ:

- `APP_STORE_CONNECT_ISSUER_ID`
- `APP_STORE_CONNECT_KEY_ID`
- `APP_STORE_CONNECT_PRIVATE_KEY`
- `CERTIFICATE_PRIVATE_KEY`

## 手順4: 流す

GitHub → **Actions** → **TestFlight** → **Run workflow** →
ブランチ **`main`** → **Run**（作業は main にマージ済み）

- 「ビルドだけ試す」なら `submit` を **false** に（TestFlight へは上げません）
- 所要 20〜40分（初回は道具の取得ぶん長め）
- 落ちたらログをそのまま貼ってください

## この構成の中身

| 段 | すること |
|---|---|
| 設定の検査 | `Tools/check-config.py`（Bundle ID の食い違い・版番号の二重管理などを先に弾く） |
| 道具 | `xcodegen` と `codemagic-cli-tools`（Codemagic が公開している CLI。**Mac も Keychain も要らない**署名の要） |
| テスト | 実機の SDK で `xcode-project run-tests`。**本物の SwiftUI に当たる最初の機会** |
| 署名 | API キーから証明書とプロファイルを**作って**取り込む |
| ビルド番号 | **TestFlight にある最大 + 1**（上げ忘れではねられない） |
| ビルド | `xcode-project build-ipa` |
| 提出 | `app-store-connect publish --testflight`（**審査には自動で出さない**） |

---

## プッシュ通知を動かすための追加設定（サーバー側）

アプリ側は入っています（設定 →「プッシュ通知を受け取る」）。**届くようにするには
`photo-gallery` 側に鍵を1つ入れて、api-user を配り直します。**

1. `photo-gallery` → **Settings → Secrets and variables → Actions** →
   **New repository secret**
   - 名前: `APNS_PRIVATE_KEY`
   - 中身: Apple Developer で作った **APNs キー（`AuthKey_DDYJB5893J.p8`）の全文**
     （`-----BEGIN PRIVATE KEY-----` から `-----END PRIVATE KEY-----` まで）
2. `api-user/**` を含む変更が `main`（本番）か `develop`（staging）に入れば、
   `Deploy API Lambdas` が自動で配ります（約4.5分）

Key ID（`DDYJB5893J`）と Team ID（`5428GX5UM8`）は**秘密ではない**ので
ワークフローに直書きしてあります。**鍵が未設定でも通知は積まれます**
（アプリを開けば読める）——端末に飛ばないだけです。

### 届かないときの見かた

| 症状 | 見るところ |
|---|---|
| 設定のトグルが入らない | iPhone の「設定 → 通知 → Journey Photo」で許可されているか |
| 許可したのに届かない | CloudWatch の `likePhoto` などのログに `APNs <番号>` が出ていないか |
| `400 BadDeviceToken` | ビルドの `aps-environment` と `apnsHost` のずれ（`check-config.py` が見張る） |
| `403 InvalidProviderToken` | `APNS_PRIVATE_KEY` の中身が `.p8` の全文か（改行ごと貼る） |
| 通知に `NOTIF_LIKE` と出る | `Localizable.strings` に鍵が無い（`check-config.py` が見張る） |

## PR の検証（`ios-pr.yml`・2026-10-03）

**main へ入れる前に、本物の Xcode でコンパイルとテストを通す。** 以前は TestFlight を
流すまで、本物の SwiftUI での型検査が1回も無かった。

| 段 | ランナー | 中身 | 目安 |
|---|---|---|---|
| 静的な検査 | ubuntu | 構文・参照・import の組・設定（`verify.sh` と同じ道具） | 1分 |
| 単体テスト（Linux・模型） | ubuntu（`swift:<版>-noble`・版は `Tools/toolchain.env`） | `Shims/` に向けたビルドと単体テスト | 5分 |
| 流すテストを決める | ubuntu | 単体テストの対象と、UI テストの一覧（`Tools/pick-ui-tests.py --pr`）を決めて成果物 `ui-plan` に置く | 1分未満 |
| 組む・単体テスト | xcode-27（1台） | 本物の Xcode で組み、組んだ品を成果物 `test-products` に置いて、同じ台で単体テストを流す（`.github/actions/mac-test-build` → `mac-test-part` の `products: local`）。シミュレーターは組み終わってから起こす（組む前や組む間に起こすと組む段が 12 分 → 25 分超・PR #855 の run 47778285371） | 見込み 27〜32分（上限 40 分。project.yml か Package.swift が変わった PR だけ 60 分） |
| UI テスト | xcode-27（1台・組む台と同時に起こす） | 組む台が品を置くのを待って落とし、起動の見張りと変えた画面だけ流す（10分の枠・`mac-test-part` の `wait-job`） | 品を待つ 12〜16分＋落とす 2.3〜5.3分＋UI 7〜10分（上限は組む台の上限＋15 分：ふだん 55 分、控えが外れる PR は 75 分） |

- **macOS は、静的な検査が通ってから起こす。** 構文の壊れで macOS の分を使わない。Linux の単体テストは待たない——
  Linux の通信部品（swift-corelibs-foundation）の弱点で、終わった通信を取り消すと落ちることがあり
  （`TaskRegistry` の Fatal error。iOS には無い）、それで本物の Xcode の段まで止めないため
- Linux の単体テストは、落ちたときの書き出しを止めている（`SWIFT_BACKTRACE=enable=no`。コンテナの中では書き出しで止まり、
  run 1 は30分の時間切れまで待った）。テストの段は10分で切る
- **同じ PR に押し直すと、前の回は止まる**（`concurrency`）。文書だけの変更（`docs/**`・`*.md`）では回らない。下書きの PR では macOS を起こさない
- **結果の読み方**: 組む・単体テストと UI テストの job の「まとめ」に、件数と**落ちたテストの名前と理由**が出る（`Tools/xcresult-summary.py`）。公開リポジトリなので、xcresult・画面の絵・生ログは成果物に置かない
- **組む台がそのまま単体テストを流し、UI の台は組む台と同時に起こす**（2026-12-07・札 #848。CLAUDE.md「Mac のテストは毎回30分以内」）。
  - **目標は押してから結果まで30分。実測は 28〜34 分の見込みで、上限 40 分は時間切れで赤にしないための余白（2026-12-07 判断）。30 分に収めるには、静的な検査を待たずに組み始めるなどの owner の判断が要る**
  組む・単体テストの台は上限 40 分（project.yml か Package.swift が変わった PR は 60 分。控えが外れて部品から組み直すため）。
  UI の台は起きた時から品を待つ間も上限に数えるので、組む台の上限＋15 分（ふだん 55 分・75 分。手で `full_ui` を付けた回だけ 240 分）
  - 前は1台で順に流し 44〜47 分。次の形（PR #853。組む台 → 単体の台と UI の台）は通しで約38分で、単体の台（24 分）のうち
    品を落としてほどくのが 5.6 分、テストの頭の通知の窓口の最初の1回が 3.5 分だった（2026-12-06〜07 の 8 回で、落とすのは 2.3〜5.3 分、通知の1回は 0.01〜6.4 分）。
    今は単体を組んだ台で流し（落とさない）、単体テストは通知の窓口に触らない（`Tools/xcode-test.sh` の `TEST_RUNNER_JP_NO_SYSTEM_NOTIFICATIONS`）。見込みは通しで 28〜34 分（組む 12〜13 分＋シミュレーターの初めての起動 2.5〜3.7 分＋単体 12〜16 分）
  - UI の台は `needs` で組む台を待たない（待つと単体テストが終わるまで動けない）。組む台が成果物を置くのを REST で見て待ち（`Tools/test-products.py fetch` の待つ形）、
    組む台が置かずに終わったら（組むのが落ちた）待つのをやめて赤になる。品が置かれてから、落とす 2.3〜5.3 分＋起こす・温める＋UI 10 分前後で終わる
  - 2026-10-09 に2台へ分けて試したときは、**両方の台で組んだ**ので遅くなった（約42分・PR #198 の run 37935783814）。今は組むのは1回だけで、組んだ品を成果物で渡す
  - Mac は2台（初めから）。Mac は同時5台までで、TestFlight に上げる回は1台なので、PR の検証が2本重なっても収まる。TestFlight の全部の回（多いとき4台）と重なると、あとから来た方が順番待ちになる
- **`/mac-check` で同じコミットを Mac でテスト済みなら、この Xcode の段は飛ばす**（2026-10-09 owner「同じテスト2度としないように」）。条件は、PR を作ってから main が動いていない（マージの木が PR の先頭の木と同じ）ことと、PR の先頭のコミットで TestFlight の回のテストの段が success だったこと。どちらか欠ける・読めないときは回す。回したいときはワークフローを手で流す
- **TestFlight（`ios-testflight.yml`）ではこのテストを2度回さない**（2026-10-09 owner のルール）。回すのは `tests: true`・`submit: false`・`storeShots: true` のときだけ
- **Web 版との突き合わせは CI では飛ぶ。** `photo-gallery` が非公開で読めないため（「見ていない」と表示される）。手元の `verify.sh` で見る
- **費用**: このリポジトリは公開なので、標準ランナー（macOS を含む）は無料。**非公開に変えたら、この段は無料枠を大きく食う**（macOS は分数10倍）——そのときは `on:` から `pull_request` を外す
- **署名も TestFlight も無い。** 本番には何も出さない（出すのは `ios-testflight.yml`）

main を守るには、GitHub の Settings → Branches で `main` に保護の規則を作り、
「組む・単体テスト」を必須のチェックにする（人の操作。Claude からは変えない）。UI テストも同じ条件で起きるが、手で全部を流す回は長いので、必須にするのは組む・単体テストだけを勧める
