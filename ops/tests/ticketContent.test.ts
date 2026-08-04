import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  ALLOWED_TRANSITIONS,
  MAX_NOTE_LENGTH,
  MAX_REPLY_LENGTH,
  SLA_LABELS,
  TICKET_CATEGORIES,
  TICKET_PRIORITIES,
  TICKET_SOURCES,
  TICKET_STATUSES,
  TICKET_STATUS_LABELS,
  applyMacroTemplate,
  slaState,
} from '../src/features/tickets/ticketTypes';
import {
  TicketError,
  ticketErrorMessage,
  toTicketErrorCode,
} from '../src/features/tickets/ticketApi';
import {
  ticketDetailSchema,
  ticketMacroSchema,
  ticketRowSchema,
  ticketSummarySchema,
} from '../src/features/tickets/ticketSchemas';

/// Phase OPS-3 のテスト。**今回は実行していない**（後続のテスト Phase で実施）。

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');
const repoRoot = join(opsRoot, '..');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

// ------------------------------------------------------------
// 状態遷移
// ------------------------------------------------------------

describe('ALLOWED_TRANSITIONS', () => {
  it('すべての status が表に存在する', () => {
    for (const status of TICKET_STATUSES) {
      expect(ALLOWED_TRANSITIONS[status]).toBeDefined();
    }
  });

  it('遷移先が既知の status だけを含む', () => {
    for (const targets of Object.values(ALLOWED_TRANSITIONS)) {
      for (const target of targets) {
        expect(TICKET_STATUSES).toContain(target);
      }
    }
  });

  it('自分自身への遷移を含めない', () => {
    for (const [from, targets] of Object.entries(ALLOWED_TRANSITIONS)) {
      expect(targets).not.toContain(from);
    }
  });

  it('resolved から open へ直接戻せない', () => {
    expect(ALLOWED_TRANSITIONS.resolved).not.toContain('open');
  });

  it('closed からは再開（waiting_for_support）だけができる', () => {
    expect(ALLOWED_TRANSITIONS.closed).toEqual(['waiting_for_support']);
  });

  it('spam からは open にだけ戻せる', () => {
    expect(ALLOWED_TRANSITIONS.spam).toEqual(['open']);
  });

  it('closed / spam から resolved へ直接遷移できない', () => {
    expect(ALLOWED_TRANSITIONS.closed).not.toContain('resolved');
    expect(ALLOWED_TRANSITIONS.spam).not.toContain('resolved');
  });

  it('migration の ticket_status_transition_allowed と同じ組み合わせを持つ', () => {
    const sql = readText(
      join(repoRoot, 'supabase', 'migrations', '0032_ops_support_tickets.sql'),
    );
    // UI 側で許可している遷移は、必ず DB 側の表にも現れること。
    for (const [from, targets] of Object.entries(ALLOWED_TRANSITIONS)) {
      for (const target of targets) {
        expect(sql).toContain(`'${from}'`);
        expect(sql).toContain(`'${target}'`);
      }
    }
  });
});

// ------------------------------------------------------------
// allowlist
// ------------------------------------------------------------

describe('allowlist', () => {
  it('priority は 4 値のみ', () => {
    expect([...TICKET_PRIORITIES]).toEqual(['low', 'normal', 'high', 'urgent']);
  });

  it('category は 9 値のみ', () => {
    expect(TICKET_CATEGORIES.length).toBe(9);
    expect(TICKET_CATEGORIES).toContain('premium_billing');
  });

  it('source は 4 値のみ', () => {
    expect([...TICKET_SOURCES]).toEqual([
      'app_authenticated',
      'app_guest',
      'email_import',
      'ops_created',
    ]);
  });

  it('status ラベルが全 status に存在する（色だけに依存しない）', () => {
    for (const status of TICKET_STATUSES) {
      expect(TICKET_STATUS_LABELS[status].length).toBeGreaterThan(0);
    }
  });

  it('SLA ラベルが文字で表示できる', () => {
    expect(SLA_LABELS.ok).toBe('期限内');
    expect(SLA_LABELS.due_soon).toBe('まもなく期限');
    expect(SLA_LABELS.breached).toBe('超過');
  });

  it('本文・内部メモの上限が 5000 文字', () => {
    expect(MAX_REPLY_LENGTH).toBe(5000);
    expect(MAX_NOTE_LENGTH).toBe(5000);
  });
});

// ------------------------------------------------------------
// SLA
// ------------------------------------------------------------

describe('slaState', () => {
  const now = new Date('2026-01-10T12:00:00.000Z');

  it('期限まで余裕があれば ok', () => {
    expect(
      slaState({
        firstResponseDueAt: '2026-01-10T20:00:00.000Z',
        firstRespondedAt: null,
        status: 'new',
        now,
      }),
    ).toBe('ok');
  });

  it('期限まで 2 時間を切ると due_soon', () => {
    expect(
      slaState({
        firstResponseDueAt: '2026-01-10T13:30:00.000Z',
        firstRespondedAt: null,
        status: 'new',
        now,
      }),
    ).toBe('due_soon');
  });

  it('期限を過ぎたら breached', () => {
    expect(
      slaState({
        firstResponseDueAt: '2026-01-10T11:00:00.000Z',
        firstRespondedAt: null,
        status: 'waiting_for_support',
        now,
      }),
    ).toBe('breached');
  });

  it('初回返信済みなら none', () => {
    expect(
      slaState({
        firstResponseDueAt: '2026-01-10T11:00:00.000Z',
        firstRespondedAt: '2026-01-10T10:00:00.000Z',
        status: 'waiting_for_user',
        now,
      }),
    ).toBe('none');
  });

  it('closed / spam / resolved は none', () => {
    for (const status of ['closed', 'spam', 'resolved'] as const) {
      expect(
        slaState({
          firstResponseDueAt: '2026-01-10T11:00:00.000Z',
          firstRespondedAt: null,
          status,
          now,
        }),
      ).toBe('none');
    }
  });

  it('期限が無い / 不正な日付なら none', () => {
    expect(
      slaState({
        firstResponseDueAt: null,
        firstRespondedAt: null,
        status: 'new',
        now,
      }),
    ).toBe('none');
    expect(
      slaState({
        firstResponseDueAt: 'not-a-date',
        firstRespondedAt: null,
        status: 'new',
        now,
      }),
    ).toBe('none');
  });
});

// ------------------------------------------------------------
// Macro
// ------------------------------------------------------------

describe('applyMacroTemplate', () => {
  it('public_id と app_name を差し込む', () => {
    expect(
      applyMacroTemplate('{{public_id}} / {{app_name}}', {
        publicId: 'CLST-20260110-AB12CD',
      }),
    ).toBe('CLST-20260110-AB12CD / CLOSETTA');
  });

  it('同じ差し込みが複数あってもすべて置換する', () => {
    expect(
      applyMacroTemplate('{{public_id}}{{public_id}}', { publicId: 'X' }),
    ).toBe('XX');
  });

  it('未知の差し込みは置換しない（そのまま残す）', () => {
    const out = applyMacroTemplate(
      '{{user_email}} {{user_id}} {{name}}',
      { publicId: 'X' },
    );
    expect(out).toBe('{{user_email}} {{user_id}} {{name}}');
  });

  it('氏名・メール・User ID を自動で入れる実装が無い', () => {
    const source = readText(
      join(opsRoot, 'src', 'features', 'tickets', 'ticketTypes.ts'),
    );
    expect(source).not.toContain('{{email}}');
    expect(source).not.toContain('{{user_id}}');
    expect(source).not.toContain('{{user_name}}');
  });
});

// ------------------------------------------------------------
// エラー変換
// ------------------------------------------------------------

describe('toTicketErrorCode / ticketErrorMessage', () => {
  it('40001 を Version Conflict に変換する', () => {
    expect(toTicketErrorCode({ code: '40001' })).toBe(
      'OPS_TICKET_VERSION_CONFLICT',
    );
  });

  it('42501 / 403 を Forbidden に変換する', () => {
    expect(toTicketErrorCode({ code: '42501' })).toBe('OPS_TICKET_FORBIDDEN');
    expect(toTicketErrorCode({ status: 403 })).toBe('OPS_TICKET_FORBIDDEN');
  });

  it('429 を Rate Limited に変換する', () => {
    expect(toTicketErrorCode({ status: 429 })).toBe('OPS_TICKET_RATE_LIMITED');
  });

  it('未知の例外は UNEXPECTED になる', () => {
    expect(toTicketErrorCode(new Error('boom'))).toBe('OPS_TICKET_UNEXPECTED');
    expect(toTicketErrorCode(null)).toBe('OPS_TICKET_UNEXPECTED');
    expect(toTicketErrorCode('文字列')).toBe('OPS_TICKET_UNEXPECTED');
  });

  it('TicketError はコードをそのまま保つ', () => {
    expect(toTicketErrorCode(new TicketError('OPS_TICKET_NOT_FOUND'))).toBe(
      'OPS_TICKET_NOT_FOUND',
    );
  });

  it('表示文言に SQL・例外本文・スタックが混ざらない', () => {
    const codes = [
      'OPS_TICKET_FORBIDDEN',
      'OPS_TICKET_NOT_FOUND',
      'OPS_TICKET_VERSION_CONFLICT',
      'OPS_TICKET_INVALID_STATUS',
      'OPS_TICKET_ALREADY_CLOSED',
      'OPS_TICKET_RATE_LIMITED',
      'OPS_TICKET_SEND_FAILED',
      'OPS_TICKET_UNEXPECTED',
    ] as const;
    for (const code of codes) {
      const message = ticketErrorMessage(code);
      expect(message.length).toBeGreaterThan(0);
      expect(message).not.toMatch(/select |insert |update |delete |pgrst|at /i);
    }
  });

  it('例外本文をそのまま UI へ渡す実装が無い', () => {
    const source = readText(
      join(opsRoot, 'src', 'features', 'tickets', 'ticketApi.ts'),
    );
    expect(source).not.toContain('error.message)');
    expect(source).not.toContain('String(error)');
  });
});

// ------------------------------------------------------------
// スキーマ
// ------------------------------------------------------------

describe('ticketSchemas', () => {
  it('未知の status / priority を既定値へ丸める', () => {
    const row = ticketRowSchema.parse({
      id: 'a',
      public_id: 'CLST-20260110-AB12CD',
      subject: 'x',
      status: 'unknown_status',
      priority: 'unknown_priority',
      category: 'unknown_category',
      source: 'unknown_source',
      assigned_admin_id: null,
      unread_by_admin: true,
      first_response_due_at: null,
      first_responded_at: null,
      last_message_at: null,
      created_at: '2026-01-10T00:00:00.000Z',
      updated_at: '2026-01-10T00:00:00.000Z',
    });
    expect(row.status).toBe('new');
    expect(row.priority).toBe('normal');
    expect(row.category).toBe('other');
  });

  it('一覧行にメール・User ID を含めない', () => {
    const keys = Object.keys(ticketRowSchema.shape);
    expect(keys).not.toContain('contact_email');
    expect(keys).not.toContain('contact_email_hash');
    expect(keys).not.toContain('user_id');
    expect(keys).not.toContain('guest_access_token_hash');
  });

  it('詳細はマスク済みメールだけを持つ', () => {
    const keys = Object.keys(ticketDetailSchema.shape);
    expect(keys).toContain('contactEmailMasked');
    expect(keys).not.toContain('contactEmail');
    expect(keys).not.toContain('guestAccessToken');
    expect(keys).not.toContain('guestAccessTokenHash');
  });

  it('概要が取得できない場合に 0 を作らない（必須項目のまま）', () => {
    expect(() => ticketSummarySchema.parse({})).toThrow();
  });

  it('Macro スキーマが本文テンプレートを保持する', () => {
    const macro = ticketMacroSchema.parse({
      id: 'm1',
      name: '不具合の一次返信',
      category: 'bug',
      subject_template: null,
      body_template: 'お問い合わせ {{public_id}} を確認しました。',
      is_active: true,
      updated_at: '2026-01-10T00:00:00.000Z',
    });
    expect(macro.body_template).toContain('{{public_id}}');
    expect(Object.keys(ticketMacroSchema.shape)).not.toContain('created_by');
  });
});

// ------------------------------------------------------------
// 画面のガードレール（ソース検査）
// ------------------------------------------------------------

describe('Ops 画面のガードレール', () => {
  const files = [
    'src/features/tickets/TicketListPage.tsx',
    'src/features/tickets/TicketDetailPage.tsx',
    'src/features/tickets/TicketMacrosPage.tsx',
  ];

  it('dangerouslySetInnerHTML を使わない', () => {
    for (const file of files) {
      expect(readText(join(opsRoot, file))).not.toContain(
        'dangerouslySetInnerHTML',
      );
    }
  });

  it('本文を自動リンク化しない', () => {
    for (const file of files) {
      const source = readText(join(opsRoot, file));
      expect(source).not.toContain('<a href={');
      expect(source).not.toContain('linkify');
    }
  });

  it('service_role をブラウザ側に持たない', () => {
    for (const file of files) {
      expect(readText(join(opsRoot, file))).not.toContain('service_role');
    }
    expect(readText(join(opsRoot, 'src/features/tickets/ticketApi.ts'))).not.toContain(
      'service_role',
    );
  });

  it('高権限操作の表示を Permission で分岐している', () => {
    const detail = readText(join(opsRoot, 'src/features/tickets/TicketDetailPage.tsx'));
    expect(detail).toContain('ticket.reply');
    expect(detail).toContain('ticket.assign');
    expect(detail).toContain('ticket.manage');
  });

  it('内部メモに「内部メモ」の文字ラベルを付ける（色だけに依存しない）', () => {
    const detail = readText(join(opsRoot, 'src/features/tickets/TicketDetailPage.tsx'));
    expect(detail).toContain('内部メモ');
  });

  it('Optimistic Lock の値を送っている', () => {
    const api = readText(join(opsRoot, 'src/features/tickets/ticketApi.ts'));
    expect(api).toContain('expected_updated_at');
  });
});
