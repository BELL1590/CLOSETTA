import { useEffect, useMemo, useRef, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { contextOf, useAdminSession } from '../auth/adminSession';
import { shortenId } from '../../lib/permissions';
import {
  addInternalNote,
  assignTicket,
  fetchTicketDetail,
  fetchTicketEvents,
  fetchTicketLabels,
  fetchTicketMacros,
  fetchTicketMessages,
  fetchTicketNotes,
  fetchTicketNotificationDetail,
  fetchTicketPushJobState,
  markOpsTicketRead,
  postTicketReply,
  setTicketLabels,
  ticketErrorMessage,
  toTicketErrorCode,
  updateTicketPriority,
  updateTicketStatus,
  type TicketErrorCode,
} from './ticketApi';
import {
  ALLOWED_TRANSITIONS,
  MAX_NOTE_LENGTH,
  MAX_REPLY_LENGTH,
  SLA_LABELS,
  TICKET_CATEGORY_LABELS,
  TICKET_PRIORITIES,
  TICKET_PRIORITY_LABELS,
  TICKET_SOURCE_LABELS,
  TICKET_STATUS_LABELS,
  applyMacroTemplate,
  notificationStatusLabel,
  outboxErrorLabel,
  PUSH_DELIVERY_DISCLAIMER,
  PUSH_JOB_STATUS_LABELS,
  pushJobStatusLabel,
  slaState,
  type TicketPriority,
  type TicketStatus,
} from './ticketTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const EVENT_LABELS: Record<string, string> = {
  ticket_created: '問い合わせ作成',
  user_replied: '利用者が返信',
  admin_replied: '担当者が返信',
  internal_note_added: '内部メモ追加',
  status_changed: '状態変更',
  priority_changed: '優先度変更',
  assigned: '担当割当',
  unassigned: '担当解除',
  label_added: 'ラベル変更',
  label_removed: 'ラベル削除',
  marked_spam: 'スパム指定',
  reopened: '再オープン',
  resolved: '解決',
  closed: 'クローズ',
  // Phase OPS-3.1
  notification_queued: '通知を作成',
  notification_sent: '通知を送信',
  notification_failed: '通知に失敗',
  notification_skipped: '通知対象外',
};

type Tab = 'notes' | 'events';

/// 問い合わせ詳細（実装指示書 §12.4〜§12.9）。
///
/// - 会話は plain text として表示する（HTML を描画しない・自動リンク化しない）
/// - メールはマスク済みのみ（全文は取得も表示もしない）
/// - 内部メモは「内部メモ」ラベルを必ず添える（色だけに依存しない）
/// - 状態変更・割当・優先度は Optimistic Lock（updatedAt）付き
export function TicketDetailPage() {
  const { ticketId = '' } = useParams();
  const queryClient = useQueryClient();
  const { state } = useAdminSession();
  const context = contextOf(state);

  const [replyBody, setReplyBody] = useState('');
  const [noteBody, setNoteBody] = useState('');
  const [tab, setTab] = useState<Tab>('notes');
  const [errorCode, setErrorCode] = useState<TicketErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const detail = useQuery({
    queryKey: ['ops', 'tickets', 'detail', ticketId],
    queryFn: () => fetchTicketDetail(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  const messages = useQuery({
    queryKey: ['ops', 'tickets', 'messages', ticketId],
    queryFn: () => fetchTicketMessages(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  const notes = useQuery({
    queryKey: ['ops', 'tickets', 'notes', ticketId],
    queryFn: () => fetchTicketNotes(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  const events = useQuery({
    queryKey: ['ops', 'tickets', 'events', ticketId],
    queryFn: () => fetchTicketEvents(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  const labels = useQuery({
    queryKey: ['ops', 'tickets', 'labels'],
    queryFn: fetchTicketLabels,
    retry: false,
  });

  const macros = useQuery({
    queryKey: ['ops', 'tickets', 'macros'],
    queryFn: fetchTicketMacros,
    retry: false,
  });

  // Phase OPS-3.1: 未読件数・通知状態（Outbox は直接読めないため RPC）。
  const notification = useQuery({
    queryKey: ['ops', 'tickets', 'notification', ticketId],
    queryFn: () => fetchTicketNotificationDetail(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  // Phase OPS-4 §1: Push Job 側の状態は Outbox とは別物として取得する。
  const pushJob = useQuery({
    queryKey: ['ops', 'tickets', 'push-job', ticketId],
    queryFn: () => fetchTicketPushJobState(ticketId),
    retry: false,
    enabled: ticketId.length > 0,
  });

  // 会話の表示に成功した後にだけ既読化する（開く前に既読にしない）。
  const markedReadFor = useRef<string | null>(null);
  const messagesLoaded = messages.isSuccess && detail.isSuccess;
  useEffect(() => {
    if (!messagesLoaded) return;
    if (markedReadFor.current === ticketId) return;
    markedReadFor.current = ticketId;
    // 既読化の失敗は閲覧を妨げない（画面へは出さない）。
    void markOpsTicketRead(ticketId).catch(() => {});
  }, [messagesLoaded, ticketId]);

  const expectedUpdatedAt = detail.data?.updatedAt ?? '';

  function invalidate() {
    void queryClient.invalidateQueries({ queryKey: ['ops', 'tickets'] });
  }

  function handleError(error: unknown) {
    setNotice(null);
    setErrorCode(toTicketErrorCode(error));
  }

  const reply = useMutation({
    mutationFn: () =>
      postTicketReply({
        ticketId,
        body: replyBody.trim(),
        // 二重送信防止。押すたびに新しいキーを発行する。
        clientMessageId: crypto.randomUUID(),
        expectedUpdatedAt,
      }),
    onSuccess: (result) => {
      setErrorCode(null);
      setNotice(
        result.duplicate ? '既に送信済みです。' : '返信を送信しました。',
      );
      // 送信成功後だけ入力を空にする（失敗時は本文を保持する）。
      setReplyBody('');
      invalidate();
    },
    onError: handleError,
  });

  const note = useMutation({
    mutationFn: () => addInternalNote(ticketId, noteBody.trim()),
    onSuccess: () => {
      setErrorCode(null);
      setNotice('内部メモを追加しました。');
      setNoteBody('');
      invalidate();
    },
    onError: handleError,
  });

  const changeStatus = useMutation({
    mutationFn: (status: TicketStatus) =>
      updateTicketStatus({ ticketId, status, expectedUpdatedAt }),
    onSuccess: (result) => {
      setErrorCode(null);
      setNotice(`状態を「${TICKET_STATUS_LABELS[result.status]}」にしました。`);
      invalidate();
    },
    onError: handleError,
  });

  const changePriority = useMutation({
    mutationFn: (priority: TicketPriority) =>
      updateTicketPriority({ ticketId, priority, expectedUpdatedAt }),
    onSuccess: (result) => {
      setErrorCode(null);
      setNotice(
        `優先度を「${TICKET_PRIORITY_LABELS[result.priority]}」にしました。`,
      );
      invalidate();
    },
    onError: handleError,
  });

  const assign = useMutation({
    mutationFn: (adminId: string | null) =>
      assignTicket({ ticketId, adminId, expectedUpdatedAt }),
    onSuccess: (result) => {
      setErrorCode(null);
      setNotice(
        result.assignedAdminId === null
          ? '担当を解除しました。'
          : '担当を設定しました。',
      );
      invalidate();
    },
    onError: handleError,
  });

  const changeLabels = useMutation({
    mutationFn: (labelKeys: string[]) =>
      setTicketLabels({ ticketId, labelKeys, expectedUpdatedAt }),
    onSuccess: () => {
      setErrorCode(null);
      setNotice('ラベルを更新しました。');
      invalidate();
    },
    onError: handleError,
  });

  const sla = useMemo(() => {
    if (!detail.data) return 'none' as const;
    return slaState({
      firstResponseDueAt: detail.data.firstResponseDueAt,
      firstRespondedAt: detail.data.firstRespondedAt,
      status: detail.data.status,
    });
  }, [detail.data]);

  if (detail.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (detail.isError) {
    return (
      <section className="page">
        <header className="page-header">
          <h1>問い合わせ詳細</h1>
        </header>
        <div className="card">
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(toTicketErrorCode(detail.error))}（
            {toTicketErrorCode(detail.error)}）
          </p>
          <Link to="/tickets">一覧へ戻る</Link>
        </div>
      </section>
    );
  }

  const ticket = detail.data;
  const nextStatuses = ALLOWED_TRANSITIONS[ticket.status];
  const busy =
    reply.isPending ||
    note.isPending ||
    changeStatus.isPending ||
    changePriority.isPending ||
    assign.isPending ||
    changeLabels.isPending;

  return (
    <section className="page page-wide">
      <header className="page-header">
        <h1 className="mono">{ticket.publicId}</h1>
        <span className={`badge badge-tk-${ticket.status}`}>
          {TICKET_STATUS_LABELS[ticket.status]}
        </span>
        <span className={`badge badge-sla-${sla}`}>{SLA_LABELS[sla]}</span>
        <Link to="/tickets">一覧へ戻る</Link>
      </header>

      <div aria-live="polite">
        {errorCode !== null && (
          <p className="alert alert-error" role="alert">
            {ticketErrorMessage(errorCode)}（{errorCode}）
          </p>
        )}
        {notice !== null && (
          <p className="alert alert-warn" role="status">
            {notice}
          </p>
        )}
      </div>

      <div className="ticket-layout">
        <div className="ticket-main">
          <div className="card">
            <h2>{ticket.subject}</h2>
            {messages.isPending && <p role="status">読み込み中…</p>}
            {messages.isError && (
              <p className="alert alert-error" role="alert">
                {ticketErrorMessage(toTicketErrorCode(messages.error))}（
                {toTicketErrorCode(messages.error)}）
              </p>
            )}
            {messages.isSuccess && (
              <ol className="thread">
                {messages.data.map((m) => (
                  <li key={m.id} className={`thread-item thread-${m.sender_type}`}>
                    <div className="thread-head">
                      <span className="thread-sender">
                        {m.sender_type === 'user'
                          ? '利用者'
                          : m.sender_type === 'admin'
                            ? '担当者'
                            : 'システム'}
                      </span>
                      <span className="muted">
                        {formatLocalDateTime(m.created_at)}
                      </span>
                    </div>
                    {/* plain text として表示する。HTML を描画せず、
                        リンクの自動生成もしない。 */}
                    <p className="thread-body">{m.body}</p>
                  </li>
                ))}
              </ol>
            )}
          </div>

          <PermissionGate
            permission="ticket.reply"
            fallback={
              <div className="card">
                <p className="muted">
                  返信には ticket.reply 権限が必要です（閲覧のみ可能）。
                </p>
              </div>
            }
          >
            <div className="card">
              <h2>利用者へ返信</h2>
              {macros.isSuccess && macros.data.length > 0 && (
                <div className="form-field">
                  <label htmlFor="tk-macro">定型文を挿入</label>
                  <select
                    id="tk-macro"
                    value=""
                    onChange={(e) => {
                      const macro = macros.data.find((x) => x.id === e.target.value);
                      if (!macro) return;
                      setReplyBody((current) =>
                        `${current}${current.length > 0 ? '\n\n' : ''}` +
                        applyMacroTemplate(macro.body_template, {
                          publicId: ticket.publicId,
                        }),
                      );
                    }}
                  >
                    <option value="">選択してください</option>
                    {macros.data
                      .filter((m) => m.is_active)
                      .map((m) => (
                        <option key={m.id} value={m.id}>
                          {m.name}
                        </option>
                      ))}
                  </select>
                  <p className="muted">
                    差し込みは <code>{'{{public_id}}'}</code> と{' '}
                    <code>{'{{app_name}}'}</code> のみです（利用者情報は自動で
                    入りません）。
                  </p>
                </div>
              )}

              <div className="form-field form-field-wide">
                <label htmlFor="tk-reply">
                  返信本文（{replyBody.trim().length} / {MAX_REPLY_LENGTH}）
                </label>
                <textarea
                  id="tk-reply"
                  rows={6}
                  maxLength={MAX_REPLY_LENGTH}
                  value={replyBody}
                  onChange={(e) => setReplyBody(e.target.value)}
                />
                <p className="muted">
                  送信すると状態が「利用者待ち」になります。書式は付きません
                  （プレーンテキスト）。
                </p>
              </div>
              <button
                type="button"
                className="btn btn-primary"
                disabled={busy || replyBody.trim().length === 0}
                onClick={() => reply.mutate()}
              >
                {reply.isPending ? '送信中…' : '返信を送信'}
              </button>
            </div>
          </PermissionGate>

          <div className="card">
            <div className="tab-row" role="tablist">
              <button
                type="button"
                role="tab"
                aria-selected={tab === 'notes'}
                className={tab === 'notes' ? 'tab tab-active' : 'tab'}
                onClick={() => setTab('notes')}
              >
                内部メモ
              </button>
              <button
                type="button"
                role="tab"
                aria-selected={tab === 'events'}
                className={tab === 'events' ? 'tab tab-active' : 'tab'}
                onClick={() => setTab('events')}
              >
                履歴
              </button>
            </div>

            {tab === 'notes' && (
              <>
                <p className="alert alert-warn" role="note">
                  内部メモ：利用者には表示されません。作成後の編集・削除はできません。
                </p>
                <PermissionGate permission="ticket.reply">
                  <div className="form-field form-field-wide">
                    <label htmlFor="tk-note">
                      内部メモ（{noteBody.trim().length} / {MAX_NOTE_LENGTH}）
                    </label>
                    <textarea
                      id="tk-note"
                      rows={3}
                      maxLength={MAX_NOTE_LENGTH}
                      value={noteBody}
                      onChange={(e) => setNoteBody(e.target.value)}
                    />
                  </div>
                  <button
                    type="button"
                    className="btn btn-secondary"
                    disabled={busy || noteBody.trim().length === 0}
                    onClick={() => note.mutate()}
                  >
                    {note.isPending ? '追加中…' : '内部メモを追加'}
                  </button>
                </PermissionGate>

                {notes.isSuccess && notes.data.length === 0 && (
                  <p role="status">内部メモはまだありません。</p>
                )}
                {notes.isSuccess && notes.data.length > 0 && (
                  <ul className="note-list">
                    {notes.data.map((n) => (
                      <li key={n.id} className="note-item">
                        <div className="thread-head">
                          <span className="badge badge-internal">内部メモ</span>
                          <span className="mono muted">
                            {shortenId(n.author_admin_id)}
                          </span>
                          <span className="muted">
                            {formatLocalDateTime(n.created_at)}
                          </span>
                        </div>
                        <p className="thread-body">{n.body}</p>
                      </li>
                    ))}
                  </ul>
                )}
              </>
            )}

            {tab === 'events' && (
              <>
                {events.isSuccess && events.data.length === 0 && (
                  <p role="status">履歴はありません。</p>
                )}
                {events.isSuccess && events.data.length > 0 && (
                  <ul className="status-list">
                    {events.data.map((e) => (
                      <li key={e.id}>
                        <span>
                          {EVENT_LABELS[e.event_type] ?? e.event_type}
                          {e.actor_admin_id !== null && (
                            <span className="mono muted">
                              {' '}
                              / {shortenId(e.actor_admin_id)}
                            </span>
                          )}
                        </span>
                        <span className="muted">
                          {formatLocalDateTime(e.created_at)}
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
              </>
            )}
          </div>
        </div>

        <aside className="ticket-side">
          <div className="card">
            <h2>属性</h2>
            <dl className="kv kv-narrow">
              <div>
                <dt>カテゴリ</dt>
                <dd>{TICKET_CATEGORY_LABELS[ticket.category]}</dd>
              </div>
              <div>
                <dt>経路</dt>
                <dd>{TICKET_SOURCE_LABELS[ticket.source]}</dd>
              </div>
              <div>
                <dt>OS</dt>
                <dd>{ticket.platform ?? '-'}</dd>
              </div>
              <div>
                <dt>アプリ</dt>
                <dd>{ticket.appVersion ?? '-'}</dd>
              </div>
              <div>
                <dt>連絡先</dt>
                <dd>{ticket.contactEmailMasked ?? '（未登録）'}</dd>
              </div>
              <div>
                <dt>アカウント</dt>
                <dd>{ticket.hasUser ? 'ログイン済み' : '未ログイン'}</dd>
              </div>
            </dl>
            <p className="muted">
              メールアドレスは一部を伏せて表示しています（全文は取得していません）。
            </p>
          </div>

          {/* Phase OPS-5: 課金カテゴリの問い合わせから返金・課金確認へ。
              User ID は画面から渡さず、サーバー側で解決する。
              Ticket 本文はコピーしない。Ticket の状態も自動変更しない。 */}
          {ticket.category === 'premium_billing' && (
            <PermissionGate permission="billing.read">
              <div className="card">
                <h2>課金・返金</h2>
                <p className="hint">
                  この問い合わせは課金カテゴリです。契約状態の確認や返金申請は
                  課金・契約の画面から行います。
                  返金の承認はストア返金の実行ではありません。
                </p>
                <Link className="btn btn-secondary btn-inline" to="/billing">
                  課金状態を確認
                </Link>
                <PermissionGate permission="refund.request">
                  <Link
                    className="btn btn-secondary btn-inline"
                    to={`/billing/refunds?ticket=${ticket.publicId}`}
                  >
                    返金申請を確認・作成
                  </Link>
                </PermissionGate>
                <p className="muted">
                  受付番号 <span className="mono">{ticket.publicId}</span> を
                  返金申請の「関連する問い合わせ番号」に入力すると紐づきます。
                </p>
              </div>
            </PermissionGate>
          )}

          <div className="card">
            <h2>未読・通知</h2>
            {notification.isPending && <p role="status">読み込み中…</p>}
            {notification.isError && (
              <p className="alert alert-error" role="alert">
                {ticketErrorMessage(toTicketErrorCode(notification.error))}（
                {toTicketErrorCode(notification.error)}）
              </p>
            )}
            {notification.isSuccess && (
              <>
                <dl className="kv kv-narrow">
                  <div>
                    <dt>利用者の未読</dt>
                    <dd>{notification.data.userUnreadCount}</dd>
                  </div>
                  <div>
                    <dt>運営の未読</dt>
                    <dd>{notification.data.adminUnreadCount}</dd>
                  </div>
                  <div>
                    <dt>Outboxの状態</dt>
                    <dd>
                      {notificationStatusLabel(
                        notification.data.notificationStatus,
                        notification.data.hasUser,
                      )}
                    </dd>
                  </div>
                  <div>
                    <dt>通知待ち</dt>
                    <dd>{notification.data.pendingCount}</dd>
                  </div>
                  <div>
                    <dt>通知失敗</dt>
                    <dd>{notification.data.failedCount}</dd>
                  </div>
                  <div>
                    <dt>最終更新</dt>
                    <dd>
                      {formatLocalDateTime(
                        notification.data.notificationUpdatedAt,
                      )}
                    </dd>
                  </div>
                </dl>
                {outboxErrorLabel(notification.data.notificationErrorCode) !==
                  null && (
                  <p className="muted">
                    {outboxErrorLabel(notification.data.notificationErrorCode)}
                  </p>
                )}
                {!notification.data.hasUser && (
                  <p className="muted">
                    未ログインの問い合わせには通知できません。メール通知は未実装です。
                  </p>
                )}
              </>
            )}

            {/* Phase OPS-4 §1: Outbox と Push Job を分離して表示する。
                どちらの sent も端末到達を保証しない。 */}
            {pushJob.isError && (
              <p className="muted">Push送信ジョブの状態を取得できませんでした。</p>
            )}
            {pushJob.isSuccess && (
              <dl className="kv kv-narrow">
                <div>
                  <dt>Push送信ジョブ</dt>
                  <dd>{pushJobStatusLabel(pushJob.data.latestStatus)}</dd>
                </div>
                <div>
                  <dt>{PUSH_JOB_STATUS_LABELS.sent}</dt>
                  <dd>{pushJob.data.sent}</dd>
                </div>
                <div>
                  <dt>{PUSH_JOB_STATUS_LABELS.skipped}</dt>
                  <dd>{pushJob.data.skipped}</dd>
                </div>
                <div>
                  <dt>{PUSH_JOB_STATUS_LABELS.failed}</dt>
                  <dd>{pushJob.data.failed}</dd>
                </div>
              </dl>
            )}
            <p className="muted">{PUSH_DELIVERY_DISCLAIMER}</p>
            <p className="muted">
              通知の宛先（Push Token・メールアドレス）は保存も表示もしていません。
            </p>
          </div>

          <div className="card">
            <h2>状態</h2>
            <PermissionGate
              permission="ticket.reply"
              fallback={<p className="muted">状態変更には権限が必要です。</p>}
            >
              <div className="form-field">
                <label htmlFor="tk-next-status">状態を変更</label>
                <select
                  id="tk-next-status"
                  value=""
                  disabled={busy}
                  onChange={(e) => {
                    if (e.target.value === '') return;
                    changeStatus.mutate(e.target.value as TicketStatus);
                  }}
                >
                  <option value="">選択してください</option>
                  {nextStatuses.map((s) => (
                    <option key={s} value={s}>
                      {TICKET_STATUS_LABELS[s]}
                    </option>
                  ))}
                </select>
                <p className="muted">
                  クローズ・再オープン・スパム指定には ticket.manage が必要です。
                </p>
              </div>
            </PermissionGate>

            <PermissionGate permission="ticket.manage">
              <div className="form-field">
                <label htmlFor="tk-priority-select">優先度</label>
                <select
                  id="tk-priority-select"
                  value={ticket.priority}
                  disabled={busy}
                  onChange={(e) =>
                    changePriority.mutate(e.target.value as TicketPriority)
                  }
                >
                  {TICKET_PRIORITIES.map((p) => (
                    <option key={p} value={p}>
                      {TICKET_PRIORITY_LABELS[p]}
                    </option>
                  ))}
                </select>
              </div>
            </PermissionGate>
          </div>

          <div className="card">
            <h2>担当</h2>
            <p>
              現在:{' '}
              <span className="mono">
                {ticket.assignedAdminId === null
                  ? '未担当'
                  : shortenId(ticket.assignedAdminId)}
              </span>
            </p>
            <PermissionGate
              permission="ticket.assign"
              fallback={<p className="muted">担当割当には権限が必要です。</p>}
            >
              <div className="button-row">
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={busy || context === null}
                  onClick={() => assign.mutate(context?.userId ?? null)}
                >
                  自分に割り当てる
                </button>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={busy || ticket.assignedAdminId === null}
                  onClick={() => assign.mutate(null)}
                >
                  未担当に戻す
                </button>
              </div>
            </PermissionGate>
          </div>

          <div className="card">
            <h2>ラベル</h2>
            <PermissionGate
              permission="ticket.reply"
              fallback={
                <ul className="chip-list">
                  {ticket.labelKeys.map((key) => (
                    <li key={key} className="chip">
                      {key}
                    </li>
                  ))}
                </ul>
              }
            >
              {(labels.data ?? []).filter((l) => l.is_active).map((label) => {
                const checked = ticket.labelKeys.includes(label.label_key);
                return (
                  <label key={label.id} className="checkbox-label checkbox-block">
                    <input
                      type="checkbox"
                      checked={checked}
                      disabled={busy}
                      onChange={() => {
                        const next = checked
                          ? ticket.labelKeys.filter((k) => k !== label.label_key)
                          : [...ticket.labelKeys, label.label_key];
                        changeLabels.mutate(next);
                      }}
                    />
                    {label.name}
                  </label>
                );
              })}
            </PermissionGate>
          </div>

          <div className="card">
            <h2>日時</h2>
            <dl className="kv kv-narrow">
              <div>
                <dt>作成</dt>
                <dd>{formatLocalDateTime(ticket.createdAt)}</dd>
              </div>
              <div>
                <dt>初回返信期限</dt>
                <dd>{formatLocalDateTime(ticket.firstResponseDueAt)}</dd>
              </div>
              <div>
                <dt>初回返信</dt>
                <dd>{formatLocalDateTime(ticket.firstRespondedAt)}</dd>
              </div>
              <div>
                <dt>解決期限</dt>
                <dd>{formatLocalDateTime(ticket.resolutionDueAt)}</dd>
              </div>
              <div>
                <dt>最終更新</dt>
                <dd>{formatLocalDateTime(ticket.lastMessageAt)}</dd>
              </div>
            </dl>
          </div>
        </aside>
      </div>
    </section>
  );
}
