/// 通知センターの型定義。
///
/// 対応する DB / Edge Function:
///   supabase/migrations/0029_ops_notification_center.sql
///   supabase/functions/enqueue-admin-broadcast-notification/index.ts
///   supabase/functions/send-admin-test-notification/index.ts
///   supabase/functions/cancel-admin-broadcast-notification/index.ts

/// Deep Link プリセット（allowlist）。任意URLは扱わない。
/// Flutter 側の `kPushRouteAllowlist` と対応する route のみ。
export const DEEP_LINK_PRESETS = [
  'none',
  'home',
  'closet',
  'wear_log',
  'notification_settings',
] as const;

export type DeepLinkPreset = (typeof DEEP_LINK_PRESETS)[number];

export const DEEP_LINK_LABELS: Record<DeepLinkPreset, string> = {
  none: '遷移しない',
  home: 'ホーム',
  closet: 'クローゼット',
  wear_log: '着用記録',
  notification_settings: '設定',
};

/// UI 表示用の実 route（Edge Function 側が最終決定する。表示の参考値）。
export const DEEP_LINK_ROUTES: Record<DeepLinkPreset, string> = {
  none: '',
  home: '/home',
  closet: '/closet',
  wear_log: '/wear-log',
  notification_settings: '/settings',
};

export const AUDIENCE_PLANS = ['all', 'free', 'premium'] as const;
export type AudiencePlan = (typeof AUDIENCE_PLANS)[number];

export const AUDIENCE_PLATFORMS = ['all', 'android', 'ios'] as const;
export type AudiencePlatform = (typeof AUDIENCE_PLATFORMS)[number];

export const PLAN_LABELS: Record<AudiencePlan, string> = {
  all: 'すべて',
  free: 'Free',
  premium: 'Premium',
};

export const PLATFORM_LABELS: Record<AudiencePlatform, string> = {
  all: 'すべて',
  android: 'Android',
  ios: 'iOS',
};

/// 固定 Schema の配信対象。任意 SQL・任意カラム名・任意 JSONPath は持たない。
export type AudienceConfig = {
  plan: AudiencePlan;
  platform: AudiencePlatform;
  appVersion: string | null;
};

export const DEFAULT_AUDIENCE: AudienceConfig = {
  plan: 'all',
  platform: 'all',
  appVersion: null,
};

/// キャンセル理由コード（allowlist）。自由文は送らない。
export const CANCEL_REASON_CODES = [
  'operator_cancelled',
  'content_error',
  'audience_error',
  'schedule_change',
] as const;

export type CancelReasonCode = (typeof CANCEL_REASON_CODES)[number];

export const CANCEL_REASON_LABELS: Record<CancelReasonCode, string> = {
  operator_cancelled: '運用判断による中止',
  content_error: '内容の誤り',
  audience_error: '配信対象の誤り',
  schedule_change: '配信日時の変更',
};

export const BROADCAST_STATUSES = [
  'queued',
  'processing',
  'completed',
  'partially_failed',
  'failed',
  'cancelled',
] as const;

export type BroadcastStatus = (typeof BROADCAST_STATUSES)[number];

export const BROADCAST_STATUS_LABELS: Record<BroadcastStatus, string> = {
  queued: '送信待ち',
  processing: '処理中',
  completed: '完了',
  partially_failed: '一部失敗',
  failed: '失敗',
  cancelled: 'キャンセル',
};

/// 配信の下書き（新規配信フォームの状態）。
export type BroadcastDraft = {
  title: string;
  body: string;
  deepLink: DeepLinkPreset;
  audience: AudienceConfig;
  /// `datetime-local` の値（管理者のローカル時刻）。空なら「今すぐ」。
  scheduledForLocal: string;
};

export const MAX_TITLE_LENGTH = 60;
export const MAX_BODY_LENGTH = 200;
export const MAX_SCHEDULE_DAYS_AHEAD = 90;
