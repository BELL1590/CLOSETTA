# ADR-001: CLOSETTA Ops の Web スタック

- 状態: 採用
- 日付: Phase OPS-1
- 決定者: 実装（Phase OPS-0 監査に基づく）

---

## 背景

CLOSETTA の運用者向け管理画面が必要になった。既存リポジトリを監査した結果:

- `package.json` は存在せず、**Node プロジェクトは 1 つもない**
  → 重複プロジェクトの問題は起きない。新設してよい。
- CI は `codemagic.yaml`（Flutter 用）のみ。`.github/` はない。
- `.gitignore` に `*.lock` があり、`!pubspec.yaml` の例外しかない
  → `yarn.lock` / `pnpm-lock.yaml` は **コミットされない**。
- Flutter 側の管理画面は残す方針のため、Ops は独立した配信物にする必要がある。

---

## 決定

`ops/` に以下のスタックで管理 Web を新設する。

| 領域 | 採用 | 理由 |
| --- | --- | --- |
| UI | React 19 | Supabase JS との実績、運用者向け内部ツールとして十分 |
| 言語 | TypeScript（strict） | Permission / Role を型で固定し、UI 側の取り違えを防ぐ |
| ビルド | Vite 7 | 静的配信のみで足りる。`VITE_` 接頭辞により秘密混入の境界が明確 |
| ルーティング | react-router 7 | Route Guard を宣言的に書ける |
| Server state | @tanstack/react-query 5 | ログアウト時に `queryClient.clear()` で全キャッシュ破棄できる |
| Schema 検証 | zod 4 | RPC の戻り値を境界で検証し、想定外の値を UI に流さない |
| Supabase | @supabase/supabase-js 2 | Auth・MFA（TOTP）・PostgREST を 1 つで扱える |
| テスト | Vitest 3 + @testing-library/react | Vite と同一設定で動く |
| Lint | ESLint 9（flat config）+ typescript-eslint | 追加設定が少ない |
| Package Manager | **npm**（`package-lock.json`） | `.gitignore` の `*.lock` により `yarn.lock` / `pnpm-lock.yaml` が追跡されない。lockfile をコミットする要件を満たせるのは npm のみ |

CSS フレームワークは入れず、`ops/src/styles.css` の素の CSS で書く。
運用者向けの画面数が少なく、依存を増やす利点が小さいため。

---

## 検討した代替案

| 案 | 却下理由 |
| --- | --- |
| Next.js | サーバー側実行環境が増え、`service_role` を置ける場所ができてしまう。「ブラウザに service_role を置かない」を構造で保証したいので、**サーバーを持たない静的配信**を選ぶ |
| Flutter Web で管理画面を作る | 既存 Flutter アプリと同一バンドル・同一設定になり、利用者向けアプリと管理画面の境界が曖昧になる。Supabase の TOTP MFA API も Web で扱いづらい |
| 管理画面を作らず Supabase Dashboard 運用 | Role 分離・監査ログ・非エンジニア運用ができない |
| pnpm / yarn | `.gitignore` の `*.lock` により lockfile が追跡されない。`.gitignore` を書き換えると Flutter 側の意図に触れるため避けた |

---

## 影響

- リポジトリに Node 依存が入る（`ops/node_modules` は ignore）。
- Flutter 側のビルド・テストには影響しない（`ops/` は Dart の解析対象外）。
- `ops/README.md` に `install / dev / typecheck / lint / test / build` を記載する。

---

## 制約（守り続けること）

1. `service_role` を `ops/` のどこにも書かない。`VITE_` 接頭辞を付けない。
2. Ops はサーバーを持たない。秘密が要る処理は Supabase 側へ寄せる。
3. ダークモードは入れない。色だけで状態を表さない。
4. Desktop first（1280px 主対象 / 1024px でも操作可能）。
