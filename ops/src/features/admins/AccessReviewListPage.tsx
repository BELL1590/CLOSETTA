import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import {
  adminErrorMessage,
  createAccessReview,
  fetchAccessReviews,
  toAdminErrorCode,
} from './adminApi';
import {
  ADMIN_METRIC_UNAVAILABLE,
  formatDateTime,
  isValidReviewPeriod,
  reviewStatusLabel,
} from './adminTypes';

/// アクセスレビュー一覧（実装指示書 §11 / §13 アクセスレビュー）。
///
/// - 四半期ごとに、有効な管理者を棚卸しする
/// - **作成者は最終承認できない**（詳細画面で承認ボタンを出さない）
/// - ここで Role は変更しない。判断を記録するだけ
export function AccessReviewListPage() {
  const queryClient = useQueryClient();
  const [message, setMessage] = useState<string | null>(null);
  const [errorText, setErrorText] = useState<string | null>(null);

  const reviews = useQuery({
    queryKey: ['ops', 'access-reviews', 'list'],
    queryFn: fetchAccessReviews,
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>アクセスレビュー</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/settings">
            管理者設定へ戻る
          </Link>
        </div>
      </header>

      <p className="hint">
        四半期ごとに、有効な管理者と Role を棚卸しします。
        この画面では判断を記録するだけで、Role の変更や無効化は
        管理者の詳細画面から別途行います。
      </p>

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

      <PermissionGate
        permission="admin.access_review"
        fallback={
          <p className="hint">
            レビューの作成には admin.access_review 権限が必要です。
          </p>
        }
      >
        <CreateReviewForm
          onDone={(text) => {
            setErrorText(null);
            setMessage(text);
            void queryClient.invalidateQueries({
              queryKey: ['ops', 'access-reviews'],
            });
          }}
          onError={(error) => {
            const code = toAdminErrorCode(error);
            setMessage(null);
            setErrorText(`${adminErrorMessage(code)}（${code}）`);
          }}
        />
      </PermissionGate>

      {reviews.isPending && <p role="status">読み込み中…</p>}
      {reviews.isError && (
        <p className="alert alert-error" role="alert">
          {ADMIN_METRIC_UNAVAILABLE}：
          {adminErrorMessage(toAdminErrorCode(reviews.error))}（
          {toAdminErrorCode(reviews.error)}）
        </p>
      )}

      {reviews.isSuccess && (
        <div className="card">
          <h2>レビュー</h2>
          {reviews.data.length === 0 ? (
            <p className="hint">アクセスレビューはまだありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>ID</th>
                    <th>対象期間</th>
                    <th>状態</th>
                    <th>進捗</th>
                    <th>期限</th>
                  </tr>
                </thead>
                <tbody>
                  {reviews.data.map((row) => (
                    <tr key={row.id}>
                      <td>
                        <Link to={`/settings/access-reviews/${row.id}`}>
                          {row.publicId}
                        </Link>
                        {row.isOwnReview && (
                          <span className="muted">（自分が作成）</span>
                        )}
                      </td>
                      <td>{row.reviewPeriod}</td>
                      <td>
                        {reviewStatusLabel(row.status)}
                        {row.isOverdue && (
                          <span className="muted"> / 期限超過</span>
                        )}
                      </td>
                      <td>
                        {row.decidedCount} / {row.itemCount}
                      </td>
                      <td>{formatDateTime(row.dueAt)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}
    </section>
  );
}

// ------------------------------------------------------------
// レビューの作成
// ------------------------------------------------------------
function CreateReviewForm({
  onDone,
  onError,
}: {
  onDone: (message: string) => void;
  onError: (error: unknown) => void;
}) {
  const [reviewPeriod, setReviewPeriod] = useState(defaultReviewPeriod());
  const [dueDate, setDueDate] = useState(defaultDueDate());

  const periodValid = isValidReviewPeriod(reviewPeriod);
  const dueValid = /^\d{4}-\d{2}-\d{2}$/.test(dueDate);

  const create = useMutation({
    mutationFn: () =>
      createAccessReview({
        reviewPeriod: reviewPeriod.trim(),
        // 期限は日本時間の 23:59 として送る。
        dueAt: new Date(`${dueDate}T23:59:59+09:00`).toISOString(),
      }),
    onSuccess: (result) =>
      onDone(`アクセスレビューを作成しました（${result.publicId}）。`),
    onError,
  });

  return (
    <div className="card">
      <h2>レビューを作成する</h2>
      <p className="hint">
        作成した時点の有効な管理者が、そのままレビュー対象になります。
      </p>

      <div className="filter-grid">
        <div className="field">
          <label htmlFor="adm-review-period">対象期間（例: 2026-Q3）</label>
          <input
            id="adm-review-period"
            type="text"
            value={reviewPeriod}
            onChange={(e) => setReviewPeriod(e.target.value)}
          />
          {!periodValid && (
            <p className="alert alert-error" role="alert">
              「2026-Q3」の形式で入力してください。
            </p>
          )}
        </div>
        <div className="field">
          <label htmlFor="adm-review-due">期限</label>
          <input
            id="adm-review-due"
            type="date"
            value={dueDate}
            onChange={(e) => setDueDate(e.target.value)}
          />
        </div>
      </div>

      <button
        type="button"
        className="btn btn-primary"
        disabled={!periodValid || !dueValid || create.isPending}
        onClick={() => create.mutate()}
      >
        レビューを作成する
      </button>
    </div>
  );
}

/// 現在の四半期（日本時間）。
function defaultReviewPeriod(): string {
  const now = new Date();
  const quarter = Math.floor(now.getMonth() / 3) + 1;
  return `${now.getFullYear()}-Q${quarter}`;
}

/// 既定の期限は 30 日後。
function defaultDueDate(): string {
  const due = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000);
  return due.toISOString().slice(0, 10);
}
