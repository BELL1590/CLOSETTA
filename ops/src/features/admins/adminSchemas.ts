import { z } from 'zod';

import {
  AUTH_BAN_STATES,
  CHANGE_REQUEST_STATUSES,
  CHANGE_TYPES,
  INVITATION_STATUSES,
  REVIEW_DECISIONS,
  REVIEW_STATUSES,
} from './adminTypes';
import { ADMIN_ROLES } from '../../types/admin';

/// 管理者アクセス管理のサーバー応答スキーマ（Phase OPS-8）。
///
/// **Full Email / Auth User ID 全文 / Factor ID / MFA Secret /
/// JWT / IP / User Agent / Password は、そもそもサーバーが返さない。**
/// スキーマにも持たせない。
/// メールは Masked のみ（`a***@e***.com`）。

// ------------------------------------------------------------
// Overview
// ------------------------------------------------------------
export const adminOverviewSchema = z.object({
  activeAdminCount: z.number().nullable().catch(null),
  disabledAdminCount: z.number().nullable().catch(null),
  activeOwnerCount: z.number().nullable().catch(null),
  roleCounts: z.record(z.string(), z.number()).catch({}),
  mfaUnverifiedCount: z.number().nullable().catch(null),
  staleAdminCount: z.number().nullable().catch(null),
  /// admin.manage が無いと null。**0 と混同させない。**
  pendingInvitationCount: z.number().nullable().catch(null),
  authBanFailedCount: z.number().nullable().catch(null),
  pendingChangeRequestCount: z.number().nullable().catch(null),
  openAccessReview: z
    .object({
      publicId: z.string(),
      reviewPeriod: z.string(),
      status: z.string(),
      dueAt: z.string().nullable().catch(null),
      isOverdue: z.boolean().catch(false),
    })
    .nullable()
    .catch(null),
  generatedAt: z.string(),
});

export type AdminOverview = z.infer<typeof adminOverviewSchema>;

// ------------------------------------------------------------
// 管理者一覧・詳細
// ------------------------------------------------------------
export const adminRowSchema = z.object({
  adminUserId: z.string(),
  displayName: z.string().nullable().catch(null),
  role: z.enum(ADMIN_ROLES).catch('readonly'),
  isActive: z.boolean().catch(false),
  mfaVerified: z.boolean().catch(false),
  version: z.number().catch(1),
  /// **Masked Email のみ**（Full Email は保持していない）。
  maskedEmail: z.string().nullable().catch(null),
  lastOpsSeenAt: z.string().nullable().catch(null),
  lastAal2SeenAt: z.string().nullable().catch(null),
  lastReviewedAt: z.string().nullable().catch(null),
  lastRouteCategory: z.string().nullable().catch(null),
  disabledReasonCode: z.string().nullable().catch(null),
  /// admin.manage が無いと null。
  authBanState: z.enum(AUTH_BAN_STATES).nullable().catch(null),
  pendingChangeCount: z.number().nullable().catch(null),
  isSelf: z.boolean().catch(false),
});

export type AdminRow = z.infer<typeof adminRowSchema>;

export const changeRequestSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  changeType: z.enum(CHANGE_TYPES).catch('reactivate_admin'),
  status: z.enum(CHANGE_REQUEST_STATUSES).catch('pending'),
  reasonCode: z.string().nullable().catch(null),
  reasonNote: z.string().nullable().catch(null),
  /// 自己承認の抑止に使う。**管理者 ID そのものは返らない。**
  isOwnRequest: z.boolean().catch(false),
  version: z.number().catch(1),
  requestedAt: z.string().nullable().catch(null),
  reviewedAt: z.string().nullable().catch(null),
  expiresAt: z.string().nullable().catch(null),
});

export type ChangeRequest = z.infer<typeof changeRequestSchema>;

/// Security Event。**Factor ID / Token / Full Email は含まれない。**
export const securityEventSchema = z.object({
  eventType: z.string(),
  resultStatus: z.string(),
  reasonCode: z.string().nullable().catch(null),
  safeMetadata: z.record(z.string(), z.unknown()).nullable().catch(null),
  targetDisplayName: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
});

export type SecurityEvent = z.infer<typeof securityEventSchema>;

export const adminDetailSchema = z.object({
  adminUserId: z.string(),
  displayName: z.string().nullable().catch(null),
  role: z.enum(ADMIN_ROLES).catch('readonly'),
  isActive: z.boolean().catch(false),
  mfaVerified: z.boolean().catch(false),
  version: z.number().catch(1),
  maskedEmail: z.string().nullable().catch(null),
  lastOpsSeenAt: z.string().nullable().catch(null),
  lastAal2SeenAt: z.string().nullable().catch(null),
  lastReviewedAt: z.string().nullable().catch(null),
  lastRouteCategory: z.string().nullable().catch(null),
  roleChangedAt: z.string().nullable().catch(null),
  disabledAt: z.string().nullable().catch(null),
  disabledReasonCode: z.string().nullable().catch(null),
  reactivatedAt: z.string().nullable().catch(null),
  authBanState: z.enum(AUTH_BAN_STATES).nullable().catch(null),
  isSelf: z.boolean().catch(false),
  /// **最終 Active Owner は無効化・降格できない。**
  isLastActiveOwner: z.boolean().catch(false),
  changeRequests: z.array(changeRequestSchema).catch([]),
  securityEvents: z.array(securityEventSchema).catch([]),
});

export type AdminDetail = z.infer<typeof adminDetailSchema>;

// ------------------------------------------------------------
// 招待
// ------------------------------------------------------------
export const invitationRowSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  /// **Masked Email のみ。**
  maskedEmail: z.string(),
  requestedRole: z.string(),
  displayName: z.string().nullable().catch(null),
  status: z.enum(INVITATION_STATUSES).catch('draft'),
  sendCount: z.number().catch(0),
  version: z.number().catch(1),
  failureCode: z.string().nullable().catch(null),
  lastSentAt: z.string().nullable().catch(null),
  expiresAt: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
  canResendNow: z.boolean().catch(false),
});

export type InvitationRow = z.infer<typeof invitationRowSchema>;

/// 招待 Edge Function の応答。
/// **Full Email / Invite URL / Token / Auth User Object は返らない。**
export const inviteResultSchema = z.object({
  success: z.boolean().catch(false),
  publicId: z.string(),
  maskedEmail: z.string().nullable().catch(null),
  requestedRole: z.string().nullable().catch(null),
});

export type InviteResult = z.infer<typeof inviteResultSchema>;

// ------------------------------------------------------------
// Role 変更
// ------------------------------------------------------------
export const roleChangePreviewSchema = z.object({
  adminUserId: z.string(),
  displayName: z.string().nullable().catch(null),
  currentRole: z.string(),
  nextRole: z.string(),
  version: z.number().catch(1),
  requiresTwoPersonApproval: z.boolean().catch(false),
  issues: z.array(z.string()).catch([]),
  canProceed: z.boolean().catch(false),
});

export type RoleChangePreview = z.infer<typeof roleChangePreviewSchema>;

// ------------------------------------------------------------
// Permission Matrix（読み取り専用）
// ------------------------------------------------------------
export const permissionMatrixSchema = z.object({
  permissions: z
    .array(
      z.object({
        permissionKey: z.string(),
        description: z.string(),
      }),
    )
    .catch([]),
  roles: z.record(z.string(), z.array(z.string())).catch({}),
  /// **常に true。** ブラウザから編集する API は用意しない。
  readOnly: z.boolean().catch(true),
});

export type PermissionMatrix = z.infer<typeof permissionMatrixSchema>;

// ------------------------------------------------------------
// アクセスレビュー
// ------------------------------------------------------------
export const accessReviewRowSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  reviewPeriod: z.string(),
  status: z.enum(REVIEW_STATUSES).catch('draft'),
  version: z.number().catch(1),
  dueAt: z.string().nullable().catch(null),
  isOverdue: z.boolean().catch(false),
  itemCount: z.number().catch(0),
  decidedCount: z.number().catch(0),
  /// **作成者は最終承認できない。**
  isOwnReview: z.boolean().catch(false),
});

export type AccessReviewRow = z.infer<typeof accessReviewRowSchema>;

export const accessReviewItemSchema = z.object({
  id: z.string(),
  adminUserId: z.string(),
  displayName: z.string().nullable().catch(null),
  roleSnapshot: z.string(),
  activeSnapshot: z.boolean().catch(true),
  lastSeenSnapshot: z.string().nullable().catch(null),
  decision: z.enum(REVIEW_DECISIONS).nullable().catch(null),
  proposedRole: z.string().nullable().catch(null),
  reasonCode: z.string().nullable().catch(null),
  note: z.string().nullable().catch(null),
  reviewedAt: z.string().nullable().catch(null),
});

export type AccessReviewItem = z.infer<typeof accessReviewItemSchema>;

export const accessReviewDetailSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  reviewPeriod: z.string(),
  status: z.enum(REVIEW_STATUSES).catch('draft'),
  version: z.number().catch(1),
  dueAt: z.string().nullable().catch(null),
  isOverdue: z.boolean().catch(false),
  submittedAt: z.string().nullable().catch(null),
  approvedAt: z.string().nullable().catch(null),
  isOwnReview: z.boolean().catch(false),
  items: z.array(accessReviewItemSchema).catch([]),
});

export type AccessReviewDetail = z.infer<typeof accessReviewDetailSchema>;

// ------------------------------------------------------------
// 書き込み結果
// ------------------------------------------------------------
export const adminActionResultSchema = z.object({
  version: z.number().nullable().catch(null),
  role: z.string().nullable().catch(null),
  isActive: z.boolean().nullable().catch(null),
  status: z.string().nullable().catch(null),
});

export type AdminActionResult = z.infer<typeof adminActionResultSchema>;

export const changeRequestCreateSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  version: z.number(),
});

export type ChangeRequestCreate = z.infer<typeof changeRequestCreateSchema>;

/// 無効化 Edge Function の応答。
/// **Auth Ban に失敗しても isActive は false のまま。**
export const disableResultSchema = z.object({
  success: z.boolean().catch(false),
  isActive: z.boolean().catch(false),
  version: z.number().catch(1),
  authBanSucceeded: z.boolean().catch(false),
  warningCode: z.string().nullable().catch(null),
});

export type DisableResult = z.infer<typeof disableResultSchema>;

/// 再有効化 Edge Function の応答。
export const reactivateResultSchema = z.object({
  success: z.boolean().catch(false),
  isActive: z.boolean().catch(false),
  version: z.number().catch(1),
  mfaVerified: z.boolean().catch(false),
  requiresMfaEnrollment: z.boolean().catch(false),
});

export type ReactivateResult = z.infer<typeof reactivateResultSchema>;

/// MFA 復旧 Edge Function の応答。
/// **Factor ID は返らない。件数だけ。**
export const mfaResetResultSchema = z.object({
  success: z.boolean().catch(false),
  deletedFactorCount: z.number().catch(0),
  targetStillDisabled: z.boolean().catch(true),
  requiresReactivationApproval: z.boolean().catch(true),
});

export type MfaResetResult = z.infer<typeof mfaResetResultSchema>;
