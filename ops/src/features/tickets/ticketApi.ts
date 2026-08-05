import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  assignResultSchema,
  labelsResultSchema,
  priorityResultSchema,
  replyResultSchema,
  statusResultSchema,
  ticketDetailSchema,
  ticketEventSchema,
  ticketLabelSchema,
  ticketMacroSchema,
  ticketMessageSchema,
  ticketNoteSchema,
  ticketNotificationDetailSchema,
  ticketNotificationStateSchema,
  ticketPushJobStateSchema,
  notificationOutboxSummarySchema,
  ticketRowSchema,
  ticketSummarySchema,
  type NotificationOutboxSummary,
  type TicketDetail,
  type TicketEvent,
  type TicketLabel,
  type TicketMacro,
  type TicketMessage,
  type TicketNote,
  type TicketNotificationDetail,
  type TicketNotificationState,
  type TicketPushJobState,
  type TicketRow,
  type TicketSummary,
} from './ticketSchemas';
import type {
  TicketCategory,
  TicketPriority,
  TicketSource,
  TicketStatus,
} from './ticketTypes';

/// 問い合わせ管理のサーバー呼び出し。
///
/// - 参照は RLS 付き SELECT（`ticket.read` + AAL2 を DB が要求する）。
/// - 書き込みは security definer RPC のみ。ブラウザから直接 UPDATE しない。
/// - 例外全文は UI へ渡さず、短いコードだけを投げる。

export type TicketErrorCode =
  | 'OPS_TICKET_FORBIDDEN'
  | 'OPS_TICKET_NOT_FOUND'
  | 'OPS_TICKET_VERSION_CONFLICT'
  | 'OPS_TICKET_INVALID_STATUS'
  | 'OPS_TICKET_ALREADY_CLOSED'
  | 'OPS_TICKET_RATE_LIMITED'
  | 'OPS_TICKET_SEND_FAILED'
  | 'OPS_TICKET_UNEXPECTED';

const TICKET_MESSAGES: Record<TicketErrorCode, string> = {
  OPS_TICKET_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_TICKET_NOT_FOUND: '対象の問い合わせが見つかりませんでした。',
  OPS_TICKET_VERSION_CONFLICT:
    '他の担当者がこの問い合わせを更新しました。最新の内容を読み込み直してください。',
  OPS_TICKET_INVALID_STATUS: 'この状態には変更できません。',
  OPS_TICKET_ALREADY_CLOSED: 'この問い合わせは既にクローズされています。',
  OPS_TICKET_RATE_LIMITED:
    '操作が集中しています。時間をおいて再度お試しください。',
  OPS_TICKET_SEND_FAILED: '送信に失敗しました。時間をおいて再度お試しください。',
  OPS_TICKET_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class TicketError extends Error {
  readonly code: TicketErrorCode;
  constructor(code: TicketErrorCode) {
    super(code);
    this.name = 'TicketError';
    this.code = code;
  }
}

export function ticketErrorMessage(code: TicketErrorCode): string {
  return TICKET_MESSAGES[code];
}

export function toTicketErrorCode(error: unknown): TicketErrorCode {
  if (error instanceof TicketError) return error.code;
  if (error === null || typeof error !== 'object') return 'OPS_TICKET_UNEXPECTED';
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error && typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('TICKET_VERSION_CONFLICT')) {
    return 'OPS_TICKET_VERSION_CONFLICT';
  }
  if (message.includes('TICKET_ALREADY_CLOSED')) return 'OPS_TICKET_ALREADY_CLOSED';
  if (message.includes('TICKET_INVALID_STATUS')) return 'OPS_TICKET_INVALID_STATUS';
  if (message.includes('TICKET_RATE_LIMITED') || code === '53400' ||
      status === 429) {
    return 'OPS_TICKET_RATE_LIMITED';
  }
  if (code === '42501' || status === 401 || status === 403) {
    return 'OPS_TICKET_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') return 'OPS_TICKET_NOT_FOUND';
  if (code === '22023') return 'OPS_TICKET_INVALID_STATUS';
  return 'OPS_TICKET_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchTicketSummary(): Promise<TicketSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ticket_summary');
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = ticketSummarySchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

/// 一覧の取得列。メール・User ID は含めない。
const LIST_COLUMNS =
  'id, public_id, subject, status, priority, category, source, ' +
  'assigned_admin_id, unread_by_admin, first_response_due_at, ' +
  'first_responded_at, last_message_at, created_at, updated_at';

export type TicketQuery = {
  page: number;
  pageSize: number;
  status?: TicketStatus;
  priority?: TicketPriority;
  category?: TicketCategory;
  source?: TicketSource;
  assignedAdminId?: string;
  unassigned?: boolean;
  unreadOnly?: boolean;
  slaBreachedOnly?: boolean;
  labelKey?: string;
  keyword?: string;
  createdFrom?: string;
  createdTo?: string;
};

export async function fetchTickets(
  query: TicketQuery,
): Promise<{ rows: TicketRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const from = query.page * query.pageSize;
  const to = from + query.pageSize;

  let request = supabase
    .from('support_tickets')
    .select(LIST_COLUMNS)
    .order('last_message_at', { ascending: false, nullsFirst: false })
    .range(from, to);

  if (query.status) request = request.eq('status', query.status);
  if (query.priority) request = request.eq('priority', query.priority);
  if (query.category) request = request.eq('category', query.category);
  if (query.source) request = request.eq('source', query.source);
  if (query.assignedAdminId) {
    request = request.eq('assigned_admin_id', query.assignedAdminId);
  }
  if (query.unassigned) request = request.is('assigned_admin_id', null);
  if (query.unreadOnly) request = request.eq('unread_by_admin', true);
  if (query.slaBreachedOnly) {
    request = request
      .is('first_responded_at', null)
      .lt('first_response_due_at', new Date().toISOString());
  }
  if (query.createdFrom) request = request.gte('created_at', query.createdFrom);
  if (query.createdTo) request = request.lte('created_at', query.createdTo);
  if (query.keyword) {
    // 動的 SQL は組み立てない。public_id / subject だけを対象にする
    // （本文の全文検索は今回入れない）。
    const safe = query.keyword.replace(/[%,()]/g, '');
    if (safe.length > 0) {
      request = request.or(`public_id.ilike.%${safe}%,subject.ilike.%${safe}%`);
    }
  }

  const { data, error } = await request;
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');

  let rows = parsed.data;
  // Label 絞り込みは別テーブルのため、取得後に交差させる。
  if (query.labelKey) {
    const ids = await fetchTicketIdsByLabel(query.labelKey);
    rows = rows.filter((row) => ids.has(row.id));
  }
  return {
    rows: rows.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

async function fetchTicketIdsByLabel(labelKey: string): Promise<Set<string>> {
  const supabase = requireClient();
  const { data: labels } = await supabase
    .from('support_ticket_labels')
    .select('id')
    .eq('label_key', labelKey)
    .maybeSingle();
  if (!labels) return new Set();
  const { data } = await supabase
    .from('support_ticket_label_links')
    .select('ticket_id')
    .eq('label_id', (labels as { id: string }).id);
  return new Set(
    ((data ?? []) as { ticket_id: string }[]).map((r) => r.ticket_id),
  );
}

export async function fetchTicketDetail(ticketId: string): Promise<TicketDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ticket_detail', {
    p_ticket_id: ticketId,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = ticketDetailSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_NOT_FOUND');
  return parsed.data;
}

export async function fetchTicketMessages(
  ticketId: string,
): Promise<TicketMessage[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('support_ticket_messages')
    .select('id, sender_type, body, created_at')
    .eq('ticket_id', ticketId)
    .order('created_at', { ascending: true });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketMessageSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function fetchTicketNotes(ticketId: string): Promise<TicketNote[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('support_ticket_internal_notes')
    .select('id, author_admin_id, body, created_at')
    .eq('ticket_id', ticketId)
    .order('created_at', { ascending: false });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketNoteSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function fetchTicketEvents(ticketId: string): Promise<TicketEvent[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('support_ticket_events')
    .select('id, event_type, actor_type, actor_admin_id, metadata, created_at')
    .eq('ticket_id', ticketId)
    .order('created_at', { ascending: false });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketEventSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function fetchTicketLabels(): Promise<TicketLabel[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('support_ticket_labels')
    .select('id, label_key, name, description, is_active')
    .order('label_key', { ascending: true });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketLabelSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function fetchTicketMacros(): Promise<TicketMacro[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('support_ticket_macros')
    .select('id, name, category, subject_template, body_template, is_active, updated_at')
    .order('name', { ascending: true });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketMacroSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

/// 一覧行に添える未読・通知状態（Phase OPS-3.1）。
///
/// Outbox テーブルはブラウザから SELECT できない。集計 RPC だけを使う。
export async function fetchTicketNotificationStates(
  ticketIds: string[],
): Promise<Map<string, TicketNotificationState>> {
  if (ticketIds.length === 0) return new Map();
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(
    'get_ops_ticket_notification_states',
    { p_ticket_ids: ticketIds },
  );
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = z.array(ticketNotificationStateSchema).safeParse(data ?? []);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return new Map(parsed.data.map((row) => [row.ticketId, row]));
}

/// 詳細画面の未読・通知状態（Phase OPS-3.1）。
export async function fetchTicketNotificationDetail(
  ticketId: string,
): Promise<TicketNotificationDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(
    'get_ops_ticket_notification_detail',
    { p_ticket_id: ticketId },
  );
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = ticketNotificationDetailSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

/// Push Job（notification_jobs）の終端状態（Phase OPS-4 §1）。
///
/// Outbox の `sent` は「Job を作れた」まで。ここでは実際の送信ジョブ側の
/// 状態を **別物として** 取得し、画面で分離表示する。
export async function fetchTicketPushJobState(
  ticketId: string,
): Promise<TicketPushJobState> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_ticket_push_job_state', {
    p_ticket_id: ticketId,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = ticketPushJobStateSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

/// 通知 Outbox の全体状況（Phase OPS-3.1）。
export async function fetchNotificationOutboxSummary(): Promise<
  NotificationOutboxSummary
> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(
    'get_ops_notification_outbox_summary',
  );
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = notificationOutboxSummarySchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 書き込み（security definer RPC・Optimistic Lock）
// ------------------------------------------------------------

/// 運営側の既読化（Phase OPS-3.1）。
/// 監査ログには入れない（閲覧は日常操作のため）。
export async function markOpsTicketRead(ticketId: string): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('mark_ops_ticket_read', {
    p_ticket_id: ticketId,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
}

export async function postTicketReply(params: {
  ticketId: string;
  body: string;
  clientMessageId: string;
  expectedUpdatedAt: string;
}): Promise<z.infer<typeof replyResultSchema>> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('post_ops_ticket_reply', {
    p_ticket_id: params.ticketId,
    p_body: params.body,
    p_client_message_id: params.clientMessageId,
    p_expected_updated_at: params.expectedUpdatedAt,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = replyResultSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_SEND_FAILED');
  return parsed.data;
}

export async function addInternalNote(
  ticketId: string,
  body: string,
): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('add_ops_ticket_internal_note', {
    p_ticket_id: ticketId,
    p_body: body,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
}

export async function updateTicketStatus(params: {
  ticketId: string;
  status: TicketStatus;
  expectedUpdatedAt: string;
}) {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('update_ops_ticket_status', {
    p_ticket_id: params.ticketId,
    p_status: params.status,
    p_expected_updated_at: params.expectedUpdatedAt,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = statusResultSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function updateTicketPriority(params: {
  ticketId: string;
  priority: TicketPriority;
  expectedUpdatedAt: string;
}) {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('update_ops_ticket_priority', {
    p_ticket_id: params.ticketId,
    p_priority: params.priority,
    p_expected_updated_at: params.expectedUpdatedAt,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = priorityResultSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function assignTicket(params: {
  ticketId: string;
  adminId: string | null;
  expectedUpdatedAt: string;
}) {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('assign_ops_ticket', {
    p_ticket_id: params.ticketId,
    p_admin_id: params.adminId,
    p_expected_updated_at: params.expectedUpdatedAt,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = assignResultSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function setTicketLabels(params: {
  ticketId: string;
  labelKeys: string[];
  expectedUpdatedAt: string;
}) {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('set_ops_ticket_labels', {
    p_ticket_id: params.ticketId,
    p_label_keys: params.labelKeys,
    p_expected_updated_at: params.expectedUpdatedAt,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  const parsed = labelsResultSchema.safeParse(data);
  if (!parsed.success) throw new TicketError('OPS_TICKET_UNEXPECTED');
  return parsed.data;
}

export async function saveTicketMacro(input: {
  macroId: string | null;
  name: string;
  category: string;
  subjectTemplate: string;
  bodyTemplate: string;
  isActive: boolean;
}): Promise<string> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('save_ops_ticket_macro', {
    p_macro_id: input.macroId,
    p_name: input.name,
    p_category: input.category,
    p_subject_template: input.subjectTemplate,
    p_body_template: input.bodyTemplate,
    p_is_active: input.isActive,
  });
  if (error) throw new TicketError(toTicketErrorCode(error));
  return String(data ?? '');
}
