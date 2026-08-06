import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { aiErrorMessage, fetchAiRouteHistory, toAiErrorCode } from './aiApi';
import {
  AI_METRIC_UNAVAILABLE,
  AI_SECRET_NOTICE,
  aiFeatureLabel,
  formatDateTime,
  versionReasonLabel,
} from './aiTypes';

/// ルーティング設定の変更履歴（実装指示書 §10 / §17）。
///
/// - Version は不変。Rollback しても上書きされず新 Version が積まれる
/// - **Secret は履歴に含まれない**（Rollback 対象でもない）
/// - Prompt / 画像 / User ID / AI 出力は保存していないので表示できない
export function AiHistoryPage() {
  const history = useQuery({
    queryKey: ['ops', 'ai', 'routeHistory'],
    queryFn: () => fetchAiRouteHistory(100),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>ルーティング変更履歴</h1>
        <Link className="btn btn-secondary btn-inline" to="/ai">
          AI Gateway へ戻る
        </Link>
      </header>

      <p className="hint">{AI_SECRET_NOTICE}</p>

      {history.isPending && <p role="status">読み込み中…</p>}
      {history.isError && (
        <p className="alert alert-error" role="alert">
          {AI_METRIC_UNAVAILABLE}：
          {aiErrorMessage(toAiErrorCode(history.error))}（
          {toAiErrorCode(history.error)}）
        </p>
      )}

      {history.isSuccess && (
        <div className="card">
          <h2>履歴</h2>
          {history.data.length === 0 ? (
            <p className="hint">履歴がありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>機能</th>
                    <th>Version</th>
                    <th>Mode</th>
                    <th>Primary</th>
                    <th>Fallback</th>
                    <th>理由</th>
                    <th>メモ</th>
                    <th>日時</th>
                  </tr>
                </thead>
                <tbody>
                  {history.data.map((row) => (
                    <tr key={`${row.featureKey}-${row.version}`}>
                      <td>
                        <Link to={`/ai/features/${row.featureKey}`}>
                          {aiFeatureLabel(row.featureKey)}
                        </Link>
                      </td>
                      <td>v{row.version}</td>
                      <td>{row.config.mode ?? '-'}</td>
                      <td>{row.config.primaryModel ?? '-'}</td>
                      <td>
                        {row.config.fallbackEnabled === true
                          ? (row.config.fallbackModel ?? '-')
                          : '無効'}
                      </td>
                      <td>{versionReasonLabel(row.reasonCode)}</td>
                      <td>{row.note ?? '-'}</td>
                      <td>{formatDateTime(row.createdAt)}</td>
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
