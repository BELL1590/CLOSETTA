import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { contextOf, useAdminSession } from '../auth/adminSession';
import { hasPermission } from '../../lib/permissions';
import {
  approveRefundRequest,
  billingErrorMessage,
  cancelRefundRequest,
  completeRefundRequest,
  fetchRefundRequest,
  markRefundExternalAction,
  reconcileSubscription,
  rejectRefundRequest,
  submitRefundRequest,
  toBillingErrorCode,
  type BillingErrorCode,
} from './billingApi';
import {
  CONFIRM_APPROVE,
  CONFIRM_COMPLETE,
  EXTERNAL_ACTION_CODES,
  EXTERNAL_ACTION_LABELS,
  EXTERNAL_ACTION_STEPS,
  MAX_MASKED_REFERENCE_LENGTH,
  PLAN_NOT_CHANGED_DISCLAIMER,
  REFUND_APPROVAL_DISCLAIMER,
  REFUND_REASONS,
  REFUND_REASON_LABELS,
  REFUND_STATUS_LABELS,
  canApprove,
  differenceLabel,
  isOverrideCode,
  isValidMaskedReference,
  planSourceLabel,
  storeLabel,
  type ExternalActionCode,
  type RefundReason,
} from './billingTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const EVENT_LABELS: Record<string, string> = {
  created: '申請を作成',
  submitted: '承認へ提出',
  approved: '承認',
  rejected: '却下',
  external_action_marked: 'ストア手続きへ',
  completed: '手続き完了を記録',
  cancelled: '取消',
  reconciled: '再同期',
};

/// 返金申請の詳細（実装指示書 §8）。
///
/// - **承認は返金の実行ではない。** ストア側の手続きが別途必要
/// - **申請者本人は承認・却下できない**（DB でも拒否）
/// - **完了しても plan を変更しない。** 再同期後の現在状態を別に表示する
/// - 注文 ID 全文は入力させない（マスク済み参照のみ）
export function RefundDetailPage() {
  const { refundId = '' } = useParams();
  const queryClient = useQueryClient();
  const { state } = useAdminSession();
  const context = contextOf(state);

  const [confirmText, setConfirmText] = useState('');
  const [rejectReason, setRejectReason] = useState<RefundReason>('policy_review');
  const [actionCode, setActionCode] =
    useState<ExternalActionCode>('app_store_connect');
  const [maskedReference, setMaskedReference] = useState('');
  const [errorCode, setErrorCode] = useState<BillingErrorCode | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const refund = useQuery({
    queryKey: ['ops', 'billing', 'refund', refundId],
    queryFn: () => fetchRefundRequest(refundId),
    retry: false,
    enabled: refundId.length > 0,
  });

  const version = refund.data?.version ?? 0;

  function handleError(error: unknown) {
    setNotice(null);
    setErrorCode(toBillingErrorCode(error));
  }

  function handleSuccess(message: string) {
    setErrorCode(null);
    setNotice(message);
    setConfirmText('');
    void queryClient.invalidateQueries({ queryKey: ['ops', 'billing'] });
  }

  const submit = useMutation({
    mutationFn: () =>
      submitRefundRequest({ publicId: refundId, expectedVersion: version }),
    onSuccess: () => handleSuccess('承認へ提出しました。'),
    onError: handleError,
  });

  const approve = useMutation({
    mutationFn: () =>
      approveRefundRequest({ publicId: refundId, expectedVersion: version }),
    onSuccess: () =>
      handleSuccess(
        '承認しました。ストア側の返金手続きはまだ行われていません。',
      ),
    onError: handleError,
  });

  const reject = useMutation({
    mutationFn: () =>
      rejectRefundRequest({
        publicId: refundId,
        reasonCode: rejectReason,
        expectedVersion: version,
      }),
    onSuccess: () => handleSuccess('却下しました。'),
    onError: handleError,
  });

  const markExternal = useMutation({
    mutationFn: () =>
      markRefundExternalAction({
        publicId: refundId,
        actionCode,
        expectedVersion: version,
      }),
    onSuccess: () => handleSuccess('ストア手続き待ちにしました。'),
    onError: handleError,
  });

  const complete = useMutation({
    mutationFn: () =>
      completeRefundRequest({
        publicId: refundId,
        maskedReference:
          maskedReference.trim().length > 0 ? maskedReference.trim() : null,
        expectedVersion: version,
      }),
    onSuccess: () =>
      handleSuccess(
        '手続きの完了を記録しました。plan は変更していません。'
        + '「再同期」で現在の契約状態を確認してください。',
      ),
    onError: handleError,
  });

  const cancel = useMutation({
    mutationFn: () =>
      cancelRefundRequest({ publicId: refundId, expectedVersion: version }),
    onSuccess: () => handleSuccess('申請を取り消しました。'),
    onError: handleError,
  });

  const reconcile = useMutation({
    mutationFn: (customerRef: string) =>
      reconcileSubscription({
        customerRef,
        reasonCode: 'refund_followup',
        previewOnly: false,
      }),
    onSuccess: () =>
      handleSuccess('RevenueCat の現在状態で再同期しました。'),
    onError: handleError,
  });

  if (refund.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (refund.isError || refund.data === undefined) {
    const code = toBillingErrorCode(refund.error);
    return (
      <section className="page">
        <p className="alert alert-error" role="alert">
          {billingErrorMessage(code)}（{code}）
        </p>
        <Link className="btn btn-secondary btn-inline" to="/billing/refunds">
          一覧へ戻る
        </Link>
      </section>
    );
  }

  const detail = refund.data;
  const snapshot = detail.currentSnapshot;
  const approvable = canApprove({
    status: detail.status,
    isOwnRequest: detail.isOwnRequest,
    hasApprovePermission: hasPermission(context, 'refund.approve'),
  });
  const referenceValid = isValidMaskedReference(maskedReference.trim());

  return (
    <section className="page">
      <header className="page-header">
        <h1>
          返金申請 <span className="mono">{detail.publicId}</span>
        </h1>
        <Link className="btn btn-secondary btn-inline" to="/billing/refunds">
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
            <h2>申請内容</h2>
            <dl className="kv">
              <div>
                <dt>状態</dt>
                <dd>{REFUND_STATUS_LABELS[detail.status]}</dd>
              </div>
              <div>
                <dt>理由</dt>
                <dd>{REFUND_REASON_LABELS[detail.reasonCode]}</dd>
              </div>
              <div>
                <dt>顧客参照 ID</dt>
                <dd>
                  {detail.customerRef === null ? (
                    '-'
                  ) : (
                    <Link
                      to={`/billing/customers/${detail.customerRef}`}
                      className="mono"
                    >
                      {detail.customerRef}
                    </Link>
                  )}
                </dd>
              </div>
              <div>
                <dt>ストア</dt>
                <dd>{storeLabel(detail.store)}</dd>
              </div>
              <div>
                <dt>商品 ID</dt>
                <dd className="mono">{detail.productId ?? '-'}</dd>
              </div>
              <div>
                <dt>環境</dt>
                <dd>{detail.environment ?? '-'}</dd>
              </div>
              <div>
                <dt>問い合わせ</dt>
                <dd className="mono">{detail.ticketPublicId ?? '-'}</dd>
              </div>
              <div>
                <dt>申請者</dt>
                <dd className="mono">{detail.requestedBy ?? '-'}</dd>
              </div>
              <div>
                <dt>承認者</dt>
                <dd className="mono">{detail.reviewedBy ?? '-'}</dd>
              </div>
              <div>
                <dt>完了者</dt>
                <dd className="mono">{detail.completedBy ?? '-'}</dd>
              </div>
              <div>
                <dt>マスク済み参照</dt>
                <dd className="mono">
                  {detail.externalReferenceMasked ?? '-'}
                </dd>
              </div>
            </dl>
            {detail.reasonNote !== null && (
              <p className="pre-wrap">{detail.reasonNote}</p>
            )}
            <p className="muted">{REFUND_APPROVAL_DISCLAIMER}</p>
          </div>

          <div className="card">
            <h2>現在の契約状態</h2>
            <p className="hint">{PLAN_NOT_CHANGED_DISCLAIMER}</p>
            <dl className="kv">
              <div>
                <dt>プラン</dt>
                <dd>{snapshot?.plan ?? '-'}</dd>
              </div>
              <div>
                <dt>出所</dt>
                <dd>{planSourceLabel(snapshot?.planSource ?? null)}</dd>
              </div>
              <div>
                <dt>契約状態</dt>
                <dd>{snapshot?.subscriptionStatus ?? '-'}</dd>
              </div>
              <div>
                <dt>期限</dt>
                <dd>{formatLocalDateTime(snapshot?.expiresAt ?? null)}</dd>
              </div>
              <div>
                <dt>最終同期</dt>
                <dd>
                  {formatLocalDateTime(snapshot?.billingSyncedAt ?? null)}
                </dd>
              </div>
            </dl>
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
            <PermissionGate permission="billing.reconcile">
              <button
                type="button"
                className="btn btn-secondary"
                disabled={detail.customerRef === null || reconcile.isPending}
                onClick={() => {
                  if (detail.customerRef !== null) {
                    reconcile.mutate(detail.customerRef);
                  }
                }}
              >
                {reconcile.isPending ? '再同期しています…' : '再同期で確認'}
              </button>
            </PermissionGate>
          </div>

          <div className="card">
            <h2>履歴</h2>
            {detail.events.length === 0 && <p role="status">履歴はありません。</p>}
            {detail.events.length > 0 && (
              <ul className="event-list">
                {detail.events.map((event, index) => (
                  <li key={`${event.eventType}-${index}`}>
                    {EVENT_LABELS[event.eventType] ?? event.eventType}
                    {event.fromStatus !== null &&
                      event.toStatus !== null &&
                      `（${event.fromStatus} → ${event.toStatus}）`}{' '}
                    <span className="hint">
                      {formatLocalDateTime(event.createdAt)} ・{' '}
                      <span className="mono">{event.actor ?? '-'}</span>
                    </span>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>

        <aside className="ticket-side">
          <PermissionGate permission="refund.request">
            {detail.status === 'draft' && (
              <div className="card">
                <h2>承認へ提出</h2>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={submit.isPending}
                  onClick={() => submit.mutate()}
                >
                  提出する
                </button>
              </div>
            )}
          </PermissionGate>

          {detail.status === 'pending_review' && (
            <div className="card">
              <h2>審査</h2>
              <p className="hint">{REFUND_APPROVAL_DISCLAIMER}</p>
              {detail.isOwnRequest && (
                <p className="alert alert-info" role="status">
                  自分が作成した申請は承認・却下できません。
                  別の管理者に依頼してください。
                </p>
              )}
              <PermissionGate
                permission="refund.approve"
                fallback={
                  <p className="muted">承認・却下する権限がありません。</p>
                }
              >
                <div className="field">
                  <label htmlFor="rf-confirm">
                    確認のため「{CONFIRM_APPROVE}」と入力してください
                  </label>
                  <input
                    id="rf-confirm"
                    type="text"
                    value={confirmText}
                    disabled={detail.isOwnRequest}
                    onChange={(e) => setConfirmText(e.target.value)}
                  />
                </div>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={
                    !approvable ||
                    confirmText.trim() !== CONFIRM_APPROVE ||
                    approve.isPending
                  }
                  onClick={() => approve.mutate()}
                >
                  {approve.isPending ? '処理しています…' : '承認する'}
                </button>

                <div className="field">
                  <label htmlFor="rf-reject-reason">却下の理由</label>
                  <select
                    id="rf-reject-reason"
                    value={rejectReason}
                    disabled={detail.isOwnRequest}
                    onChange={(e) =>
                      setRejectReason(e.target.value as RefundReason)
                    }
                  >
                    {REFUND_REASONS.map((value) => (
                      <option key={value} value={value}>
                        {REFUND_REASON_LABELS[value]}
                      </option>
                    ))}
                  </select>
                </div>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={detail.isOwnRequest || reject.isPending}
                  onClick={() => reject.mutate()}
                >
                  却下する
                </button>
              </PermissionGate>
            </div>
          )}

          <PermissionGate permission="refund.complete">
            {detail.status === 'approved' && (
              <div className="card">
                <h2>ストア手続きへ</h2>
                <div className="field">
                  <label htmlFor="rf-action">手続き先</label>
                  <select
                    id="rf-action"
                    value={actionCode}
                    onChange={(e) =>
                      setActionCode(e.target.value as ExternalActionCode)
                    }
                  >
                    {EXTERNAL_ACTION_CODES.map((value) => (
                      <option key={value} value={value}>
                        {EXTERNAL_ACTION_LABELS[value]}
                      </option>
                    ))}
                  </select>
                </div>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={markExternal.isPending}
                  onClick={() => markExternal.mutate()}
                >
                  ストア手続き待ちにする
                </button>
              </div>
            )}

            {detail.status === 'external_action_required' && (
              <div className="card">
                <h2>手続きの完了を記録</h2>
                <p className="hint">
                  {EXTERNAL_ACTION_LABELS[
                    (detail.externalActionCode ?? 'other') as ExternalActionCode
                  ] ?? '手続き'}
                </p>
                <ol className="event-list">
                  {(
                    EXTERNAL_ACTION_STEPS[
                      (detail.externalActionCode ??
                        'other') as ExternalActionCode
                    ] ?? EXTERNAL_ACTION_STEPS.other
                  ).map((step) => (
                    <li key={step}>{step}</li>
                  ))}
                </ol>
                <div className="field">
                  <label htmlFor="rf-reference">
                    マスク済み参照（任意・{MAX_MASKED_REFERENCE_LENGTH}文字以内）
                  </label>
                  <input
                    id="rf-reference"
                    type="text"
                    value={maskedReference}
                    maxLength={MAX_MASKED_REFERENCE_LENGTH}
                    placeholder="****1234"
                    onChange={(e) => setMaskedReference(e.target.value)}
                  />
                  <p className="hint">
                    注文 ID の全文は入力しないでください。末尾数桁だけを記録します。
                  </p>
                  {!referenceValid && (
                    <p className="alert alert-error" role="alert">
                      英数字・ハイフン・アスタリスクのみ、24 文字以内で入力してください。
                    </p>
                  )}
                </div>
                <div className="field">
                  <label htmlFor="rf-confirm-complete">
                    確認のため「{CONFIRM_COMPLETE}」と入力してください
                  </label>
                  <input
                    id="rf-confirm-complete"
                    type="text"
                    value={confirmText}
                    onChange={(e) => setConfirmText(e.target.value)}
                  />
                </div>
                <button
                  type="button"
                  className="btn btn-primary"
                  disabled={
                    !referenceValid ||
                    confirmText.trim() !== CONFIRM_COMPLETE ||
                    complete.isPending
                  }
                  onClick={() => complete.mutate()}
                >
                  {complete.isPending ? '記録しています…' : '完了を記録'}
                </button>
                <p className="muted">{PLAN_NOT_CHANGED_DISCLAIMER}</p>
              </div>
            )}
          </PermissionGate>

          <PermissionGate permission="refund.request">
            {(detail.status === 'draft' ||
              detail.status === 'pending_review' ||
              detail.status === 'approved' ||
              detail.status === 'external_action_required') && (
              <div className="card">
                <h2>取消</h2>
                <button
                  type="button"
                  className="btn btn-secondary"
                  disabled={cancel.isPending}
                  onClick={() => cancel.mutate()}
                >
                  申請を取り消す
                </button>
              </div>
            )}
          </PermissionGate>
        </aside>
      </div>
    </section>
  );
}
