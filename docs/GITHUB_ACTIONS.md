# GitHub Actions（TestFlight・Mac のテスト）

owner の選択（2026-09-21）:「Actions にしよう！」。`codemagic.yaml` も残してある（どちらでも回せる・`docs/NO_MAC.md`）。

リポジトリは公開なので、標準の台（macOS を含む）は無料。**非公開に変えると macOS は分数10倍で枠を食う**（2026-08 に20日間止まった）。
非公開にするなら、先に `ios-pr.yml` の `on:` から `pull_request` を外す。

## 手順1: App Store Connect の API キー

<https://appstoreconnect.apple.com/access/integrations/api> → **チームキー** → **＋** → 名前 `GitHubActions` / アクセス **App Manager**
（`.p8` は一度しか落とせない）。

## 手順2: 署名用の秘密鍵（`CERTIFICATE_PRIVATE_KEY`）

無いと、流すたびに新しい配布証明書が作られ、Apple の上限（2枚）に当たって毎回落ちる。

```bash
ssh-keygen -t rsa -b 2048 -m PEM -f jp-signing-key -q -N ""   # できたファイルの全文を Secrets へ（チャットに貼らない）
```

## 手順3: Secrets を入れる

GitHub → `journey.photo-ios` → **Settings** → **Secrets and variables** → **Actions**:

| 名前 | 中身 |
|---|---|
| `APP_STORE_CONNECT_ISSUER_ID` | Issuer ID |
| `APP_STORE_CONNECT_KEY_ID` | Key ID |
| `APP_STORE_CONNECT_PRIVATE_KEY` | `AuthKey_XXXX.p8` の全文（`-----BEGIN` から `-----END` まで） |
| `CERTIFICATE_PRIVATE_KEY` | 手順2の鍵の全文 |

## 流し方（`ios-testflight.yml`）

GitHub → **Actions** → **TestFlight** → **Run workflow**、または:

```bash
D=repos/rymaruta/journey.photo-ios/actions/workflows/ios-testflight.yml/dispatches
gh api -X POST $D -f ref=main -f 'inputs[submit]=true'                                            # TestFlight に上げる
gh api -X POST $D -f ref=<枝> -f 'inputs[screens]=build'                                          # ビルドだけ
gh api -X POST $D -f ref=<枝> -f 'inputs[submit]=false' -f 'inputs[screens]=<画面>'               # 単体（全部）＋名指しの画面
gh api -X POST $D -f ref=<枝> -f 'inputs[submit]=false' -f 'inputs[screens]=<画面>' -f 'inputs[unit]=false'       # 名指しの画面だけ（Mac 1台）
gh api -X POST $D -f ref=<枝> -f 'inputs[screens]=build' -f 'inputs[runner]=macos-26'             # macos-26 の台で組む
gh api -X POST $D -f ref=<枝> -f 'inputs[submit]=false' -f 'inputs[screens]=<画面>' -f 'inputs[runner]=macos-26'  # macos-26 の台で試す
bash Tools/wait-mac-run.sh <sha7> [build|test] [xcode-27|macos-26]                                # 終わるのを待つ
```

- 上げる回は、版とビルド番号を決めて署名し、上げるだけ（テストは流さない。審査には自動で出さない）
- テストの回は「組む1台 → 単体の台と画面の台を同時に」。手順の決まりは `/mac-check`

## Mac の順番待ちを減らす（2026-12-31 owner「Macの順番待ち解消したい」）

`xcode-27` の台は GitHub 全体で足りず、15分待って取り消されることがある（runner-images の #15616）。3日で頼んだ約240 のうち約半分が来なかった。

- **頼む台を減らす**
  - `unit=false`: 単体テストがもう緑の中身で、画面の試験だけを流し直すとき。`screens` の名指しが要る（全部・auto・上げる回では赤で止まる）。
    **この回だけではマージの条件（単体が緑）を満たさない**（回の名前に「（単体なし）」が付く）
  - 組んだ品の使い回し（`Tools/test-products.py reuse`）: 同じ sha の終わった回が組んだ品を落として、組む台を飛ばす。
    ビルドだけの回と、テストの回の「テスト用ビルドを準備」の品が対象。テストが落ちた回や、台が来ずに取り消された回の品も使う。
    使うのは、組む job が success・台の種類と Xcode の版が同じ（成果物 `built-<台>-<版>`）・20時間以内の品だけ。
    組み直したいときは、ビルドだけの回を流す（新しい品を選ぶ）
- **別の台で流す**: `runner=macos-26`（Xcode 26.6・Swift 6.3・iOS 26.5 の iPhone 17 Pro Max。版は `Tools/toolchain.env`）。
  組む・単体・画面の台だけが替わる。**配信の `build` の job はいつも `xcode-27`**（App Store Connect は iOS 27 SDK の品だけを受け取る）。
  上げる回・`auto`・`小さい画面`・`storeShots`・`size` では赤で止まる
  - 全部の回（`screens=all`）が macos-26 で緑でも、「全部のテストが通った」の印は付かない（PR の検証の Mac は飛ばない）
  - 台は個人の契約で同時に5台まで。この数は両方の台を合わせた数

### macos-26 で答えが変わりうる所

- 許可の札: iOS 27 はボタンが入れ子（`PhotoAccessPrompt.swift` は言葉で探して最初の1つを押すので、両方で動く作り）
- 部品の大きさと置き場所: ナビバー・タブバー・シートの縮み方・キーボードの高さ（枠の数字を比べる試験は約380か所。多くは `ScreenshotTests`）
- 写真選びの格子の識別子（`PXGGridLayout-…`・`StoryPickerTests`）、プライベートアクセスの札が出るか
- 端末の AI: iOS 26 のシミュレーターでは使えないことがある（計測 `OnDeviceAIProbeTests`・`TripAIDeviceEvalTests` は名指しの回だけ）
- 絵の画素を読む単体テスト（`ImageRenderer`・`CIFilter`）、App Store 用の絵の寸法（`storeShots` は xcode-27 だけなので影響なし）

macos-26 だけで落ちたら、アプリの不具合（iOS 26 の人にも起きる）か、試験の数字が iOS 27 に合わせてあるだけかを見分ける。落ちた試験を飛ばさない。

### macos-26 の控え（まだ無い）

控えの鍵には Xcode の版が入るので、xcode-27 の控えと混ざらない。今は控えが無く、組むのに 24〜50分の見込み（上限 90分）。

**選んだ案: 依存だけの控えを、main の回が、依存か Xcode の版が替わったときだけ書く。** 入れるのは `SourcePackages` と、依存の組み立ての結果だけ
（アプリと試験の中間物は入れない）。鍵に回の番号を付けず、大きさが 2GB を超えたら書かない。理由:

- 置き場は 10GB で、main の xcode-27 の控えが約7GB。同じ形の控えをもう1つ書くと、main の控えが追い出される
- 控えは枝ごとに区切られ、ほかの枝から読めるのは main の分だけ。枝の回が書いても役に立たない
- 組む時間のほとんどは依存（Amplify → aws-sdk-swift → smithy-swift）で、めったに替わらない

まず控え無しで流し、組む秒数と依存だけの大きさを測ってから入れる。

## PR の検証（`ios-pr.yml`）

main へ入れる前に、本物の Xcode で組んでテストする。署名も配信もしない。

| 段 | 台 | 中身 |
|---|---|---|
| 静的な検査 | ubuntu | 構文・参照・設定・道具の試験 |
| 単体テスト（Linux・模型） | ubuntu（`swift:<版>-noble`） | `Shims/` に向けた組み立てと単体テスト |
| 流すテストを決める | ubuntu | 単体の対象と画面の試験の一覧（`Tools/pick-ui-tests.py --pr`） |
| 組む・単体テスト | xcode-27 | 組んで品を置き、同じ台で単体テスト（上限 40分。project.yml か Package.swift が変わった PR は 60分） |
| UI テスト | xcode-27（組む台と同時に起こす） | 品を待って落とし、起動の見張りと変えた画面だけ（10分の枠。上限は組む台＋15分） |

- 目標は押してから結果まで30分（見込み 28〜34分）。Mac は静的な検査が通ってから起こす。下書きの PR と文書だけの変更では起こさない
- 同じ PR に押し直すと、前の回は止まる
- 同じコミットの全部のテストが TestFlight の回（xcode-27）でもう緑で、main が動いていなければ、Mac の段は飛ばす（2026-10-09 owner「同じテスト2度としないように」）
- 結果は各 job の「まとめ」に、件数と落ちたテストの名前と理由が出る。公開リポジトリなので、xcresult・画面の絵・生ログは成果物に置かない
- Web 版との突き合わせは CI では飛ぶ。手元の `verify.sh` で見る
- main を守るには、Settings → Branches で「組む・単体テスト」を必須のチェックにする（人の操作）

細かい理由と測った数は、それぞれのワークフローの注記に書いてある。

## プッシュ通知の鍵（サーバー側）

`photo-gallery` の Secrets に `APNS_PRIVATE_KEY`（APNs キー `AuthKey_DDYJB5893J.p8` の全文）を入れ、`api-user/**` を含む変更を
`main` か `develop` に入れると `Deploy API Lambdas` が配る。Key ID と Team ID（`5428GX5UM8`）は秘密ではない。
鍵が無くても通知は積まれる（端末に飛ばないだけ）。

| 症状 | 見るところ |
|---|---|
| 設定のトグルが入らない | iPhone の「設定 → 通知 → Journey Photo」で許可されているか |
| 許可したのに届かない | CloudWatch の `likePhoto` などのログに `APNs <番号>` が出ていないか |
| `400 BadDeviceToken` | ビルドの `aps-environment` と `apnsHost` のずれ（`check-config.py` が見張る） |
| `403 InvalidProviderToken` | `APNS_PRIVATE_KEY` の中身が `.p8` の全文か（改行ごと貼る） |
| 通知に `NOTIF_LIKE` と出る | `Localizable.strings` に鍵が無い（`check-config.py` が見張る） |
