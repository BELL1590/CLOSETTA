import { z } from 'zod';

import { toOpsErrorCode } from './errors';
import { getSupabase } from './supabase';
import {
  ADMIN_ROLES,
  PERMISSION_KEYS,
  type AdminContext,
  type AdminContextResult,
  type PermissionKey,
} from '../types/admin';

/// security definer RPC の戻り値を境界で検証する。
/// 想定外の形（将来の DB 変更・改ざんされた応答）を UI へ流さない。
const adminContextSchema = z.object({
  userId: z.string().min(1),
  displayName: z.string().nullable().default(null),
  role: z.enum(ADMIN_ROLES),
  isActive: z.boolean(),
  aal: z.string(),
  mfaRequired: z.boolean(),
  permissions: z.array(z.string()),
  serverTime: z.string(),
});

function normalizeAal(raw: string): AdminContext['aal'] {
  return raw === 'aal1' || raw === 'aal2' ? raw : 'unknown';
}

function knownPermissions(raw: string[]): PermissionKey[] {
  const allowed = new Set<string>(PERMISSION_KEYS);
  return raw.filter((key): key is PermissionKey => allowed.has(key));
}

export function parseAdminContext(payload: unknown): AdminContext | null {
  const parsed = adminContextSchema.safeParse(payload);
  if (!parsed.success) return null;
  const value = parsed.data;
  const aal = normalizeAal(value.aal);
  const mfaRequired = value.mfaRequired || aal !== 'aal2';
  return {
    userId: value.userId,
    displayName: value.displayName,
    role: value.role,
    isActive: value.isActive,
    aal,
    mfaRequired,
    // AAL2 でなければ権限は必ず空にする（DB 側も空を返すが、UI 側でも落とす）。
    permissions: mfaRequired ? [] : knownPermissions(value.permissions),
    serverTime: value.serverTime,
  };
}

/// ログイン直後に呼ぶ管理者コンテキスト取得。
///
/// 非管理者・無効化済みは DB が 42501 を raise し、ここでは `forbidden` になる。
/// UI ではなくサーバー側で判定していることが要点（THREAT_MODEL R1 / R2）。
export async function fetchAdminContext(): Promise<AdminContextResult> {
  const supabase = getSupabase();
  if (supabase === null) return { status: 'error', code: 'OPS_NOT_CONFIGURED' };

  const { data: sessionData } = await supabase.auth.getSession();
  if (!sessionData.session) return { status: 'unauthenticated' };

  const { data, error } = await supabase.rpc('get_current_admin_context');
  if (error) {
    const code = toOpsErrorCode(error);
    if (code === 'OPS_FORBIDDEN') return { status: 'forbidden' };
    return { status: 'error', code };
  }

  const context = parseAdminContext(data);
  if (context === null) return { status: 'error', code: 'OPS_UNEXPECTED' };
  if (!context.isActive) return { status: 'forbidden' };
  return { status: 'ok', context };
}

const dashboardSummarySchema = z.object({
  adminCount: z.number(),
  activeAdminCount: z.number(),
  auditCount24h: z.number(),
  auditFailureCount24h: z.number(),
  broadcastCount24h: z.number(),
  pushBroadcastAvailable: z.boolean(),
  generatedAt: z.string(),
});

export type DashboardSummary = z.infer<typeof dashboardSummarySchema>;

export async function fetchDashboardSummary(): Promise<DashboardSummary> {
  const supabase = getSupabase();
  if (supabase === null) throw new Error('OPS_NOT_CONFIGURED');
  const { data, error } = await supabase.rpc('get_ops_dashboard_summary');
  if (error) throw error;
  const parsed = dashboardSummarySchema.safeParse(data);
  if (!parsed.success) throw new Error('OPS_UNEXPECTED');
  return parsed.data;
}

const auditLogSchema = z.object({
  id: z.string(),
  actor_user_id: z.string(),
  actor_role: z.string(),
  action: z.string(),
  target_type: z.string().nullable(),
  target_id: z.string().nullable(),
  result: z.string(),
  reason: z.string().nullable(),
  aal: z.string(),
  created_at: z.string(),
});

export type AuditLogRow = z.infer<typeof auditLogSchema>;

export type AuditQuery = {
  page: number;
  pageSize: number;
  action?: string;
  result?: string;
  actorUserId?: string;
  from?: string;
  to?: string;
};

/// 監査ログ一覧。
///
/// RLS（has_admin_permission('audit.read')）が最終判定を行うため、
/// 権限が無いユーザーは 0 件になるか 403 になる。UI 側の Guard は補助。
export async function fetchAuditLogs(
  query: AuditQuery,
): Promise<{ rows: AuditLogRow[]; hasMore: boolean }> {
  const supabase = getSupabase();
  if (supabase === null) throw new Error('OPS_NOT_CONFIGURED');

  const from = query.page * query.pageSize;
  // 1 件多く取って「次ページあり」を判定する（総件数は取らない）。
  const to = from + query.pageSize;

  let request = supabase
    .from('admin_audit_logs')
    .select(
      'id, actor_user_id, actor_role, action, target_type, target_id, result, reason, aal, created_at',
    )
    .order('created_at', { ascending: false })
    .range(from, to);

  if (query.action) request = request.eq('action', query.action);
  if (query.result) request = request.eq('result', query.result);
  if (query.actorUserId) request = request.eq('actor_user_id', query.actorUserId);
  if (query.from) request = request.gte('created_at', query.from);
  if (query.to) request = request.lte('created_at', query.to);

  const { data, error } = await request;
  if (error) throw error;

  const rows = z.array(auditLogSchema).safeParse(data ?? []);
  if (!rows.success) throw new Error('OPS_UNEXPECTED');
  const hasMore = rows.data.length > query.pageSize;
  return { rows: rows.data.slice(0, query.pageSize), hasMore };
}

/// 監査ログの記録。
///
/// actor / actor_role / aal は **DB 側が auth.uid() と JWT から決める**。
/// ここから actor を指定できない（THREAT_MODEL R7）。
/// reason / target_id に Token・メール全文を入れると DB 側が拒否する。
export async function logAdminAudit(params: {
  action: string;
  result?: 'success' | 'failure' | 'denied';
  targetType?: string | null;
  targetId?: string | null;
  reason?: string | null;
}): Promise<void> {
  const supabase = getSupabase();
  if (supabase === null) return;
  await supabase.rpc('log_admin_audit', {
    p_action: params.action,
    p_result: params.result ?? 'success',
    p_target_type: params.targetType ?? null,
    p_target_id: params.targetId ?? null,
    p_reason: params.reason ?? null,
    p_user_agent_summary: summarizeUserAgent(),
  });
}

/// UA は「ブラウザ名 / OS」程度まで縮める。生の UA 文字列は保存しない。
export function summarizeUserAgent(
  raw: string = typeof navigator === 'undefined' ? '' : navigator.userAgent,
): string {
  const browser = /Edg\//.test(raw)
    ? 'Edge'
    : /Chrome\//.test(raw)
      ? 'Chrome'
      : /Firefox\//.test(raw)
        ? 'Firefox'
        : /Safari\//.test(raw)
          ? 'Safari'
          : 'Other';
  const os = /Windows/.test(raw)
    ? 'Windows'
    : /Mac OS X/.test(raw)
      ? 'macOS'
      : /Linux/.test(raw)
        ? 'Linux'
        : 'Other';
  return `${browser}/${os}`;
}
