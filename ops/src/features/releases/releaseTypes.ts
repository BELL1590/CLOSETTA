/// リリース管理の型・表示ラベル（Phase OPS-7）。
///
/// **Ops の Release 状態はストアの状態そのものではない。**
/// Ops で「公開済み」と記録しても、実際にストアで公開されたことにはならない。
/// App Store Connect / Google Play / Codemagic の API 連携は未実装で、
/// submitted 以降はすべて **人が確認して記録した値**。
///
/// ここに Secret / 証明書 / Private Key / Provisioning Profile /
/// Store Credential / 任意 URL は一切登場しない。

// ------------------------------------------------------------
// Platform / Channel
// ------------------------------------------------------------
export const RELEASE_PLATFORMS = ['android', 'ios'] as const;
export type ReleasePlatform = (typeof RELEASE_PLATFORMS)[number];

export const RELEASE_PLATFORM_LABELS: Record<ReleasePlatform, string> = {
  android: 'Android',
  ios: 'iOS',
};

/// DB 保存値は小文字固定 Key。表示名だけここで持つ。
export const RELEASE_CHANNELS = [
  'internal',
  'closed_test',
  'testflight',
  'production',
] as const;
export type ReleaseChannel = (typeof RELEASE_CHANNELS)[number];

export const RELEASE_CHANNEL_LABELS: Record<ReleaseChannel, string> = {
  internal: '内部テスト',
  closed_test: 'クローズドテスト',
  testflight: 'TestFlight',
  production: '本番',
};

/// Platform ごとに選べる Channel（DB の CHECK と揃える）。
/// Android で TestFlight、iOS で Closed Test は選べない。
export function channelsFor(platform: ReleasePlatform): ReleaseChannel[] {
  return platform === 'android'
    ? ['internal', 'closed_test', 'production']
    : ['internal', 'testflight', 'production'];
}

export function isChannelAllowed(
  platform: ReleasePlatform,
  channel: string,
): boolean {
  return (channelsFor(platform) as string[]).includes(channel);
}

// ------------------------------------------------------------
// Status
// ------------------------------------------------------------
export const RELEASE_STATUSES = [
  'draft',
  'qa',
  'ready_for_approval',
  'approved',
  'submitted',
  'in_review',
  'store_approved',
  'rolling_out',
  'live',
  'halted',
  'rejected',
  'cancelled',
  'superseded',
] as const;
export type ReleaseStatus = (typeof RELEASE_STATUSES)[number];

export const RELEASE_STATUS_LABELS: Record<ReleaseStatus, string> = {
  draft: '下書き',
  qa: 'QA中',
  ready_for_approval: '承認待ち',
  approved: '承認済み',
  submitted: '提出記録済み',
  in_review: '審査中（記録）',
  store_approved: 'ストア承認（記録）',
  rolling_out: '配信中（記録）',
  live: '公開中（記録）',
  halted: '配信停止',
  rejected: 'リジェクト（記録）',
  cancelled: '取り止め',
  superseded: '旧版',
};

export function releaseStatusLabel(value: string): string {
  return (RELEASE_STATUSES as readonly string[]).includes(value)
    ? RELEASE_STATUS_LABELS[value as ReleaseStatus]
    : value;
}

/// 状態遷移表（DB の `release_transition_allowed` と揃える）。
export const ALLOWED_RELEASE_TRANSITIONS: Record<
  ReleaseStatus,
  ReleaseStatus[]
> = {
  draft: ['qa', 'cancelled'],
  qa: ['ready_for_approval', 'draft', 'cancelled'],
  ready_for_approval: ['approved', 'qa', 'cancelled'],
  approved: ['submitted', 'cancelled'],
  submitted: ['in_review', 'rejected', 'cancelled'],
  in_review: ['store_approved', 'rejected'],
  store_approved: ['rolling_out', 'halted'],
  rolling_out: ['live', 'halted'],
  live: ['halted', 'superseded'],
  halted: ['rolling_out', 'cancelled', 'superseded'],
  rejected: ['draft', 'cancelled'],
  cancelled: [],
  superseded: [],
};

export function nextStatusesFor(status: string): ReleaseStatus[] {
  return (RELEASE_STATUSES as readonly string[]).includes(status)
    ? ALLOWED_RELEASE_TRANSITIONS[status as ReleaseStatus]
    : [];
}

/// **submitted 以降は手動記録である**と UI に必ず出す（指示書 §6）。
export const MANUAL_RECORD_STATUSES: ReleaseStatus[] = [
  'submitted',
  'in_review',
  'store_approved',
  'rolling_out',
  'live',
  'rejected',
];

export function isManualRecordStatus(status: string): boolean {
  return (MANUAL_RECORD_STATUSES as string[]).includes(status);
}

// ------------------------------------------------------------
// Checklist
// ------------------------------------------------------------
export const CHECKLIST_CATEGORIES = [
  'code',
  'database',
  'edge_functions',
  'secrets',
  'authentication',
  'billing',
  'ads',
  'push',
  'ai',
  'legal',
  'privacy',
  'qa',
  'store',
  'monitoring',
  'rollback',
  'operations',
] as const;
export type ChecklistCategory = (typeof CHECKLIST_CATEGORIES)[number];

export const CHECKLIST_CATEGORY_LABELS: Record<ChecklistCategory, string> = {
  code: 'コード',
  database: 'データベース',
  edge_functions: 'Edge Function',
  secrets: 'Secret',
  authentication: '認証',
  billing: '課金',
  ads: '広告',
  push: 'Push通知',
  ai: 'AI（OPS-6）',
  legal: '法務',
  privacy: 'プライバシー',
  qa: 'QA',
  store: 'ストア',
  monitoring: '監視',
  rollback: 'Rollback',
  operations: '運用',
};

export function checklistCategoryLabel(value: string): string {
  return (CHECKLIST_CATEGORIES as readonly string[]).includes(value)
    ? CHECKLIST_CATEGORY_LABELS[value as ChecklistCategory]
    : value;
}

export const CHECKLIST_STATUSES = [
  'pending',
  'passed',
  'failed',
  'not_applicable',
  'waived',
] as const;
export type ChecklistStatus = (typeof CHECKLIST_STATUSES)[number];

export const CHECKLIST_STATUS_LABELS: Record<ChecklistStatus, string> = {
  pending: '未確認',
  passed: '確認済み',
  failed: '問題あり',
  not_applicable: '対象外',
  waived: '免除（owner）',
};

export const CHECKLIST_EVIDENCE_KINDS = [
  'checkbox',
  'text',
  'masked_reference',
  'timestamp',
] as const;
export type ChecklistEvidenceKind = (typeof CHECKLIST_EVIDENCE_KINDS)[number];

/// **実行していない確認を passed にしない。**
export const CHECKLIST_DISCLAIMER =
  '実際に確認していない項目を「確認済み」にしないでください。'
  + '必須項目の免除はオーナーのみが行え、理由の記録が必要です。';

/// Evidence に入れてはいけないもの。
export const EVIDENCE_DISCLAIMER =
  'Secret の値・証明書・Private Key・Provisioning Profile・'
  + 'Store の認証情報・URL・ログ全文は記録しないでください。'
  + '設定済みかどうかと、短いマスク済み参照だけを残します。';

// ------------------------------------------------------------
// Update Policy
// ------------------------------------------------------------
export const UPDATE_POLICY_MODES = ['none', 'recommended', 'required'] as const;
export type UpdatePolicyMode = (typeof UPDATE_POLICY_MODES)[number];

export const UPDATE_POLICY_MODE_LABELS: Record<UpdatePolicyMode, string> = {
  none: '案内なし',
  recommended: '任意更新',
  required: '必須更新',
};

export const UPDATE_POLICY_STATUSES = [
  'draft',
  'pending_approval',
  'approved',
  'scheduled',
  'active',
  'cancelled',
  'superseded',
  'expired',
] as const;
export type UpdatePolicyStatus = (typeof UPDATE_POLICY_STATUSES)[number];

export const UPDATE_POLICY_STATUS_LABELS: Record<UpdatePolicyStatus, string> = {
  draft: '下書き',
  pending_approval: '承認待ち',
  approved: '承認済み',
  scheduled: '予約済み',
  active: '有効',
  cancelled: '取消',
  superseded: '置き換え済み',
  expired: '期限切れ',
};

export function policyStatusLabel(value: string): string {
  return (UPDATE_POLICY_STATUSES as readonly string[]).includes(value)
    ? UPDATE_POLICY_STATUS_LABELS[value as UpdatePolicyStatus]
    : value;
}

/// Grace 0（24 時間未満）を許す固定理由。owner 承認が必要。
export const ZERO_GRACE_REASONS = [
  'critical_security',
  'data_corruption',
  'authentication_failure',
  'store_policy',
] as const;
export type ZeroGraceReason = (typeof ZERO_GRACE_REASONS)[number];

export const ZERO_GRACE_REASON_LABELS: Record<ZeroGraceReason, string> = {
  critical_security: '重大なセキュリティ問題',
  data_corruption: 'データ破損',
  authentication_failure: '認証障害',
  store_policy: 'ストアポリシー対応',
};

/// Policy 検証の問題コード（DB の `validate_ops_update_policy` と揃える）。
export const POLICY_ISSUE_LABELS: Record<string, string> = {
  recommended_build_required: '任意更新には推奨 Build Number が必要です。',
  minimum_build_required: '必須更新には最低 Build Number が必要です。',
  effective_at_required: '必須更新には適用開始日時が必要です。',
  grace_required: '必須更新には猶予期限（Grace）が必要です。',
  grace_too_short:
    '猶予は原則 24 時間以上必要です。短くする場合は固定理由を選び、'
    + 'オーナーの承認を受けてください。',
  store_not_confirmed:
    'ストア公開確認が済んでいません。対象 Release を実際のストアで'
    + '取得できることを確認してから記録してください。',
  target_release_required: '対象の Release を選んでください。',
  target_platform_mismatch: '対象 Release のプラットフォームが一致しません。',
  target_release_not_available:
    '対象 Release がストア承認済み／公開中ではありません。',
  minimum_exceeds_target:
    '最低 Build Number が対象 Release の Build Number を超えています。',
};

export function policyIssueLabel(code: string): string {
  return POLICY_ISSUE_LABELS[code] ?? code;
}

// ------------------------------------------------------------
// 確認入力（誤操作防止）
// ------------------------------------------------------------
export const CONFIRM_STORE_AVAILABILITY = 'ストア確認';
export const CONFIRM_REQUIRED_UPDATE = '必須更新';
export const CONFIRM_CANCEL_POLICY = '解除';

// ------------------------------------------------------------
// 固定の注意書き
// ------------------------------------------------------------
/// **Ops の状態はストアの状態ではない。**
export const OPS_NOT_STORE_DISCLAIMER =
  'ここで記録した状態は CLOSETTA Ops の台帳であり、'
  + '実際の App Store / Google Play の状態そのものではありません。'
  + 'ストアへの提出・審査・公開は、このアプリからは行いません。';

/// ストア公開確認の固定文言（指示書 §8）。
export const STORE_CONFIRMATION_NOTICE =
  'この操作はストアへ公開しません。'
  + '実際のストアで対象Version／Buildを取得可能であることを確認した記録です。';

/// 必須更新の要件（指示書 §7）。
export const REQUIRED_UPDATE_REQUIREMENTS =
  '必須更新を有効化するには、ストア公開確認・別管理者の承認・'
  + '最低 Build Number・猶予期限（Grace）がすべて必要です。'
  + '作成者本人は承認できません。';

/// 自動実行しないことの明示。
export const NO_AUTOMATION_NOTICE =
  'App Store Connect API / Google Play Developer API / Codemagic API は'
  + '連携していません。自動ビルド・自動提出・自動段階配信も行いません。';

/// 障害・通知は自動実行しない（指示書 §16）。
export const RELEASE_INCIDENT_NOTICE =
  'リリース告知と障害情報は自動実行しません。必要な場合は担当者が'
  + '通知センター・障害管理から、dryRun とテスト送信を経て実施してください。';

/// 取得に失敗したときの表示。**0 を出さない。**
export const RELEASE_METRIC_UNAVAILABLE = '取得できませんでした';

// ------------------------------------------------------------
// 表示ヘルパー
// ------------------------------------------------------------
/// 数値。null / undefined は 0 ではなく「-」。
export function metricText(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) {
    return '-';
  }
  return value.toLocaleString('ja-JP');
}

export function formatDateTime(value: string | null | undefined): string {
  if (!value) return '-';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '-';
  return date.toLocaleString('ja-JP', { timeZone: 'Asia/Tokyo' });
}

/// SemVer 互換かどうか（DB の CHECK と揃える）。
const SEMVER_RE =
  /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z.-]{1,30})?(\+[0-9A-Za-z.-]{1,30})?$/;

export function isValidVersionName(value: string): boolean {
  return SEMVER_RE.test(value.trim());
}

/// Build Number は 1 以上の整数だけ。**文字列比較には使わない。**
export function isValidBuildNumber(value: number): boolean {
  return Number.isInteger(value) && value >= 1 && value <= 2147483647;
}

/// Commit SHA は hex のみ（URL を入れさせない）。
export function isValidCommitSha(value: string): boolean {
  return /^[0-9a-f]{7,40}$/.test(value.trim().toLowerCase());
}

/// 公開文面に HTML / 画像 / 外部 URL が無いか（DB でも拒否している）。
export function findContentViolations(text: string): string[] {
  const violations: string[] = [];
  if (/<[A-Za-z!/]/.test(text)) violations.push('html');
  if (/(https?:\/\/|www\.|data:|javascript:)/i.test(text)) {
    violations.push('url');
  }
  if (text.includes('![')) violations.push('image');
  return violations;
}

export const CONTENT_VIOLATION_LABELS: Record<string, string> = {
  html: 'HTML タグは入力できません。',
  url: '外部 URL は入力できません。',
  image: '画像記法は入力できません。',
};

/// 必須 Checklist が完了しているか（承認申請の事前チェック）。
export function isChecklistReady(checklist: {
  requiredPending: number;
  requiredFailed: number;
  failed: number;
} | null | undefined): boolean {
  if (!checklist) return false;
  return (
    checklist.requiredPending === 0 &&
    checklist.requiredFailed === 0 &&
    checklist.failed === 0
  );
}
