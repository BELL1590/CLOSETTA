import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { Link } from 'react-router';

import { PermissionGate } from '../../components/PermissionGate';
import { shortenId } from '../../lib/permissions';
import {
  faqErrorMessage,
  fetchFaqArticles,
  fetchFaqCategories,
  fetchFaqSummary,
  rebuildFaqSnapshot,
  toFaqErrorCode,
  type FaqArticleQuery,
  type FaqErrorCode,
} from './faqApi';
import {
  FAQ_PLANS,
  FAQ_PLATFORMS,
  FAQ_PLAN_LABELS,
  FAQ_PLATFORM_LABELS,
  FAQ_STATUSES,
  FAQ_STATUS_LABELS,
  type FaqStatus,
} from './faqTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 20;

/// FAQ CMS の概要 + 記事一覧（実装指示書 §8.2 / §8.3）。
/// 取得失敗時に 0 を表示しない。
export function FaqOverviewPage() {
  const queryClient = useQueryClient();
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<FaqStatus | ''>('');
  const [categoryId, setCategoryId] = useState('');
  const [platform, setPlatform] = useState('');
  const [plan, setPlan] = useState('');
  const [keyword, setKeyword] = useState('');
  const [updatedFrom, setUpdatedFrom] = useState('');
  const [snapshotError, setSnapshotError] = useState<FaqErrorCode | null>(null);
  const [snapshotDone, setSnapshotDone] = useState<string | null>(null);

  const summary = useQuery({
    queryKey: ['ops', 'faq', 'summary'],
    queryFn: fetchFaqSummary,
    retry: false,
    staleTime: 30_000,
  });

  const categories = useQuery({
    queryKey: ['ops', 'faq', 'categories'],
    queryFn: fetchFaqCategories,
    retry: false,
  });

  const query: FaqArticleQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(categoryId ? { categoryId } : {}),
    ...(platform ? { platform } : {}),
    ...(plan ? { plan } : {}),
    ...(keyword ? { keyword } : {}),
    ...(updatedFrom ? { updatedFrom: new Date(updatedFrom).toISOString() } : {}),
  };

  const articles = useQuery({
    queryKey: ['ops', 'faq', 'articles', query],
    queryFn: () => fetchFaqArticles(query),
    retry: false,
  });

  const snapshot = useMutation({
    mutationFn: rebuildFaqSnapshot,
    onSuccess: (result) => {
      setSnapshotError(null);
      setSnapshotDone(
        `Snapshot v${result.snapshotVersion} を生成しました（${result.articleCount}件）`,
      );
      void queryClient.invalidateQueries({ queryKey: ['ops', 'faq'] });
    },
    onError: (error) => {
      setSnapshotDone(null);
      setSnapshotError(toFaqErrorCode(error));
    },
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>FAQ管理</h1>
        <PermissionGate permission="faq.write">
          <Link className="btn btn-primary btn-inline" to="/faq/new">
            新規記事
          </Link>
        </PermissionGate>
        <Link className="btn btn-secondary btn-inline" to="/faq/categories">
          カテゴリ
        </Link>
        <Link className="btn btn-secondary btn-inline" to="/faq/feedback">
          評価分析
        </Link>
      </header>

      <div className="card">
        <h2>概要</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(summary.error))}（
            {toFaqErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <>
            <dl className="kv">
              <div>
                <dt>下書き</dt>
                <dd>{summary.data.draftCount}</dd>
              </div>
              <div>
                <dt>公開予約</dt>
                <dd>{summary.data.scheduledCount}</dd>
              </div>
              <div>
                <dt>公開中</dt>
                <dd>{summary.data.publishedCount}</dd>
              </div>
              <div>
                <dt>非公開</dt>
                <dd>{summary.data.archivedCount}</dd>
              </div>
              <div>
                <dt>Snapshot Version</dt>
                <dd>{summary.data.snapshotVersion}</dd>
              </div>
              <div>
                <dt>Snapshot 記事数</dt>
                <dd>{summary.data.snapshotArticleCount}</dd>
              </div>
              <div>
                <dt>最終公開</dt>
                <dd>{formatLocalDateTime(summary.data.lastPublishedAt)}</dd>
              </div>
              <div>
                <dt>直近30日の「役に立った」率</dt>
                <dd>
                  {summary.data.feedbackCount30d === 0
                    ? '評価なし'
                    : `${Math.round(
                        (summary.data.helpfulCount30d /
                          summary.data.feedbackCount30d) *
                          100,
                      )}%（${summary.data.feedbackCount30d}件）`}
                </dd>
              </div>
            </dl>
            <p className="muted">
              Snapshot 生成時刻:{' '}
              {formatLocalDateTime(summary.data.snapshotGeneratedAt)}
            </p>
          </>
        )}

        <PermissionGate permission="faq.write">
          <div aria-live="polite">
            {snapshotError !== null && (
              <p className="alert alert-error" role="alert">
                {faqErrorMessage(snapshotError)}（{snapshotError}）
              </p>
            )}
            {snapshotDone !== null && (
              <p className="alert alert-warn" role="status">
                {snapshotDone}
              </p>
            )}
          </div>
          <button
            type="button"
            className="btn btn-secondary"
            onClick={() => snapshot.mutate()}
            disabled={snapshot.isPending}
          >
            {snapshot.isPending ? '生成中…' : '公開データ（Snapshot）を再生成'}
          </button>
          <p className="muted">
            アプリが取得する公開 FAQ を、現在の「公開中」記事から作り直します。
          </p>
        </PermissionGate>
      </div>

      <div className="card">
        <h2>絞り込み</h2>
        <div className="filter-row">
          <div>
            <label htmlFor="faq-status">状態</label>
            <select
              id="faq-status"
              value={status}
              onChange={(event) => {
                setStatus(event.target.value as FaqStatus | '');
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {FAQ_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {FAQ_STATUS_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="faq-category">カテゴリ</label>
            <select
              id="faq-category"
              value={categoryId}
              onChange={(event) => {
                setCategoryId(event.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {(categories.data ?? []).map((category) => (
                <option key={category.id} value={category.id}>
                  {category.name}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="faq-platform">対象OS</label>
            <select
              id="faq-platform"
              value={platform}
              onChange={(event) => {
                setPlatform(event.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {FAQ_PLATFORMS.map((value) => (
                <option key={value} value={value}>
                  {FAQ_PLATFORM_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="faq-plan">対象プラン</label>
            <select
              id="faq-plan"
              value={plan}
              onChange={(event) => {
                setPlan(event.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {FAQ_PLANS.map((value) => (
                <option key={value} value={value}>
                  {FAQ_PLAN_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label htmlFor="faq-keyword">キーワード（タイトル / slug）</label>
            <input
              id="faq-keyword"
              value={keyword}
              onChange={(event) => {
                setKeyword(event.target.value.trim());
                setPage(0);
              }}
            />
          </div>
          <div>
            <label htmlFor="faq-updated-from">更新日（以降）</label>
            <input
              id="faq-updated-from"
              type="date"
              value={updatedFrom}
              onChange={(event) => {
                setUpdatedFrom(event.target.value);
                setPage(0);
              }}
            />
          </div>
        </div>
      </div>

      <div className="card">
        <h2>記事一覧</h2>
        {articles.isPending && <p role="status">読み込み中…</p>}
        {articles.isError && (
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(articles.error))}（
            {toFaqErrorCode(articles.error)}）
          </p>
        )}
        {articles.isSuccess && articles.data.rows.length === 0 && (
          <p role="status">該当する記事はありません。</p>
        )}
        {articles.isSuccess && articles.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">状態</th>
                  <th scope="col">タイトル</th>
                  <th scope="col">カテゴリ</th>
                  <th scope="col">locale</th>
                  <th scope="col">OS</th>
                  <th scope="col">プラン</th>
                  <th scope="col">現Ver</th>
                  <th scope="col">公開Ver</th>
                  <th scope="col">予約</th>
                  <th scope="col">更新日時</th>
                  <th scope="col">更新者</th>
                  <th scope="col"> </th>
                </tr>
              </thead>
              <tbody>
                {articles.data.rows.map((row) => {
                  const category = (categories.data ?? []).find(
                    (c) => c.id === row.category_id,
                  );
                  return (
                    <tr key={row.id}>
                      <td>
                        <span className={`badge badge-faq-${row.status}`}>
                          {FAQ_STATUS_LABELS[row.status]}
                        </span>
                      </td>
                      <td>{row.title}</td>
                      <td>{category?.name ?? '-'}</td>
                      <td>{row.locale}</td>
                      <td>
                        {row.platforms
                          .map((p) => FAQ_PLATFORM_LABELS[p])
                          .join(' / ')}
                      </td>
                      <td>
                        {row.plans.map((p) => FAQ_PLAN_LABELS[p]).join(' / ')}
                      </td>
                      <td>{row.current_version}</td>
                      <td>{row.published_version ?? '-'}</td>
                      <td>{formatLocalDateTime(row.scheduled_at)}</td>
                      <td>{formatLocalDateTime(row.updated_at)}</td>
                      <td className="mono">{shortenId(row.updated_by ?? '')}</td>
                      <td>
                        <Link to={`/faq/${row.id}`}>編集</Link>
                        {' / '}
                        <Link to={`/faq/${row.id}/versions`}>履歴</Link>
                      </td>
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
            onClick={() => setPage((current) => Math.max(0, current - 1))}
          >
            前へ
          </button>
          <span>{page + 1} ページ目</span>
          <button
            type="button"
            className="btn btn-secondary"
            disabled={!articles.data?.hasMore}
            onClick={() => setPage((current) => current + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
