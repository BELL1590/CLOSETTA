/// 障害・メンテナンスの型定義（Phase OPS-4）。
///
/// 対応: supabase/migrations/0034_ops_incident_status.sql

export const INCIDENT_SEVERITIES = [
  'maintenance',
  'minor',
  'major',
  'critical',
] as const;

export type IncidentSeverity = (typeof INCIDENT_SEVERITIES)[number];

export const INCIDENT_SEVERITY_LABELS: Record<IncidentSeverity, string> = {
  maintenance: 'メンテナンス',
  minor: '軽微',
  major: '重大',
  critical: '致命的',
};

export const INCIDENT_STATUSES = [
  'draft',
  'scheduled',
  'investigating',
  'identified',
  'monitoring',
  'resolved',
  'cancelled',
] as const;

export type IncidentStatus = (typeof INCIDENT_STATUSES)[number];

export const INCIDENT_STATUS_LABELS: Record<IncidentStatus, string> = {
  draft: '下書き',
  scheduled: '予定',
  investigating: '調査中',
  identified: '原因特定',
  monitoring: '経過観察',
  resolved: '解決済み',
  cancelled: '取消',
};

export const INCIDENT_VISIBILITIES = ['internal', 'public'] as const;
export type IncidentVisibility = (typeof INCIDENT_VISIBILITIES)[number];

export const INCIDENT_VISIBILITY_LABELS: Record<IncidentVisibility, string> = {
  internal: '社内のみ',
  public: '利用者へ公開',
};

export const INCIDENT_TYPES = [
  'incident',
  'maintenance',
  'degraded_performance',
] as const;

export type IncidentType = (typeof INCIDENT_TYPES)[number];

export const INCIDENT_TYPE_LABELS: Record<IncidentType, string> = {
  incident: '障害',
  maintenance: 'メンテナンス',
  degraded_performance: '性能低下',
};

export const COMPONENT_IMPACTS = [
  'operational',
  'degraded',
  'partial_outage',
  'major_outage',
  'maintenance',
] as const;

export type ComponentImpact = (typeof COMPONENT_IMPACTS)[number];

export const COMPONENT_IMPACT_LABELS: Record<ComponentImpact, string> = {
  operational: '正常',
  degraded: '低下',
  partial_outage: '一部停止',
  major_outage: '停止',
  maintenance: 'メンテナンス',
};

/// 許可された状態遷移（DB の incident_transition_allowed と同じ表）。
/// UI の選択肢を絞るためのもので、最終判定は DB が行う。
export const ALLOWED_INCIDENT_TRANSITIONS: Record<
  IncidentStatus,
  IncidentStatus[]
> = {
  draft: ['investigating', 'scheduled', 'cancelled'],
  scheduled: ['investigating', 'cancelled', 'resolved'],
  investigating: ['identified', 'monitoring', 'resolved', 'cancelled'],
  identified: ['investigating', 'monitoring', 'resolved'],
  monitoring: ['investigating', 'resolved'],
  // 再発は明示確認（「再発」と入力）を必須にする。
  resolved: ['investigating'],
  cancelled: ['draft'],
};

export const MAX_TITLE_LENGTH = 120;
export const MAX_SUMMARY_LENGTH = 500;
export const MAX_PUBLIC_MESSAGE_LENGTH = 2000;
export const MAX_INTERNAL_NOTE_LENGTH = 4000;
export const MAX_SCHEDULE_DAYS = 180;

/// 確認入力の文言（実装指示書 §11.5 / §11.6 / §11.7）。
export const CONFIRM_PUBLISH = '公開';
export const CONFIRM_RESOLVE = '解決';
export const CONFIRM_REOPEN = '再発';

/// 本文に HTML・画像・外部 URL が含まれていないか調べる。
/// DB の incident_assert_safe_text と同じ条件を UI 側でも先に弾く。
export type ContentViolation = 'html' | 'image' | 'external_link';

export function findContentViolations(text: string): ContentViolation[] {
  const violations: ContentViolation[] = [];
  if (/<[A-Za-z!/]/.test(text)) violations.push('html');
  if (/!\[/.test(text)) violations.push('image');
  if (/(https?:\/\/|www\.|data:|javascript:)/i.test(text)) {
    violations.push('external_link');
  }
  return violations;
}

export const CONTENT_VIOLATION_LABELS: Record<ContentViolation, string> = {
  html: 'HTML タグは使えません',
  image: '画像は使えません',
  external_link: '外部リンク・URL は使えません',
};

/// 進行中かどうか（Banner・集計の判定に使う）。
export function isActiveStatus(status: IncidentStatus): boolean {
  return (
    status === 'investigating' ||
    status === 'identified' ||
    status === 'monitoring'
  );
}

/// メンテナンス期間の妥当性（start < end / 最大 180 日先）。
export function validateSchedule(
  start: string,
  end: string,
  now: Date = new Date(),
): 'ok' | 'incomplete' | 'order' | 'too_far' {
  if (start.length === 0 && end.length === 0) return 'ok';
  if (start.length === 0 || end.length === 0) return 'incomplete';
  const startAt = new Date(start).getTime();
  const endAt = new Date(end).getTime();
  if (Number.isNaN(startAt) || Number.isNaN(endAt)) return 'incomplete';
  if (startAt >= endAt) return 'order';
  const limit = now.getTime() + MAX_SCHEDULE_DAYS * 24 * 60 * 60 * 1000;
  if (startAt > limit) return 'too_far';
  return 'ok';
}

/// 予定終了を過ぎているか（Ops の「超過」表示に使う。自動解決はしない）。
export function isScheduleOverdue(
  scheduledEndAt: string | null,
  status: IncidentStatus,
  now: Date = new Date(),
): boolean {
  if (scheduledEndAt === null) return false;
  if (status === 'resolved' || status === 'cancelled') return false;
  const end = new Date(scheduledEndAt).getTime();
  if (Number.isNaN(end)) return false;
  return end < now.getTime();
}
