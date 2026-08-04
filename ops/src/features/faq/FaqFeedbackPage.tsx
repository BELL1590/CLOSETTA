import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  faqErrorMessage,
  fetchFaqFeedbackSummary,
  toFaqErrorCode,
} from './faqApi';
import { formatLocalDateTime } from '../notifications/draftState';

const REASON_LABELS: Record<string, string> = {
  not_solved: '解決しなかった',
  outdated: '内容が古い',
  unclear: '分かりにくい',
  wrong_platform: '端末に合わない',
  other: 'その他',
  unspecified: '理由なし',
};

/// FAQ 評価の分析（実装指示書 §8.9）。
/// User ID・installation ID の一覧は表示しない（RPC も返さない）。
export function FaqFeedbackPage() {
  const summary = useQuery({
    queryKey: ['ops', 'faq', 'feedback'],
    queryFn: fetchFaqFeedbackSummary,
    retry: false,
  });

  if (summary.isPending) {
    return (
      <section className="page">
        <p role="status">読み込み中…</p>
      </section>
    );
  }

  if (summary.isError) {
    return (
      <section className="page">
        <header className="page-header">
          <h1>FAQ評価分析</h1>
          <Link to="/faq">FAQ管理へ戻る</Link>
        </header>
        <div className="card">
          <p className="alert alert-error" role="alert">
            {faqErrorMessage(toFaqErrorCode(summary.error))}（
            {toFaqErrorCode(summary.error)}）
          </p>
        </div>
      </section>
    );
  }

  const data = summary.data;
  const total = data.helpfulCount + data.notHelpfulCount;
  const rate = total === 0 ? null : Math.round((data.helpfulCount / total) * 100);

  return (
    <section className="page">
      <header className="page-header">
        <h1>FAQ評価分析</h1>
        <Link to="/faq">FAQ管理へ戻る</Link>
      </header>

      <div className="card">
        <h2>直近30日</h2>
        <dl className="kv">
          <div>
            <dt>役に立った</dt>
            <dd>{data.helpfulCount}</dd>
          </div>
          <div>
            <dt>解決しなかった</dt>
            <dd>{data.notHelpfulCount}</dd>
          </div>
          <div>
            <dt>「役に立った」率</dt>
            <dd>{rate === null ? '評価なし' : `${rate}%`}</dd>
          </div>
        </dl>
        <p className="muted">
          集計開始: {formatLocalDateTime(data.since)} / 生成:{' '}
          {formatLocalDateTime(data.generatedAt)}
        </p>
        <p className="muted">
          個人を特定できる情報（User ID・installation ID・メール）は取得も表示も
          していません。
        </p>
      </div>

      <div className="card">
        <h2>「解決しなかった」理由</h2>
        {Object.keys(data.reasonBreakdown).length === 0 ? (
          <p role="status">該当する評価はありません。</p>
        ) : (
          <ul className="status-list">
            {Object.entries(data.reasonBreakdown).map(([key, count]) => (
              <li key={key}>
                <span>{REASON_LABELS[key] ?? key}</span>
                <span>{count}</span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="card">
        <h2>OS別</h2>
        {Object.keys(data.platformBreakdown).length === 0 ? (
          <p role="status">該当する評価はありません。</p>
        ) : (
          <ul className="status-list">
            {Object.entries(data.platformBreakdown).map(([key, count]) => (
              <li key={key}>
                <span>{key === 'unknown' ? '不明' : key}</span>
                <span>{count}</span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="card">
        <h2>アプリバージョン別</h2>
        {Object.keys(data.appVersionBreakdown).length === 0 ? (
          <p role="status">該当する評価はありません。</p>
        ) : (
          <ul className="status-list">
            {Object.entries(data.appVersionBreakdown).map(([key, count]) => (
              <li key={key}>
                <span>{key === 'unknown' ? '不明' : `v${key}`}</span>
                <span>{count}</span>
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="card">
        <h2>記事別（「解決しなかった」が多い順）</h2>
        {data.articles.length === 0 ? (
          <p role="status">該当する評価はありません。</p>
        ) : (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">タイトル</th>
                  <th scope="col">slug</th>
                  <th scope="col">役に立った</th>
                  <th scope="col">解決しなかった</th>
                  <th scope="col"> </th>
                </tr>
              </thead>
              <tbody>
                {data.articles.map((row) => (
                  <tr key={row.articleId}>
                    <td>{row.title}</td>
                    <td className="mono">{row.slug}</td>
                    <td>{row.helpfulCount}</td>
                    <td>{row.notHelpfulCount}</td>
                    <td>
                      <Link to={`/faq/${row.articleId}`}>編集</Link>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </section>
  );
}
