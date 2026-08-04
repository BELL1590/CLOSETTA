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
