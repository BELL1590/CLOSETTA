# CLOSETTA v1 Push通知チェックリスト（Phase PROD-4）

対象: CLOSETTA / クローゼッタ v1
用途: FCM / APNs（FCM経由）本番接続・通知設定・Cron 配信の設定と実機確認。
コード側は接続済み。**Firebase Project / App ID / 鍵は未確定のため架空の値は実装していない**。
未設定なら Push は Noop（通知なしで安全に動作・クラッシュしない）。

FCM Token・APNs Token・Service Account 鍵・OAuth Token・user_id はこの文書やログに記録しない。

---

## 0. 前提（ユーザー作業・未完なら通知が来ないだけで安全に動作）

### 0.1 Firebase Console
- [ ] Firebase Project 作成（本番用）
- [ ] Android App 登録（Package `jp.closetta.app`）
- [ ] iOS App 登録（Bundle ID `jp.closetta.app`）
- [ ] Cloud Messaging API（HTTP v1）が有効（Legacy API は使わない）
- [ ] Service Account（Firebase Admin SDK）から **秘密鍵 JSON を生成**
      → `client_email` と `private_key` を Supabase Edge Secret に登録（JSONごと保存しない）

### 0.2 Apple Developer / APNs
- [ ] App ID `jp.closetta.app` に Push Notifications を有効化
- [ ] **APNs Authentication Key（.p8）** を作成（Key ID / Team ID を控える）
- [ ] Firebase Console → iOS App → Cloud Messaging に APNs Key を登録
- [ ] Distribution Provisioning Profile を再生成（aps-environment 込み）
- [ ] `.p8` は Git に入れない（Apple/Firebase コンソールのみ）

### 0.3 クライアント設定値（公開 identifier・Codemagic の --dart-define）
Firebase は Dart 側 options で初期化する（google-services.json / GoogleService-Info.plist 不要。
追加する場合も本リポジトリにはコミットしない）。
- [ ] `FIREBASE_PROJECT_ID`
- [ ] `FIREBASE_MESSAGING_SENDER_ID`
- [ ] `FIREBASE_ANDROID_API_KEY` / `FIREBASE_ANDROID_APP_ID`
- [ ] `FIREBASE_IOS_API_KEY` / `FIREBASE_IOS_APP_ID`

未設定の場合、`pushServiceProvider` は Noop を返し権限要求も行わない。

### 0.4 Codemagic（iOS）
- [ ] Push Notifications Capability（entitlements: aps-environment）
- [ ] Background Modes → Remote notifications（Info.plist は設定済み）
- [ ] 署名は Distribution（TestFlight 配信）

### 0.5 Supabase
- [ ] migration `0024_push_notifications.sql` を適用
- [ ] Edge Function `register-push-token` デプロイ（**Verify JWT: ON**）
- [ ] Edge Function `unregister-push-token` デプロイ（**Verify JWT: ON**）
- [ ] Edge Function `enqueue-notification-jobs` デプロイ（**Verify JWT: OFF**・Cron Token 検証）
- [ ] Edge Function `send-notification-jobs` デプロイ（**Verify JWT: OFF**・Cron Token 検証）
- [ ] Edge Secrets 登録:
  - [ ] `FIREBASE_PROJECT_ID`
  - [ ] `FIREBASE_SERVICE_ACCOUNT_CLIENT_EMAIL`
  - [ ] `FIREBASE_SERVICE_ACCOUNT_PRIVATE_KEY`（PEM。改行は `\n` でも可）
  - [ ] `NOTIFICATION_CRON_TOKEN`（ランダム長文字列を生成）

### 0.6 Supabase Cron（pg_cron + pg_net + Vault）
Secret を SQL に平文で書かない（Vault から読む）。SQL Editor で:

```sql
-- 1) 拡張の有効化（Dashboard → Database → Extensions でも可）
create extension if not exists pg_cron;
create extension if not exists pg_net;

-- 2) Vault に Cron Token と Function URL を登録（値は Dashboard で入力）
select vault.create_secret('<NOTIFICATION_CRON_TOKENと同じ値>', 'notification_cron_token');
select vault.create_secret('https://<project-ref>.supabase.co/functions/v1', 'edge_functions_base_url');

-- 3) 5分ごとに enqueue → send（秒単位の正確さは約束しない）
select cron.schedule('closetta-notify-enqueue', '*/5 * * * *', $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'edge_functions_base_url') || '/enqueue-notification-jobs',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-notification-cron-token',
      (select decrypted_secret from vault.decrypted_secrets where name = 'notification_cron_token')
    ),
    body := '{}'::jsonb
  );
$$);

select cron.schedule('closetta-notify-send', '1-59/5 * * * *', $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'edge_functions_base_url') || '/send-notification-jobs',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-notification-cron-token',
      (select decrypted_secret from vault.decrypted_secrets where name = 'notification_cron_token')
    ),
    body := '{}'::jsonb
  );
$$);
```

- [ ] `cron.job` に2件登録されている
- [ ] `cron.job_run_details` で実行成功を確認

### 0.7 Android 通知アイコン
- [ ] 白一色の small icon（`ic_stat_notification` 等）を作成して
      `android/app/src/main/res/drawable-*` に配置し、
      `FcmPushService` の `@mipmap/ic_launcher` と Manifest の default icon を差し替える
      （現状はランチャーアイコン＝Android 5+ では白丸になり得る。リリース前必須）

---

## 1. 実装済み仕様（変更しないこと）

- 通知は v1 で **2種類のみ**（§3・固定文言・AI自動実行なし）:
  - `daily_outfit_reminder` → `/home`（朝のコーデ通知）
  - `wear_log_reminder` → `/wear-log`（着用記録リマインド）
- **既定はすべて OFF**。権限 prompt は設定画面で「通知を受け取る」を ON にした時のみ
- 通知設定: master / 種別 / 時刻 / おやすみ時間（既定 22:00〜07:00・日付跨ぎ）/ IANA timezone
- Token: installation UUID 単位で複数端末対応。登録/解除は Verify JWT ON の Edge 経由のみ。
  一般クライアントは `device_push_tokens` / `notification_jobs` を read/write 不可（RLS）
- 配信: enqueue（timezone別判定・dedupe_key=type:user:localDate）→
  send（FCM HTTP v1・claim ロック・UNREGISTERED 無効化・backoff 1/5/15/60分・最大5回・2時間超は skip）
- Deep Link: `/home` `/wear-log` の allowlist のみ。foreground は自動遷移しない
- logout / 退会: 端末 Token 解除・リスナー破棄・保留 Deep Link 破棄（退会はサーバー側 FK cascade で全消去）

## 2. Android 実機確認（A059）

- [ ] Firebase 設定なしビルド → 設定画面の通知が保存のみ（クラッシュなし・権限promptなし）
- [ ] 設定 →「通知を受け取る」ON → **Android 13+ は権限ダイアログ**（12以下は出ない）
- [ ] 拒否 → 「端末設定で通知が許可されていません」表示・アプリは通常利用可
- [ ] 許可 → `device_push_tokens` に1行（platform=android・invalidated_at null）
- [ ] 朝のコーデ通知 ON・時刻を数分後に設定 → 5分Cron後に受信
- [ ] **Foreground** 受信: 通知が1回だけ表示・自動遷移しない
- [ ] **Background** 受信: 通知タップ → Home（daily）/ 着用記録（wear_log）へ遷移
- [ ] **Terminated** 受信: タップ起動 → ログイン状態なら該当画面へ1回だけ遷移
- [ ] 通知チャンネル「リマインダー」が端末設定に表示・通常重要度
- [ ] おやすみ時間内（例: 23:00 設定）→ 当日 skip（`notification_jobs.status=skipped/quiet_hours`）
- [ ] 同一日に同種通知が2回来ない（dedupe）
- [ ] master OFF → 以後送信されない（jobs が skipped/disabled）
- [ ] ログアウト → Token が invalidated・通知が来ない。再ログインで復帰
- [ ] アカウント削除 → tokens / settings / jobs が消えている（cascade）
- [ ] `flutter build apk --release` 成功

## 3. iOS 実機確認（TestFlight）

- [ ] 「通知を受け取る」ON → iOS 権限ダイアログ（alert/badge/sound）
- [ ] 許可 → `device_push_tokens` に platform=ios の行（APNs Token 待ちでも登録成功）
- [ ] Foreground / Background / Terminated の受信・タップ遷移（Android と同項目）
- [ ] 拒否時も全機能利用可・再promptしない（端末設定への案内文言のみ）
- [ ] TestFlight ビルドで aps-environment=production の Push を受信
- [ ] タイムゾーン変更（端末設定）→ 再起動後 `notification_settings.timezone` が更新

## 4. Supabase / Edge 確認

- [ ] `register-push-token` を未認証で → 401 / 不正 body → 400
- [ ] `enqueue/send` を Token ヘッダなしで → 401、Secret 未設定なら 500
- [ ] 他ユーザーの `notification_settings` を読めない（RLS）
- [ ] クライアント anon key で `device_push_tokens` / `notification_jobs` を select → 0行/エラー
- [ ] Edge ログに Token・鍵・user_id が出ていない（requestId・件数のみ）
- [ ] 無効 Token（アンインストール端末）へ送信 → `invalidated_at` が立つ
- [ ] FCM 一時エラー時に `retry` + `next_attempt_at`（1→5→15→60分）
- [ ] deno fmt --check / deno lint / deno test（ローカル deno 環境で実施）

## 5. リリース直前の最終確認

- [ ] 白一色通知アイコン差し替え済み（0.7）
- [ ] 長期未更新 Token の cleanup 方針を運用メモ化（月1回程度の再確認・§22）
- [ ] プライバシーポリシーに Push 通知（FCM）・端末 Token の記載
- [ ] ストア申告（通知機能）とアプリ実態が一致
