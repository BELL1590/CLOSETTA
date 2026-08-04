-- =============================================================
-- CLOSETTA Phase OPS-MIGRATE-ADMIN : 旧 Flutter 管理画面向け fallback の廃止
--
-- 0029 では移行期間中の Flutter 管理画面のために、
-- notification_broadcasts の SELECT ポリシーへ次の OR 条件を残していた。
--
--   public.has_admin_permission('notification.read')
--   or (auth.uid() = created_by and public.is_admin())
--
-- Flutter アプリ内の管理画面・管理者導線を撤去し、管理機能を
-- CLOSETTA Ops Web（Cloudflare Access + Supabase Auth + TOTP AAL2 + RBAC）
-- へ一本化したため、この fallback は不要になった。
--
-- 0029 は書き換えず、このマイグレーションでポリシーを差し替える。
--
-- 差し替え後の要件:
--   - AAL2 必須（has_admin_permission が auth.jwt() ->> 'aal' を見る）
--   - notification.read 必須
--   - is_active = false の管理者は拒否
--   - 「作成者本人」という理由だけでは閲覧できない
--   - INSERT / UPDATE / DELETE のブラウザ用ポリシーは作らない
--   - 新しい grant を増やさない
--
-- 削除しないもの（Ops の土台として残す）:
--   admin_users / admin_permissions / admin_role_permissions /
--   admin_audit_logs / is_admin() / has_admin_permission() /
--   get_current_admin_context() / log_admin_audit() /
--   notification_broadcasts / notification_jobs /
--   device_push_tokens / notification_settings
--
-- 冪等に書く。
-- =============================================================

drop policy if exists "notification_broadcasts_select_admin"
  on public.notification_broadcasts;

create policy "notification_broadcasts_select_admin"
  on public.notification_broadcasts
  for select
  using (public.has_admin_permission('notification.read'));

-- 念のため RLS が有効であることを再確認する（0026 で有効化済み・冪等）。
alter table public.notification_broadcasts enable row level security;
