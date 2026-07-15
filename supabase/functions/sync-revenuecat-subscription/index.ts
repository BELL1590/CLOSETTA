// =============================================================
// Edge Function: sync-revenuecat-subscription（購入直後の明示同期・PROD-2）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は Platform 側で ON。
//
// 方針:
//  - 本人は Authorization ヘッダの JWT から特定（body の user_id は信用しない）
//  - RevenueCat Server API で同じ App User ID（= Supabase user.id）の
//    現在状態を取得し、active premium entitlement を判定
//  - Supabase 契約状態を service_role で更新（apply_revenuecat_subscription RPC）
//  - Client へ正規化状態を返す
//  - Secret / Authorization / レスポンス全文はログに出さない
//  - REVENUECAT_SECRET_API_KEY / REVENUECAT_PREMIUM_ENTITLEMENT_ID は Edge Secret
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

/** RevenueCat v1 subscriber から premium entitlement の active/expires を判定。 */
// deno-lint-ignore no-explicit-any
function normalizeFromSubscriber(subscriber: any, entitlementId: string) {
  const ent = subscriber?.entitlements?.[entitlementId];
  const expiresRaw = ent?.expires_date ?? null;
  const productId = ent?.product_identifier ?? null;
  const expiresMs = expiresRaw ? Date.parse(expiresRaw) : NaN;
  // expires_date が null（買い切り等）は active、未来なら active。
  const isActive = ent != null &&
    (expiresRaw == null || (Number.isFinite(expiresMs) && expiresMs > Date.now()));

  // store / period / will_renew は subscriptions から補完（あれば）。
  const sub = productId ? subscriber?.subscriptions?.[productId] : null;
  const store = sub?.store ?? null;
  const periodType = sub?.period_type ?? null;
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
    periodType,
    expiresAt: expiresRaw,
    isActive,
  };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();
  const startedAt = Date.now();

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return json({ error: "認証が必要です" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: { user }, error: userError } = await authClient.auth.getUser();
  if (userError || !user) return json({ error: "認証が必要です" }, 401);
  const userId = user.id;

  const secretKey = Deno.env.get("REVENUECAT_SECRET_API_KEY") ?? "";
  const entitlementId = Deno.env.get("REVENUECAT_PREMIUM_ENTITLEMENT_ID") ??
    "premium";
  if (!secretKey) {
    console.error("[sync-rc]", JSON.stringify({
      requestId,
      outcome: "misconfigured",
      error_code: "NO_SECRET",
    }));
    return json({ error: "課金設定が未完了です" }, 500);
  }

  try {
    // App User ID = Supabase user.id。Server API で現在状態を取得。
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
      console.error("[sync-rc]", JSON.stringify({
        requestId,
        outcome: "provider_error",
        status: resp.status,
      }));
      return json({ error: "購読状態を取得できませんでした" }, 502);
    }
    const data = await resp.json();
    const norm = normalizeFromSubscriber(data.subscriber, entitlementId);

    const admin = createClient(
      supabaseUrl,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      { auth: { persistSession: false } },
    );
    const { error: rpcError } = await admin.rpc(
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
    if (rpcError) {
      console.error("[sync-rc]", JSON.stringify({
        requestId,
        outcome: "db_error",
      }));
      return json({ error: "同期に失敗しました" }, 500);
    }

    console.info("[sync-rc]", JSON.stringify({
      requestId,
      outcome: "ok",
      has_active_premium: norm.isActive,
      environment: norm.environment,
      total_ms: Date.now() - startedAt,
    }));
    // Client へ正規化状態を返す（レシート等は含めない）。
    return json({
      plan: norm.plan,
      subscriptionStatus: norm.subscriptionStatus,
      entitlementId: norm.entitlementId,
      productId: norm.productId,
      store: norm.store,
      environment: norm.environment,
      willRenew: norm.willRenew,
      expiresAt: norm.expiresAt,
      syncedAt: new Date().toISOString(),
    });
  } catch (_e) {
    console.error("[sync-rc]", JSON.stringify({
      requestId,
      outcome: "exception",
    }));
    return json({ error: "同期に失敗しました" }, 502);
  }
});
