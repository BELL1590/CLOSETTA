import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  accessReviewDetailSchema,
  accessReviewRowSchema,
  adminActionResultSchema,
  adminDetailSchema,
  adminOverviewSchema,
  adminRowSchema,
  changeRequestCreateSchema,
  disableResultSchema,
  invitationRowSchema,
  inviteResultSchema,
  mfaResetResultSchema,
  permissionMatrixSchema,
  reactivateResultSchema,
  roleChangePreviewSchema,
  securityEventSchema,
  type AccessReviewDetail,
  type AccessReviewRow,
  type AdminActionResult,
  type AdminDetail,
  type AdminOverview,
  type AdminRow,
  type ChangeRequestCreate,
  type DisableResult,
  type InvitationRow,
  type InviteResult,
  type MfaResetResult,
  type PermissionMatrix,
  type ReactivateResult,
  type RoleChangePreview,
  type SecurityEvent,
} from './adminSchemas';
import type {
  DisableReason,
  InvitableRole,
  MfaResetReason,
  ReviewDecision,
} from './adminTypes';

/// 管理者アクセス管理のサーバー呼び出し（Phase OPS-8）。
///
/// **このファイルから Supabase Auth Admin API を呼ばない。**
/// `supabase.auth.admin.*` は 1 箇所も使わない。
/// 招待 / Auth Ban / MFA Factor 削除は service_role を持つ
/// Edge Function（`functions.invoke`）だけが実行する。
///
/// - `auth.users` / `auth.sessions` / `auth.mfa_factors` を直接読まない
/// - `admin_users` へ直接 INSERT / UPDATE / DELETE しない
/// - **service_role をこのプロジェクトに置かない**
/// - **Full Email / Invite Token / JWT / MFA Secret / Factor ID を
///   送受信しない**

export type AdminErrorCode =
  | 'OPS_ADMIN_FORBIDDEN'
  | 'OPS_ADMIN_NOT_FOUND'
  | 'OPS_ADMIN_INVITE_DUPLICATE'
  | 'OPS_ADMIN_INVITE_RATE_LIMITED'
  | 'OPS_ADMIN_INVITE_FAILED'
  | 'OPS_ADMIN_INVALID_ROLE'
  | 'OPS_ADMIN_SELF_CHANGE_FORBIDDEN'
  | 'OPS_ADMIN_LAST_OWNER_PROTECTED'
  | 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN'
  | 'OPS_ADMIN_VERSION_CONFLICT'
  | 'OPS_ADMIN_AUTH_BAN_FAILED'
  | 'OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED'
  | 'OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED'
  | 'OPS_ADMIN_MFA_FACTOR_NOT_FOUND'
  | 'OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE'
  | 'OPS_ADMIN_UNEXPECTED';

const ADMIN_MESSAGES: Record<AdminErrorCode, string> = {
  OPS_ADMIN_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_ADMIN_NOT_FOUND: '対象が見つかりませんでした。',
  OPS_ADMIN_INVITE_DUPLICATE:
    'このメールアドレスには未完了の招待、または既存の管理者があります。',
  OPS_ADMIN_INVITE_RATE_LIMITED:
    '再送の間隔が短すぎるか、上限に達しています。'
    + '15 分以上あけてから、最大 5 回までお試しください。',
  OPS_ADMIN_INVITE_FAILED:
    '招待を送信できませんでした。時間をおいて再度お試しください。',
  OPS_ADMIN_INVALID_ROLE:
    'この Role では招待できません。オーナーは通常 Role で招待したあと、'
    + '二者承認で昇格してください。',
  OPS_ADMIN_SELF_CHANGE_FORBIDDEN:
    '自分自身の Role 変更・無効化・MFA 復旧はできません。',
  OPS_ADMIN_LAST_OWNER_PROTECTED:
    '有効なオーナーが 1 名のため、無効化・降格できません。'
    + '先に別のオーナーを用意してください。',
  OPS_ADMIN_SELF_APPROVAL_FORBIDDEN:
    '自分が申請したものは承認できません。別の管理者に依頼してください。',
  OPS_ADMIN_VERSION_CONFLICT:
    '他の担当者がこの管理者を更新しました。最新の内容を読み込み直してください。',
  OPS_ADMIN_AUTH_BAN_FAILED:
    'ログイン禁止の設定に失敗しました。管理権限は無効のままです。'
    + '時間をおいて再度お試しください。',
  OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED:
    '再有効化には、申請者とは別の管理者による承認が必要です。',
  OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED:
    'MFA 復旧には、申請者とは別の管理者による承認が必要です。',
  OPS_ADMIN_MFA_FACTOR_NOT_FOUND:
    '削除できる MFA が見つかりませんでした。',
  OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE:
    'すべての項目に判断を記録してから提出してください。',
  OPS_ADMIN_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class AdminError extends Error {
  readonly code: AdminErrorCode;
  constructor(code: AdminErrorCode) {
    super(code);
    this.name = 'AdminError';
    this.code = code;
  }
}

export function adminErrorMessage(code: AdminErrorCode): string {
  return ADMIN_MESSAGES[code];
}

export function toAdminErrorCode(error: unknown): AdminErrorCode {
  if (error instanceof AdminError) return error.code;
  if (error === null || typeof error !== 'object') {
    return 'OPS_ADMIN_UNEXPECTED';
  }

  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('OPS_ADMIN_VERSION_CONFLICT')) {
    return 'OPS_ADMIN_VERSION_CONFLICT';
  }
  if (message.includes('OPS_ADMIN_SELF_APPROVAL_FORBIDDEN')) {
    return 'OPS_ADMIN_SELF_APPROVAL_FORBIDDEN';
  }
  if (message.includes('OPS_ADMIN_SELF_CHANGE_FORBIDDEN')) {
    return 'OPS_ADMIN_SELF_CHANGE_FORBIDDEN';
  }
  if (message.includes('OPS_ADMIN_LAST_OWNER_PROTECTED')) {
    return 'OPS_ADMIN_LAST_OWNER_PROTECTED';
  }
  if (message.includes('OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED')) {
    return 'OPS_ADMIN_REACTIVATION_APPROVAL_REQUIRED';
  }
  if (message.includes('OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED')) {
    return 'OPS_ADMIN_MFA_RESET_APPROVAL_REQUIRED';
  }
  if (message.includes('OPS_ADMIN_MFA_FACTOR_NOT_FOUND')) {
    return 'OPS_ADMIN_MFA_FACTOR_NOT_FOUND';
  }
  if (message.includes('OPS_ADMIN_AUTH_BAN_FAILED')) {
    return 'OPS_ADMIN_AUTH_BAN_FAILED';
  }
  if (
    code === '23505' || message.includes('OPS_ADMIN_INVITE_DUPLICATE')
  ) {
    return 'OPS_ADMIN_INVITE_DUPLICATE';
  }
  if (message.includes('OPS_ADMIN_INVITE_RATE_LIMITED') || status === 429) {
    return 'OPS_ADMIN_INVITE_RATE_LIMITED';
  }
  if (message.includes('OPS_ADMIN_INVITE_FAILED')) {
    return 'OPS_ADMIN_INVITE_FAILED';
  }
  if (message.includes('OPS_ADMIN_INVALID_ROLE')) {
    return 'OPS_ADMIN_INVALID_ROLE';
  }
  if (message.includes('OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE')) {
    return 'OPS_ADMIN_ACCESS_REVIEW_INCOMPLETE';
  }
  if (
    code === '42501' || status === 401 || status === 403 ||
    message.includes('OPS_ADMIN_FORBIDDEN')
  ) {
    return 'OPS_ADMIN_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') {
    return 'OPS_ADMIN_NOT_FOUND';
  }
  return 'OPS_ADMIN_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return supabase;
}

/// Edge Function のエラーから **短いコードだけ**を取り出す。
/// Provider 応答全文は UI へ渡さない。
async function edgeErrorCode(error: unknown): Promise<AdminErrorCode> {
  let payload: unknown = null;
  const context = (error as { context?: unknown }).context;
  if (context instanceof Response) {
    try {
      payload = await context.clone().json();
    } catch {
      payload = null;
    }
  }
  const parsed = z.object({ code: z.string() }).safeParse(payload);
  if (parsed.success) return toAdminErrorCode({ message: parsed.data.code });
  return toAdminErrorCode(error);
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchAdminOverview(): Promise<AdminOverview> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_admin_overview');
  if (error) throw new AdminError(toAdminErrorCode(error));
  // 権限が無いと null。**0 を表示しない**ため明示的に弾く。
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = adminOverviewSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

export async function fetchAdmins(): Promise<AdminRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_admins');
  if (error) throw new AdminError(toAdminErrorCode(error));
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = z.array(adminRowSchema).safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

export async function fetchAdmin(adminUserId: string): Promise<AdminDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_admin', {
    p_admin_user_id: adminUserId,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminDetailSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_NOT_FOUND');
  return parsed.data;
}

export async function fetchInvitations(
  status?: string,
): Promise<InvitationRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_admin_invitations', {
    p_status: status ?? null,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = z.array(invitationRowSchema).safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// **読み取り専用。** 権限割当を変更する API は用意しない。
export async function fetchPermissionMatrix(): Promise<PermissionMatrix> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_permission_matrix');
  if (error) throw new AdminError(toAdminErrorCode(error));
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = permissionMatrixSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

export async function fetchSecurityEvents(
  limit = 50,
): Promise<SecurityEvent[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_admin_security_events', {
    p_limit: limit,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = z.array(securityEventSchema).safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 招待（すべて Edge Function 経由）
// ------------------------------------------------------------

/// **Browser から Auth Admin API を呼ばない。**
/// Full Email は Edge Function へ渡すだけで、DB には Hash と Masked のみ。
export async function inviteAdmin(params: {
  email: string;
  displayName: string;
  role: InvitableRole;
}): Promise<InviteResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke('invite-ops-admin', {
    body: {
      email: params.email,
      displayName: params.displayName,
      role: params.role,
      idempotencyKey: crypto.randomUUID(),
    },
  });
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = inviteResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_INVITE_FAILED');
  return parsed.data;
}

export async function resendInvitation(
  invitationId: string,
): Promise<InviteResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'resend-ops-admin-invite',
    { body: { invitationId } },
  );
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = inviteResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_INVITE_FAILED');
  return parsed.data;
}

/// 取消。**Auth User は削除しない。**
export async function cancelInvitation(params: {
  invitationId: string;
  expectedVersion: number;
  confirmText: string;
}): Promise<{ authBanSucceeded: boolean }> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'cancel-ops-admin-invite',
    {
      body: {
        invitationId: params.invitationId,
        expectedVersion: params.expectedVersion,
        confirmText: params.confirmText,
      },
    },
  );
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = z
    .object({ authBanSucceeded: z.boolean().catch(false) })
    .safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// Role 変更
// ------------------------------------------------------------

export async function previewRoleChange(params: {
  adminUserId: string;
  nextRole: string;
}): Promise<RoleChangePreview> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('preview_ops_admin_role_change', {
    p_admin_user_id: params.adminUserId,
    p_next_role: params.nextRole,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = roleChangePreviewSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// 通常 Role 間の変更（**owner が絡む変更はこの経路を通らない**）。
export async function executeRoleChange(params: {
  adminUserId: string;
  nextRole: string;
  reasonCode: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('execute_ops_admin_role_change', {
    p_admin_user_id: params.adminUserId,
    p_next_role: params.nextRole,
    p_reason_code: params.reasonCode,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 二者承認の Change Request
// ------------------------------------------------------------

/// **対象本人は申請できない**（DB が拒否する）。
export async function requestAdminChange(params: {
  adminUserId: string;
  changeType: string;
  reasonCode: string;
  reasonNote: string | null;
  afterSnapshot: Record<string, unknown> | null;
}): Promise<ChangeRequestCreate> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('request_ops_admin_change', {
    p_admin_user_id: params.adminUserId,
    p_change_type: params.changeType,
    p_reason_code: params.reasonCode,
    p_reason_note: params.reasonNote,
    p_after_snapshot: params.afterSnapshot,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = changeRequestCreateSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// 承認。**申請者本人・対象本人は承認できない**（DB が拒否する）。
export async function approveAdminChange(params: {
  changeRequestId: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('approve_ops_admin_change', {
    p_change_request_id: params.changeRequestId,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

export async function rejectAdminChange(params: {
  changeRequestId: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('reject_ops_admin_change', {
    p_change_request_id: params.changeRequestId,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// 承認済みの owner 昇格 / 降格を実行する。
export async function executeOwnerChange(params: {
  changeRequestId: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(
    'execute_ops_admin_owner_change',
    {
      p_change_request_id: params.changeRequestId,
      p_expected_version: params.expectedVersion,
    },
  );
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 緊急無効化 / 再有効化（すべて Edge Function 経由）
// ------------------------------------------------------------

/// **DB の無効化を先に確定し、そのあとに Auth Ban を実行する。**
/// Auth Ban が失敗しても `isActive` は false のまま。
export async function disableAdmin(params: {
  adminUserId: string;
  reasonCode: DisableReason;
  expectedVersion: number;
  confirmText: string;
}): Promise<DisableResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke('disable-ops-admin', {
    body: {
      adminUserId: params.adminUserId,
      reasonCode: params.reasonCode,
      expectedVersion: params.expectedVersion,
      confirmText: params.confirmText,
    },
  });
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = disableResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// **二者承認済みの Change Request が必要。**
/// Auth Unban に失敗したら Active にしない。
export async function reactivateAdmin(params: {
  changeRequestId: string;
  adminUserId: string;
  expectedVersion: number;
  confirmText: string;
}): Promise<ReactivateResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'reactivate-ops-admin',
    {
      body: {
        changeRequestId: params.changeRequestId,
        adminUserId: params.adminUserId,
        expectedVersion: params.expectedVersion,
        confirmText: params.confirmText,
      },
    },
  );
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = reactivateResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// MFA 復旧（すべて Edge Function 経由）
// ------------------------------------------------------------

/// 申請。**この時点では Factor を削除しない。**
export async function requestMfaReset(params: {
  adminUserId: string;
  reasonCode: MfaResetReason;
  reasonNote: string | null;
  confirmText: string;
}): Promise<ChangeRequestCreate> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'request-ops-admin-mfa-reset',
    {
      body: {
        adminUserId: params.adminUserId,
        reasonCode: params.reasonCode,
        reasonNote: params.reasonNote,
        confirmText: params.confirmText,
      },
    },
  );
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = z
    .object({
      changeRequestId: z.string(),
      publicId: z.string(),
      version: z.number().catch(1),
    })
    .safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return {
    id: parsed.data.changeRequestId,
    publicId: parsed.data.publicId,
    version: parsed.data.version,
  };
}

/// 実行。**二者承認済みのときだけ。Factor ID は返らない。**
export async function executeMfaReset(params: {
  changeRequestId: string;
  confirmText: string;
}): Promise<MfaResetResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'execute-ops-admin-mfa-reset',
    {
      body: {
        changeRequestId: params.changeRequestId,
        confirmText: params.confirmText,
      },
    },
  );
  if (error) throw new AdminError(await edgeErrorCode(error));
  const parsed = mfaResetResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// アクセスレビュー
// ------------------------------------------------------------

export async function fetchAccessReviews(): Promise<AccessReviewRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_access_reviews');
  if (error) throw new AdminError(toAdminErrorCode(error));
  if (data === null) throw new AdminError('OPS_ADMIN_FORBIDDEN');
  const parsed = z.array(accessReviewRowSchema).safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

export async function fetchAccessReview(
  reviewId: string,
): Promise<AccessReviewDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_access_review', {
    p_review_id: reviewId,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = accessReviewDetailSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_NOT_FOUND');
  return parsed.data;
}

export async function createAccessReview(params: {
  reviewPeriod: string;
  dueAt: string;
}): Promise<ChangeRequestCreate> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('create_ops_access_review', {
    p_review_period: params.reviewPeriod,
    p_due_at: params.dueAt,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = changeRequestCreateSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// **判断を記録するだけ。ここで Role は変更しない。**
export async function setAccessReviewItem(params: {
  itemId: string;
  decision: ReviewDecision;
  proposedRole: string | null;
  reasonCode: string | null;
  note: string | null;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('set_ops_access_review_item', {
    p_item_id: params.itemId,
    p_decision: params.decision,
    p_proposed_role: params.proposedRole,
    p_reason_code: params.reasonCode,
    p_note: params.note,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
}

export async function submitAccessReview(params: {
  reviewId: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('submit_ops_access_review', {
    p_review_id: params.reviewId,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

/// 承認して完了にする。**作成者は最終承認できない。**
export async function approveAccessReview(params: {
  reviewId: string;
  expectedVersion: number;
}): Promise<AdminActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('approve_ops_access_review', {
    p_review_id: params.reviewId,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AdminError(toAdminErrorCode(error));
  const parsed = adminActionResultSchema.safeParse(data);
  if (!parsed.success) throw new AdminError('OPS_ADMIN_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 管理者 Activity（安全な Heartbeat）
//
// `recordAdminActivity` は AppLayout から呼ぶため
// `adminActivity.ts` に分離している（メイン Bundle を太らせない）。
// ------------------------------------------------------------
export { recordAdminActivity } from './adminActivity';
