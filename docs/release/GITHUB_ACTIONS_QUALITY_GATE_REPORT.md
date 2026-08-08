# CLOSETTA GitHub Actions 品質ゲート 実走レポート（OPS-HARDEN-2）

実行日: 2026-08-08
Repository: `BELL1590/CLOSETTA`
Branch: `claude/new-session-do2yk2`
Workflow: `.github/workflows/quality-gates.yml`

> OPS-HARDEN-1 で Workflow を追加したが、実 Run は未確認のままだった。
> このレポートで **実際に走らせて 3 Job すべて green** になるまでを記録する。

---

## 1. 結果

### Run #3 — `ab1de8e69761e3ac0af81f8f404836c9ac3c8fa6`

https://github.com/BELL1590/CLOSETTA/actions/runs/31235042851

（最終 HEAD `a517aae` の Run #4 も 3 Job green:
https://github.com/BELL1590/CLOSETTA/actions/runs/31235387870 ）

| Job | 結果 | 所要 |
| --- | --- | --- |
| Flutter (format / analyze / test) | **success** | 5 分 22 秒 |
| Ops Web (typecheck / lint / test / build) | **success** | 59 秒 |
| Edge Functions (deno check) | **success** | 1 分 10 秒 |

**3 / 3 green。** `continue-on-error` は使っていない。
skip した Job / Step は無い（失敗による skip も無い）。

Step 単位でもすべて success。

```text
Flutter:
  flutter pub get                     success
  dart format（差分があれば失敗）     success
  flutter analyze                     success
  flutter test                        success  → 🎉 1639 tests passed.

Ops:
  npm ci                              success
  typecheck                           success
  lint                                success
  test                                success
  build                               success

Edge:
  deno check（全 Edge Function）      success
```

---

## 2. Run 履歴（隠さず記録する）

| Run | Commit | Run の結論 | 備考 |
| --- | --- | --- | --- |
| #1 | `9c9a1b3` | success | OPS-HARDEN-1 の Base。Workflow 追加直後の初回 Run |
| #2 | `42fb290` | cancelled | Ops Job が **failure**（§3）。残り 2 Job は Run #3 開始時に `concurrency` で打ち切られたため、Run 全体の結論は `cancelled` |
| #3 | `ab1de8e` | **success** | #2 の原因を修正した Run。3 Job green |
| #4 | `a517aae` | **success** | このレポートを追加した最終 HEAD。3 Job green |

**最終 HEAD `a517aae` で 3 Job green。**

---

## 3. CI 失敗の原因特定（Run #2）

**ローカルは green なのに CI だけ落ちた。** 原因を特定して修正した。

### 3.1 症状

```text
tests/edgeFunctionConfig.test.ts(53,7):
  error TS2322: Type 'string | undefined' is not assignable to type 'string'.
```

### 3.2 原因

`tsconfig` の `noUncheckedIndexedAccess` により、正規表現のキャプチャ群
`header[1]` は `string | undefined` になる。これを `string` として扱っていた。

**ローカルで気付けなかった理由が本質。**
`npm run typecheck` は `tsc -b`（incremental build）で、
`.tsbuildinfo` が残っているとプロジェクトを「変更なし」と判定して
新規テストファイルを型検査せずに終わる。**偽の green だった。**

CI は `npm ci` 後のクリーンな状態なのでキャッシュが無く、正しく落ちた。

### 3.3 再現方法

```bash
cd ops
npx tsc -b --force --pretty false   # キャッシュを無視して全再検査
```

### 3.4 修正

`header?.[1]` で受けて `undefined` を弾いてから使うようにした
（`ab1de8e`）。テストの削除・skip・期待値の緩和はしていない。

### 3.5 教訓

**ローカルの `npm run typecheck` が通っても型検査済みとは限らない。**
新しいファイルを追加したときは `tsc -b --force` で確認する。

---

## 4. ローカルと CI の一致

| 項目 | ローカル | CI (Run #3) |
| --- | --- | --- |
| Flutter test | 1639 pass / 0 fail / 0 skip | **1639 tests passed** |
| Flutter analyze | No issues found! | success |
| dart format | 差分なし（345 ファイル） | success |
| Ops test | 537 pass / 0 fail / 0 skip | success |
| Ops typecheck / lint / build | success | success |
| Edge `deno check` | 48 / 48 | success |

Flutter は CI と同じ **3.44.8** をローカルにも入れて実行したため、
テスト件数が一致している。

DB の Fresh 適用と権限回帰テストは CI に入れていない（§6）。

---

## 5. Workflow の変更点

`workflow_dispatch:` トリガーを追加しただけ。

```yaml
on:
  push:
    branches: ['**']
  pull_request:
  workflow_dispatch:
```

既存の `push` / `pull_request` は削除していない。
今回の Run は `push` イベントで発火している。

---

## 6. CI セキュリティ（指示書 §12）

Quality Gate 専用で、本番へ触れる要素を持たない。

| 確認項目 | 結果 |
| --- | --- |
| `secrets.*` の参照 | **0 件** |
| `permissions` | `contents: read` のみ（write なし） |
| deployment job | **なし** |
| `supabase link` / `db push` / `functions deploy` | **なし** |
| artifact upload（`.env` を含む） | **なし** |
| production endpoint への接続 | **なし** |
| production Supabase への接続 | **なし** |
| `continue-on-error` | **0 件**（コメント中の言及 1 行のみ） |

Ops の `build` は Secret 無しで通る（`VITE_SUPABASE_*` が無ければモック表示）。

DB を CI で立てていないため、Supabase の認証情報も一切要らない。

---

## 7. CI に入れていないもの

| 検証 | 実行場所 | 理由 |
| --- | --- | --- |
| migration Fresh 適用（0001〜0039） | ローカル | PostgreSQL サービスの用意が必要。今 Phase の範囲外 |
| DB 権限回帰テスト | ローカル | 同上 |
| `supabase db lint` | ローカル | `plpgsql_check` 拡張が必要 |

いずれも `supabase/tests/local_harness/run_db_checks.sh` で再現できる。
CI へ載せるかどうかは STAGING-1 以降で判断する。

---

## 8. 未実施

- Staging / 本番 Supabase への接続（**していない**）
- Edge Function の Deploy（**していない**）
- RevenueCat / Gemini / FCM / APNs（**接続していない**）
- App Store / Google Play（**操作していない**）
- 実端末 E2E（**未実施**）

**本番公開: BLOCKED**
