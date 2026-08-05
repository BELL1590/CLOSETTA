import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import {
  OUTBOX_CHANNELS,
  OUTBOX_CHANNEL_LABELS,
  OUTBOX_STATUSES,
  OUTBOX_STATUS_HINTS,
  OUTBOX_STATUS_LABELS,
  PUSH_DELIVERY_DISCLAIMER,
  PUSH_JOB_STATUSES,
  PUSH_JOB_STATUS_LABELS,
  notificationStatusLabel,
  outboxErrorLabel,
  pushJobStatusLabel,
} from '../src/features/tickets/ticketTypes';
import {
  notificationOutboxSummarySchema,
  ticketNotificationDetailSchema,
  ticketNotificationStateSchema,
  ticketPushJobStateSchema,
} from '../src/features/tickets/ticketSchemas';

/// Phase OPS-3.1 のテスト。**今回は実行していない**（後続のテスト Phase で実施）。

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');
const repoRoot = join(opsRoot, '..');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

// ------------------------------------------------------------
// ラベル
// ------------------------------------------------------------

describe('通知状態のラベル', () => {
  it('すべての status に日本語ラベルがある（色だけに頼らない）', () => {
    for (const status of OUTBOX_STATUSES) {
      expect(OUTBOX_STATUS_LABELS[status].length).toBeGreaterThan(0);
    }
  });

  it('すべての channel に日本語ラベルがある', () => {
    for (const channel of OUTBOX_CHANNELS) {
      expect(OUTBOX_CHANNEL_LABELS[channel].length).toBeGreaterThan(0);
    }
  });

  it('メールは未実装であることをラベルで示す', () => {
    expect(OUTBOX_CHANNEL_LABELS.email_pending).toContain('未実装');
  });

  it('Guest は通知不可と表示する', () => {
    expect(notificationStatusLabel('pending', false)).toBe('Guest（通知不可）');
    expect(notificationStatusLabel(null, false)).toBe('Guest（通知不可）');
    expect(notificationStatusLabel('sent', false)).toBe('Guest（通知不可）');
  });

  it('認証済みは status のラベルを返す', () => {
    expect(notificationStatusLabel('pending', true)).toBe('通知待ち');
    expect(notificationStatusLabel('sent', true)).toBe('Pushキュー投入済み');
    expect(notificationStatusLabel('failed', true)).toBe('Push登録失敗');
    expect(notificationStatusLabel('skipped', true)).toBe('通知対象外');
  });

  it('通知がまだ無いときは "-"', () => {
    expect(notificationStatusLabel(null, true)).toBe('-');
    expect(notificationStatusLabel('', true)).toBe('-');
  });

  it('未知の status はそのまま出す（勝手に成功扱いにしない）', () => {
    expect(notificationStatusLabel('unknown_status', true)).toBe(
      'unknown_status',
    );
  });

  it('エラーコードを日本語へ変換する', () => {
    expect(outboxErrorLabel('GUEST_NOTIFICATION_UNAVAILABLE')).toBe(
      '未ログインのため通知できません',
    );
    expect(outboxErrorLabel('ENQUEUE_FAILED')).toBe('通知の登録に失敗しました');
    expect(outboxErrorLabel(null)).toBeNull();
    expect(outboxErrorLabel('')).toBeNull();
  });

  it('未知のエラーコードはそのまま出す', () => {
    expect(outboxErrorLabel('SOMETHING_NEW')).toBe('SOMETHING_NEW');
  });
});

// ------------------------------------------------------------
// スキーマ
// ------------------------------------------------------------

describe('通知スキーマ', () => {
  it('一覧用の状態を読める', () => {
    const parsed = ticketNotificationStateSchema.parse({
      ticketId: 't1',
      adminUnreadCount: 3,
      hasUser: true,
      notificationStatus: 'sent',
      lastFailureCode: null,
    });
    expect(parsed.adminUnreadCount).toBe(3);
  });

  it('欠損値を安全側へ丸める', () => {
    const parsed = ticketNotificationStateSchema.parse({
      ticketId: 't1',
      adminUnreadCount: null,
      hasUser: null,
      notificationStatus: 42,
      lastFailureCode: 42,
    });
    expect(parsed.adminUnreadCount).toBe(0);
    expect(parsed.hasUser).toBe(false);
    expect(parsed.notificationStatus).toBeNull();
  });

  it('一覧用の状態に Token・メールを含めない', () => {
    const keys = Object.keys(ticketNotificationStateSchema.shape);
    expect(keys).not.toContain('pushToken');
    expect(keys).not.toContain('guestAccessToken');
    expect(keys).not.toContain('contactEmail');
    expect(keys).not.toContain('recipientUserId');
  });

  it('詳細に利用者未読と運営未読が分かれている', () => {
    const keys = Object.keys(ticketNotificationDetailSchema.shape);
    expect(keys).toContain('userUnreadCount');
    expect(keys).toContain('adminUnreadCount');
  });

  it('詳細に Token・メール・本文を含めない', () => {
    const keys = Object.keys(ticketNotificationDetailSchema.shape);
    expect(keys).not.toContain('pushToken');
    expect(keys).not.toContain('guestAccessToken');
    expect(keys).not.toContain('contactEmail');
    expect(keys).not.toContain('body');
    expect(keys).not.toContain('messageBody');
  });

  it('Outbox サマリが件数だけを持つ', () => {
    const parsed = notificationOutboxSummarySchema.parse({
      pending: 1,
      processing: 0,
      sent: 5,
      failed: 2,
      skipped: 3,
      generatedAt: '2026-01-10T00:00:00Z',
    });
    expect(parsed.failed).toBe(2);
    expect(Object.keys(notificationOutboxSummarySchema.shape)).not.toContain(
      'rows',
    );
  });

  it('サマリの取得失敗を 0 で埋めない（生成時刻は必須）', () => {
    expect(() => notificationOutboxSummarySchema.parse({})).toThrow();
  });
});

// ------------------------------------------------------------
// 画面のガードレール（ソース検査）
// ------------------------------------------------------------

describe('Ops 画面のガードレール', () => {
  const listPage = readText(
    join(opsRoot, 'src/features/tickets/TicketListPage.tsx'),
  );
  const detailPage = readText(
    join(opsRoot, 'src/features/tickets/TicketDetailPage.tsx'),
  );
  const api = readText(join(opsRoot, 'src/features/tickets/ticketApi.ts'));

  it('Outbox テーブルを直接 SELECT しない（集計 RPC のみ）', () => {
    for (const source of [listPage, detailPage, api]) {
      expect(source).not.toContain(
        "from('support_ticket_notification_outbox')",
      );
      expect(source).not.toContain("from('support_ticket_read_states')");
      expect(source).not.toContain("from('device_push_tokens')");
      expect(source).not.toContain("from('notification_jobs')");
    }
  });

  it('Push Token・Guest Token を扱わない', () => {
    for (const source of [listPage, detailPage, api]) {
      expect(source).not.toContain('pushToken');
      expect(source).not.toContain('guestAccessToken');
      expect(source).not.toContain('token');
    }
  });

  it('一覧に未読・通知の列がある', () => {
    expect(listPage).toContain('通知');
    expect(listPage).toContain('adminUnreadCount');
    expect(listPage).toContain('notificationStatusLabel');
  });

  it('一覧に通知失敗・Guest の絞り込みがある', () => {
    expect(listPage).toContain('通知失敗のみ');
    expect(listPage).toContain('Guestのみ');
  });

  it('詳細に利用者未読・運営未読・通知状態を出す', () => {
    expect(detailPage).toContain('利用者の未読');
    expect(detailPage).toContain('運営の未読');
    // Phase OPS-4 §1: Outbox と Push Job を分けて表示する。
    expect(detailPage).toContain('Outboxの状態');
  });

  it('詳細に Guest の通知不可を明示する', () => {
    expect(detailPage).toContain('未ログインの問い合わせには通知できません');
  });

  it('既読化は会話の取得に成功した後に呼ぶ', () => {
    expect(detailPage).toContain('messages.isSuccess && detail.isSuccess');
    expect(detailPage).toContain('markOpsTicketRead');
  });

  it('既読化の失敗が画面を止めない', () => {
    expect(detailPage).toContain('markOpsTicketRead(ticketId).catch(() => {})');
  });

  it('手動再通知ボタンを作らない', () => {
    for (const source of [listPage, detailPage, api]) {
      expect(source).not.toContain('再通知');
      expect(source).not.toContain('resendNotification');
    }
  });

  it('エラーは固定文言 + コードのみ', () => {
    expect(listPage).toContain('ticketErrorMessage');
    expect(detailPage).toContain('ticketErrorMessage');
  });
});

// ------------------------------------------------------------
// migration との整合
// ------------------------------------------------------------

describe('migration 0033 との整合', () => {
  const sql = readText(
    join(
      repoRoot,
      'supabase',
      'migrations',
      '0033_support_ticket_notifications.sql',
    ),
  );

  it('画面が使う status がすべて DB の CHECK に入っている', () => {
    for (const status of OUTBOX_STATUSES) {
      expect(sql).toContain(`'${status}'`);
    }
  });

  it('画面が使う channel がすべて DB の CHECK に入っている', () => {
    for (const channel of OUTBOX_CHANNELS) {
      expect(sql).toContain(`'${channel}'`);
    }
  });

  it('画面が使うエラーコードが Worker と一致する', () => {
    const worker = readText(
      join(
        repoRoot,
        'supabase',
        'functions',
        'process-support-ticket-notifications',
        'index.ts',
      ),
    );
    expect(worker).toContain('GUEST_NOTIFICATION_UNAVAILABLE');
    expect(worker).toContain('ENQUEUE_FAILED');
    expect(worker).toContain('NOT_PUSHABLE');
  });

  it('Ops が呼ぶ RPC が migration に存在する', () => {
    for (const rpc of [
      'get_ops_ticket_notification_states',
      'get_ops_ticket_notification_detail',
      'get_ops_notification_outbox_summary',
      'mark_ops_ticket_read',
    ]) {
      expect(sql).toContain(`create or replace function public.${rpc}`);
    }
  });
});

// ------------------------------------------------------------
// Phase OPS-4 §1: OPS-3.1 の表示補正
// ------------------------------------------------------------

describe('Outbox の sent を端末到達として表示しない', () => {
  it('禁止された表現を使わない', () => {
    const labels = Object.values(OUTBOX_STATUS_LABELS);
    expect(labels).not.toContain('通知済み');
    expect(labels).not.toContain('端末送信済み');
    expect(labels).not.toContain('配信完了');
  });

  it('sent が「Pushキュー投入済み」になっている', () => {
    expect(OUTBOX_STATUS_LABELS.sent).toBe('Pushキュー投入済み');
  });

  it('failed も「通知失敗」ではなく「Push登録失敗」', () => {
    expect(OUTBOX_STATUS_LABELS.failed).toBe('Push登録失敗');
  });

  it('各状態に「何を保証するか」の補足がある', () => {
    for (const status of OUTBOX_STATUSES) {
      expect(OUTBOX_STATUS_HINTS[status].length).toBeGreaterThan(0);
    }
    expect(OUTBOX_STATUS_HINTS.sent).toContain('到達は保証しません');
  });
});

describe('Push Job の状態を Outbox と分離する', () => {
  it('Push Job の状態が定義されている', () => {
    expect([...PUSH_JOB_STATUSES]).toEqual([
      'queued',
      'sending',
      'sent',
      'skipped',
      'failed',
      'retry',
      'cancelled',
    ]);
  });

  it('Push Job の sent は「FCM受付済み」', () => {
    expect(PUSH_JOB_STATUS_LABELS.sent).toBe('FCM受付済み');
    expect(Object.values(PUSH_JOB_STATUS_LABELS)).not.toContain('配信完了');
  });

  it('未登録・未知の状態を成功扱いしない', () => {
    expect(pushJobStatusLabel(null)).toBe('未登録');
    expect(pushJobStatusLabel('')).toBe('未登録');
    expect(pushJobStatusLabel('unknown_state')).toBe('unknown_state');
  });

  it('端末到達を保証しない旨の文言がある', () => {
    expect(PUSH_DELIVERY_DISCLAIMER).toContain('端末に通知が表示されたこと');
  });

  it('Push Job のスキーマに Token を含めない', () => {
    const keys = Object.keys(ticketPushJobStateSchema.shape);
    expect(keys).not.toContain('token');
    expect(keys).not.toContain('pushToken');
    expect(keys).not.toContain('userId');
  });

  it('詳細画面で Outbox と Push Job を分けて表示する', () => {
    const detailPage = readText(
      join(opsRoot, 'src/features/tickets/TicketDetailPage.tsx'),
    );
    expect(detailPage).toContain('Outboxの状態');
    expect(detailPage).toContain('Push送信ジョブ');
    expect(detailPage).toContain('PUSH_DELIVERY_DISCLAIMER');
  });

  it('一覧にも到達を保証しない旨を出す', () => {
    const listPage = readText(
      join(opsRoot, 'src/features/tickets/TicketListPage.tsx'),
    );
    expect(listPage).toContain('PUSH_DELIVERY_DISCLAIMER');
    expect(listPage).toContain('Pushキュー投入済み');
    expect(listPage).not.toContain('<dt>通知済み</dt>');
  });

  it('通知処理・冪等・Retry を変更していない', () => {
    const sql = readText(
      join(
        repoRoot,
        'supabase',
        'migrations',
        '0034_ops_incident_status.sql',
      ),
    );
    // 0034 は参照用の集計 RPC を足すだけ。
    expect(sql).toContain('get_ops_ticket_push_job_state');
    expect(sql).not.toContain('claim_support_ticket_notification_outbox');
    expect(sql).not.toContain('complete_support_ticket_notification');
    expect(sql).not.toContain('enqueue_support_reply_push_job');
  });
});
