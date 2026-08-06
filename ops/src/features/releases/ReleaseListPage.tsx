import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  fetchReleaseSummary,
  fetchReleases,
  releaseErrorMessage,
  toReleaseErrorCode,
  type ReleaseQuery,
} from './releaseApi';
import {
  NO_AUTOMATION_NOTICE,
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_CHANNELS,
  RELEASE_CHANNEL_LABELS,
  RELEASE_METRIC_UNAVAILABLE,
  RELEASE_PLATFORMS,
  RELEASE_PLATFORM_LABELS,
  RELEASE_STATUSES,
  formatDateTime,
  isChecklistReady,
  metricText,
  releaseStatusLabel,
  type ReleaseChannel,
  type ReleasePlatform,
  type ReleaseStatus,
} from './releaseTypes';

const PAGE_SIZE = 25;

/// リリース台帳の一覧（実装指示書 §15）。
///
/// - **Ops の状態はストアの状態ではない**と常時表示する
/// - 取得失敗時は 0 と断定せず、取得失敗を表示する
/// - Secret / 証明書 / 任意 URL の入力欄は作らない
export function ReleaseListPage() {
  const [page, setPage] = useState(0);
  const [platform, setPlatform] = useState('');
  const [status, setStatus] = useState('');
  const [channel, setChannel] = useState('');

  const summary = useQuery({
    queryKey: ['ops', 'releases', 'summary'],
    queryFn: fetchReleaseSummary,
    retry: false,
    staleTime: 30_000,
  });

  const query: ReleaseQuery = {
    page,
    pageSize: PAGE_SIZE,
    ...(platform ? { platform: platform as ReleasePlatform } : {}),
    ...(status ? { status: status as ReleaseStatus } : {}),
    ...(channel ? { channel: channel as ReleaseChannel } : {}),
  };

  const releases = useQuery({
    queryKey: ['ops', 'releases', 'list', query],
    queryFn: () => fetchReleases(query),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>リリース管理</h1>
        <div className="button-row">
          <Link className="btn btn-primary btn-inline" to="/releases/new">
            リリースを作成
          </Link>
          <Link
            className="btn btn-secondary btn-inline"
            to="/releases/policies"
          >
            更新ポリシー
          </Link>
        </div>
      </header>

      <p className="hint">{OPS_NOT_STORE_DISCLAIMER}</p>
      <p className="hint">{NO_AUTOMATION_NOTICE}</p>

      <div className="card">
        <h2>概要</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {RELEASE_METRIC_UNAVAILABLE}：
            {releaseErrorMessage(toReleaseErrorCode(summary.error))}（
            {toReleaseErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <dl className="kv">
            <div>
              <dt>下書き</dt>
              <dd>{metricText(summary.data.draftCount)}</dd>
            </div>
            <div>
              <dt>QA中</dt>
              <dd>{metricText(summary.data.qaCount)}</dd>
            </div>
            <div>
              <dt>承認待ち</dt>
              <dd>{metricText(summary.data.awaitingApprovalCount)}</dd>
            </div>
            <div>
              <dt>審査中（記録）</dt>
              <dd>{metricText(summary.data.inReviewCount)}</dd>
            </div>
            <div>
              <dt>配信中（記録）</dt>
              <dd>{metricText(summary.data.rollingOutCount)}</dd>
            </div>
            <div>
              <dt>公開中（記録）</dt>
              <dd>{metricText(summary.data.liveCount)}</dd>
            </div>
            <div>
              <dt>配信停止</dt>
              <dd>{metricText(summary.data.haltedCount)}</dd>
            </div>
            <div>
              <dt>チェックリスト未完了</dt>
              <dd>{metricText(summary.data.checklistIncompleteCount)}</dd>
            </div>
            <div>
              <dt>ストア未確認</dt>
              <dd>{metricText(summary.data.storeUnconfirmedCount)}</dd>
            </div>
            <div>
              <dt>有効な更新ポリシー</dt>
              <dd>{metricText(summary.data.activePolicyCount)}</dd>
            </div>
            <div>
              <dt>必須更新中</dt>
              <dd>{metricText(summary.data.requiredPolicyCount)}</dd>
            </div>
            <div>
              <dt>最新 Android</dt>
              <dd>
                {summary.data.latestAndroid === null
                  ? '-'
                  : `v${summary.data.latestAndroid.versionName} (${summary.data.latestAndroid.buildNumber})`}
              </dd>
            </div>
            <div>
              <dt>最新 iOS</dt>
              <dd>
                {summary.data.latestIos === null
                  ? '-'
                  : `v${summary.data.latestIos.versionName} (${summary.data.latestIos.buildNumber})`}
              </dd>
            </div>
            <div>
              <dt>集計時刻</dt>
              <dd>{formatDateTime(summary.data.generatedAt)}</dd>
            </div>
          </dl>
        )}
      </div>

      <div className="card">
        <h2>リリース</h2>
        <div className="filter-grid">
          <div className="field">
            <label htmlFor="rel-platform">プラットフォーム</label>
            <select
              id="rel-platform"
              value={platform}
              onChange={(e) => {
                setPlatform(e.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {RELEASE_PLATFORMS.map((value) => (
                <option key={value} value={value}>
                  {RELEASE_PLATFORM_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="rel-status">状態</label>
            <select
              id="rel-status"
              value={status}
              onChange={(e) => {
                setStatus(e.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {RELEASE_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {releaseStatusLabel(value)}
                </option>
              ))}
            </select>
          </div>
          <div className="field">
            <label htmlFor="rel-channel">チャネル</label>
            <select
              id="rel-channel"
              value={channel}
              onChange={(e) => {
                setChannel(e.target.value);
                setPage(0);
              }}
            >
              <option value="">すべて</option>
              {RELEASE_CHANNELS.map((value) => (
                <option key={value} value={value}>
                  {RELEASE_CHANNEL_LABELS[value]}
                </option>
              ))}
            </select>
          </div>
        </div>

        {releases.isPending && <p role="status">読み込み中…</p>}
        {releases.isError && (
          <p className="alert alert-error" role="alert">
            {RELEASE_METRIC_UNAVAILABLE}：
            {releaseErrorMessage(toReleaseErrorCode(releases.error))}（
            {toReleaseErrorCode(releases.error)}）
          </p>
        )}
        {releases.isSuccess && releases.data.rows.length === 0 && (
          <p className="hint">該当するリリースがありません。</p>
        )}
        {releases.isSuccess && releases.data.rows.length > 0 && (
          <>
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>ID</th>
                    <th>Platform</th>
                    <th>Version</th>
                    <th>Build</th>
                    <th>チャネル</th>
                    <th>状態</th>
                    <th>チェックリスト</th>
                    <th>ストア確認</th>
                    <th>更新</th>
                  </tr>
                </thead>
                <tbody>
                  {releases.data.rows.map((row) => (
                    <tr key={row.id}>
                      <td>
                        <Link to={`/releases/${row.id}`}>{row.publicId}</Link>
                      </td>
                      <td>{RELEASE_PLATFORM_LABELS[row.platform]}</td>
                      <td>v{row.versionName}</td>
                      <td>{row.buildNumber}</td>
                      <td>{RELEASE_CHANNEL_LABELS[row.channel]}</td>
                      <td>
                        <span className={`badge badge-rel-${row.status}`}>
                          {releaseStatusLabel(row.status)}
                        </span>
                      </td>
                      <td>
                        {row.checklist === null
                          ? '-'
                          : isChecklistReady(row.checklist)
                            ? '完了'
                            : `未完了 ${row.checklist.requiredPending + row.checklist.requiredFailed}`}
                      </td>
                      <td>
                        {row.storeAvailableAt === null ? '未確認' : '確認済み'}
                      </td>
                      <td>{formatDateTime(row.updatedAt)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className="pager">
              <button
                type="button"
                className="btn btn-secondary btn-inline"
                disabled={page === 0}
                onClick={() => setPage((p) => Math.max(0, p - 1))}
              >
                前へ
              </button>
              <span>{page + 1} ページ</span>
              <button
                type="button"
                className="btn btn-secondary btn-inline"
                disabled={!releases.data.hasMore}
                onClick={() => setPage((p) => p + 1)}
              >
                次へ
              </button>
            </div>
          </>
        )}
      </div>
    </section>
  );
}
