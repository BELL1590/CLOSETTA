import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  faqArticleDetailSchema,
  faqArticleRowSchema,
  faqCategorySchema,
  faqFeedbackSummarySchema,
  faqSnapshotRowSchema,
  faqSummarySchema,
  faqVersionSchema,
  saveDraftResultSchema,
  snapshotResultSchema,
  statusChangeResultSchema,
  type FaqArticleDetail,
  type FaqArticleRow,
  type FaqCategory,
  type FaqFeedbackSummary,
  type FaqSnapshotRow,
  type FaqSummary,
  type FaqVersion,
} from './faqSchemas';
import type { FaqArticleDraft, FaqStatus } from './faqTypes';

/// FAQ CMS のサーバー呼び出し。
///
/// - 参照は RLS 付き SELECT（`faq.read` + AAL2 を DB が要求する）。
/// - 書き込みは security definer RPC のみ。ブラウザから直接 INSERT/UPDATE しない。
/// - Edge Function / RPC の例外全文は UI へ渡さず、短いコードだけを投げる。

export type FaqErrorCode =
  | 'OPS_FAQ_FORBIDDEN'
  | 'OPS_FAQ_NOT_FOUND'
  | 'OPS_FAQ_VERSION_CONFLICT'
  | 'OPS_FAQ_INVALID_CONTENT'
  | 'OPS_FAQ_INVALID_SCHEDULE'
  | 'OPS_FAQ_PUBLISH_FAILED'
  | 'OPS_FAQ_SNAPSHOT_FAILED'
  | 'OPS_FAQ_UNEXPECTED';

const FAQ_MESSAGES: Record<FaqErrorCode, string> = {
  OPS_FAQ_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_FAQ_NOT_FOUND: '対象が見つかりませんでした。',
  OPS_FAQ_VERSION_CONFLICT:
    '他の管理者がこの記事を更新しました。最新の内容を読み込み直してください。',
  OPS_FAQ_INVALID_CONTENT: '入力内容に使用できない要素が含まれています。',
  OPS_FAQ_INVALID_SCHEDULE: '公開予約の日時が不正です。',
  OPS_FAQ_PUBLISH_FAILED: '公開に失敗しました。時間をおいて再度お試しください。',
  OPS_FAQ_SNAPSHOT_FAILED:
    '公開データの生成に失敗しました。時間をおいて再度お試しください。',
  OPS_FAQ_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class FaqError extends Error {
  readonly code: FaqErrorCode;
  constructor(code: FaqErrorCode) {
    super(code);
    this.name = 'FaqError';
    this.code = code;
  }
}

export function faqErrorMessage(code: FaqErrorCode): string {
  return FAQ_MESSAGES[code];
}

/// 例外を、外へ出してよい短いコードへ落とす（本文は捨てる）。
export function toFaqErrorCode(error: unknown): FaqErrorCode {
  if (error instanceof FaqError) return error.code;
  if (error === null || typeof error !== 'object') return 'OPS_FAQ_UNEXPECTED';
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error && typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('FAQ_VERSION_CONFLICT')) {
    return 'OPS_FAQ_VERSION_CONFLICT';
  }
  if (message.includes('FAQ_INVALID_SCHEDULE')) return 'OPS_FAQ_INVALID_SCHEDULE';
  if (code === '42501' || status === 401 || status === 403) {
    return 'OPS_FAQ_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') return 'OPS_FAQ_NOT_FOUND';
  if (code === '22023' || code === '23514' || code === '23503') {
    return 'OPS_FAQ_INVALID_CONTENT';
  }
  return 'OPS_FAQ_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 概要
// ------------------------------------------------------------

export async function fetchFaqSummary(): Promise<FaqSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_faq_summary');
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = faqSummarySchema.safeParse(data);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

export async function fetchFaqFeedbackSummary(): Promise<FaqFeedbackSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_faq_feedback_summary');
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = faqFeedbackSummarySchema.safeParse(data);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// カテゴリ
// ------------------------------------------------------------

export async function fetchFaqCategories(): Promise<FaqCategory[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('faq_categories')
    .select('id, category_key, name, description, sort_order, is_active, updated_at')
    .order('sort_order', { ascending: true });
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = z.array(faqCategorySchema).safeParse(data ?? []);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

export async function saveFaqCategory(input: {
  categoryId: string | null;
  categoryKey: string;
  name: string;
  description: string;
  sortOrder: number;
  isActive: boolean;
}): Promise<string> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('save_ops_faq_category', {
    p_category_id: input.categoryId,
    p_category_key: input.categoryKey,
    p_name: input.name,
    p_description: input.description,
    p_sort_order: input.sortOrder,
    p_is_active: input.isActive,
  });
  if (error) throw new FaqError(toFaqErrorCode(error));
  return String(data ?? '');
}

export async function deleteFaqCategory(categoryId: string): Promise<void> {
  const supabase = requireClient();
  const { error } = await supabase.rpc('delete_ops_faq_category', {
    p_category_id: categoryId,
  });
  if (error) throw new FaqError(toFaqErrorCode(error));
}

// ------------------------------------------------------------
// 記事
// ------------------------------------------------------------

const LIST_COLUMNS =
  'id, slug, category_id, locale, title, summary, status, platforms, plans, ' +
  'min_app_version, max_app_version, sort_order, current_version, ' +
  'published_version, scheduled_at, published_at, updated_at, updated_by';

export type FaqArticleQuery = {
  page: number;
  pageSize: number;
  status?: FaqStatus;
  categoryId?: string;
  platform?: string;
  plan?: string;
  keyword?: string;
  updatedFrom?: string;
  updatedTo?: string;
};

export async function fetchFaqArticles(
  query: FaqArticleQuery,
): Promise<{ rows: FaqArticleRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const from = query.page * query.pageSize;
  const to = from + query.pageSize;

  let request = supabase
    .from('faq_articles')
    .select(LIST_COLUMNS)
    .order('updated_at', { ascending: false })
    .range(from, to);

  if (query.status) request = request.eq('status', query.status);
  if (query.categoryId) request = request.eq('category_id', query.categoryId);
  if (query.platform) request = request.contains('platforms', [query.platform]);
  if (query.plan) request = request.contains('plans', [query.plan]);
  if (query.updatedFrom) request = request.gte('updated_at', query.updatedFrom);
  if (query.updatedTo) request = request.lte('updated_at', query.updatedTo);
  if (query.keyword) {
    // 動的 SQL は組み立てず、PostgREST の or フィルタで title / slug を見る。
    const safe = query.keyword.replace(/[%,()]/g, '');
    if (safe.length > 0) {
      request = request.or(`title.ilike.%${safe}%,slug.ilike.%${safe}%`);
    }
  }

  const { data, error } = await request;
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = z.array(faqArticleRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchFaqArticle(id: string): Promise<FaqArticleDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('faq_articles')
    .select(`${LIST_COLUMNS}, body_markdown, search_keywords, archived_at, created_at`)
    .eq('id', id)
    .maybeSingle();
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = faqArticleDetailSchema.safeParse(data);
  if (!parsed.success) throw new FaqError('OPS_FAQ_NOT_FOUND');
  return parsed.data;
}

export async function fetchFaqVersions(articleId: string): Promise<FaqVersion[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('faq_article_versions')
    .select(
      'id, article_id, version, title, summary, body_markdown, search_keywords, ' +
        'platforms, plans, min_app_version, max_app_version, change_note, ' +
        'created_by, created_at',
    )
    .eq('article_id', articleId)
    .order('version', { ascending: false });
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = z.array(faqVersionSchema).safeParse(data ?? []);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

export async function fetchFaqSnapshots(): Promise<FaqSnapshotRow[]> {
  const supabase = requireClient();
  const { data, error } = await supabase
    .from('faq_publication_snapshots')
    .select('id, snapshot_version, locale, checksum, article_count, created_at')
    .order('snapshot_version', { ascending: false })
    .limit(20);
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = z.array(faqSnapshotRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

// ------------------------------------------------------------
// 書き込み（すべて security definer RPC・Optimistic Lock）
// ------------------------------------------------------------

export async function saveFaqDraft(input: {
  articleId: string | null;
  expectedVersion: number | null;
  draft: FaqArticleDraft;
}): Promise<z.infer<typeof saveDraftResultSchema>> {
  const supabase = requireClient();
  const d = input.draft;
  const { data, error } = await supabase.rpc('save_ops_faq_draft', {
    p_article_id: input.articleId,
    p_expected_version: input.expectedVersion,
    p_slug: d.slug.trim(),
    p_category_key: d.categoryKey,
    p_title: d.title.trim(),
    p_summary: d.summary.trim(),
    p_body_markdown: d.bodyMarkdown,
    p_search_keywords: d.searchKeywords,
    p_platforms: d.platforms,
    p_plans: d.plans,
    p_min_app_version: d.minAppVersion.trim(),
    p_max_app_version: d.maxAppVersion.trim(),
    p_sort_order: d.sortOrder,
    p_change_note: d.changeNote.trim(),
  });
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = saveDraftResultSchema.safeParse(data);
  if (!parsed.success) throw new FaqError('OPS_FAQ_UNEXPECTED');
  return parsed.data;
}

async function callStatusRpc(
  fn: string,
  params: Record<string, unknown>,
  fallback: FaqErrorCode,
): Promise<z.infer<typeof statusChangeResultSchema>> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(fn, params);
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = statusChangeResultSchema.safeParse(data);
  if (!parsed.success) throw new FaqError(fallback);
  return parsed.data;
}

export function publishFaqArticle(articleId: string, expectedVersion: number) {
  return callStatusRpc(
    'publish_ops_faq_article',
    { p_article_id: articleId, p_expected_version: expectedVersion },
    'OPS_FAQ_PUBLISH_FAILED',
  );
}

export function scheduleFaqArticle(
  articleId: string,
  scheduledAtIso: string,
  expectedVersion: number,
) {
  return callStatusRpc(
    'schedule_ops_faq_article',
    {
      p_article_id: articleId,
      p_scheduled_at: scheduledAtIso,
      p_expected_version: expectedVersion,
    },
    'OPS_FAQ_INVALID_SCHEDULE',
  );
}

export function archiveFaqArticle(articleId: string, expectedVersion: number) {
  return callStatusRpc(
    'archive_ops_faq_article',
    { p_article_id: articleId, p_expected_version: expectedVersion },
    'OPS_FAQ_PUBLISH_FAILED',
  );
}

export function rollbackFaqArticle(
  articleId: string,
  targetVersion: number,
  expectedVersion: number,
) {
  return callStatusRpc(
    'rollback_ops_faq_article',
    {
      p_article_id: articleId,
      p_target_version: targetVersion,
      p_expected_version: expectedVersion,
    },
    'OPS_FAQ_UNEXPECTED',
  );
}

export async function rebuildFaqSnapshot(): Promise<
  z.infer<typeof snapshotResultSchema>
> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('rebuild_faq_publication_snapshot');
  if (error) throw new FaqError(toFaqErrorCode(error));
  const parsed = snapshotResultSchema.safeParse(data);
  if (!parsed.success) throw new FaqError('OPS_FAQ_SNAPSHOT_FAILED');
  return parsed.data;
}
