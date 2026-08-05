import { z } from 'zod';

import {
  COMPONENT_IMPACTS,
  INCIDENT_SEVERITIES,
  INCIDENT_STATUSES,
  INCIDENT_TYPES,
  INCIDENT_VISIBILITIES,
} from './incidentTypes';

/// 外部応答はすべてここで検証してから UI へ渡す（Phase OPS-4）。

export const incidentSummarySchema = z.object({
  activeCount: z.number(),
  criticalCount: z.number(),
  majorCount: z.number(),
  monitoringCount: z.number(),
  scheduledCount: z.number(),
  overdueCount: z.number(),
  resolved24hCount: z.number(),
  bannerCount: z.number(),
  snapshotVersion: z.number(),
  snapshotAt: z.string().nullable().catch(null),
  generatedAt: z.string(),
});

export type IncidentSummary = z.infer<typeof incidentSummarySchema>;

/// 一覧行。作成者・更新者の ID は取得しない。
export const incidentRowSchema = z.object({
  id: z.string(),
  public_id: z.string(),
  title: z.string(),
  severity: z.enum(INCIDENT_SEVERITIES).catch('minor'),
  status: z.enum(INCIDENT_STATUSES).catch('draft'),
  visibility: z.enum(INCIDENT_VISIBILITIES).catch('internal'),
  incident_type: z.enum(INCIDENT_TYPES).catch('incident'),
  banner_enabled: z.boolean().catch(false),
  started_at: z.string(),
  scheduled_start_at: z.string().nullable().catch(null),
  scheduled_end_at: z.string().nullable().catch(null),
  resolved_at: z.string().nullable().catch(null),
  updated_at: z.string(),
  current_version: z.number().catch(1),
});

export type IncidentRow = z.infer<typeof incidentRowSchema>;

export const incidentComponentSchema = z.object({
  key: z.string(),
  name: z.string(),
  impact: z.enum(COMPONENT_IMPACTS).catch('operational'),
});

export type IncidentComponentRef = z.infer<typeof incidentComponentSchema>;

/// 詳細（RPC）。created_by / updated_by は返らない。
export const incidentDetailSchema = z.object({
  id: z.string(),
  publicId: z.string(),
  title: z.string(),
  summary: z.string(),
  severity: z.enum(INCIDENT_SEVERITIES).catch('minor'),
  status: z.enum(INCIDENT_STATUSES).catch('draft'),
  visibility: z.enum(INCIDENT_VISIBILITIES).catch('internal'),
  incidentType: z.enum(INCIDENT_TYPES).catch('incident'),
  bannerEnabled: z.boolean().catch(false),
  bannerDismissible: z.boolean().catch(true),
  bannerPriority: z.number().catch(0),
  relatedFaqSlug: z.string().nullable().catch(null),
  relatedTicketLabelKey: z.string().nullable().catch(null),
  startedAt: z.string().nullable().catch(null),
  resolvedAt: z.string().nullable().catch(null),
  cancelledAt: z.string().nullable().catch(null),
  scheduledStartAt: z.string().nullable().catch(null),
  scheduledEndAt: z.string().nullable().catch(null),
  createdAt: z.string().nullable().catch(null),
  updatedAt: z.string().nullable().catch(null),
  // Optimistic Lock の基準値。
  version: z.number(),
  componentKeys: z.array(incidentComponentSchema).catch([]),
});

export type IncidentDetail = z.infer<typeof incidentDetailSchema>;

/// 時系列。**公開文と内部メモは別のフィールドで返る**（混ぜない）。
export const incidentUpdateSchema = z.object({
  id: z.string(),
  version: z.number(),
  status: z.enum(INCIDENT_STATUSES).catch('draft'),
  isPublic: z.boolean().catch(false),
  publicMessage: z.string().nullable().catch(null),
  internalNote: z.string().nullable().catch(null),
  createdAt: z.string(),
});

export type IncidentUpdate = z.infer<typeof incidentUpdateSchema>;

export const incidentEventSchema = z.object({
  id: z.string(),
  eventType: z.string(),
  beforeValue: z.record(z.string(), z.unknown()).nullable().catch(null),
  afterValue: z.record(z.string(), z.unknown()).nullable().catch(null),
  createdAt: z.string(),
});

export type IncidentEvent = z.infer<typeof incidentEventSchema>;

export const incidentTimelineSchema = z.object({
  updates: z.array(incidentUpdateSchema).catch([]),
  events: z.array(incidentEventSchema).catch([]),
});

export type IncidentTimeline = z.infer<typeof incidentTimelineSchema>;

export const serviceComponentSchema = z.object({
  id: z.string(),
  componentKey: z.string(),
  name: z.string(),
  description: z.string().nullable().catch(null),
  sortOrder: z.number().catch(0),
  isActive: z.boolean().catch(true),
  usageCount: z.number().catch(0),
  impact: z.enum(COMPONENT_IMPACTS).catch('operational'),
});

export type ServiceComponent = z.infer<typeof serviceComponentSchema>;

export const snapshotResultSchema = z.object({
  snapshotVersion: z.number(),
  checksum: z.string(),
  incidentCount: z.number().catch(0),
  activeIncidentCount: z.number().catch(0),
});

export const versionResultSchema = z.object({
  version: z.number(),
});
