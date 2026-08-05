import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  incidentDetailSchema,
  incidentRowSchema,
  incidentSummarySchema,
  incidentTimelineSchema,
  serviceComponentSchema,
  snapshotResultSchema,
  versionResultSchema,
  type IncidentDetail,
  type IncidentRow,
  type IncidentSummary,
  type IncidentTimeline,
  type ServiceComponent,
} from './incidentSchemas';
import type {
  ComponentImpact,
  IncidentSeverity,
  IncidentStatus,
  IncidentType,
  IncidentVisibility,
} from './incidentTypes';

/// 障害管理のサーバー呼び出し（Phase OPS-4）。
///
/// - 参照は RLS 付き SELECT（`incident.read` + AAL2 を DB が要求する）。
/// - 書き込みは security definer RPC のみ。ブラウザから直接 UPDATE しない。
/// - Public Snapshot テーブルはブラウザから読まない（RPC 経由のみ）。
/// - 例外全文は UI へ渡さず、短いコードだけを投げる。
/// - **Incident の操作から Push を送る API は用意しない。**

export type IncidentErrorCode =
  | 'OPS_INCIDENT_FORBIDDEN'
  | 'OPS_INCIDENT_NOT_FOUND'
  | 'OPS_INCIDENT_VERSION_CONFLICT'
  | 'OPS_INCIDENT_INVALID_TRANSITION'
  | 'OPS_INCIDENT_INVALID_CONTENT'
  | 'OPS_INCIDENT_INVALID_SCHEDULE'
  | 'OPS_INCIDENT_PUBLISH_FAILED'
  | 'OPS_INCIDENT_SNAPSHOT_FAILED'
  | 'OPS_INCIDENT_UNEXPECTED';

const INCIDENT_MESSAGES: Record<IncidentErrorCode, string> = {
  OPS_INCIDENT_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_INCIDENT_NOT_FOUND: '対象の障害情報が見つかりませんでした。',
  OPS_INCIDENT_VERSION_CONFLICT:
    '他の担当者がこの障害情報を更新しました。最新の内容を読み込み直してください。',
  OPS_INCIDENT_INVALID_TRANSITION: 'この状態には変更できません。',
  OPS_INCIDENT_INVALID_CONTENT:
    '入力内容を確認してください。HTML・画像・外部リンクは使えません。',
  OPS_INCIDENT_INVALID_SCHEDULE:
    '予定日時を確認してください。開始が終了より前で、180日以内である必要があります。',
  OPS_INCIDENT_PUBLISH_FAILED: '公開に失敗しました。時間をおいて再度お試しください。',
  OPS_INCIDENT_SNAPSHOT_FAILED:
    '公開情報の再生成に失敗しました。時間をおいて再度お試しください。',
  OPS_INCIDENT_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class IncidentError extends Error {
  readonly code: IncidentErrorCode;
  constructor(code: IncidentErrorCode) {
    super(code);
    this.name = 'IncidentError';
    this.code = code;
  }
}

export function incidentErrorMessage(code: IncidentErrorCode): string {
  return INCIDENT_MESSAGES[code];
}

export function toIncidentErrorCode(error: unknown): IncidentErrorCode {
  if (error instanceof IncidentError) return error.code;
  if (error === null || typeof error !== 'object') {
    return 'OPS_INCIDENT_UNEXPECTED';
  }
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('INCIDENT_VERSION_CONFLICT')) {
    return 'OPS_INCIDENT_VERSION_CONFLICT';
  }
  if (message.includes('INCIDENT_INVALID_TRANSITION')) {
    return 'OPS_INCIDENT_INVALID_TRANSITION';
  }
  if (message.includes('INCIDENT_INVALID_SCHEDULE')) {
    return 'OPS_INCIDENT_INVALID_SCHEDULE';
  }
  if (message.includes('INCIDENT_INVALID_CONTENT')) {
    return 'OPS_INCIDENT_INVALID_CONTENT';
  }
  if (message.includes('INCIDENT_SNAPSHOT_FAILED')) {
    return 'OPS_INCIDENT_SNAPSHOT_FAILED';
  }
  if (code === '42501' || status === 401 || status === 403) {
    return 'OPS_INCIDENT_FORBIDDEN';
  }
  if (
    code === 'P0002' ||
    code === 'PGRST116' ||
    message.includes('INCIDENT_NOT_FOUND')
  ) {
    return 'OPS_INCIDENT_NOT_FOUND';
  }
  if (code === '22023') return 'OPS_INCIDENT_INVALID_CONTENT';
  return 'OPS_INCIDENT_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchIncidentSummary(): Promise<IncidentSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_incident_summary');
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = incidentSummarySchema.safeParse(data);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');
  return parsed.data;
}

/// 一覧の取得列。created_by / updated_by は含めない。
const LIST_COLUMNS =
  'id, public_id, title, severity, status, visibility, incident_type, ' +
  'banner_enabled, started_at, scheduled_start_at, scheduled_end_at, ' +
  'resolved_at, updated_at, current_version';

export type IncidentQuery = {
  page: number;
  pageSize: number;
  status?: IncidentStatus;
  severity?: IncidentSeverity;
  visibility?: IncidentVisibility;
  incidentType?: IncidentType;
  bannerOnly?: boolean;
  componentKey?: string;
  startedFrom?: string;
};

export async function fetchIncidents(
  query: IncidentQuery,
): Promise<{ rows: IncidentRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const from = query.page * query.pageSize;
  const to = from + query.pageSize;

  let request = supabase
    .from('service_incidents')
    .select(LIST_COLUMNS)
    .order('started_at', { ascending: false })
    .range(from, to);

  if (query.status) request = request.eq('status', query.status);
  if (query.severity) request = request.eq('severity', query.severity);
  if (query.visibility) request = request.eq('visibility', query.visibility);
  if (query.incidentType) {
    request = request.eq('incident_type', query.incidentType);
  }
  if (query.bannerOnly) request = request.eq('banner_enabled', true);
  if (query.startedFrom) request = request.gte('started_at', query.startedFrom);

  const { data, error } = await request;
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = z.array(incidentRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');

  let rows = parsed.data;
  // Component 絞り込みは別テーブルのため、取得後に交差させる。
  if (query.componentKey) {
    const ids = await fetchIncidentIdsByComponent(query.componentKey);
    rows = rows.filter((row) => ids.has(row.id));
  }
  return {
    rows: rows.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

async function fetchIncidentIdsByComponent(
  componentKey: string,
): Promise<Set<string>> {
  const supabase = requireClient();
  const { data: component } = await supabase
    .from('service_components')
    .select('id')
    .eq('component_key', componentKey)
    .maybeSingle();
  if (!component) return new Set();
  const { data } = await supabase
    .from('incident_components')
    .select('incident_id')
    .eq('component_id', (component as { id: string }).id);
  return new Set(
    ((data ?? []) as { incident_id: string }[]).map((r) => r.incident_id),
  );
}

export async function fetchIncidentDetail(
  incidentId: string,
): Promise<IncidentDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_incident', {
    p_incident_id: incidentId,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = incidentDetailSchema.safeParse(data);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_NOT_FOUND');
  return parsed.data;
}

export async function fetchIncidentTimeline(
  incidentId: string,
): Promise<IncidentTimeline> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_incident_timeline', {
    p_incident_id: incidentId,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = incidentTimelineSchema.safeParse(data);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');
  return parsed.data;
}

export async function fetchServiceComponents(): Promise<ServiceComponent[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_component_status');
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = z.array(serviceComponentSchema).safeParse(data ?? []);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 書き込み（security definer RPC・Optimistic Lock）
// ------------------------------------------------------------

export async function saveIncidentDraft(input: {
  incidentId: string | null;
  title: string;
  summary: string;
  severity: IncidentSeverity;
  incidentType: IncidentType;
  startedAt: string | null;
  scheduledStartAt: string | null;
  scheduledEndAt: string | null;
  relatedFaqSlug: string | null;
  relatedTicketLabelKey: string | null;
  expectedVersion: number | null;
}): Promise<{ id: string; version: number }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('save_ops_incident_draft', {
    p_incident_id: input.incidentId,
    p_title: input.title,
    p_summary: input.summary,
    p_severity: input.severity,
    p_incident_type: input.incidentType,
    p_started_at: input.startedAt,
    p_scheduled_start_at: input.scheduledStartAt,
    p_scheduled_end_at: input.scheduledEndAt,
    p_related_faq_slug: input.relatedFaqSlug,
    p_related_ticket_label_key: input.relatedTicketLabelKey,
    p_expected_version: input.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = z
    .object({ id: z.string(), version: z.number() })
    .safeParse(data);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_UNEXPECTED');
  return parsed.data;
}

/// 公開・非公開の切り替え。**Push は送らない。**
export async function setIncidentVisibility(params: {
  incidentId: string;
  visibility: IncidentVisibility;
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('publish_ops_incident', {
    p_incident_id: params.incidentId,
    p_visibility: params.visibility,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function scheduleMaintenance(params: {
  incidentId: string;
  scheduledStartAt: string;
  scheduledEndAt: string;
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('schedule_ops_maintenance', {
    p_incident_id: params.incidentId,
    p_scheduled_start_at: params.scheduledStartAt,
    p_scheduled_end_at: params.scheduledEndAt,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

/// 時系列 Update の追加。
///
/// 公開文と内部メモは **別の引数**で渡す（同じ入力欄・同じ State にしない）。
export async function addIncidentUpdate(params: {
  incidentId: string;
  publicMessage: string | null;
  internalNote: string | null;
  isPublic: boolean;
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('add_ops_incident_update', {
    p_incident_id: params.incidentId,
    p_public_message: params.publicMessage,
    p_internal_note: params.internalNote,
    p_is_public: params.isPublic,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function changeIncidentStatus(params: {
  incidentId: string;
  status: IncidentStatus;
  publicMessage: string | null;
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('change_ops_incident_status', {
    p_incident_id: params.incidentId,
    p_status: params.status,
    p_public_message: params.publicMessage,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function setIncidentComponents(params: {
  incidentId: string;
  componentKeys: string[];
  impacts: ComponentImpact[];
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('set_ops_incident_components', {
    p_incident_id: params.incidentId,
    p_component_keys: params.componentKeys,
    p_impacts: params.impacts,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function setIncidentBanner(params: {
  incidentId: string;
  enabled: boolean;
  dismissible: boolean;
  priority: number;
  expectedVersion: number;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('set_ops_incident_banner', {
    p_incident_id: params.incidentId,
    p_banner_enabled: params.enabled,
    p_banner_dismissible: params.dismissible,
    p_banner_priority: params.priority,
    p_expected_version: params.expectedVersion,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function saveServiceComponent(input: {
  componentId: string | null;
  componentKey: string | null;
  name: string;
  description: string | null;
  sortOrder: number;
  isActive: boolean;
}): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('save_ops_service_component', {
    p_component_id: input.componentId,
    p_component_key: input.componentKey,
    p_name: input.name,
    p_description: input.description,
    p_sort_order: input.sortOrder,
    p_is_active: input.isActive,
  });
  if (error) throw new IncidentError(toIncidentErrorCode(error));
}

export async function rebuildStatusSnapshot(): Promise<{
  snapshotVersion: number;
}> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('rebuild_ops_status_snapshot');
  if (error) throw new IncidentError(toIncidentErrorCode(error));
  const parsed = snapshotResultSchema.safeParse(data);
  if (!parsed.success) throw new IncidentError('OPS_INCIDENT_SNAPSHOT_FAILED');
  return { snapshotVersion: parsed.data.snapshotVersion };
}

export { versionResultSchema };
