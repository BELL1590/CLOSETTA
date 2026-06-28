# CLOSETTA Phase 5 タスク

## 目的

オンラインで構築したコードを、ローカル/実機で動かせる状態に近づける。
本番公開はしない。開発者が動作確認できる状態を作る。

## このリポジトリでできたこと（ツールチェーン非依存）

- [x] リポジトリ状態の確認・実装/未実装の棚卸し
- [x] 静的整合チェック（import / プロバイダ / リポジトリ・サービスのメソッド存在）
- [x] pubspec を §5.3 の最低限セットへ整理（shared_preferences 追加）
- [x] 追加 Unit Test（cost_analysis_service / closet_diagnosis_service）
- [x] docs 整備（LOCAL_SETUP / QA_CHECKLIST / RELEASE_PREP / 本ファイル）
- [x] README に Phase 5（起動・テスト・未実装・公開前作業）追記

## ローカルで実施する確認（要 Flutter/Supabase CLI）

> この開発環境にはツールチェーンが無いため未実行。下記は LOCAL_SETUP / QA_CHECKLIST 参照。

- [ ] `flutter pub get` / `flutter analyze` / `flutter test`
- [ ] `flutter run`（.env 空ならモック、設定済みなら Supabase 接続）
- [ ] `supabase db reset`（0001-0004 適用）/ バケット3種
- [ ] Auth（登録/ログイン/ログアウト）と users 自動作成
- [ ] RLS（他人データ不可視）/ Storage アップロード
- [ ] Edge Functions（serve / deploy / Flutterから6関数呼び出し）

## 完了条件（§18）の現状

| 条件 | 状態 |
|---|---|
| pub get / analyze / test が通る | 要ローカル（コードは整合確認済み） |
| 起動・Auth・Onboarding・Home・登録・画像・Closet | 実装済み（要ローカル確認） |
| AI mock Function 呼び出し・保存・WearLog反映 | 実装済み |
| PurchaseMemo / 買い物前チェック / Diagnosis / ShareCard | 実装済み |
| Free制限・Paywall・Reward広告モック | 実装済み |
| RLSで他人データ不可視 / APIキー非混入 | RLS実装・キー非混入を確認 |
| README / docs 更新 | 完了 |
| EC/WebView/フリマ/顔診断/パーソナルカラー無し | 確認済み |

## 既知の制約 / TODO

- ツールチェーン不在のため実行系（analyze/test/run/supabase）は未検証
- `DropdownButtonFormField(value:)` は Flutter 新版で非推奨warning（3.29では有効）
- 画像圧縮・EXIF除去は `image_utils` の TODO（セキュリティ/プライバシー：本番前必須）
- reward_unlock_service のテストは MockData 単一状態依存のため未追加

## Phase 6 に残すもの

- AI / Weather Provider の本番接続（OpenAI/Gemini, Open-Meteo/WeatherAPI）
- RevenueCat / AdMob 本番接続
- 共有カード画像生成の作り込み
- 利用規約・プライバシーポリシー本文、ストア掲載素材
- クローズドテスト準備
