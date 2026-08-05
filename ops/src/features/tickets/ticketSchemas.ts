import { z } from 'zod';

import {
  TICKET_CATEGORIES,
  TICKET_PRIORITIES,
  TICKET_SOURCES,
  TICKET_STATUSES,
} from './ticketTypes';

/// 外部応答はすべてここで検証してから UI へ渡す。

export const ticketSummarySchema = z.object({
  newCount: z.number(),
  waitingForSupportCount: z.number(),
  waitingForUserCount: z.number(),
  slaBreachedCount: z.number(),
  urgentCount: z.number(),
  unassignedCount: z.number(),
  createdTodayCount: z.number(),
  firstRespondedTodayCount: z.number(),
  resolvedTodayCount: z.number(),
  generatedAt: z.string(),
});

export type TicketSummary = z.infer<typeof ticketSummarySchema>;

/// 一覧行。メール全文・User ID は含めない（RLS の SELECT でも取得しない）。
export const ticketRowSchema = z.object({
  id: z.string(),
  public_id: z.string(),
  subject: z.string(),
  status: z.enum(TICKET_STATUSES).catch('new'),
  priority: z.enum(TICKET_PRIORITIES).catch('normal'),
  category: z.enum(TICKET_CATEGORIES).catch('other'),
  source: z.enum(TICKET_SOURCES).catch('app_guest'),
  assigned_admin_id: z.string().nullable(),
  unread_by_admin: z.boolean(),
  first_response_due_at: z.string().nullable(),
  first_responded_at: z.string().nullable(),
  last_message_at: z.string().nullable(),
  created_at: z.string(),
  updated_at: z.string(),
});

export type TicketRow = z.infer<typeof ticketRowSchema>;

/// 詳細（RPC）。contactEmailMasked のみでメール全文は返らない。
export const ticketDetailSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  subject: z.string(),
  category: z.enum(TICKET_CATEGORIES).catch('other'),
  status: z.enum(TICKET_STATUSES).catch('new'),
  priority: z.enum(TICKET_PRIORITIES).catch('normal'),
  source: z.enum(TICKET_SOURCES).catch('app_guest'),
  platform: z.string().nullable(),
  appVersion: z.string().nullable(),
  locale: z.string(),
  assignedAdminId: z.string().nullable(),
  contactEmailMasked: z.string().nullable(),
  hasUser: z.boolean(),
  unreadByAdmin: z.boolean(),
  isSpam: z.boolean(),
  firstResponseDueAt: z.string().nullable(),
  resolutionDueAt: z.string().nullable(),
  firstRespondedAt: z.string().nullable(),
  resolvedAt: z.string().nullable(),
  closedAt: z.string().nullable(),
  lastMessageAt: z.string().nullable(),
  createdAt: z.string(),
  /// Optimistic Lock の基準値。
  updatedAt: z.string(),
  labelKeys: z.array(z.string()),
});

export type TicketDetail = z.infer<typeof ticketDetailSchema>;

export const ticketMessageSchema = z.object({
  id: z.string(),
  sender_type: z.enum(['user', 'admin', 'system']).catch('system'),
  body: z.string(),
  created_at: z.string(),
});

export type TicketMessage = z.infer<typeof ticketMessageSchema>;

export const ticketNoteSchema = z.object({
  id: z.string(),
  author_admin_id: z.string(),
  body: z.string(),
  created_at: z.string(),
});

export type TicketNote = z.infer<typeof ticketNoteSchema>;

export const ticketEventSchema = z.object({
  id: z.string(),
  event_type: z.string(),
  actor_type: z.string(),
  actor_admin_id: z.string().nullable(),
  metadata: z.record(z.string(), z.unknown()).catch({}),
  created_at: z.string(),
});

export type TicketEvent = z.infer<typeof ticketEventSchema>;

export const ticketLabelSchema = z.object({
  id: z.string(),
  label_key: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  is_active: z.boolean(),
});

export type TicketLabel = z.infer<typeof ticketLabelSchema>;

export const ticketMacroSchema = z.object({
  id: z.string(),
  name: z.string(),
  category: z.string().nullable(),
  subject_template: z.string().nullable(),
  body_template: z.string(),
  is_active: z.boolean(),
  updated_at: z.string(),
});

export type TicketMacro = z.infer<typeof ticketMacroSchema>;

export const replyResultSchema = z.object({
  duplicate: z.boolean(),
  status: z.enum(TICKET_STATUSES).catch('waiting_for_user'),
});

export const statusResultSchema = z.object({
  status: z.enum(TICKET_STATUSES).catch('open'),
});

export const priorityResultSchema = z.object({
  priority: z.enum(TICKET_PRIORITIES).catch('normal'),
});

export const assignResultSchema = z.object({
  assignedAdminId: z.string().nullable(),
});

export const labelsResultSchema = z.object({
  count: z.number(),
});

// ------------------------------------------------------------
// 通知・未読（Phase OPS-3.1）
//
// Push Token・Guest Token・メール全文は **そもそも返ってこない**。
// ------------------------------------------------------------

export const ticketNotificationStateSchema = z.object({
  ticketId: z.string(),
  adminUnreadCount: z.number().catch(0),
  hasUser: z.boolean().catch(false),
  notificationStatus: z.string().nullable().catch(null),
  lastFailureCode: z.string().nullable().catch(null),
});

export type TicketNotificationState = z.infer<
  typeof ticketNotificationStateSchema
>;

export const ticketNotificationDetailSchema = z.object({
  ticketId: z.string(),
  hasUser: z.boolean().catch(false),
  adminUnreadCount: z.number().catch(0),
  userUnreadCount: z.number().catch(0),
  notificationStatus: z.string().nullable().catch(null),
  notificationChannel: z.string().nullable().catch(null),
  notificationAttemptCount: z.number().nullable().catch(null),
  notificationErrorCode: z.string().nullable().catch(null),
  notificationUpdatedAt: z.string().nullable().catch(null),
  pendingCount: z.number().catch(0),
  failedCount: z.number().catch(0),
});

export type TicketNotificationDetail = z.infer<
  typeof ticketNotificationDetailSchema
>;

export const notificationOutboxSummarySchema = z.object({
  pending: z.number().catch(0),
  processing: z.number().catch(0),
  sent: z.number().catch(0),
  failed: z.number().catch(0),
  skipped: z.number().catch(0),
  generatedAt: z.string(),
});

export type NotificationOutboxSummary = z.infer<
  typeof notificationOutboxSummarySchema
>;

/// Push Job（notification_jobs）の終端状態（Phase OPS-4 §1）。
/// Outbox の状態とは別物として分離表示する。
export const ticketPushJobStateSchema = z.object({
  ticketId: z.string(),
  queued: z.number().catch(0),
  sending: z.number().catch(0),
  sent: z.number().catch(0),
  skipped: z.number().catch(0),
  failed: z.number().catch(0),
  retry: z.number().catch(0),
  cancelled: z.number().catch(0),
  latestStatus: z.string().nullable().catch(null),
  latestErrorCode: z.string().nullable().catch(null),
});

export type TicketPushJobState = z.infer<typeof ticketPushJobStateSchema>;
