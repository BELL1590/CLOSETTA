# CLOSETTA 自動テスト実行レポート（OPS-HARDEN-1）

実行日: 2026-08-06
Base Commit: `4a72c7c299456a87c6b53ec29019b94d87419c91`
Branch: `claude/new-session-do2yk2`

> **本番 Supabase / RevenueCat / Gemini / FCM・APNs / App Store /
> Google Play へは接続していない。**
> 実端末での確認も行っていない。**本番公開は BLOCKED。**

---

## 1. 環境

| 項目 | バージョン |
| --- | --- |
| Flutter | 3.44.8（stable） |
| Dart | 3.12.x（Flutter 同梱） |
| Node | v22.22.2 |
| npm | 10.9.7 |
| Supabase CLI | 2.111.0 |
| Docker | 29.3.1 |
| Deno | 2.9.5 |
| PostgreSQL（ローカル） | supabase start の既定イメージ |

---

## 2. 実行コマンドと結果

```bash
flutter pub get                                   # OK
dart format --output=none --set-exit-if-changed . # OK（差分なし）
flutter analyze                                   # OK（No issues found!）
flutter test                                      # OK

cd ops
npm ci                                            # OK
npm run typecheck                                 # OK
npm run lint                                      # OK（警告 0）
npm test                                          # OK
npm run build                                     # OK
```

---

## 3. 件数

### Flutter

| 項目 | 件数 |
| --- | --- |
| テストファイル | 122 |
| テスト総数 | 1638 |
| Pass | 1638 |
| Skip | 0 |
| Fail | 0 |

初回実行時は **45 件が失敗**していた（各 Phase でテストを追加したまま
一度も実行していなかったため）。原因を特定して修正した内容は §5。

### Ops Web

| 項目 | 件数 |
| --- | --- |
| テストファイル | 17 |
| テスト総数 | 530 |
| Pass | 530 |
| Skip | 0 |
| Fail | 0 |

初回実行時は **10 件が失敗**していた。

---

## 4. Edge Function 静的検証

| 項目 | 件数 |
| --- | --- |
| 対象 Function | 48 |
| `deno check` 成功 | 48 |
| 失敗 | 0 |

検証内容: TypeScript 構文 / Import 解決（remote import を含む）/ 型。
Deploy は行っていない。詳細は `EDGE_FUNCTION_AUTH_MATRIX.md`。

初回は 5 件が型エラーで失敗した（§5）。

---

## 5. 修正の分類

**テストの削除・skip・期待値の不当な緩和は行っていない。**
修正はすべて次のどちらか。

### 5.1 実装の不具合（実装を直した）

| 対象 | 内容 |
| --- | --- |
| `0037_ops_release_management.sql` | `~` と `||` の優先順位により CHECK が boolean にならず **Fresh 適用が失敗**していた。連結を括弧で包んだ |
| `0032` / `0033`（ON CONFLICT 3 箇所） | 部分 UNIQUE index に述語を書いておらず、実行時 `42P10` になっていた。`where client_message_id is not null` を付けた |
| `ai-image-tagging` | parse 失敗ログに `requestId` が無く追跡できなかった。`requestId` を渡すようにした |
| `admob-reward-ssv` / `send-notification-jobs` / `send-admin-test-notification` | `crypto.subtle.importKey` へ渡す `Uint8Array` の backing buffer 型を明示（TS 5.7 以降の `BufferSource` 変更） |
| `enqueue-notification-jobs` / `send-notification-jobs` / `update-trend-dictionary` | `select()` の文字列連結で supabase-js が行の型を推論できず `GenericStringError` になっていた。**文字列の中身は変えずに**単一リテラルへ |
| `supabase/config.toml` | Verify JWT の宣言が 8 関数分しかなく、公開 API と Cron が既定 ON になる状態だった。**全 48 関数を明示宣言**した |

### 5.2 古い仕様を前提にしたテスト（テストを直した）

いずれも **不変条件は維持したまま、判定方法を正確にした**もの。

| 種類 | 例 |
| --- | --- |
| 注釈を実装と誤認 | 「WebView は使わない」「internal_note は含めない」等のコメントを検出していた → コメントを除いた実コードだけを見るようにした（`stripComments` / `stripSqlComments`） |
| 行折り返しに依存 | `revoke all on table ... from public, anon, authenticated` が改行されていた → 空白を潰してから判定（`flattenWhitespace`） |
| 構文を取り違え | `select ... for update skip locked`（行ロック）を「UPDATE ポリシー」と誤検出 → `create policy` 宣言だけを見る |
| 部分一致の誤検出 | `length(p_body)`（長さのみ）を「本文をそのまま渡している」と誤検出 → `passesRawArgument` で判定。`revenuecat` を `revenue`、`apiKeyConfigured` を `apiKey` と誤検出する箇所も同様 |
| 否定文を禁止語と誤検出 | FAQ の「顔写真をもとにした診断は行いません」/ Ops の「実請求額ではありません」/「売上・MRR・LTV は表示しません」→ **否定文脈のみ許可**する判定へ |
| 実装が後で変わった | RevenueCat Webhook が台帳直 INSERT → claim/complete RPC に、Trend の Model 選択が Secret → Runtime Config に、AI Provider 障害の文言変更、問い合わせ画面の案内文変更 |
| 画面構成の変化 | `ContactScreen` が `ConsumerStatefulWidget` になったため `ProviderScope` が必要になった |
| Phase 依存の固定値 | `LATEST_MIGRATION_NUMBER` を `0036` / `0037` に固定していた → 「その Phase の migration が存在し、それ以降であること」に変更（最大連番との一致は `appMeta.test.ts` が検証） |
| 前提が変わった | OPS-8 で全画面が実装済みになったため「未実装バッジが出る」→「未実装が残っていない」へ |

---

## 6. 未実施

- 本番 / Staging Supabase への migration 適用
- Edge Function の Deploy
- 管理者招待メールの実送信 / Auth Ban / MFA Factor 削除
- RevenueCat / Gemini / FCM・APNs の実 API
- App Store / Google Play の操作
- Android / iOS 実端末での E2E
- GitHub Actions の実行（Workflow は追加済み・本セッションでは未実行）

**本番公開: BLOCKED**
