import { contextOf, useAdminSession } from '../features/auth/adminSession';
import { hasPermission } from '../lib/permissions';
import type { PermissionKey } from '../types/admin';

/// 画面内の部分的な出し分け。
///
/// UI を隠すだけで、データ取得の可否は必ずサーバー側が決める。
/// 「隠したから安全」という前提でここに機微データを置かないこと。
export function PermissionGate({
  permission,
  fallback = null,
  children,
}: {
  permission: PermissionKey;
  fallback?: React.ReactNode;
  children: React.ReactNode;
}) {
  const { state } = useAdminSession();
  if (!hasPermission(contextOf(state), permission)) return <>{fallback}</>;
  return <>{children}</>;
}
