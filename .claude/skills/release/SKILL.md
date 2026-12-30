---
name: release
description: main を TestFlight に出す。「出して」「TestFlight」「リリース」と言われたとき。版は自動で上がる。
---

# TestFlight に出す

CLAUDE.md の「リリースのたびに版を上げる」を守る。版（MARKETING_VERSION）は
ワークフローが一番下を自動で +1 し、`testflight/<版>` のタグを付ける。ビルド番号はいつも (1)。
直しは1件ずつ出さず、そろってから出す（一番下の数字を無駄に進めない）。

## 手順

1. 出すものが main に入っていて、それぞれ Mac で緑（`/mac-check`）か確かめる。
   - **大きく変わった版だけ**、出す前に `Sources/JourneyPhoto/Resources/WhatsNew.json` に項目を足す（CLAUDE.md「リリースのたびに版を上げる」）。不具合の直しや細かい変更だけの版は足さない（足さないのがふつう）。足すときの版は、project.yml の版の X.Y で、直近の `testflight/X.Y.*` の最後の数字 +1（その X.Y の印がまだ無ければ project.yml の版そのもの。例: 1.2.0 に上げた直後は 1.2.0、1.1.119 の +1 ではない）。`WhatsNew.pending` は見た版より新しい版を全部出すので、足し忘れた分は次の版にまとめて足せる。
2. 流す:
   ```bash
   gh api -X POST repos/rymaruta/journey.photo-ios/actions/workflows/ios-testflight.yml/dispatches \
     -f ref=main -f 'inputs[submit]=true'
   ```
3. `bash Tools/wait-mac-run.sh <main の sha7>` を run_in_background で待つ。
4. 版を確かめる（推測で言わない）:
   ```bash
   git fetch -q origin --tags
   git tag -l 'testflight/*' --sort=-v:refname | head -1      # 版
   git rev-list -n1 <そのタグ> | cut -c1-7                    # main の sha と一致すること
   ```

## owner への報告（日本語・短く）

- 「TestFlight に <版> を出しました（main の <sha7>）。Mac のビルドとテストは通っています。」
- **実機で見てほしいところ**を、入った機能ごとに1行ずつ（どの画面で・何を押すと・何が起きるはずか）。
- 確かめていないこと（実機の動き・メモリ等）を1行。
- TestFlight のメールを毎回送らない（owner の希望）。

## やらないこと

- 手元から Archive しない（版のタグが付かない）。どうしても手元から出すときは `bash Tools/bump-build.sh <版>` で上げ、出した版を owner に伝える。
- 真ん中の数字は自動で上げない。**App Store に出したら、次の作業から人が上げる**（1.2.x を審査に出した → `bash Tools/bump-build.sh 1.3.0` をコミットしてから流す。2026-11-23 owner）。先頭の数字は owner が決める。
