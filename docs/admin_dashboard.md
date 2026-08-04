> **【Phase OPS-MIGRATE-ADMIN で撤去済み】**
> この文書が説明する Flutter アプリ内の管理ダッシュボード
> （`AdminDashboardScreen` / `/settings/admin` / 設定の管理者メニュー）は
> **削除された**。管理操作は Cloudflare Access + Supabase Auth + TOTP AAL2 +
> RBAC で保護された **CLOSETTA Ops Web（`ops/`）からのみ**行う。
>
> Backend（`admin_users` / `is_admin()` / `admin-dashboard-summary`）は
> Ops の土台として残っている。`admin-dashboard-summary` は
> `has_admin_permission('dashboard.read')`（AAL2 必須）を要求する。
>
> 以下は当時の経緯を残す**履歴文書**であり、現在の UI 仕様ではない。
> 現行仕様は `docs/ops/ARCHITECTURE.md` を参照。

---

# 管理者ユーザー・管理ダッシュボード（Phase 5.29）

CLOSETTAの運用状況（ユーザー数・利用状況・クレジット・システム状態）を、
**管理者だけ**がアプリ内から閲覧できる機能。MVPは閲覧のみで、
ユーザー削除・クレジット手動付与・plan変更などの管理操作は入れていない。

## 構成

| 要素 | 内容 |
|---|---|
| `public.admin_users` | 管理者テーブル（migration `0016_admin_dashboard.sql`） |
| `public.is_admin()` RPC | 現在ユーザーが管理者か boolean のみ返す |
| `admin-dashboard-summary` | 集計 Edge Function（service_role・管理者確認つき） |
| `adminStatusProvider` | Flutter側の管理者判定（RPC・失敗は false） |
| `AdminDashboardScreen` | 5タブの閲覧画面（`/settings/admin`） |

> migration 番号について：指示書では `0015_admin_dashboard.sql` だったが、
> `0015` はデザインスキンで使用済みのため **`0016_admin_dashboard.sql`** とした。

## セキュリティ方針

- **管理者権限はクライアントから付与できない**：`admin_users` に
  insert/update/delete のRLSポリシーを一切作らない（selectは本人行のみ）。
- 管理者追加は Supabase Dashboard / SQL / service_role のみ。
- `is_admin()` は boolean のみ返す（管理者一覧・他人の情報は返さない）。
- 集計は Edge Function 内で **service_role** を使う。Flutter に service_role は置かない。
- Edge Function は JWT から本人を特定し、**サーバー側で admin_users を確認**。
  非管理者は 403、未ログインは 401。クライアントの `adminStatusProvider` は
  表示の出し分けだけで、防御はサーバー側。
- 集計に個人情報を含めない（メール一覧・個別ユーザー詳細は返さない）。
- Phase 5.28 のRLS（課金系テーブルのowner書き込み禁止・plan/is_premium保護trigger）は変更しない。

## admin_users テーブル

```sql
create table public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'owner',  -- owner / support / readonly
  created_at timestamptz not null default now(),
  created_by uuid null references auth.users(id)
);
```

RLS: `admin_users_select_self`（本人行のみselect）。書き込みポリシーなし。

## 初回管理者の作成（SQL）

user_id 指定：

```sql
insert into public.admin_users (user_id, role)
values ('9dd17247-09be-4417-a931-a79462a835f3', 'owner')
on conflict (user_id) do update set role = excluded.role;
```

email から：

```sql
insert into public.admin_users (user_id, role)
select id, 'owner' from auth.users
where email = 'bell199001@gmail.com'
on conflict (user_id) do update set role = excluded.role;
```

## 適用手順

1. migration 適用：`supabase db push` または SQL Editor で
   `0016_admin_dashboard.sql` を実行
2. Edge Function デプロイ：
   - CLI: `supabase functions deploy admin-dashboard-summary`
   - Dashboard: Edge Functions → Deploy a new function → Via Editor →
     `admin-dashboard-summary` → index.ts を貼る → **Verify JWT ON** → Deploy
3. 上記SQLで初回管理者を作成
4. アプリを再起動 → 設定に「管理者メニュー」が出る

## 管理ダッシュボードの内容（5タブ）

- **概要**: 総ユーザー数 / 今日・7日間の新規登録 / Free・Premium人数 / 最終更新
- **ユーザー**: 総数 / Free / Premium / Onboarding完了・未完了 / 天気設定ON
  （メール一覧は出さない）
- **利用状況**: アイテム総数 / メモ総数 / コーデ保存数 / 着用ログ数 / 1人あたり平均
- **クレジット**: 残クレジット合計 / 保有人数 / 今日・7日間のリワード付与
- **システム**: 環境 / generatedAt / Edge Functions使用状況 / 既知課題

更新はAppBarの更新アイコン、または各タブの Pull to refresh。

## 確認手順

- 一般ユーザーでログイン → 設定に「管理者メニュー」が**出ない**こと
- 管理者でログイン → 設定に「管理者メニュー」が出て、ダッシュボードが開くこと
- 一般ユーザーのJWTで `admin-dashboard-summary` を呼ぶと 403 になること
- 未ログイン（Authorizationなし）で 401 になること
- 一般ユーザーが `admin_users` へ insert できないこと（RLSで拒否）

```sql
-- RLS確認（SQL Editor・一般ユーザーとして）
select * from public.admin_users;             -- 自分の行のみ or 0件
insert into public.admin_users (user_id) values (auth.uid()); -- エラーになること
```

## 残課題対応（Phase 5.29 内）

### ログイン/サインアップのRLS由来失敗の修正

`ensureCurrentUserProfile` がクライアントから `user_credit_balances` を
insert していたため、Phase 5.28（0014）で owner insert を剥奪した後は
**新規ユーザーのログイン/サインアップが RLS violation で失敗**していた。

修正内容：

- `UserRepository.createCreditBalanceIfNeeded()` を削除し、
  `ensureCurrentUserProfile` の責務を public.users のプロフィール初期化に限定
- 残高行はサーバー側（`grant_reward_credit` RPC の upsert 等）が必要時に作成
- 読み取り（`fetchCreditBalance` / `getCreditBalance`）は行が無ければ
  `CreditBalance()`（0クレジット）を初期値として返す（既存挙動・変更なし）
- 0014 のRLSは緩めていない（owner書き込み禁止を維持）

将来クレジット初期付与が必要になったら、server-side bootstrap
RPC/Edge Function を次Phaseで追加する。

## Known Issues

- **30日削除猶予は未実装**（現在は即削除運用）
- 退会30日猶予・削除予約・復元フローは **Phase 5.30候補**：
  - 退会時は即auth削除せず `deletion_requested_at` を保存
  - 30日後に完全削除（バッチ or Scheduled Function）
  - 30日以内は復元可能・ログイン時に削除予約中ユーザーを制御
  - ストア審査用の文言整理が必要
  - ただしMVPでは即削除のまま運用
- 削除ユーザー数の集計は即削除運用のため追跡不可（ダッシュボードでは0表示）
