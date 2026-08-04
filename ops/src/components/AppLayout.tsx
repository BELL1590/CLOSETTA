import { NavLink, Outlet } from 'react-router';

import { contextOf, useAdminSession } from '../features/auth/adminSession';
import { appEnvLabel, opsEnv, shortBuildSha } from '../lib/env';
import { hasPermission, shortenId } from '../lib/permissions';
import { roleLabel, type PermissionKey } from '../types/admin';
import { OPS_VERSION } from '../lib/appMeta';

type NavItem = {
  to: string;
  label: string;
  permission: PermissionKey;
  implemented: boolean;
};

const NAV_ITEMS: readonly NavItem[] = [
  { to: '/dashboard', label: 'ダッシュボード', permission: 'dashboard.read', implemented: true },
  { to: '/audit', label: '監査ログ', permission: 'audit.read', implemented: true },
  { to: '/system', label: 'システム状態', permission: 'system.read', implemented: true },
  { to: '/faq', label: 'FAQ管理', permission: 'faq.read', implemented: false },
  { to: '/tickets', label: '問い合わせ', permission: 'ticket.read', implemented: false },
  { to: '/notifications', label: '通知センター', permission: 'notification.read', implemented: false },
  { to: '/incidents', label: 'インシデント', permission: 'incident.read', implemented: false },
  { to: '/billing', label: '課金・返金', permission: 'billing.read', implemented: false },
  { to: '/ai', label: 'AI Gateway', permission: 'ai.read', implemented: false },
  { to: '/releases', label: 'リリース管理', permission: 'release.read', implemented: false },
  { to: '/settings', label: '管理者設定', permission: 'admin.manage', implemented: false },
];

/// 管理画面の共通レイアウト。
///
/// UI 方針（実装指示書 §5.3）:
/// - Desktop first（1280px 主対象 / 1024px でも操作可能）
/// - ダークモードは入れない
/// - 色だけで状態を表さない（必ず文字を添える）
/// - 内部IDは短縮表示
export function AppLayout() {
  const { state, signOut, sessionStartedAt, lastRefreshedAt } = useAdminSession();
  const context = contextOf(state);

  return (
    <div className="app-shell">
      <aside className="app-sidebar">
        <div className="app-brand">
          <strong>CLOSETTA Ops</strong>
          <span className="app-env" data-env={opsEnv.appEnv}>
            環境: {appEnvLabel()}
          </span>
        </div>
        <nav aria-label="管理メニュー">
          <ul>
            {NAV_ITEMS.map((item) => {
              const allowed = hasPermission(context, item.permission);
              if (!allowed) return null;
              return (
                <li key={item.to}>
                  <NavLink
                    to={item.to}
                    className={({ isActive }) =>
                      isActive ? 'nav-link nav-link-active' : 'nav-link'
                    }
                  >
                    {item.label}
                    {!item.implemented && (
                      <span className="nav-badge">未実装</span>
                    )}
                  </NavLink>
                </li>
              );
            })}
          </ul>
        </nav>
        <p className="app-version">
          Ops v{OPS_VERSION} / build {shortBuildSha()}
        </p>
      </aside>

      <div className="app-main">
        <header className="app-header">
          <dl className="session-info">
            <div>
              <dt>管理者</dt>
              <dd>
                {context?.displayName ?? '(表示名なし)'}
                <span className="muted"> / {shortenId(context?.userId ?? '')}</span>
              </dd>
            </div>
            <div>
              <dt>Role</dt>
              <dd>{context ? roleLabel(context.role) : '-'}</dd>
            </div>
            <div>
              <dt>認証レベル</dt>
              <dd>
                {context?.aal === 'aal2' ? 'AAL2（二要素認証済み）' : 'AAL1'}
              </dd>
            </div>
            <div>
              <dt>セッション開始</dt>
              <dd>{formatTime(sessionStartedAt)}</dd>
            </div>
            <div>
              <dt>最終更新</dt>
              <dd>{formatTime(lastRefreshedAt)}</dd>
            </div>
          </dl>
          <button
            type="button"
            className="btn btn-secondary"
            onClick={() => void signOut()}
          >
            ログアウト
          </button>
        </header>

        <main className="app-content">
          <Outlet />
        </main>
      </div>
    </div>
  );
}

function formatTime(iso: string | null): string {
  if (iso === null) return '-';
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '-';
  return date.toLocaleString('ja-JP', { hour12: false });
}
