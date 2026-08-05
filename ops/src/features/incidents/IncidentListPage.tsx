import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  fetchIncidentSummary,
  fetchIncidents,
  fetchServiceComponents,
  incidentErrorMessage,
  toIncidentErrorCode,
  type IncidentQuery,
} from './incidentApi';
import {
  INCIDENT_SEVERITIES,
  INCIDENT_SEVERITY_LABELS,
  INCIDENT_STATUSES,
  INCIDENT_STATUS_LABELS,
  INCIDENT_TYPES,
  INCIDENT_TYPE_LABELS,
  INCIDENT_VISIBILITIES,
  INCIDENT_VISIBILITY_LABELS,
  isScheduleOverdue,
  type IncidentSeverity,
  type IncidentStatus,
  type IncidentType,
  type IncidentVisibility,
} from './incidentTypes';
import { formatLocalDateTime } from '../notifications/draftState';

const PAGE_SIZE = 25;

/// 障害・メンテナンス一覧（実装指示書 §11.2 / §11.3）。
/// 取得失敗時は 0 を表示せず、取得失敗を表示する。
export function IncidentListPage() {
  const [page, setPage] = useState(0);
  const [status, setStatus] = useState<IncidentStatus | ''>('');
  const [severity, setSeverity] = useState<IncidentSeverity | ''>('');
  const [visibility, setVisibility] = useState<IncidentVisibility | ''>('');
  const [incidentType, setIncidentType] = useState<IncidentType | ''>('');
  const [componentKey, setComponentKey] = useState('');
  const [bannerOnly, setBannerOnly] = useState(false);
  const [startedFrom, setStartedFrom] = useState('');

  const summary = useQuery({
    queryKey: ['ops', 'incidents', 'summary'],
    queryFn: fetchIncidentSummary,
    retry: false,
    staleTime: 30_000,
  });

  const components = useQuery({
    queryKey: ['ops', 'incidents', 'components'],
    queryFn: fetchServiceComponents,
    retry: false,
  });

  const query: IncidentQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(status ? { status } : {}),
    ...(severity ? { severity } : {}),
    ...(visibility ? { visibility } : {}),
    ...(incidentType ? { incidentType } : {}),
    ...(componentKey ? { componentKey } : {}),
    ...(bannerOnly ? { bannerOnly: true } : {}),
    ...(startedFrom
      ? { startedFrom: new Date(startedFrom).toISOString() }
      : {}),
  };

  const incidents = useQuery({
    queryKey: ['ops', 'incidents', 'list', query],
    queryFn: () => fetchIncidents(query),
    retry: false,
  });

  function resetPage<T>(setter: (value: T) => void) {
    return (value: T) => {
      setter(value);
      setPage(0);
    };
  }

  return (
    <section className="page">
      <header className="page-header">
        <h1>障害・メンテナンス</h1>
        <div className="button-row">
          <Link className="btn btn-secondary btn-inline" to="/incidents/components">
            構成要素
          </Link>
          <Link className="btn btn-primary btn-inline" to="/incidents/new">
            新規作成
          </Link>
        </div>
      </header>

      <div className="card">
        <h2>概要</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {incidentErrorMessage(toIncidentErrorCode(summary.error))}（
            {toIncidentErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <>
            <dl className="kv">
              <div>
                <dt>進行中</dt>
                <dd>{summary.data.activeCount}</dd>
              </div>
              <div>
                <dt>致命的</dt>
                <dd>{summary.data.criticalCount}</dd>
              </div>
              <div>
                <dt>重大</dt>
                <dd>{summary.data.majorCount}</dd>
              </div>
              <div>
                <dt>経過観察</dt>
                <dd>{summary.data.monitoringCount}</dd>
              </div>
              <div>
                <dt>予定メンテナンス</dt>
                <dd>{summary.data.scheduledCount}</dd>
              </div>
              <div>
                <dt>予定超過</dt>
                <dd>{summary.data.overdueCount}</dd>
              </div>
              <div>
                <dt>24時間以内に解決</dt>
                <dd>{summary.data.resolved24hCount}</dd>
              </div>
              <div>
                <dt>バナー公開中</dt>
                <dd>{summary.data.bannerCount}</dd>
              </div>
              <div>
                <dt>公開版</dt>
                <dd>v{summary.data.snapshotVersion}</dd>
              </div>
              <div>
                <dt>最終公開</dt>
                <dd>{formatLocalDateTime(summary.data.snapshotAt)}</dd>
              </div>
            </dl>
            <p className="muted">
              障害情報の登録・更新から利用者への通知（Push）は自動送信しません。
              通知が必要な場合は通知センターから、テスト送信と二段階確認を経て配信します。
            </p>
          </>
        )}
      </div>

      <div className="card">
        <h2>絞り込み</h2>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="inc-status">状態</label>
            <select
              id="inc-status"
              value={status}
              onChange={(e) =>
                resetPage(setStatus)(e.target.value as IncidentStatus | '')
              }
            >
              <option value="">すべて</option>
              {INCIDENT_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_STATUS_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-severity">重大度</label>
            <select
              id="inc-severity"
              value={severity}
              onChange={(e) =>
                resetPage(setSeverity)(e.target.value as IncidentSeverity | '')
              }
            >
              <option value="">すべて</option>
              {INCIDENT_SEVERITIES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_SEVERITY_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-visibility">公開範囲</label>
            <select
              id="inc-visibility"
              value={visibility}
              onChange={(e) =>
                resetPage(setVisibility)(
                  e.target.value as IncidentVisibility | '',
                )
              }
            >
              <option value="">すべて</option>
              {INCIDENT_VISIBILITIES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_VISIBILITY_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-type">種類</label>
            <select
              id="inc-type"
              value={incidentType}
              onChange={(e) =>
                resetPage(setIncidentType)(e.target.value as IncidentType | '')
              }
            >
              <option value="">すべて</option>
              {INCIDENT_TYPES.map((value) => (
                <option key={value} value={value}>
                  {INCIDENT_TYPE_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-component">構成要素</label>
            <select
              id="inc-component"
              value={componentKey}
              onChange={(e) => resetPage(setComponentKey)(e.target.value)}
            >
              <option value="">すべて</option>
              {(components.data ?? []).map((component) => (
                <option
                  key={component.componentKey}
                  value={component.componentKey}
                >
                  {component.name}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="inc-from">発生日（以降）</label>
            <input
              id="inc-from"
              type="date"
              value={startedFrom}
              onChange={(e) => resetPage(setStartedFrom)(e.target.value)}
            />
          </div>
        </div>
        <div className="button-row">
          <label className="checkbox-label">
            <input
              type="checkbox"
              checked={bannerOnly}
              onChange={(e) => resetPage(setBannerOnly)(e.target.checked)}
            />
            バナー表示中のみ
          </label>
        </div>
      </div>

      <div className="card">
        <h2>一覧</h2>
        {incidents.isPending && <p role="status">読み込み中…</p>}
        {incidents.isError && (
          <p className="alert alert-error" role="alert">
            {incidentErrorMessage(toIncidentErrorCode(incidents.error))}（
            {toIncidentErrorCode(incidents.error)}）
          </p>
        )}
        {incidents.isSuccess && incidents.data.rows.length === 0 && (
          <p role="status">該当する障害情報はありません。</p>
        )}
        {incidents.isSuccess && incidents.data.rows.length > 0 && (
          <div className="table-scroll">
            <table className="data-table">
              <thead>
                <tr>
                  <th scope="col">受付番号</th>
                  <th scope="col">タイトル</th>
                  <th scope="col">重大度</th>
                  <th scope="col">状態</th>
                  <th scope="col">公開範囲</th>
                  <th scope="col">種類</th>
                  <th scope="col">バナー</th>
                  <th scope="col">発生</th>
                  <th scope="col">予定</th>
                  <th scope="col">最終更新</th>
                </tr>
              </thead>
              <tbody>
                {incidents.data.rows.map((row) => {
                  const overdue = isScheduleOverdue(
                    row.scheduled_end_at,
                    row.status,
                  );
                  return (
                    <tr key={row.id}>
                      <td>
                        <Link to={`/incidents/${row.id}`} className="mono">
                          {row.public_id}
                        </Link>
                      </td>
                      <td>{row.title}</td>
                      <td>
                        <span className={`badge badge-sev-${row.severity}`}>
                          {INCIDENT_SEVERITY_LABELS[row.severity]}
                        </span>
                      </td>
                      <td>
                        <span className={`badge badge-inc-${row.status}`}>
                          {INCIDENT_STATUS_LABELS[row.status]}
                        </span>
                      </td>
                      <td>{INCIDENT_VISIBILITY_LABELS[row.visibility]}</td>
                      <td>{INCIDENT_TYPE_LABELS[row.incident_type]}</td>
                      <td>{row.banner_enabled ? '表示中' : '-'}</td>
                      <td>{formatLocalDateTime(row.started_at)}</td>
                      <td>
                        {row.scheduled_start_at === null
                          ? '-'
                          : formatLocalDateTime(row.scheduled_start_at)}
                        {overdue && (
                          <>
                            <br />
                            <span className="hint">予定終了を超過</span>
                          </>
                        )}
                      </td>
                      <td>{formatLocalDateTime(row.updated_at)}</td>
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
            onClick={() => setPage((c) => Math.max(0, c - 1))}
          >
            前へ
          </button>
          <span>{page + 1} ページ目</span>
          <button
            type="button"
            className="btn btn-secondary"
            disabled={!incidents.data?.hasMore}
            onClick={() => setPage((c) => c + 1)}
          >
            次へ
          </button>
        </div>
      </div>
    </section>
  );
}
