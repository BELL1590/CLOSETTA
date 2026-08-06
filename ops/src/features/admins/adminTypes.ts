/// 管理者アクセス管理の型・表示ラベル（Phase OPS-8）。
///
/// **Browser から Supabase Auth Admin API を呼ばない。**
/// 招待 / Auth Ban / MFA Factor 削除は service_role を持つ
/// Edge Function だけが行う。
///
/// ここに **service_role / Full Email / Invite Token / JWT /
/// MFA Secret / Factor ID** は一切登場しない。

import type { AdminRole } from '../../types/admin';

// ------------------------------------------------------------
// 固定 Role（増やさない）
// ------------------------------------------------------------
export const FIXED_ADMIN_ROLES = [
  'owner',
  'operations_admin',
  'support',
  'billing',
  'readonly',
] as const;

/// 招待で選べる Role。**owner は含めない。**
/// Owner は通常 Role で招待したあと、二者承認で昇格する。
export const INVITABLE_ROLES = [
  'operations_admin',
  'support',
  'billing',
  'readonly',
] as const;
export type InvitableRole = (typeof INVITABLE_ROLES)[number];

export function isInvitableRole(value: string): value is InvitableRole {
  return (INVITABLE_ROLES as readonly string[]).includes(value);
}

// ------------------------------------------------------------
// 招待
// ------------------------------------------------------------
export const INVITATION_STATUSES = [
  'draft',
  'sending',
  'invited',
  'accepted',
  'expired',
  'cancelled',
  'failed',
] as const;
export type InvitationStatus = (typeof INVITATION_STATUSES)[number];

export const INVITATION_STATUS_LABELS: Record<InvitationStatus, string> = {
  draft: '下書き',
  sending: '送信中',
  invited: '招待済み',
  accepted: '受諾済み',
  expired: '期限切れ',
  cancelled: '取消',
  failed: '失敗',
};

export function invitationStatusLabel(value: string): string {
  return (INVITATION_STATUSES as readonly string[]).includes(value)
    ? INVITATION_STATUS_LABELS[value as InvitationStatus]
    : value;
}

/// 再送できる状態。**accepted は再送しない。**
export function canResendInvitation(status: string): boolean {
  return status === 'invited' || status === 'failed' || status === 'expired';
}

/// 取消できる状態。**accepted は取消できない。**
export function canCancelInvitation(status: string): boolean {
  return status !== 'accepted' && status !== 'cancelled';
}

export const INVITE_MAX_SEND_COUNT = 5;
export const INVITE_RESEND_INTERVAL_MINUTES = 15;

// ------------------------------------------------------------
// 無効化の理由
// ------------------------------------------------------------
export const DISABLE_REASONS = [
  'employment_ended',
  'role_changed',
  'security_incident',
  'account_compromise',
  'mfa_lost',
  'inactive_account',
  'access_review',
  'manual_emergency',
] as const;
export type DisableReason = (typeof DISABLE_REASONS)[number];

export const DISABLE_REASON_LABELS: Record<DisableReason, string> = {
  employment_ended: '退職・契約終了',
  role_changed: '担当変更',
  security_incident: 'セキュリティインシデント',
  account_compromise: 'アカウント侵害の疑い',
  mfa_lost: 'MFA を紛失',
  inactive_account: '長期未使用',
  access_review: 'アクセスレビューの結果',
  manual_emergency: '緊急手動対応',
};

export function disableReasonLabel(value: string | null): string {
  if (value === null || value === '') return '-';
  return (DISABLE_REASONS as readonly string[]).includes(value)
    ? DISABLE_REASON_LABELS[value as DisableReason]
    : value;
}

/// MFA 復旧で選べる理由（絞り込む）。
export const MFA_RESET_REASONS = [
  'mfa_lost',
  'account_compromise',
  'security_incident',
  'manual_emergency',
] as const;
export type MfaResetReason = (typeof MFA_RESET_REASONS)[number];

// ------------------------------------------------------------
// 二者承認の Change Request
// ------------------------------------------------------------
export const CHANGE_TYPES = [
  'promote_to_owner',
  'demote_owner',
  'reactivate_admin',
  'mfa_factor_reset',
  'rollout_owner_recovery',
] as const;
export type ChangeType = (typeof CHANGE_TYPES)[number];

export const CHANGE_TYPE_LABELS: Record<ChangeType, string> = {
  promote_to_owner: 'オーナーへ昇格',
  demote_owner: 'オーナーから降格',
  reactivate_admin: '再有効化',
  mfa_factor_reset: 'MFA 復旧',
  rollout_owner_recovery: 'オーナー復旧',
};

export function changeTypeLabel(value: string): string {
  return (CHANGE_TYPES as readonly string[]).includes(value)
    ? CHANGE_TYPE_LABELS[value as ChangeType]
    : value;
}

export const CHANGE_REQUEST_STATUSES = [
  'pending',
  'approved',
  'rejected',
  'expired',
  'cancelled',
  'executed',
  'failed',
] as const;
export type ChangeRequestStatus = (typeof CHANGE_REQUEST_STATUSES)[number];

export const CHANGE_REQUEST_STATUS_LABELS: Record<
  ChangeRequestStatus,
  string
> = {
  pending: '承認待ち',
  approved: '承認済み',
  rejected: '却下',
  expired: '期限切れ',
  cancelled: '取消',
  executed: '実行済み',
  failed: '失敗',
};

export function changeRequestStatusLabel(value: string): string {
  return (CHANGE_REQUEST_STATUSES as readonly string[]).includes(value)
    ? CHANGE_REQUEST_STATUS_LABELS[value as ChangeRequestStatus]
    : value;
}

/// **二者承認が必要な変更**（指示書 §5 / §8 / §9 / §10）。
export function requiresTwoPersonApproval(
  currentRole: string,
  nextRole: string,
): boolean {
  return nextRole === 'owner' || currentRole === 'owner';
}

// ------------------------------------------------------------
// Auth Ban の状態
// ------------------------------------------------------------
export const AUTH_BAN_STATES = [
  'none',
  'banned',
  'ban_failed',
  'unban_failed',
] as const;
export type AuthBanState = (typeof AUTH_BAN_STATES)[number];

export const AUTH_BAN_STATE_LABELS: Record<AuthBanState, string> = {
  none: 'ログイン可',
  banned: 'ログイン禁止',
  ban_failed: 'ログイン禁止に失敗',
  unban_failed: 'ログイン禁止の解除に失敗',
};

export function authBanStateLabel(value: string | null): string {
  if (value === null) return '-';
  return (AUTH_BAN_STATES as readonly string[]).includes(value)
    ? AUTH_BAN_STATE_LABELS[value as AuthBanState]
    : value;
}

// ------------------------------------------------------------
// Security Event
// ------------------------------------------------------------
export const SECURITY_EVENT_LABELS: Record<string, string> = {
  invite_sent: '招待を送信',
  invite_resent: '招待を再送',
  invite_cancelled: '招待を取消',
  invite_failed: '招待に失敗',
  role_changed: 'Role を変更',
  owner_promoted: 'オーナーへ昇格',
  owner_demoted: 'オーナーから降格',
  admin_disabled: '管理者を無効化',
  admin_reactivated: '管理者を再有効化',
  auth_ban_succeeded: 'ログイン禁止に成功',
  auth_ban_failed: 'ログイン禁止に失敗',
  auth_unban_succeeded: 'ログイン禁止を解除',
  auth_unban_failed: 'ログイン禁止の解除に失敗',
  mfa_reset_requested: 'MFA 復旧を申請',
  mfa_factor_deleted: 'MFA を削除',
  mfa_reset_failed: 'MFA 復旧に失敗',
  access_review_completed: 'アクセスレビューを完了',
};

export function securityEventLabel(value: string): string {
  return SECURITY_EVENT_LABELS[value] ?? value;
}

// ------------------------------------------------------------
// アクセスレビュー
// ------------------------------------------------------------
export const REVIEW_STATUSES = [
  'draft',
  'in_progress',
  'pending_approval',
  'completed',
  'cancelled',
  'overdue',
] as const;
export type ReviewStatus = (typeof REVIEW_STATUSES)[number];

export const REVIEW_STATUS_LABELS: Record<ReviewStatus, string> = {
  draft: '下書き',
  in_progress: '確認中',
  pending_approval: '承認待ち',
  completed: '完了',
  cancelled: '取消',
  overdue: '期限超過',
};

export function reviewStatusLabel(value: string): string {
  return (REVIEW_STATUSES as readonly string[]).includes(value)
    ? REVIEW_STATUS_LABELS[value as ReviewStatus]
    : value;
}

export const REVIEW_DECISIONS = [
  'retain',
  'change_role',
  'disable',
  'needs_followup',
] as const;
export type ReviewDecision = (typeof REVIEW_DECISIONS)[number];

export const REVIEW_DECISION_LABELS: Record<ReviewDecision, string> = {
  retain: '現状維持',
  change_role: 'Role を変更',
  disable: '無効化',
  needs_followup: '要フォロー',
};

export function reviewDecisionLabel(value: string | null): string {
  if (value === null) return '未判断';
  return (REVIEW_DECISIONS as readonly string[]).includes(value)
    ? REVIEW_DECISION_LABELS[value as ReviewDecision]
    : value;
}

/// 四半期の形式（例: 2026-Q3）。
export function isValidReviewPeriod(value: string): boolean {
  return /^\d{4}-Q[1-4]$/.test(value.trim());
}

// ------------------------------------------------------------
// 確認入力（誤操作防止）
// ------------------------------------------------------------
export const CONFIRM_DISABLE = '無効化';
export const CONFIRM_REACTIVATE = '再有効化';
export const CONFIRM_MFA_RESET = 'MFA復旧';
export const CONFIRM_CANCEL_INVITE = '招待取消';
export const CONFIRM_PROMOTE_OWNER = 'オーナー昇格';

// ------------------------------------------------------------
// 固定の注意書き
// ------------------------------------------------------------
/// **管理者無効化 ≠ CLOSETTA アカウント削除。**
export const DISABLE_NOT_DELETE_NOTICE =
  '管理者の無効化は CLOSETTA アカウントの削除ではありません。'
  + '対象の方が一般利用者としてアプリを使っている場合、そのデータは'
  + 'そのまま残ります。アカウント削除は利用者本人の操作です。';

/// **即時遮断は DB 側の is_active が正本。**
export const IMMEDIATE_BLOCK_NOTICE =
  '無効化はまず管理台帳（is_active）へ確定します。'
  + '発行済みのアクセストークンが残っていても、管理操作はサーバー側の'
  + '権限判定で直ちに拒否されます。'
  + 'そのあとにログイン禁止（Auth Ban）を実行します。';

/// **Auth Ban 失敗でも Active へ戻さない。**
export const BAN_FAILURE_NOTICE =
  'ログイン禁止に失敗しても、管理権限は無効のままです。'
  + '有効へ戻すことはありません。時間をおいて再試行してください。';

/// 二者承認。
export const TWO_PERSON_APPROVAL_NOTICE =
  'オーナーへの昇格・オーナーからの降格・再有効化・MFA 復旧は、'
  + '**申請者とは別の管理者**による承認が必要です。'
  + '自分が申請したものを自分で承認することはできません。';

/// 最終 Owner 保護。
export const LAST_OWNER_NOTICE =
  '有効なオーナーが 1 名のときは、そのオーナーを無効化・降格できません。'
  + '先に別のオーナーを用意してください。'
  + '初回のオーナー 2 人目は外部の Runbook で用意します。';

/// **Browser から Auth Admin API を呼ばない。**
export const SERVER_ONLY_NOTICE =
  '招待・ログイン禁止・MFA の削除は、サーバー側の専用処理だけが実行します。'
  + 'この画面から Supabase の認証管理 API を直接呼ぶことはありません。';

/// **Permission Matrix は読み取り専用。**
export const PERMISSION_MATRIX_READONLY_NOTICE =
  'Role と権限の対応は読み取り専用です。'
  + 'この画面から権限の割り当てを変更することはできません。'
  + '変更が必要な場合は migration で行います。';

/// **表示しないもの。**
export const NO_SECRET_NOTICE =
  'メールアドレス全文・パスワード・MFA の秘密鍵・Factor ID・'
  + 'アクセストークン・IP アドレス・User Agent は保存も表示もしません。';

/// 「オンライン中」と断定しない。
export const LAST_SEEN_NOTICE =
  '「最終利用」は最後に Ops を開いた時刻の目安です。'
  + '現在オンラインであることを示すものではありません。';

/// MFA 復旧の流れ。
export const MFA_RECOVERY_FLOW_NOTICE =
  'MFA 復旧は、対象を無効化 → MFA を削除 → 対象者が再登録 → '
  + '別のオーナーが再有効化、の順に進みます。'
  + 'MFA を削除しただけでは管理機能を使えるようになりません。';

/// 取得に失敗したときの表示。**0 を出さない。**
export const ADMIN_METRIC_UNAVAILABLE = '取得できませんでした';

// ------------------------------------------------------------
// 表示ヘルパー
// ------------------------------------------------------------
/// 数値。null / undefined は 0 ではなく「-」。
/// 権限が無くて取得できない値も null で返るため、0 と混同させない。
export function metricText(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) {
    return '-';
  }
  return value.toLocaleString('ja-JP');
}

export function formatDateTime(value: string | null | undefined): string {
  if (!value) return '-';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '-';
  return date.toLocaleString('ja-JP', { timeZone: 'Asia/Tokyo' });
}

/// 90 日以上使われていないか（アクセスレビューの目安）。
export function isStaleAdmin(lastSeenAt: string | null): boolean {
  if (lastSeenAt === null) return true;
  const date = new Date(lastSeenAt);
  if (Number.isNaN(date.getTime())) return true;
  return Date.now() - date.getTime() > 90 * 24 * 60 * 60 * 1000;
}

/// 表示用の管理者識別子。**Auth User ID 全文は出さない。**
export function shortAdminId(adminUserId: string): string {
  return adminUserId.slice(0, 8);
}

/// Masked Email をそのまま出してよいか（`*` を含むもののみ）。
/// **Full Email が混ざっていたら表示しない。**
export function safeMaskedEmail(value: string | null): string {
  if (value === null || value === '') return '-';
  return value.includes('*') ? value : '-';
}

/// メール形式の一次検証（送信は Edge Function 側で正規化する）。
export function isValidEmail(value: string): boolean {
  const trimmed = value.trim();
  return /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(trimmed) && trimmed.length <= 254;
}

/// 表示名の検証（**メールアドレスを入れさせない**）。
export function isValidDisplayName(value: string): boolean {
  const trimmed = value.trim();
  return trimmed.length >= 1 && trimmed.length <= 40 && !trimmed.includes('@');
}

export function roleLabelOf(role: AdminRole | string): string {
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
    default:
      return role;
  }
}
