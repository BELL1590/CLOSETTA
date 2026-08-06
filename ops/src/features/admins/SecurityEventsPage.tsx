import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  adminErrorMessage,
  fetchSecurityEvents,
  toAdminErrorCode,
} from './adminApi';
import {
  ADMIN_METRIC_UNAVAILABLE,
  NO_SECRET_NOTICE,
  disableReasonLabel,
  formatDateTime,
  securityEventLabel,
} from './adminTypes';

/// 管理者操作のセキュリティ履歴（実装指示書 §13 セキュリティ）。
///
/// **Token / JWT / Factor ID / MFA Secret / Full Email / IP /
/// User Agent は保存されていないため、ここにも出ない。**
/// `safeMetadata` はサーバー側でキーを検査したうえで保存している。
export function SecurityEventsPage() {
  const events = useQuery({
    queryKey: ['ops', 'admins', 'security-events'],
    queryFn: () => fetchSecurityEvents(100),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>セキュリティ履歴</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings">
            管理者設定へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">{NO_SECRET_NOTICE}</p>
      <p className="hint">
        招待・Role 変更・無効化・ログイン禁止・MFA 復旧・
        アクセスレビューの結果を記録しています。
      </p>

      {events.isPending && <p role="status">読み込み中…</p>}
      {events.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(events.error))}（
          {toAdminErrorCode(events.error)}）
        </p>
      )}

      {events.isSuccess && (
        <div className="card">
          <h2>履歴</h2>
          {events.data.length === 0 ? (
            <p className="hint">履歴はありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>日時</th>
                    <th>操作</th>
                    <th>結果</th>
                    <th>対象</th>
                    <th>理由</th>
                    <th>補足</th>
                  </tr>
                </thead>
                <tbody>
                  {events.data.map((event, index) => (
                    <tr key={`${event.createdAt ?? ''}-${index}`}>
                      <td>{formatDateTime(event.createdAt)}</td>
                      <td>{securityEventLabel(event.eventType)}</td>
                      <td>{event.resultStatus}</td>
                      <td>{event.targetDisplayName ?? '-'}</td>
                      <td>{disableReasonLabel(event.reasonCode)}</td>
                      <td className="pre-wrap">
                        {safeMetadataText(event.safeMetadata)}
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

/// `safeMetadata` を短い文字列にする。
/// **サーバーが機微なキーを拒否済みだが、表示側でも長さを抑える。**
function safeMetadataText(
  metadata: Record<string, unknown> | null,
): string {
  if (metadata === null) return '-';
  const entries = Object.entries(metadata);
  if (entries.length === 0) return '-';
  return entries
    .slice(0, 6)
    .map(([key, value]) => `${key}: ${String(value).slice(0, 60)}`)
    .join(' / ');
}
