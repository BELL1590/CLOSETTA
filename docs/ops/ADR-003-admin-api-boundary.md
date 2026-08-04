# ADR-003: Admin API 境界（Edge Function か RPC か）

- 状態: 採用
- 日付: Phase OPS-1
- 関連 migration: `supabase/migrations/0028_ops_admin_rbac_audit.sql`

---

## 背景

実装指示書 §9 は「今回最低限追加」として次を挙げている。

```text
ops-admin-context
ops-admin-audit-list
ops-admin-session-info
```

同時に「既存 RPC だけで安全に実現できる場合は不要な Edge Function を増やさない」
とも書かれている。監査の結果、既存 Edge Function は 24 個あり、
そのすべてが「外部 API を叩く」「service_role が必要」「署名検証が必要」の
いずれかの理由を持っていた。

---

## 決定

**今回の 3 つの用途に新規 Edge Function は追加しない。**
すべて Postgres の security definer RPC + RLS で実装する。

| 指示書の名前 | 実装 | 理由 |
| --- | --- | --- |
| `ops-admin-context` | `rpc/get_current_admin_context()` | 必要なデータは `admin_users` と `auth.jwt()` のみ。外部 API も service_role も要らない |
| `ops-admin-audit-list` | `admin_audit_logs` への SELECT（RLS が `has_admin_permission('audit.read')` を要求） | ページネーション・絞り込みは PostgREST の `range` / `eq` / `gte` で足りる。Edge Function を挟むと権限判定が二重定義になり、片方が古くなる |
| `ops-admin-session-info` | クライアント側の `supabase.auth.getSession()` + `get_current_admin_context()` の `aal` / `serverTime` | セッション情報はブラウザが既に持っている。サーバー側で追加取得する意味がない |

追加した RPC:

| RPC | 権限 | 返すもの |
| --- | --- | --- |
| `get_current_admin_context()` | 管理者かつ有効（AAL1 でも可） | userId / displayName / role / isActive / aal / mfaRequired / permissions / serverTime |
| `has_admin_permission(key)` | authenticated | boolean（AAL2 必須） |
| `current_admin_aal()` | authenticated | `aal1` / `aal2` / `unknown` |
| `log_admin_audit(...)` | 管理者かつ有効 | 挿入した監査ログの id |
| `get_ops_dashboard_summary()` | `dashboard.read` | 件数のみ（PII なし） |

---

## Edge Function を使う条件（今後の判断基準）

次のいずれかに当てはまる時だけ Edge Function を追加する。

1. `service_role` が必要（RLS を跨ぐ横断集計・他ユーザーの行への書き込み）
2. 外部 API を叩く（FCM / RevenueCat / AI / 天気）
3. Webhook 署名検証が必要
4. 秘密（Supabase Secrets）を読む必要がある
5. リクエスト元 IP など、DB からは取れない情報が必要

後続 Phase で必要になる例:

| 機能 | Edge Function が必要か | 理由 |
| --- | --- | --- |
| 管理者の追加・Role 変更（`admin.manage`） | **必要** | 他ユーザー行への書き込み＝ service_role |
| Push 配信（OPS-NOTIFY） | 既存 `enqueue-admin-broadcast-notification` を使う | 追加不要 |
| 返金実行 | **必要** | 外部 API（RevenueCat / ストア） |
| AI ルーティング変更 | **必要** | Supabase Secrets の書き換え |
| FAQ / Ticket 閲覧 | 不要 | RLS + Permission で足りる |

---

## ブラウザから直接書き込まないもの（§9）

`admin_users` / Role 割当 / `admin_audit_logs` / Feature Flag / Push Broadcast /
Refund / AI Provider 設定。

実装上の担保:

| 対象 | 担保 |
| --- | --- |
| `admin_users` | insert/update/delete ポリシーなし（`0016` から継続） |
| `admin_permissions` / `admin_role_permissions` | RLS 有効・ポリシーなし。`authenticated` から全権限 revoke |
| `admin_audit_logs` | SELECT ポリシーのみ。`authenticated` へは `grant select` のみ。書き込みは `log_admin_audit()`（definer）か service_role |
| Feature Flag | Dart のコンパイル時定数。DB にも API にも存在しない |
| Push Broadcast | 既存 Edge Function のみ。Ops は触らない |
| Refund / AI Provider | 今回未実装 |

---

## 監査ログの記録経路

```text
Ops（ブラウザ）
  → rpc/log_admin_audit(action, result, ...)
      ├─ auth.uid() から actor と actor_role を決める（クライアント指定不可）
      ├─ result は success / failure / denied のみ
      ├─ action は `^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$` のみ
      ├─ assert_no_sensitive_text() でメール形 / JWT 形 / service_role を拒否
      └─ aal は auth.jwt() から自動で入れる
  → admin_audit_logs へ INSERT
```

`ip_hash` は **RPC の引数にしない**。ブラウザは自分の送信元 IP を正しく
決められず、値を詐称できるため、偽の情報が監査ログへ入る方が有害である。
Cloudflare / Edge Function 経由で入れる設計は後続 Phase で検討する
（カラムは仕様どおり確保済み）。

---

## 影響

- Edge Function の数は 24 のまま増えない（デプロイ・Secret 管理の負荷が増えない）。
- 権限判定が `has_admin_permission()` の 1 か所に集約される。
- 監査ログの絞り込み・ページネーションは PostgREST の機能に依存する。
