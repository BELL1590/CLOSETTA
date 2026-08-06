import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  aiDisableAllResultSchema,
  aiFeatureDetailSchema,
  aiHealthCheckResultSchema,
  aiHealthRowSchema,
  aiModeResultSchema,
  aiModelMutationResultSchema,
  aiModelSchema,
  aiOverviewSchema,
  aiPublishResultSchema,
  aiRouteHistoryRowSchema,
  aiRoutePreviewSchema,
  type AiDisableAllResult,
  type AiFeatureDetail,
  type AiHealthCheckResult,
  type AiHealthRow,
  type AiModeResult,
  type AiModel,
  type AiOverview,
  type AiPublishResult,
  type AiRouteHistoryRow,
  type AiRoutePreview,
} from './aiSchemas';
import type {
  AiCheckType,
  AiChangeReason,
  AiDisableReason,
  AiMode,
} from './aiTypes';

/// AI Gateway 運用のサーバー呼び出し（Phase OPS-6）。
///
/// - 参照・書き込みとも security definer RPC / Edge Function のみ。
///   ブラウザから `ai_feature_routes` を直接 UPDATE しない。
/// - **API Key / Endpoint を送受信する API を作らない。**
/// - **Prompt / 画像 / User ID / Item ID / AI 出力を送受信しない。**
/// - Health は Edge Function（`featureKey` と `checkType` のみ）。
///   Model は Function が DB から解決する。

export type AiErrorCode =
  | 'OPS_AI_FORBIDDEN'
  | 'OPS_AI_FEATURE_NOT_FOUND'
  | 'OPS_AI_MODEL_NOT_FOUND'
  | 'OPS_AI_MODEL_NOT_VERIFIED'
  | 'OPS_AI_MODEL_NOT_CONFIGURED'
  | 'OPS_AI_VERSION_CONFLICT'
  | 'OPS_AI_VERSION_NOT_FOUND'
  | 'OPS_AI_ROUTE_INVALID'
  | 'OPS_AI_PRICING_INCOMPLETE'
  | 'OPS_AI_SMOKE_RATE_LIMITED'
  | 'OPS_AI_PROVIDER_UNAVAILABLE'
  | 'OPS_AI_INVALID_INPUT'
  | 'OPS_AI_UNEXPECTED';

const AI_MESSAGES: Record<AiErrorCode, string> = {
  OPS_AI_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_AI_FEATURE_NOT_FOUND: '対象の機能が見つかりませんでした。',
  OPS_AI_MODEL_NOT_FOUND: '対象の Model が見つかりませんでした。',
  OPS_AI_MODEL_NOT_VERIFIED:
    'この Model はまだ検証されていません。Health を成功させてから稼働可にしてください。',
  OPS_AI_MODEL_NOT_CONFIGURED: 'この機能の Model が設定されていません。',
  OPS_AI_VERSION_CONFLICT:
    '他の担当者がこの設定を更新しました。最新の内容を読み込み直してください。',
  OPS_AI_VERSION_NOT_FOUND: '対象のバージョンが見つかりませんでした。',
  OPS_AI_ROUTE_INVALID:
    'この構成では公開できません。指摘された内容を直してから再度お試しください。',
  OPS_AI_PRICING_INCOMPLETE:
    '単価・通貨・適用日・出典をすべて入力してください。',
  OPS_AI_SMOKE_RATE_LIMITED:
    'スモークテストの実行間隔が短すぎます。しばらく待ってから再実行してください。',
  OPS_AI_PROVIDER_UNAVAILABLE:
    'Provider に接続できませんでした。時間をおいて再度お試しください。',
  OPS_AI_INVALID_INPUT: '入力内容を確認してください。',
  OPS_AI_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class AiError extends Error {
  readonly code: AiErrorCode;
  constructor(code: AiErrorCode) {
    super(code);
    this.name = 'AiError';
    this.code = code;
  }
}

export function aiErrorMessage(code: AiErrorCode): string {
  return AI_MESSAGES[code];
}

export function toAiErrorCode(error: unknown): AiErrorCode {
  if (error instanceof AiError) return error.code;
  if (error === null || typeof error !== 'object') return 'OPS_AI_UNEXPECTED';

  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('OPS_AI_VERSION_CONFLICT')) {
    return 'OPS_AI_VERSION_CONFLICT';
  }
  if (message.includes('OPS_AI_MODEL_NOT_VERIFIED')) {
    return 'OPS_AI_MODEL_NOT_VERIFIED';
  }
  if (message.includes('OPS_AI_MODEL_NOT_CONFIGURED')) {
    return 'OPS_AI_MODEL_NOT_CONFIGURED';
  }
  if (message.includes('OPS_AI_MODEL_NOT_FOUND')) {
    return 'OPS_AI_MODEL_NOT_FOUND';
  }
  if (message.includes('OPS_AI_VERSION_NOT_FOUND')) {
    return 'OPS_AI_VERSION_NOT_FOUND';
  }
  if (message.includes('OPS_AI_ROUTE_INVALID')) return 'OPS_AI_ROUTE_INVALID';
  if (message.includes('OPS_AI_PRICING_INCOMPLETE')) {
    return 'OPS_AI_PRICING_INCOMPLETE';
  }
  if (message.includes('SMOKE_RATE_LIMITED') || status === 429) {
    return 'OPS_AI_SMOKE_RATE_LIMITED';
  }
  if (message.includes('OPS_AI_FEATURE_NOT_FOUND')) {
    return 'OPS_AI_FEATURE_NOT_FOUND';
  }
  if (message.includes('OPS_AI_INVALID_INPUT') || code === '22023') {
    return 'OPS_AI_INVALID_INPUT';
  }
  if (
    message.includes('OPS_AI_FORBIDDEN') || message.includes('OPS_FORBIDDEN') ||
    code === '42501' || status === 401 || status === 403
  ) {
    return 'OPS_AI_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') {
    return 'OPS_AI_FEATURE_NOT_FOUND';
  }
  return 'OPS_AI_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new AiError('OPS_AI_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchAiOverview(): Promise<AiOverview> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ai_overview');
  if (error) throw new AiError(toAiErrorCode(error));
  // 権限が無いと null が返る。0 を表示しないため明示的に弾く。
  if (data === null) throw new AiError('OPS_AI_FORBIDDEN');
  const parsed = aiOverviewSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

export async function fetchAiFeature(
  featureKey: string,
): Promise<AiFeatureDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ai_feature', {
    p_feature_key: featureKey,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiFeatureDetailSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_FEATURE_NOT_FOUND');
  return parsed.data;
}

export async function fetchAiModels(): Promise<AiModel[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ai_models');
  if (error) throw new AiError(toAiErrorCode(error));
  if (data === null) throw new AiError('OPS_AI_FORBIDDEN');
  const parsed = z.array(aiModelSchema).safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

export async function fetchAiHealthHistory(
  limit = 50,
): Promise<AiHealthRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ai_health_history', {
    p_limit: limit,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  if (data === null) throw new AiError('OPS_AI_FORBIDDEN');
  const parsed = z.array(aiHealthRowSchema).safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

export async function fetchAiRouteHistory(
  limit = 50,
): Promise<AiRouteHistoryRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ai_route_history', {
    p_limit: limit,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  if (data === null) throw new AiError('OPS_AI_FORBIDDEN');
  const parsed = z.array(aiRouteHistoryRowSchema).safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// Kill Switch（すべて Optimistic Lock + AAL2 + Audit）
// ------------------------------------------------------------

/// 1 機能だけ停止する。**アプリ全体は停止しない。**
export async function disableAiFeature(params: {
  featureKey: string;
  expectedVersion: number;
  reasonCode: AiDisableReason;
}): Promise<AiModeResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('disable_ops_ai_feature', {
    p_feature_key: params.featureKey,
    p_expected_version: params.expectedVersion,
    p_reason_code: params.reasonCode,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiModeResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

export async function enableAiFeature(params: {
  featureKey: string;
  expectedVersion: number;
  targetMode: Exclude<AiMode, 'disabled'>;
}): Promise<AiModeResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('enable_ops_ai_feature', {
    p_feature_key: params.featureKey,
    p_expected_version: params.expectedVersion,
    p_target_mode: params.targetMode,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiModeResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

/// AI 機能を一括停止する。**owner のみ**（DB が Role を検証する）。
export async function disableAllAiFeatures(params: {
  expectedVersions: Record<string, number>;
  reasonCode: AiDisableReason;
}): Promise<AiDisableAllResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('disable_all_ops_ai_features', {
    p_expected_versions: params.expectedVersions,
    p_reason_code: params.reasonCode,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiDisableAllResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// Route 変更 / Rollback
// ------------------------------------------------------------

export type AiRouteInput = {
  featureKey: string;
  mode: AiMode;
  primaryProvider: string | null;
  primaryModel: string | null;
  fallbackEnabled: boolean;
  fallbackProvider: string | null;
  fallbackModel: string | null;
  timeoutMs: number;
  maxProviderAttempts: number;
};

export async function previewAiRouteChange(
  input: AiRouteInput,
): Promise<AiRoutePreview> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('preview_ops_ai_route_change', {
    p_feature_key: input.featureKey,
    p_mode: input.mode,
    p_primary_provider: input.primaryProvider,
    p_primary_model: input.primaryModel,
    p_fallback_enabled: input.fallbackEnabled,
    p_fallback_provider: input.fallbackProvider,
    p_fallback_model: input.fallbackModel,
    p_timeout_ms: input.timeoutMs,
    p_max_attempts: input.maxProviderAttempts,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiRoutePreviewSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

export async function publishAiRouteChange(params: {
  input: AiRouteInput;
  reasonCode: AiChangeReason;
  note: string | null;
  expectedVersion: number;
}): Promise<AiPublishResult> {
  const supabase = requireClient();
  const { input } = params;
  const { data, error } = await supabase.rpc('publish_ops_ai_route_change', {
    p_feature_key: input.featureKey,
    p_mode: input.mode,
    p_primary_provider: input.primaryProvider,
    p_primary_model: input.primaryModel,
    p_fallback_enabled: input.fallbackEnabled,
    p_fallback_provider: input.fallbackProvider,
    p_fallback_model: input.fallbackModel,
    p_timeout_ms: input.timeoutMs,
    p_max_attempts: input.maxProviderAttempts,
    p_reason_code: params.reasonCode,
    p_note: params.note,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiPublishResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

/// 過去 Version を **新しい Version として複製**する（上書きしない）。
export async function rollbackAiRoute(params: {
  featureKey: string;
  targetVersion: number;
  expectedVersion: number;
}): Promise<AiPublishResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('rollback_ops_ai_route', {
    p_feature_key: params.featureKey,
    p_target_version: params.targetVersion,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiPublishResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// Model Catalog
// ------------------------------------------------------------

/// 新規 Model は必ず `unverified` で作られる（DB 側で固定）。
/// **Secret / Endpoint の入力欄は無い。**
export async function createAiModel(params: {
  providerKey: string;
  modelKey: string;
  displayName: string | null;
  capabilities: string[];
}): Promise<void> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('create_ops_ai_model', {
    p_provider_key: params.providerKey,
    p_model_key: params.modelKey,
    p_display_name: params.displayName,
    p_capabilities: params.capabilities,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiModelMutationResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
}

/// Health 成功（verified_at あり）でなければ active にできない。
export async function setAiModelStatus(params: {
  providerKey: string;
  modelKey: string;
  lifecycleStatus: string;
  isSelectable: boolean;
}): Promise<void> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('set_ops_ai_model_status', {
    p_provider_key: params.providerKey,
    p_model_key: params.modelKey,
    p_lifecycle_status: params.lifecycleStatus,
    p_is_selectable: params.isSelectable,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiModelMutationResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
}

/// 単価・通貨・適用日・出典がすべて揃うときだけ保存できる。
/// **推測値を入れない。** 未設定なら推定コストは計算されない。
export async function setAiModelPricing(params: {
  providerKey: string;
  modelKey: string;
  inputCostMicrosPerMillion: number;
  outputCostMicrosPerMillion: number;
  currency: string;
  effectiveAt: string;
  source: string;
}): Promise<void> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('set_ops_ai_model_pricing', {
    p_provider_key: params.providerKey,
    p_model_key: params.modelKey,
    p_input_cost_micros_per_million: params.inputCostMicrosPerMillion,
    p_output_cost_micros_per_million: params.outputCostMicrosPerMillion,
    p_currency: params.currency,
    p_effective_at: params.effectiveAt,
    p_source: params.source,
  });
  if (error) throw new AiError(toAiErrorCode(error));
  const parsed = aiModelMutationResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
}

// ------------------------------------------------------------
// Provider Health（Edge Function）
// ------------------------------------------------------------

/// `featureKey` と `checkType` **だけ**を送る。
/// Model / API Key / Endpoint / Prompt は送らない（Function が DB で解決）。
export async function runAiHealthCheck(params: {
  featureKey: string;
  checkType: AiCheckType;
}): Promise<AiHealthCheckResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'ai-provider-health',
    { body: { featureKey: params.featureKey, checkType: params.checkType } },
  );

  if (error) {
    // 応答本文からは code だけを見る（Provider 応答全文を UI へ渡さない）。
    let payload: unknown = null;
    const context = (error as { context?: unknown }).context;
    if (context instanceof Response) {
      try {
        payload = await context.clone().json();
      } catch {
        payload = null;
      }
    }
    const code = z.object({ code: z.string() }).safeParse(payload).data?.code;
    if (code === 'SMOKE_TEST_RATE_LIMITED') {
      throw new AiError('OPS_AI_SMOKE_RATE_LIMITED');
    }
    if (code === 'FORBIDDEN') throw new AiError('OPS_AI_FORBIDDEN');
    if (code === 'AI_MODEL_NOT_CONFIGURED') {
      throw new AiError('OPS_AI_MODEL_NOT_CONFIGURED');
    }
    throw new AiError('OPS_AI_PROVIDER_UNAVAILABLE');
  }

  const parsed = aiHealthCheckResultSchema.safeParse(data);
  if (!parsed.success) throw new AiError('OPS_AI_UNEXPECTED');
  return parsed.data;
}
