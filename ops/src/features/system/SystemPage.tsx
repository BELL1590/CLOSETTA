import {
  FLUTTER_APP_VERSION,
  LATEST_MIGRATION_FILE,
  LATEST_MIGRATION_NUMBER,
  OPS_FEATURES,
  OPS_VERSION,
} from '../../lib/appMeta';
import { appEnvLabel, isSupabaseConfigured, opsEnv, shortBuildSha } from '../../lib/env';
import { contextOf, useAdminSession } from '../auth/adminSession';

type Status = 'configured' | 'reachable' | 'failed' | 'unknown';

const STATUS_LABELS: Record<Status, string> = {
  configured: '設定済み',
  reachable: '到達可能',
  failed: '失敗',
  unknown: '未確認',
};

/// システム状態画面。
///
/// **Secret 値は一切表示しない。**（実装指示書 §12）
/// 表示するのは configured / reachable / failed / unknown の状態だけ。
export function SystemPage() {
  const { state } = useAdminSession();
  const context = contextOf(state);

  const supabaseStatus: Status = isSupabaseConfigured() ? 'configured' : 'unknown';
  const authStatus: Status =
    state.status === 'admin'
      ? 'reachable'
      : state.status === 'error'
        ? 'failed'
        : 'unknown';
  const adminContextStatus: Status =
    state.status === 'admin'
      ? 'reachable'
      : state.status === 'forbidden'
        ? 'failed'
        : 'unknown';

  return (
    <section className="page">
      <header className="page-header">
        <h1>システム状態</h1>
      </header>

      <div className="card">
        <h2>接続</h2>
        <p className="muted">
          接続先URL・キー・Secret の値は表示しません（状態のみ）。
        </p>
        <ul className="status-list">
          <StatusRow label="App 環境" value={appEnvLabel()} />
          <StatusRow label="Supabase 接続設定" status={supabaseStatus} />
          <StatusRow label="Auth 接続" status={authStatus} />
          <StatusRow label="Admin Context 取得" status={adminContextStatus} />
          <StatusRow
            label="Ops API Base URL"
            status={opsEnv.apiBaseUrl.length > 0 ? 'configured' : 'unknown'}
          />
        </ul>
      </div>

      <div className="card">
        <h2>ビルド</h2>
        <ul className="status-list">
          <StatusRow label="Ops Version" value={`v${OPS_VERSION}`} />
          <StatusRow label="Git Commit SHA" value={shortBuildSha()} />
          <StatusRow label="Flutter アプリ Version" value={FLUTTER_APP_VERSION} />
        </ul>
      </div>

      <div className="card">
        <h2>Migration 監査結果</h2>
        <ul className="status-list">
          <StatusRow label="最新 migration 番号" value={LATEST_MIGRATION_NUMBER} />
          <StatusRow label="最新 migration ファイル" value={LATEST_MIGRATION_FILE} />
          <StatusRow label="本番への適用" status="unknown" />
        </ul>
        <p className="muted">
          本番 DB への適用状況は Ops からは確認できません。Supabase 側で確認して
          ください。
        </p>
      </div>

      <div className="card">
        <h2>権限</h2>
        <ul className="status-list">
          <StatusRow
            label="現在の認証レベル"
            value={context?.aal === 'aal2' ? 'AAL2（二要素認証済み）' : 'AAL1'}
          />
          <StatusRow
            label="付与されている権限"
            value={String(context?.permissions.length ?? 0)}
          />
        </ul>
        {context !== null && context.permissions.length > 0 && (
          <ul className="chip-list">
            {context.permissions.map((permission) => (
              <li key={permission} className="chip">
                {permission}
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="card">
        <h2>機能の実装状態</h2>
        <ul className="status-list">
          {OPS_FEATURES.map((feature) => (
            <li key={feature.key}>
              <span>{feature.label}</span>
              <span
                className={
                  feature.status === 'available'
                    ? 'badge badge-success'
                    : 'badge badge-pending'
                }
              >
                {feature.status === 'available'
                  ? `実装済み（${feature.phase}）`
                  : `未実装（${feature.phase}）`}
              </span>
            </li>
          ))}
        </ul>
      </div>

      <div className="card">
        <h2>Feature Flag</h2>
        <p className="muted">
          アプリの Feature Flag は Dart のコンパイル時定数
          （<code>lib/config/feature_flags.dart</code>）です。DB にも API にも
          存在しないため、Ops からは変更できません。
        </p>
      </div>
    </section>
  );
}

function StatusRow({
  label,
  status,
  value,
}: {
  label: string;
  status?: Status;
  value?: string;
}) {
  return (
    <li>
      <span>{label}</span>
      {status !== undefined ? (
        <span className={`badge badge-${status}`}>{STATUS_LABELS[status]}</span>
      ) : (
        <span className="mono">{value}</span>
      )}
    </li>
  );
}
