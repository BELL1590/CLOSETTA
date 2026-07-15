# CLOSETTA v1 RevenueCat 課金チェックリスト（Phase PROD-2）

対象: CLOSETTA / クローゼッタ v1
用途: RevenueCat 本番課金の実機・Sandbox・Webhook 確認。
コード側は接続済み（Offering 駆動・固定価格なし）。ストア商品・Dashboard・
Secret はユーザー作業。**架空の商品IDは実装していない**（Offering から動的取得）。

秘密情報・完全な注文ID・レシートは記録しない。

---

## 0. 前提（ユーザー作業・未完なら課金は disabled のまま安全に動作）

### 0.1 RevenueCat Dashboard
- [ ] Project「CLOSETTA」
- [ ] iOS App（Bundle ID `jp.closetta.app`）登録
- [ ] Android App（Package `jp.closetta.app`）登録
- [ ] Entitlement `premium`（月額・年額を同一 entitlement に紐付け）
- [ ] current Offering に monthly / annual Package
- [ ] In-App Purchase Key（.p8）有効（StoreKit 2）
- [ ] Google Service Credentials + Real-Time Developer Notifications
- [ ] Restore Behavior を決定・記録（Supabaseアカウント制のため乗っ取り/家族共有の扱いを確認）

### 0.2 App Store Connect（iOS）
- [ ] 契約・税務・銀行情報
- [ ] Subscription Group / 月額商品 / 年額商品 / 価格 / ローカライズ
- [ ] サブスクリプション説明・自動更新の説明・解約方法
- [ ] 審査用スクショ

### 0.3 Google Play Console（Android）
- [ ] Subscription / 月額 base plan / 年額 base plan / 価格 / 有効化
- [ ] ライセンステスター / 内部・クローズドテスト / 署名済み AAB

### 0.4 Secret（値は Git にコミットしない）
Codemagic 環境変数（クライアント公開キーのみ）:
- [ ] `REVENUECAT_IOS_PUBLIC_API_KEY`
- [ ] `REVENUECAT_ANDROID_PUBLIC_API_KEY`
- [ ] `REVENUECAT_PREMIUM_ENTITLEMENT_ID`（既定 `premium`。変える場合のみ）

Supabase Edge Secret（Secret 系はここだけ）:
- [ ] `REVENUECAT_SECRET_API_KEY`
- [ ] `REVENUECAT_WEBHOOK_HMAC_SECRET`（HMAC 方式）or `REVENUECAT_WEBHOOK_AUTHORIZATION`（Authorization 方式）
- [ ] `REVENUECAT_PREMIUM_ENTITLEMENT_ID`（既定 `premium`）

### 0.5 Supabase デプロイ
- [ ] migration `0022_revenuecat_subscription.sql` 適用
- [ ] Edge Function `sync-revenuecat-subscription` デプロイ（Verify JWT: ON）
- [ ] Edge Function `revenuecat-webhook` デプロイ（Verify JWT: OFF）
- [ ] RevenueCat Dashboard の Webhook URL に `revenuecat-webhook` を設定＋HMAC/Authorization 設定

### 0.6 リリース申告
- [ ] プライバシーポリシーに購入処理事業者を反映
- [ ] Google Play Data Safety の Purchase history
- [ ] App Store Privacy 回答
- [ ] ストアが表示する実価格（月額・年額・期間）

---

## 1. RevenueCat Test Store（初期確認・Release へは入れない）

| # | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| T-01 | Test Store Key で Offering 取得・価格表示 |  |  |
| T-02 | Release ビルドに Test Store Key が入っていない |  |  |

---

## 2. iOS Sandbox / TestFlight

| # | 確認 | 結果 | メモ / SS名 |
| --- | --- | --- | --- |
| I-01 | 商品取得（月額・年額のローカライズ価格が表示） |  |  |
| I-02 | 月額購入 → Premium entitlement active |  |  |
| I-03 | 年額購入 → Premium entitlement active |  |  |
| I-04 | 購入キャンセル → エラー表示なし・Premium にならない |  |  |
| I-05 | 復元（購入あり）→ Premium 反映 |  |  |
| I-06 | 復元（購入なし）→「復元できる購入が見つかりませんでした」 |  |  |
| I-07 | 解約後・期限内 → Premium 継続 |  |  |
| I-08 | 期限切れ → Free（データ自動削除なし） |  |  |
| I-09 | アカウント切替（別 Supabase user）→ 正しい entitlement |  |  |
| I-10 | 設定「サブスクリプションを管理」→ OS のストア管理へ |  |  |
| I-11 | RevenueCat Dashboard に customer/購入が反映 |  |  |
| I-12 | Supabase `subscriptions` / `users.plan` に反映（Webhook） |  |  |

## 3. Android（内部/クローズドテスト）

| # | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| A-01 | 商品取得・価格表示 |  |  |
| A-02 | 月額購入 → Premium |  |  |
| A-03 | 年額購入 → Premium |  |  |
| A-04 | Pending（保留）→「購入手続きが保留中です」・先に Premium にしない |  |  |
| A-05 | キャンセル → エラーなし |  |  |
| A-06 | 復元 |  |  |
| A-07 | 解約後・期限内 Premium 継続 → 期限切れ Free |  |  |
| A-08 | Supabase / RevenueCat 反映 |  |  |

## 4. Webhook（Supabase ログ）

| # | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| W-01 | HMAC/Authorization 不一致 → 401 |  |  |
| W-02 | 同一 event 再送 → 二重処理なし（duplicate 200） |  |  |
| W-03 | INITIAL_PURCHASE / RENEWAL → premium |  |  |
| W-04 | CANCELLATION → 期限内は premium 継続 |  |  |
| W-05 | EXPIRATION → free |  |  |
| W-06 | BILLING_ISSUE → active entitlement を優先 |  |  |
| W-07 | ログに body / Secret / 注文ID が出ていない |  |  |

## 5. 上限・広告の反映

| # | 確認 | 結果 | メモ |
| --- | --- | --- | --- |
| L-01 | 購入直後にアプリ再起動なしで上限が Premium（1000/200）へ |  |  |
| L-02 | Premium 中は広告非表示 |  |  |
| L-03 | Premium→Free でクローゼット30件超・メモ20件超でもデータ削除なし |  |  |
| L-04 | Free 化後は新規登録のみ上限ブロック（編集・削除は可） |  |  |

---

## 6. 自動テスト済み（コード回帰）

- Paywall（Rose/standard）：offerings 未取得→価格取得不可＋CTA disabled、取得→ローカライズ価格、選択→購入呼び出し、キャンセルはエラー非表示、復元なし案内: `test/rose_paywall_test.dart`
- サービス Noop 安全性・SubscriptionState: `test/revenuecat_service_test.dart`
- Edge Function（HMAC/Authorization/raw body/冪等/Server API/JWT/秘密情報ログなし）・migration RLS/plan_source: `test/revenuecat_edge_guardrail_test.dart`
- クライアントから plan 書換不可: migration 0014 トリガ（既存）

## 7. 未解決・要ユーザー作業

- 実ストア商品・Dashboard・Secret・Supabase デプロイ（§0）
- iOS Sandbox/TestFlight・Android テストトラックの実購入（§2/§3）
- `deno fmt --check` / `deno lint` / `deno test`（本環境に deno 無し）

## 8. NG記録

| # | 事象 | 再現手順 | Platform | 優先度 | 修正コミット | 再確認 |
| --- | --- | --- | --- | --- | --- | --- |
|  |  |  |  |  |  |  |
