import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  ALLOWED_INCIDENT_TRANSITIONS,
  COMPONENT_IMPACTS,
  COMPONENT_IMPACT_LABELS,
  CONFIRM_PUBLISH,
  CONFIRM_REOPEN,
  CONFIRM_RESOLVE,
  INCIDENT_SEVERITIES,
  INCIDENT_SEVERITY_LABELS,
  INCIDENT_STATUSES,
  INCIDENT_STATUS_LABELS,
  INCIDENT_TYPES,
  INCIDENT_VISIBILITIES,
  MAX_INTERNAL_NOTE_LENGTH,
  MAX_PUBLIC_MESSAGE_LENGTH,
  MAX_SCHEDULE_DAYS,
  MAX_SUMMARY_LENGTH,
  MAX_TITLE_LENGTH,
  findContentViolations,
  isActiveStatus,
  isScheduleOverdue,
  validateSchedule,
} from '../src/features/incidents/incidentTypes';
import {
  IncidentError,
  incidentErrorMessage,
  toIncidentErrorCode,
} from '../src/features/incidents/incidentApi';
import {
  incidentDetailSchema,
  incidentRowSchema,
  incidentSummarySchema,
  incidentTimelineSchema,
  incidentUpdateSchema,
} from '../src/features/incidents/incidentSchemas';

/// Phase OPS-4 のテスト。**今回は実行していない**（後続のテスト Phase で実施）。

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');
const repoRoot = join(opsRoot, '..');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

// ------------------------------------------------------------
// 状態遷移
// ------------------------------------------------------------

describe('ALLOWED_INCIDENT_TRANSITIONS', () => {
  it('すべての status が表に存在する', () => {
    for (const status of INCIDENT_STATUSES) {
      expect(ALLOWED_INCIDENT_TRANSITIONS[status]).toBeDefined();
    }
  });

  it('遷移先が既知の status だけを含む', () => {
    for (const targets of Object.values(ALLOWED_INCIDENT_TRANSITIONS)) {
      for (const target of targets) {
        expect(INCIDENT_STATUSES).toContain(target);
      }
    }
  });

  it('自分自身への遷移を含めない', () => {
    for (const [from, targets] of Object.entries(ALLOWED_INCIDENT_TRANSITIONS)) {
      expect(targets).not.toContain(from);
    }
  });

  it('draft から resolved へ直接行けない', () => {
    expect(ALLOWED_INCIDENT_TRANSITIONS.draft).not.toContain('resolved');
  });

  it('monitoring から identified へ戻れない', () => {
    expect(ALLOWED_INCIDENT_TRANSITIONS.monitoring).not.toContain('identified');
  });

  it('resolved からは再発（investigating）だけ', () => {
    expect(ALLOWED_INCIDENT_TRANSITIONS.resolved).toEqual(['investigating']);
  });

  it('cancelled からは draft だけ', () => {
    expect(ALLOWED_INCIDENT_TRANSITIONS.cancelled).toEqual(['draft']);
  });

  it('migration の incident_transition_allowed と同じ値を使う', () => {
    const sql = readText(
      join(repoRoot, 'supabase', 'migrations', '0034_ops_incident_status.sql'),
    );
    for (const [from, targets] of Object.entries(ALLOWED_INCIDENT_TRANSITIONS)) {
      expect(sql).toContain(`'${from}'`);
      for (const target of targets) {
        expect(sql).toContain(`'${target}'`);
      }
    }
  });

  it('isActiveStatus が進行中だけ true', () => {
    expect(isActiveStatus('investigating')).toBe(true);
    expect(isActiveStatus('identified')).toBe(true);
    expect(isActiveStatus('monitoring')).toBe(true);
    expect(isActiveStatus('draft')).toBe(false);
    expect(isActiveStatus('scheduled')).toBe(false);
    expect(isActiveStatus('resolved')).toBe(false);
    expect(isActiveStatus('cancelled')).toBe(false);
  });
});

// ------------------------------------------------------------
// allowlist / ラベル
// ------------------------------------------------------------

describe('allowlist', () => {
  it('severity は 4 値のみ', () => {
    expect([...INCIDENT_SEVERITIES]).toEqual([
      'maintenance',
      'minor',
      'major',
      'critical',
    ]);
  });

  it('status は 7 値のみ', () => {
    expect(INCIDENT_STATUSES.length).toBe(7);
  });

  it('visibility は internal / public のみ', () => {
    expect([...INCIDENT_VISIBILITIES]).toEqual(['internal', 'public']);
  });

  it('type は 3 値のみ', () => {
    expect(INCIDENT_TYPES.length).toBe(3);
  });

  it('impact は 5 値のみ', () => {
    expect(COMPONENT_IMPACTS.length).toBe(5);
  });

  it('すべての状態・重大度・影響度に日本語ラベルがある（色だけに頼らない）', () => {
    for (const status of INCIDENT_STATUSES) {
      expect(INCIDENT_STATUS_LABELS[status].length).toBeGreaterThan(0);
    }
    for (const severity of INCIDENT_SEVERITIES) {
      expect(INCIDENT_SEVERITY_LABELS[severity].length).toBeGreaterThan(0);
    }
    for (const impact of COMPONENT_IMPACTS) {
      expect(COMPONENT_IMPACT_LABELS[impact].length).toBeGreaterThan(0);
    }
  });

  it('文字数上限が migration と一致する', () => {
    expect(MAX_TITLE_LENGTH).toBe(120);
    expect(MAX_SUMMARY_LENGTH).toBe(500);
    expect(MAX_PUBLIC_MESSAGE_LENGTH).toBe(2000);
    expect(MAX_INTERNAL_NOTE_LENGTH).toBe(4000);
    expect(MAX_SCHEDULE_DAYS).toBe(180);
  });

  it('確認入力の文言が仕様どおり', () => {
    expect(CONFIRM_PUBLISH).toBe('公開');
    expect(CONFIRM_RESOLVE).toBe('解決');
    expect(CONFIRM_REOPEN).toBe('再発');
  });
});

// ------------------------------------------------------------
// 内容検証
// ------------------------------------------------------------

describe('findContentViolations', () => {
  it('普通の文章は違反にしない', () => {
    expect(findContentViolations('一部の機能で不具合が発生しています。')).toEqual(
      [],
    );
  });

  it('HTML を検知する', () => {
    expect(findContentViolations('<div>x</div>')).toContain('html');
    expect(findContentViolations('<!-- comment -->')).toContain('html');
    expect(findContentViolations('</p>')).toContain('html');
  });

  it('画像を検知する', () => {
    expect(findContentViolations('![alt](a.png)')).toContain('image');
  });

  it('外部リンク・URL を検知する', () => {
    expect(findContentViolations('https://example.com')).toContain(
      'external_link',
    );
    expect(findContentViolations('http://example.com')).toContain(
      'external_link',
    );
    expect(findContentViolations('www.example.com')).toContain('external_link');
    expect(findContentViolations('javascript:alert(1)')).toContain(
      'external_link',
    );
    expect(findContentViolations('data:text/html,x')).toContain(
      'external_link',
    );
  });

  it('複数の違反をまとめて返す', () => {
    const violations = findContentViolations('<b>x</b> https://e.com ![a](b)');
    expect(violations).toContain('html');
    expect(violations).toContain('image');
    expect(violations).toContain('external_link');
  });
});

describe('validateSchedule', () => {
  const now = new Date('2026-01-10T00:00:00.000Z');

  it('両方空なら ok', () => {
    expect(validateSchedule('', '', now)).toBe('ok');
  });

  it('片方だけなら incomplete', () => {
    expect(validateSchedule('2026-01-11T00:00', '', now)).toBe('incomplete');
    expect(validateSchedule('', '2026-01-11T00:00', now)).toBe('incomplete');
  });

  it('開始 >= 終了なら order', () => {
    expect(validateSchedule('2026-01-12T00:00', '2026-01-11T00:00', now)).toBe(
      'order',
    );
    expect(validateSchedule('2026-01-11T00:00', '2026-01-11T00:00', now)).toBe(
      'order',
    );
  });

  it('180 日を超えたら too_far', () => {
    expect(validateSchedule('2026-08-01T00:00', '2026-08-02T00:00', now)).toBe(
      'too_far',
    );
  });

  it('正しい期間は ok', () => {
    expect(validateSchedule('2026-01-11T00:00', '2026-01-11T02:00', now)).toBe(
      'ok',
    );
  });

  it('不正な日付は incomplete', () => {
    expect(validateSchedule('not-a-date', 'also-bad', now)).toBe('incomplete');
  });
});

describe('isScheduleOverdue', () => {
  const now = new Date('2026-01-10T12:00:00.000Z');

  it('終了予定を過ぎていれば true', () => {
    expect(
      isScheduleOverdue('2026-01-10T11:00:00.000Z', 'investigating', now),
    ).toBe(true);
  });

  it('解決済み・取消では false', () => {
    expect(
      isScheduleOverdue('2026-01-10T11:00:00.000Z', 'resolved', now),
    ).toBe(false);
    expect(
      isScheduleOverdue('2026-01-10T11:00:00.000Z', 'cancelled', now),
    ).toBe(false);
  });

  it('予定が無い / 不正なら false', () => {
    expect(isScheduleOverdue(null, 'investigating', now)).toBe(false);
    expect(isScheduleOverdue('not-a-date', 'investigating', now)).toBe(false);
  });
});

// ------------------------------------------------------------
// エラー変換
// ------------------------------------------------------------

describe('toIncidentErrorCode / incidentErrorMessage', () => {
  it('40001 を Version Conflict に変換する', () => {
    expect(toIncidentErrorCode({ code: '40001' })).toBe(
      'OPS_INCIDENT_VERSION_CONFLICT',
    );
  });

  it('遷移エラー・内容エラー・予定エラーを区別する', () => {
    expect(
      toIncidentErrorCode({ message: 'INCIDENT_INVALID_TRANSITION' }),
    ).toBe('OPS_INCIDENT_INVALID_TRANSITION');
    expect(toIncidentErrorCode({ message: 'INCIDENT_INVALID_CONTENT' })).toBe(
      'OPS_INCIDENT_INVALID_CONTENT',
    );
    expect(toIncidentErrorCode({ message: 'INCIDENT_INVALID_SCHEDULE' })).toBe(
      'OPS_INCIDENT_INVALID_SCHEDULE',
    );
  });

  it('42501 / 403 を Forbidden に変換する', () => {
    expect(toIncidentErrorCode({ code: '42501' })).toBe(
      'OPS_INCIDENT_FORBIDDEN',
    );
    expect(toIncidentErrorCode({ status: 403 })).toBe('OPS_INCIDENT_FORBIDDEN');
  });

  it('未知の例外は UNEXPECTED になる', () => {
    expect(toIncidentErrorCode(new Error('boom'))).toBe(
      'OPS_INCIDENT_UNEXPECTED',
    );
    expect(toIncidentErrorCode(null)).toBe('OPS_INCIDENT_UNEXPECTED');
    expect(toIncidentErrorCode('文字列')).toBe('OPS_INCIDENT_UNEXPECTED');
  });

  it('IncidentError はコードをそのまま保つ', () => {
    expect(toIncidentErrorCode(new IncidentError('OPS_INCIDENT_NOT_FOUND'))).toBe(
      'OPS_INCIDENT_NOT_FOUND',
    );
  });

  it('表示文言に SQL・例外本文・スタックが混ざらない', () => {
    const codes = [
      'OPS_INCIDENT_FORBIDDEN',
      'OPS_INCIDENT_NOT_FOUND',
      'OPS_INCIDENT_VERSION_CONFLICT',
      'OPS_INCIDENT_INVALID_TRANSITION',
      'OPS_INCIDENT_INVALID_CONTENT',
      'OPS_INCIDENT_INVALID_SCHEDULE',
      'OPS_INCIDENT_PUBLISH_FAILED',
      'OPS_INCIDENT_SNAPSHOT_FAILED',
      'OPS_INCIDENT_UNEXPECTED',
    ] as const;
    for (const code of codes) {
      const message = incidentErrorMessage(code);
      expect(message.length).toBeGreaterThan(0);
      expect(message).not.toMatch(/select |insert |update |delete |pgrst/i);
    }
  });
});

// ------------------------------------------------------------
// スキーマ
// ------------------------------------------------------------

describe('incidentSchemas', () => {
  it('未知の severity / status を既定値へ丸める', () => {
    const row = incidentRowSchema.parse({
      id: 'i1',
      public_id: 'INC-20260110-AB12CD',
      title: 'x',
      severity: 'unknown',
      status: 'unknown',
      visibility: 'unknown',
      incident_type: 'unknown',
      banner_enabled: null,
      started_at: '2026-01-10T00:00:00.000Z',
      scheduled_start_at: null,
      scheduled_end_at: null,
      resolved_at: null,
      updated_at: '2026-01-10T00:00:00.000Z',
      current_version: null,
    });
    expect(row.severity).toBe('minor');
    expect(row.status).toBe('draft');
    expect(row.visibility).toBe('internal');
    expect(row.incident_type).toBe('incident');
    expect(row.current_version).toBe(1);
  });

  it('一覧行に created_by / updated_by を含めない', () => {
    const keys = Object.keys(incidentRowSchema.shape);
    expect(keys).not.toContain('created_by');
    expect(keys).not.toContain('updated_by');
  });

  it('詳細に created_by / updated_by を含めない', () => {
    const keys = Object.keys(incidentDetailSchema.shape);
    expect(keys).not.toContain('createdBy');
    expect(keys).not.toContain('updatedBy');
    expect(keys).toContain('version');
  });

  it('Update は公開文と内部メモを別フィールドで持つ', () => {
    const keys = Object.keys(incidentUpdateSchema.shape);
    expect(keys).toContain('publicMessage');
    expect(keys).toContain('internalNote');
    expect(keys).toContain('isPublic');
  });

  it('時系列が updates と events に分かれている', () => {
    const parsed = incidentTimelineSchema.parse({
      updates: [],
      events: [],
    });
    expect(parsed.updates).toEqual([]);
    expect(parsed.events).toEqual([]);
  });

  it('概要が取得できない場合に 0 を作らない（必須項目のまま）', () => {
    expect(() => incidentSummarySchema.parse({})).toThrow();
  });
});

// ------------------------------------------------------------
// 画面のガードレール（ソース検査）
// ------------------------------------------------------------

describe('Ops 画面のガードレール', () => {
  const listPage = readText(
    join(opsRoot, 'src/features/incidents/IncidentListPage.tsx'),
  );
  const detailPage = readText(
    join(opsRoot, 'src/features/incidents/IncidentDetailPage.tsx'),
  );
  const editorPage = readText(
    join(opsRoot, 'src/features/incidents/IncidentEditorPage.tsx'),
  );
  const componentsPage = readText(
    join(opsRoot, 'src/features/incidents/IncidentComponentsPage.tsx'),
  );
  const api = readText(join(opsRoot, 'src/features/incidents/incidentApi.ts'));
  const pages = [listPage, detailPage, editorPage, componentsPage];

  it('dangerouslySetInnerHTML を使わない', () => {
    for (const page of pages) {
      expect(page).not.toContain('dangerouslySetInnerHTML');
    }
  });

  it('本文を自動リンク化しない', () => {
    for (const page of pages) {
      expect(page).not.toContain('<a href={');
      expect(page).not.toContain('linkify');
    }
  });

  it('service_role をブラウザ側に持たない', () => {
    for (const page of [...pages, api]) {
      expect(page).not.toContain('service_role');
    }
  });

  it('Public Snapshot テーブルを直接 SELECT しない', () => {
    for (const page of [...pages, api]) {
      expect(page).not.toContain("from('public_status_snapshots')");
    }
  });

  it('公開更新と内部メモが別の State・別のボタンになっている', () => {
    expect(detailPage).toContain('publicMessage');
    expect(detailPage).toContain('internalNote');
    expect(detailPage).toContain('公開更新を追加');
    expect(detailPage).toContain('内部メモを追加');
  });

  it('公開更新に「公開」の確認入力がある', () => {
    expect(detailPage).toContain('CONFIRM_PUBLISH');
    expect(detailPage).toContain('confirmText.trim() !== CONFIRM_PUBLISH');
  });

  it('解決・再発に確認入力がある', () => {
    expect(detailPage).toContain('CONFIRM_RESOLVE');
    expect(detailPage).toContain('CONFIRM_REOPEN');
    expect(detailPage).toContain('statusConfirmed');
  });

  it('再発時に新規作成の選択肢を明示する', () => {
    expect(detailPage).toContain('新しい障害情報を作成');
  });

  it('高権限操作を PermissionGate で分岐している', () => {
    expect(detailPage).toContain('incident.write');
    expect(componentsPage).toContain('incident.write');
  });

  it('Optimistic Lock の値を送っている', () => {
    expect(api).toContain('p_expected_version');
    expect(detailPage).toContain('expectedVersion: version');
  });

  it('入力欄で HTML・URL を先に弾く', () => {
    expect(editorPage).toContain('findContentViolations');
    expect(detailPage).toContain('findContentViolations');
    expect(componentsPage).toContain('findContentViolations');
  });

  it('関連 FAQ は slug のみ（URL を入力させない）', () => {
    expect(editorPage).toContain('^[a-z0-9][a-z0-9-]{1,79}$');
    expect(editorPage).toContain('URL は入力できません');
  });

  it('Component の Key を編集で送らない（新規のみ）', () => {
    expect(componentsPage).toContain('componentKey: null');
    expect(componentsPage).toContain('変更不可');
  });

  it('エラーが固定文言 + コードのみ', () => {
    for (const page of pages) {
      expect(page).toContain('incidentErrorMessage');
    }
  });

  it('例外本文をそのまま UI へ渡さない', () => {
    expect(api).not.toContain('error.message)');
    expect(api).not.toContain('String(error)');
  });
});

// ------------------------------------------------------------
// Push を自動送信しない
// ------------------------------------------------------------

describe('Incident から Push を自動送信しない', () => {
  const detailPage = readText(
    join(opsRoot, 'src/features/incidents/IncidentDetailPage.tsx'),
  );
  const api = readText(join(opsRoot, 'src/features/incidents/incidentApi.ts'));

  it('通知系 API を呼ばない', () => {
    for (const source of [detailPage, api]) {
      expect(source).not.toContain('sendBroadcast');
      expect(source).not.toContain('enqueue');
      expect(source).not.toContain('notification_jobs');
      // 通知センター側の手順を説明する文言（内容確認（dryRun）…）は許す。
      // **この画面から dryRun / 送信を実行しない**ことを見る。
      expect(source).not.toContain('dryRun:');
      expect(source).not.toContain('dryRun=');
      expect(source).not.toContain('functions.invoke');
    }
  });

  it('通知センターへは Link で遷移するだけ', () => {
    expect(detailPage).toContain('/notifications/new');
    expect(detailPage).toContain('Push を自動送信しません');
  });

  it('title / body / route を通知 API へ渡すコードが無い', () => {
    expect(api).not.toContain('notificationApi');
    expect(detailPage).not.toContain('notificationApi');
  });

  it('一覧にも自動送信しない旨を明示する', () => {
    const listPage = readText(
      join(opsRoot, 'src/features/incidents/IncidentListPage.tsx'),
    );
    expect(listPage).toContain('自動送信しません');
  });
});

// ------------------------------------------------------------
// migration との整合
// ------------------------------------------------------------

describe('migration 0034 との整合', () => {
  const sql = readText(
    join(repoRoot, 'supabase', 'migrations', '0034_ops_incident_status.sql'),
  );

  it('画面が使う値がすべて DB の CHECK に入っている', () => {
    for (const value of [
      ...INCIDENT_SEVERITIES,
      ...INCIDENT_STATUSES,
      ...INCIDENT_VISIBILITIES,
      ...INCIDENT_TYPES,
      ...COMPONENT_IMPACTS,
    ]) {
      expect(sql).toContain(`'${value}'`);
    }
  });

  it('Ops が呼ぶ RPC が migration に存在する', () => {
    for (const rpc of [
      'get_ops_incident_summary',
      'get_ops_incident',
      'get_ops_incident_timeline',
      'get_ops_component_status',
      'save_ops_incident_draft',
      'publish_ops_incident',
      'schedule_ops_maintenance',
      'add_ops_incident_update',
      'change_ops_incident_status',
      'set_ops_incident_components',
      'set_ops_incident_banner',
      'save_ops_service_component',
      'rebuild_ops_status_snapshot',
    ]) {
      expect(sql).toContain(`create or replace function public.${rpc}`);
    }
  });
});
