// =============================================================
// Edge Function: ops-reconcile-revenuecat-subscription（再同期・Phase OPS-5）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - 呼び出し元は CLOSETTA Ops の管理者。**JWT から本人を特定**する
//    （body の user_id / plan は受け取らない）
//  - Permission（billing.reconcile）+ AAL2 は **DB 側の RPC が強制**する
//  - customer_ref から User をサーバー側で解決する（画面から user_id を渡さない）
//  - RevenueCat Server API の **現在状態を正本**として正規化し、
//    apply_revenuecat_subscription() で反映する
//    （plan_source = admin / promo は既存 RPC が尊重する）
//  - previewOnly = true のときは **DB を書き換えず差分だけ**返す
//  - Provider レスポンス全文・Receipt・注文 ID・メール・Secret を
//    返さない / 保存しない / ログに出さない
//  - Rate Limit は DB 側（同一 Customer 5 分 / 管理者 1 時間 30 回 / 全体 1 日 500 回）
//
// **plan を直接指定して変更する経路は用意しない。**
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, "Content-Type": "application/json" },
  });
}

const CUSTOMER_REF_RE = /^CUS-[0-9A-Z]{10}$/;
const UUID_RE =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const REASON_CODES = new Set([
  "manual_check",
  "purchase_not_reflected",
  "restore_not_reflected",
  "webhook_failure",
  "refund_followup",
  "support_request",
]);

/// RevenueCat v1 subscriber から premium entitlement の状態を正規化する。
/// **Receipt・注文 ID・価格は取り出さない。**
// deno-lint-ignore no-explicit-any
function normalizeFromSubscriber(subscriber: any, entitlementId: string) {
  const ent = subscriber?.entitlements?.[entitlementId];
  const expiresRaw = ent?.expires_date ?? null;
  const productId = ent?.product_identifier ?? null;
  const expiresMs = expiresRaw ? Date.parse(expiresRaw) : NaN;
  const isActive = ent != null &&
    (expiresRaw == null ||
      (Number.isFinite(expiresMs) && expiresMs > Date.now()));
  const sub = productId ? subscriber?.subscriptions?.[productId] : null;
  const store = sub?.store ?? null;
  const willRenew = sub ? sub.unsubscribe_detected_at == null : false;
  const environment = sub?.is_sandbox === true ? "SANDBOX" : "PRODUCTION";
  return {
    plan: isActive ? "premium" : "free",
    subscriptionStatus: isActive ? "active" : "expired",
    entitlementId,
    productId,
    store,
    environment,
    willRenew,
    expiresAt: expiresRaw,
    isActive,
    hasSubscription: ent != null || sub != null,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();

  let payload: Record<string, unknown> = {};
  try {
    payload = await req.json();
  } catch {
    payload = {};
  }

  const customerRef = String(payload.customerRef ?? "");
  if (!CUSTOMER_REF_RE.test(customerRef)) {
    return json({ error: "invalid request", code: "OPS_BILLING_CUSTOMER_NOT_FOUND" }, 400);
  }

  const reasonCode = String(payload.reasonCode ?? "manual_check");
  if (!REASON_CODES.has(reasonCode)) {
    return json({ error: "invalid request", code: "OPS_REFUND_UNEXPECTED" }, 400);
  }

  const rawKey = String(payload.idempotencyKey ?? "");
  const idempotencyKey = UUID_RE.test(rawKey) ? rawKey : null;
  const previewOnly = payload.previewOnly === true;

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";

  // --- 呼び出し元の JWT を確認する（body の user_id は受け取らない）---
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return json({ error: "unauthorized", code: "OPS_BILLING_FORBIDDEN" }, 401);
  }

  const callerClient = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    {
      global: { headers: { Authorization: authHeader } },
      auth: { persistSession: false },
    },
  );

  // Permission（billing.reconcile）と AAL2 は DB の RPC が強制する。
  // ここでは呼び出し元 JWT のまま RPC を実行して判定を委ねる。
  const { data: started, error: startError } = await callerClient.rpc(
    "start_ops_reconciliation_run",
    {
      p_customer_ref: customerRef,
      p_reason_code: reasonCode,
      p_idempotency_key: idempotencyKey,
      p_preview_only: previewOnly,
    },
  );

  if (startError) {
    const message = String(startError.message ?? "");
    if (message.includes("RECONCILE_RATE_LIMITED")) {
      return json(
        { error: "rate limited", code: "OPS_BILLING_RECONCILE_RATE_LIMITED" },
        429,
      );
    }
    if (message.includes("CUSTOMER_NOT_FOUND")) {
      return json(
        { error: "not found", code: "OPS_BILLING_CUSTOMER_NOT_FOUND" },
        404,
      );
    }
    // 権限不足・AAL1 は区別せず Forbidden にする。
    console.warn("[ops-reconcile]", JSON.stringify({
      requestId,
      outcome: "start_denied",
    }));
    return json({ error: "forbidden", code: "OPS_BILLING_FORBIDDEN" }, 403);
  }

  const runId = String(started?.runId ?? "");
  const userId = String(started?.userId ?? "");
  if (runId.length === 0 || userId.length === 0) {
    return json({ error: "failed", code: "OPS_REFUND_UNEXPECTED" }, 500);
  }

  // 同じ idempotencyKey の再実行は Provider を叩き直さない。
  if (started?.duplicate === true) {
    console.info("[ops-reconcile]", JSON.stringify({
      requestId,
      outcome: "duplicate",
    }));
    return json({ runId, duplicate: true });
  }

  const service = createClient(
    supabaseUrl,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  const secretKey = Deno.env.get("REVENUECAT_SECRET_API_KEY") ?? "";
  const entitlementId = Deno.env.get("REVENUECAT_PREMIUM_ENTITLEMENT_ID") ??
    "premium";
  if (secretKey.length === 0) {
    await service.rpc("complete_ops_reconciliation_run", {
      p_run_id: runId,
      p_status: "failed",
      p_provider_result_code: "secret_not_configured",
    });
    return json({ error: "server error", code: "OPS_BILLING_PROVIDER_UNAVAILABLE" }, 500);
  }

  try {
    // App User ID（RevenueCat）= Supabase user.id。
    const resp = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(userId)}`,
      {
        headers: {
          Authorization: `Bearer ${secretKey}`,
          "Content-Type": "application/json",
        },
        signal: AbortSignal.timeout(8000),
      },
    );

    if (!resp.ok) {
      await service.rpc("complete_ops_reconciliation_run", {
        p_run_id: runId,
        p_status: resp.status >= 500 ? "retry" : "failed",
        p_provider_result_code: `provider_${resp.status}`,
      });
      // Provider レスポンス全文は返さない。
      return json(
        { error: "provider unavailable", code: "OPS_BILLING_PROVIDER_UNAVAILABLE" },
        502,
      );
    }

    const data = await resp.json();
    const norm = normalizeFromSubscriber(data.subscriber, entitlementId);

    if (!previewOnly && norm.hasSubscription) {
      // **plan は指定せず、RevenueCat の現在状態から決まる値だけを渡す。**
      // plan_source = admin / promo は apply_revenuecat_subscription が尊重する。
      const { error: applyError } = await service.rpc(
        "apply_revenuecat_subscription",
        {
          p_user_id: userId,
          p_plan: norm.plan,
          p_status: norm.subscriptionStatus,
          p_entitlement_id: norm.entitlementId,
          p_product_id: norm.productId,
          p_store: norm.store,
          p_environment: norm.environment,
          p_will_renew: norm.willRenew,
          p_expires_at: norm.expiresAt,
          p_app_user_id: userId,
          p_original_app_user_id:
            data.subscriber?.original_app_user_id ?? userId,
          p_event_at: new Date().toISOString(),
        },
      );
      if (applyError) {
        await service.rpc("complete_ops_reconciliation_run", {
          p_run_id: runId,
          p_status: "failed",
          p_provider_result_code: "db_error",
        });
        return json({ error: "failed", code: "OPS_REFUND_UNEXPECTED" }, 500);
      }
    }

    const status = !norm.hasSubscription
      ? "no_subscription"
      : previewOnly
      ? "matched"
      : "corrected";

    const { data: completed, error: completeError } = await service.rpc(
      "complete_ops_reconciliation_run",
      {
        p_run_id: runId,
        p_status: status,
        p_provider_result_code: "ok",
      },
    );
    if (completeError) {
      return json({ error: "failed", code: "OPS_REFUND_UNEXPECTED" }, 500);
    }

    // 件数・状態コードのみログへ出す（User ID・Receipt・応答全文は出さない）。
    console.info("[ops-reconcile]", JSON.stringify({
      requestId,
      outcome: status,
      previewOnly,
      hasActivePremium: norm.isActive,
      environment: norm.environment,
    }));

    return json({
      runId,
      status,
      previewOnly,
      // 正規化済みの安全な値だけを返す（Receipt・注文 ID・価格は含めない）。
      provider: {
        subscriptionStatus: norm.subscriptionStatus,
        store: norm.store,
        environment: norm.environment,
        productId: norm.productId,
        willRenew: norm.willRenew,
        expiresAt: norm.expiresAt,
      },
      afterSnapshot: completed?.afterSnapshot ?? null,
      differenceCodes: completed?.differenceCodes ?? [],
    });
  } catch (_e) {
    await service.rpc("complete_ops_reconciliation_run", {
      p_run_id: runId,
      p_status: "retry",
      p_provider_result_code: "exception",
    });
    return json(
      { error: "provider unavailable", code: "OPS_BILLING_PROVIDER_UNAVAILABLE" },
      502,
    );
  }
});
