# CLOSETTA AI Gateway テスト計画（OPS-6）

作成: Phase OPS-6

> **このフェーズでは自動テストを実行していない。**
> テストコードは追加・更新済み。実行は `flutter test` / `npm test` を
> 別途走らせること。
> **Supabase 本番適用・Edge Deploy・実 AI 切り替えは未実施。**

---

## 1. 実行したもの

```bash
dart format .
flutter analyze                 # No issues found
cd ops && npm run typecheck     # 成功
cd ops && npm run lint          # 成功（警告 0）
cd ops && npm run build         # 成功
```

Build 成果物を API Key 値 / `service_role` / JWT / Prompt / 実 User ID で
走査し、0 件であることを確認する（§6）。

## 2. 実行していないもの

```bash
flutter test
npm test
Supabase 本番接続
Gemini 実 API 呼び出し
Smoke Test
Model 切り替え
Kill Switch の本番操作
```

---

## 3. Backend（コードで担保している内容）

| # | 観点 | 担保 |
| --- | --- | --- |
| B1 | disabled では Provider を呼ばない | Edge が Runtime Config 直後に return |
| B2 | disabled 判定は Credit 消費より前 | `ai-outfit` の処理順（4 → 8） |
| B3 | disabled では画像を送らない | `ai-image-tagging` の disabled 判定が入力検証より前 |
| B4 | Fallback は最大 1 回 | `planAiAttempts()` が `slice(0, 2)` |
| B5 | Provider Call は合計 2 回まで | `max_provider_attempts` の CHECK（1〜2）+ Edge の plan |
| B6 | 401 / 403 で Fallback しない | `FALLBACK_ELIGIBLE_CODES` に含めない |
| B7 | 429 / 5xx / timeout で Fallback | 同 Set に含める |
| B8 | Credit が二重消費されない | `consume_ai_credit` は Attempt ループの外で 1 回 |
| B9 | 全 Attempt 失敗時のみ返却 | ループ終了後に `refund` |
| B10 | Prompt / 画像 / User ID を保存しない | `ai_provider_request_logs` に列が無い |
| B11 | Secret を保存しない | `ai_model_catalog` に Key / Endpoint の列が無い |
| B12 | Request Hash が SHA-256 | `ai_request_logs_hash_format` の CHECK |
| B13 | 単価未設定なら推定コストは NULL | `record_ai_request_log()` の条件分岐 |
| B14 | Version / Rollback | `ai_route_versions` は追記のみ。Rollback は新 Version |
| B15 | Kill Switch | `disable_ops_ai_feature` / `enable_ops_ai_feature` / `disable_all_ops_ai_features` |
| B16 | AAL2 / Permission / RLS | `ai_require()` → `has_admin_permission()`。生ログは SELECT ポリシー無し |
| B17 | Smoke Rate Limit | `check_ai_smoke_rate_limit()`（5 分 / 30 回） |
| B18 | 未検証 Model を active にしない | `set_ops_ai_model_status` が `verified_at` を要求 |
| B19 | Provider 失敗で辞書を消さない | `update-trend-dictionary` に delete が無い |

---

## 4. Flutter テスト（`test/ai_gateway_guardrail_test.dart` ほか）

| # | 観点 |
| --- | --- |
| F1 | `AI_TEMPORARILY_UNAVAILABLE` が `AiTemporarilyUnavailableError` になる |
| F2 | `AiTemporarilyUnavailableError` が `LimitReachedError` **ではない**（Paywall へ誘導しない） |
| F3 | 503 が `AiTemporarilyUnavailableError` になる |
| F4 | `AI_TIMEOUT` / 504 が `AiTimeoutError` になる |
| F5 | `AI_PROVIDER_ERROR` の message が固定文言になる（サーバー文言をそのまま出さない） |
| F6 | 画像タグ付けでも 503 が上限エラーにならない |
| F7 | 固定文言に Provider / Model / HTTP ステータスが含まれない |
| F8 | Edge Function に disabled → Credit の順序があること（ソース走査） |
| F9 | Edge Function が Prompt / base64 / User ID をログへ渡していないこと |

---

## 5. Ops テスト（`ops/tests/aiContent.test.ts`）

| # | 観点 |
| --- | --- |
| O1 | 取得失敗時に 0 を表示しない（`metricText(null)` が `-`） |
| O2 | 母数 0 のとき比率が `-` |
| O3 | 単価未設定で「推定コストを計算できません」 |
| O4 | コスト表記が「推定コスト」で、「実請求額」「確定請求」を含まない |
| O5 | 確認入力が `停止` / `再開` / `AI停止` / `切替` / `復元` |
| O6 | ページのソースに Secret / Prompt / 画像 / User ID の表示が無い |
| O7 | Route の Issue コードが日本語ラベルへ変換される |
| O8 | Health の理由コードが日本語ラベルへ変換される |
| O9 | 障害・通知リンクが `/incidents/new` と `/notifications/new` の固定 |
| O10 | `appMeta` の migration 番号が `0036` |

---

## 6. Build 成果物の走査

```bash
cd ops && npm run build
grep -RIn "service_role" dist/ | wc -l          # 0
grep -RIn "AIza" dist/ | wc -l                  # 0（Google API Key の接頭辞）
grep -RIn "eyJhbGciOi" dist/ | wc -l            # 0（JWT）
grep -RIn "GEMINI_API_KEY" dist/ | wc -l        # 0
```

Prompt・実 User ID は Ops のソースに存在しないため、走査対象の文字列自体が無い。

---

## 7. 本番前に必要な確認（未実施）

1. Supabase 本番へ 0036 を適用する
2. Edge Function を 5 つデプロイする
3. `AI_OPS_CRON_TOKEN` を設定し `maintain-ai-ops-data` の Cron を組む
4. 各 Model のメタデータ確認 → スモークテストを成功させる
5. Model を稼働可へ昇格させる
6. 単価を登録する（推測値は入れない）
7. ルーティングを切り替え、実 AI で動作を確認する
8. Kill Switch の停止・再開を検証環境で確認する
9. `flutter test` / `npm test` を実行する
