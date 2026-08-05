import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  billingErrorMessage,
  fetchWebhookEvents,
  toBillingErrorCode,
  type WebhookQuery,
} from './billingApi';
import {
  WEBHOOK_STATUSES,
  WEBHOOK_STATUS_LABELS,
  isWebhookAttention,
  type WebhookStatus,
} from './billingTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 50;

/// RevenueCat Webhook の受信状況（実装指示書 §7）。
///
/// **表示しないもの**: 受信本文 / raw app_user_id / レシート /
/// 取引・注文 ID / Authorization / 署名。
///
/// 受信内容をそのまま再送する操作（Replay）は用意しない。
/// 代わりに契約詳細の「現在状態で再同期」を使う。
export function BillingWebhooksPage() {
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<WebhookStatus | ''>('');
  const [environment, setEnvironment] = useState('');

  const query: WebhookQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(environment ? { environment } : {}),
  };

  const events = useQuery({
    queryKey: ['ops', 'billing', 'webhooks', query],
    queryFn: () => fetchWebhookEvents(query),
    retry: false,
  });

  function resetPage<T>(setter: (value: T) => void) {
    return (value: T) => {
      setter(value);
      setPage(0);
    };
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>RevenueCat Webhook</h1>
        <Link className="btn btn-secondary btn-inline" to="/billing">
          課金・契約へ戻る
        </Link>
      </header>

      <div className="card">
        <h2>絞り込み</h2>
        <p className="hint">
          受信内容（本文・レシート・注文 ID・署名）は保存も表示もしていません。
          記録しているのは種別・状態・試行回数・短いエラーコードだけです。
        </p>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="wh-status">状態</label>
            <select
              id="wh-status"
              value={status}
              onChange={(e) =>
                resetPage(setStatus)(e.target.value as WebhookStatus | '')
              }
            >
              <option value="">すべて</option>
              {WEBHOOK_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {WEBHOOK_STATUS_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="wh-env">環境</label>
            <select
              id="wh-env"
              value={environment}
              onChange={(e) => resetPage(setEnvironment)(e.target.value)}
            >
              <option value="">すべて</option>
              <option value="PRODUCTION">Production</option>
              <option value="SANDBOX">Sandbox</option>
            </select>
          </div>
        </div>
      </div>

      <div className="card">
        <h2>受信履歴</h2>
        {events.isPending && <p role="status">読み込み中…</p>}
        {events.isError && (
          <p className="alert alert-error" role="alert">
            {billingErrorMessage(toBillingErrorCode(events.error))}（
            {toBillingErrorCode(events.error)}）
          </p>
        )}
        {events.isSuccess && events.data.rows.length === 0 && (
          <p role="status">該当する受信履歴はありません。</p>
        )}
        {events.isSuccess && events.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">種別</th>
                  <th scope="col">環境</th>
                  <th scope="col">状態</th>
                  <th scope="col">試行</th>
                  <th scope="col">エラー</th>
                  <th scope="col">顧客参照 ID</th>
                  <th scope="col">受信</th>
                  <th scope="col">最終試行</th>
                  <th scope="col">次回試行</th>
                  <th scope="col">処理完了</th>
                </tr>
              </thead>
              <tbody>
                {events.data.rows.map((row) => (
                  <tr key={row.eventId}>
                    <td>{row.eventType ?? '-'}</td>
                    <td>{row.environment ?? '-'}</td>
                    <td>
                      <span
                        className={
                          isWebhookAttention(row.status)
                            ? 'badge badge-sev-major'
                            : 'badge'
                        }
                      >
                        {WEBHOOK_STATUS_LABELS[row.status]}
                      </span>
                    </td>
                    <td>{row.attemptCount}</td>
                    <td className="mono">{row.errorCode ?? '-'}</td>
                    <td>
                      {row.customerRef === null ? (
                        '-'
                      ) : (
                        <Link
                          to={`/billing/customers/${row.customerRef}`}
                          className="mono"
                        >
                          {row.customerRef}
                        </Link>
                      )}
                    </td>
                    <td>{formatLocalDateTime(row.receivedAt)}</td>
                    <td>{formatLocalDateTime(row.lastAttemptAt)}</td>
                    <td>{formatLocalDateTime(row.nextAttemptAt)}</td>
                    <td>{formatLocalDateTime(row.processedAt)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        <p className="muted">
          「再処理待ち」は RevenueCat からの再送で自動的に処理されます。
          受信内容をそのまま再送するボタンは用意していません。
          反映を急ぐ場合は、契約詳細で「現在状態で再同期」を実行してください。
        </p>

        <div className="pager">
          <button
            type="button"
            className="btn btn-secondary"
            disabled={page === 0}
            onClick={() => setPage((c) => Math.max(0, c - 1))}
          >
            前へ
          </button>
          <span>{page + 1} ページ目</span>
          <button
            type="button"
            className="btn btn-secondary"
            disabled={!events.data?.hasMore}
            onClick={() => setPage((c) => c + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
