import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';

import { fetchAuditLogs, type AuditQuery } from '../../lib/adminApi';
import { opsErrorMessage, toOpsErrorCode } from '../../lib/errors';
import { shortenId } from '../../lib/permissions';

const PAGE_SIZE = 25;

const RESULT_LABELS: Record<string, string> = {
  success: '成功',
  failure: '失敗',
  denied: '拒否',
};

/// 監査ログ一覧。
///
/// - 表示のみ。この画面から監査ログを作成・変更・削除できない。
/// - 取得可否は RLS（has_admin_permission('audit.read')）が決める。
/// - CSV Export は今回実装しない（実装指示書 §10）。
export function AuditPage() {
  const [page, setPage] = useState(0);
  const [action, setAction] = useState('');
  const [result, setResult] = useState('');
  const [actorUserId, setActorUserId] = useState('');
  const [from, setFrom] = useState('');
  const [to, setTo] = useState('');

  const query: AuditQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(action ? { action } : {}),
    ...(result ? { result } : {}),
    ...(actorUserId ? { actorUserId } : {}),
    ...(from ? { from: new Date(from).toISOString() } : {}),
    ...(to ? { to: new Date(to).toISOString() } : {}),
  };

  const logs = useQuery({
    queryKey: ['ops', 'audit', query],
    queryFn: () => fetchAuditLogs(query),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>監査ログ</h1>
      </header>

      <div className="card">
        <h2>絞り込み</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="audit-action">Action</label>
            <input
              id="audit-action"
              value={action}
              placeholder="ops.mfa.verify"
              onChange={(event) => {
                setAction(event.target.value.trim());
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="audit-result">Result</label>
            <select
              id="audit-result"
              value={result}
              onChange={(event) => {
                setResult(event.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              <option value="success">成功</option>
              <option value="failure">失敗</option>
              <option value="denied">拒否</option>
            </select>
          </div>
          <div>
            <label htmlFor="audit-actor">Actor（UUID）</label>
            <input
              id="audit-actor"
              value={actorUserId}
              onChange={(event) => {
                setActorUserId(event.target.value.trim());
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="audit-from">開始日</label>
            <input
              id="audit-from"
              type="date"
              value={from}
              onChange={(event) => {
                setFrom(event.target.value);
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="audit-to">終了日</label>
            <input
              id="audit-to"
              type="date"
              value={to}
              onChange={(event) => {
                setTo(event.target.value);
                setPage(0);
              }}
            />
          </div>
        </div>
      </div>

      <div className="card">
        {logs.isPending && <p role="status">読み込み中…</p>}
        {logs.isError && (
          <p className="alert alert-error" role="alert">
            {opsErrorMessage(toOpsErrorCode(logs.error))}（
            {toOpsErrorCode(logs.error)}）
          </p>
        )}
        {logs.isSuccess && logs.data.rows.length === 0 && (
          <p role="status">該当する監査ログはありません。</p>
        )}
        {logs.isSuccess && logs.data.rows.length > 0 && (
          <table className="data-table">
            <thead>
              <tr>
                <th scope="col">日時</th>
                <th scope="col">Actor</th>
                <th scope="col">Role</th>
                <th scope="col">Action</th>
                <th scope="col">対象</th>
                <th scope="col">結果</th>
                <th scope="col">AAL</th>
                <th scope="col">理由</th>
              </tr>
            </thead>
            <tbody>
              {logs.data.rows.map((row) => (
                <tr key={row.id}>
                  <td>{new Date(row.created_at).toLocaleString('ja-JP', { hour12: false })}</td>
                  <td>{shortenId(row.actor_user_id)}</td>
                  <td>{row.actor_role}</td>
                  <td>{row.action}</td>
                  <td>
                    {row.target_type ?? '-'}
                    {row.target_id ? ` / ${shortenId(row.target_id)}` : ''}
                  </td>
                  <td>
                    <span className={`badge badge-${row.result}`}>
                      {RESULT_LABELS[row.result] ?? row.result}
                    </span>
                  </td>
                  <td>{row.aal}</td>
                  <td>{row.reason ?? '-'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        <div className="pager">
          <button
            type="button"
            className="btn btn-secondary"
            disabled={page === 0}
            onClick={() => setPage((current) => Math.max(0, current - 1))}
          >
            前へ
          </button>
          <span>{page + 1} ページ目</span>
          <button
            type="button"
            className="btn btn-secondary"
            disabled={!logs.data?.hasMore}
            onClick={() => setPage((current) => current + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
