import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  billingErrorMessage,
  fetchBillingCustomers,
  fetchBillingSummary,
  toBillingErrorCode,
  type CustomerQuery,
} from './billingApi';
import {
  NO_REVENUE_DISCLAIMER,
  differenceLabel,
  hasRealMismatch,
  isOverrideCode,
  planSourceLabel,
  storeLabel,
} from './billingTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 25;

/// 課金状況の概要と契約一覧（実装指示書 §9）。
///
/// - 取得失敗時は 0 と断定せず、取得失敗を表示する
/// - **MRR / LTV / 売上額は表示しない**（価格を保存していないため）
/// - **メール検索は作らない**。customer_ref の完全一致のみ
/// - **plan を直接変更するボタンは置かない**
export function BillingOverviewPage() {
  const [page, setPage] = useState(0);
  const [customerRef, setCustomerRef] = useState('');
  const [status, setStatus] = useState('');
  const [store, setStore] = useState('');
  const [environment, setEnvironment] = useState('');
  const [mismatchOnly, setMismatchOnly] = useState(false);

  const summary = useQuery({
    queryKey: ['ops', 'billing', 'summary'],
    queryFn: fetchBillingSummary,
    retry: false,
    staleTime: 30_000,
  });

  const query: CustomerQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(customerRef ? { customerRef: customerRef.trim() } : {}),
    ...(status ? { status } : {}),
    ...(store ? { store } : {}),
    ...(environment ? { environment } : {}),
    ...(mismatchOnly ? { mismatchOnly: true } : {}),
  };

  const customers = useQuery({
    queryKey: ['ops', 'billing', 'customers', query],
    queryFn: () => fetchBillingCustomers(query),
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
        <h1>課金・契約</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/billing/webhooks">
            Webhook
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/billing/refunds">
            返金申請
          </Link>
        </div>
      </header>

      <div className="card">
        <h2>概要</h2>
        <p className="hint">{NO_REVENUE_DISCLAIMER}</p>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {billingErrorMessage(toBillingErrorCode(summary.error))}（
            {toBillingErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <dl className="kv">
            <div>
              <dt>有効な Premium</dt>
              <dd>{summary.data.activePremiumCount}</dd>
            </div>
            <div>
              <dt>7日以内に期限</dt>
              <dd>{summary.data.expiringWithin7DaysCount}</dd>
            </div>
            <div>
              <dt>自動更新オフ</dt>
              <dd>{summary.data.willNotRenewCount}</dd>
            </div>
            <div>
              <dt>Production</dt>
              <dd>{summary.data.productionCount}</dd>
            </div>
            <div>
              <dt>Sandbox</dt>
              <dd>{summary.data.sandboxCount}</dd>
            </div>
            <div>
              <dt>同期が古い</dt>
              <dd>{summary.data.staleSyncCount}</dd>
            </div>
            <div>
              <dt>Webhook 再処理待ち</dt>
              <dd>{summary.data.webhookRetryCount}</dd>
            </div>
            <div>
              <dt>Webhook 打ち切り</dt>
              <dd>{summary.data.webhookTerminalCount}</dd>
            </div>
            <div>
              <dt>承認待ちの返金</dt>
              <dd>{summary.data.pendingRefundCount}</dd>
            </div>
            <div>
              <dt>ストア手続き待ち</dt>
              <dd>{summary.data.externalActionCount}</dd>
            </div>
          </dl>
        )}
      </div>

      <div className="card">
        <h2>絞り込み</h2>
        <p className="hint">
          検索は顧客参照 ID（CUS-…）の完全一致のみです。
          メールアドレスでの検索はできません。
        </p>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="bl-ref">顧客参照 ID</label>
            <input
              id="bl-ref"
              type="text"
              value={customerRef}
              placeholder="CUS-XXXXXXXXXX"
              onChange={(e) => resetPage(setCustomerRef)(e.target.value)}
            />
          </div>
          <div className="field">
            <label htmlFor="bl-status">契約状態</label>
            <select
              id="bl-status"
              value={status}
              onChange={(e) => resetPage(setStatus)(e.target.value)}
            >
              <option value="">すべて</option>
              <option value="active">有効</option>
              <option value="expired">期限切れ</option>
            </select>
          </div>
          <div className="field">
            <label htmlFor="bl-store">ストア</label>
            <select
              id="bl-store"
              value={store}
              onChange={(e) => resetPage(setStore)(e.target.value)}
            >
              <option value="">すべて</option>
              <option value="app_store">App Store</option>
              <option value="play_store">Google Play</option>
            </select>
          </div>
          <div className="field">
            <label htmlFor="bl-env">環境</label>
            <select
              id="bl-env"
              value={environment}
              onChange={(e) => resetPage(setEnvironment)(e.target.value)}
            >
              <option value="">すべて</option>
              <option value="PRODUCTION">Production</option>
              <option value="SANDBOX">Sandbox</option>
            </select>
          </div>
        </div>
        <div className="button-row">
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={mismatchOnly}
              onChange={(e) => resetPage(setMismatchOnly)(e.target.checked)}
            />
            不整合があるもののみ
          </label>
        </div>
      </div>

      <div className="card">
        <h2>契約一覧</h2>
        {customers.isPending && <p role="status">読み込み中…</p>}
        {customers.isError && (
          <p className="alert alert-error" role="alert">
            {billingErrorMessage(toBillingErrorCode(customers.error))}（
            {toBillingErrorCode(customers.error)}）
          </p>
        )}
        {customers.isSuccess && customers.data.rows.length === 0 && (
          <p role="status">該当する契約はありません。</p>
        )}
        {customers.isSuccess && customers.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">顧客参照 ID</th>
                  <th scope="col">プラン</th>
                  <th scope="col">出所</th>
                  <th scope="col">契約状態</th>
                  <th scope="col">ストア</th>
                  <th scope="col">環境</th>
                  <th scope="col">商品 ID</th>
                  <th scope="col">自動更新</th>
                  <th scope="col">期限</th>
                  <th scope="col">最終同期</th>
                  <th scope="col">不整合</th>
                </tr>
              </thead>
              <tbody>
                {customers.data.rows.map((row) => (
                  <tr key={row.customerRef}>
                    <td>
                      <Link
                        to={`/billing/customers/${row.customerRef}`}
                        className="mono"
                      >
                        {row.customerRef}
                      </Link>
                    </td>
                    <td>{row.plan ?? '-'}</td>
                    <td>{planSourceLabel(row.planSource)}</td>
                    <td>{row.subscriptionStatus ?? '-'}</td>
                    <td>{storeLabel(row.store)}</td>
                    <td>{row.environment ?? '-'}</td>
                    <td className="mono">{row.productId ?? '-'}</td>
                    <td>
                      {row.willRenew === null
                        ? '-'
                        : row.willRenew
                          ? 'オン'
                          : 'オフ'}
                    </td>
                    <td>{formatLocalDateTime(row.expiresAt)}</td>
                    <td>{formatLocalDateTime(row.billingSyncedAt)}</td>
                    <td>
                      {row.differenceCodes.length === 0 ? (
                        '-'
                      ) : (
                        <ul className="event-list">
                          {row.differenceCodes.map((code) => (
                            <li key={code}>
                              <span
                                className={
                                  isOverrideCode(code)
                                    ? 'badge'
                                    : 'badge badge-sev-major'
                                }
                              >
                                {differenceLabel(code)}
                              </span>
                            </li>
                          ))}
                        </ul>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}

        {customers.isSuccess &&
          customers.data.rows.some((row) =>
            hasRealMismatch(row.differenceCodes),
          ) && (
            <p className="muted">
              不整合がある契約は、詳細画面で「差分を確認（再同期プレビュー）」
              を実行してから対応してください。plan を直接変更する操作はありません。
            </p>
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
            disabled={!customers.data?.hasMore}
            onClick={() => setPage((c) => c + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
