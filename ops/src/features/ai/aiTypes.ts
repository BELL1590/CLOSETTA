/// AI Gateway 運用の型・表示ラベル（Phase OPS-6）。
///
/// ここに **API Key / Endpoint / Prompt / 画像 / User ID / AI 出力** は
/// 一切登場しない。Ops は Secret を保持も表示もしない。

export const AI_FEATURE_KEYS = [
  'ai_outfit',
  'image_tagging',
  'trend_dictionary_update',
] as const;

export type AiFeatureKey = (typeof AI_FEATURE_KEYS)[number];

export const AI_FEATURE_LABELS: Record<AiFeatureKey, string> = {
  ai_outfit: 'AIコーデ提案',
  image_tagging: 'AI画像タグ付け',
  trend_dictionary_update: 'トレンド辞書更新',
};

export function isAiFeatureKey(value: string): value is AiFeatureKey {
  return (AI_FEATURE_KEYS as readonly string[]).includes(value);
}

export function aiFeatureLabel(key: string): string {
  return isAiFeatureKey(key) ? AI_FEATURE_LABELS[key] : key;
}

// ------------------------------------------------------------
// Runtime Mode
// ------------------------------------------------------------
export const AI_MODES = ['enabled', 'mock', 'disabled'] as const;
export type AiMode = (typeof AI_MODES)[number];

export const AI_MODE_LABELS: Record<AiMode, string> = {
  enabled: '稼働中',
  mock: 'モック応答',
  disabled: '停止中',
};

export const AI_MODE_HINTS: Record<AiMode, string> = {
  enabled: 'Provider を呼び出します。',
  mock: 'Provider を呼び出さず、固定のモック結果を返します。',
  disabled:
    'Provider を呼び出しません。Credit も消費せず、画像も送信しません。'
    + 'アプリの登録・編集・記録・FAQ・問い合わせは通常どおり使えます。',
};

// ------------------------------------------------------------
// Model Lifecycle
// ------------------------------------------------------------
export const AI_LIFECYCLE_STATUSES = [
  'unverified',
  'candidate',
  'active',
  'deprecated',
  'blocked',
] as const;
export type AiLifecycleStatus = (typeof AI_LIFECYCLE_STATUSES)[number];

export const AI_LIFECYCLE_LABELS: Record<AiLifecycleStatus, string> = {
  unverified: '未検証',
  candidate: '候補',
  active: '稼働可',
  deprecated: '非推奨',
  blocked: '使用禁止',
};

export function lifecycleLabel(value: string): string {
  return (AI_LIFECYCLE_STATUSES as readonly string[]).includes(value)
    ? AI_LIFECYCLE_LABELS[value as AiLifecycleStatus]
    : value;
}

// ------------------------------------------------------------
// Capability
// ------------------------------------------------------------
export const AI_CAPABILITIES = [
  'text',
  'image_input',
  'json_schema',
  'grounding',
] as const;
export type AiCapability = (typeof AI_CAPABILITIES)[number];

export const AI_CAPABILITY_LABELS: Record<AiCapability, string> = {
  text: 'テキスト',
  image_input: '画像入力',
  json_schema: 'JSONスキーマ',
  grounding: '検索グラウンディング',
};

export function capabilityLabel(value: string): string {
  return (AI_CAPABILITIES as readonly string[]).includes(value)
    ? AI_CAPABILITY_LABELS[value as AiCapability]
    : value;
}

/// Feature ごとに必須の Capability。UI の事前チェックに使う
/// （最終判定は DB の ai_validate_route が行う）。
export const AI_REQUIRED_CAPABILITIES: Record<AiFeatureKey, AiCapability[]> = {
  ai_outfit: ['text'],
  image_tagging: ['image_input'],
  trend_dictionary_update: ['grounding'],
};

// ------------------------------------------------------------
// Health
// ------------------------------------------------------------
export const AI_CHECK_TYPES = ['metadata', 'smoke_test'] as const;
export type AiCheckType = (typeof AI_CHECK_TYPES)[number];

export const AI_CHECK_TYPE_LABELS: Record<AiCheckType, string> = {
  metadata: 'メタデータ確認',
  smoke_test: 'スモークテスト',
};

export const AI_HEALTH_STATUSES = ['ok', 'failed', 'skipped'] as const;
export type AiHealthStatus = (typeof AI_HEALTH_STATUSES)[number];

export const AI_HEALTH_STATUS_LABELS: Record<AiHealthStatus, string> = {
  ok: '成功',
  failed: '失敗',
  skipped: '未実行',
};

export function healthStatusLabel(value: string | null): string {
  if (value === null) return '未実施';
  return (AI_HEALTH_STATUSES as readonly string[]).includes(value)
    ? AI_HEALTH_STATUS_LABELS[value as AiHealthStatus]
    : value;
}

/// Health の理由コード → 日本語。**Provider の生メッセージは表示しない。**
export const AI_REASON_LABELS: Record<string, string> = {
  provider_401: 'Provider の認証に失敗しました（Secret 設定を確認）',
  provider_403: 'Provider に拒否されました（権限設定を確認）',
  provider_429: 'Provider のレート制限に達しました',
  provider_4xx: 'Provider がリクエストを受け付けませんでした',
  provider_5xx: 'Provider 側で障害が発生しています',
  provider_timeout: 'Provider の応答がタイムアウトしました',
  model_not_found: 'Model が見つかりませんでした',
  empty_response: '応答が空でした',
  invalid_response: '応答形式が不正でした',
  generate_content_unsupported: 'この Model は generateContent に未対応です',
  models_api_unreachable: 'Models API に接続できませんでした',
  api_key_not_configured: 'API キーが未設定です（Edge Secret を確認）',
  model_unavailable: 'Model が利用できない状態です',
  feature_disabled: 'Kill Switch により停止中です',
  model_missing_image_input: '画像入力に対応した Model が設定されていません',
  model_missing_grounding: '検索グラウンディング対応の Model が未設定です',
};

export function reasonLabel(code: string | null): string {
  if (code === null || code === '') return '-';
  return AI_REASON_LABELS[code] ?? code;
}

// ------------------------------------------------------------
// Kill Switch / Route 変更の理由コード
// ------------------------------------------------------------
export const AI_DISABLE_REASONS = [
  'provider_incident',
  'cost_control',
  'quality_issue',
  'security_review',
  'maintenance',
  'manual_emergency',
] as const;
export type AiDisableReason = (typeof AI_DISABLE_REASONS)[number];

export const AI_DISABLE_REASON_LABELS: Record<AiDisableReason, string> = {
  provider_incident: 'Provider 障害',
  cost_control: 'コスト管理',
  quality_issue: '品質問題',
  security_review: 'セキュリティ確認',
  maintenance: 'メンテナンス',
  manual_emergency: '緊急手動停止',
};

export const AI_CHANGE_REASONS = [
  'model_upgrade',
  'provider_incident',
  'cost_control',
  'quality_issue',
  'maintenance',
] as const;
export type AiChangeReason = (typeof AI_CHANGE_REASONS)[number];

export const AI_CHANGE_REASON_LABELS: Record<AiChangeReason, string> = {
  model_upgrade: 'Model 更新',
  provider_incident: 'Provider 障害',
  cost_control: 'コスト管理',
  quality_issue: '品質問題',
  maintenance: 'メンテナンス',
};

export const AI_VERSION_REASON_LABELS: Record<string, string> = {
  initial_import: '初期取り込み',
  model_upgrade: 'Model 更新',
  provider_incident: 'Provider 障害',
  cost_control: 'コスト管理',
  quality_issue: '品質問題',
  manual_disable: '手動停止',
  manual_enable: '手動再開',
  rollback: 'ロールバック',
  maintenance: 'メンテナンス',
};

export function versionReasonLabel(code: string): string {
  return AI_VERSION_REASON_LABELS[code] ?? code;
}

// ------------------------------------------------------------
// Route 検証の問題コード
// ------------------------------------------------------------
export const AI_ROUTE_ISSUE_LABELS: Record<string, string> = {
  invalid_mode: 'Mode の値が不正です。',
  mock_not_supported: 'この機能には安全なモックがないため mock を選べません。',
  primary_required: 'Primary の Provider と Model を指定してください。',
  primary_not_publishable:
    'Primary Model が未検証、または稼働可になっていません。'
    + 'Health を成功させてから稼働可にしてください。',
  primary_missing_image_input:
    'Primary Model が画像入力に対応していません。',
  fallback_required: 'Fallback の Provider と Model を指定してください。',
  fallback_same_as_primary: 'Fallback に Primary と同じ Model は指定できません。',
  fallback_not_publishable:
    'Fallback Model が未検証、または稼働可になっていません。',
  fallback_missing_image_input:
    'Fallback Model が画像入力に対応していません。',
  timeout_out_of_range: 'タイムアウトは 3000〜60000ms で指定してください。',
  attempts_out_of_range: 'Provider 呼び出し回数は 1〜2 回で指定してください。',
};

export function routeIssueLabel(code: string): string {
  return AI_ROUTE_ISSUE_LABELS[code] ?? code;
}

// ------------------------------------------------------------
// 確認入力（誤操作防止）
// ------------------------------------------------------------
export const AI_CONFIRM_DISABLE = '停止';
export const AI_CONFIRM_ENABLE = '再開';
export const AI_CONFIRM_DISABLE_ALL = 'AI停止';
export const AI_CONFIRM_PUBLISH = '切替';
export const AI_CONFIRM_ROLLBACK = '復元';

// ------------------------------------------------------------
// 表示の注意書き
// ------------------------------------------------------------
/// 推定コストの表記。**「実請求額」「確定請求」とは書かない。**
export const AI_COST_LABEL = '推定コスト';
export const AI_COST_UNAVAILABLE = '推定コストを計算できません';
export const AI_COST_DISCLAIMER =
  '推定コストは登録された単価と Token 数から計算した目安です。'
  + 'Provider の実請求額ではありません。';

/// Secret の扱い。Ops からは編集も閲覧もできない。
export const AI_SECRET_NOTICE =
  'AI の API Key は Supabase Edge Secrets が正本です。'
  + 'CLOSETTA Ops および DB には保存されておらず、ここからは変更できません。'
  + 'Model の切り替えは Secret の変更ではありません。';

/// Kill Switch の効果範囲。
export const AI_KILL_SWITCH_NOTICE =
  'AI を停止しても、アイテムの登録・編集・着用記録・FAQ・問い合わせは'
  + '通常どおり利用できます。アプリ全体は停止しません。';

/// 障害連携。自動実行はしない（固定 Link のみ）。
export const AI_INCIDENT_NOTICE =
  '障害情報の公開と通知は自動実行しません。必要な場合は担当者が'
  + '障害管理・通知センターから、dryRun とテスト送信を経て実施してください。';

/// Metrics の取得に失敗したときの表示。**0 を出さない。**
export const AI_METRIC_UNAVAILABLE = '取得できませんでした';

// ------------------------------------------------------------
// 表示ヘルパー
// ------------------------------------------------------------
/// 数値メトリクス。null / undefined のときは 0 ではなく「-」を返す。
export function metricText(value: number | null | undefined): string {
  if (value === null || value === undefined || !Number.isFinite(value)) {
    return '-';
  }
  return value.toLocaleString('ja-JP');
}

/// 比率（%）。母数 0 のときは 0% ではなく「-」を返す。
export function rateText(
  numerator: number | null | undefined,
  denominator: number | null | undefined,
): string {
  if (
    numerator === null || numerator === undefined ||
    denominator === null || denominator === undefined ||
    denominator <= 0
  ) {
    return '-';
  }
  return `${((numerator / denominator) * 100).toFixed(1)}%`;
}

/// 推定コスト。micros（1e-6 通貨単位）→ 表示文字列。
/// 未設定（null）のときは 0 ではなく固定文言を返す。
export function estimatedCostText(
  micros: number | null | undefined,
  currency: string | null = 'USD',
): string {
  if (micros === null || micros === undefined || !Number.isFinite(micros)) {
    return AI_COST_UNAVAILABLE;
  }
  const value = micros / 1_000_000;
  return `${AI_COST_LABEL} ${value.toFixed(4)} ${currency ?? ''}`.trim();
}

export function latencyText(ms: number | null | undefined): string {
  if (ms === null || ms === undefined || !Number.isFinite(ms)) return '-';
  return `${ms.toLocaleString('ja-JP')}ms`;
}

export function formatDateTime(value: string | null | undefined): string {
  if (!value) return '-';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '-';
  return date.toLocaleString('ja-JP', { timeZone: 'Asia/Tokyo' });
}
