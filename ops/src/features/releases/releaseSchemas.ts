import { z } from 'zod';

import {
  CHECKLIST_EVIDENCE_KINDS,
  CHECKLIST_STATUSES,
  RELEASE_CHANNELS,
  RELEASE_PLATFORMS,
  RELEASE_STATUSES,
  UPDATE_POLICY_MODES,
  UPDATE_POLICY_STATUSES,
} from './releaseTypes';

/// リリース管理のサーバー応答スキーマ（Phase OPS-7）。
///
/// **証明書 / Private Key / Provisioning Profile / Store Credential /
/// API Token / Build Log 全文 / 任意 URL / Store URL は
/// そもそもサーバーが返さない。** スキーマにも持たせない。

export const releaseChecklistStateSchema = z.object({
  total: z.number().catch(0),
  required: z.number().catch(0),
  passed: z.number().catch(0),
  failed: z.number().catch(0),
  waived: z.number().catch(0),
  notApplicable: z.number().catch(0),
  requiredPending: z.number().catch(0),
  requiredFailed: z.number().catch(0),
  requiredWaived: z.number().catch(0),
});

export type ReleaseChecklistState = z.infer<typeof releaseChecklistStateSchema>;

export const releaseRowSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  platform: z.enum(RELEASE_PLATFORMS).catch('android'),
  versionName: z.string(),
  buildNumber: z.number(),
  channel: z.enum(RELEASE_CHANNELS).catch('internal'),
  status: z.enum(RELEASE_STATUSES).catch('draft'),
  releaseTitle: z.string(),
  version: z.number().catch(1),
  storeAvailableAt: z.string().nullable().catch(null),
  updatedAt: z.string().nullable().catch(null),
  checklist: releaseChecklistStateSchema.nullable().catch(null),
});

export type ReleaseRow = z.infer<typeof releaseRowSchema>;

export const releaseApprovalSchema = z.object({
  approvalType: z.string(),
  status: z.string(),
  requestNote: z.string().nullable().catch(null),
  reviewNote: z.string().nullable().catch(null),
  /// 承認ボタンの出し分けに使う。**管理者 ID そのものは返らない。**
  isOwnRequest: z.boolean().catch(false),
  requestedAt: z.string().nullable().catch(null),
  reviewedAt: z.string().nullable().catch(null),
});

export type ReleaseApproval = z.infer<typeof releaseApprovalSchema>;

export const releaseVersionSchema = z.object({
  version: z.number(),
  snapshot: z.record(z.string(), z.unknown()).catch({}),
  changeReason: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
});

export type ReleaseVersion = z.infer<typeof releaseVersionSchema>;

export const releaseDetailSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  platform: z.enum(RELEASE_PLATFORMS).catch('android'),
  versionName: z.string(),
  buildNumber: z.number(),
  channel: z.enum(RELEASE_CHANNELS).catch('internal'),
  status: z.enum(RELEASE_STATUSES).catch('draft'),
  releaseTitle: z.string(),
  internalSummary: z.string().nullable().catch(null),
  publicReleaseNotes: z.string().nullable().catch(null),
  sourceCommitSha: z.string().nullable().catch(null),
  sourceBranch: z.string().nullable().catch(null),
  buildProvider: z.string().nullable().catch(null),
  buildReference: z.string().nullable().catch(null),
  storeSubmissionReferenceMasked: z.string().nullable().catch(null),
  plannedAt: z.string().nullable().catch(null),
  submittedAt: z.string().nullable().catch(null),
  approvedAt: z.string().nullable().catch(null),
  storeAvailableAt: z.string().nullable().catch(null),
  rolloutStartedAt: z.string().nullable().catch(null),
  rolloutCompletedAt: z.string().nullable().catch(null),
  haltedAt: z.string().nullable().catch(null),
  supersededAt: z.string().nullable().catch(null),
  version: z.number().catch(1),
  /// 自己承認の抑止に使う（作成者本人には承認ボタンを出さない）。
  isOwnRelease: z.boolean().catch(false),
  storeConfirmed: z.boolean().catch(false),
  checklist: releaseChecklistStateSchema.nullable().catch(null),
  approvals: z.array(releaseApprovalSchema).catch([]),
  versions: z.array(releaseVersionSchema).catch([]),
});

export type ReleaseDetail = z.infer<typeof releaseDetailSchema>;

export const checklistItemSchema = z.object({
  id: z.string(),
  templateKey: z.string(),
  category: z.string(),
  title: z.string(),
  evidenceKind: z.enum(CHECKLIST_EVIDENCE_KINDS).catch('checkbox'),
  isRequired: z.boolean().catch(true),
  sortOrder: z.number().catch(0),
  status: z.enum(CHECKLIST_STATUSES).catch('pending'),
  evidenceNote: z.string().nullable().catch(null),
  evidenceReferenceMasked: z.string().nullable().catch(null),
  evidenceAt: z.string().nullable().catch(null),
  waiverReason: z.string().nullable().catch(null),
  updatedAt: z.string().nullable().catch(null),
});

export type ChecklistItem = z.infer<typeof checklistItemSchema>;

export const releaseSummarySchema = z.object({
  draftCount: z.number().catch(0),
  qaCount: z.number().catch(0),
  awaitingApprovalCount: z.number().catch(0),
  inReviewCount: z.number().catch(0),
  rollingOutCount: z.number().catch(0),
  liveCount: z.number().catch(0),
  haltedCount: z.number().catch(0),
  checklistIncompleteCount: z.number().catch(0),
  storeUnconfirmedCount: z.number().catch(0),
  activePolicyCount: z.number().catch(0),
  requiredPolicyCount: z.number().catch(0),
  latestAndroid: z
    .object({
      publicId: z.string(),
      versionName: z.string(),
      buildNumber: z.number(),
      status: z.string(),
    })
    .nullable()
    .catch(null),
  latestIos: z
    .object({
      publicId: z.string(),
      versionName: z.string(),
      buildNumber: z.number(),
      status: z.string(),
    })
    .nullable()
    .catch(null),
  generatedAt: z.string(),
});

export type ReleaseSummary = z.infer<typeof releaseSummarySchema>;

// ------------------------------------------------------------
// Update Policy
// ------------------------------------------------------------
export const updatePolicyRowSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  platform: z.enum(RELEASE_PLATFORMS).catch('android'),
  mode: z.enum(UPDATE_POLICY_MODES).catch('none'),
  status: z.enum(UPDATE_POLICY_STATUSES).catch('draft'),
  title: z.string(),
  minimumBuildNumber: z.number().nullable().catch(null),
  recommendedBuildNumber: z.number().nullable().catch(null),
  storeAvailabilityConfirmed: z.boolean().catch(false),
  version: z.number().catch(1),
  effectiveAt: z.string().nullable().catch(null),
  graceUntil: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
});

export type UpdatePolicyRow = z.infer<typeof updatePolicyRowSchema>;

export const updatePolicyDetailSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  platform: z.enum(RELEASE_PLATFORMS).catch('android'),
  mode: z.enum(UPDATE_POLICY_MODES).catch('none'),
  status: z.enum(UPDATE_POLICY_STATUSES).catch('draft'),
  title: z.string(),
  message: z.string(),
  minimumVersionName: z.string().nullable().catch(null),
  minimumBuildNumber: z.number().nullable().catch(null),
  recommendedVersionName: z.string().nullable().catch(null),
  recommendedBuildNumber: z.number().nullable().catch(null),
  targetReleaseId: z.string().nullable().catch(null),
  targetRelease: z
    .object({
      publicId: z.string(),
      platform: z.string(),
      versionName: z.string(),
      buildNumber: z.number(),
      status: z.string(),
      storeConfirmed: z.boolean().catch(false),
    })
    .nullable()
    .catch(null),
  storeAvailabilityConfirmed: z.boolean().catch(false),
  zeroGraceReasonCode: z.string().nullable().catch(null),
  effectiveAt: z.string().nullable().catch(null),
  expiresAt: z.string().nullable().catch(null),
  graceUntil: z.string().nullable().catch(null),
  version: z.number().catch(1),
  /// 自己承認の抑止に使う。
  isOwnPolicy: z.boolean().catch(false),
  issues: z.array(z.string()).catch([]),
  approvals: z.array(releaseApprovalSchema).catch([]),
  versions: z.array(releaseVersionSchema).catch([]),
});

export type UpdatePolicyDetail = z.infer<typeof updatePolicyDetailSchema>;

// ------------------------------------------------------------
// 書き込み結果
// ------------------------------------------------------------
export const releaseCreateResultSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  version: z.number(),
});

export type ReleaseCreateResult = z.infer<typeof releaseCreateResultSchema>;

export const releaseActionResultSchema = z.object({
  version: z.number(),
  status: z.string().nullable().catch(null),
  storeConfirmed: z.boolean().nullable().catch(null),
  checklist: releaseChecklistStateSchema.nullable().catch(null),
});

export type ReleaseActionResult = z.infer<typeof releaseActionResultSchema>;

export const snapshotResultSchema = z.object({
  snapshotVersion: z.number(),
  checksum: z.string().nullable().catch(null),
});

export type SnapshotResult = z.infer<typeof snapshotResultSchema>;
