import { useQuery } from '@tanstack/react-query';
import { Link } from 'react-router';

import {
  fetchUpdatePolicies,
  releaseErrorMessage,
  toReleaseErrorCode,
} from './releaseApi';
import {
  OPS_NOT_STORE_DISCLAIMER,
  RELEASE_METRIC_UNAVAILABLE,
  RELEASE_PLATFORM_LABELS,
  REQUIRED_UPDATE_REQUIREMENTS,
  UPDATE_POLICY_MODE_LABELS,
  formatDateTime,
  policyStatusLabel,
} from './releaseTypes';

/// 更新ポリシーの一覧（実装指示書 §15）。
///
/// - 取得失敗時は 0 と断定せず、取得失敗を表示する
/// - 必須更新の要件（ストア確認・別管理者承認・Build・Grace）を常時表示する
export function UpdatePolicyListPage() {
  const policies = useQuery({
    queryKey: ['ops', 'releases', 'policies'],
    queryFn: () => fetchUpdatePolicies({}),
    retry: false,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>更新ポリシー</h1>
        <div className="button-row">
          <Link
            className="btn btn-primary btn-inline"
            to="/releases/policies/new"
          >
            ポリシーを作成
          </Link>
          <Link className="btn btn-secondary btn-inline" to="/releases">
            リリース一覧
          </Link>
        </div>
      </header>

      <p className="hint">{OPS_NOT_STORE_DISCLAIMER}</p>
      <p className="hint">{REQUIRED_UPDATE_REQUIREMENTS}</p>

      {policies.isPending && <p role="status">読み込み中…</p>}
      {policies.isError && (
        <p className="alert alert-error" role="alert">
          {RELEASE_METRIC_UNAVAILABLE}：
          {releaseErrorMessage(toReleaseErrorCode(policies.error))}（
          {toReleaseErrorCode(policies.error)}）
        </p>
      )}

      {policies.isSuccess && (
        <div className="card">
          <h2>ポリシー</h2>
          {policies.data.length === 0 ? (
            <p className="hint">更新ポリシーはまだありません。</p>
          ) : (
            <div className="table-scroll">
              <table className="data-table">
                <thead>
                  <tr>
                    <th>ID</th>
                    <th>Platform</th>
                    <th>種別</th>
                    <th>状態</th>
                    <th>最低 Build</th>
                    <th>推奨 Build</th>
                    <th>ストア確認</th>
                    <th>適用開始</th>
                    <th>猶予期限</th>
                  </tr>
                </thead>
                <tbody>
                  {policies.data.map((row) => (
                    <tr key={row.id}>
                      <td>
                        <Link to={`/releases/policies/${row.id}`}>
                          {row.publicId}
                        </Link>
                      </td>
                      <td>{RELEASE_PLATFORM_LABELS[row.platform]}</td>
                      <td>
                        <span className={`badge badge-upd-${row.mode}`}>
                          {UPDATE_POLICY_MODE_LABELS[row.mode]}
                        </span>
                      </td>
                      <td>{policyStatusLabel(row.status)}</td>
                      <td>{row.minimumBuildNumber ?? '-'}</td>
                      <td>{row.recommendedBuildNumber ?? '-'}</td>
                      <td>
                        {row.storeAvailabilityConfirmed ? '確認済み' : '未確認'}
                      </td>
                      <td>{formatDateTime(row.effectiveAt)}</td>
                      <td>{formatDateTime(row.graceUntil)}</td>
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
