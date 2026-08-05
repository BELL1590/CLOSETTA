import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useNavigate, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  billingErrorMessage,
  createRefundRequest,
  fetchBillingCustomer,
  reconcileSubscription,
  toBillingErrorCode,
  type BillingErrorCode,
} from './billingApi';
import {
  MAX_REASON_NOTE_LENGTH,
  PLAN_NOT_CHANGED_DISCLAIMER,
  RECONCILE_REASONS,
  RECONCILE_REASON_LABELS,
  RECONCILE_STATUS_LABELS,
  REFUND_REASONS,
  REFUND_REASON_LABELS,
  REFUND_STATUS_LABELS,
  WEBHOOK_STATUS_LABELS,
  differenceLabel,
  isOverrideCode,
  isWebhookAttention,
  planSourceLabel,
  storeLabel,
  type ReconcileReason,
  type ReconcileStatus,
  type RefundReason,
} from './billingTypes';
import { formatLocalDateTime } from '../notifications/draftState';

/// 契約詳細（実装指示書 §9）。
///
/// - **plan を直接変更するボタンは作らない**
/// - 再同期は Preview（差分のみ）と本実行を分ける
/// - Webhook 履歴に raw body / app_user_id / Receipt / 注文 ID を出さない
export function BillingCustomerPage() {
  const { customerRef = '' } = useParams();
  const queryClient = useQueryClient();
  const navigate = useNavigate();

  const [reason, setReason] = useState<ReconcileReason>('manual_check');
  const [refundReason, setRefundReason] = useState<RefundReason>('other');
  const [refundNote, setRefundNote] = useState('');
  const [ticketPublicId, setTicketPublicId] = useState('');
  const [errorCode, setErrorCode] = useState<BillingErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [preview, setPreview] = useState<{
    status: string;
    differenceCodes: string[];
  } | null>(null);

  const customer = useQuery({
    queryKey: ['ops', 'billing', 'customer', customerRef],
    queryFn: () => fetchBillingCustomer(customerRef),
    retry: false,
    enabled: customerRef.length > 0,
  });

  function handleError(error: unknown) {
    setNotice(null);
    setErrorCode(toBillingErrorCode(error));
  }

  const reconcile = useMutation({
    mutationFn: (previewOnly: boolean) =>
      reconcileSubscription({
        customerRef,
        reasonCode: reason,
        previewOnly,
      }),
    onSuccess: (result, previewOnly) => {
      setErrorCode(null);
      if (previewOnly) {
        setPreview({
          status: result.status ?? 'matched',
          differenceCodes: result.differenceCodes ?? [],
        });
        setNotice('差分を確認しました（データは変更していません）。');
      } else {
        setPreview(null);
        setNotice('RevenueCat の現在状態で再同期しました。');
        void queryClient.invalidateQueries({ queryKey: ['ops', 'billing'] });
      }
    },
    onError: handleError,
  });

  const createRefund = useMutation({
    mutationFn: () =>
      createRefundRequest({
        customerRef,
        ticketPublicId:
          ticketPublicId.trim().length > 0 ? ticketPublicId.trim() : null,
        reasonCode: refundReason,
        reasonNote: refundNote.trim().length > 0 ? refundNote.trim() : null,
      }),
    onSuccess: (result) => {
      setErrorCode(null);
      void queryClient.invalidateQueries({ queryKey: ['ops', 'billing'] });
      void navigate(`/billing/refunds/${result.publicId}`);
    },
    onError: handleError,
  });

  if (customer.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (customer.isError || customer.data === undefined) {
    const code = toBillingErrorCode(customer.error);
    return (
      <section className="page">
        <p className="alert alert-error" role="alert">
          {billingErrorMessage(code)}（{code}）
        </p>
        <Link className="btn btn-secondary btn-inline" to="/billing">
          一覧へ戻る
        </Link>
      </section>
    );
  }

  const detail = customer.data;
  const snapshot = detail.snapshot;

  return (
    <section className="page">
      <header className="page-header">
        <h1>
          契約詳細 <span className="mono">{detail.customerRef}</span>
        </h1>
        <Link className="btn btn-secondary btn-inline" to="/billing">
          一覧へ戻る
        </Link>
      </header>

      {errorCode !== null && (
        <p className="alert alert-error" role="alert">
          {billingErrorMessage(errorCode)}（{errorCode}）
        </p>
      )}
      {notice !== null && (
        <p className="alert alert-info" role="status">
          {notice}
        </p>
      )}

      <div className="ticket-layout">
        <div className="ticket-main">
          <div className="card">
            <h2>現在の契約</h2>
            <dl className="kv">
              <div>
                <dt>プラン</dt>
                <dd>{snapshot?.plan ?? '-'}</dd>
              </div>
              <div>
                <dt>プランの出所</dt>
                <dd>{planSourceLabel(snapshot?.planSource ?? null)}</dd>
              </div>
              <div>
                <dt>契約状態</dt>
                <dd>{snapshot?.subscriptionStatus ?? '-'}</dd>
              </div>
              <div>
                <dt>ストア</dt>
                <dd>{storeLabel(snapshot?.store ?? null)}</dd>
              </div>
              <div>
                <dt>環境</dt>
                <dd>{snapshot?.environment ?? '-'}</dd>
              </div>
              <div>
                <dt>商品 ID</dt>
                <dd className="mono">{snapshot?.productId ?? '-'}</dd>
              </div>
              <div>
                <dt>自動更新</dt>
                <dd>
                  {snapshot?.willRenew === null ||
                  snapshot?.willRenew === undefined
                    ? '-'
                    : snapshot.willRenew
                      ? 'オン'
                      : 'オフ'}
                </dd>
              </div>
              <div>
                <dt>期限</dt>
                <dd>{formatLocalDateTime(snapshot?.expiresAt ?? null)}</dd>
              </div>
              <div>
                <dt>最終同期</dt>
                <dd>{formatLocalDateTime(snapshot?.billingSyncedAt ?? null)}</dd>
              </div>
            </dl>
            <p className="muted">
              自動更新がオフでも、期限内であれば Premium は正常です。
              解約通知だけで即座に Free にはしません。
            </p>
            {snapshot?.planSource !== 'revenuecat' && (
              <p className="muted">
                このプランは運営付与（
                {planSourceLabel(snapshot?.planSource ?? null)}）です。
                RevenueCat の同期では上書きされません。
              </p>
            )}
          </div>

          <div className="card">
            <h2>検知した不整合</h2>
            {detail.differenceCodes.length === 0 && (
              <p role="status">不整合は検知されていません。</p>
            )}
            {detail.differenceCodes.length > 0 && (
              <ul className="event-list">
                {detail.differenceCodes.map((code) => (
                  <li key={code}>
                    <span
                      className={
                        isOverrideCode(code) ? 'badge' : 'badge badge-sev-major'
                      }
                    >
                      {differenceLabel(code)}
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>

          <div className="card">
            <h2>Webhook 履歴</h2>
            <p className="hint">
              受信内容そのもの（本文・レシート・注文 ID・署名）は保存していません。
            </p>
            {detail.webhookEvents.length === 0 && (
              <p role="status">履歴はありません。</p>
            )}
            {detail.webhookEvents.length > 0 && (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th scope="col">種別</th>
                      <th scope="col">環境</th>
                      <th scope="col">状態</th>
                      <th scope="col">試行</th>
                      <th scope="col">エラー</th>
                      <th scope="col">受信</th>
                      <th scope="col">最終試行</th>
                      <th scope="col">処理完了</th>
                    </tr>
                  </thead>
                  <tbody>
                    {detail.webhookEvents.map((event, index) => (
                      <tr key={`${event.eventType}-${index}`}>
                        <td>{event.eventType ?? '-'}</td>
                        <td>{event.environment ?? '-'}</td>
                        <td>
                          <span
                            className={
                              isWebhookAttention(event.status)
                                ? 'badge badge-sev-major'
                                : 'badge'
                            }
                          >
                            {WEBHOOK_STATUS_LABELS[event.status]}
                          </span>
                        </td>
                        <td>{event.attemptCount}</td>
                        <td className="mono">{event.errorCode ?? '-'}</td>
                        <td>{formatLocalDateTime(event.receivedAt)}</td>
                        <td>{formatLocalDateTime(event.lastAttemptAt)}</td>
                        <td>{formatLocalDateTime(event.processedAt)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
            <p className="muted">
              受信内容をそのまま再送する操作は用意していません。
              代わりに「現在状態で再同期」を使ってください。
            </p>
          </div>

          <div className="card">
            <h2>再同期の履歴</h2>
            {detail.reconciliationRuns.length === 0 && (
              <p role="status">履歴はありません。</p>
            )}
            {detail.reconciliationRuns.length > 0 && (
              <ul className="event-list">
                {detail.reconciliationRuns.map((run) => (
                  <li key={run.id}>
                    {RECONCILE_STATUS_LABELS[run.status as ReconcileStatus] ??
                      run.status}
                    {run.previewOnly && '（確認のみ）'} ・{' '}
                    {RECONCILE_REASON_LABELS[run.reasonCode]} ・{' '}
                    <span className="hint">
                      {formatLocalDateTime(run.createdAt)}
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>

          <div className="card">
            <h2>返金申請</h2>
            {detail.refundRequests.length === 0 && (
              <p role="status">申請はありません。</p>
            )}
            {detail.refundRequests.length > 0 && (
              <ul className="event-list">
                {detail.refundRequests.map((refund) => (
                  <li key={refund.publicId}>
                    <Link
                      to={`/billing/refunds/${refund.publicId}`}
                      className="mono"
                    >
                      {refund.publicId}
                    </Link>{' '}
                    {REFUND_STATUS_LABELS[refund.status]} ・{' '}
                    {REFUND_REASON_LABELS[refund.reasonCode]}
                  </li>
                ))}
              </ul>
            )}
            {detail.linkedTicketPublicIds.length > 0 && (
              <p className="muted">
                関連する問い合わせ:{' '}
                {detail.linkedTicketPublicIds.join('、')}
              </p>
            )}
          </div>
        </div>

        <aside className="ticket-side">
          <PermissionGate
            permission="billing.reconcile"
            fallback={
              <div className="card">
                <h2>再同期</h2>
                <p className="muted">再同期する権限がありません。</p>
              </div>
            }
          >
            <div className="card">
              <h2>再同期</h2>
              <p className="hint">
                RevenueCat の現在状態を正本として契約情報を更新します。
                プランを直接指定して変更することはできません。
              </p>
              <div className="field">
                <label htmlFor="bl-reason">理由</label>
                <select
                  id="bl-reason"
                  value={reason}
                  onChange={(e) => setReason(e.target.value as ReconcileReason)}
                >
                  {RECONCILE_REASONS.map((value) => (
                    <option key={value} value={value}>
                      {RECONCILE_REASON_LABELS[value]}
                    </option>
                  ))}
                </select>
              </div>
              <div className="button-row">
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={reconcile.isPending}
                  onClick={() => reconcile.mutate(true)}
                >
                  差分を確認（変更しない）
                </button>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={reconcile.isPending}
                  onClick={() => reconcile.mutate(false)}
                >
                  {reconcile.isPending ? '実行中…' : '再同期を実行'}
                </button>
              </div>
              {preview !== null && (
                <div className="alert alert-info" role="status">
                  <p>
                    確認結果:{' '}
                    {RECONCILE_STATUS_LABELS[
                      preview.status as ReconcileStatus
                    ] ?? preview.status}
                  </p>
                  {preview.differenceCodes.length > 0 && (
                    <ul className="event-list">
                      {preview.differenceCodes.map((code) => (
                        <li key={code}>{differenceLabel(code)}</li>
                      ))}
                    </ul>
                  )}
                </div>
              )}
              <p className="muted">
                実行の間隔には上限があります（同じ契約は 5 分に 1 回まで）。
              </p>
            </div>
          </PermissionGate>

          <PermissionGate permission="refund.request">
            <div className="card">
              <h2>返金申請を作成</h2>
              <p className="hint">{PLAN_NOT_CHANGED_DISCLAIMER}</p>
              <div className="field">
                <label htmlFor="bl-refund-reason">理由</label>
                <select
                  id="bl-refund-reason"
                  value={refundReason}
                  onChange={(e) =>
                    setRefundReason(e.target.value as RefundReason)
                  }
                >
                  {REFUND_REASONS.map((value) => (
                    <option key={value} value={value}>
                      {REFUND_REASON_LABELS[value]}
                    </option>
                  ))}
                </select>
              </div>
              <div className="field">
                <label htmlFor="bl-ticket">関連する問い合わせ番号（任意）</label>
                <input
                  id="bl-ticket"
                  type="text"
                  value={ticketPublicId}
                  placeholder="CLST-YYYYMMDD-XXXXXX"
                  onChange={(e) => setTicketPublicId(e.target.value)}
                />
              </div>
              <div className="field">
                <label htmlFor="bl-note">
                  メモ（{refundNote.length} / {MAX_REASON_NOTE_LENGTH}）
                </label>
                <textarea
                  id="bl-note"
                  rows={3}
                  value={refundNote}
                  maxLength={MAX_REASON_NOTE_LENGTH}
                  onChange={(e) => setRefundNote(e.target.value)}
                />
                <p className="hint">
                  問い合わせ本文やメールアドレスを貼り付けないでください。
                </p>
              </div>
              <button
                type="button"
                className="btn btn-primary"
                disabled={createRefund.isPending}
                onClick={() => createRefund.mutate()}
              >
                {createRefund.isPending ? '作成しています…' : '返金申請を作成'}
              </button>
            </div>
          </PermissionGate>
        </aside>
      </div>
    </section>
  );
}
