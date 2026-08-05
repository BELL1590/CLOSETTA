/// 課金運用・返金申請の型定義（Phase OPS-5）。
///
/// 対応: supabase/migrations/0035_ops_billing_revenuecat.sql
///
/// **価格・通貨は保存していないため、MRR / LTV / 売上額は扱わない。**

export const WEBHOOK_STATUSES = [
  'received',
  'processing',
  'retry',
  'processed',
  'failed_terminal',
] as const;

export type WebhookStatus = (typeof WEBHOOK_STATUSES)[number];

export const WEBHOOK_STATUS_LABELS: Record<WebhookStatus, string> = {
  received: '受信済み',
  processing: '処理中',
  retry: '再処理待ち',
  processed: '処理済み',
  failed_terminal: '処理打ち切り',
};

/// 再処理できる状態か（Ops で「要対応」として目立たせる）。
export function isWebhookAttention(status: string): boolean {
  return status === 'retry' || status === 'failed_terminal';
}

export const RECONCILE_REASONS = [
  'manual_check',
  'purchase_not_reflected',
  'restore_not_reflected',
  'webhook_failure',
  'refund_followup',
  'support_request',
] as const;

export type ReconcileReason = (typeof RECONCILE_REASONS)[number];

export const RECONCILE_REASON_LABELS: Record<ReconcileReason, string> = {
  manual_check: '確認のため',
  purchase_not_reflected: '購入が反映されない',
  restore_not_reflected: '復元が反映されない',
  webhook_failure: 'Webhook の失敗',
  refund_followup: '返金後の確認',
  support_request: '問い合わせ対応',
};

export const RECONCILE_STATUSES = [
  'queued',
  'processing',
  'matched',
  'corrected',
  'no_subscription',
  'retry',
  'failed',
] as const;

export type ReconcileStatus = (typeof RECONCILE_STATUSES)[number];

export const RECONCILE_STATUS_LABELS: Record<ReconcileStatus, string> = {
  queued: '待機中',
  processing: '実行中',
  matched: '差分なし',
  corrected: '反映済み',
  no_subscription: '契約なし',
  retry: '再試行待ち',
  failed: '失敗',
};

// ------------------------------------------------------------
// 契約不整合（§5）
// ------------------------------------------------------------

export const DIFFERENCE_CODES = [
  'PLAN_PREMIUM_WITHOUT_ACTIVE_SUBSCRIPTION',
  'ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE',
  'SUBSCRIPTION_EXPIRED_BUT_PLAN_PREMIUM',
  'REVENUECAT_SOURCE_STALE',
  'WEBHOOK_FAILED_OR_RETRYING',
  'PRODUCT_ID_MISSING',
  'STORE_MISSING',
  'ENVIRONMENT_MISMATCH',
  'PLAN_SOURCE_OVERRIDE',
] as const;

export type DifferenceCode = (typeof DIFFERENCE_CODES)[number];

export const DIFFERENCE_LABELS: Record<DifferenceCode, string> = {
  PLAN_PREMIUM_WITHOUT_ACTIVE_SUBSCRIPTION: 'Premium だが契約情報がない',
  ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE: '有効な契約があるが Free',
  SUBSCRIPTION_EXPIRED_BUT_PLAN_PREMIUM: '契約が期限切れだが Premium',
  REVENUECAT_SOURCE_STALE: '同期が 7 日以上前',
  WEBHOOK_FAILED_OR_RETRYING: 'Webhook が失敗・再処理待ち',
  PRODUCT_ID_MISSING: '商品 ID が未記録',
  STORE_MISSING: 'ストアが未記録',
  ENVIRONMENT_MISMATCH: 'Sandbox の契約で Premium',
  PLAN_SOURCE_OVERRIDE: '運営付与（RevenueCat 同期の対象外）',
};

/// `PLAN_SOURCE_OVERRIDE` は不整合ではなく「そういう運用」を意味する。
/// 警告として赤く出さず、情報として扱う。
export function isOverrideCode(code: string): boolean {
  return code === 'PLAN_SOURCE_OVERRIDE';
}

export function differenceLabel(code: string): string {
  return (DIFFERENCE_LABELS as Record<string, string>)[code] ?? code;
}

/// 不整合（Override を除く）が 1 件でもあるか。
export function hasRealMismatch(codes: readonly string[]): boolean {
  return codes.some((code) => !isOverrideCode(code));
}

// ------------------------------------------------------------
// 返金申請
// ------------------------------------------------------------

export const REFUND_REASONS = [
  'duplicate_purchase',
  'accidental_purchase',
  'technical_issue',
  'service_unavailable',
  'billing_error',
  'policy_review',
  'other',
] as const;

export type RefundReason = (typeof REFUND_REASONS)[number];

export const REFUND_REASON_LABELS: Record<RefundReason, string> = {
  duplicate_purchase: '重複購入',
  accidental_purchase: '誤購入',
  technical_issue: '不具合により利用できなかった',
  service_unavailable: '障害により利用できなかった',
  billing_error: '請求の誤り',
  policy_review: 'ポリシー判断',
  other: 'その他',
};

export const REFUND_STATUSES = [
  'draft',
  'pending_review',
  'approved',
  'rejected',
  'external_action_required',
  'completed',
  'cancelled',
] as const;

export type RefundStatus = (typeof REFUND_STATUSES)[number];

export const REFUND_STATUS_LABELS: Record<RefundStatus, string> = {
  draft: '下書き',
  pending_review: '承認待ち',
  approved: '承認済み（未手続き）',
  rejected: '却下',
  external_action_required: 'ストア手続き待ち',
  completed: '手続き完了',
  cancelled: '取消',
};

/// 許可された状態遷移（DB の refund_transition_allowed と同じ表）。
export const ALLOWED_REFUND_TRANSITIONS: Record<RefundStatus, RefundStatus[]> = {
  draft: ['pending_review', 'cancelled'],
  pending_review: ['approved', 'rejected', 'cancelled'],
  approved: ['external_action_required', 'cancelled'],
  external_action_required: ['completed', 'cancelled'],
  rejected: [],
  completed: [],
  cancelled: [],
};

export const EXTERNAL_ACTION_CODES = [
  'app_store_connect',
  'play_console',
  'revenuecat_dashboard',
  'other',
] as const;

export type ExternalActionCode = (typeof EXTERNAL_ACTION_CODES)[number];

export const EXTERNAL_ACTION_LABELS: Record<ExternalActionCode, string> = {
  app_store_connect: 'App Store Connect で手続き',
  play_console: 'Google Play Console で手続き',
  revenuecat_dashboard: 'RevenueCat Dashboard で確認',
  other: 'その他の手続き',
};

/// 外部手続きの固定手順。**DB から任意 URL を受け取らない。**
export const EXTERNAL_ACTION_STEPS: Record<ExternalActionCode, string[]> = {
  app_store_connect: [
    'App Store Connect にサインインする',
    '該当の購入を「販売とトレンド」から特定する',
    'Apple の返金手続きに従って処理する',
    '完了したら、参照の末尾数桁だけをマスク済み参照として記録する',
  ],
  play_console: [
    'Google Play Console にサインインする',
    '「注文管理」から該当の注文を特定する',
    'Google の返金手続きに従って処理する',
    '完了したら、参照の末尾数桁だけをマスク済み参照として記録する',
  ],
  revenuecat_dashboard: [
    'RevenueCat Dashboard で該当 Customer を確認する',
    'ストア側の返金が反映されているかを確認する',
    '反映後、CLOSETTA Ops で「再同期」を実行する',
  ],
  other: [
    '社内の返金手順に従って処理する',
    '完了したら、参照の末尾数桁だけをマスク済み参照として記録する',
  ],
};

/// 確認入力の文言。
export const CONFIRM_APPROVE = '承認';
export const CONFIRM_COMPLETE = '完了';

export const MAX_REASON_NOTE_LENGTH = 500;
export const MAX_MASKED_REFERENCE_LENGTH = 24;

/// マスク済み参照の形式（注文 ID 全文を入れさせない）。
export const MASKED_REFERENCE_PATTERN = /^[A-Za-z0-9*-]{1,24}$/;

export function isValidMaskedReference(value: string): boolean {
  return value.length === 0 || MASKED_REFERENCE_PATTERN.test(value);
}

/// 承認できるか。**申請者本人は承認できない。**
export function canApprove(params: {
  status: string;
  isOwnRequest: boolean;
  hasApprovePermission: boolean;
}): boolean {
  if (!params.hasApprovePermission) return false;
  if (params.isOwnRequest) return false;
  return params.status === 'pending_review';
}

export const PLAN_SOURCE_LABELS: Record<string, string> = {
  revenuecat: 'RevenueCat',
  admin: '運営付与',
  promo: 'キャンペーン',
};

export function planSourceLabel(source: string | null): string {
  if (source === null || source.length === 0) return '不明';
  return PLAN_SOURCE_LABELS[source] ?? source;
}

export const STORE_LABELS: Record<string, string> = {
  app_store: 'App Store',
  play_store: 'Google Play',
  amazon: 'Amazon',
  stripe: 'Stripe',
  promotional: 'プロモーション',
};

export function storeLabel(store: string | null): string {
  if (store === null || store.length === 0) return '-';
  return STORE_LABELS[store] ?? store;
}

/// Ops の画面に必ず添える注意書き。
export const REFUND_APPROVAL_DISCLAIMER =
  '承認はストア返金の実行ではありません。'
  + '実際の返金は App Store / Google Play 側の手続きが必要です。';

export const PLAN_NOT_CHANGED_DISCLAIMER =
  '返金の完了を記録しても plan は変更しません。'
  + 'ストア側の反映後に「再同期」を実行し、RevenueCat の現在状態で確認してください。';

export const NO_REVENUE_DISCLAIMER =
  '正確な価格・通貨を保存していないため、売上・MRR・LTV は表示しません。';
