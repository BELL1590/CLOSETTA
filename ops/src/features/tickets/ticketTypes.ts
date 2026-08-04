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
