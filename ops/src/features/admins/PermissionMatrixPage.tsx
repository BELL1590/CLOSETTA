import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  adminErrorMessage,
  fetchPermissionMatrix,
  toAdminErrorCode,
} from './adminApi';
import {
  ADMIN_METRIC_UNAVAILABLE,
  FIXED_ADMIN_ROLES,
  PERMISSION_MATRIX_READONLY_NOTICE,
  roleLabelOf,
} from './adminTypes';

/// Role と権限の対応（実装指示書 §12 / §13 権限一覧）。
///
/// **読み取り専用。**
/// この画面から Role の権限割当を編集する UI も API も用意しない。
/// 変更が必要なときは migration（`admin_role_permissions`）で行う。
export function PermissionMatrixPage() {
  const matrix = useQuery({
    queryKey: ['ops', 'admins', 'permission-matrix'],
    queryFn: fetchPermissionMatrix,
    retry: false,
    staleTime: 5 * 60_000,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>権限一覧</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings">
            管理者設定へ戻る
          </Link>
        </div>
      </header>

      <p className="alert alert-info" role="note">
        {PERMISSION_MATRIX_READONLY_NOTICE}
      </p>
      <p className="hint">
        権限の最終判定は必ずサーバー側（RLS と has_admin_permission）で
        行われます。この一覧は現在の設定を確認するためのものです。
      </p>

      {matrix.isPending && <p role="status">読み込み中…</p>}
      {matrix.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(matrix.error))}（
          {toAdminErrorCode(matrix.error)}）
        </p>
      )}

      {matrix.isSuccess && (
        <div className="card">
          <h2>Role × 権限</h2>
          {matrix.data.permissions.length === 0 ? (
            <p className="hint">{ADMIN_METRIC_UNAVAILABLE}</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>権限</th>
                    <th>説明</th>
                    {FIXED_ADMIN_ROLES.map((role) => (
                      <th key={role}>{roleLabelOf(role)}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {matrix.data.permissions.map((permission) => (
                    <tr key={permission.permissionKey}>
                      <td>{permission.permissionKey}</td>
                      <td>{permission.description}</td>
                      {FIXED_ADMIN_ROLES.map((role) => (
                        <td key={role}>
                          {/* **表示のみ。チェックボックスは置かない。** */}
                          {(matrix.data.roles[role] ?? []).includes(
                            permission.permissionKey,
                          )
                            ? '○'
                            : '-'}
                        </td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </section>
  );
}
