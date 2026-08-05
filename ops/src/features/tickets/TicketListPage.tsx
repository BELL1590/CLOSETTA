import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { shortenId } from '../../lib/permissions';
import {
  fetchNotificationOutboxSummary,
  fetchTicketLabels,
  fetchTicketNotificationStates,
  fetchTickets,
  fetchTicketSummary,
  ticketErrorMessage,
  toTicketErrorCode,
  type TicketQuery,
} from './ticketApi';
import {
  SLA_LABELS,
  TICKET_CATEGORIES,
  TICKET_CATEGORY_LABELS,
  TICKET_PRIORITIES,
  TICKET_PRIORITY_LABELS,
  TICKET_SOURCES,
  TICKET_SOURCE_LABELS,
  TICKET_STATUSES,
  TICKET_STATUS_LABELS,
  notificationStatusLabel,
  outboxErrorLabel,
  PUSH_DELIVERY_DISCLAIMER,
  slaState,
  type TicketCategory,
  type TicketPriority,
  type TicketSource,
  type TicketStatus,
} from './ticketTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 25;

/// 問い合わせ一覧（実装指示書 §12.2 / §12.3）。
/// 取得失敗時は 0 を表示せず、取得失敗を表示する。
export function TicketListPage() {
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<TicketStatus | ''>('');
  const [priority, setPriority] = useState<TicketPriority | ''>('');
  const [category, setCategory] = useState<TicketCategory | ''>('');
  const [source, setSource] = useState<TicketSource | ''>('');
  const [labelKey, setLabelKey] = useState('');
  const [keyword, setKeyword] = useState('');
  const [unassigned, setUnassigned] = useState(false);
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [slaBreachedOnly, setSlaBreachedOnly] = useState(false);
  const [createdFrom, setCreatedFrom] = useState('');
  // Phase OPS-3.1: 通知失敗・Guest の絞り込み（取得後に交差させる）。
  const [notifyFailedOnly, setNotifyFailedOnly] = useState(false);
  const [guestOnly, setGuestOnly] = useState(false);

  const summary = useQuery({
    queryKey: ['ops', 'tickets', 'summary'],
    queryFn: fetchTicketSummary,
    retry: false,
    staleTime: 30_000,
  });

  const labels = useQuery({
    queryKey: ['ops', 'tickets', 'labels'],
    queryFn: fetchTicketLabels,
    retry: false,
  });

  const query: TicketQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(priority ? { priority } : {}),
    ...(category ? { category } : {}),
    ...(source ? { source } : {}),
    ...(labelKey ? { labelKey } : {}),
    ...(keyword ? { keyword } : {}),
    ...(unassigned ? { unassigned: true } : {}),
    ...(unreadOnly ? { unreadOnly: true } : {}),
    ...(slaBreachedOnly ? { slaBreachedOnly: true } : {}),
    ...(createdFrom ? { createdFrom: new Date(createdFrom).toISOString() } : {}),
  };

  const tickets = useQuery({
    queryKey: ['ops', 'tickets', 'list', query],
    queryFn: () => fetchTickets(query),
    retry: false,
  });

  const ticketIds = (tickets.data?.rows ?? []).map((row) => row.id);
  // 未読・通知状態は Outbox 集計 RPC から取る（テーブルは直接読めない）。
  const notifications = useQuery({
    queryKey: ['ops', 'tickets', 'notifications', ticketIds],
    queryFn: () => fetchTicketNotificationStates(ticketIds),
    enabled: ticketIds.length > 0,
    retry: false,
  });

  const outbox = useQuery({
    queryKey: ['ops', 'tickets', 'outbox-summary'],
    queryFn: fetchNotificationOutboxSummary,
    retry: false,
    staleTime: 30_000,
  });

  const visibleRows = (tickets.data?.rows ?? []).filter((row) => {
    const state = notifications.data?.get(row.id);
    if (guestOnly && row.source !== 'app_guest') return false;
    if (notifyFailedOnly) {
      const status = state?.notificationStatus;
      if (status !== 'failed' && status !== 'skipped') return false;
    }
    return true;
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
        <h1>問い合わせ管理</h1>
        <Link className="btn btn-secondary btn-inline" to="/tickets/macros">
          定型文
        </Link>
      </header>

      <div className="card">
        <h2>概要</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(toTicketErrorCode(summary.error))}（
            {toTicketErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <>
            <dl className="kv">
              <div>
                <dt>新規</dt>
                <dd>{summary.data.newCount}</dd>
              </div>
              <div>
                <dt>要対応</dt>
                <dd>{summary.data.waitingForSupportCount}</dd>
              </div>
              <div>
                <dt>利用者待ち</dt>
                <dd>{summary.data.waitingForUserCount}</dd>
              </div>
              <div>
                <dt>SLA超過</dt>
                <dd>{summary.data.slaBreachedCount}</dd>
              </div>
              <div>
                <dt>緊急・高</dt>
                <dd>{summary.data.urgentCount}</dd>
              </div>
              <div>
                <dt>未担当</dt>
                <dd>{summary.data.unassignedCount}</dd>
              </div>
              <div>
                <dt>今日の作成</dt>
                <dd>{summary.data.createdTodayCount}</dd>
              </div>
              <div>
                <dt>今日の初回返信</dt>
                <dd>{summary.data.firstRespondedTodayCount}</dd>
              </div>
              <div>
                <dt>今日の解決</dt>
                <dd>{summary.data.resolvedTodayCount}</dd>
              </div>
            </dl>
            <p className="muted">
              最終更新: {formatLocalDateTime(summary.data.generatedAt)}
            </p>
          </>
        )}
      </div>

      <div className="card">
        <h2>絞り込み</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="tk-status">状態</label>
            <select
              id="tk-status"
              value={status}
              onChange={(e) =>
                resetPage(setStatus)(e.target.value as TicketStatus | '')
              }
            >
              <option value="">すべて</option>
              {TICKET_STATUSES.map((v) => (
                <option key={v} value={v}>
                  {TICKET_STATUS_LABELS[v]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="tk-priority">優先度</label>
            <select
              id="tk-priority"
              value={priority}
              onChange={(e) =>
                resetPage(setPriority)(e.target.value as TicketPriority | '')
              }
            >
              <option value="">すべて</option>
              {TICKET_PRIORITIES.map((v) => (
                <option key={v} value={v}>
                  {TICKET_PRIORITY_LABELS[v]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="tk-category">カテゴリ</label>
            <select
              id="tk-category"
              value={category}
              onChange={(e) =>
                resetPage(setCategory)(e.target.value as TicketCategory | '')
              }
            >
              <option value="">すべて</option>
              {TICKET_CATEGORIES.map((v) => (
                <option key={v} value={v}>
                  {TICKET_CATEGORY_LABELS[v]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="tk-source">経路</label>
            <select
              id="tk-source"
              value={source}
              onChange={(e) =>
                resetPage(setSource)(e.target.value as TicketSource | '')
              }
            >
              <option value="">すべて</option>
              {TICKET_SOURCES.map((v) => (
                <option key={v} value={v}>
                  {TICKET_SOURCE_LABELS[v]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="tk-label">ラベル</label>
            <select
              id="tk-label"
              value={labelKey}
              onChange={(e) => resetPage(setLabelKey)(e.target.value)}
            >
              <option value="">すべて</option>
              {(labels.data ?? []).map((l) => (
                <option key={l.id} value={l.label_key}>
                  {l.name}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="tk-keyword">受付番号 / 件名</label>
            <input
              id="tk-keyword"
              value={keyword}
              onChange={(e) => resetPage(setKeyword)(e.target.value.trim())}
            />
          </div>
          <div>
            <label htmlFor="tk-from">作成日（以降）</label>
            <input
              id="tk-from"
              type="date"
              value={createdFrom}
              onChange={(e) => resetPage(setCreatedFrom)(e.target.value)}
            />
          </div>
        </div>
        <div className="button-row">
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={unassigned}
              onChange={(e) => resetPage(setUnassigned)(e.target.checked)}
            />
            未担当のみ
          </label>
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={unreadOnly}
              onChange={(e) => resetPage(setUnreadOnly)(e.target.checked)}
            />
            未読のみ
          </label>
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={slaBreachedOnly}
              onChange={(e) => resetPage(setSlaBreachedOnly)(e.target.checked)}
            />
            SLA超過のみ
          </label>
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={notifyFailedOnly}
              onChange={(e) => setNotifyFailedOnly(e.target.checked)}
            />
            通知失敗のみ
          </label>
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={guestOnly}
              onChange={(e) => setGuestOnly(e.target.checked)}
            />
            Guestのみ
          </label>
        </div>
      </div>

      <div className="card">
        <h2>返信通知の状況</h2>
        <p className="hint">
          通知は返信と同じ処理で「通知待ち」として作られ、別のワーカーが
          Push送信キューへ渡します。未ログイン（Guest）の問い合わせには
          通知できません。メール通知は未実装です。
        </p>
        <p className="hint">{PUSH_DELIVERY_DISCLAIMER}</p>
        {outbox.isPending && <p role="status">読み込み中…</p>}
        {outbox.isError && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(toTicketErrorCode(outbox.error))}（
            {toTicketErrorCode(outbox.error)}）
          </p>
        )}
        {outbox.isSuccess && (
          <dl className="kv">
            <div>
              <dt>通知待ち</dt>
              <dd>{outbox.data.pending}</dd>
            </div>
            <div>
              <dt>処理中</dt>
              <dd>{outbox.data.processing}</dd>
            </div>
            <div>
              <dt>Pushキュー投入済み</dt>
              <dd>{outbox.data.sent}</dd>
            </div>
            <div>
              <dt>Push登録失敗</dt>
              <dd>{outbox.data.failed}</dd>
            </div>
            <div>
              <dt>通知対象外</dt>
              <dd>{outbox.data.skipped}</dd>
            </div>
          </dl>
        )}
      </div>

      <div className="card">
        <h2>一覧</h2>
        {tickets.isPending && <p role="status">読み込み中…</p>}
        {tickets.isError && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(toTicketErrorCode(tickets.error))}（
            {toTicketErrorCode(tickets.error)}）
          </p>
        )}
        {tickets.isSuccess && visibleRows.length === 0 && (
          <p role="status">該当する問い合わせはありません。</p>
        )}
        {tickets.isSuccess && visibleRows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">受付番号</th>
                  <th scope="col">状態</th>
                  <th scope="col">優先度</th>
                  <th scope="col">カテゴリ</th>
                  <th scope="col">件名</th>
                  <th scope="col">経路</th>
                  <th scope="col">担当</th>
                  <th scope="col">未読</th>
                  <th scope="col">通知</th>
                  <th scope="col">SLA</th>
                  <th scope="col">最終更新</th>
                  <th scope="col">作成日時</th>
                </tr>
              </thead>
              <tbody>
                {visibleRows.map((row) => {
                  const sla = slaState({
                    firstResponseDueAt: row.first_response_due_at,
                    firstRespondedAt: row.first_responded_at,
                    status: row.status,
                  });
                  const state = notifications.data?.get(row.id);
                  const hasUser = state?.hasUser ??
                    row.source !== 'app_guest';
                  const failure = outboxErrorLabel(
                    state?.lastFailureCode ?? null,
                  );
                  return (
                    <tr key={row.id}>
                      <td>
                        <Link to={`/tickets/${row.id}`} className="mono">
                          {row.public_id}
                        </Link>
                      </td>
                      <td>
                        <span className={`badge badge-tk-${row.status}`}>
                          {TICKET_STATUS_LABELS[row.status]}
                        </span>
                      </td>
                      <td>
                        <span className={`badge badge-pr-${row.priority}`}>
                          {TICKET_PRIORITY_LABELS[row.priority]}
                        </span>
                      </td>
                      <td>{TICKET_CATEGORY_LABELS[row.category]}</td>
                      <td>{row.subject}</td>
                      <td>{TICKET_SOURCE_LABELS[row.source]}</td>
                      <td className="mono">
                        {row.assigned_admin_id === null
                          ? '未担当'
                          : shortenId(row.assigned_admin_id)}
                      </td>
                      <td>
                        {state !== undefined
                          ? state.adminUnreadCount > 0
                            ? `未読 ${state.adminUnreadCount}`
                            : '-'
                          : row.unread_by_admin
                            ? '未読'
                            : '-'}
                      </td>
                      <td>
                        {notificationStatusLabel(
                          state?.notificationStatus ?? null,
                          hasUser,
                        )}
                        {failure !== null && (
                          <>
                            <br />
                            <span className="hint">{failure}</span>
                          </>
                        )}
                      </td>
                      <td>
                        <span className={`badge badge-sla-${sla}`}>
                          {SLA_LABELS[sla]}
                        </span>
                      </td>
                      <td>{formatLocalDateTime(row.last_message_at)}</td>
                      <td>{formatLocalDateTime(row.created_at)}</td>
                    </tr>
                  );
                })}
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
            disabled={!tickets.data?.hasMore}
            onClick={() => setPage((c) => c + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
