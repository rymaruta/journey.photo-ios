---
name: server-release
description: photo-gallery（Web と API）の変更を staging → 本番に出す。develop には溜まった別の変更があるので、本番には出したい分だけを載せる。
---

# photo-gallery を出す

photo-gallery は Web と API のリポジトリ。GitHub は `rymaruta/journey.photo-web`、手元は `/home/user/photo-gallery`。

- `deploy-api.yml`: develop に push → **staging**、main に push → **本番**（api/・api-user/ を触ったとき）。
- `deploy.yml`: main に push → 本番の Web。
- develop には別の作業の変更が溜まっている。**develop をそのまま main に入れない。**

## バグの直しは急ぐ（2026-10-09 owner のルール）

**バグの直しは staging を待たずに本番へ出す。** 下の手順の 2（develop → staging で確かめる）を飛ばし、
3〜5 を先にやる。**本番は owner に聞かずに出し、出したあとで報告する**（2026-10-30 owner。直しが全部そろってから1回）。develop へは同じ直しを別の PR で入れる（次の本番で消えないように）。
新しい機能も聞かずに出してよい。DB・GSI・費用の変わるものは、今までどおり承認。

## 手順

1. 枝で作り、PR（base は develop）。別の担当に確かめさせる（`/review` の考え方で）。
2. develop にマージ → staging のデプロイを待つ → staging の API を `curl` で叩いて確かめる
   （staging の user API: `https://y9f8ajacc2.execute-api.ap-northeast-1.amazonaws.com`）。
3. 本番用の枝を main から切り、出したいコミットだけ `git cherry-pick -x`。
   - 手元の `origin/main` が古いことがある。`git fetch origin main:refs/remotes/origin/main` で更新してから。
   - テスト（最上位で `npx vitest run`・`npx tsc --noEmit`）を流してから push。
4. 本番用の PR（base は main）を作り、本文に「入るもの・入らないもの・確かめたこと」。
5. **本番へのマージはこちらで押す**（2026-10-30 owner。`.claude/settings.json` で許してある）。
   `gh api -X PUT repos/rymaruta/journey.photo-web/pulls/<番号>/merge -f merge_method=merge -f sha=<head>`。
   本番のデプロイを待ち、本番の API を叩いて確かめる
   （本番の user API: `https://gu7kxwdc5l.execute-api.ap-northeast-1.amazonaws.com`）。

## AWS の保守作業（索引の作成など）

- Maintenance ワークフロー。**apply=false（試すだけ）はこちらで流してよい。**
- **apply=true は、戻せてデータを消さない作業ならこちらで押してよい（2026-11-25 owner「たのむ」）。** 消す作業、データを書き換える作業、DB と新しい GSI、費用が増えるものは今までどおり owner が押す。分け方と例は CLAUDE.md「出し方」の「AWS の保守作業」。
- ログは `gh api repos/rymaruta/journey.photo-web/actions/jobs/<job id>/logs` で読む（GitHub の MCP の道具は使えない）。

## 本番の DB・新しい GSI・有料サービス

owner の明示の承認が要る。先に影響と費用を書いて確認を取る。

## 部品の版の上げ（dependabot の PR・2026-11-25）

journey.photo-web は dependabot が毎週月曜に develop 向けの PR を出す（小さい版はまとめて1本、大きい版は部品ごと）。

- 小さい版のまとめ（npm-minor-patch）と Actions のまとめ: Checks と Stack size が緑なら develop へマージしてよい。
  本番へは次の本番の反映にまとめて載せる。部品の上げだけのために本番を出さない
- 大きい版の上げ: 公式のリリースノートの「壊れる点」を読み、当たる所を探してからマージする。
  落ちたら古い版に戻さず、同じ枝でこちらを直す。時間がかかるものは札にして PR を残す
- next・react・eslint-config-next・tailwindcss・serverless・esbuild・@aws-sdk の大きい版は、Checks が緑でも
  本番の build と実ブラウザのスモーク（Deploy Site の段）を見てから本番に出す
- TypeScript は2本立て（`typescript` = 6、`@typescript/native` = 7。CI の `tsc` は 7）。
  7 の JS の API が出て typescript-eslint と Next が対応したら、2本立てをやめる
- 版を止めるときは ignore に入れ、理由と外す条件を dependabot.yml に書く
