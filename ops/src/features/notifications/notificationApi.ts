import { getSupabase } from '../../lib/supabase';
import {
  broadcastDetailSchema,
  broadcastRowSchema,
  cancelResultSchema,
  notificationSummarySchema,
  previewResultSchema,
  queueResultSchema,
  testSendResultSchema,
  type BroadcastDetail,
  type BroadcastInput,
  type BroadcastRow,
  type CancelResult,
  type NotificationSummary,
  type PreviewResult,
  type QueueResult,
  type TestSendResult,
} from './notificationSchemas';
import type {
  BroadcastStatus,
  CancelReasonCode,
  DeepLinkPreset,
} from './notificationTypes';
import { z } from 'zod';

/// 通知センターのサーバー呼び出し。
///
/// - Ops は anon key しか持たない。権限は RLS / has_admin_permission が決める。
/// - Edge Function の応答全文・例外全文は UI へ渡さない。短いコードだけを投げる。
/// - Push Token / メール / User ID 一覧は取得も表示もしない。

export type NotifyErrorCode =
  | 'OPS_NOTIFY_FORBIDDEN'
  | 'OPS_NOTIFY_RATE_LIMITED'
  | 'OPS_NOTIFY_NO_TARGETS'
  | 'OPS_NOTIFY_INVALID_SCHEDULE'
  | 'OPS_NOTIFY_SEND_FAILED'
  | 'OPS_NOTIFY_CANCEL_FAILED'
  | 'OPS_NOTIFY_UNEXPECTED';

const NOTIFY_MESSAGES: Record<NotifyErrorCode, string> = {
  OPS_NOTIFY_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_NOTIFY_RATE_LIMITED:
    '配信の実行間隔または上限に達しました。時間をおいて再度お試しください。',
  OPS_NOTIFY_NO_TARGETS: '条件に一致する配信対象がありません。',
  OPS_NOTIFY_INVALID_SCHEDULE: '配信日時が不正です。日時を確認してください。',
  OPS_NOTIFY_SEND_FAILED: '配信の登録に失敗しました。時間をおいて再度お試しください。',
  OPS_NOTIFY_CANCEL_FAILED: 'キャンセルに失敗しました。時間をおいて再度お試しください。',
  OPS_NOTIFY_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class NotifyError extends Error {
  readonly code: NotifyErrorCode;
  constructor(code: NotifyErrorCode) {
    super(code);
    this.name = 'NotifyError';
    this.code = code;
  }
}

export function notifyErrorMessage(code: NotifyErrorCode): string {
  return NOTIFY_MESSAGES[code];
}

/// 例外・応答を、外へ出してよい短いコードへ落とす（本文は捨てる）。
export function toNotifyErrorCode(error: unknown): NotifyErrorCode {
  if (error instanceof NotifyError) return error.code;
  if (error === null || typeof error !== 'object') return 'OPS_NOTIFY_UNEXPECTED';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  if (code === '42501' || status === 401 || status === 403) {
    return 'OPS_NOTIFY_FORBIDDEN';
  }
  if (status === 429) return 'OPS_NOTIFY_RATE_LIMITED';
  return 'OPS_NOTIFY_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return supabase;
}

/// Edge Function の応答本文から、公開してよいエラーコードだけを取り出す。
function mapFunctionError(
  body: unknown,
  fallback: NotifyErrorCode,
): NotifyErrorCode {
  const parsed = z
    .object({ code: z.string().optional() })
    .safeParse(body ?? {});
  const code = parsed.success ? (parsed.data.code ?? '') : '';
  switch (code) {
    case 'FORBIDDEN':
      return 'OPS_NOTIFY_FORBIDDEN';
    case 'RATE_LIMITED':
      return 'OPS_NOTIFY_RATE_LIMITED';
    case 'NO_TARGETS':
      return 'OPS_NOTIFY_NO_TARGETS';
    case 'INVALID_SCHEDULE':
      return 'OPS_NOTIFY_INVALID_SCHEDULE';
    case 'CANCEL_FAILED':
    case 'NOT_CANCELLABLE':
    case 'NOT_FOUND':
      return 'OPS_NOTIFY_CANCEL_FAILED';
    default:
      return fallback;
  }
}

type InvokeOutcome = { data: unknown } | { errorCode: NotifyErrorCode };

/// Edge Function を呼び、応答本文は zod 検証前に UI へ渡さない。
async function invokeFunction(
  name: string,
  body: Record<string, unknown>,
  fallback: NotifyErrorCode,
): Promise<InvokeOutcome> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(name, { body });
  if (error) {
    // FunctionsHttpError は応答本文を context に持つ。code だけを見る。
    let payload: unknown = null;
    const context = (error as { context?: unknown }).context;
    if (context instanceof Response) {
      try {
        payload = await context.clone().json();
      } catch {
        payload = null;
      }
    }
    return { errorCode: mapFunctionError(payload, fallback) };
  }
  // 200 でも body に error/code が入る経路があるため確認する。
  const asError = z
    .object({ error: z.string(), code: z.string().optional() })
    .safeParse(data);
  if (asError.success) {
    return { errorCode: mapFunctionError(data, fallback) };
  }
  return { data };
}

// ------------------------------------------------------------
// 概要
// ------------------------------------------------------------

export async function fetchNotificationSummary(): Promise<NotificationSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_notification_summary');
  if (error) throw new NotifyError(toNotifyErrorCode(error));
  const parsed = notificationSummarySchema.safeParse(data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 配信履歴
// ------------------------------------------------------------

export type BroadcastQuery = {
  page: number;
  pageSize: number;
  status?: BroadcastStatus;
  createdFrom?: string;
  createdTo?: string;
  scheduledFrom?: string;
  scheduledTo?: string;
  createdBy?: string;
};

const LIST_COLUMNS =
  'id, title, status, audience, audience_config, scheduled_for, created_at, ' +
  'created_by, target_count, queued_count, sent_count, failed_count, ' +
  'skipped_count, cancelled_at';

export async function fetchBroadcasts(
  query: BroadcastQuery,
): Promise<{ rows: BroadcastRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const from = query.page * query.pageSize;
  // 1 件多く取って「次ページあり」を判定する（総件数は取らない）。
  const to = from + query.pageSize;

  let request = supabase
    .from('notification_broadcasts')
    .select(LIST_COLUMNS)
    .order('created_at', { ascending: false })
    .range(from, to);

  if (query.status) request = request.eq('status', query.status);
  if (query.createdBy) request = request.eq('created_by', query.createdBy);
  if (query.createdFrom) request = request.gte('created_at', query.createdFrom);
  if (query.createdTo) request = request.lte('created_at', query.createdTo);
  if (query.scheduledFrom) {
    request = request.gte('scheduled_for', query.scheduledFrom);
  }
  if (query.scheduledTo) {
    request = request.lte('scheduled_for', query.scheduledTo);
  }

  const { data, error } = await request;
  if (error) throw new NotifyError(toNotifyErrorCode(error));
  const parsed = z.array(broadcastRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchBroadcastDetail(id: string): Promise<BroadcastDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('notification_broadcasts')
    .select(`${LIST_COLUMNS}, body, route, started_at, completed_at, cancelled_by`)
    .eq('id', id)
    .maybeSingle();
  if (error) throw new NotifyError(toNotifyErrorCode(error));
  const parsed = broadcastDetailSchema.safeParse(data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// dryRun / テスト送信 / 本配信 / キャンセル
// ------------------------------------------------------------

export async function previewBroadcast(
  input: BroadcastInput,
): Promise<PreviewResult> {
  const outcome = await invokeFunction(
    'enqueue-admin-broadcast-notification',
    {
      dryRun: true,
      title: input.title,
      body: input.body,
      deepLink: input.deepLink,
      audience: input.audience,
      scheduledFor: input.scheduledFor,
    },
    'OPS_NOTIFY_UNEXPECTED',
  );
  if ('errorCode' in outcome) throw new NotifyError(outcome.errorCode);
  const parsed = previewResultSchema.safeParse(outcome.data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return parsed.data;
}

export async function sendTestNotification(input: {
  title: string;
  body: string;
  deepLink: DeepLinkPreset;
}): Promise<TestSendResult> {
  const outcome = await invokeFunction(
    'send-admin-test-notification',
    { title: input.title, body: input.body, deepLink: input.deepLink },
    'OPS_NOTIFY_SEND_FAILED',
  );
  if ('errorCode' in outcome) throw new NotifyError(outcome.errorCode);
  const parsed = testSendResultSchema.safeParse(outcome.data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return parsed.data;
}

export async function queueBroadcast(
  input: BroadcastInput,
  idempotencyKey: string,
): Promise<QueueResult> {
  const outcome = await invokeFunction(
    'enqueue-admin-broadcast-notification',
    {
      dryRun: false,
      title: input.title,
      body: input.body,
      deepLink: input.deepLink,
      audience: input.audience,
      scheduledFor: input.scheduledFor,
      idempotencyKey,
    },
    'OPS_NOTIFY_SEND_FAILED',
  );
  if ('errorCode' in outcome) throw new NotifyError(outcome.errorCode);
  const parsed = queueResultSchema.safeParse(outcome.data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_UNEXPECTED');
  return parsed.data;
}

export async function cancelBroadcast(
  broadcastId: string,
  reasonCode: CancelReasonCode,
): Promise<CancelResult> {
  const outcome = await invokeFunction(
    'cancel-admin-broadcast-notification',
    { broadcastId, reasonCode },
    'OPS_NOTIFY_CANCEL_FAILED',
  );
  if ('errorCode' in outcome) throw new NotifyError(outcome.errorCode);
  const parsed = cancelResultSchema.safeParse(outcome.data);
  if (!parsed.success) throw new NotifyError('OPS_NOTIFY_CANCEL_FAILED');
  return parsed.data;
}
