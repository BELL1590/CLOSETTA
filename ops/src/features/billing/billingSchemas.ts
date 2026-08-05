import { z } from 'zod';

import {
  RECONCILE_REASONS,
  RECONCILE_STATUSES,
  REFUND_REASONS,
  REFUND_STATUSES,
  WEBHOOK_STATUSES,
} from './billingTypes';

/// 外部応答はすべてここで検証してから UI へ渡す（Phase OPS-5）。
///
/// **メール・Receipt・注文 ID 全文・User UUID・価格は
/// そもそもサーバーが返さない。** スキーマにも持たせない。

export const billingSummarySchema = z.object({
  activePremiumCount: z.number(),
  expiringWithin7DaysCount: z.number(),
  willNotRenewCount: z.number(),
  productionCount: z.number(),
  sandboxCount: z.number(),
  staleSyncCount: z.number(),
  webhookRetryCount: z.number(),
  webhookTerminalCount: z.number(),
  pendingRefundCount: z.number(),
  externalActionCount: z.number(),
  generatedAt: z.string(),
});

export type BillingSummary = z.infer<typeof billingSummarySchema>;

export const billingCustomerRowSchema = z.object({
  customerRef: z.string(),
  plan: z.string().nullable().catch(null),
  planSource: z.string().nullable().catch(null),
  subscriptionStatus: z.string().nullable().catch(null),
  store: z.string().nullable().catch(null),
  environment: z.string().nullable().catch(null),
  productId: z.string().nullable().catch(null),
  willRenew: z.boolean().nullable().catch(null),
  expiresAt: z.string().nullable().catch(null),
  billingSyncedAt: z.string().nullable().catch(null),
  differenceCodes: z.array(z.string()).catch([]),
});

export type BillingCustomerRow = z.infer<typeof billingCustomerRowSchema>;

/// 正規化済みの契約スナップショット。価格・通貨・メールは含まれない。
export const billingSnapshotSchema = z.object({
  plan: z.string().nullable().catch(null),
  planSource: z.string().nullable().catch(null),
  subscriptionStatus: z.string().nullable().catch(null),
  store: z.string().nullable().catch(null),
  environment: z.string().nullable().catch(null),
  productId: z.string().nullable().catch(null),
  entitlementId: z.string().nullable().catch(null),
  willRenew: z.boolean().nullable().catch(null),
  expiresAt: z.string().nullable().catch(null),
  billingSyncedAt: z.string().nullable().catch(null),
  lastBillingEventAt: z.string().nullable().catch(null),
});

export type BillingSnapshot = z.infer<typeof billingSnapshotSchema>;

/// Webhook 履歴。**raw app_user_id / raw body / 署名は含まれない。**
export const webhookEventSchema = z.object({
  eventType: z.string().nullable().catch(null),
  environment: z.string().nullable().catch(null),
  status: z.enum(WEBHOOK_STATUSES).catch('received'),
  attemptCount: z.number().catch(0),
  errorCode: z.string().nullable().catch(null),
  receivedAt: z.string().nullable().catch(null),
  lastAttemptAt: z.string().nullable().catch(null),
  processedAt: z.string().nullable().catch(null),
});

export type WebhookEvent = z.infer<typeof webhookEventSchema>;

export const webhookEventRowSchema = webhookEventSchema.extend({
  eventId: z.string(),
  nextAttemptAt: z.string().nullable().catch(null),
  customerRef: z.string().nullable().catch(null),
});

export type WebhookEventRow = z.infer<typeof webhookEventRowSchema>;

export const reconciliationRunSchema = z.object({
  id: z.string(),
  customerRef: z.string().nullable().catch(null),
  reasonCode: z.enum(RECONCILE_REASONS).catch('manual_check'),
  status: z.enum(RECONCILE_STATUSES).catch('queued'),
  previewOnly: z.boolean().catch(false),
  differenceCodes: z.array(z.string()).catch([]),
  providerResultCode: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
  completedAt: z.string().nullable().catch(null),
});

export type ReconciliationRun = z.infer<typeof reconciliationRunSchema>;

export const refundSummarySchema = z.object({
  publicId: z.string(),
  status: z.enum(REFUND_STATUSES).catch('draft'),
  reasonCode: z.enum(REFUND_REASONS).catch('other'),
  requestedAt: z.string().nullable().catch(null),
});

export const billingCustomerDetailSchema = z.object({
  customerRef: z.string(),
  snapshot: billingSnapshotSchema.nullable().catch(null),
  differenceCodes: z.array(z.string()).catch([]),
  webhookEvents: z.array(webhookEventSchema).catch([]),
  reconciliationRuns: z.array(reconciliationRunSchema).catch([]),
  refundRequests: z.array(refundSummarySchema).catch([]),
  linkedTicketPublicIds: z.array(z.string()).catch([]),
});

export type BillingCustomerDetail = z.infer<typeof billingCustomerDetailSchema>;

export const refundRowSchema = z.object({
  publicId: z.string(),
  customerRef: z.string().nullable().catch(null),
  status: z.enum(REFUND_STATUSES).catch('draft'),
  reasonCode: z.enum(REFUND_REASONS).catch('other'),
  store: z.string().nullable().catch(null),
  environment: z.string().nullable().catch(null),
  version: z.number().catch(1),
  requestedAt: z.string().nullable().catch(null),
  reviewedAt: z.string().nullable().catch(null),
  completedAt: z.string().nullable().catch(null),
  ticketPublicId: z.string().nullable().catch(null),
});

export type RefundRow = z.infer<typeof refundRowSchema>;

export const refundEventSchema = z.object({
  eventType: z.string(),
  fromStatus: z.string().nullable().catch(null),
  toStatus: z.string().nullable().catch(null),
  actor: z.string().nullable().catch(null),
  metadata: z.record(z.string(), z.unknown()).catch({}),
  createdAt: z.string(),
});

export type RefundEvent = z.infer<typeof refundEventSchema>;

/// 返金申請の詳細。
/// 管理者 ID は先頭 8 文字のみ、参照はマスク済みのものだけが返る。
export const refundDetailSchema = z.object({
  publicId: z.string(),
  customerRef: z.string().nullable().catch(null),
  status: z.enum(REFUND_STATUSES).catch('draft'),
  reasonCode: z.enum(REFUND_REASONS).catch('other'),
  reasonNote: z.string().nullable().catch(null),
  store: z.string().nullable().catch(null),
  productId: z.string().nullable().catch(null),
  environment: z.string().nullable().catch(null),
  externalActionCode: z.string().nullable().catch(null),
  externalReferenceMasked: z.string().nullable().catch(null),
  version: z.number(),
  requestedBy: z.string().nullable().catch(null),
  reviewedBy: z.string().nullable().catch(null),
  completedBy: z.string().nullable().catch(null),
  // 自己承認を UI 側でも弾くためのフラグ（最終判定は DB）。
  isOwnRequest: z.boolean().catch(true),
  requestedAt: z.string().nullable().catch(null),
  reviewedAt: z.string().nullable().catch(null),
  completedAt: z.string().nullable().catch(null),
  ticketPublicId: z.string().nullable().catch(null),
  // 完了後も plan は変えない。再同期後の現在状態を別に見せる。
  currentSnapshot: billingSnapshotSchema.nullable().catch(null),
  differenceCodes: z.array(z.string()).catch([]),
  events: z.array(refundEventSchema).catch([]),
});

export type RefundDetail = z.infer<typeof refundDetailSchema>;

export const refundActionResultSchema = z.object({
  status: z.string(),
  version: z.number(),
});

export const createRefundResultSchema = z.object({
  publicId: z.string(),
  version: z.number(),
});

/// 再同期の結果。Provider レスポンス全文・Receipt は含まれない。
export const reconcileResultSchema = z.object({
  runId: z.string(),
  duplicate: z.boolean().optional(),
  status: z.string().optional(),
  previewOnly: z.boolean().optional(),
  provider: z
    .object({
      subscriptionStatus: z.string().nullable().catch(null),
      store: z.string().nullable().catch(null),
      environment: z.string().nullable().catch(null),
      productId: z.string().nullable().catch(null),
      willRenew: z.boolean().nullable().catch(null),
      expiresAt: z.string().nullable().catch(null),
    })
    .nullable()
    .optional(),
  afterSnapshot: billingSnapshotSchema.nullable().optional(),
  differenceCodes: z.array(z.string()).optional(),
});

export type ReconcileResult = z.infer<typeof reconcileResultSchema>;
