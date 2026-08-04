import { Navigate } from 'react-router';

import { contextOf, useAdminSession } from '../features/auth/adminSession';
import { decideAccess } from '../lib/permissions';
import { opsErrorMessage } from '../lib/errors';
import type { PermissionKey } from '../types/admin';

/// 管理画面の Route Guard。
///
/// **UI の Guard は利便性のためのもので、権限の実体ではない。**
/// これを迂回しても、データ取得は RLS / security definer RPC が拒否する
/// （docs/ops/THREAT_MODEL.md R2）。
export function RouteGuard({
  permission,
  children,
}: {
  permission?: PermissionKey;
  children: React.ReactNode;
}) {
  const { state } = useAdminSession();

  if (state.status === 'loading') {
    return (
      <div className="page-loading" role="status">
        読み込み中…
      </div>
    );
  }

  if (state.status === 'error') {
    return (
      <div className="page-loading">
        <p className="alert alert-error" role="alert">
          {opsErrorMessage(state.code)}（{state.code}）
        </p>
      </div>
    );
  }

  const decision = decideAccess({
    hasSession: state.status !== 'signed_out',
    context: contextOf(state),
    ...(permission ? { permission } : {}),
  });

  if (!decision.allow) return <Navigate to={decision.redirectTo} replace />;
  return <>{children}</>;
}
