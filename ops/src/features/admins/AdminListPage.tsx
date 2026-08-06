import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { adminErrorMessage, fetchAdmins, toAdminErrorCode } from './adminApi';
import {
  ADMIN_METRIC_UNAVAILABLE,
  LAST_SEEN_NOTICE,
  NO_SECRET_NOTICE,
  authBanStateLabel,
  disableReasonLabel,
  formatDateTime,
  isStaleAdmin,
  roleLabelOf,
  safeMaskedEmail,
} from './adminTypes';

/// 管理者一覧（実装指示書 §13 管理者一覧）。
///
/// 表示するのは Display Name / Masked Email / Role / Active /
/// MFA verified / Last Ops Seen / Last AAL2 / Last Review / Pending Change。
///
/// **Full Email / Auth User ID 全文 / Factor ID / JWT / IP /
/// User Agent は表示しない**（そもそもサーバーが返さない）。
export function AdminListPage() {
  const admins = useQuery({
    queryKey: ['ops', 'admins', 'list'],
    queryFn: fetchAdmins,
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>管理者一覧</h1>
        <div className="button-row">
          <Link
            className="btn btn-secondary btn-inline"
            to="/settings/admins/invitations"
          >
            招待の管理
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/settings">
            管理者設定へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">{NO_SECRET_NOTICE}</p>
      <p className="hint">{LAST_SEEN_NOTICE}</p>

      {admins.isPending && <p role="status">読み込み中…</p>}
      {admins.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(admins.error))}（
          {toAdminErrorCode(admins.error)}）
        </p>
      )}

      {admins.isSuccess && (
        <div className="card">
          <h2>管理者</h2>
          {admins.data.length === 0 ? (
            <p className="hint">管理者が登録されていません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>表示名</th>
                    <th>メール（マスク）</th>
                    <th>Role</th>
                    <th>状態</th>
                    <th>MFA</th>
                    <th>最終利用</th>
                    <th>最終 MFA</th>
                    <th>最終レビュー</th>
                    <th>ログイン</th>
                    <th>承認待ち</th>
                  </tr>
                </thead>
                <tbody>
                  {admins.data.map((row) => (
                    <tr key={row.adminUserId}>
                      <td>
                        <Link to={`/settings/admins/${row.adminUserId}`}>
                          {row.displayName ?? '(表示名なし)'}
                        </Link>
                        {row.isSelf && <span className="muted">（自分）</span>}
                      </td>
                      {/* **Masked Email のみ。** `*` を含まない値は出さない。 */}
                      <td>{safeMaskedEmail(row.maskedEmail)}</td>
                      <td>{roleLabelOf(row.role)}</td>
                      <td>
                        <span
                          className={`badge badge-adm-${
                            row.isActive ? 'active' : 'disabled'
                          }`}
                        >
                          {row.isActive ? '有効' : '無効'}
                        </span>
                        {!row.isActive &&
                          row.disabledReasonCode !== null && (
                            <span className="muted">
                              {' '}
                              / {disableReasonLabel(row.disabledReasonCode)}
                            </span>
                          )}
                      </td>
                      <td>{row.mfaVerified ? '確認済み' : '未確認'}</td>
                      <td>
                        {formatDateTime(row.lastOpsSeenAt)}
                        {row.isActive && isStaleAdmin(row.lastOpsSeenAt) && (
                          <span className="muted"> / 90日以上未使用</span>
                        )}
                      </td>
                      <td>{formatDateTime(row.lastAal2SeenAt)}</td>
                      <td>{formatDateTime(row.lastReviewedAt)}</td>
                      <td>{authBanStateLabel(row.authBanState)}</td>
                      <td>
                        {row.pendingChangeCount === null
                          ? '-'
                          : row.pendingChangeCount}
                      </td>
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
