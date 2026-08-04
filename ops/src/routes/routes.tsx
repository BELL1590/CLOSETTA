import { Navigate, Route, Routes } from 'react-router';

import { AppLayout } from '../components/AppLayout';
import { NotImplementedPage } from '../components/NotImplementedPage';
import { RouteGuard } from '../components/RouteGuard';
import { AuditPage } from '../features/audit/AuditPage';
import { LoginPage } from '../features/auth/LoginPage';
import { MfaPage } from '../features/auth/MfaPage';
import { UnauthorizedPage } from '../features/auth/UnauthorizedPage';
import { DashboardPage } from '../features/dashboard/DashboardPage';
import { SystemPage } from '../features/system/SystemPage';
import type { PermissionKey } from '../types/admin';

type FuturePage = {
  path: string;
  title: string;
  phase: string;
  permission: PermissionKey;
  description: string;
};

/// 後続 Phase 用 Route。Permission は既に定義済みだが、Role へ割り当てて
/// いない権限もあるため、権限が無ければ /unauthorized になる（§6 / §8.3）。
const FUTURE_PAGES: readonly FuturePage[] = [
  {
    path: '/faq',
    title: 'FAQ管理',
    phase: 'OPS-2',
    permission: 'faq.read',
    description: 'FAQ の登録・公開と、アプリ内 FAQ への配信を扱う予定です。',
  },
  {
    path: '/tickets',
    title: '問い合わせ管理',
    phase: 'OPS-3',
    permission: 'ticket.read',
    description: '問い合わせの受付・割当・返信を扱う予定です。',
  },
  {
    path: '/notifications',
    title: '通知センター',
    phase: 'OPS-NOTIFY',
    permission: 'notification.read',
    description:
      '既存の一斉配信基盤（冪等・Rate Limit・Deep Link allowlist）を UI から扱う予定です。',
  },
  {
    path: '/incidents',
    title: 'インシデント',
    phase: '後続 Phase',
    permission: 'incident.read',
    description: '障害の記録と対応状況の共有を扱う予定です。',
  },
  {
    path: '/billing',
    title: '課金・返金',
    phase: '後続 Phase',
    permission: 'billing.read',
    description: '課金状況の確認と返金の承認フローを扱う予定です。',
  },
  {
    path: '/ai',
    title: 'AI Gateway',
    phase: '後続 Phase',
    permission: 'ai.read',
    description: 'AI Provider のルーティングと利用状況を扱う予定です。',
  },
  {
    path: '/releases',
    title: 'リリース管理',
    phase: '後続 Phase',
    permission: 'release.read',
    description: 'アプリのリリース情報と配信状況を扱う予定です。',
  },
  {
    path: '/settings',
    title: '管理者設定',
    phase: '後続 Phase',
    permission: 'admin.manage',
    description:
      '管理者の追加・Role 変更・無効化を扱う予定です（Edge Function 経由）。',
  },
];

export function AppRoutes() {
  return (
    <Routes>
      <Route path="/login" element={<LoginPage />} />
      <Route path="/mfa" element={<MfaPage />} />
      <Route path="/unauthorized" element={<UnauthorizedPage />} />

      <Route
        element={
          <RouteGuard>
            <AppLayout />
          </RouteGuard>
        }
      >
        <Route
          path="/dashboard"
          element={
            <RouteGuard permission="dashboard.read">
              <DashboardPage />
            </RouteGuard>
          }
        />
        <Route
          path="/audit"
          element={
            <RouteGuard permission="audit.read">
              <AuditPage />
            </RouteGuard>
          }
        />
        <Route
          path="/system"
          element={
            <RouteGuard permission="system.read">
              <SystemPage />
            </RouteGuard>
          }
        />

        {FUTURE_PAGES.map((page) => (
          <Route
            key={page.path}
            path={page.path}
            element={
              <RouteGuard permission={page.permission}>
                <NotImplementedPage
                  title={page.title}
                  phase={page.phase}
                  description={page.description}
                />
              </RouteGuard>
            }
          />
        ))}
      </Route>

      <Route path="/" element={<Navigate to="/dashboard" replace />} />
      <Route path="*" element={<Navigate to="/dashboard" replace />} />
    </Routes>
  );
}
