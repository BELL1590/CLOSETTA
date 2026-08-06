import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  checklistItemSchema,
  releaseActionResultSchema,
  releaseCreateResultSchema,
  releaseDetailSchema,
  releaseRowSchema,
  releaseSummarySchema,
  snapshotResultSchema,
  updatePolicyDetailSchema,
  updatePolicyRowSchema,
  type ChecklistItem,
  type ReleaseActionResult,
  type ReleaseCreateResult,
  type ReleaseDetail,
  type ReleaseRow,
  type ReleaseSummary,
  type SnapshotResult,
  type UpdatePolicyDetail,
  type UpdatePolicyRow,
} from './releaseSchemas';
import type {
  ChecklistStatus,
  ReleaseChannel,
  ReleasePlatform,
  ReleaseStatus,
  UpdatePolicyMode,
  ZeroGraceReason,
} from './releaseTypes';

/// リリース管理のサーバー呼び出し（Phase OPS-7）。
///
/// - 参照・書き込みとも security definer RPC のみ。ブラウザから
///   `app_releases` を直接 UPDATE しない
/// - **App Store Connect / Google Play / Codemagic の API を呼ばない。**
///   このファイルに外部 API の呼び出しは 1 つも無い
/// - **Secret / 証明書 / Private Key / Provisioning Profile /
///   Store Credential / 任意 URL を送受信しない**

export type ReleaseErrorCode =
  | 'OPS_RELEASE_FORBIDDEN'
  | 'OPS_RELEASE_NOT_FOUND'
  | 'OPS_RELEASE_VERSION_CONFLICT'
  | 'OPS_RELEASE_DUPLICATE_BUILD'
  | 'OPS_RELEASE_INVALID_TRANSITION'
  | 'OPS_RELEASE_CHECKLIST_INCOMPLETE'
  | 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN'
  | 'OPS_RELEASE_STORE_CONFIRMATION_REQUIRED'
  | 'OPS_RELEASE_INVALID_PLATFORM_CHANNEL'
  | 'OPS_RELEASE_INVALID_CONTENT'
  | 'OPS_UPDATE_POLICY_NOT_FOUND'
  | 'OPS_UPDATE_POLICY_INVALID_VERSION'
  | 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN'
  | 'OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED'
  | 'OPS_UPDATE_POLICY_GRACE_REQUIRED'
  | 'OPS_UPDATE_POLICY_ACTIVATION_FAILED'
  | 'OPS_RELEASE_UNEXPECTED';

const RELEASE_MESSAGES: Record<ReleaseErrorCode, string> = {
  OPS_RELEASE_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_RELEASE_NOT_FOUND: '対象のリリースが見つかりませんでした。',
  OPS_RELEASE_VERSION_CONFLICT:
    '他の担当者がこのリリースを更新しました。最新の内容を読み込み直してください。',
  OPS_RELEASE_DUPLICATE_BUILD:
    '同じプラットフォーム・チャネルに同じ Build Number のリリースが既にあります。',
  OPS_RELEASE_INVALID_TRANSITION: 'この状態には変更できません。',
  OPS_RELEASE_CHECKLIST_INCOMPLETE:
    '必須チェックリストが完了していません。「問題あり」が残っていないかも確認してください。',
  OPS_RELEASE_SELF_APPROVAL_FORBIDDEN:
    '自分が作成・申請したリリースは承認できません。別の管理者に依頼してください。',
  OPS_RELEASE_STORE_CONFIRMATION_REQUIRED:
    'ストア公開確認が済んでいません。実際のストアで取得できることを確認してから記録してください。',
  OPS_RELEASE_INVALID_PLATFORM_CHANNEL:
    'このプラットフォームでは選べないチャネルです。',
  OPS_RELEASE_INVALID_CONTENT:
    '公開文面に HTML・画像・外部 URL は入力できません。',
  OPS_UPDATE_POLICY_NOT_FOUND: '対象の更新ポリシーが見つかりませんでした。',
  OPS_UPDATE_POLICY_INVALID_VERSION:
    '入力内容を確認してください。対象 Release と Build Number の指定が必要です。',
  OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN:
    '自分が作成した更新ポリシーは承認できません。別の管理者に依頼してください。',
  OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED:
    'ストア公開確認が済んでいません。対象 Release を確認してから記録してください。',
  OPS_UPDATE_POLICY_GRACE_REQUIRED:
    '猶予期限（Grace）が必要です。原則 24 時間以上に設定してください。',
  OPS_UPDATE_POLICY_ACTIVATION_FAILED:
    '有効化できませんでした。承認とストア確認、必須項目を確認してください。',
  OPS_RELEASE_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class ReleaseError extends Error {
  readonly code: ReleaseErrorCode;
  constructor(code: ReleaseErrorCode) {
    super(code);
    this.name = 'ReleaseError';
    this.code = code;
  }
}

export function releaseErrorMessage(code: ReleaseErrorCode): string {
  return RELEASE_MESSAGES[code];
}

export function toReleaseErrorCode(error: unknown): ReleaseErrorCode {
  if (error instanceof ReleaseError) return error.code;
  if (error === null || typeof error !== 'object') {
    return 'OPS_RELEASE_UNEXPECTED';
  }

  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('OPS_RELEASE_VERSION_CONFLICT')) {
    return 'OPS_RELEASE_VERSION_CONFLICT';
  }
  if (message.includes('OPS_RELEASE_SELF_APPROVAL_FORBIDDEN')) {
    return 'OPS_RELEASE_SELF_APPROVAL_FORBIDDEN';
  }
  if (message.includes('OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN')) {
    return 'OPS_UPDATE_POLICY_SELF_APPROVAL_FORBIDDEN';
  }
  if (message.includes('OPS_RELEASE_CHECKLIST_INCOMPLETE')) {
    return 'OPS_RELEASE_CHECKLIST_INCOMPLETE';
  }
  if (message.includes('OPS_RELEASE_STORE_CONFIRMATION_REQUIRED')) {
    return 'OPS_RELEASE_STORE_CONFIRMATION_REQUIRED';
  }
  if (message.includes('OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED')) {
    return 'OPS_UPDATE_POLICY_STORE_NOT_CONFIRMED';
  }
  if (message.includes('OPS_UPDATE_POLICY_GRACE_REQUIRED')) {
    return 'OPS_UPDATE_POLICY_GRACE_REQUIRED';
  }
  if (message.includes('OPS_UPDATE_POLICY_ACTIVATION_FAILED')) {
    return 'OPS_UPDATE_POLICY_ACTIVATION_FAILED';
  }
  if (message.includes('OPS_UPDATE_POLICY_INVALID_VERSION')) {
    return 'OPS_UPDATE_POLICY_INVALID_VERSION';
  }
  if (message.includes('OPS_RELEASE_INVALID_PLATFORM_CHANNEL')) {
    return 'OPS_RELEASE_INVALID_PLATFORM_CHANNEL';
  }
  if (message.includes('OPS_RELEASE_INVALID_CONTENT')) {
    return 'OPS_RELEASE_INVALID_CONTENT';
  }
  if (message.includes('OPS_RELEASE_INVALID_TRANSITION')) {
    return 'OPS_RELEASE_INVALID_TRANSITION';
  }
  if (code === '23505' || message.includes('OPS_RELEASE_DUPLICATE_BUILD')) {
    return 'OPS_RELEASE_DUPLICATE_BUILD';
  }
  if (message.includes('OPS_UPDATE_POLICY_NOT_FOUND')) {
    return 'OPS_UPDATE_POLICY_NOT_FOUND';
  }
  if (
    code === '42501' || status === 401 || status === 403 ||
    message.includes('OPS_RELEASE_FORBIDDEN')
  ) {
    return 'OPS_RELEASE_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') {
    return 'OPS_RELEASE_NOT_FOUND';
  }
  return 'OPS_RELEASE_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchReleaseSummary(): Promise<ReleaseSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_release_summary');
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  // 権限が無いと null が返る。**0 を表示しない**ため明示的に弾く。
  if (data === null) throw new ReleaseError('OPS_RELEASE_FORBIDDEN');
  const parsed = releaseSummarySchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

export type ReleaseQuery = {
  page: number;
  pageSize: number;
  platform?: ReleasePlatform;
  status?: ReleaseStatus;
  channel?: ReleaseChannel;
};

export async function fetchReleases(
  query: ReleaseQuery,
): Promise<{ rows: ReleaseRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_releases', {
    p_platform: query.platform ?? null,
    p_status: query.status ?? null,
    p_channel: query.channel ?? null,
    p_limit: query.pageSize + 1,
    p_offset: query.page * query.pageSize,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  if (data === null) throw new ReleaseError('OPS_RELEASE_FORBIDDEN');
  const parsed = z.array(releaseRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchRelease(releaseId: string): Promise<ReleaseDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_release', {
    p_release_id: releaseId,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = releaseDetailSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_NOT_FOUND');
  return parsed.data;
}

export async function fetchReleaseChecklist(
  releaseId: string,
): Promise<ChecklistItem[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_release_checklist', {
    p_release_id: releaseId,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  if (data === null) throw new ReleaseError('OPS_RELEASE_FORBIDDEN');
  const parsed = z.array(checklistItemSchema).safeParse(data ?? []);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// Release の書き込み（すべて Optimistic Lock）
// ------------------------------------------------------------

export async function createRelease(input: {
  platform: ReleasePlatform;
  versionName: string;
  buildNumber: number;
  channel: ReleaseChannel;
  releaseTitle: string;
  internalSummary: string | null;
  publicReleaseNotes: string | null;
  sourceCommitSha: string | null;
  sourceBranch: string | null;
  buildProvider: string | null;
  plannedAt: string | null;
}): Promise<ReleaseCreateResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('create_ops_release', {
    p_platform: input.platform,
    p_version_name: input.versionName,
    p_build_number: input.buildNumber,
    p_channel: input.channel,
    p_release_title: input.releaseTitle,
    p_internal_summary: input.internalSummary,
    p_public_release_notes: input.publicReleaseNotes,
    p_source_commit_sha: input.sourceCommitSha,
    p_source_branch: input.sourceBranch,
    p_build_provider: input.buildProvider,
    p_planned_at: input.plannedAt,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = releaseCreateResultSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

async function callReleaseAction(
  rpc: string,
  params: Record<string, unknown>,
): Promise<ReleaseActionResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(rpc, params);
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = releaseActionResultSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

export function updateRelease(params: {
  releaseId: string;
  releaseTitle: string;
  internalSummary: string | null;
  publicReleaseNotes: string | null;
  sourceCommitSha: string | null;
  sourceBranch: string | null;
  buildProvider: string | null;
  buildReference: string | null;
  storeSubmissionReferenceMasked: string | null;
  plannedAt: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('update_ops_release', {
    p_release_id: params.releaseId,
    p_release_title: params.releaseTitle,
    p_internal_summary: params.internalSummary,
    p_public_release_notes: params.publicReleaseNotes,
    p_source_commit_sha: params.sourceCommitSha,
    p_source_branch: params.sourceBranch,
    p_build_provider: params.buildProvider,
    p_build_reference: params.buildReference,
    p_store_submission_reference_masked:
      params.storeSubmissionReferenceMasked,
    p_planned_at: params.plannedAt,
    p_expected_version: params.expectedVersion,
  });
}

/// Checklist 1 件の更新。**必須項目の免除は owner だけ**（DB が拒否する）。
export function setChecklistItem(params: {
  releaseId: string;
  templateKey: string;
  status: ChecklistStatus;
  evidenceNote: string | null;
  evidenceReferenceMasked: string | null;
  waiverReason: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('set_ops_release_checklist_item', {
    p_release_id: params.releaseId,
    p_template_key: params.templateKey,
    p_status: params.status,
    p_evidence_note: params.evidenceNote,
    p_evidence_reference_masked: params.evidenceReferenceMasked,
    p_waiver_reason: params.waiverReason,
    p_expected_version: params.expectedVersion,
  });
}

export function requestReleaseApproval(params: {
  releaseId: string;
  requestNote: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('request_ops_release_approval', {
    p_release_id: params.releaseId,
    p_request_note: params.requestNote,
    p_expected_version: params.expectedVersion,
  });
}

/// 承認。**作成者本人・申請者本人は承認できない**（DB が拒否する）。
export function approveRelease(params: {
  releaseId: string;
  reviewNote: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('approve_ops_release', {
    p_release_id: params.releaseId,
    p_review_note: params.reviewNote,
    p_expected_version: params.expectedVersion,
  });
}

export function rejectRelease(params: {
  releaseId: string;
  reviewNote: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('reject_ops_release', {
    p_release_id: params.releaseId,
    p_review_note: params.reviewNote,
    p_expected_version: params.expectedVersion,
  });
}

/// 状態変更。**ストアへは何も送らない**（人が確認して記録するだけ）。
export function changeReleaseStatus(params: {
  releaseId: string;
  nextStatus: ReleaseStatus;
  note: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('change_ops_release_status', {
    p_release_id: params.releaseId,
    p_next_status: params.nextStatus,
    p_note: params.note,
    p_expected_version: params.expectedVersion,
  });
}

/// ストア公開確認。**この操作はストアへ公開しない。**
export function confirmStoreAvailability(params: {
  releaseId: string;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('confirm_ops_release_store_availability', {
    p_release_id: params.releaseId,
    p_expected_version: params.expectedVersion,
  });
}

// ------------------------------------------------------------
// Update Policy
// ------------------------------------------------------------

export async function fetchUpdatePolicies(params: {
  platform?: ReleasePlatform;
  status?: string;
  limit?: number;
}): Promise<UpdatePolicyRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_update_policies', {
    p_platform: params.platform ?? null,
    p_status: params.status ?? null,
    p_limit: params.limit ?? 50,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  if (data === null) throw new ReleaseError('OPS_RELEASE_FORBIDDEN');
  const parsed = z.array(updatePolicyRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

export async function fetchUpdatePolicy(
  policyId: string,
): Promise<UpdatePolicyDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_update_policy', {
    p_policy_id: policyId,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = updatePolicyDetailSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_UPDATE_POLICY_NOT_FOUND');
  return parsed.data;
}

export async function createUpdatePolicy(input: {
  platform: ReleasePlatform;
  mode: UpdatePolicyMode;
  title: string;
  message: string;
  minimumVersionName: string | null;
  minimumBuildNumber: number | null;
  recommendedVersionName: string | null;
  recommendedBuildNumber: number | null;
  targetReleaseId: string | null;
  effectiveAt: string | null;
  expiresAt: string | null;
  graceUntil: string | null;
  zeroGraceReasonCode: ZeroGraceReason | null;
}): Promise<ReleaseCreateResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('create_ops_update_policy', {
    p_platform: input.platform,
    p_mode: input.mode,
    p_title: input.title,
    p_message: input.message,
    p_minimum_version_name: input.minimumVersionName,
    p_minimum_build_number: input.minimumBuildNumber,
    p_recommended_version_name: input.recommendedVersionName,
    p_recommended_build_number: input.recommendedBuildNumber,
    p_target_release_id: input.targetReleaseId,
    p_effective_at: input.effectiveAt,
    p_expires_at: input.expiresAt,
    p_grace_until: input.graceUntil,
    p_zero_grace_reason_code: input.zeroGraceReasonCode,
  });
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = releaseCreateResultSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}

export function updateUpdatePolicy(params: {
  policyId: string;
  mode: UpdatePolicyMode;
  title: string;
  message: string;
  minimumVersionName: string | null;
  minimumBuildNumber: number | null;
  recommendedVersionName: string | null;
  recommendedBuildNumber: number | null;
  targetReleaseId: string | null;
  effectiveAt: string | null;
  expiresAt: string | null;
  graceUntil: string | null;
  zeroGraceReasonCode: ZeroGraceReason | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('update_ops_update_policy', {
    p_policy_id: params.policyId,
    p_mode: params.mode,
    p_title: params.title,
    p_message: params.message,
    p_minimum_version_name: params.minimumVersionName,
    p_minimum_build_number: params.minimumBuildNumber,
    p_recommended_version_name: params.recommendedVersionName,
    p_recommended_build_number: params.recommendedBuildNumber,
    p_target_release_id: params.targetReleaseId,
    p_effective_at: params.effectiveAt,
    p_expires_at: params.expiresAt,
    p_grace_until: params.graceUntil,
    p_zero_grace_reason_code: params.zeroGraceReasonCode,
    p_expected_version: params.expectedVersion,
  });
}

/// Policy 側のストア公開確認。対象 Release の確認が先に必要。
export function confirmPolicyStore(params: {
  policyId: string;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('confirm_ops_update_policy_store', {
    p_policy_id: params.policyId,
    p_expected_version: params.expectedVersion,
  });
}

export function requestPolicyApproval(params: {
  policyId: string;
  requestNote: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('request_ops_update_policy_approval', {
    p_policy_id: params.policyId,
    p_request_note: params.requestNote,
    p_expected_version: params.expectedVersion,
  });
}

/// 承認。**Policy 作成者本人は承認できない**（DB が拒否する）。
export function approvePolicy(params: {
  policyId: string;
  reviewNote: string | null;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('approve_ops_update_policy', {
    p_policy_id: params.policyId,
    p_review_note: params.reviewNote,
    p_expected_version: params.expectedVersion,
  });
}

/// 有効化。**自動では有効化されない**（必ずこの操作が必要）。
export function activatePolicy(params: {
  policyId: string;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('activate_ops_update_policy', {
    p_policy_id: params.policyId,
    p_expected_version: params.expectedVersion,
  });
}

/// 取消。**即座に公開 Snapshot を再生成する。**
export function cancelPolicy(params: {
  policyId: string;
  expectedVersion: number;
}): Promise<ReleaseActionResult> {
  return callReleaseAction('cancel_ops_update_policy', {
    p_policy_id: params.policyId,
    p_expected_version: params.expectedVersion,
  });
}

export async function rebuildReleaseSnapshot(): Promise<SnapshotResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('rebuild_public_release_snapshot');
  if (error) throw new ReleaseError(toReleaseErrorCode(error));
  const parsed = snapshotResultSchema.safeParse(data);
  if (!parsed.success) throw new ReleaseError('OPS_RELEASE_UNEXPECTED');
  return parsed.data;
}
