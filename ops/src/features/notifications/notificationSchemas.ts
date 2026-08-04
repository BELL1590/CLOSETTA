import { z } from 'zod';

import {
  AUDIENCE_PLANS,
  AUDIENCE_PLATFORMS,
  BROADCAST_STATUSES,
  DEEP_LINK_PRESETS,
} from './notificationTypes';

/// 外部（RPC / Edge Function）応答はすべてここで検証してから UI へ渡す。
/// 想定外の形・想定外の値を画面へ流さない。

export const notificationSummarySchema = z.object({
  broadcastCount24h: z.number(),
  queuedCount: z.number(),
  processingCount: z.number(),
  scheduledCount: z.number(),
  failedCount24h: z.number(),
  sentCount24h: z.number(),
  invalidTokenCount: z.number(),
  generatedAt: z.string(),
});

export type NotificationSummary = z.infer<typeof notificationSummarySchema>;

const audienceConfigSchema = z
  .object({
    plan: z.enum(AUDIENCE_PLANS).catch('all'),
    platform: z.enum(AUDIENCE_PLATFORMS).catch('all'),
    appVersion: z.string().nullable().catch(null),
  })
  .partial()
  .transform((value) => ({
    plan: value.plan ?? 'all',
    platform: value.platform ?? 'all',
    appVersion: value.appVersion ?? null,
  }));

/// 一覧行。本文（body）は一覧では取得しない。
export const broadcastRowSchema = z.object({
  id: z.string(),
  title: z.string(),
  status: z.enum(BROADCAST_STATUSES).catch('queued'),
  audience: z.string().nullable(),
  audience_config: audienceConfigSchema.nullable(),
  scheduled_for: z.string().nullable(),
  created_at: z.string(),
  created_by: z.string().nullable(),
  target_count: z.number(),
  queued_count: z.number(),
  sent_count: z.number(),
  failed_count: z.number(),
  skipped_count: z.number(),
  cancelled_at: z.string().nullable(),
});

export type BroadcastRow = z.infer<typeof broadcastRowSchema>;

/// 詳細。ここでだけ本文を取得する。
export const broadcastDetailSchema = broadcastRowSchema.extend({
  body: z.string(),
  route: z.string().nullable(),
  started_at: z.string().nullable(),
  completed_at: z.string().nullable(),
  cancelled_by: z.string().nullable(),
});

export type BroadcastDetail = z.infer<typeof broadcastDetailSchema>;

/// dryRun の応答。件数のみ（User ID / メール / Token は含まない）。
export const previewResultSchema = z.object({
  success: z.boolean(),
  targetUserCount: z.number(),
  targetDeviceCount: z.number(),
  settingsExcludedCount: z.number().catch(0),
  invalidTokenCount: z.number().catch(0),
  conditionExcludedCount: z.number().catch(0),
});

export type PreviewResult = z.infer<typeof previewResultSchema>;

export const testSendResultSchema = z.object({
  success: z.boolean(),
  targetCount: z.number(),
  sentCount: z.number(),
  failedCount: z.number(),
});

export type TestSendResult = z.infer<typeof testSendResultSchema>;

export const queueResultSchema = z.object({
  success: z.boolean(),
  broadcastId: z.string(),
  targetUserCount: z.number(),
  targetDeviceCount: z.number(),
  scheduledFor: z.string().nullable().catch(null),
  scheduled: z.boolean().catch(false),
  duplicate: z.boolean().catch(false),
});

export type QueueResult = z.infer<typeof queueResultSchema>;

export const cancelResultSchema = z.object({
  success: z.boolean(),
  broadcastId: z.string(),
  cancelledJobCount: z.number(),
  partiallySent: z.boolean(),
  sentCountAtCancel: z.number().catch(0),
});

export type CancelResult = z.infer<typeof cancelResultSchema>;

/// 送信前の入力検証（クライアント側の一次検証。最終判定はサーバー）。
export const broadcastInputSchema = z.object({
  title: z.string().trim().min(1).max(60),
  body: z.string().trim().min(1).max(200),
  deepLink: z.enum(DEEP_LINK_PRESETS),
  audience: z.object({
    plan: z.enum(AUDIENCE_PLANS),
    platform: z.enum(AUDIENCE_PLATFORMS),
    appVersion: z
      .string()
      .regex(/^[0-9A-Za-z._+-]{1,20}$/)
      .nullable(),
  }),
  scheduledFor: z.string().nullable(),
});

export type BroadcastInput = z.infer<typeof broadcastInputSchema>;
