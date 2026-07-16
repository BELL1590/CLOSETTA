# CLOSETTA v1 AdMob 広告チェックリスト（Phase PROD-3）

対象: CLOSETTA / クローゼッタ v1
用途: AdMob 本番広告（バナー・リワード）・ATT・UMP・SSV の設定と実機確認。
コード側は接続済み。**AdMob App ID / Ad Unit ID は未確定のため架空のIDは実装していない**。
Debug は Google 公式テストID、Release は本番ID未設定なら「広告なしで安全に動作」する。

Ad Unit ID・署名・トランザクションID・ユーザーIDはこの文書やログに記録しない。

---

## 0. 前提（ユーザー作業・未完なら広告は表示されないだけで安全に動作）

### 0.1 AdMob 管理画面
- [ ] AdMob アカウント作成・お支払い情報
- [ ] Android アプリ登録（Package `jp.closetta.app`）→ **App ID（~形式）** を控える
- [ ] iOS アプリ登録（Bundle ID `jp.closetta.app`）→ **App ID（~形式）** を控える
- [ ] Ad Unit 作成（計4つ）:
  - [ ] Android バナー（アダプティブアンカー）
  - [ ] Android リワード（報酬: `ai_credit` × 1 に合わせる）
  - [ ] iOS バナー（アダプティブアンカー）
  - [ ] iOS リワード（報酬: `ai_credit` × 1 に合わせる）
- [ ] リワード Ad Unit の **SSV（サーバー側検証）を有効化**し、コールバックURLに
      `https://<project-ref>.supabase.co/functions/v1/admob-reward-ssv` を登録
- [ ] ストア公開後にアプリをストアと紐付け（審査対策）

### 0.2 app-ads.txt
- [ ] 開発者サイト（Play/App Store に登録した Developer Website）のルートに
      `app-ads.txt` を設置（AdMob 管理画面の案内どおり `google.com, pub-XXXX...` 1行）
- [ ] AdMob 側でクロール確認（反映まで最大24時間）

### 0.3 UMP（Google 同意管理・GDPR/US states）
- [ ] AdMob →「プライバシーとメッセージ」で GDPR メッセージを作成・公開
- [ ] 必要に応じて US states メッセージも作成
- [ ] ターゲット地域・「同意しない」選択肢の有無をポリシー担当と確認
- 実装済み: 起動時 `requestConsentInfoUpdate → loadAndShowConsentFormIfRequired → canRequestAds` 後に SDK 初期化。設定画面に「広告プライバシー設定」（UMP が必要と判定した地域のみ表示）。

### 0.4 ストア申告
- [ ] **Google Play**: データセーフティで広告ID・広告表示を申告 / 「広告を含む」フラグ ON
- [ ] **App Store**: App Privacy で Identifiers（広告目的）・トラッキングを申告 /
      ATT を使う旨をレビューノートに記載

### 0.5 ID・Secret の設定場所（Git にコミットしない）
Codemagic 環境変数:
- [ ] `ADMOB_ANDROID_APP_ID`（build.gradle.kts が manifestPlaceholders へ注入。未設定時は Google テスト App ID）
- [ ] `ADMOB_IOS_APP_ID`（ビルドスクリプトで PlistBuddy により `GADApplicationIdentifier` を差し替え。GIDClientID 注入と同パターン）
- [ ] `--dart-define ADMOB_ANDROID_BANNER_AD_UNIT_ID=...`
- [ ] `--dart-define ADMOB_ANDROID_REWARDED_AD_UNIT_ID=...`
- [ ] `--dart-define ADMOB_IOS_BANNER_AD_UNIT_ID=...`
- [ ] `--dart-define ADMOB_IOS_REWARDED_AD_UNIT_ID=...`
- [ ] Release ビルドは `--dart-define ADS_USE_TEST_IDS=false`（既定 true。Release では
      テストID・placeholder・形式不正のIDは自動拒否＝広告なしで安全）

Supabase（SSV 用）:
- [ ] migration `0023_admob_reward_ssv.sql` を適用
- [ ] Edge Function `create-ad-reward-session` をデプロイ（**Verify JWT: ON**）
- [ ] Edge Function `admob-reward-ssv` をデプロイ（**Verify JWT: OFF**。Google からの GET コールバックのため）
- [ ] `SUPABASE_SERVICE_ROLE_KEY` 等の既定 Secret が有効なこと（追加 Secret なし）

### 0.6 SKAdNetwork（iOS・リリース前必須）
- [ ] Info.plist の `SKAdNetworkItems` を **Google 公式ドキュメントの現行一覧に同期**
      （現状は Google 本体 `cstr6suwn9.skadnetwork` のみ。古い一覧を推測で追加しない）
- [ ] 同期日と参照URLをリリースノートに記録

---

## 1. 共通仕様（実装済み・変更しないこと）

- 広告配置は既存のまま: **ホームのバナー1枠 + リワード（AIクレジット+1）のみ**。
  インタースティシャルは v1 に存在しない（追加しない）。
- 中央ゲート `adsAllowedProvider`: plan 読込中/不明/Premium → 広告なし（プレースホルダーも出さない）
- Premium 化・復元・ログアウト時は広告を即 dispose
- リワード付与は **SSV のみ**（クライアントの onEarned では付与しない）:
  1. `create-ad-reward-session`（JWT）→ session_id（10分有効・1日20セッション上限）
  2. `customData=session_id` でリワード広告表示
  3. Google → `admob-reward-ssv`（ECDSA P-256 署名検証）→ `consume_ad_reward_session` RPC
  4. RPC は既存 `grant_reward_credit`（+1・24h期限・1日3回 UTC）を冪等に実行
- Debug は Google 公式テストID。Release は `resolveAdUnitId` がテストID/不正IDを拒否

---

## 2. Android 実機確認（A059）

Debug（テストID）:
- [ ] 初回起動: UMP フォーム（対象地域 or デバッグ地域設定時）→ 同意後に SDK 初期化
- [ ] Free: ホームにテストバナー表示（「Test Ad」ラベル）
- [ ] バナー読込失敗時に大きな空白が残らない
- [ ] リワード: 視聴完了 → 「広告の視聴を確認しています」→ クレジット +1（SSV 経由）
- [ ] リワード途中close → 付与されない・エラー文言表示
- [ ] 機内モードでリワード → 「広告を読み込めませんでした…」でクラッシュしない
- [ ] Premium 切替（またはmockでplan変更）→ バナー即消滅・リワード導線非表示
- [ ] ログアウト → 広告 dispose・再ログインで復帰

Release（本番ID設定後）:
- [ ] AdMob でテストデバイス登録（本番IDで自クリックしない・ポリシー違反防止）
- [ ] 本番バナー・本番リワード表示
- [ ] AdMob 管理画面の SSV コールバックログ / Supabase `admob_ssv_transactions` に `granted` 記録
- [ ] 同一 transaction_id 再送で二重付与されない（`duplicate`）
- [ ] 1日3回目のリワード後、4回目は付与されない（`daily_limit`・Google へは 200）

## 3. iOS 実機確認（TestFlight）

- [ ] UMP フォーム → （対象地域）同意後、**ATT ダイアログ**（オンボーディング完了後・notDetermined のみ・1回だけ）
- [ ] ATT 拒否でも広告表示（非パーソナライズ）・全機能利用可
- [ ] Free: テスト/本番バナー表示・失敗時に空白なし
- [ ] リワード視聴 → SSV 経由でクレジット +1
- [ ] Premium 購入（Sandbox）→ バナー即消滅
- [ ] 設定 →「広告プライバシー設定」（UMP必要地域のみ）でフォーム再表示
- [ ] `GADApplicationIdentifier` が本番 App ID に差し替わっていること（未差し替えだと起動時クラッシュの恐れがあるのはテストIDでなく**不正値**の場合のみ。テストIDのままなら動くが審査NG）

## 4. Supabase / SSV サーバー確認

- [ ] `ad_reward_sessions` / `admob_ssv_transactions` に RLS 有効・authenticated ポリシーなし
      （クライアントから直接読み書きできないこと）
- [ ] `create-ad-reward-session` を未認証で叩くと 401
- [ ] `admob-reward-ssv` に署名なし/不正署名 GET → 401・付与なし
- [ ] Edge Function ログに query 全文・署名・user_id が出ていない（requestId と outcome のみ）
- [ ] deno fmt / deno lint / deno test（ローカル deno 環境で実施）

## 5. リリース直前の最終確認

- [ ] `ADS_USE_TEST_IDS=false` でビルドされている
- [ ] 本番ビルドでテストIDが使われていない（Release は自動拒否だが、広告が「出ない」場合はID設定漏れを疑う）
- [ ] app-ads.txt 認証済み
- [ ] ストア申告（0.4）とアプリ実態が一致
- [ ] SKAdNetworkItems 同期済み（0.6）
- [ ] プライバシーポリシーに広告（AdMob）・ATT・UMP の記載
