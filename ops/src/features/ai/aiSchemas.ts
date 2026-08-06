import { z } from 'zod';

import { AI_CHECK_TYPES, AI_HEALTH_STATUSES, AI_MODES } from './aiTypes';

/// AI Gateway のサーバー応答スキーマ（Phase OPS-6）。
///
/// **API Key / Endpoint / Prompt / 画像 / AI 出力 / User ID / Item ID は
/// そもそもサーバーが返さない。** スキーマにも持たせない。
/// 価格の実値も返さない（`pricingConfigured` の真偽だけ）。

// ------------------------------------------------------------
// Overview
// ------------------------------------------------------------
export const aiFeatureMetricsSchema = z.object({
  featureKey: z.string(),
  mode: z.enum(AI_MODES).catch('disabled'),
  primaryProvider: z.string().nullable().catch(null),
  primaryModel: z.string().nullable().catch(null),
  fallbackEnabled: z.boolean().catch(false),
  fallbackProvider: z.string().nullable().catch(null),
  fallbackModel: z.string().nullable().catch(null),
  timeoutMs: z.number().catch(15000),
  maxProviderAttempts: z.number().catch(1),
  version: z.number().catch(1),
  supportsMock: z.boolean().catch(false),
  requestCount24h: z.number().nullable().catch(null),
  successCount24h: z.number().nullable().catch(null),
  fallbackCount24h: z.number().nullable().catch(null),
  errorCount24h: z.number().nullable().catch(null),
  p50LatencyMs: z.number().nullable().catch(null),
  p95LatencyMs: z.number().nullable().catch(null),
  inputTokens24h: z.number().nullable().catch(null),
  outputTokens24h: z.number().nullable().catch(null),
  /// 価格未設定なら null（0 と混同させない）。
  estimatedCostMicros24h: z.number().nullable().catch(null),
});

export type AiFeatureMetrics = z.infer<typeof aiFeatureMetricsSchema>;

export const aiHealthRowSchema = z.object({
  featureKey: z.string().nullable().catch(null),
  providerKey: z.string(),
  modelKey: z.string(),
  checkType: z.enum(AI_CHECK_TYPES).catch('metadata'),
  status: z.enum(AI_HEALTH_STATUSES).catch('failed'),
  reasonCode: z.string().nullable().catch(null),
  latencyMs: z.number().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
});

export type AiHealthRow = z.infer<typeof aiHealthRowSchema>;

export const aiOverviewSchema = z.object({
  features: z.array(aiFeatureMetricsSchema).catch([]),
  disabledFeatureCount: z.number().catch(0),
  latestHealth: z.array(aiHealthRowSchema).catch([]),
  generatedAt: z.string(),
});

export type AiOverview = z.infer<typeof aiOverviewSchema>;

// ------------------------------------------------------------
// Route Version
// ------------------------------------------------------------
export const aiRouteConfigSchema = z.object({
  mode: z.string().nullable().catch(null),
  primaryProvider: z.string().nullable().catch(null),
  primaryModel: z.string().nullable().catch(null),
  fallbackEnabled: z.boolean().nullable().catch(null),
  fallbackProvider: z.string().nullable().catch(null),
  fallbackModel: z.string().nullable().catch(null),
  timeoutMs: z.number().nullable().catch(null),
  maxProviderAttempts: z.number().nullable().catch(null),
});

export type AiRouteConfig = z.infer<typeof aiRouteConfigSchema>;

export const aiRouteVersionSchema = z.object({
  version: z.number(),
  reasonCode: z.string().catch('initial_import'),
  config: aiRouteConfigSchema,
  createdAt: z.string().nullable().catch(null),
});

export type AiRouteVersion = z.infer<typeof aiRouteVersionSchema>;

export const aiRouteHistoryRowSchema = aiRouteVersionSchema.extend({
  featureKey: z.string(),
  note: z.string().nullable().catch(null),
});

export type AiRouteHistoryRow = z.infer<typeof aiRouteHistoryRowSchema>;

// ------------------------------------------------------------
// Feature 詳細
// ------------------------------------------------------------
export const aiFeatureDetailSchema = z.object({
  featureKey: z.string(),
  mode: z.enum(AI_MODES).catch('disabled'),
  primaryProvider: z.string().nullable().catch(null),
  primaryModel: z.string().nullable().catch(null),
  fallbackEnabled: z.boolean().catch(false),
  fallbackProvider: z.string().nullable().catch(null),
  fallbackModel: z.string().nullable().catch(null),
  timeoutMs: z.number().catch(15000),
  maxProviderAttempts: z.number().catch(1),
  version: z.number().catch(1),
  supportsMock: z.boolean().catch(false),
  consumesCredit: z.boolean().catch(false),
  updatedAt: z.string().nullable().catch(null),
  versions: z.array(aiRouteVersionSchema).catch([]),
  health: z.array(aiHealthRowSchema).catch([]),
});

export type AiFeatureDetail = z.infer<typeof aiFeatureDetailSchema>;

// ------------------------------------------------------------
// Model Catalog
// ------------------------------------------------------------
export const aiModelSchema = z.object({
  id: z.string(),
  providerKey: z.string(),
  modelKey: z.string(),
  displayName: z.string().nullable().catch(null),
  capabilities: z.array(z.string()).catch([]),
  lifecycleStatus: z.string().catch('unverified'),
  isSelectable: z.boolean().catch(false),
  maxInputTokens: z.number().nullable().catch(null),
  maxOutputTokens: z.number().nullable().catch(null),
  /// 価格の実値は返さない。設定済みかどうかだけ。
  pricingConfigured: z.boolean().catch(false),
  pricingCurrency: z.string().nullable().catch(null),
  pricingEffectiveAt: z.string().nullable().catch(null),
  verifiedAt: z.string().nullable().catch(null),
  lastHealthStatus: z.string().nullable().catch(null),
  lastHealthAt: z.string().nullable().catch(null),
});

export type AiModel = z.infer<typeof aiModelSchema>;

// ------------------------------------------------------------
// 書き込み結果
// ------------------------------------------------------------
export const aiModeResultSchema = z.object({
  mode: z.string(),
  version: z.number(),
});

export type AiModeResult = z.infer<typeof aiModeResultSchema>;

export const aiDisableAllResultSchema = z.object({
  disabledCount: z.number(),
});

export type AiDisableAllResult = z.infer<typeof aiDisableAllResultSchema>;

export const aiRoutePreviewSchema = z.object({
  featureKey: z.string(),
  currentVersion: z.number(),
  before: aiRouteConfigSchema,
  after: aiRouteConfigSchema,
  issues: z.array(z.string()).catch([]),
  canPublish: z.boolean().catch(false),
});

export type AiRoutePreview = z.infer<typeof aiRoutePreviewSchema>;

export const aiPublishResultSchema = z.object({
  version: z.number(),
  mode: z.string().nullable().catch(null),
  restoredFrom: z.number().nullable().catch(null),
});

export type AiPublishResult = z.infer<typeof aiPublishResultSchema>;

/// Model 系の書き込み結果。実値の Pricing は返らない。
export const aiModelMutationResultSchema = z.object({
  id: z.string().nullable().catch(null),
  lifecycleStatus: z.string().nullable().catch(null),
  pricingConfigured: z.boolean().nullable().catch(null),
});

export type AiModelMutationResult = z.infer<typeof aiModelMutationResultSchema>;

// ------------------------------------------------------------
// Health 実行（Edge Function 応答）
// ------------------------------------------------------------
export const aiHealthCheckResultSchema = z.object({
  featureKey: z.string(),
  checkType: z.enum(AI_CHECK_TYPES).catch('metadata'),
  provider: z.string(),
  model: z.string(),
  status: z.string(),
  apiKeyConfigured: z.boolean().catch(false),
  modelFound: z.boolean().catch(false),
  supportsGenerateContent: z.boolean().catch(false),
  smokeTestOk: z.boolean().nullable().catch(null),
  latencyMs: z.number().nullable().catch(null),
  reason: z.string().nullable().catch(null),
  checkedAt: z.string().nullable().catch(null),
});

export type AiHealthCheckResult = z.infer<typeof aiHealthCheckResultSchema>;
