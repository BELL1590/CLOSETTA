import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  billingErrorMessage,
  fetchRefundRequests,
  toBillingErrorCode,
  type RefundQuery,
} from './billingApi';
import {
  REFUND_APPROVAL_DISCLAIMER,
  REFUND_REASON_LABELS,
  REFUND_STATUSES,
  REFUND_STATUS_LABELS,
  storeLabel,
  type RefundStatus,
} from './billingTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 25;

/// 返金申請の一覧（実装指示書 §9）。
/// **金額・通貨は保存していないため表示しない。**
export function RefundListPage() {
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<RefundStatus | ''>('');
  const [customerRef, setCustomerRef] = useState('');

  const query: RefundQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(customerRef ? { customerRef: customerRef.trim() } : {}),
  };

  const refunds = useQuery({
    queryKey: ['ops', 'billing', 'refunds', query],
    queryFn: () => fetchRefundRequests(query),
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
        <h1>返金申請</h1>
        <Link className="btn btn-secondary btn-inline" to="/billing">
          課金・契約へ戻る
        </Link>
      </header>

      <div className="card">
        <h2>絞り込み</h2>
        <p className="hint">{REFUND_APPROVAL_DISCLAIMER}</p>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="rf-status">状態</label>
            <select
              id="rf-status"
              value={status}
              onChange={(e) =>
                resetPage(setStatus)(e.target.value as RefundStatus | '')
              }
            >
              <option value="">すべて</option>
              {REFUND_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {REFUND_STATUS_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="rf-ref">顧客参照 ID</label>
            <input
              id="rf-ref"
              type="text"
              value={customerRef}
              placeholder="CUS-XXXXXXXXXX"
              onChange={(e) => resetPage(setCustomerRef)(e.target.value)}
            />
          </div>
        </div>
      </div>

      <div className="card">
        <h2>一覧</h2>
        {refunds.isPending && <p role="status">読み込み中…</p>}
        {refunds.isError && (
          <p className="alert alert-error" role="alert">
            {billingErrorMessage(toBillingErrorCode(refunds.error))}（
            {toBillingErrorCode(refunds.error)}）
          </p>
        )}
        {refunds.isSuccess && refunds.data.rows.length === 0 && (
          <p role="status">該当する返金申請はありません。</p>
        )}
        {refunds.isSuccess && refunds.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">申請番号</th>
                  <th scope="col">顧客参照 ID</th>
                  <th scope="col">状態</th>
                  <th scope="col">理由</th>
                  <th scope="col">ストア</th>
                  <th scope="col">環境</th>
                  <th scope="col">問い合わせ</th>
                  <th scope="col">申請</th>
                  <th scope="col">審査</th>
                  <th scope="col">完了</th>
                </tr>
              </thead>
              <tbody>
                {refunds.data.rows.map((row) => (
                  <tr key={row.publicId}>
                    <td>
                      <Link
                        to={`/billing/refunds/${row.publicId}`}
                        className="mono"
                      >
                        {row.publicId}
                      </Link>
                    </td>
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
                    <td>
                      <span className={`badge badge-rf-${row.status}`}>
                        {REFUND_STATUS_LABELS[row.status]}
                      </span>
                    </td>
                    <td>{REFUND_REASON_LABELS[row.reasonCode]}</td>
                    <td>{storeLabel(row.store)}</td>
                    <td>{row.environment ?? '-'}</td>
                    <td className="mono">{row.ticketPublicId ?? '-'}</td>
                    <td>{formatLocalDateTime(row.requestedAt)}</td>
                    <td>{formatLocalDateTime(row.reviewedAt)}</td>
                    <td>{formatLocalDateTime(row.completedAt)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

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
            disabled={!refunds.data?.hasMore}
            onClick={() => setPage((c) => c + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
