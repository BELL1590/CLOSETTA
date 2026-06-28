# CLOSETTA Phase 5.5 実行検証結果

実施環境：Ubuntu 24.04 / Flutter 3.44.4 (stable) / Dart 3.12.2（ヘッドレスCI）

## 実行したコマンドと結果

| コマンド | 結果 |
|---|---|
| `flutter pub get` | ✅ 成功（129 依存解決） |
| `flutter analyze` | ✅ **No issues found!**（error/warning/info すべて0） |
| `flutter test` | ✅ **28/28 passed**（ユニット27 + 起動スモーク1） |
| `flutter run` | ⚠️ 実機/エミュレータ/Chrome/Linux-desktop が無く**実行不可**。代わりに起動スモークテストで検証 |
| `flutter doctor` | Flutter ✓ / Connected device ✓ / Android SDK ✗・Chrome ✗・Linux toolchain ✗ |

## 発生したエラーと修正

### A. テスト失敗（実装バグ）→ 修正
- `closet_diagnosis_service_test` の小物数が不一致（期待2/実際1）。
  原因は `CategoryConstants.accessoryCategories` に **靴が含まれていない**こと。
  仕様 §19.1（小物数＝靴/バッグ/小物/雨具/防寒具）に合わせ **靴を追加**。→ テスト合格。

### B. analyze の info/warning（15→0）→ すべて解消
- `DropdownButtonFormField(value:)` → `initialValue:`（category_selector / onboarding）
- `SwitchListTile(activeColor:)` → `activeThumbColor:`（ai_outfit / weather_tag_selector / settings ×3）
- 未使用 import 削除（splash の auth_repository、ai_outfit の foundation）
- 不要な `!`（purchase_memo）、`final`→`const`（category_filter_bar / purchase_memo / home の Row）
- `use_super_parameters`（app_error の AuthRequiredError）
- `anonKey` 非推奨 → TODO(phase6) コメント + `ignore` で保留（従来 anon JWT キー継続利用）
- `environment.flutter` を `>=3.33.0` に引き上げ（initialValue / activeThumbColor 採用のため）

## 起動スモークテスト（flutter run 代替）

`test/app_smoke_test.dart`：モックモードで `ClosettaApp` を起動し、
Splash → Home 遷移、ボトムナビ5タブの描画を確認。→ 合格。
（`.env` 空のため `Env.useMock=true`、ネットワーク無しで MockData を表示）

## 未解決 / 既知の制約

- `flutter run` 実機確認はローカル（Android/iOS 実機 or エミュレータ）が必要
- Supabase 実接続（Auth/RLS/Storage/Edge Functions 疎通）はプロジェクト + CLI が必要で本環境では未実施
- 画像圧縮・EXIF除去は `image_utils` の TODO（本番前必須）
- `dart:io` 利用のため `flutter build web` は非対象（iOS/Android 向け）

## Phase 6 へ進めるか：✅ 進める

Phase 6 着手条件（§18）に対する判定：
- アプリ起動 ✅（スモーク）/ 重大コンパイルエラー無し ✅（analyze 0）
- テスト合格 ✅（28/28）/ 秘密鍵が Flutter 側に無い ✅（.env は URL/anon のみ）
- v1範囲外機能の混入無し ✅
- Auth/登録/Home/Closet/AIOutfit のコードは整合（実接続確認はローカルで実施）

→ **Phase 6（実Provider接続準備・課金/広告・規約・ストア準備）へ進行可能。**
ただし実機・Supabase実接続の手動QAは並行して実施すること。
