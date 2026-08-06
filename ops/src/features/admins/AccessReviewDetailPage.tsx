import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link, useParams } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  adminErrorMessage,
  approveAccessReview,
  fetchAccessReview,
  setAccessReviewItem,
  submitAccessReview,
  toAdminErrorCode,
} from './adminApi';
import type { AccessReviewDetail, AccessReviewItem } from './adminSchemas';
import {
  ADMIN_METRIC_UNAVAILABLE,
  INVITABLE_ROLES,
  LAST_SEEN_NOTICE,
  NO_SECRET_NOTICE,
  REVIEW_DECISIONS,
  formatDateTime,
  isStaleAdmin,
  reviewDecisionLabel,
  reviewStatusLabel,
  roleLabelOf,
  shortAdminId,
  type ReviewDecision,
} from './adminTypes';

/// アクセスレビューの詳細（実装指示書 §11 / §13）。
///
/// - 判断を記録するだけ。**ここで Role 変更・無効化は行わない**
/// - すべての項目に判断を入れてから提出する
/// - **作成者は最終承認できない**（承認ボタンを出さない）
export function AccessReviewDetailPage() {
  const params = useParams();
  const reviewId = params.reviewId ?? '';
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const review = useQuery({
    queryKey: ['ops', 'access-reviews', 'detail', reviewId],
    queryFn: () => fetchAccessReview(reviewId),
    enabled: reviewId !== '',
    retry: false,
  });

  function reportError(error: unknown) {
    const code = toAdminErrorCode(error);
    setMessage(null);
    setErrorText(`${adminErrorMessage(code)}（${code}）`);
  }

  function reportSuccess(text: string) {
    setErrorText(null);
    setMessage(text);
    void queryClient.invalidateQueries({ queryKey: ['ops', 'access-reviews'] });
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>アクセスレビューの詳細</h1>
        <div className="button-row">
          <Link
            className="btn btn-secondary btn-inline"
            to="/settings/access-reviews"
          >
            レビュー一覧へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">{NO_SECRET_NOTICE}</p>

      {message !== null && (
        <p className="alert alert-info" role="status">
          {message}
        </p>
      )}
      {errorText !== null && (
        <p className="alert alert-error" role="alert">
          {errorText}
        </p>
      )}

      {review.isPending && <p role="status">読み込み中…</p>}
      {review.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(review.error))}（
          {toAdminErrorCode(review.error)}）
        </p>
      )}

      {review.isSuccess && (
        <>
          <ReviewSummaryCard
            review={review.data}
            onDone={reportSuccess}
            onError={reportError}
          />
          <div className="card">
            <h2>対象の管理者</h2>
            <p className="hint">{LAST_SEEN_NOTICE}</p>
            {review.data.items.length === 0 ? (
              <p className="hint">対象がありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>表示名</th>
                      <th>Role</th>
                      <th>状態</th>
                      <th>最終利用</th>
                      <th>判断</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {review.data.items.map((item) => (
                      <ReviewItemRow
                        key={item.id}
                        item={item}
                        editable={
                          review.data.status === 'draft' ||
                          review.data.status === 'in_progress' ||
                          review.data.status === 'overdue'
                        }
                        onDone={reportSuccess}
                        onError={reportError}
                      />
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// 概要 / 提出 / 承認
// ------------------------------------------------------------
function ReviewSummaryCard({
  review,
  onDone,
  onError,
}: {
  review: AccessReviewDetail;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const submit = useMutation({
    mutationFn: () =>
      submitAccessReview({
        reviewId: review.id,
        expectedVersion: review.version,
      }),
    onSuccess: () => onDone('レビューを提出しました。'),
    onError,
  });

  const approve = useMutation({
    mutationFn: () =>
      approveAccessReview({
        reviewId: review.id,
        expectedVersion: review.version,
      }),
    onSuccess: () => onDone('レビューを承認し、完了にしました。'),
    onError,
  });

  const undecided = review.items.filter((i) => i.decision === null).length;
  const editable =
    review.status === 'draft' ||
    review.status === 'in_progress' ||
    review.status === 'overdue';

  return (
    <div className="card">
      <h2>{review.publicId}</h2>
      <dl className="kv">
        <div>
          <dt>対象期間</dt>
          <dd>{review.reviewPeriod}</dd>
        </div>
        <div>
          <dt>状態</dt>
          <dd>
            {reviewStatusLabel(review.status)}
            {review.isOverdue && ' / 期限超過'}
          </dd>
        </div>
        <div>
          <dt>期限</dt>
          <dd>{formatDateTime(review.dueAt)}</dd>
        </div>
        <div>
          <dt>提出</dt>
          <dd>{formatDateTime(review.submittedAt)}</dd>
        </div>
        <div>
          <dt>承認</dt>
          <dd>{formatDateTime(review.approvedAt)}</dd>
        </div>
        <div>
          <dt>未判断</dt>
          <dd>{undecided}</dd>
        </div>
      </dl>

      <p className="hint">
        レビューで「Role を変更」「無効化」と判断しても、
        この画面では実行しません。
        管理者の詳細画面から、通常の手順で行ってください。
      </p>

      <PermissionGate
        permission="admin.access_review"
        fallback={
          <p className="hint">
            提出・承認には admin.access_review 権限が必要です。
          </p>
        }
      >
        <div className="button-row">
          {editable && (
            <button
              type="button"
              className="btn btn-primary"
              disabled={undecided > 0 || submit.isPending}
              onClick={() => submit.mutate()}
              title={
                undecided > 0
                  ? 'すべての項目に判断を記録してください'
                  : undefined
              }
            >
              提出する
            </button>
          )}
          {review.status === 'pending_approval' &&
            // **作成者は最終承認できない。**
            (review.isOwnReview ? (
              <span className="muted">
                自分が作成したレビューは承認できません。
                別の管理者に依頼してください。
              </span>
            ) : (
              <button
                type="button"
                className="btn btn-primary"
                disabled={approve.isPending}
                onClick={() => approve.mutate()}
              >
                承認して完了にする
              </button>
            ))}
        </div>
      </PermissionGate>
    </div>
  );
}

// ------------------------------------------------------------
// 1 名分の判断
// ------------------------------------------------------------
function ReviewItemRow({
  item,
  editable,
  onDone,
  onError,
}: {
  item: AccessReviewItem;
  editable: boolean;
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [open, setOpen] = useState(false);
  const [decision, setDecision] = useState<ReviewDecision>(
    item.decision ?? 'retain',
  );
  const [proposedRole, setProposedRole] = useState<string>(
    item.proposedRole ?? 'readonly',
  );
  const [note, setNote] = useState(item.note ?? '');

  const save = useMutation({
    mutationFn: () =>
      setAccessReviewItem({
        itemId: item.id,
        decision,
        proposedRole: decision === 'change_role' ? proposedRole : null,
        reasonCode: null,
        note: note.trim() === '' ? null : note.trim(),
      }),
    onSuccess: () => {
      setOpen(false);
      onDone('判断を記録しました。');
    },
    onError,
  });

  return (
    <>
      <tr>
        <td>
          {item.displayName ?? '(表示名なし)'}
          <span className="muted"> / {shortAdminId(item.adminUserId)}</span>
        </td>
        <td>{roleLabelOf(item.roleSnapshot)}</td>
        <td>{item.activeSnapshot ? '有効' : '無効'}</td>
        <td>
          {formatDateTime(item.lastSeenSnapshot)}
          {isStaleAdmin(item.lastSeenSnapshot) && (
            <span className="muted"> / 90日以上未使用</span>
          )}
        </td>
        <td>
          {reviewDecisionLabel(item.decision)}
          {item.decision === 'change_role' && item.proposedRole !== null && (
            <span className="muted"> → {roleLabelOf(item.proposedRole)}</span>
          )}
        </td>
        <td>
          {editable && (
            <button
              type="button"
              className="btn btn-secondary btn-inline"
              onClick={() => setOpen((v) => !v)}
            >
              判断する
            </button>
          )}
        </td>
      </tr>
      {open && (
        <tr>
          <td colSpan={6}>
            <div className="field">
              <label htmlFor={`adm-review-decision-${item.id}`}>判断</label>
              <select
                id={`adm-review-decision-${item.id}`}
                value={decision}
                onChange={(e) =>
                  setDecision(e.target.value as ReviewDecision)
                }
              >
                {REVIEW_DECISIONS.map((value) => (
                  <option key={value} value={value}>
                    {reviewDecisionLabel(value)}
                  </option>
                ))}
              </select>
            </div>

            {decision === 'change_role' && (
              <div className="field">
                <label htmlFor={`adm-review-role-${item.id}`}>
                  提案する Role
                </label>
                <select
                  id={`adm-review-role-${item.id}`}
                  value={proposedRole}
                  onChange={(e) => setProposedRole(e.target.value)}
                >
                  {INVITABLE_ROLES.map((value) => (
                    <option key={value} value={value}>
                      {roleLabelOf(value)}
                    </option>
                  ))}
                </select>
              </div>
            )}

            <div className="field">
              <label htmlFor={`adm-review-note-${item.id}`}>
                補足（300文字まで・任意）
              </label>
              <textarea
                id={`adm-review-note-${item.id}`}
                maxLength={300}
                rows={2}
                value={note}
                onChange={(e) => setNote(e.target.value)}
              />
            </div>

            <button
              type="button"
              className="btn btn-primary"
              disabled={save.isPending}
              onClick={() => save.mutate()}
            >
              判断を記録する
            </button>
          </td>
        </tr>
      )}
    </>
  );
}
