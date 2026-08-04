import type { AdminContext, PermissionKey } from '../types/admin';

/// UI の出し分け専用の権限判定。
///
/// **これはサーバー側の判定の代わりではない。**
/// 実際の可否は `has_admin_permission()` と RLS が決める。
/// ここで true になっても、権限が無ければ API 側が 403 を返す。
export function hasPermission(
  context: AdminContext | null,
  permission: PermissionKey,
): boolean {
  if (context === null) return false;
  if (!context.isActive) return false;
  if (context.aal !== 'aal2') return false;
  return context.permissions.includes(permission);
}

export function hasAnyPermission(
  context: AdminContext | null,
  permissions: readonly PermissionKey[],
): boolean {
  return permissions.some((permission) => hasPermission(context, permission));
}

/// 画面へ入れるかどうかの判定結果。Route Guard が使う。
export type GuardDecision =
  | { allow: true }
  | { allow: false; redirectTo: '/login' | '/mfa' | '/unauthorized' };

export function decideAccess(params: {
  hasSession: boolean;
  context: AdminContext | null;
  permission?: PermissionKey;
}): GuardDecision {
  if (!params.hasSession) return { allow: false, redirectTo: '/login' };
  if (params.context === null || !params.context.isActive) {
    return { allow: false, redirectTo: '/unauthorized' };
  }
  if (params.context.aal !== 'aal2') return { allow: false, redirectTo: '/mfa' };
  if (params.permission && !hasPermission(params.context, params.permission)) {
    return { allow: false, redirectTo: '/unauthorized' };
  }
  return { allow: true };
}

/// 内部 ID は既定で短縮表示する（THREAT_MODEL / UI 方針 §5.3）。
export function shortenId(id: string): string {
  if (id.length <= 8) return id;
  return `${id.slice(0, 8)}…`;
}

/// メールは既定でマスクする。監査ログには保存しないが、
/// 将来 Ops が扱う場合に備えて表示ヘルパーを 1 か所に置く。
export function maskEmail(email: string): string {
  const at = email.indexOf('@');
  if (at <= 0) return '***';
  const local = email.slice(0, at);
  const domain = email.slice(at + 1);
  const head = local.slice(0, 1);
  return `${head}***@${domain}`;
}
