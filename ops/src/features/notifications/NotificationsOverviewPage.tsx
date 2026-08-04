import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { shortenId } from '../../lib/permissions';
import {
  fetchBroadcasts,
  fetchNotificationSummary,
  notifyErrorMessage,
  toNotifyErrorCode,
  type BroadcastQuery,
} from './notificationApi';
import {
  BROADCAST_STATUS_LABELS,
  BROADCAST_STATUSES,
  PLAN_LABELS,
  PLATFORM_LABELS,
  type BroadcastStatus,
} from './notificationTypes';
import { formatLocalDateTime, localTimeZoneName } from './draftState';

const PAGE_SIZE = 20;

/// 通知センターの概要 + 配信履歴。
///
/// 実データ取得に失敗したら 0 を表示せず、取得失敗を表示する（§9.4）。
/// 本文は一覧で全文表示しない（§9.10）。
export function NotificationsOverviewPage() {
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<BroadcastStatus | ''>('');
  const [createdFrom, setCreatedFrom] = useState('');
  const [createdTo, setCreatedTo] = useState('');
  const [scheduledFrom, setScheduledFrom] = useState('');
  const [createdBy, setCreatedBy] = useState('');

  const summary = useQuery({
    queryKey: ['ops', 'notifications', 'summary'],
    queryFn: fetchNotificationSummary,
    retry: false,
    staleTime: 30_000,
  });

  const query: BroadcastQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(createdBy ? { createdBy } : {}),
    ...(createdFrom ? { createdFrom: new Date(createdFrom).toISOString() } : {}),
    ...(createdTo ? { createdTo: new Date(createdTo).toISOString() } : {}),
    ...(scheduledFrom
      ? { scheduledFrom: new Date(scheduledFrom).toISOString() }
      : {}),
  };

  const broadcasts = useQuery({
    queryKey: ['ops', 'notifications', 'list', query],
    queryFn: () => fetchBroadcasts(query),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>通知センター</h1>
        <PermissionGate permission="notification.send">
          <Link className="btn btn-primary btn-inline" to="/notifications/new">
            新規配信
          </Link>
        </PermissionGate>
      </header>

      <div className="card">
        <h2>概要（直近24時間）</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            集計を取得できませんでした。（{toNotifyErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <>
            <dl className="kv">
              <div>
                <dt>配信数</dt>
                <dd>{summary.data.broadcastCount24h}</dd>
              </div>
              <div>
                <dt>送信待ち</dt>
                <dd>{summary.data.queuedCount}</dd>
              </div>
              <div>
                <dt>うち予約分</dt>
                <dd>{summary.data.scheduledCount}</dd>
              </div>
              <div>
                <dt>処理中</dt>
                <dd>{summary.data.processingCount}</dd>
              </div>
              <div>
                <dt>送信成功</dt>
                <dd>{summary.data.sentCount24h}</dd>
              </div>
              <div>
                <dt>失敗</dt>
                <dd>{summary.data.failedCount24h}</dd>
              </div>
              <div>
                <dt>無効Token</dt>
                <dd>{summary.data.invalidTokenCount}</dd>
              </div>
            </dl>
            <p className="muted">
              最終更新: {formatLocalDateTime(summary.data.generatedAt)}（
              {localTimeZoneName()}）
            </p>
          </>
        )}
      </div>

      <div className="card">
        <h2>絞り込み</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="nb-status">状態</label>
            <select
              id="nb-status"
              value={status}
              onChange={(event) => {
                setStatus(event.target.value as BroadcastStatus | '');
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {BROADCAST_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {BROADCAST_STATUS_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="nb-created-from">作成日（開始）</label>
            <input
              id="nb-created-from"
              type="date"
              value={createdFrom}
              onChange={(event) => {
                setCreatedFrom(event.target.value);
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="nb-created-to">作成日（終了）</label>
            <input
              id="nb-created-to"
              type="date"
              value={createdTo}
              onChange={(event) => {
                setCreatedTo(event.target.value);
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="nb-scheduled-from">配信予定日（以降）</label>
            <input
              id="nb-scheduled-from"
              type="date"
              value={scheduledFrom}
              onChange={(event) => {
                setScheduledFrom(event.target.value);
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="nb-created-by">作成者（UUID）</label>
            <input
              id="nb-created-by"
              value={createdBy}
              onChange={(event) => {
                setCreatedBy(event.target.value.trim());
                setPage(0);
              }}
            />
          </div>
        </div>
      </div>

      <div className="card">
        <h2>配信履歴</h2>
        {broadcasts.isPending && <p role="status">読み込み中…</p>}
        {broadcasts.isError && (
          <p className="alert alert-error" role="alert">
            {notifyErrorMessage(toNotifyErrorCode(broadcasts.error))}（
            {toNotifyErrorCode(broadcasts.error)}）
          </p>
        )}
        {broadcasts.isSuccess && broadcasts.data.rows.length === 0 && (
          <p role="status">該当する配信はありません。</p>
        )}
        {broadcasts.isSuccess && broadcasts.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">状態</th>
                  <th scope="col">タイトル</th>
                  <th scope="col">対象</th>
                  <th scope="col">配信予定</th>
                  <th scope="col">作成日時</th>
                  <th scope="col">作成者</th>
                  <th scope="col">対象端末</th>
                  <th scope="col">成功</th>
                  <th scope="col">失敗</th>
                  <th scope="col">スキップ</th>
                  <th scope="col"> </th>
                </tr>
              </thead>
              <tbody>
                {broadcasts.data.rows.map((row) => (
                  <tr key={row.id}>
                    <td>
                      <span className={`badge badge-${row.status}`}>
                        {BROADCAST_STATUS_LABELS[row.status]}
                      </span>
                    </td>
                    <td>{row.title}</td>
                    <td>
                      {PLAN_LABELS[row.audience_config?.plan ?? 'all']} /{' '}
                      {PLATFORM_LABELS[row.audience_config?.platform ?? 'all']}
                      {row.audience_config?.appVersion
                        ? ` / v${row.audience_config.appVersion}`
                        : ''}
                    </td>
                    <td>{formatLocalDateTime(row.scheduled_for)}</td>
                    <td>{formatLocalDateTime(row.created_at)}</td>
                    <td>{shortenId(row.created_by ?? '')}</td>
                    <td>{row.target_count}</td>
                    <td>{row.sent_count}</td>
                    <td>{row.failed_count}</td>
                    <td>{row.skipped_count}</td>
                    <td>
                      <Link to={`/notifications/${row.id}`}>詳細</Link>
                    </td>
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
            onClick={() => setPage((current) => Math.max(0, current - 1))}
          >
            前へ
          </button>
          <span>{page + 1} ページ目</span>
          <button
            type="button"
            className="btn btn-secondary"
            disabled={!broadcasts.data?.hasMore}
            onClick={() => setPage((current) => current + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
