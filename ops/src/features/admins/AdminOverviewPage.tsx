import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  adminErrorMessage,
  fetchAdminOverview,
  toAdminErrorCode,
} from './adminApi';
import {
  ADMIN_METRIC_UNAVAILABLE,
  DISABLE_NOT_DELETE_NOTICE,
  LAST_OWNER_NOTICE,
  LAST_SEEN_NOTICE,
  NO_SECRET_NOTICE,
  SERVER_ONLY_NOTICE,
  TWO_PERSON_APPROVAL_NOTICE,
  formatDateTime,
  metricText,
  reviewStatusLabel,
  roleLabelOf,
} from './adminTypes';

/// 管理者設定の概要（実装指示書 §13 Overview）。
///
/// - 取得失敗時は **0 を表示しない**（「取得できませんでした」を出す）
/// - `admin.read` だけの Role には、招待・Ban・承認待ちの件数を出さない
///   （サーバーが null を返すため `-` になる）
/// - Full Email / Auth User ID 全文 / Factor ID / JWT を表示しない
export function AdminOverviewPage() {
  const overview = useQuery({
    queryKey: ['ops', 'admins', 'overview'],
    queryFn: fetchAdminOverview,
    retry: false,
    staleTime: 30_000,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>管理者設定</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings/admins">
            管理者一覧
          </Link>
          <Link
            className="btn btn-secondary btn-inline"
            to="/settings/access-reviews"
          >
            アクセスレビュー
          </Link>
          <Link
            className="btn btn-secondary btn-inline"
            to="/settings/permissions"
          >
            権限一覧
          </Link>
        </div>
      </header>

      <p className="hint">{SERVER_ONLY_NOTICE}</p>
      <p className="hint">{NO_SECRET_NOTICE}</p>
      <p className="hint">{DISABLE_NOT_DELETE_NOTICE}</p>

      {overview.isPending && <p role="status">読み込み中…</p>}
      {overview.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(overview.error))}（
          {toAdminErrorCode(overview.error)}）
        </p>
      )}

      {overview.isSuccess && (
        <>
          <div className="card">
            <h2>管理者</h2>
            <dl className="kv">
              <div>
                <dt>有効な管理者</dt>
                <dd>{metricText(overview.data.activeAdminCount)}</dd>
              </div>
              <div>
                <dt>無効化済み</dt>
                <dd>{metricText(overview.data.disabledAdminCount)}</dd>
              </div>
              <div>
                <dt>有効なオーナー</dt>
                <dd>{metricText(overview.data.activeOwnerCount)}</dd>
              </div>
              <div>
                <dt>MFA 未確認</dt>
                <dd>{metricText(overview.data.mfaUnverifiedCount)}</dd>
              </div>
              <div>
                <dt>90日以上未使用</dt>
                <dd>{metricText(overview.data.staleAdminCount)}</dd>
              </div>
              <div>
                <dt>招待（未完了）</dt>
                <dd>{metricText(overview.data.pendingInvitationCount)}</dd>
              </div>
              <div>
                <dt>ログイン禁止の失敗</dt>
                <dd>{metricText(overview.data.authBanFailedCount)}</dd>
              </div>
              <div>
                <dt>承認待ちの高権限操作</dt>
                <dd>{metricText(overview.data.pendingChangeRequestCount)}</dd>
              </div>
              <div>
                <dt>集計時刻</dt>
                <dd>{formatDateTime(overview.data.generatedAt)}</dd>
              </div>
            </dl>
            {(overview.data.activeOwnerCount ?? 0) <= 1 && (
              <p className="alert alert-warn" role="note">
                {LAST_OWNER_NOTICE}
              </p>
            )}
            <p className="hint">{LAST_SEEN_NOTICE}</p>
          </div>

          <div className="card">
            <h2>Role 別（有効な管理者）</h2>
            {Object.keys(overview.data.roleCounts).length === 0 ? (
              <p className="hint">{ADMIN_METRIC_UNAVAILABLE}</p>
            ) : (
              <dl className="kv">
                {Object.entries(overview.data.roleCounts).map(
                  ([role, count]) => (
                    <div key={role}>
                      <dt>{roleLabelOf(role)}</dt>
                      <dd>{metricText(count)}</dd>
                    </div>
                  ),
                )}
              </dl>
            )}
          </div>

          <div className="card">
            <h2>アクセスレビュー</h2>
            {overview.data.openAccessReview === null ? (
              <p className="hint">
                進行中のアクセスレビューはありません。
              </p>
            ) : (
              <dl className="kv">
                <div>
                  <dt>ID</dt>
                  <dd>{overview.data.openAccessReview.publicId}</dd>
                </div>
                <div>
                  <dt>対象期間</dt>
                  <dd>{overview.data.openAccessReview.reviewPeriod}</dd>
                </div>
                <div>
                  <dt>状態</dt>
                  <dd>
                    {reviewStatusLabel(overview.data.openAccessReview.status)}
                    {overview.data.openAccessReview.isOverdue && ' / 期限超過'}
                  </dd>
                </div>
                <div>
                  <dt>期限</dt>
                  <dd>
                    {formatDateTime(overview.data.openAccessReview.dueAt)}
                  </dd>
                </div>
              </dl>
            )}
            <Link
              className="btn btn-secondary btn-inline"
              to="/settings/access-reviews"
            >
              アクセスレビューを開く
            </Link>
          </div>
        </>
      )}

      <div className="card">
        <h2>高権限操作のルール</h2>
        <p className="hint">{TWO_PERSON_APPROVAL_NOTICE}</p>
        <p className="hint">{LAST_OWNER_NOTICE}</p>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings/security">
            セキュリティ履歴
          </Link>
          <Link
            className="btn btn-secondary btn-inline"
            to="/settings/admins/invitations"
          >
            招待の管理
          </Link>
        </div>
      </div>
    </section>
  );
}
