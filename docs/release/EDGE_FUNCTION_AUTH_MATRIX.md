# CLOSETTA Edge Function 認証マトリクス（OPS-HARDEN-1）

作成日: 2026-08-06 / 対象 48 関数

> **Verify JWT が OFF の Function は、必ず別の手段で守ること。**
> 専用 Token / 署名検証 / 公開読み取り専用設計 のいずれか。
>
> `supabase/config.toml` は **全 48 関数を明示宣言**している。
> 宣言漏れは既定 ON になり、公開 API と Cron が動かなくなるため。
>
> **Deploy は未実施。** 本番の Verify JWT 設定は Dashboard 側でも
> このマトリクスと一致していることを確認すること。

---

## 1. 静的検証の結果

| 項目 | 件数 |
| --- | --- |
| 対象 Function | 48 |
| `deno check` 成功 | 48 |
| 失敗 | 0 |
| Verify JWT ON | 35 |
| Verify JWT OFF | 13 |
| `_shared` への相対 import | 0（Dashboard 単一ファイル Deploy 前提） |
| Browser への service_role 露出 | 0 |

検証コマンド:

```bash
for f in $(find supabase/functions -mindepth 2 -maxdepth 2 -name 'index.ts' | sort); do
  deno check --no-lock "$f"
done
```

---

## 2. マトリクス

| Function | Verify JWT | 認証方式 | 必要 Secret | 呼出し元 |
| --- | --- | --- | --- | --- |
| `admin-dashboard-summary` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `admob-reward-ssv` | **OFF** | Google SSV。ECDSA 署名を Google 公開鍵で検証 | — | Webhook / 外部 |
| `ai-diagnosis` | ON | — | — | Flutter |
| `ai-image-tagging` | ON | JWT 本人確認 | GEMINI_API_KEY, GEMINI_API_VERSION | Flutter |
| `ai-outfit` | ON | JWT 本人確認 | GEMINI_API_KEY, GEMINI_API_VERSION | Flutter |
| `ai-provider-health` | ON | JWT 本人確認 | GEMINI_API_KEY, GEMINI_API_VERSION | Flutter |
| `ai-shopping-check` | ON | — | — | Flutter |
| `cancel-admin-broadcast-notification` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `cancel-ops-admin-invite` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `consume-ai-credit` | ON | JWT 本人確認 | — | Flutter |
| `create-ad-reward-session` | ON | JWT 本人確認 | — | Flutter |
| `create-support-ticket` | ON | JWT 本人確認 | — | Flutter |
| `delete-account` | ON | JWT 本人確認 | — | Flutter |
| `disable-ops-admin` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `enqueue-admin-broadcast-notification` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `enqueue-notification-jobs` | **OFF** | Cron 専用。x-notification-cron-token（NOTIFICATION_CRON_TOKEN） | NOTIFICATION_CRON_TOKEN | Cron |
| `execute-ops-admin-mfa-reset` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `get-public-faq-snapshot` | **OFF** | 公開 FAQ Snapshot の読み取り専用。Rate Limit と ETag で保護 | — | Webhook / 外部 |
| `get-public-release-policy` | **OFF** | 公開 Release Policy の読み取り専用。内部情報・Store URL を返さない | — | Webhook / 外部 |
| `get-public-service-status` | **OFF** | 公開サービス状況の読み取り専用。internal_note を含まない | — | Webhook / 外部 |
| `get-support-ticket-thread` | ON | JWT 本人確認 | — | Flutter |
| `get-support-unread-summary` | ON | JWT 本人確認 | — | Flutter |
| `get-weather` | ON | JWT 本人確認 | WEATHERAPI_KEY, WEATHER_REQUEST_TIMEOUT_MS | Flutter |
| `grant-reward-credit` | ON | JWT 本人確認 | — | Flutter |
| `invite-ops-admin` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `list-my-support-tickets` | ON | JWT 本人確認 | — | Flutter |
| `log-event` | **OFF** | 未ログインの計測も受け付ける（保存内容は最小・個人情報なし） | — | Webhook / 外部 |
| `maintain-ai-ops-data` | **OFF** | Cron 専用。AI_OPS_CRON_TOKEN | AI_OPS_CRON_TOKEN | Cron |
| `mark-support-ticket-read` | ON | JWT 本人確認 | — | Flutter |
| `ops-reconcile-revenuecat-subscription` | ON | — | REVENUECAT_PREMIUM_ENTITLEMENT_ID, REVENUECAT_SECRET_API_KEY | Flutter |
| `post-support-ticket-message` | ON | JWT 本人確認 | — | Flutter |
| `process-scheduled-incidents` | **OFF** | Cron 専用。INCIDENT_CRON_TOKEN | INCIDENT_CRON_TOKEN | Cron |
| `process-support-ticket-notifications` | **OFF** | Cron 専用。SUPPORT_NOTIFICATION_CRON_TOKEN | SUPPORT_NOTIFICATION_CRON_TOKEN | Cron |
| `publish-scheduled-faq` | **OFF** | Cron 専用。FAQ_CRON_TOKEN | FAQ_CRON_TOKEN | Cron |
| `reactivate-ops-admin` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `refund-ai-credit` | ON | JWT 本人確認 | — | Flutter |
| `register-push-token` | ON | JWT 本人確認 | — | Flutter |
| `request-ops-admin-mfa-reset` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `resend-ops-admin-invite` | ON | JWT 本人確認 + Permission + AAL2 | — | Ops |
| `revenuecat-webhook` | **OFF** | Webhook。HMAC（raw body）／Authorization ヘッダで署名検証 | REVENUECAT_PREMIUM_ENTITLEMENT_ID, REVENUECAT_SECRET_API_KEY, REVENUECAT_WEBHOOK_AUTHORIZATION, REVENUECAT_WEBHOOK_HMAC_SECRET | Webhook / 外部 |
| `send-admin-test-notification` | ON | JWT 本人確認 + Permission + AAL2 | FIREBASE_PROJECT_ID, FIREBASE_SERVICE_ACCOUNT_CLIENT_EMAIL, FIREBASE_SERVICE_ACCOUNT_PRIVATE_KEY | Ops |
| `send-notification-jobs` | **OFF** | Cron 専用。x-notification-cron-token（NOTIFICATION_CRON_TOKEN） | FIREBASE_PROJECT_ID, FIREBASE_SERVICE_ACCOUNT_CLIENT_EMAIL, FIREBASE_SERVICE_ACCOUNT_PRIVATE_KEY, NOTIFICATION_CRON_TOKEN | Cron |
| `share-card-text` | ON | — | — | Flutter |
| `submit-faq-feedback` | ON | JWT 本人確認 | — | Flutter |
| `submit-ticket-close` | ON | JWT 本人確認 | — | Flutter |
| `sync-revenuecat-subscription` | ON | JWT 本人確認 | REVENUECAT_PREMIUM_ENTITLEMENT_ID, REVENUECAT_SECRET_API_KEY | Flutter |
| `unregister-push-token` | ON | JWT 本人確認 | — | Flutter |
| `update-trend-dictionary` | **OFF** | 管理バッチ。TREND_UPDATE_ADMIN_TOKEN | GEMINI_API_KEY, GEMINI_API_VERSION, TREND_UPDATE_ADMIN_TOKEN | Webhook / 外部 |
---

## 3. Verify JWT OFF の 13 関数と保護手段

| Function | 保護手段 |
| --- | --- |
| `log-event` | 未ログイン計測も受け付ける。保存内容は最小で個人情報を含まない |
| `get-public-faq-snapshot` | 公開 Snapshot の読み取り専用。Rate Limit / ETag / locale allowlist / payload 上限 |
| `get-public-release-policy` | 公開 Policy の読み取り専用。Store URL・内部情報を返さない |
| `get-public-service-status` | 公開ステータスの読み取り専用。`internal_note` を含まない |
| `enqueue-notification-jobs` | `NOTIFICATION_CRON_TOKEN`（未設定は 500 / 不一致は 401） |
| `send-notification-jobs` | `NOTIFICATION_CRON_TOKEN`（同上） |
| `process-scheduled-incidents` | `INCIDENT_CRON_TOKEN` |
| `process-support-ticket-notifications` | `SUPPORT_NOTIFICATION_CRON_TOKEN` |
| `publish-scheduled-faq` | `FAQ_CRON_TOKEN` |
| `maintain-ai-ops-data` | `AI_OPS_CRON_TOKEN` |
| `revenuecat-webhook` | HMAC（raw body・JSON parse 前）／Authorization ヘッダの署名検証。不一致は 401 |
| `admob-reward-ssv` | Google 公開鍵による ECDSA 署名検証 |
| `update-trend-dictionary` | `TREND_UPDATE_ADMIN_TOKEN`（管理バッチ） |

---

## 4. 守っていること

- **service_role は Edge Function だけが持つ。** Ops の Browser Bundle に 0 件
- 管理系 Function は Verify JWT ON に加えて、
  **DB 側の `has_admin_permission()`（Permission + `is_active` + AAL2）**で判定する
- Cron 用 Secret は「設定済みかどうか」だけを記録し、値を Docs に書かない
- Provider 応答全文・Prompt・画像・User ID をログや DB に残さない

---

## 5. 未実施

- Edge Function の本番 Deploy
- Dashboard 側 Verify JWT 設定の実確認
- Cron スケジュールの稼働確認
- 外部 Provider（RevenueCat / Gemini / FCM・APNs）への実リクエスト
