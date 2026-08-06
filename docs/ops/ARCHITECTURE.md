# CLOSETTA Ops アーキテクチャ

作成: Phase OPS-0 / OPS-1
基準コミット: `12c35ac`

CLOSETTA Ops は、CLOSETTA の運用者（管理者）専用の Web 管理画面である。
利用者向け Flutter アプリとは別の配信物として、同一リポジトリの `ops/` に置く。

---

## 1. 全体構成

```text
[運用者ブラウザ]
      │  (1) Cloudflare Access（本番必須・IdP + 管理者メール限定）
      ▼
[CLOSETTA Ops Web]  React + TypeScript + Vite（静的ホスティング）
      │  (2) Supabase Auth（メール + パスワード or OTP）
      │  (3) Supabase TOTP MFA → AAL2
      │  (4) anon key のみ / service_role は持たない
      ▼
[Supabase]
      ├─ Auth（AAL / MFA factor）
      ├─ PostgREST → security definer RPC + RLS
      └─ Edge Functions（既存・今回は追加しない）
      ▼
[Postgres]
      ├─ admin_users（既存・OPS-1 で拡張）
      ├─ admin_permissions / admin_role_permissions（OPS-1 で追加）
      ├─ admin_audit_logs（OPS-1 で追加）
      └─ 既存の業務テーブル（RLS 済み）
```

利用者向け Flutter アプリは従来どおり Supabase を直接利用する。
Ops はその **上に追加されるだけ**で、既存の RLS・Edge Function・課金・通知の
経路を変更しない。

---

## 2. 責任境界

| レイヤ | 責務 | 持たないもの |
| --- | --- | --- |
| Ops Web（ブラウザ） | 画面表示・入力・権限に応じた UI 出し分け | service_role、AI キー、Webhook secret、権限の最終判定 |
| Supabase Auth | 本人確認、MFA、AAL の発行 | 管理者かどうかの判定 |
| security definer RPC | 管理者判定・Permission 判定・監査ログ記録 | 秘密情報の返却 |
| RLS | テーブル単位の最終防御 | UI の都合 |
| Edge Functions | 外部 API・service_role が要る処理（既存のみ） | ブラウザからの直接権限昇格 |

**UI の出し分けは利便性のためだけに存在する。** 権限の実体は
`has_admin_permission()` と RLS で、UI を改ざんしても権限は増えない。

---

## 3. 認証フロー

```text
Cloudflare Access（本番）
  → /login（Supabase Auth signIn）
  → get_current_admin_context() で管理者判定
      ├─ 非管理者 / 無効化済み → 42501 → /unauthorized
      └─ 管理者
          → aal が aal2 でなければ /mfa
              ├─ MFA factor 未登録 → enroll（QR / secret）→ verify
              └─ 登録済み → challenge → verify
          → aal2 到達
          → permissions 取得
          → /dashboard
```

`aal1` の状態でも `get_current_admin_context()` は成功するが、
返る `permissions` は必ず空配列であり、`mfaRequired: true` が付く。
これにより「MFA を登録させる画面」は出せるが、**業務データには一切到達できない**。

---

## 4. 権限モデル（RBAC）

- `admin_users.role`（単一 Role）
- `admin_role_permissions`（Role → Permission）
- `admin_permissions`（Permission カタログ）

Role: `owner` / `operations_admin` / `support` / `billing` / `readonly`
（既存値 `owner` / `support` / `readonly` はそのまま有効）

判定関数:

| 関数 | 用途 | AAL2 必須 |
| --- | --- | --- |
| `is_admin()` | 既存互換（既存 RLS 用・0025 が参照） | いいえ |
| `current_admin_aal()` | 現在の AAL 表示 | いいえ |
| `has_admin_permission(key)` | Ops の全権限判定 | **はい** |
| `get_current_admin_context()` | ログイン直後のコンテキスト | いいえ（権限は空で返す） |

`is_admin()` は Phase OPS-1 で `is_active` を見るよう強化した。既定値が
`true` のため既存管理者の挙動は変わらない（無効化した管理者だけが締め出される）。

---

## 5. Admin API 境界

ブラウザから直接 INSERT / UPDATE しないもの:

- `admin_users`（Role 付与・無効化）
- `admin_role_permissions`
- `admin_audit_logs`
- Feature Flag
- Push Broadcast
- 返金
- AI Provider 設定

今回の Ops が使うサーバー側 API は **security definer RPC のみ**で、
新規 Edge Function は追加していない（理由は `ADR-003-admin-api-boundary.md`）。

| 用途 | 実体 |
| --- | --- |
| 管理者コンテキスト | `rpc/get_current_admin_context` |
| ダッシュボード集計 | `rpc/get_ops_dashboard_summary` |
| 監査ログ一覧 | `admin_audit_logs` への SELECT（RLS が `audit.read` を要求） |
| 監査ログ記録 | `rpc/log_admin_audit` |

---

## 6. Flutter アプリとの関係

**Flutter アプリには管理者画面・管理者導線を持たない。**
Phase OPS-MIGRATE-ADMIN で `lib/features/admin/` と
`ai_provider_admin_screen.dart`、設定画面の管理者メニュー、管理者専用 Route を
すべて撤去した。アプリは起動中に `is_admin()` を呼ばない。

管理操作は Cloudflare Access + Supabase Auth + TOTP AAL2 + RBAC で保護された
**CLOSETTA Ops Web からのみ**行う。

旧パス（`/settings/admin`・`/settings/admin/ai-provider`・
`/settings/admin/test-push`）は、旧アプリの復元 state や古い内部リンクで
画面エラーを起こさないための**互換 Redirect のみ**を 1 リリース残しており、
到達すると設定画面へ戻る。管理画面 Widget は存在しない。

Backend（`admin_users` / `is_admin()` / RBAC / 監査ログ / 通知基盤 /
Edge Functions）は Ops の土台として維持している。

## 7. FAQ（OPS-2）

FAQ は Ops で管理し、**公開 Snapshot だけ**をアプリへ配信する。

```text
[Ops /faq]  faq.read / faq.write（AAL2 必須）
   │  security definer RPC のみ
   ▼
faq_categories / faq_articles / faq_article_versions
   │  status = 'published' だけ
   ▼
faq_publication_snapshots ──▶ get-public-faq-snapshot（Verify JWT OFF）
                                        │
                                        ▼
[Flutter]  Remote → 端末キャッシュ → 同梱 assets/faq/faq_snapshot_ja.json
                                        │
                                        ▼
                              submit-faq-feedback ──▶ faq_feedback
```

- **アプリは管理テーブルを読まない**（Snapshot のみ）
- draft / 未到達の予約 / archived / 管理者 ID / change_note は Snapshot に入らない
- 本文は HTML・画像・外部リンクを禁止（DB の CHECK・Ops の入力検証・
  アプリの Snapshot 検証の 3 層）
- Remote 取得に失敗してもキャッシュか同梱 FAQ を表示し、問い合わせ導線を残す
- 予約公開は `publish-scheduled-faq`（Cron 専用 Secret Header で保護）

詳細は `OPS_FAQ_DATA_MODEL.md` / `OPS_FAQ_OPERATION.md`。

**本番 migration 適用・Edge Function デプロイ・Cron 設定は未実施。**

---

## 8. 問い合わせチケット（OPS-3）

問い合わせは Ops で管理し、**アプリは Edge Function 経由でしか触らない**。

```text
[Flutter /contact → /support/tickets]
   │  create / list / thread / message / close
   ▼
Edge Functions（service_role）
   │  security definer RPC のみ
   ▼
support_tickets ─┬─ support_ticket_messages（利用者に見える会話）
                 ├─ support_ticket_internal_notes（利用者へ返さない）
                 ├─ support_ticket_events（履歴）
                 └─ support_ticket_labels / label_links / macros / rate_limits
   ▲
   │  RLS（ticket.read + AAL2）+ security definer RPC
[Ops /tickets]  一覧 / 詳細 / 返信 / 内部メモ / 担当 / 優先度 / ラベル / Macro
```

- **アプリは Ticket 管理テーブルへ直接アクセスしない**（Edge Function のみ）
- Guest は 256bit のアクセス用トークンで識別する。DB には **sha-256 hash のみ**、
  平文は作成レスポンスで 1 回だけ返し、`x-ticket-access-token` ヘッダでのみ送る
- `public_id` だけでは閲覧できない（CHECK 制約で hash を必須にしている）
- `user_id` はクライアント入力から受け取らず、Edge Function が JWT から解決する
- 内部メモは利用者 API へ返さない。SELECT も `ticket.reply` を要求する
- メールは Ops へ常にマスクして返す（全文を返す API は無い）
- 本文は `plain_text` のみ。Ops も Flutter も HTML を描画せず自動リンク化もしない
- 更新は `expected_updated_at` の Optimistic Lock（不一致は `40001`）
- `billing` ロールは `ticket_category_scope()` により `premium_billing` のみ
- 監査ログには public_id / 状態 / 件数 / 文字数だけを残す（本文・メール・Token は残さない）

詳細は `OPS_TICKET_DATA_MODEL.md` / `OPS_TICKET_SECURITY.md` /
`OPS_TICKET_OPERATION.md` / `../support/USER_SUPPORT_FLOW.md`。

**Supabase 本番適用・Edge Function Deploy・メール通知・Push 実配信は未実施。**
コード実装完了と本番利用可能を混同しないこと。

---

## 9. 問い合わせ未読・返信通知（OPS-3.1）

返信通知は **送信処理を返信 Transaction から切り離し**、Outbox 経由で行う。

```text
[Ops /tickets/:id] 返信
   │  post_ops_ticket_reply（1 Transaction）
   │    Message → Event → Outbox → Ticket 状態 → Audit → COMMIT
   ▼                （ここでは通知を送らない）
support_ticket_notification_outbox
   ▼  claim（for update skip locked）
process-support-ticket-notifications（Cron・Secret Header）
   ├─ 認証済み → notification_jobs（support_reply / route = /support/tickets）
   └─ Guest    → skipped（GUEST_NOTIFICATION_UNAVAILABLE）
   ▼
send-notification-jobs（既存）→ FCM → [Flutter]
```

- 通知の失敗で **返信そのものを Rollback しない**
- Outbox に **返信本文・Push Token・Guest Token・JWT・メールを保存しない**
- 冪等: Outbox の `dedupe_key` unique + `notification_jobs.dedupe_key` unique
- Retry は 1 / 5 / 30 / 120 分。上限 4 回で `failed`
- **Guest を `sent` にしない**（通知経路が無いことを状態で表す）
- Push の `route` は固定の `/support/tickets`。
  Ticket ID 付き Deep Link・外部 URL は allowlist に入れない
- Push 本文に受付番号・件名・返信本文を載せない
- 未読は `support_ticket_read_states` で利用者 / Guest / 運営を分離。
  **内部メモは未読件数に含めない**
- 既読化は「会話の表示に成功した後」に行う
- Outbox / read state は **ブラウザから SELECT できない**（集計 RPC のみ）

詳細は `OPS_TICKET_NOTIFICATION_DATA_MODEL.md` /
`OPS_TICKET_NOTIFICATION_OPERATION.md`。

**Guest へのメール通知は未実装。Push はコード実装のみで実配信未確認。**
**Supabase 本番反映・Cron 設定は未実施。**

---

## 10. 障害管理・公開ステータス（OPS-4）

障害・メンテナンスは Ops で管理し、**公開 Snapshot だけ**をアプリへ配信する。

```text
[Ops /incidents]  incident.read / incident.write（AAL2 必須）
   │  security definer RPC のみ
   ▼
service_components ─┬─ incident_components ── service_incidents
                    ├─ incident_updates（公開文 + 内部メモ）
                    └─ incident_events（機械的な履歴）
   │  visibility = 'public' かつ is_public な Update だけ
   ▼
public_status_snapshots ──▶ get-public-service-status（Verify JWT OFF）
                                        │
                                        ▼
[Flutter]  Remote → 端末キャッシュ → 「状況を取得できません」
                                        │
                          Home のバナー / /service-status
```

- **アプリは管理テーブルを読まない**（Snapshot のみ。Snapshot テーブルにも
  SELECT ポリシーを作らない）
- 公開文（`public_message`）と内部メモ（`internal_note`）を分離し、
  **利用者向け API で混ぜない**
- Snapshot に internal な Incident / 内部メモ / `created_by` / `updated_by` /
  Admin ID / Audit / Secret / Ticket ID / User 情報を **含めない**
- 本文は HTML・画像・外部 URL を DB の CHECK で拒否。Ops も Flutter も
  テキストとして描画し、自動リンク化しない
- 状態遷移は `incident_transition_allowed()` で DB に固定
- 更新は `expected_version` の Optimistic Lock（不一致は `40001`）
- バナーの遷移先は固定 Route のみ。**任意 Route・外部 URL を許可しない**
- **Critical でもアプリを操作不能にしない**（全画面ブロックを実装しない）
- Remote 取得に失敗してもキャッシュか「取得できません」を表示し、
  Home・FAQ・問い合わせを壊さない
- 予定メンテナンスは `process-scheduled-incidents`（Cron 専用 Secret Header）。
  開始時刻で `investigating` へ進めるが、**自動で `resolved` にはしない**
- **Incident の作成・更新から Push を自動送信しない。**
  告知は既存 OPS-NOTIFY の dryRun → テスト送信 → 二段階確認を経由する

詳細は `OPS_INCIDENT_DATA_MODEL.md` / `OPS_INCIDENT_SECURITY.md` /
`OPS_INCIDENT_OPERATION.md` / `../status/USER_STATUS_FLOW.md`。

**Supabase 本番適用・Edge Deploy・Cron・実端末 Remote 確認は未実施。**
コード実装完了と本番利用可能を混同しないこと。

---

## 11. 課金運用・返金申請（OPS-5）

既存の RevenueCat 購入・復元・Webhook・Supabase 同期を作り直さず、
Ops から **確認・再同期・返金申請の記録**だけを行えるようにした。

```text
[RevenueCat] ──Webhook──▶ revenuecat-webhook
                            │ claim_revenuecat_webhook_event()
                            │   processed → 200 duplicate（再処理しない）
                            │   retry / stale processing → **再 claim**
                            ▼
                          Server API で現在状態を取得 → 正規化
                            ▼
                          apply_revenuecat_subscription()（plan_source 尊重）

[Ops /billing] ──▶ ops-reconcile-revenuecat-subscription
                     │ billing.reconcile + AAL2（DB が強制）
                     │ customer_ref → user をサーバー側で解決
                     ▼  previewOnly なら DB を書き換えない
                   RevenueCat 現在状態を正本として再同期

[Ops /billing/refunds] 申請 → **別管理者**が承認 → ストア手続き
                     → 完了記録 → 再同期で確認（**plan は変更しない**）
```

### Phase OPS-5 §1 で直したこと

以前は Webhook の event 行を先に INSERT し、**unique 違反をすべて
duplicate 扱い**して 200 を返していたため、一時失敗した event が再送されても
**再処理されなかった**。状態を
`received / processing / retry / processed / failed_terminal` に拡張し、
`claim_revenuecat_webhook_event()` が `retry` と stale な `processing` だけを
安全に再 claim するようにした。`processed` の二重処理防止は維持している。

### 守っていること

- **Ops から plan を直接変更する機能を作らない**（plan を引数に取る RPC も無い）
- **自動返金を作らない。** 承認は社内判断で、ストア返金の実行ではない
- **申請者本人は承認・却下できない**（CHECK 制約 + RPC の両方）
- **完了記録でも plan を変更しない。** RevenueCat 再同期で確認する
- `plan_source = admin / promo` を尊重する（Override として表示）
- Webhook raw body / Receipt / 注文 ID 全文 / メール / Secret を
  保存・表示・ログ出力しない（**列そのものを作らない**）
- 顧客は `customer_ref`（`CUS-…`）で表し、User UUID を主表示しない
- **メール検索を作らない**
- 価格・通貨を保存していないため **MRR / LTV / 売上額を扱わない**
- 再同期は Edge Function 経由（**ブラウザに RevenueCat Secret を置かない**）
- Rate Limit・冪等・Optimistic Lock・AAL2・監査ログ

詳細は `OPS_BILLING_DATA_MODEL.md` / `OPS_BILLING_SECURITY.md` /
`OPS_BILLING_OPERATION.md` / `OPS_REFUND_OPERATION.md`。

**Supabase 本番適用・Edge Deploy・RevenueCat Dashboard 設定・Sandbox 購入・
実ストア返金は未実施。返金実行機能は実装しない。**

---

## 12. AI Gateway・Kill Switch（OPS-6）

既存の AI 呼び出しを作り直さず、**Runtime Config を前段に足した**。
API Key は Supabase Edge Secrets が正本のままで、DB にも Ops にも移していない。

```text
[Flutter] ──▶ ai-outfit / ai-image-tagging
                │ 1. Auth
                │ 2. get_ai_runtime_config(feature_key)   [service_role]
                │      取得失敗 → Env へ Fallback せず一時停止エラー
                │ 3. disabled 判定  ← **Credit 消費・画像送信より前**
                │ 4. 入力 / 本人データ検証
                │ 5. Credit 消費（1 リクエスト 1 回だけ）
                │ 6. Primary 呼び出し
                │ 7. 出力検証
                │ 8. 必要時 Fallback（対象エラーのみ・1 回だけ）
                │ 9. 全 Attempt 失敗時だけ Credit 返却
                │10. record_ai_request_log(...)
                ▼      Prompt / 画像 / 出力 / User ID / Item ID を渡さない
              結果返却（Provider / Model / HTTP Status は返さない）

[Ops /ai] ──▶ get_ops_ai_* / disable_* / enable_* / publish_* / rollback_*
              すべて security definer RPC（AAL2 + Permission + Lock + Audit）

[Ops /ai]  Health ──▶ ai-provider-health
              body は {featureKey, checkType} のみ。
              **Model は Function が DB から解決する。**
```

### Runtime Mode

`enabled`（Provider を呼ぶ）/ `mock`（呼ばずにモック）/
`disabled`（呼ばない・Credit も画像も動かさない）。

`mock` を選べるのは安全なモックが既にある `ai_outfit` / `image_tagging` だけ
（`trend_dictionary_update` の `dryRun` はモックではない）。

### 守っていること

- **AI Secret を DB・Ops へ移さない**（Secret 用の列も入力欄も作らない）
- **既存 AI を作り直さず Runtime Config を追加する**
- **disabled 判定を Credit 消費・画像送信より前に行う**
- **Fallback で Credit を二重消費しない**（消費は Attempt ループの外で 1 回）
- **Provider Call は最大 2 回**（`max_provider_attempts` は 1〜2 の CHECK）
- **401 / 403 で無制限 Fallback しない**
- **Prompt・画像・出力・User ID・Item ID をログへ保存しない**（列を作らない）
- **Pricing を推測して Seed しない**（初期 Model は単価未設定）
- **未検証 Model を active にしない**（`verified_at` 必須）
- **Kill Switch でアプリ全体を停止しない**（登録・編集・記録・FAQ・問い合わせは継続）
- **Incident・Push を自動実行しない**（固定リンクのみ）
- 推定コストは単価・通貨・適用日・Token 数が揃うときだけ計算し、
  「推定コスト」と表記する（実請求額ではない）

詳細は `OPS_AI_GATEWAY_DATA_MODEL.md` / `OPS_AI_GATEWAY_SECURITY.md` /
`OPS_AI_GATEWAY_OPERATION.md` / `OPS_AI_MODEL_CHANGE_RUNBOOK.md` /
`OPS_AI_KILL_SWITCH_RUNBOOK.md` / `OPS_AI_GATEWAY_TEST_PLAN.md`。

**Supabase 本番適用・Edge Deploy・Cron 設定・Gemini 実 API での Health /
Smoke Test・実 AI ルーティング切り替えは未実施。**

---

## 13. リリース管理・更新ポリシー（OPS-7）

Android / iOS のリリース台帳、チェックリスト、承認、任意更新、必須更新、
公開 Release Notes を CLOSETTA Ops から扱えるようにした。

```text
[Ops /releases] ──▶ get_ops_release_* / create_ops_release / …
                    すべて security definer RPC（AAL2 + Permission + Lock + Audit）
                    **App Store Connect / Google Play / Codemagic の API は
                    1 つも呼ばない**

  Release 台帳 ──(人がストアで確認して記録)──▶ store_available_at
       │
       └─▶ Update Policy
              required = Store 確認 + 別管理者承認 + Build Number + Grace
              │  activate_ops_update_policy()
              ▼
        rebuild_public_release_snapshot()
              │
              ▼
        public_release_snapshots（Internal / Admin ID / Commit / Store URL 無し）
              │
[Flutter] ◀── get-public-release-policy（Verify JWT OFF・Store URL を返さない）
              │
              ├─ InstalledAppInfoDataSource（package_info_plus）
              ├─ ReleasePolicyRemoteDataSource / LocalDataSource
              └─ ReleasePolicyRepository.decide()
                    **Build Number（整数）で判定。文字列の辞書順比較はしない**
```

### Ops の状態はストアの状態ではない

```text
Ops で「公開済み」と記録した ≠ 実際にストアで公開された
Ops で「承認」した           ≠ ストア審査で承認された
必須更新ポリシーを作成した   ≠ ストアに更新版が存在する
```

`submitted` 以降の状態はすべて **人がストアの画面で確認して記録した値**で、
画面にも「手動で記録した値」と明示している。

### Fail-open（利用者を締め出さない）

| 状況 | 挙動 |
| --- | --- |
| 取得成功 | required を適用してよい |
| Cache 6 時間以内 | required を継続 |
| Cache 6〜24 時間 | **required → recommended へ降格** |
| Cache 24 時間超 | **Policy 無しとして通常表示** |
| Build Number 不明 | **強制更新しない** |
| Platform 不一致 | 適用しない |
| 未知の schemaVersion | 保存も適用もしない |

必須更新中でも サービス状況 / FAQ / 問い合わせ / 利用規約 /
プライバシーポリシー / 特商法 は開ける（Router の allowlist に登録）。
更新画面自身も allowlist に含めて **無限 Redirect を防いでいる**。

### 守っていること

- **Ops の Release 状態と実ストア状態を混同しない**（画面に常時明記）
- **Store API / Codemagic API を実装しない**（自動ビルド・自動提出もしない）
- **Secret / 証明書 / Private Key / Provisioning Profile /
  Store Credential を保存しない**（列も入力欄も作らない）
- **Release 作成者と必須更新 Policy 作成者の自己承認を禁止**
  （CHECK 制約 + RPC の両方）
- **required には Store 公開確認・別管理者承認・
  minimum_build_number・Grace を必須**にする
- **Store URL を DB / Snapshot から受け取らない**
  （`lib/config/store_links.dart` の固定設定のみ。WebView 不使用）
- **Version 比較を文字列比較にしない**（Build Number の整数比較）
- **古い Cache で利用者を永久に締め出さない**
- **Release から Push / Incident を自動実行しない**（固定リンクのみ）
- **OPS-6 の Health 先行 Deploy 順序を Checklist に固定**
  （未検証 Model を新規 Route へ切り替えない）
- **実行していない確認を passed 扱いしない**（必須項目の免除は owner のみ）

詳細は `OPS_RELEASE_DATA_MODEL.md` / `OPS_RELEASE_SECURITY.md` /
`OPS_RELEASE_OPERATION.md` / `OPS_RELEASE_CHECKLIST.md` /
`OPS_REQUIRED_UPDATE_RUNBOOK.md` /
`../release/RELEASE_DEPLOYMENT_ORDER.md` /
`../release/STORE_SUBMISSION_RUNBOOK.md` /
`../release/ROLLBACK_RUNBOOK.md` /
`../release/OPS6_AI_DEPLOYMENT_ORDER.md`。

**Supabase 本番適用・Edge Deploy・Store API 連携・実端末更新確認は未実施。**

---

## 14. 管理者アクセス管理・MFA 復旧（OPS-8）

管理者の招待、Role 変更、緊急無効化、再有効化、MFA 復旧、
四半期アクセスレビューを CLOSETTA Ops から扱えるようにした。

```text
[Ops /settings] ──▶ 参照は security definer RPC（AAL2 + Permission）
       │            **Browser から Supabase Auth Admin API を呼ばない**
       │            `ops/src/` に `supabase.auth.admin.` は 0 件
       ▼
[Edge Function (service_role)]
   invite-ops-admin / resend-ops-admin-invite / cancel-ops-admin-invite /
   disable-ops-admin / reactivate-ops-admin /
   request-ops-admin-mfa-reset / execute-ops-admin-mfa-reset
       │
       ├─▶ Auth Admin API（招待メール / ban_duration / MFA Factor 削除）
       └─▶ public.* RPC（台帳・Audit・Security Event）
```

### 管理者無効化と Auth User 削除は別

```text
管理者を無効化した ≠ CLOSETTA アカウントを削除した
```

対象の方が一般利用者としてアプリを使っている場合、
クローゼット・着用記録・購入予定メモはそのまま残る。
アカウント削除は利用者本人の操作であり、Ops からは行わない。
Edge Function は `auth.admin.deleteUser` を呼ばない。

### 即時遮断（DB が先、Auth Ban はあと）

```text
1. admin_users.is_active = false を確定  ← ここで管理操作は止まる
2. そのあと Auth Ban（ban_duration）を実行
```

**Access Token が残っていても、DB 側の `is_active` 判定で即座に遮断される。**
管理系 RPC / RLS はすべて `has_admin_permission()` を通り、
そこで毎回 `is_active` を確認しているため。

**Auth Ban が失敗しても管理者権限を Active へ戻さない。**
`record_ops_admin_auth_ban()` は `auth_ban_state` を更新するだけで
`is_active` に触れない。再有効化は逆順（先に Unban、失敗したら戻さない）。

### 二者承認（自己承認の禁止）

| 操作 | 承認 |
| --- | --- |
| Owner へ昇格 / Owner から降格 | 申請者とは別の管理者 |
| 再有効化 | 申請者とは別の管理者 |
| MFA 復旧 | 申請者とは別の管理者 |
| アクセスレビューの完了 | 作成者以外 |

CHECK 制約（`reviewed_by <> requested_by` /
`target_admin_user_id <> requested_by` / `approved_by <> created_by`）と
RPC の判定、さらに Ops の非表示の三重で防いでいる。

### 守っていること

- **Browser から Auth Admin API を呼ばない**（service_role も置かない）
- **service_role / Full Email / Invite Token / JWT / MFA Secret /
  Factor ID を DB・Ops・Audit へ保存しない**（列そのものを作らない）
- **管理者権限の剥奪で Auth User を削除しない**
- **緊急無効化は DB を先に確定してから Auth Ban**
- **Auth Ban 失敗でも Active へ戻さない**
- **最後の Active Owner を無効化・降格できない**
- **MFA Factor を `auth.mfa_factors` から直接 DELETE しない**
  （サーバー専用の Auth Admin API のみ）
- **`auth.sessions` を直接更新しない**
- **Permission Matrix は読み取り専用**（編集 UI も書き込み RPC も無い）
- **取得に失敗した数値を 0 と表示しない**（`-` を出す）

詳細は `OPS_ADMIN_DATA_MODEL.md` / `OPS_ADMIN_SECURITY.md` /
`OPS_ADMIN_OPERATION.md` / `OPS_ADMIN_TEST_PLAN.md` /
`OPS_ADMIN_INVITE_RUNBOOK.md` / `OPS_ADMIN_DISABLE_RUNBOOK.md` /
`OPS_ADMIN_MFA_RECOVERY_RUNBOOK.md` /
`OPS_ADMIN_ACCESS_REVIEW_RUNBOOK.md` /
`OPS_ADMIN_BOOTSTRAP_OWNER_RUNBOOK.md`。

**Supabase 本番適用・Edge Deploy・管理者招待メールの実送信・Auth Ban・
MFA 復旧は未確認。**

---

## 15. まだ作っていないもの

Ticket の添付ファイル・メール取り込み・自動返信・AI 分類・
Guest へのメール通知・手動再通知は後続 Phase。

外部監視サービス連携・自動障害検知・Uptime 監視・公開 Web ステータスページ・
Feature Flag Kill Switch も後続 Phase（今回は実装しない）。

**返金の自動実行（Store API 返金）・Chargeback 自動処理・売上/MRR 集計・
Promo 付与 UI・plan override UI・税務帳票・請求書・CSV Export は
意図的に実装しない。**
