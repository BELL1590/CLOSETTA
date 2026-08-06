/// CLOSETTA Ops の Role / Permission 定義。
///
/// ここは `supabase/migrations/0028_ops_admin_rbac_audit.sql` の
/// `admin_permissions` / `admin_role_permissions` と対応する。
/// **UI 側のこの定義は表示の出し分けにしか使わない。**
/// 権限の最終判定は必ず DB 側（has_admin_permission / RLS）で行われる。

export const ADMIN_ROLES = [
  'owner',
  'operations_admin',
  'support',
  'billing',
  'readonly',
] as const;

export type AdminRole = (typeof ADMIN_ROLES)[number];

export const PERMISSION_KEYS = [
  'dashboard.read',
  'audit.read',
  'system.read',
  'faq.read',
  'faq.write',
  'ticket.read',
  'ticket.reply',
  'ticket.assign',
  'ticket.manage',
  'ticket.sensitive.read',
  'ticket.macro.manage',
  'notification.read',
  'notification.preview',
  'notification.send',
  'incident.read',
  'incident.write',
  'billing.read',
  'billing.reconcile',
  'refund.request',
  'refund.approve',
  'refund.complete',
  'ai.read',
  'ai.route.write',
  'ai.health.run',
  'ai.cost.write',
  'release.read',
  'release.write',
  'release.approve',
  'release.policy.write',
  'release.store.confirm',
  'user.sensitive.read',
  'admin.manage',
  'admin.read',
  'admin.access_review',
] as const;

export type PermissionKey = (typeof PERMISSION_KEYS)[number];

/// Supabase の Authenticator Assurance Level。
/// `aal2` = TOTP MFA を通したセッション。
export type Aal = 'aal1' | 'aal2' | 'unknown';

export type AdminContext = {
  userId: string;
  displayName: string | null;
  role: AdminRole;
  isActive: boolean;
  aal: Aal;
  /// AAL2 未達。true の間 permissions は必ず空配列。
  mfaRequired: boolean;
  permissions: PermissionKey[];
  serverTime: string;
};

/// 管理者コンテキスト取得の結果。
/// `forbidden` は「管理者でない」と「無効化済み」を区別しない（DB 側も同じ）。
export type AdminContextResult =
  | { status: 'ok'; context: AdminContext }
  | { status: 'unauthenticated' }
  | { status: 'forbidden' }
  | { status: 'error'; code: string };

export function roleLabel(role: AdminRole): string {
  switch (role) {
    case 'owner':
      return 'オーナー';
    case 'operations_admin':
      return '運用管理者';
    case 'support':
      return 'サポート';
    case 'billing':
      return '課金担当';
    case 'readonly':
      return '閲覧のみ';
  }
}
