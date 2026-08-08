import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { describe, expect, it } from 'vitest';

import { stripComments } from './sourceUtils';

import {
  ALLOWED_REFUND_TRANSITIONS,
  CONFIRM_APPROVE,
  CONFIRM_COMPLETE,
  DIFFERENCE_CODES,
  EXTERNAL_ACTION_CODES,
  EXTERNAL_ACTION_LABELS,
  EXTERNAL_ACTION_STEPS,
  MAX_MASKED_REFERENCE_LENGTH,
  MAX_REASON_NOTE_LENGTH,
  NO_REVENUE_DISCLAIMER,
  PLAN_NOT_CHANGED_DISCLAIMER,
  RECONCILE_REASONS,
  RECONCILE_STATUSES,
  REFUND_APPROVAL_DISCLAIMER,
  REFUND_REASONS,
  REFUND_STATUSES,
  REFUND_STATUS_LABELS,
  WEBHOOK_STATUSES,
  WEBHOOK_STATUS_LABELS,
  canApprove,
  differenceLabel,
  hasRealMismatch,
  isOverrideCode,
  isValidMaskedReference,
  isWebhookAttention,
  planSourceLabel,
  storeLabel,
} from '../src/features/billing/billingTypes';
import {
  BillingError,
  billingErrorMessage,
  toBillingErrorCode,
} from '../src/features/billing/billingApi';
import {
  billingCustomerRowSchema,
  billingSnapshotSchema,
  billingSummarySchema,
  refundDetailSchema,
  refundRowSchema,
  webhookEventRowSchema,
} from '../src/features/billing/billingSchemas';

/// Phase OPS-5 のテスト。**今回は実行していない**（後続のテスト Phase で実施）。

const testsDir = dirname(fileURLToPath(import.meta.url));
const opsRoot = join(testsDir, '..');
const repoRoot = join(opsRoot, '..');

function readText(path: string): string {
  return readFileSync(path, 'utf8').replace(/\r\n/g, '\n').replace(/\r/g, '\n');
}

// ------------------------------------------------------------
// Webhook 状態
// ------------------------------------------------------------

describe('Webhook の状態', () => {
  it('5 種類の状態を持つ', () => {
    expect([...WEBHOOK_STATUSES]).toEqual([
      'received',
      'processing',
      'retry',
      'processed',
      'failed_terminal',
    ]);
  });

  it('すべてに日本語ラベルがある（色だけに頼らない）', () => {
    for (const status of WEBHOOK_STATUSES) {
      expect(WEBHOOK_STATUS_LABELS[status].length).toBeGreaterThan(0);
    }
  });

  it('retry / failed_terminal を要対応として扱う', () => {
    expect(isWebhookAttention('retry')).toBe(true);
    expect(isWebhookAttention('failed_terminal')).toBe(true);
    expect(isWebhookAttention('processed')).toBe(false);
    expect(isWebhookAttention('processing')).toBe(false);
  });

  it('旧 failed を UI の状態として持たない', () => {
    expect(WEBHOOK_STATUSES).not.toContain('failed');
  });
});

// ------------------------------------------------------------
// 契約不整合
// ------------------------------------------------------------

describe('契約不整合コード', () => {
  it('9 種類が定義されている', () => {
    expect(DIFFERENCE_CODES.length).toBe(9);
  });

  it('すべてに日本語ラベルがある', () => {
    for (const code of DIFFERENCE_CODES) {
      expect(differenceLabel(code).length).toBeGreaterThan(0);
      expect(differenceLabel(code)).not.toBe(code);
    }
  });

  it('未知のコードはそのまま出す', () => {
    expect(differenceLabel('SOMETHING_NEW')).toBe('SOMETHING_NEW');
  });

  it('運営付与は不整合として扱わない', () => {
    expect(isOverrideCode('PLAN_SOURCE_OVERRIDE')).toBe(true);
    expect(isOverrideCode('ACTIVE_SUBSCRIPTION_BUT_PLAN_FREE')).toBe(false);
    expect(hasRealMismatch(['PLAN_SOURCE_OVERRIDE'])).toBe(false);
    expect(hasRealMismatch(['PLAN_SOURCE_OVERRIDE', 'STORE_MISSING'])).toBe(
      true,
    );
    expect(hasRealMismatch([])).toBe(false);
  });

  it('plan_source のラベルを持つ', () => {
    expect(planSourceLabel('revenuecat')).toBe('RevenueCat');
    expect(planSourceLabel('admin')).toBe('運営付与');
    expect(planSourceLabel('promo')).toBe('キャンペーン');
    expect(planSourceLabel(null)).toBe('不明');
  });

  it('ストアのラベルを持つ', () => {
    expect(storeLabel('app_store')).toBe('App Store');
    expect(storeLabel('play_store')).toBe('Google Play');
    expect(storeLabel(null)).toBe('-');
  });
});

// ------------------------------------------------------------
// 返金の状態遷移
// ------------------------------------------------------------

describe('ALLOWED_REFUND_TRANSITIONS', () => {
  it('すべての status が表に存在する', () => {
    for (const status of REFUND_STATUSES) {
      expect(ALLOWED_REFUND_TRANSITIONS[status]).toBeDefined();
    }
  });

  it('遷移先が既知の status だけを含む', () => {
    for (const targets of Object.values(ALLOWED_REFUND_TRANSITIONS)) {
      for (const target of targets) {
        expect(REFUND_STATUSES).toContain(target);
      }
    }
  });

  it('却下・完了・取消は終端', () => {
    expect(ALLOWED_REFUND_TRANSITIONS.rejected).toEqual([]);
    expect(ALLOWED_REFUND_TRANSITIONS.completed).toEqual([]);
    expect(ALLOWED_REFUND_TRANSITIONS.cancelled).toEqual([]);
  });

  it('承認から直接 completed へ行けない（ストア手続きを挟む）', () => {
    expect(ALLOWED_REFUND_TRANSITIONS.approved).not.toContain('completed');
    expect(ALLOWED_REFUND_TRANSITIONS.approved).toContain(
      'external_action_required',
    );
  });

  it('下書きから直接 approved へ行けない', () => {
    expect(ALLOWED_REFUND_TRANSITIONS.draft).not.toContain('approved');
  });

  it('migration の refund_transition_allowed と同じ値を使う', () => {
    const sql = readText(
      join(
        repoRoot,
        'supabase',
        'migrations',
        '0035_ops_billing_revenuecat.sql',
      ),
    );
    for (const [from, targets] of Object.entries(ALLOWED_REFUND_TRANSITIONS)) {
      expect(sql).toContain(`'${from}'`);
      for (const target of targets) {
        expect(sql).toContain(`'${target}'`);
      }
    }
  });

  it('すべての status に日本語ラベルがある', () => {
    for (const status of REFUND_STATUSES) {
      expect(REFUND_STATUS_LABELS[status].length).toBeGreaterThan(0);
    }
  });

  it('approved のラベルが「返金済み」と読めない', () => {
    expect(REFUND_STATUS_LABELS.approved).toBe('承認済み（未手続き）');
    expect(REFUND_STATUS_LABELS.approved).not.toContain('返金済み');
    expect(REFUND_STATUS_LABELS.completed).toBe('手続き完了');
  });
});

// ------------------------------------------------------------
// 自己承認の禁止
// ------------------------------------------------------------

describe('canApprove', () => {
  it('権限があり、自分の申請でなく、承認待ちなら承認できる', () => {
    expect(
      canApprove({
        status: 'pending_review',
        isOwnRequest: false,
        hasApprovePermission: true,
      }),
    ).toBe(true);
  });

  it('**自分が作成した申請は承認できない**', () => {
    expect(
      canApprove({
        status: 'pending_review',
        isOwnRequest: true,
        hasApprovePermission: true,
      }),
    ).toBe(false);
  });

  it('権限が無ければ承認できない', () => {
    expect(
      canApprove({
        status: 'pending_review',
        isOwnRequest: false,
        hasApprovePermission: false,
      }),
    ).toBe(false);
  });

  it('承認待ち以外では承認できない', () => {
    for (const status of ['draft', 'approved', 'completed', 'rejected']) {
      expect(
        canApprove({
          status,
          isOwnRequest: false,
          hasApprovePermission: true,
        }),
      ).toBe(false);
    }
  });
});

// ------------------------------------------------------------
// マスク済み参照
// ------------------------------------------------------------

describe('isValidMaskedReference', () => {
  it('空文字は許可（任意項目）', () => {
    expect(isValidMaskedReference('')).toBe(true);
  });

  it('マスク済みの短い参照を許可する', () => {
    expect(isValidMaskedReference('****1234')).toBe(true);
    expect(isValidMaskedReference('GPA-1234')).toBe(true);
  });

  it('**24 文字を超える値を拒否する**（注文 ID 全文を入れさせない）', () => {
    expect(isValidMaskedReference('A'.repeat(25))).toBe(false);
  });

  it('記号・空白を含む値を拒否する', () => {
    expect(isValidMaskedReference('GPA.1234-5678')).toBe(false);
    expect(isValidMaskedReference('order 1234')).toBe(false);
    expect(isValidMaskedReference('a@b.com')).toBe(false);
  });

  it('上限が 24 文字', () => {
    expect(MAX_MASKED_REFERENCE_LENGTH).toBe(24);
  });
});

// ------------------------------------------------------------
// 固定文言
// ------------------------------------------------------------

describe('固定文言', () => {
  it('承認が返金実行でないことを明示する', () => {
    expect(REFUND_APPROVAL_DISCLAIMER).toContain('ストア返金の実行ではありません');
  });

  it('完了しても plan を変えないことを明示する', () => {
    expect(PLAN_NOT_CHANGED_DISCLAIMER).toContain('plan は変更しません');
    expect(PLAN_NOT_CHANGED_DISCLAIMER).toContain('再同期');
  });

  it('売上を扱わないことを明示する', () => {
    expect(NO_REVENUE_DISCLAIMER).toContain('MRR');
  });

  it('確認入力の文言が仕様どおり', () => {
    expect(CONFIRM_APPROVE).toBe('承認');
    expect(CONFIRM_COMPLETE).toBe('完了');
  });

  it('外部手続きの手順が固定文（URL を含まない）', () => {
    for (const code of EXTERNAL_ACTION_CODES) {
      expect(EXTERNAL_ACTION_LABELS[code].length).toBeGreaterThan(0);
      const steps = EXTERNAL_ACTION_STEPS[code];
      expect(steps.length).toBeGreaterThan(0);
      for (const step of steps) {
        expect(step).not.toMatch(/https?:\/\//);
      }
    }
  });

  it('メモの上限が 500 文字', () => {
    expect(MAX_REASON_NOTE_LENGTH).toBe(500);
  });

  it('理由・状態の allowlist が仕様どおり', () => {
    expect(REFUND_REASONS.length).toBe(7);
    expect(REFUND_STATUSES.length).toBe(7);
    expect(RECONCILE_REASONS.length).toBe(6);
    expect(RECONCILE_STATUSES.length).toBe(7);
  });
});

// ------------------------------------------------------------
// エラー変換
// ------------------------------------------------------------

describe('toBillingErrorCode / billingErrorMessage', () => {
  it('40001 を Version Conflict に変換する', () => {
    expect(toBillingErrorCode({ code: '40001' })).toBe(
      'OPS_BILLING_VERSION_CONFLICT',
    );
  });

  it('自己承認拒否を専用コードに変換する', () => {
    expect(
      toBillingErrorCode({ message: 'OPS_REFUND_SELF_APPROVAL_FORBIDDEN' }),
    ).toBe('OPS_REFUND_SELF_APPROVAL_FORBIDDEN');
  });

  it('429 / RATE_LIMITED を Rate Limit に変換する', () => {
    expect(toBillingErrorCode({ status: 429 })).toBe(
      'OPS_BILLING_RECONCILE_RATE_LIMITED',
    );
    expect(
      toBillingErrorCode({ message: 'OPS_BILLING_RECONCILE_RATE_LIMITED' }),
    ).toBe('OPS_BILLING_RECONCILE_RATE_LIMITED');
  });

  it('42501 / 403 を Forbidden に変換する', () => {
    expect(toBillingErrorCode({ code: '42501' })).toBe('OPS_BILLING_FORBIDDEN');
    expect(toBillingErrorCode({ status: 403 })).toBe('OPS_BILLING_FORBIDDEN');
  });

  it('未知の例外は UNEXPECTED になる', () => {
    expect(toBillingErrorCode(new Error('boom'))).toBe('OPS_REFUND_UNEXPECTED');
    expect(toBillingErrorCode(null)).toBe('OPS_REFUND_UNEXPECTED');
    expect(toBillingErrorCode('文字列')).toBe('OPS_REFUND_UNEXPECTED');
  });

  it('BillingError はコードをそのまま保つ', () => {
    expect(toBillingErrorCode(new BillingError('OPS_REFUND_NOT_FOUND'))).toBe(
      'OPS_REFUND_NOT_FOUND',
    );
  });

  it('表示文言に SQL・Provider 応答が混ざらない', () => {
    const codes = [
      'OPS_BILLING_FORBIDDEN',
      'OPS_BILLING_CUSTOMER_NOT_FOUND',
      'OPS_BILLING_RECONCILE_RATE_LIMITED',
      'OPS_BILLING_PROVIDER_UNAVAILABLE',
      'OPS_BILLING_VERSION_CONFLICT',
      'OPS_BILLING_MISMATCH',
      'OPS_REFUND_NOT_FOUND',
      'OPS_REFUND_INVALID_TRANSITION',
      'OPS_REFUND_SELF_APPROVAL_FORBIDDEN',
      'OPS_REFUND_EXTERNAL_ACTION_REQUIRED',
      'OPS_REFUND_UNEXPECTED',
    ] as const;
    for (const code of codes) {
      const message = billingErrorMessage(code);
      expect(message.length).toBeGreaterThan(0);
      expect(message).not.toMatch(/select |insert |update |pgrst|revenuecat\./i);
    }
  });
});

// ------------------------------------------------------------
// スキーマ
// ------------------------------------------------------------

describe('billingSchemas', () => {
  it('契約一覧に User UUID・メールを含めない', () => {
    const keys = Object.keys(billingCustomerRowSchema.shape);
    expect(keys).not.toContain('userId');
    expect(keys).not.toContain('email');
    expect(keys).toContain('customerRef');
  });

  it('スナップショットに価格・通貨・メールを含めない', () => {
    const keys = Object.keys(billingSnapshotSchema.shape);
    for (const banned of ['amount', 'currency', 'price', 'email', 'receipt']) {
      expect(keys).not.toContain(banned);
    }
  });

  it('Webhook 行に raw body / app_user_id を含めない', () => {
    const keys = Object.keys(webhookEventRowSchema.shape);
    for (const banned of [
      'rawBody',
      'payload',
      'appUserId',
      'signature',
      'authorization',
    ]) {
      expect(keys).not.toContain(banned);
    }
    expect(keys).toContain('customerRef');
  });

  it('返金一覧に金額を含めない', () => {
    const keys = Object.keys(refundRowSchema.shape);
    for (const banned of ['amount', 'currency', 'orderId', 'receipt']) {
      expect(keys).not.toContain(banned);
    }
  });

  it('返金詳細に自己承認判定と Optimistic Lock がある', () => {
    const keys = Object.keys(refundDetailSchema.shape);
    expect(keys).toContain('isOwnRequest');
    expect(keys).toContain('version');
    expect(keys).toContain('currentSnapshot');
  });

  it('返金詳細に注文 ID 全文の項目が無い', () => {
    const keys = Object.keys(refundDetailSchema.shape);
    expect(keys).toContain('externalReferenceMasked');
    expect(keys).not.toContain('externalReference');
    expect(keys).not.toContain('orderId');
  });

  it('概要の取得失敗を 0 で埋めない（必須項目のまま）', () => {
    expect(() => billingSummarySchema.parse({})).toThrow();
  });
});

// ------------------------------------------------------------
// 画面のガードレール（ソース検査）
// ------------------------------------------------------------

describe('Ops 画面のガードレール', () => {
  const overview = readText(
    join(opsRoot, 'src/features/billing/BillingOverviewPage.tsx'),
  );
  const customer = readText(
    join(opsRoot, 'src/features/billing/BillingCustomerPage.tsx'),
  );
  const webhooks = readText(
    join(opsRoot, 'src/features/billing/BillingWebhooksPage.tsx'),
  );
  const refundList = readText(
    join(opsRoot, 'src/features/billing/RefundListPage.tsx'),
  );
  const refundDetail = readText(
    join(opsRoot, 'src/features/billing/RefundDetailPage.tsx'),
  );
  const api = readText(join(opsRoot, 'src/features/billing/billingApi.ts'));
  const pages = [overview, customer, webhooks, refundList, refundDetail];

  it('**plan を変更する操作が無い**', () => {
    for (const page of [...pages, api]) {
      expect(page).not.toContain('setPlan');
      expect(page).not.toContain('updatePlan');
      expect(page).not.toContain('p_plan');
      expect(page).not.toContain("from('users')");
      expect(page).not.toContain("from('subscriptions')");
    }
  });

  it('**Webhook の Replay ボタンが無い**', () => {
    for (const page of pages) {
      expect(page).not.toContain('replay');
      // 「再送するボタンは用意していません」という **説明文**は許す。
      // 実際に再送する UI（ボタン）が無いことを見る。
      for (const button of page.matchAll(/<button[\s\S]*?<\/button>/g)) {
        expect(button[0]).not.toContain('再送');
      }
      for (const handler of page.matchAll(/onClick=\{[\s\S]*?\}/g)) {
        expect(handler[0]).not.toContain('再送');
      }
    }
  });

  it('**メール検索の入力欄が無い**', () => {
    for (const page of pages) {
      expect(page).not.toContain('email');
      expect(page).not.toContain('メールアドレスで検索');
    }
    expect(overview).toContain('メールアドレスでの検索はできません');
  });

  it('**MRR / LTV / 売上を表示しない**', () => {
    // 「売上・MRR・LTV は表示しません」という **否定の説明**は許す。
    // 指標として描画する箇所（<dt> / ラベル）が無いことを見る。
    for (const page of pages) {
      // `revenuecat`（Provider 名）と `NO_REVENUE_DISCLAIMER`
      //（売上を出さない旨の固定文言）は売上指標ではない。
      const revenueHits = [...page.matchAll(/[A-Za-z_]*revenue[A-Za-z_]*/gi)]
          .map((m) => m[0])
          .filter((w) => !/^revenuecat$/i.test(w))
          .filter((w) => w !== 'NO_REVENUE_DISCLAIMER');
      expect(revenueHits).toEqual([]);
      for (const label of page.matchAll(/<dt>([\s\S]*?)<\/dt>/g)) {
        for (const ng of ['MRR', 'LTV', '売上']) {
          expect(label[1]).not.toContain(ng);
        }
      }
      const code = stripComments(page);
      for (const ng of ['MRR', 'LTV', '売上']) {
        for (const match of code.matchAll(new RegExp(ng, 'g'))) {
          const around = code.slice(match.index, (match.index ?? 0) + 80);
          expect(
            around.includes('表示しません') ||
              around.includes('扱わない') ||
              around.includes('表示しない'),
          ).toBe(true);
        }
      }
    }
    expect(overview).toContain('NO_REVENUE_DISCLAIMER');
  });

  it('Receipt / 注文 ID 全文を扱わない', () => {
    for (const page of [...pages, api]) {
      expect(page).not.toContain('receipt');
      expect(page).not.toContain('orderId');
      expect(page).not.toContain('transactionId');
    }
  });

  it('RevenueCat Secret をブラウザに置かない', () => {
    for (const page of [...pages, api]) {
      expect(page).not.toContain('REVENUECAT_SECRET');
      expect(page).not.toContain('api.revenuecat.com');
    }
  });

  it('Webhook 画面に非表示項目の説明がある', () => {
    expect(webhooks).toContain('保存も表示もしていません');
  });

  it('Preview 再同期と本再同期が分かれている', () => {
    expect(customer).toContain('差分を確認（変更しない）');
    expect(customer).toContain('再同期を実行');
    expect(customer).toContain('previewOnly');
  });

  it('承認が返金実行でない旨を表示する', () => {
    expect(refundDetail).toContain('REFUND_APPROVAL_DISCLAIMER');
    expect(refundList).toContain('REFUND_APPROVAL_DISCLAIMER');
  });

  it('自己承認を UI でも弾く', () => {
    expect(refundDetail).toContain('canApprove');
    expect(refundDetail).toContain('detail.isOwnRequest');
    expect(refundDetail).toContain('自分が作成した申請は承認・却下できません');
  });

  it('承認・完了に確認入力がある', () => {
    expect(refundDetail).toContain('CONFIRM_APPROVE');
    expect(refundDetail).toContain('CONFIRM_COMPLETE');
  });

  it('完了しても plan を変えない旨を表示する', () => {
    expect(refundDetail).toContain('PLAN_NOT_CHANGED_DISCLAIMER');
  });

  it('外部手続きの手順を固定文から出す', () => {
    expect(refundDetail).toContain('EXTERNAL_ACTION_STEPS');
    expect(refundDetail).not.toContain('href={');
  });

  it('Optimistic Lock の値を送っている', () => {
    expect(api).toContain('p_expected_version');
    expect(refundDetail).toContain('expectedVersion: version');
  });

  it('エラーが固定文言 + コードのみ', () => {
    for (const page of pages) {
      expect(page).toContain('billingErrorMessage');
    }
    expect(api).not.toContain('error.message)');
  });
});

// ------------------------------------------------------------
// Ticket 連携
// ------------------------------------------------------------

describe('Ticket からの課金導線', () => {
  const ticketDetail = readText(
    join(opsRoot, 'src/features/tickets/TicketDetailPage.tsx'),
  );

  it('premium_billing のときだけ出す', () => {
    expect(ticketDetail).toContain("ticket.category === 'premium_billing'");
  });

  it('billing.read で保護する', () => {
    expect(ticketDetail).toContain('permission="billing.read"');
  });

  it('User ID を画面から渡さない', () => {
    expect(ticketDetail).not.toContain('userId=');
    expect(ticketDetail).not.toContain('user_id');
  });

  it('Ticket 本文をコピーしない', () => {
    expect(ticketDetail).not.toContain('reasonNote={');
    expect(ticketDetail).not.toContain('body={ticket');
  });

  it('返金申請 API を直接呼ばない（画面遷移のみ）', () => {
    expect(ticketDetail).not.toContain('createRefundRequest');
    expect(ticketDetail).not.toContain('billingApi');
  });

  it('返金承認が実行ではない旨を書いている', () => {
    expect(ticketDetail).toContain('ストア返金の実行ではありません');
  });
});

// ------------------------------------------------------------
// migration との整合
// ------------------------------------------------------------

describe('migration 0035 との整合', () => {
  const sql = readText(
    join(repoRoot, 'supabase', 'migrations', '0035_ops_billing_revenuecat.sql'),
  );

  it('画面が使う値がすべて DB の CHECK に入っている', () => {
    for (const value of [
      ...WEBHOOK_STATUSES,
      ...REFUND_STATUSES,
      ...REFUND_REASONS,
      ...RECONCILE_REASONS,
      ...RECONCILE_STATUSES,
      ...EXTERNAL_ACTION_CODES,
    ]) {
      expect(sql).toContain(`'${value}'`);
    }
  });

  it('Ops が呼ぶ RPC が migration に存在する', () => {
    for (const rpc of [
      'get_ops_billing_summary',
      'get_ops_billing_customers',
      'get_ops_billing_customer',
      'get_ops_billing_webhook_events',
      'get_ops_billing_reconciliation_runs',
      'get_ops_refund_requests',
      'get_ops_refund_request',
      'create_ops_refund_request',
      'submit_ops_refund_request',
      'approve_ops_refund_request',
      'reject_ops_refund_request',
      'mark_ops_refund_external_action',
      'complete_ops_refund_request',
      'cancel_ops_refund_request',
    ]) {
      expect(sql).toContain(`create or replace function public.${rpc}`);
    }
  });

  it('画面が使う不整合コードが DB 側にもある', () => {
    for (const code of DIFFERENCE_CODES) {
      expect(sql).toContain(code);
    }
  });
});
