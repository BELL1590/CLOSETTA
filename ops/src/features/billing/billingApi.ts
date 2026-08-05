import { z } from 'zod';

import { getSupabase } from '../../lib/supabase';
import {
  billingCustomerDetailSchema,
  billingCustomerRowSchema,
  billingSummarySchema,
  createRefundResultSchema,
  reconcileResultSchema,
  reconciliationRunSchema,
  refundActionResultSchema,
  refundDetailSchema,
  refundRowSchema,
  webhookEventRowSchema,
  type BillingCustomerDetail,
  type BillingCustomerRow,
  type BillingSummary,
  type ReconcileResult,
  type ReconciliationRun,
  type RefundDetail,
  type RefundRow,
  type WebhookEventRow,
} from './billingSchemas';
import type {
  ExternalActionCode,
  ReconcileReason,
  RefundReason,
  RefundStatus,
  WebhookStatus,
} from './billingTypes';

/// 課金運用のサーバー呼び出し（Phase OPS-5）。
///
/// - 参照・書き込みとも security definer RPC のみ。ブラウザから直接
///   `subscriptions` / `users` を UPDATE しない。
/// - **plan を変更する API を用意しない。**
/// - 再同期は Edge Function 経由（RevenueCat Secret はブラウザに置かない）。
/// - 例外全文・Provider 応答は UI へ渡さず、短いコードだけを投げる。

export type BillingErrorCode =
  | 'OPS_BILLING_FORBIDDEN'
  | 'OPS_BILLING_CUSTOMER_NOT_FOUND'
  | 'OPS_BILLING_RECONCILE_RATE_LIMITED'
  | 'OPS_BILLING_PROVIDER_UNAVAILABLE'
  | 'OPS_BILLING_VERSION_CONFLICT'
  | 'OPS_BILLING_MISMATCH'
  | 'OPS_REFUND_NOT_FOUND'
  | 'OPS_REFUND_INVALID_TRANSITION'
  | 'OPS_REFUND_SELF_APPROVAL_FORBIDDEN'
  | 'OPS_REFUND_EXTERNAL_ACTION_REQUIRED'
  | 'OPS_REFUND_UNEXPECTED';

const BILLING_MESSAGES: Record<BillingErrorCode, string> = {
  OPS_BILLING_FORBIDDEN: 'この操作を行う権限がありません。',
  OPS_BILLING_CUSTOMER_NOT_FOUND: '対象の契約が見つかりませんでした。',
  OPS_BILLING_RECONCILE_RATE_LIMITED:
    '再同期の実行間隔が短すぎます。しばらく待ってから再度お試しください。',
  OPS_BILLING_PROVIDER_UNAVAILABLE:
    'RevenueCat に接続できませんでした。時間をおいて再度お試しください。',
  OPS_BILLING_VERSION_CONFLICT:
    '他の担当者がこの申請を更新しました。最新の内容を読み込み直してください。',
  OPS_BILLING_MISMATCH: '契約状態に不整合があります。再同期で確認してください。',
  OPS_REFUND_NOT_FOUND: '対象の返金申請が見つかりませんでした。',
  OPS_REFUND_INVALID_TRANSITION: 'この状態には変更できません。',
  OPS_REFUND_SELF_APPROVAL_FORBIDDEN:
    '自分が作成した申請は承認・却下できません。別の管理者に依頼してください。',
  OPS_REFUND_EXTERNAL_ACTION_REQUIRED:
    'ストア側の手続きを記録してから完了にしてください。',
  OPS_REFUND_UNEXPECTED: '処理に失敗しました。時間をおいて再度お試しください。',
};

export class BillingError extends Error {
  readonly code: BillingErrorCode;
  constructor(code: BillingErrorCode) {
    super(code);
    this.name = 'BillingError';
    this.code = code;
  }
}

export function billingErrorMessage(code: BillingErrorCode): string {
  return BILLING_MESSAGES[code];
}

export function toBillingErrorCode(error: unknown): BillingErrorCode {
  if (error instanceof BillingError) return error.code;
  if (error === null || typeof error !== 'object') {
    return 'OPS_REFUND_UNEXPECTED';
  }
  const code = 'code' in error ? String((error as { code?: unknown }).code) : '';
  const status =
    'status' in error ? Number((error as { status?: unknown }).status) : NaN;
  const message =
    'message' in error &&
    typeof (error as { message?: unknown }).message === 'string'
      ? (error as { message: string }).message
      : '';

  if (code === '40001' || message.includes('OPS_BILLING_VERSION_CONFLICT')) {
    return 'OPS_BILLING_VERSION_CONFLICT';
  }
  if (message.includes('SELF_APPROVAL_FORBIDDEN')) {
    return 'OPS_REFUND_SELF_APPROVAL_FORBIDDEN';
  }
  if (message.includes('RECONCILE_RATE_LIMITED') || status === 429) {
    return 'OPS_BILLING_RECONCILE_RATE_LIMITED';
  }
  if (message.includes('OPS_REFUND_INVALID_TRANSITION')) {
    return 'OPS_REFUND_INVALID_TRANSITION';
  }
  if (message.includes('PROVIDER_UNAVAILABLE')) {
    return 'OPS_BILLING_PROVIDER_UNAVAILABLE';
  }
  if (message.includes('OPS_BILLING_CUSTOMER_NOT_FOUND')) {
    return 'OPS_BILLING_CUSTOMER_NOT_FOUND';
  }
  if (message.includes('OPS_REFUND_NOT_FOUND')) {
    return 'OPS_REFUND_NOT_FOUND';
  }
  if (code === '42501' || status === 401 || status === 403) {
    return 'OPS_BILLING_FORBIDDEN';
  }
  if (code === 'P0002' || code === 'PGRST116') {
    return 'OPS_BILLING_CUSTOMER_NOT_FOUND';
  }
  return 'OPS_REFUND_UNEXPECTED';
}

function requireClient() {
  const supabase = getSupabase();
  if (supabase === null) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return supabase;
}

// ------------------------------------------------------------
// 参照
// ------------------------------------------------------------

export async function fetchBillingSummary(): Promise<BillingSummary> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_billing_summary');
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = billingSummarySchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return parsed.data;
}

export type CustomerQuery = {
  page: number;
  pageSize: number;
  /// customer_ref は **完全一致のみ**（メール検索は作らない）。
  customerRef?: string;
  status?: string;
  store?: string;
  environment?: string;
  mismatchOnly?: boolean;
};

export async function fetchBillingCustomers(
  query: CustomerQuery,
): Promise<{ rows: BillingCustomerRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_billing_customers', {
    p_customer_ref: query.customerRef ?? null,
    p_status: query.status ?? null,
    p_store: query.store ?? null,
    p_environment: query.environment ?? null,
    p_mismatch_only: query.mismatchOnly ?? false,
    p_limit: query.pageSize + 1,
    p_offset: query.page * query.pageSize,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = z.array(billingCustomerRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchBillingCustomer(
  customerRef: string,
): Promise<BillingCustomerDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_billing_customer', {
    p_customer_ref: customerRef,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = billingCustomerDetailSchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_BILLING_CUSTOMER_NOT_FOUND');
  return parsed.data;
}

export type WebhookQuery = {
  page: number;
  pageSize: number;
  status?: WebhookStatus;
  environment?: string;
};

export async function fetchWebhookEvents(
  query: WebhookQuery,
): Promise<{ rows: WebhookEventRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_billing_webhook_events', {
    p_status: query.status ?? null,
    p_environment: query.environment ?? null,
    p_limit: query.pageSize + 1,
    p_offset: query.page * query.pageSize,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = z.array(webhookEventRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchReconciliationRuns(
  customerRef: string | null,
): Promise<ReconciliationRun[]> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(
    'get_ops_billing_reconciliation_runs',
    { p_customer_ref: customerRef, p_limit: 20 },
  );
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = z.array(reconciliationRunSchema).safeParse(data ?? []);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return parsed.data;
}

export type RefundQuery = {
  page: number;
  pageSize: number;
  status?: RefundStatus;
  customerRef?: string;
};

export async function fetchRefundRequests(
  query: RefundQuery,
): Promise<{ rows: RefundRow[]; hasMore: boolean }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_refund_requests', {
    p_status: query.status ?? null,
    p_customer_ref: query.customerRef ?? null,
    p_limit: query.pageSize + 1,
    p_offset: query.page * query.pageSize,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = z.array(refundRowSchema).safeParse(data ?? []);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return {
    rows: parsed.data.slice(0, query.pageSize),
    hasMore: parsed.data.length > query.pageSize,
  };
}

export async function fetchRefundRequest(
  publicId: string,
): Promise<RefundDetail> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('get_ops_refund_request', {
    p_public_id: publicId,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = refundDetailSchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_REFUND_NOT_FOUND');
  return parsed.data;
}

// ------------------------------------------------------------
// 返金申請の書き込み（すべて Optimistic Lock）
// ------------------------------------------------------------

export async function createRefundRequest(input: {
  customerRef: string;
  ticketPublicId: string | null;
  reasonCode: RefundReason;
  reasonNote: string | null;
}): Promise<{ publicId: string; version: number }> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc('create_ops_refund_request', {
    p_customer_ref: input.customerRef,
    p_ticket_public_id: input.ticketPublicId,
    p_reason_code: input.reasonCode,
    p_reason_note: input.reasonNote,
  });
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = createRefundResultSchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return parsed.data;
}

async function callRefundAction(
  rpc: string,
  params: Record<string, unknown>,
): Promise<void> {
  const supabase = requireClient();
  const { data, error } = await supabase.rpc(rpc, params);
  if (error) throw new BillingError(toBillingErrorCode(error));
  const parsed = refundActionResultSchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
}

export async function submitRefundRequest(params: {
  publicId: string;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('submit_ops_refund_request', {
    p_public_id: params.publicId,
    p_expected_version: params.expectedVersion,
  });
}

/// 承認。**申請者本人は承認できない（DB が拒否する）。**
/// 承認はストア返金の実行ではない。
export async function approveRefundRequest(params: {
  publicId: string;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('approve_ops_refund_request', {
    p_public_id: params.publicId,
    p_expected_version: params.expectedVersion,
  });
}

export async function rejectRefundRequest(params: {
  publicId: string;
  reasonCode: RefundReason;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('reject_ops_refund_request', {
    p_public_id: params.publicId,
    p_reason_code: params.reasonCode,
    p_expected_version: params.expectedVersion,
  });
}

export async function markRefundExternalAction(params: {
  publicId: string;
  actionCode: ExternalActionCode;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('mark_ops_refund_external_action', {
    p_public_id: params.publicId,
    p_action_code: params.actionCode,
    p_expected_version: params.expectedVersion,
  });
}

/// 完了記録。**plan は変更しない。** 再同期で現在状態を確認する。
export async function completeRefundRequest(params: {
  publicId: string;
  maskedReference: string | null;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('complete_ops_refund_request', {
    p_public_id: params.publicId,
    p_masked_reference: params.maskedReference,
    p_expected_version: params.expectedVersion,
  });
}

export async function cancelRefundRequest(params: {
  publicId: string;
  expectedVersion: number;
}): Promise<void> {
  await callRefundAction('cancel_ops_refund_request', {
    p_public_id: params.publicId,
    p_expected_version: params.expectedVersion,
  });
}

// ------------------------------------------------------------
// 再同期（Edge Function 経由）
// ------------------------------------------------------------

/// RevenueCat の現在状態と再同期する。
///
/// - `previewOnly = true` は **DB を書き換えず差分だけ**返す
/// - plan / user_id は送らない（customer_ref からサーバーが解決する）
export async function reconcileSubscription(params: {
  customerRef: string;
  reasonCode: ReconcileReason;
  previewOnly: boolean;
}): Promise<ReconcileResult> {
  const supabase = requireClient();
  const { data, error } = await supabase.functions.invoke(
    'ops-reconcile-revenuecat-subscription',
    {
      body: {
        customerRef: params.customerRef,
        reasonCode: params.reasonCode,
        previewOnly: params.previewOnly,
        idempotencyKey: crypto.randomUUID(),
      },
    },
  );

  if (error) {
    // 応答本文からは code だけを見る（Provider 応答全文を UI へ渡さない）。
    let payload: unknown = null;
    const context = (error as { context?: unknown }).context;
    if (context instanceof Response) {
      try {
        payload = await context.clone().json();
      } catch {
        payload = null;
      }
    }
    const code = z
      .object({ code: z.string() })
      .safeParse(payload)
      .data?.code;
    throw new BillingError(
      code !== undefined
        ? toBillingErrorCode({ message: code })
        : 'OPS_BILLING_PROVIDER_UNAVAILABLE',
    );
  }

  const asError = z.object({ error: z.string(), code: z.string() }).safeParse(
    data,
  );
  if (asError.success) {
    throw new BillingError(toBillingErrorCode({ message: asError.data.code }));
  }

  const parsed = reconcileResultSchema.safeParse(data);
  if (!parsed.success) throw new BillingError('OPS_REFUND_UNEXPECTED');
  return parsed.data;
}
