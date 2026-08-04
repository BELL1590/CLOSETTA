import { useQuery } from '@tanstack/react-query';

import { fetchDashboardSummary } from '../../lib/adminApi';
import {
  EXTERNAL_SETUP_ITEMS,
  FLUTTER_APP_VERSION,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
} from '../../lib/appMeta';
import { opsErrorMessage, toOpsErrorCode } from '../../lib/errors';
import { contextOf, useAdminSession } from '../auth/adminSession';
import { roleLabel } from '../../types/admin';

/// Ops ダッシュボード。
///
/// **モックの数字を表示しない**（実装指示書 §11）。
/// 件数はすべて get_ops_dashboard_summary()（実 DB）から取得し、
/// 取得できない場合は数値を出さずエラー表示にする。
export function DashboardPage() {
  const { state } = useAdminSession();
  const context = contextOf(state);

  const summary = useQuery({
    queryKey: ['ops', 'dashboard-summary'],
    queryFn: fetchDashboardSummary,
    retry: false,
    staleTime: 30_000,
  });

  return (
    <section className="page">
      <header className="page-header">
        <h1>ダッシュボード</h1>
      </header>

      <div className="card">
        <h2>現在の管理者</h2>
        <dl className="kv">
          <div>
            <dt>Role</dt>
            <dd>{context ? roleLabel(context.role) : '-'}</dd>
          </div>
          <div>
            <dt>認証レベル</dt>
            <dd>{context?.aal === 'aal2' ? 'AAL2（二要素認証済み）' : 'AAL1'}</dd>
          </div>
          <div>
            <dt>権限数</dt>
            <dd>{context?.permissions.length ?? 0}</dd>
          </div>
        </dl>
      </div>

      <div className="card">
        <h2>リポジトリ状態</h2>
        <dl className="kv">
          <div>
            <dt>Flutter アプリ最新バージョン</dt>
            <dd>{FLUTTER_APP_VERSION}</dd>
          </div>
          <div>
            <dt>最新 migration 番号</dt>
            <dd>{LATEST_MIGRATION_NUMBER}</dd>
          </div>
        </dl>
      </div>

      <div className="card">
        <h2>実データ集計</h2>
        {summary.isPending && <p role="status">読み込み中…</p>}
        {summary.isError && (
          <p className="alert alert-error" role="alert">
            {opsErrorMessage(toOpsErrorCode(summary.error))}（
            {toOpsErrorCode(summary.error)}）
          </p>
        )}
        {summary.isSuccess && (
          <dl className="kv">
            <div>
              <dt>管理者数</dt>
              <dd>{summary.data.adminCount}</dd>
            </div>
            <div>
              <dt>有効な管理者数</dt>
              <dd>{summary.data.activeAdminCount}</dd>
            </div>
            <div>
              <dt>直近24時間の監査件数</dt>
              <dd>{summary.data.auditCount24h}</dd>
            </div>
            <div>
              <dt>うち失敗・拒否</dt>
              <dd>{summary.data.auditFailureCount24h}</dd>
            </div>
            <div>
              <dt>直近24時間の一斉配信</dt>
              <dd>{summary.data.broadcastCount24h}</dd>
            </div>
            <div>
              <dt>Push 配信基盤</dt>
              <dd>
                {summary.data.pushBroadcastAvailable ? '利用可能' : '未確認'}
              </dd>
            </div>
          </dl>
        )}
      </div>

      <div className="card">
        <h2>後続 Phase の実装状態</h2>
        <ul className="status-list">
          {OPS_FEATURES.filter((f) => f.status === 'not_implemented').map(
            (feature) => (
              <li key={feature.key}>
                <span>{feature.label}</span>
                <span className="badge badge-pending">
                  未実装（{feature.phase}）
                </span>
              </li>
            ),
          )}
        </ul>
      </div>

      <div className="card">
        <h2>外部設定の未確認項目</h2>
        <p className="muted">
          コードでは完了にできない項目です。実施後もこの一覧は自動では消えません。
        </p>
        <ul className="status-list">
          {EXTERNAL_SETUP_ITEMS.map((item) => (
            <li key={item}>
              <span>{item}</span>
              <span className="badge badge-warn">未確認</span>
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}
