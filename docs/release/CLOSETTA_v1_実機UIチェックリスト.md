# CLOSETTA v1 実機UIチェックリスト

対象: CLOSETTA / クローゼッタ v1
作成Phase: UI-8（コミット `51d1fe6` 以降）
用途: リリース前の実機確認。自動テスト（701件超）でカバー済みの項目は
「自動テスト済み」と記載し、実機でしか確認できない項目を中心に列挙する。

記入ルール:

- 結果は `OK / NG / 未確認` を記入する
- NG の場合は「再現手順」「スクリーンショット名」を必ず残す
- 修正した場合は「修正コミット」と「再確認結果」を記入する
- スキンは standard と CLOSETTA Rose の両方で確認する（指定がある行のみ）

---

## 共通情報（実施ごとに記入）

| 項目 | Android | iOS |
| --- | --- | --- |
| 端末 | A059 |  |
| OS | Android 16 |  |
| ビルド番号 |  |  |
| 確認者 |  |  |
| 確認日 |  |  |

---

## 1. Android 実機チェック（A059 / Android 16 / arm64）

推奨コマンド:

```bash
flutter devices
flutter run -d <A059_DEVICE_ID>
flutter build apk --release   # Release相当確認
```

### 1.1 起動・認証

| # | 確認項目 | スキン | 結果 | メモ / 再現手順 / SS名 |
| --- | --- | --- | --- | --- |
| A-01 | cold start でクラッシュ・白画面なし（Splash → 遷移） | 両方 |  |  |
| A-02 | Googleログイン成功（実 Supabase 接続時） | 両方 |  |  |
| A-03 | Googleログインをキャンセル → 落ちない・Roseは控えめ案内 | Rose |  |  |
| A-04 | メール新規登録 → 確認メール案内（Rose）/ 再送 | Rose |  |  |
| A-05 | パスワード再設定メールが届く・Deep Link で戻れる | 両方 |  |  |
| A-06 | オンボーディング完了 → Home へ（再起動で再表示されない） | 両方 |  |  |

### 1.2 メイン画面・操作

| # | 確認項目 | スキン | 結果 | メモ |
| --- | --- | --- | --- | --- |
| A-10 | Home / Closet / コーデ / 設定のタブ遷移（診断タブが無い） | 両方 |  |  |
| A-11 | アイテム登録：カメラ撮影 → 保存 → 一覧反映 | 両方 |  |  |
| A-12 | アイテム登録：ギャラリー選択 → AIタグ付け（実環境のみ） | 両方 |  |  |
| A-13 | アイテム編集 → 画像変更 → 詳細・一覧に新画像反映 | 両方 |  |  |
| A-14 | アイテム詳細 → 今日着た → 着用記録 → 回数/最終着用が更新 | Rose |  |  |
| A-15 | 購入メモ追加 / 編集 / 削除 / ステータス変更 | Rose |  |  |
| A-16 | AIコーデ生成 → 結果表示 → もう1案（クレジット残数表示） | 両方 |  |  |
| A-17 | 共有カード → OS共有シートが開く → キャンセルしても落ちない | 両方 |  |  |
| A-18 | 共有画像に個人情報・URL・内部IDが写っていない（画像を目視） | 両方 |  |  |
| A-19 | Paywall：価格が「取得できませんでした」表示・スタブ明示 | 両方 |  |  |
| A-20 | 設定：テーマカラー5色切替 → 再起動しても復元 | 両方 |  |  |
| A-21 | 設定：スキン4種切替（Rose⇄standard 即時反映・State破綻なし） | - |  |  |
| A-22 | ログアウト → ログイン画面へ（Roseは確認ダイアログ） | Rose |  |  |

### 1.3 端末依存（実機でしか確認できない）

| # | 確認項目 | 結果 | メモ |
| --- | --- | --- | --- |
| A-30 | キーボード表示中もフォーム保存CTAに到達できる |  |  |
| A-31 | 戻るジェスチャー / 3ボタンナビ両方で不正な二重popなし |  |  |
| A-32 | パンチホール・ステータスバーと AppBar が重ならない |  |  |
| A-33 | ホームインジケーター/ナビバーと Bottom CTA が重ならない |  |  |
| A-34 | 画面回転（対応時）でクラッシュしない |  |  |
| A-35 | OSフォントサイズ最大でも主要操作が可能（textScale 1.3 相当以上） |  |  |
| A-36 | 画像グリッドを高速スクロールしてもカクつき・メモリ急増なし |  |  |
| A-37 | Release build（apk --release）で上記スモークを一巡 |  |  |

---

## 2. iOS / TestFlight チェック（Codemagic ビルド）

Windows 開発環境のため、iOS は Codemagic → TestFlight で確認する。

前提（ユーザー側作業）:

- Codemagic 環境変数（IOS_GOOGLE_CLIENT_ID ほか google_oauth グループ）設定済み
- Apple Developer で Sign in with Apple capability 有効
- Supabase Apple / Google プロバイダ設定済み

### 2.1 認証（iOS固有）

| # | 確認項目 | 結果 | メモ / SS名 |
| --- | --- | --- | --- |
| I-01 | TestFlight ビルドが起動する（cold start） |  |  |
| I-02 | Sign in with Apple 成功（初回：氏名が保存される） |  |  |
| I-03 | Apple ログイン2回目以降も成功（氏名nullでも正常） |  |  |
| I-04 | Google ログイン成功（GIDClientID 注入済みビルド） |  |  |
| I-05 | Google / Apple キャンセルで落ちない |  |  |

### 2.2 表示・操作（iOS固有）

| # | 確認項目 | スキン | 結果 | メモ |
| --- | --- | --- | --- | --- |
| I-10 | iPhone SE 相当（小画面）で主要画面に overflow なし | 両方 |  |  |
| I-11 | Dynamic Island / ノッチと AppBar が重ならない | 両方 |  |  |
| I-12 | ホームインジケーターと Bottom CTA / FAB が重ならない | 両方 |  |  |
| I-13 | BottomSheet（共有・地域・カラー・スキン）が SafeArea 内 | Rose |  |  |
| I-14 | Dialog（削除・ログアウト・退会2段階）が操作可能 | Rose |  |  |
| I-15 | キーボード表示中の入力・保存（認証/アイテム/メモ） | 両方 |  |  |
| I-16 | スワイプバックで不正な二重popなし | 両方 |  |  |
| I-17 | Dynamic Type 拡大（アクセシビリティサイズ）で主要操作可能 | 両方 |  |  |
| I-18 | OS共有シート（共有カード）動作・キャンセル安全 | 両方 |  |  |
| I-19 | VoiceOver で主要CTA・画像・選択状態が読み上げられる | Rose |  |  |

---

## 3. 自動テスト済み項目（実機での再確認は任意）

以下は Widget/Unit テストで継続検証されている（`flutter test` 全件パス）。

- 320px 幅 × textScale 1.3 での主要10ルートの overflow なし（standard / Rose）: `test/ui_audit_smoke_test.dart`
- compact / soft の保存済み値・未知値 standard フォールバック: 同上・`design_theme_cache_test.dart`
- 診断3種・金額分析のルート直打ち/Deep Link 拒否: `test/diagnosis_hidden_v1_test.dart`
- 着用単価の全スキン非表示: `test/cost_per_wear_hidden_test.dart`
- v1 禁止文言（無制限・固定価格等）のソースガード: `test/v1_wording_guardrail_test.dart`
- 各 Rose 画面の表示・操作・多重実行防止: `test/rose_*_test.dart`
- 共有カードの個人情報・URL・QR 非掲載: `test/share_card_flow_test.dart`
- 管理者メニューは Phase OPS-MIGRATE-ADMIN で撤去済み
  （設定画面に管理者向け項目は存在しない。管理操作は CLOSETTA Ops Web のみ）

---

## 4. NG記録・修正トラッキング

| # | 画面 | 事象 | 再現手順 | SS名 | 優先度 | 修正コミット | 再確認 |
| --- | --- | --- | --- | --- | --- | --- | --- |
|  |  |  |  |  |  |  |  |
