-- =============================================================
-- CLOSETTA : 管理者テストPush通知の監査ログ
--
-- send-admin-test-notification（Verify JWT ON）から service_role で INSERT する。
-- 本文・token・メールアドレスは保存しない（件数と deep link のみ）。
-- RLS: 一般ユーザーはアクセス不可。管理者は本人分のみ SELECT 可。
-- 冪等。
-- =============================================================

create table if not exists public.admin_test_notification_logs (
  id uuid primary key default gen_random_uuid(),
  admin_user_id uuid not null references auth.users(id) on delete cascade,
  target_count integer not null default 0,
  sent_count integer not null default 0,
  failed_count integer not null default 0,
  deep_link text,
  created_at timestamptz not null default now()
);

create index if not exists admin_test_notification_logs_admin_idx
  on public.admin_test_notification_logs(admin_user_id, created_at desc);

alter table public.admin_test_notification_logs enable row level security;

-- 管理者本人のみ自分のログを SELECT できる（is_admin() は 0016 で定義済み）。
-- INSERT/UPDATE/DELETE のポリシーは作らない（service_role のみが書き込む）。
drop policy if exists "admin_test_logs_select_self"
  on public.admin_test_notification_logs;
create policy "admin_test_logs_select_self"
  on public.admin_test_notification_logs
  for select
  using (auth.uid() = admin_user_id and public.is_admin());
