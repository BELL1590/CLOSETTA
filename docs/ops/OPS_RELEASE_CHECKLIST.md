# CLOSETTA リリースチェックリスト（OPS-7）

作成: Phase OPS-7

> **Ops の記録はストアの状態ではない。**
> **実行していない確認を「確認済み」にしない。**
> 必須項目の免除は owner のみ。理由の記録が必須。
> Evidence に Secret の値・証明書・URL・ログ全文を書かない。

このチェックリストは `release_checklist_templates`（migration 0037）の
初期値と対応している。Ops でリリースを作成すると、**すべて「未確認」**で
展開される。

---

## Code

- [ ] 対象 Commit を確定した（`code_commit_fixed`）
- [ ] Working Tree が clean である（`code_worktree_clean`）
- [ ] Version Name を更新した（`code_version_name`）
- [ ] Build Number を更新した（`code_build_number`）
- [ ] `flutter analyze` が成功した（`code_analyze`）
- [ ] 自動テストが成功した（`code_tests`）
- [ ] Release Build が成功した（`code_release_build`）

## Database / Edge Function / Secret

- [ ] 適用する migration 一覧を確定した（`db_migration_list`）
- [ ] Staging へ適用した（`db_staging_applied`）
- [ ] Production へ適用した（`db_production_applied`）
- [ ] RLS を確認した（`db_rls_verified`）
- [ ] Deploy 対象の Edge Function を確定した（`edge_deploy_targets`）
- [ ] Verify JWT の設定を確認した（`edge_verify_jwt`）
- [ ] Edge Function の Smoke Test を実施した（`edge_smoke_test`）
- [ ] 必要な Secret を設定した（`secrets_configured`）
      **値そのものは記録しない。**

## AI（OPS-6・この順序で進める）

- [ ] 1. migration 0036 を適用した（`ai_migration_0036`）
- [ ] 2. **ai-provider-health だけを先行 Deploy した**（`ai_health_function_first`）
- [ ] 3. 現在 Model の Metadata Health / Smoke Test を実施した
      （`ai_model_health_checked`）
- [ ] 4. **確認済み Model だけを active / selectable へ昇格した**
      （`ai_model_promoted`）
- [ ] 5. ai-outfit / ai-image-tagging / update-trend-dictionary を Deploy した
      （`ai_execution_functions_deployed`）
- [ ] 6. Runtime Config / Fallback / Kill Switch を Staging で確認した
      （`ai_runtime_config_verified`）
- [ ] 7. maintain-ai-ops-data を Deploy した
      （`ai_maintenance_function_deployed`）
- [ ] 8. `AI_OPS_CRON_TOKEN` と Cron を設定した（`ai_ops_cron_token`）

> **未検証 Model を新しい Route へ切り替えない。**
> 詳細は `../release/OPS6_AI_DEPLOYMENT_ORDER.md`。

## Authentication

- [ ] メール OTP ログイン（`auth_email_otp`）
- [ ] Google Sign-In（`auth_google`）
- [ ] Apple Sign-In（`auth_apple`・iOS のみ）
- [ ] セッション復元（`auth_session_restore`）
- [ ] 規約同意フロー（`auth_consent`）
- [ ] アカウント削除（`auth_account_delete`）

## Billing / Ads / Push

- [ ] RevenueCat の Offering / Entitlement / Webhook（`billing_revenuecat_config`）
- [ ] Sandbox 購入 / 復元 / 期限切れ / plan 反映（`billing_sandbox`）
- [ ] UMP / ATT（`ads_ump_att`）
- [ ] リワード広告の SSV（`ads_reward_ssv`）
- [ ] Premium で広告が非表示（`ads_premium_hidden`）
- [ ] FCM / APNs の Foreground / Background / Cold Start（`push_delivery`）
- [ ] `support_reply` / `admin_broadcast` の受信（`push_types`）

## Legal / Privacy

- [ ] 利用規約（`legal_terms`）
- [ ] プライバシーポリシー（`legal_privacy`）
- [ ] 特定商取引法に基づく表記（`legal_tokushoho`）
- [ ] 問い合わせ先（`legal_contact`）

## QA

- [ ] Android の E2E（`qa_android_e2e`）
- [ ] iOS の E2E（`qa_ios_e2e`）
- [ ] カメラ / 写真選択 / EXIF 除去（`qa_camera_photo`）
- [ ] FAQ / 問い合わせ / サービス状況 / AI（`qa_support_features`）

## Store

- [ ] ストア説明文・画像（`store_listing`）
- [ ] 年齢区分（`store_age_rating`）
- [ ] 審査メモ（`store_review_note`）

## Monitoring / Rollback / Operations

- [ ] Incident の担当を決めた（`monitoring_incident_owner`）
- [ ] 通知停止の手順（`monitoring_notification_stop`）
- [ ] AI 停止の手順（`monitoring_ai_kill_switch`）
- [ ] Edge / DB の Rollback 手順（`edge_rollback_plan`）
- [ ] 旧 Version へ戻す手順（`rollback_previous_version`）
- [ ] 配信停止の手順（`rollback_stop_distribution`）
- [ ] 公開 Release Notes を用意した（`operations_release_notes`）

---

## 免除（waive）について

- **必須項目の免除は owner のみ**が行える（DB が Role を確認する）
- 理由の記録が必須
- 免除は「確認済み」ではない。集計でも `waived` として別に数える
- リリース後に必ず追いかけて解消する

---

## 未実施

このチェックリストは本番のリリースでまだ 1 度も使っていない。
Supabase 本番への 0037 適用、Edge Function のデプロイ、
ストアへの実提出、実端末での更新確認はいずれも未実施。
