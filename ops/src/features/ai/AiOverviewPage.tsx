import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import { aiErrorMessage, fetchAiOverview, toAiErrorCode } from './aiApi';
import {
  AI_COST_DISCLAIMER,
  AI_INCIDENT_NOTICE,
  AI_KILL_SWITCH_NOTICE,
  AI_METRIC_UNAVAILABLE,
  AI_MODE_LABELS,
  AI_SECRET_NOTICE,
  aiFeatureLabel,
  estimatedCostText,
  formatDateTime,
  healthStatusLabel,
  latencyText,
  metricText,
  rateText,
  reasonLabel,
} from './aiTypes';

/// AI Gateway の概要（実装指示書 §14 Overview）。
///
/// - 取得失敗時は **0 を表示しない**（「取得できませんでした」を出す）
/// - Prompt / 画像 / User ID / AI 出力 / Secret を表示しない
/// - コストは「推定コスト」表記。単価未設定なら計算できないと明示する
/// - 障害連携は固定 Link のみ（自動送信しない）
export function AiOverviewPage() {
  const overview = useQuery({
    queryKey: ['ops', 'ai', 'overview'],
    queryFn: fetchAiOverview,
    retry: false,
    staleTime: 30_000,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>AI Gateway</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/ai/models">
            Model カタログ
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/ai/health">
            Provider Health
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/ai/history">
            変更履歴
          </Link>
        </div>
      </header>

      <p className="hint">{AI_SECRET_NOTICE}</p>
      <p className="hint">{AI_KILL_SWITCH_NOTICE}</p>

      {overview.isPending && <p role="status">読み込み中…</p>}
      {overview.isError && (
        <p className="alert alert-error" role="alert">
          {AI_METRIC_UNAVAILABLE}：
          {aiErrorMessage(toAiErrorCode(overview.error))}（
          {toAiErrorCode(overview.error)}）
        </p>
      )}

      {overview.isSuccess && (
        <>
          <div className="card">
            <h2>状態</h2>
            <dl className="kv">
              <div>
                <dt>停止中の機能</dt>
                <dd>{metricText(overview.data.disabledFeatureCount)}</dd>
              </div>
              <div>
                <dt>集計時刻</dt>
                <dd>{formatDateTime(overview.data.generatedAt)}</dd>
              </div>
            </dl>
            <p className="hint">{AI_COST_DISCLAIMER}</p>
          </div>

          <div className="card">
            <h2>機能別（直近24時間）</h2>
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>機能</th>
                    <th>Mode</th>
                    <th>Primary</th>
                    <th>Fallback</th>
                    <th>リクエスト</th>
                    <th>成功率</th>
                    <th>Fallback率</th>
                    <th>エラー率</th>
                    <th>p50</th>
                    <th>p95</th>
                    <th>Token(入/出)</th>
                    <th>推定コスト</th>
                    <th>Config</th>
                  </tr>
                </thead>
                <tbody>
                  {overview.data.features.map((f) => (
                    <tr key={f.featureKey}>
                      <td>
                        <Link to={`/ai/features/${f.featureKey}`}>
                          {aiFeatureLabel(f.featureKey)}
                        </Link>
                      </td>
                      <td>
                        <span className={`badge badge-ai-${f.mode}`}>
                          {AI_MODE_LABELS[f.mode]}
                        </span>
                      </td>
                      <td>{f.primaryModel ?? '-'}</td>
                      <td>
                        {f.fallbackEnabled ? (f.fallbackModel ?? '-') : '無効'}
                      </td>
                      <td>{metricText(f.requestCount24h)}</td>
                      <td>{rateText(f.successCount24h, f.requestCount24h)}</td>
                      <td>{rateText(f.fallbackCount24h, f.requestCount24h)}</td>
                      <td>{rateText(f.errorCount24h, f.requestCount24h)}</td>
                      <td>{latencyText(f.p50LatencyMs)}</td>
                      <td>{latencyText(f.p95LatencyMs)}</td>
                      <td>
                        {metricText(f.inputTokens24h)} /{' '}
                        {metricText(f.outputTokens24h)}
                      </td>
                      <td>{estimatedCostText(f.estimatedCostMicros24h)}</td>
                      <td>v{f.version}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          <div className="card">
            <h2>Provider Health（直近）</h2>
            {overview.data.latestHealth.length === 0 ? (
              <p className="hint">まだ実行履歴がありません。</p>
            ) : (
              <div className="table-scroll">
                <table className="data-table">
                  <thead>
                    <tr>
                      <th>Model</th>
                      <th>種別</th>
                      <th>結果</th>
                      <th>理由</th>
                      <th>応答時間</th>
                      <th>実行日時</th>
                    </tr>
                  </thead>
                  <tbody>
                    {overview.data.latestHealth.map((h, index) => (
                      <tr key={`${h.providerKey}-${h.modelKey}-${index}`}>
                        <td>
                          {h.providerKey} / {h.modelKey}
                        </td>
                        <td>
                          {h.checkType === 'smoke_test'
                            ? 'スモークテスト'
                            : 'メタデータ確認'}
                        </td>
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
        </>
      )}

      <div className="card">
        <h2>障害・通知の連携</h2>
        <p className="hint">{AI_INCIDENT_NOTICE}</p>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/incidents/new">
            障害情報を作成
          </Link>
          <Link
            className="btn btn-secondary btn-inline"
            to="/notifications/new"
          >
            通知センターを開く
          </Link>
        </div>
      </div>
    </section>
  );
}
