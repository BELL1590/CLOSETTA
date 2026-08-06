import { Suspense, lazy } from 'react';
import { Navigate, Route, Routes } from 'react-router';

import { AppLayout } from '../components/AppLayout';
import { NotImplementedPage } from '../components/NotImplementedPage';
import { RouteGuard } from '../components/RouteGuard';
import { LoginPage } from '../features/auth/LoginPage';
import { MfaPage } from '../features/auth/MfaPage';
import { UnauthorizedPage } from '../features/auth/UnauthorizedPage';
import type { PermissionKey } from '../types/admin';

// Route 単位の Lazy Load（OPS-NOTIFY §9.2）。
// 画面追加でメイン Bundle を肥大化させない。
const DashboardPage = lazy(() =>
  import('../features/dashboard/DashboardPage').then((m) => ({
    default: m.DashboardPage,
  })),
);
const AuditPage = lazy(() =>
  import('../features/audit/AuditPage').then((m) => ({ default: m.AuditPage })),
);
const SystemPage = lazy(() =>
  import('../features/system/SystemPage').then((m) => ({
    default: m.SystemPage,
  })),
);
const NotificationsOverviewPage = lazy(() =>
  import('../features/notifications/NotificationsOverviewPage').then((m) => ({
    default: m.NotificationsOverviewPage,
  })),
);
const NewBroadcastPage = lazy(() =>
  import('../features/notifications/NewBroadcastPage').then((m) => ({
    default: m.NewBroadcastPage,
  })),
);
const BroadcastDetailPage = lazy(() =>
  import('../features/notifications/BroadcastDetailPage').then((m) => ({
    default: m.BroadcastDetailPage,
  })),
);
const FaqOverviewPage = lazy(() =>
  import('../features/faq/FaqOverviewPage').then((m) => ({
    default: m.FaqOverviewPage,
  })),
);
const FaqEditorPage = lazy(() =>
  import('../features/faq/FaqEditorPage').then((m) => ({
    default: m.FaqEditorPage,
  })),
);
const FaqVersionsPage = lazy(() =>
  import('../features/faq/FaqVersionsPage').then((m) => ({
    default: m.FaqVersionsPage,
  })),
);
const FaqCategoriesPage = lazy(() =>
  import('../features/faq/FaqCategoriesPage').then((m) => ({
    default: m.FaqCategoriesPage,
  })),
);
const FaqFeedbackPage = lazy(() =>
  import('../features/faq/FaqFeedbackPage').then((m) => ({
    default: m.FaqFeedbackPage,
  })),
);
const TicketListPage = lazy(() =>
  import('../features/tickets/TicketListPage').then((m) => ({
    default: m.TicketListPage,
  })),
);
const TicketDetailPage = lazy(() =>
  import('../features/tickets/TicketDetailPage').then((m) => ({
    default: m.TicketDetailPage,
  })),
);
const TicketMacrosPage = lazy(() =>
  import('../features/tickets/TicketMacrosPage').then((m) => ({
    default: m.TicketMacrosPage,
  })),
);
const IncidentListPage = lazy(() =>
  import('../features/incidents/IncidentListPage').then((m) => ({
    default: m.IncidentListPage,
  })),
);
const IncidentEditorPage = lazy(() =>
  import('../features/incidents/IncidentEditorPage').then((m) => ({
    default: m.IncidentEditorPage,
  })),
);
const IncidentDetailPage = lazy(() =>
  import('../features/incidents/IncidentDetailPage').then((m) => ({
    default: m.IncidentDetailPage,
  })),
);
const IncidentComponentsPage = lazy(() =>
  import('../features/incidents/IncidentComponentsPage').then((m) => ({
    default: m.IncidentComponentsPage,
  })),
);
const BillingOverviewPage = lazy(() =>
  import('../features/billing/BillingOverviewPage').then((m) => ({
    default: m.BillingOverviewPage,
  })),
);
const BillingCustomerPage = lazy(() =>
  import('../features/billing/BillingCustomerPage').then((m) => ({
    default: m.BillingCustomerPage,
  })),
);
const BillingWebhooksPage = lazy(() =>
  import('../features/billing/BillingWebhooksPage').then((m) => ({
    default: m.BillingWebhooksPage,
  })),
);
const RefundListPage = lazy(() =>
  import('../features/billing/RefundListPage').then((m) => ({
    default: m.RefundListPage,
  })),
);
const RefundDetailPage = lazy(() =>
  import('../features/billing/RefundDetailPage').then((m) => ({
    default: m.RefundDetailPage,
  })),
);
const AiOverviewPage = lazy(() =>
  import('../features/ai/AiOverviewPage').then((m) => ({
    default: m.AiOverviewPage,
  })),
);
const AiFeaturePage = lazy(() =>
  import('../features/ai/AiFeaturePage').then((m) => ({
    default: m.AiFeaturePage,
  })),
);
const AiModelsPage = lazy(() =>
  import('../features/ai/AiModelsPage').then((m) => ({
    default: m.AiModelsPage,
  })),
);
const AiHealthPage = lazy(() =>
  import('../features/ai/AiHealthPage').then((m) => ({
    default: m.AiHealthPage,
  })),
);
const AiHistoryPage = lazy(() =>
  import('../features/ai/AiHistoryPage').then((m) => ({
    default: m.AiHistoryPage,
  })),
);
const ReleaseListPage = lazy(() =>
  import('../features/releases/ReleaseListPage').then((m) => ({
    default: m.ReleaseListPage,
  })),
);
const ReleaseEditorPage = lazy(() =>
  import('../features/releases/ReleaseEditorPage').then((m) => ({
    default: m.ReleaseEditorPage,
  })),
);
const ReleaseDetailPage = lazy(() =>
  import('../features/releases/ReleaseDetailPage').then((m) => ({
    default: m.ReleaseDetailPage,
  })),
);
const ReleaseChecklistPage = lazy(() =>
  import('../features/releases/ReleaseChecklistPage').then((m) => ({
    default: m.ReleaseChecklistPage,
  })),
);
const UpdatePolicyListPage = lazy(() =>
  import('../features/releases/UpdatePolicyListPage').then((m) => ({
    default: m.UpdatePolicyListPage,
  })),
);
const UpdatePolicyEditorPage = lazy(() =>
  import('../features/releases/UpdatePolicyEditorPage').then((m) => ({
    default: m.UpdatePolicyEditorPage,
  })),
);
const UpdatePolicyDetailPage = lazy(() =>
  import('../features/releases/UpdatePolicyDetailPage').then((m) => ({
    default: m.UpdatePolicyDetailPage,
  })),
);
const AdminOverviewPage = lazy(() =>
  import('../features/admins/AdminOverviewPage').then((m) => ({
    default: m.AdminOverviewPage,
  })),
);
const AdminListPage = lazy(() =>
  import('../features/admins/AdminListPage').then((m) => ({
    default: m.AdminListPage,
  })),
);
const AdminInvitationsPage = lazy(() =>
  import('../features/admins/AdminInvitationsPage').then((m) => ({
    default: m.AdminInvitationsPage,
  })),
);
const AdminDetailPage = lazy(() =>
  import('../features/admins/AdminDetailPage').then((m) => ({
    default: m.AdminDetailPage,
  })),
);
const AccessReviewListPage = lazy(() =>
  import('../features/admins/AccessReviewListPage').then((m) => ({
    default: m.AccessReviewListPage,
  })),
);
const AccessReviewDetailPage = lazy(() =>
  import('../features/admins/AccessReviewDetailPage').then((m) => ({
    default: m.AccessReviewDetailPage,
  })),
);
const PermissionMatrixPage = lazy(() =>
  import('../features/admins/PermissionMatrixPage').then((m) => ({
    default: m.PermissionMatrixPage,
  })),
);
const SecurityEventsPage = lazy(() =>
  import('../features/admins/SecurityEventsPage').then((m) => ({
    default: m.SecurityEventsPage,
  })),
);

function Lazy({ children }: { children: React.ReactNode }) {
  return (
    <Suspense
      fallback={
        <div className="page-loading" role="status">
          読み込み中…
        </div>
      }
    >
      {children}
    </Suspense>
  );
}

type FuturePage = {
  path: string;
  title: string;
  phase: string;
  permission: PermissionKey;
  description: string;
};

/// 後続 Phase 用 Route。Permission は既に定義済みだが、Role へ割り当てて
/// いない権限もあるため、権限が無ければ /unauthorized になる。
///
/// OPS-8 で `/settings`（管理者設定）を実装したため、現在は空。
const FUTURE_PAGES: readonly FuturePage[] = [];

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
              <Lazy>
                <DashboardPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/audit"
          element={
            <RouteGuard permission="audit.read">
              <Lazy>
                <AuditPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/system"
          element={
            <RouteGuard permission="system.read">
              <Lazy>
                <SystemPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* 通知センター（OPS-NOTIFY）。
            閲覧は notification.read、新規配信は notification.send。
            UI Guard は補助であり、最終判定は Edge Function / RLS が行う。 */}
        <Route
          path="/notifications"
          element={
            <RouteGuard permission="notification.read">
              <Lazy>
                <NotificationsOverviewPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/notifications/new"
          element={
            <RouteGuard permission="notification.send">
              <Lazy>
                <NewBroadcastPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/notifications/:broadcastId"
          element={
            <RouteGuard permission="notification.read">
              <Lazy>
                <BroadcastDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* FAQ CMS（OPS-2）。
            閲覧は faq.read、作成・編集・公開は faq.write。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/faq/new・/faq/categories・/faq/feedback）を
            動的パス（/faq/:articleId）より先に置く。 */}
        <Route
          path="/faq"
          element={
            <RouteGuard permission="faq.read">
              <Lazy>
                <FaqOverviewPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/faq/new"
          element={
            <RouteGuard permission="faq.write">
              <Lazy>
                <FaqEditorPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/faq/categories"
          element={
            <RouteGuard permission="faq.read">
              <Lazy>
                <FaqCategoriesPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/faq/feedback"
          element={
            <RouteGuard permission="faq.read">
              <Lazy>
                <FaqFeedbackPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/faq/:articleId"
          element={
            <RouteGuard permission="faq.read">
              <Lazy>
                <FaqEditorPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/faq/:articleId/versions"
          element={
            <RouteGuard permission="faq.read">
              <Lazy>
                <FaqVersionsPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* 問い合わせ管理（OPS-3）。
            閲覧は ticket.read、返信・内部メモは ticket.reply、
            担当割当は ticket.assign、priority/spam/close は ticket.manage。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/tickets/macros）を動的パスより先に置く。 */}
        <Route
          path="/tickets"
          element={
            <RouteGuard permission="ticket.read">
              <Lazy>
                <TicketListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/tickets/macros"
          element={
            <RouteGuard permission="ticket.reply">
              <Lazy>
                <TicketMacrosPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/tickets/:ticketId"
          element={
            <RouteGuard permission="ticket.read">
              <Lazy>
                <TicketDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* 障害・メンテナンス（OPS-4）。
            閲覧は incident.read、作成・更新は incident.write。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/incidents/new・/incidents/components）を
            動的パスより先に置く。 */}
        <Route
          path="/incidents"
          element={
            <RouteGuard permission="incident.read">
              <Lazy>
                <IncidentListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/incidents/new"
          element={
            <RouteGuard permission="incident.write">
              <Lazy>
                <IncidentEditorPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/incidents/components"
          element={
            <RouteGuard permission="incident.read">
              <Lazy>
                <IncidentComponentsPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/incidents/:incidentId"
          element={
            <RouteGuard permission="incident.read">
              <Lazy>
                <IncidentDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* 課金・返金（OPS-5）。
            閲覧は billing.read、再同期は billing.reconcile、
            申請は refund.request、承認は refund.approve、
            完了記録は refund.complete。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パスを動的パスより先に置く。
            **plan を直接変更する Route は用意しない。** */}
        <Route
          path="/billing"
          element={
            <RouteGuard permission="billing.read">
              <Lazy>
                <BillingOverviewPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/billing/webhooks"
          element={
            <RouteGuard permission="billing.read">
              <Lazy>
                <BillingWebhooksPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/billing/refunds"
          element={
            <RouteGuard permission="billing.read">
              <Lazy>
                <RefundListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/billing/refunds/:refundId"
          element={
            <RouteGuard permission="billing.read">
              <Lazy>
                <RefundDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/billing/customers/:customerRef"
          element={
            <RouteGuard permission="billing.read">
              <Lazy>
                <BillingCustomerPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* AI Gateway（OPS-6）。
            閲覧は ai.read、Kill Switch / ルーティング変更は ai.route.write、
            Health 実行は ai.health.run、単価更新は ai.cost.write。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/ai/models・/ai/health・/ai/history）を
            動的パス（/ai/features/:featureKey）より先に置く。
            **API Key / Endpoint を扱う Route は用意しない。** */}
        <Route
          path="/ai"
          element={
            <RouteGuard permission="ai.read">
              <Lazy>
                <AiOverviewPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/ai/models"
          element={
            <RouteGuard permission="ai.read">
              <Lazy>
                <AiModelsPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/ai/health"
          element={
            <RouteGuard permission="ai.read">
              <Lazy>
                <AiHealthPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/ai/history"
          element={
            <RouteGuard permission="ai.read">
              <Lazy>
                <AiHistoryPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/ai/features/:featureKey"
          element={
            <RouteGuard permission="ai.read">
              <Lazy>
                <AiFeaturePage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* リリース管理（OPS-7）。
            閲覧は release.read、作成・編集・状態記録は release.write、
            承認は release.approve、更新ポリシーは release.policy.write、
            ストア公開確認は release.store.confirm。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/releases/new・/releases/policies）を
            動的パスより先に置く。
            **App Store Connect / Google Play / Codemagic の API は
            呼ばない。ストアへの提出・公開はこの画面からは行わない。** */}
        <Route
          path="/releases"
          element={
            <RouteGuard permission="release.read">
              <Lazy>
                <ReleaseListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/new"
          element={
            <RouteGuard permission="release.write">
              <Lazy>
                <ReleaseEditorPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/policies"
          element={
            <RouteGuard permission="release.read">
              <Lazy>
                <UpdatePolicyListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/policies/new"
          element={
            <RouteGuard permission="release.policy.write">
              <Lazy>
                <UpdatePolicyEditorPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/policies/:policyId"
          element={
            <RouteGuard permission="release.read">
              <Lazy>
                <UpdatePolicyDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/:releaseId"
          element={
            <RouteGuard permission="release.read">
              <Lazy>
                <ReleaseDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/releases/:releaseId/checklist"
          element={
            <RouteGuard permission="release.read">
              <Lazy>
                <ReleaseChecklistPage />
              </Lazy>
            </RouteGuard>
          }
        />

        {/* 管理者アクセス管理（OPS-8）。
            閲覧は admin.read、変更は admin.manage、
            アクセスレビューは admin.access_review。
            UI Guard は補助で、最終判定は RLS / security definer RPC が行う。
            静的パス（/settings/admins/invitations）を
            動的パス（/settings/admins/:adminId）より先に置く。
            **Browser から Supabase Auth Admin API を呼ばない。
            招待・Auth Ban・MFA Factor 削除は Edge Function だけが行う。
            Permission Matrix は読み取り専用で、編集 Route を持たない。** */}
        <Route
          path="/settings"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <AdminOverviewPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/admins"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <AdminListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/admins/invitations"
          element={
            <RouteGuard permission="admin.manage">
              <Lazy>
                <AdminInvitationsPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/admins/:adminId"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <AdminDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/access-reviews"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <AccessReviewListPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/access-reviews/:reviewId"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <AccessReviewDetailPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/permissions"
          element={
            <RouteGuard permission="admin.read">
              <Lazy>
                <PermissionMatrixPage />
              </Lazy>
            </RouteGuard>
          }
        />
        <Route
          path="/settings/security"
          element={
            <RouteGuard permission="admin.manage">
              <Lazy>
                <SecurityEventsPage />
              </Lazy>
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
