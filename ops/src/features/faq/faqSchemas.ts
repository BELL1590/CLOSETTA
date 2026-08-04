import { z } from 'zod';

import { FAQ_PLANS, FAQ_PLATFORMS, FAQ_STATUSES } from './faqTypes';

/// FAQ CMS の外部応答検証。想定外の形は UI へ流さない。

export const faqCategorySchema = z.object({
  id: z.string(),
  category_key: z.string(),
  name: z.string(),
  description: z.string().nullable(),
  sort_order: z.number(),
  is_active: z.boolean(),
  updated_at: z.string(),
});

export type FaqCategory = z.infer<typeof faqCategorySchema>;

export const faqArticleRowSchema = z.object({
  id: z.string(),
  slug: z.string(),
  category_id: z.string(),
  locale: z.string(),
  title: z.string(),
  summary: z.string().nullable(),
  status: z.enum(FAQ_STATUSES).catch('draft'),
  platforms: z.array(z.enum(FAQ_PLATFORMS).catch('all')),
  plans: z.array(z.enum(FAQ_PLANS).catch('all')),
  min_app_version: z.string().nullable(),
  max_app_version: z.string().nullable(),
  sort_order: z.number(),
  current_version: z.number(),
  published_version: z.number().nullable(),
  scheduled_at: z.string().nullable(),
  published_at: z.string().nullable(),
  updated_at: z.string(),
  updated_by: z.string().nullable(),
});

export type FaqArticleRow = z.infer<typeof faqArticleRowSchema>;

/// 詳細。ここでだけ本文を取得する。
export const faqArticleDetailSchema = faqArticleRowSchema.extend({
  body_markdown: z.string(),
  search_keywords: z.array(z.string()),
  archived_at: z.string().nullable(),
  created_at: z.string(),
});

export type FaqArticleDetail = z.infer<typeof faqArticleDetailSchema>;

export const faqVersionSchema = z.object({
  id: z.string(),
  article_id: z.string(),
  version: z.number(),
  title: z.string(),
  summary: z.string().nullable(),
  body_markdown: z.string(),
  search_keywords: z.array(z.string()),
  platforms: z.array(z.string()),
  plans: z.array(z.string()),
  min_app_version: z.string().nullable(),
  max_app_version: z.string().nullable(),
  change_note: z.string().nullable(),
  created_by: z.string().nullable(),
  created_at: z.string(),
});

export type FaqVersion = z.infer<typeof faqVersionSchema>;

export const faqSnapshotRowSchema = z.object({
  id: z.string(),
  snapshot_version: z.number(),
  locale: z.string(),
  checksum: z.string(),
  article_count: z.number(),
  created_at: z.string(),
});

export type FaqSnapshotRow = z.infer<typeof faqSnapshotRowSchema>;

export const faqSummarySchema = z.object({
  draftCount: z.number(),
  scheduledCount: z.number(),
  publishedCount: z.number(),
  archivedCount: z.number(),
  categoryCount: z.number(),
  snapshotVersion: z.number(),
  snapshotArticleCount: z.number(),
  snapshotGeneratedAt: z.string().nullable(),
  lastPublishedAt: z.string().nullable(),
  feedbackCount30d: z.number(),
  helpfulCount30d: z.number(),
  generatedAt: z.string(),
});

export type FaqSummary = z.infer<typeof faqSummarySchema>;

export const faqFeedbackSummarySchema = z.object({
  since: z.string(),
  helpfulCount: z.number(),
  notHelpfulCount: z.number(),
  reasonBreakdown: z.record(z.string(), z.number()),
  platformBreakdown: z.record(z.string(), z.number()),
  appVersionBreakdown: z.record(z.string(), z.number()),
  articles: z.array(
    z.object({
      articleId: z.string(),
      slug: z.string(),
      title: z.string(),
      helpfulCount: z.number(),
      notHelpfulCount: z.number(),
    }),
  ),
  generatedAt: z.string(),
});

export type FaqFeedbackSummary = z.infer<typeof faqFeedbackSummarySchema>;

export const saveDraftResultSchema = z.object({
  articleId: z.string(),
  currentVersion: z.number(),
  status: z.enum(FAQ_STATUSES).catch('draft'),
});

export const statusChangeResultSchema = z.object({
  articleId: z.string(),
  status: z.enum(FAQ_STATUSES).catch('draft'),
  publishedVersion: z.number().nullable().catch(null),
  currentVersion: z.number().nullable().catch(null),
});

export const snapshotResultSchema = z.object({
  snapshotVersion: z.number(),
  checksum: z.string(),
  articleCount: z.number(),
});
