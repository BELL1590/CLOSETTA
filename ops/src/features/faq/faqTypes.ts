/// FAQ CMS の型定義（Phase OPS-2）。
///
/// 対応する DB / Edge Function:
///   supabase/migrations/0031_ops_faq_cms.sql
///   supabase/functions/get-public-faq-snapshot/index.ts
///   supabase/functions/publish-scheduled-faq/index.ts

export const FAQ_STATUSES = [
  'draft',
  'scheduled',
  'published',
  'archived',
] as const;

export type FaqStatus = (typeof FAQ_STATUSES)[number];

export const FAQ_STATUS_LABELS: Record<FaqStatus, string> = {
  draft: '下書き',
  scheduled: '公開予約',
  published: '公開中',
  archived: '非公開',
};

export const FAQ_PLATFORMS = ['all', 'android', 'ios'] as const;
export type FaqPlatform = (typeof FAQ_PLATFORMS)[number];

export const FAQ_PLANS = ['all', 'free', 'premium'] as const;
export type FaqPlan = (typeof FAQ_PLANS)[number];

export const FAQ_PLATFORM_LABELS: Record<FaqPlatform, string> = {
  all: 'すべて',
  android: 'Android',
  ios: 'iOS',
};

export const FAQ_PLAN_LABELS: Record<FaqPlan, string> = {
  all: 'すべて',
  free: 'Free',
  premium: 'Premium',
};

export const MAX_TITLE_LENGTH = 120;
export const MAX_SUMMARY_LENGTH = 240;
export const MAX_BODY_LENGTH = 12000;
export const MAX_KEYWORDS = 20;
export const MAX_KEYWORD_LENGTH = 40;
export const MAX_CHANGE_NOTE_LENGTH = 200;

export const SLUG_PATTERN = /^[a-z0-9][a-z0-9-]{1,79}$/;
export const CATEGORY_KEY_PATTERN = /^[a-z0-9][a-z0-9_-]{1,39}$/;
export const APP_VERSION_PATTERN = /^[0-9A-Za-z._+-]{1,20}$/;

/// 記事編集フォームの状態。
export type FaqArticleDraft = {
  title: string;
  slug: string;
  categoryKey: string;
  summary: string;
  bodyMarkdown: string;
  searchKeywords: string[];
  platforms: FaqPlatform[];
  plans: FaqPlan[];
  minAppVersion: string;
  maxAppVersion: string;
  sortOrder: number;
  changeNote: string;
};

export const EMPTY_ARTICLE_DRAFT: FaqArticleDraft = {
  title: '',
  slug: '',
  categoryKey: '',
  summary: '',
  bodyMarkdown: '',
  searchKeywords: [],
  platforms: ['all'],
  plans: ['all'],
  minAppVersion: '',
  maxAppVersion: '',
  sortOrder: 0,
  changeNote: '',
};

/// 本文で禁止する要素（HTML / script / 画像 / 外部リンク）。
/// DB の CHECK 制約と `faq_assert_safe_markdown()` にも同じ規則がある。
/// UI 側は入力段階で気づかせるためのもので、最終判定はサーバー。
export type MarkdownViolation =
  | 'html'
  | 'image'
  | 'external_link'
  | 'too_long';

export const MARKDOWN_VIOLATION_MESSAGES: Record<MarkdownViolation, string> = {
  html: 'HTML タグは使用できません。',
  image: '画像は使用できません。',
  external_link: '外部リンクは使用できません。',
  too_long: `本文は${MAX_BODY_LENGTH}文字以内で入力してください。`,
};

export function findMarkdownViolations(body: string): MarkdownViolation[] {
  const violations: MarkdownViolation[] = [];
  if (/<[A-Za-z!/]/.test(body)) violations.push('html');
  if (/!\[/.test(body)) violations.push('image');
  if (/\]\(\s*(https?:|\/\/|data:|javascript:)/i.test(body)) {
    violations.push('external_link');
  }
  if (body.length > MAX_BODY_LENGTH) violations.push('too_long');
  return violations;
}
