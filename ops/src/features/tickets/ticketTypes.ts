/// 問い合わせチケットの型定義（Phase OPS-3）。
///
/// 対応: supabase/migrations/0032_ops_support_tickets.sql

export const TICKET_STATUSES = [
  'new',
  'open',
  'waiting_for_user',
  'waiting_for_support',
  'resolved',
  'closed',
  'spam',
] as const;

export type TicketStatus = (typeof TICKET_STATUSES)[number];

export const TICKET_STATUS_LABELS: Record<TicketStatus, string> = {
  new: '新規',
  open: '対応中',
  waiting_for_user: '利用者待ち',
  waiting_for_support: '要対応',
  resolved: '解決済み',
  closed: 'クローズ',
  spam: 'スパム',
};

export const TICKET_PRIORITIES = ['low', 'normal', 'high', 'urgent'] as const;
export type TicketPriority = (typeof TICKET_PRIORITIES)[number];

export const TICKET_PRIORITY_LABELS: Record<TicketPriority, string> = {
  low: '低',
  normal: '通常',
  high: '高',
  urgent: '緊急',
};

export const TICKET_CATEGORIES = [
  'account_auth',
  'item_registration',
  'ai_features',
  'notifications',
  'premium_billing',
  'bug',
  'privacy_deletion',
  'feedback',
  'other',
] as const;

export type TicketCategory = (typeof TICKET_CATEGORIES)[number];

export const TICKET_CATEGORY_LABELS: Record<TicketCategory, string> = {
  account_auth: 'アカウント・ログイン',
  item_registration: 'アイテム登録',
  ai_features: 'AI機能',
  notifications: '通知',
  premium_billing: 'Premium・課金',
  bug: '不具合',
  privacy_deletion: 'プライバシー・退会',
  feedback: 'ご要望',
  other: 'その他',
};

export const TICKET_SOURCES = [
  'app_authenticated',
  'app_guest',
  'email_import',
  'ops_created',
] as const;

export type TicketSource = (typeof TICKET_SOURCES)[number];

export const TICKET_SOURCE_LABELS: Record<TicketSource, string> = {
  app_authenticated: 'アプリ（ログイン済み）',
  app_guest: 'アプリ（未ログイン）',
  email_import: 'メール取込',
  ops_created: 'Ops作成',
};

/// 許可された状態遷移（DB の ticket_status_transition_allowed と同じ表）。
/// UI の選択肢を絞るためのもので、最終判定は DB が行う。
export const ALLOWED_TRANSITIONS: Record<TicketStatus, TicketStatus[]> = {
  new: ['open', 'waiting_for_user', 'waiting_for_support', 'resolved', 'spam'],
  open: ['waiting_for_user', 'waiting_for_support', 'resolved', 'closed', 'spam'],
  waiting_for_support: ['waiting_for_user', 'resolved', 'closed', 'spam'],
  waiting_for_user: ['waiting_for_support', 'resolved', 'closed', 'spam'],
  resolved: ['waiting_for_support', 'closed'],
  closed: ['waiting_for_support'],
  spam: ['open'],
};

export const MAX_REPLY_LENGTH = 5000;
export const MAX_NOTE_LENGTH = 5000;
export const MAX_MACRO_BODY_LENGTH = 5000;

/// SLA 状態（色だけで表さず、必ず文字を添える）。
export type SlaState = 'ok' | 'due_soon' | 'breached' | 'none';

export const SLA_LABELS: Record<SlaState, string> = {
  ok: '期限内',
  due_soon: 'まもなく期限',
  breached: '超過',
  none: '対象外',
};

/// 初回返信期限から SLA 状態を求める。
/// 営業時間計算は行わない（単純な経過時間）。
export function slaState(params: {
  firstResponseDueAt: string | null;
  firstRespondedAt: string | null;
  status: TicketStatus;
  now?: Date;
}): SlaState {
  const { firstResponseDueAt, firstRespondedAt, status } = params;
  if (status === 'closed' || status === 'spam' || status === 'resolved') {
    return 'none';
  }
  if (firstRespondedAt !== null) return 'none';
  if (firstResponseDueAt === null) return 'none';
  const due = new Date(firstResponseDueAt).getTime();
  if (Number.isNaN(due)) return 'none';
  const now = (params.now ?? new Date()).getTime();
  if (now > due) return 'breached';
  // 期限まで 2 時間を切ったら「まもなく期限」。
  if (due - now <= 2 * 60 * 60 * 1000) return 'due_soon';
  return 'ok';
}

/// Macro の差し込みは固定キーのみ。
/// 氏名・メール・User ID は自動で入れない（実装指示書 §5.7）。
export function applyMacroTemplate(
  template: string,
  vars: { publicId: string; appName?: string },
): string {
  return template
    .replaceAll('{{public_id}}', vars.publicId)
    .replaceAll('{{app_name}}', vars.appName ?? 'CLOSETTA');
}

// ------------------------------------------------------------
// 通知 Outbox（Phase OPS-3.1）
//
// Outbox には返信本文・Push Token・Guest Token・メールを保存していない。
// 画面に出せるのは「状態・経路・試行回数・固定エラーコード」だけ。
// ------------------------------------------------------------

export const OUTBOX_STATUSES = [
  'pending',
  'processing',
  'sent',
  'retry',
  'failed',
  'skipped',
  'cancelled',
] as const;

export type OutboxStatus = (typeof OUTBOX_STATUSES)[number];

/// Outbox の `sent` は「notification_jobs を作れた」までを意味し、
/// **端末到達を保証しない**（Phase OPS-4 §1 の表示補正）。
/// 「通知済み」「端末送信済み」「配信完了」とは表示しない。
export const OUTBOX_STATUS_LABELS: Record<OutboxStatus, string> = {
  pending: '通知待ち',
  processing: '処理中',
  sent: 'Pushキュー投入済み',
  retry: '再試行待ち',
  failed: 'Push登録失敗',
  skipped: '通知対象外',
  cancelled: '取消',
};

/// Outbox の各状態が何を保証するかの補足。UI のツールチップ・説明に使う。
export const OUTBOX_STATUS_HINTS: Record<OutboxStatus, string> = {
  pending: 'まだ送信処理へ渡していません。',
  processing: '送信処理へ渡している最中です。',
  sent: 'Push送信キューへ登録できたところまでです。端末への到達は保証しません。',
  retry: '一時的に失敗したため、時間をおいて自動で再試行します。',
  failed: 'Push送信キューへ登録できませんでした。',
  skipped: '通知経路がないため送っていません。',
  cancelled: '通知を取り消しました。',
};

export const OUTBOX_CHANNELS = ['push', 'email_pending', 'none'] as const;
export type OutboxChannel = (typeof OUTBOX_CHANNELS)[number];

export const OUTBOX_CHANNEL_LABELS: Record<OutboxChannel, string> = {
  push: 'アプリ通知',
  email_pending: 'メール（未実装）',
  none: 'なし',
};

/// Outbox のエラーコードは短い固定値のみ（例外全文は保存していない）。
export const OUTBOX_ERROR_LABELS: Record<string, string> = {
  GUEST_NOTIFICATION_UNAVAILABLE: '未ログインのため通知できません',
  ENQUEUE_FAILED: '通知の登録に失敗しました',
  NOT_PUSHABLE: '通知先がありません',
};

export function outboxErrorLabel(code: string | null): string | null {
  if (code === null || code.length === 0) return null;
  return OUTBOX_ERROR_LABELS[code] ?? code;
}

/// 一覧・詳細の通知欄に出す文字列。**色だけに頼らない。**
export function notificationStatusLabel(
  status: string | null,
  hasUser: boolean,
): string {
  if (!hasUser) return 'Guest（通知不可）';
  if (status === null || status.length === 0) return '-';
  return (OUTBOX_STATUS_LABELS as Record<string, string>)[status] ?? status;
}

// ------------------------------------------------------------
// Push Job（notification_jobs）の終端状態（Phase OPS-4 §1）
//
// Outbox の状態と Push Job の状態は **別物**。
// Push Job の `sent` も「FCM が受け付けた」までで、
// 端末に表示されたことまでは保証しない。
// ------------------------------------------------------------

export const PUSH_JOB_STATUSES = [
  'queued',
  'sending',
  'sent',
  'skipped',
  'failed',
  'retry',
  'cancelled',
] as const;

export type PushJobStatus = (typeof PUSH_JOB_STATUSES)[number];

export const PUSH_JOB_STATUS_LABELS: Record<PushJobStatus, string> = {
  queued: '送信待ち',
  sending: '送信中',
  sent: 'FCM受付済み',
  skipped: '送信対象外',
  failed: '送信失敗',
  retry: '再試行待ち',
  cancelled: '取消',
};

/// 端末到達を保証しないことを UI に必ず添える文言。
export const PUSH_DELIVERY_DISCLAIMER =
  'Push送信キューへの登録・FCMの受付までを表します。'
  + '端末に通知が表示されたことまでは確認できません。';

export function pushJobStatusLabel(status: string | null): string {
  if (status === null || status.length === 0) return '未登録';
  return (PUSH_JOB_STATUS_LABELS as Record<string, string>)[status] ?? status;
}
