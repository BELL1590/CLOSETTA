# CLOSETTA リリース準備状況（Phase UI-9 時点）

このドキュメントは **コードから確認できる事実** と **外部コンソール・実機でしか
確認できない事項** を分けて記録するためのものです。

- 秘密情報（APIキー・証明書・keystore・Provisioning Profile・APNs Key・
  OAuth secret・実ユーザー情報）は**書かないこと**。
- コード上で確認できない項目を「完了」にしないこと。
- 実機で確認できたら「未確認」から「実機確認済み」へ移すこと。

最終更新: Phase UI-9

---

## 1. コード完了（リポジトリ内で確認できるもの）

### 共通

- 固定ブランドデザイン（1種類）。テーマ・配色・ライト/ダーク切替のUIなし。
- 実行時のスキン分岐（`isRose` / `closettaRose` / `colorTokensProvider` /
  `designTokensProvider` / `ThemeMode.dark|system`）は0件（テストで固定）。
- `AppColors` は `ClosettaBrand` から導出する互換レイヤーのみ。
- 画面へ例外全文・stack trace・内部コードを出さない。
- ログに例外全文・storage path・token・メール・session ID を出さない。
- 日本語ローカライズ（`flutter_localizations` / ja_JP）。DatePicker・TimePicker も日本語＋固定ブランド。
- WebView / インタースティシャル広告 / GPS 取得は依存関係にもコードにも存在しない。
- アプリバージョンは `AppConstants.appVersion` の単一ソース（`pubspec.yaml` と一致をテスト）。

### 画面

- 認証（SNS＋メール6桁OTP）、Splash、オンボーディング4ステップ。
- ホーム / クローゼット / 提案 / 記録（下部ナビ4項目）。
- アイテム登録・編集・詳細、AIコーデ、着用記録、購入予定メモ、共有カード。
- 設定とその子画面（プロフィール / 通知 / AI機能とデータ利用）。
- 法務（利用規約・プライバシー・特商法）、お問い合わせ、サービス状況、必須同意。
- よくある質問（FAQ 一覧・検索・詳細・評価）。同梱 FAQ 18 記事で
  オフラインでも表示できる。お問い合わせ画面は FAQ の最終導線として維持。
- アプリ内問い合わせ（作成 / 履歴 / 詳細・返信・クローズ）。
  メール問い合わせ fallback は削除せず維持している。
- 問い合わせの未読バッジと運営返信の Push 通知（`support_reply`）。
  **Push はコード実装のみで実配信未確認。未ログインには通知できない。**
- サービス状況（障害・メンテナンスの公開情報）と、ホーム上部の告知バナー。
  **Remote 取得は実端末未確認。障害情報から Push は自動送信しない。**
- Paywall、課金完了画面、リワード広告、ホームのバナー広告枠。

### 安全側の実装

- AI 呼び出しは Supabase Edge Functions 経由。AI の APIキーはアプリに含めない。
- 画像は再エンコードして保存（EXIF の位置情報は残らない）。
- リワード報酬はサーバー（SSV）確定＝残高増加を確認してから「追加しました」と表示。
- 課金は RevenueCat 成功だけで完了とせず、Supabase の `plan` 反映を確認してから完了画面へ。
  アプリから `plan` を変更する経路は無い（Ops にも plan 変更機能は作っていない）。
  レシート・注文 ID は表示しない。返金は「各ストアが判断する」旨のみ案内する。
- 退会は2段階確認 → Edge Function（クライアントから user ID を渡さない）。
- Push Deep Link は allowlist（home / wear-log / closet / settings /
  support/tickets）のみ。`support_reply` の遷移先は固定 1 件で、
  Ticket ID 付き Route・外部 URL は追加していない。
  Push 本文に受付番号・件名・返信内容を載せない。
- FAQ 本文は HTML・画像・外部リンクを描画しない（許可した Markdown のみ）。
  Remote 取得に失敗しても同梱 FAQ を表示し、問い合わせ導線を必ず残す。
- 問い合わせは Edge Function 経由のみ。Ticket 管理テーブルへ直接アクセスしない。
  本文は plain text として `Text` で描画し、HTML を解釈しない。
  未ログイン（Guest）のアクセス用トークンは端末内にのみ保存し、
  画面・ログ・URL へ出さない。サーバーは sha-256 hash しか持たない。
  問い合わせと一緒に Push Token / JWT / 服の画像 / 位置情報 /
  登録アイテム一覧を送らない。
  Backend が失敗してもメール問い合わせ導線は必ず使える。
  返信通知は返信 Transaction 内で Outbox を作るだけで、送信は別ワーカーが行う。
  Outbox に返信本文・Push Token・Guest Token・メールを保存しない。
  未読件数の取得に失敗したときは 0 と断定せずバッジを出さない。
- 障害情報の公開文と内部メモを分離し、公開 Snapshot に内部メモ・管理者 ID を
  含めない。本文は HTML・画像・外部 URL を DB で拒否し、テキストとして描画する。
  告知バナーの遷移先は固定 Route のみで、任意 Route・外部 URL を許可しない。
  **Critical でもアプリ全体を操作不能にしない**（全画面ブロックを実装しない）。
  サービス状況の取得に失敗しても「正常」と断定せず、Home・FAQ・問い合わせは
  通常どおり使える。
- 管理機能は Flutter から撤去し、CLOSETTA Ops Web へ一本化
  （Phase OPS-MIGRATE-ADMIN）。

### Android

- `android:label="CLOSETTA"`、ランチャーアイコン（Flutter 既定のプレースホルダー）。
- 起動背景を固定オフホワイト（`@color/closetta_background` = `#FAF7F5`）に統一。
  ダークモードでも黒背景にしない（`values-night` の Black テーマを廃止）。
- 通知 small icon（白一色ベクター `ic_stat_closetta`）を作成し、
  `default_notification_icon` / `default_notification_color` を設定。
  `flutter_local_notifications` 側も同じ drawable を使用。
- `POST_NOTIFICATIONS` 権限、`closetta://auth-callback` の Deep Link。
- AdMob App ID は gradle の `manifestPlaceholders` から注入。

### iOS

- `LaunchScreen.storyboard` の背景を固定オフホワイトへ変更（白のままにしない）。
- `Info.plist` にカメラ / 写真 / トラッキングの説明文、URL Schemes、
  `CFBundleDisplayName` を保持。
- Apple Sign In / Push capability・`aps-environment` は既存の entitlements 検証テストで担保。

---

## 2. 実機確認済み

（この欄は実機で確認できた項目だけを追記する。現時点では**なし**。）

| 項目 | 端末 / OS | 日付 | 結果 |
| --- | --- | --- | --- |
| | | | |

---

## 3. 未確認（実機・実サービスが必要）

### 共通

- Google ログイン / Apple ログイン / メールOTP の実フロー。
- 初回導線 E2E（Splash → Auth → 同意 → オンボーディング → ホーム）。
- カメラ撮影・フォトライブラリ選択と画像アップロード。
- AIコーデ提案・AI入力補助の実応答と所要時間。
- 天気取得（地域設定後）。
- アカウント削除（Edge Function `delete-account`）の実環境往復。

### 課金

- App Store / Google Play の実課金（購入・保留・キャンセル・復元）。
- RevenueCat Offering / Entitlement / Product の実データ表示。
- 購入後の `sync-revenuecat-subscription` 反映タイミング
  （現在の実装はリトライ3回・約2秒で確認）。

### 広告

- AdMob 本番ユニットでのバナー表示。
- リワード広告の表示と SSV callback の到達時間
  （現在の実装はポーリング4回・約3.6秒で確認）。
- UMP 同意フロー / iOS ATT の実挙動。

### 通知

- APNs / FCM の実配信、通知タップの Deep Link。
- Android 13+ の通知権限ダイアログ。
- 通知 small icon の実表示（白一色で潰れないか）。

---

## 4. 外部コンソール作業（コードでは完了にできない）

### Android

- Google Play Console：アプリ登録、内部テスト、ストア掲載情報。
- Firebase（Android）：`google-services.json` の本番設定。
- AdMob：本番 App ID / 広告ユニットID、SSV callback URL の登録。
- release 署名（keystore）と Codemagic への登録。

### iOS

- App Store Connect：アプリ登録、TestFlight、ストア掲載情報。
- Firebase（iOS）：`GoogleService-Info.plist`、APNs Key の登録。
- Google Sign In：iOS Client ID の注入（Codemagic の環境変数）。
  過去に `IOS_GOOGLE_CLIENT_ID` の形式エラーが発生しているため、
  ビルド時の検証ログで形式を必ず確認する（値そのものは記録しない）。
- Apple Sign In：Service ID / Key の設定。
- AdMob：`GADApplicationIdentifier` の運用方針（Info.plist 直書きか注入か）を確定。
- SKAdNetwork：**推測で一覧を増やさない**。実際に利用するネットワークのみ登録。
- iOS 署名（Distribution 証明書 / Provisioning Profile）。

### Supabase

- 本番プロジェクトの Edge Functions デプロイと環境変数。
- RLS ポリシーの本番反映確認。
- RevenueCat Webhook の接続。
- **migration 0028〜0038 の本番適用（未実施）。**
- **FAQ 系 Edge Function（`get-public-faq-snapshot` /
  `submit-faq-feedback` / `publish-scheduled-faq`）のデプロイ（未実施）。**
- **`FAQ_CRON_TOKEN` の設定と予約公開 Cron の稼働（未実施）。**
- **問い合わせ系 Edge Function（`create-support-ticket` /
  `list-my-support-tickets` / `get-support-ticket-thread` /
  `post-support-ticket-message` / `submit-ticket-close`）の
  デプロイ（未実施）。**
- **問い合わせ返信通知のメール Provider 設定（未実施）。**
- **問い合わせ通知系 Edge Function（`mark-support-ticket-read` /
  `get-support-unread-summary` /
  `process-support-ticket-notifications`）のデプロイ（未実施）。**
- **`SUPPORT_NOTIFICATION_CRON_TOKEN` の設定と通知ワーカー Cron の稼働（未実施）。**
- **Guest 問い合わせへのメール通知（未実装・後続 Phase）。**
- **障害系 Edge Function（`get-public-service-status` /
  `process-scheduled-incidents`）のデプロイ（未実施）。**
- **`INCIDENT_CRON_TOKEN` の設定と予定メンテナンス Cron の稼働（未実施）。**
- **`revenuecat-webhook` の再デプロイ（Webhook 再処理の修正を反映・未実施）。**
- **`ops-reconcile-revenuecat-subscription` のデプロイ（未実施）。**
- CLOSETTA Ops（`ops/`）のホスティングと Cloudflare Access（未実施）。

---

## 5. 法務確認

| 文書 | 状態 | 備考 |
| --- | --- | --- |
| 利用規約 | **未確定** | アプリ内は下書き。公開URL（`LEGAL_TERMS_URL`）未設定 |
| プライバシーポリシー | **未確定** | アプリ内は下書き。公開URL（`LEGAL_PRIVACY_URL`）未設定 |
| 特定商取引法に基づく表記 | **リリース阻害** | 販売事業者名・運営責任者が未入力。`releaseConfigIssues()` が検知 |
| お問い合わせ先 | 設定済み | `CONTACT_EMAIL` の既定値は実ドメイン。運用開始前に受信確認が必要 |
| 同意バージョン | 設定済み | `LEGAL_TERMS_VERSION` / `LEGAL_PRIVACY_VERSION` |

- 法務本文の最終確定は運営者・専門家のレビュー対象であり、実装側では確定しない。
- 公開URLを設定した場合、アプリ内は要約＋ブラウザ導線のみになる。

---

## 6. ストア素材

| 素材 | 状態 |
| --- | --- |
| 正式アプリアイコン | **未作成**（Flutter 既定のプレースホルダー） |
| Android 通知アイコン | 暫定（白一色ベクターを実装。正式ブランドマークで差し替え推奨） |
| スクリーンショット | 未作成 |
| ストア説明文 | 未作成 |
| プライバシーラベル / データ安全性フォーム | 未作成 |

### スクリーンショット撮影の注意

- 撮影候補：ホーム / クローゼット / アイテム登録 / AIコーデ結果 / 着用記録 /
  購入予定メモ / Premium。
- 個人情報・実ユーザー画像を写さない。
- debug 項目・モックモード表示・広告プレースホルダーを写さない。
- 未実装機能を写さない。
- **スクリーンショット用の偽データモードを本番コードへ追加しない**
  （撮影は手動で用意したデータで行う）。

### 掲載してよい機能

クローゼット管理 / AI画像入力補助 / AIコーデ提案 / 着用記録 / 購入予定メモ /
天気を参考にした提案 / 共有カード / 通知 / Premium。

### 掲載してはいけない表現

EC連携 / WebView / フリマ投稿 / SNSコミュニティ / 独自AI学習 / 「無制限」 /
診断 / 金額分析 / 自動購入 / 商品価格取得。

---

## 7. リリース阻害（BLOCKER）

| # | 内容 | 区分 |
| --- | --- | --- |
| 1 | 特定商取引法に基づく表記に未入力箇所（販売事業者名・運営責任者）が残る | 法務 |
| 2 | 利用規約・プライバシーポリシーの正式版が未確定（公開URLも未設定） | 法務 |
| 3 | 正式アプリアイコンが未作成（Flutter 既定のプレースホルダー） | ストア素材 |
| 4 | RevenueCat の本番 Offering / Entitlement / Product が未確認 | 外部コンソール |
| 5 | App Store / Google Play の実課金が未確認 | 実機 |
| 6 | AdMob 本番設定・UMP / ATT・SSV callback が未確認 | 外部コンソール / 実機 |
| 7 | Firebase（iOS / Android）・APNs・Push capability が未確認 | 外部コンソール / 実機 |
| 8 | Google iOS Client ID の注入結果が未確認 | 外部コンソール |
| 9 | iOS / Android の release 署名が未確認 | 外部コンソール |
| 10 | Google / Apple / メールOTP の実ログインが未確認 | 実機 |
| 11 | 実機のカメラ・写真選択が未確認 | 実機 |
| 12 | アカウント削除の実環境往復が未確認 | 実機 |
| 13 | migration 0028〜0038 の本番適用が未実施 | 外部コンソール |
| 14 | FAQ 系 Edge Function のデプロイと Remote FAQ の実機確認が未実施 | 外部コンソール / 実機 |
| 15 | 問い合わせ系 Edge Function 5 種のデプロイが未実施 | 外部コンソール |
| 16 | 実端末での問い合わせ作成・返信・クローズが未確認 | 実機 |
| 17 | 問い合わせ返信のメール通知 Provider が未設定 | 外部コンソール |
| 18 | 問い合わせ通知ワーカーのデプロイと Cron が未設定 | 外部コンソール |
| 19 | `support_reply` Push の実端末受信が未確認 | 実機 |
| 20 | 障害系 Edge Function のデプロイと Cron が未設定 | 外部コンソール |
| 21 | 実端末でのサービス状況（Remote Status）取得が未確認 | 実機 |
| 22 | `revenuecat-webhook` の再デプロイ（再処理修正）が未実施 | 外部コンソール |
| 23 | 課金再同期 Edge Function のデプロイが未実施 | 外部コンソール |
| 24 | Sandbox 購入・復元と Webhook 再処理の実確認が未確認 | 実機 / 外部コンソール |
| 25 | AI 系 Edge Function 5 種（`ai-outfit` / `ai-image-tagging` / `update-trend-dictionary` / `ai-provider-health` / `maintain-ai-ops-data`）の再デプロイが未実施 | 外部コンソール |
| 26 | `AI_OPS_CRON_TOKEN` の設定と保持期限 Cron が未設定 | 外部コンソール |
| 27 | Gemini 実 API での Health / Smoke Test が未確認（全 Model が未検証） | 外部コンソール |
| 28 | AI Model の稼働可への昇格と単価登録が未実施（推定コストを計算できない） | 外部コンソール |
| 29 | 実 AI ルーティング切り替えと Kill Switch の本番動作が未確認 | 外部コンソール |
| 30 | `get-public-release-policy` のデプロイが未実施 | 外部コンソール |
| 31 | App Store Connect の App 登録と App Store ID の採番が未実施（iOS のストア導線は非表示） | 外部コンソール |
| 32 | Google Play Console のトラック設定が未実施 | 外部コンソール |
| 33 | 実端末での必須更新・任意更新の表示が未確認 | 実機 |
| 34 | 管理者系 Edge Function 7 種のデプロイが未実施 | 外部コンソール |
| 35 | Supabase Auth の SMTP 設定と管理者招待メールの実送信が未確認 | 外部コンソール |
| 36 | Auth Ban（ban_duration）による実ログイン禁止が未確認 | 外部コンソール |
| 37 | MFA Factor 削除による実 MFA 復旧が未確認 | 外部コンソール |
| 38 | 初回オーナー 2 人目の投入が未実施（Ops からは行えない） | 外部コンソール |
| 39 | 四半期アクセスレビューの運用が未開始 | 運用 |

**現時点の判定：BLOCKED**（上記が解消されるまでストア提出しない）

> **Phase OPS-HARDEN-1（2026-08-06）で品質ベースラインを確立した。**
> Flutter 1638 件 / Ops 530 件の自動テストが全件成功、
> Edge Function 48 件の `deno check` が成功、
> 空の DB へ migration 0001〜0038 の Fresh 適用が成功している。
> 詳細は `release/OPS_HARDENING_BASELINE.md` /
> `release/AUTOMATED_TEST_REPORT.md` /
> `release/MIGRATION_FRESH_APPLY_REPORT.md` /
> `release/EDGE_FUNCTION_AUTH_MATRIX.md`。
> **本番反映・外部 Provider 接続・実端末確認はいずれも未実施。**

> **Phase OPS-HARDEN-2（2026-08-08）で DB 権限を Hardening した。**
> migration `0039` で `anon` / `authenticated` から
> TRUNCATE / REFERENCES / TRIGGER を除去し（33 → 0）、
> 将来の新規 Table へ再付与されないよう Default ACL も補正した。
> `0001〜0038` は Freeze したまま差分 0。
> Fresh 適用 39 / 39、`db lint` error 0、
> Flutter 1639 件 / Ops 537 件 / Edge 48 件がすべて成功。
> **GitHub Actions の品質ゲートが実際に実行され、3 Job すべて green。**
> 詳細は `release/OPS_HARDENING_PRIVILEGE_REPORT.md` /
> `release/GITHUB_ACTIONS_QUALITY_GATE_REPORT.md`。
> **本番 / Staging Supabase は依然として未接続。本番公開は BLOCKED のまま。**

> **Supabase 本番適用・Edge Function Deploy・Cron 設定・Cloudflare Access・
> メール通知・Push 実配信は未実施。Guest へのメール通知は未実装。**
> **実端末での Remote Status も未確認。障害情報から Push は自動送信しない。**
> **Ops の返金承認はストア返金実行ではない。返金の自動実行は実装しない。**
> **外部手続き後も plan を手動変更せず RevenueCat 再同期で確認する。**
> **AI の API Key は Supabase Edge Secrets が正本で、DB にも Ops にも保存しない。**
> **AI のルーティング変更は Secret の変更ではない。推定コストは実請求額ではない。**
> **実 AI ルーティング切り替えは未確認。AI Kill Switch はアプリ全体を停止しない。**
> **CLOSETTA Ops の Release 状態は実際のストアの状態ではない。**
> **App Store Connect / Google Play / Codemagic の API 連携は実装しない。**
> **必須更新にはストア公開確認・別管理者承認・Build Number・Grace が必須。**
> **古い Cache で利用者を永久にロックしない（6 時間で降格 / 24 時間で Fail-open）。**
> **管理者の無効化と Auth User の削除は別。管理者権限の剥奪で
> CLOSETTA アカウントは削除しない。**
> **Access Token が残っていても DB 側の `is_active` 判定で即遮断する。**
> **MFA Factor を auth schema から直接削除しない（サーバー専用 API のみ）。**
> **管理者招待メール・Auth Ban・MFA 復旧は本番未確認。**
> コード実装完了と本番利用可能を混同しないこと。
