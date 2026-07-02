# CLOSETTA スキル構成

## CLOSETTA 固有スキル（自作）

| スキル | 用途 |
|---|---|
| `closetta-guardrails` | v1 禁止事項（EC/WebView/フリマ/顔診断等）の混入防止チェック |
| `flutter-app-dev` | Flutter 実装の進め方（構成・状態管理・テスト） |
| `supabase-migration-rls` | スキーマ変更・RLS・Storage の安全な追加 |
| `edge-function-ai` | Edge Functions での AI 呼び出し実装 |
| `plan-credit-limits` | Free/Premium・AIクレジットの課金マトリクス |
| `weather-outfit-rules` | 天気連動コーデルールと AI 出力検証 |

## Vendored: Matt Pocock skills（MIT License）

出典: <https://github.com/mattpocock/skills>（`MATT_POCOCK_SKILLS_LICENSE` 参照）

| スキル | 種別 | 用途 |
|---|---|---|
| `tdd` | model-invoked | red→green のテスト駆動ループ（+ tests.md / mocking.md） |
| `diagnosing-bugs` | model-invoked | 再現→最小化→仮説→計測→修正の診断ループ |
| `dual-axis-review` | user-invoked | Standards / Spec の2軸並列コードレビュー（原名 `code-review`） |
| `codebase-design` | model-invoked | 深いモジュール設計の語彙（+ DEEPENING / DESIGN-IT-TWICE） |
| `domain-modeling` | model-invoked | ドメイン用語・ADR の整備（CONTEXT.md 運用） |
| `prototype` | model-invoked | 設計判断のための使い捨てプロトタイプ |
| `grill-me` / `grill-with-docs` / `grilling` | user/model | 計画・設計を質問攻めで固めるインタビュー |
| `handoff` | user-invoked | 会話を引き継ぎドキュメントに圧縮（長セッション対策） |
| `writing-great-skills` | reference | スキル自体の書き方リファレンス |

### ローカルパッチ（原本からの変更点）

1. `code-review` → `dual-axis-review` にリネーム（Claude Code 組み込みの `/code-review` と衝突するため）。
2. `dual-axis-review`：issue tracker 前提の記述を、本リポジトリの「フェーズ指示書（docs/ 配下）を Spec 源にする」運用へ差し替え。
3. `diagnosing-bugs`：未導入の `/improve-codebase-architecture` への参照を `codebase-design` へ変更。

### 未導入（理由）

`triage` / `to-issues` / `to-prd` / `setup-matt-pocock-skills` / `ask-matt` / `improve-codebase-architecture` / `teach`
— issue tracker 運用が前提、または本リポジトリの開発フロー（フェーズ指示書駆動・ソロ開発）に合わないため。必要になれば同手順で追加可。
