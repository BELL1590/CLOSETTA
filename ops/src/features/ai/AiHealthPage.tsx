import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { aiErrorMessage, fetchAiHealthHistory, toAiErrorCode } from './aiApi';
import {
  AI_CHECK_TYPE_LABELS,
  AI_METRIC_UNAVAILABLE,
  aiFeatureLabel,
  formatDateTime,
  healthStatusLabel,
  latencyText,
  reasonLabel,
} from './aiTypes';

/// Provider Health の履歴（実装指示書 §11）。
///
/// - 応答本文は保存していないため表示できるのは結果・理由コードだけ
/// - API Key / URL 全体 / Prompt は表示しない
/// - 取得失敗時は 0 件と断定せず、取得失敗を表示する
export function AiHealthPage() {
  const history = useQuery({
    queryKey: ['ops', 'ai', 'health'],
    queryFn: () => fetchAiHealthHistory(100),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>Provider Health</h1>
        <Link className="btn btn-secondary btn-inline" to="/ai">
          AI Gateway へ戻る
        </Link>
      </header>

      <p className="hint">
        Health の実行は機能ごとの詳細画面から行います。
        スモークテストは固定の最小プロンプトのみを送り、応答本文は保存しません。
      </p>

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
          <h2>実行履歴</h2>
          {history.data.length === 0 ? (
            <p className="hint">まだ実行履歴がありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>機能</th>
                    <th>Model</th>
                    <th>種別</th>
                    <th>結果</th>
                    <th>理由</th>
                    <th>応答時間</th>
                    <th>実行日時</th>
                  </tr>
                </thead>
                <tbody>
                  {history.data.map((h, index) => (
                    <tr key={`${h.modelKey}-${h.createdAt}-${index}`}>
                      <td>
                        {h.featureKey === null
                          ? '-'
                          : aiFeatureLabel(h.featureKey)}
                      </td>
                      <td>
                        {h.providerKey} / {h.modelKey}
                      </td>
                      <td>{AI_CHECK_TYPE_LABELS[h.checkType]}</td>
                      <td>{healthStatusLabel(h.status)}</td>
                      <td>{reasonLabel(h.reasonCode)}</td>
                      <td>{latencyText(h.latencyMs)}</td>
                      <td>{formatDateTime(h.createdAt)}</td>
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
