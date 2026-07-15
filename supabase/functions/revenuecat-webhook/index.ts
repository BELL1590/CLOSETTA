// =============================================================
// Edge Function: revenuecat-webhook（RevenueCat Webhook 受信・PROD-2）
//
// ※ Web Dashboard で単一ファイルとして Deploy。Verify JWT は OFF にする
//    （外部サービスから呼ばれるため）。認証は Webhook 側で行う:
//     1. X-RevenueCat-Webhook-Signature の HMAC（raw body で検証）
//        - Secret: REVENUECAT_WEBHOOK_HMAC_SECRET
//     2. または Dashboard 設定の Authorization ヘッダ一致
//        - Secret: REVENUECAT_WEBHOOK_AUTHORIZATION
//    どちらか設定されている方式を必ず検証。両方未設定なら 500（誤設定）。
//
// 方針:
//  - event.id を unique に冪等化（同一 event 再送は 200・二重更新しない）
//  - CANCELLATION でも即 Free にしない。Server API で現在の active entitlement を
//    取得して正規化 → apply_revenuecat_subscription RPC で反映
//  - body / Secret / Authorization はログに出さない
//  - REVENUECAT_SECRET_API_KEY / REVENUECAT_PREMIUM_ENTITLEMENT_ID は Edge Secret
// =============================================================
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/** HMAC-SHA256（raw body）を hex で計算し、署名と定数時間比較する。 */
async function verifyHmac(
  rawBody: string,
  signature: string,
  secret: string,
): Promise<boolean> {
  try {
    const key = await crypto.subtle.importKey(
      "raw",
      new TextEncoder().encode(secret),
      { name: "HMAC", hash: "SHA-256" },
      false,
      ["sign"],
    );
    const mac = await crypto.subtle.sign(
      "HMAC",
      key,
      new TextEncoder().encode(rawBody),
    );
    const hex = Array.from(new Uint8Array(mac))
      .map((b) => b.toString(16).padStart(2, "0"))
      .join("");
    return timingSafeEqual(hex, signature.trim().toLowerCase());
  } catch {
    return false;
  }
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

// deno-lint-ignore no-explicit-any
function normalizeFromSubscriber(subscriber: any, entitlementId: string) {
  const ent = subscriber?.entitlements?.[entitlementId];
  const expiresRaw = ent?.expires_date ?? null;
  const productId = ent?.product_identifier ?? null;
  const expiresMs = expiresRaw ? Date.parse(expiresRaw) : NaN;
  const isActive = ent != null &&
    (expiresRaw == null || (Number.isFinite(expiresMs) && expiresMs > Date.now()));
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
  };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);

  const requestId = crypto.randomUUID();
  const rawBody = await req.text();

  const hmacSecret = Deno.env.get("REVENUECAT_WEBHOOK_HMAC_SECRET") ?? "";
  const authSecret = Deno.env.get("REVENUECAT_WEBHOOK_AUTHORIZATION") ?? "";
  if (!hmacSecret && !authSecret) {
    console.error("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "misconfigured",
    }));
    return json({ error: "webhook not configured" }, 500);
  }

  // --- 認証（署名/Authorization。どちらか設定方式を検証）---
  let authed = false;
  if (hmacSecret) {
    const sig = req.headers.get("X-RevenueCat-Webhook-Signature") ?? "";
    authed = sig.length > 0 && await verifyHmac(rawBody, sig, hmacSecret);
  } else if (authSecret) {
    const provided = req.headers.get("Authorization") ?? "";
    authed = provided.length > 0 && timingSafeEqual(provided, authSecret);
  }
  if (!authed) {
    console.warn("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "unauthorized",
    }));
    return json({ error: "unauthorized" }, 401);
  }

  // JSON parse は署名検証後に行う。
  // deno-lint-ignore no-explicit-any
  let payload: any = {};
  try {
    payload = JSON.parse(rawBody);
  } catch {
    return json({ error: "invalid json" }, 400);
  }
  const event = payload.event ?? {};
  const eventId: string | null = event.id ?? null;
  const eventType: string = event.type ?? "UNKNOWN";
  const appUserId: string | null = event.app_user_id ?? null;
  const environment: string | null = event.environment ?? null;
  if (!eventId || !appUserId) {
    return json({ error: "missing event id / app_user_id" }, 400);
  }

  const admin = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
    { auth: { persistSession: false } },
  );

  // --- 冪等性（event.id を unique に記録。再送は処理済みとして 200）---
  const { error: insErr } = await admin
    .from("revenuecat_webhook_events")
    .insert({
      event_id: eventId,
      event_type: eventType,
      app_user_id: appUserId,
      environment,
      status: "received",
    });
  if (insErr) {
    // unique 制約違反（再送）は二重処理しない。
    console.info("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "duplicate",
      event_type: eventType,
    }));
    return json({ received: true, duplicate: true });
  }

  const secretKey = Deno.env.get("REVENUECAT_SECRET_API_KEY") ?? "";
  const entitlementId = Deno.env.get("REVENUECAT_PREMIUM_ENTITLEMENT_ID") ??
    "premium";

  try {
    // event type ごとに Premium 判定を書かず、Server API で現在状態を取得して正規化。
    // CANCELLATION 等でも「最終的な active entitlement / expiration」を基準にする。
    const resp = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${
        encodeURIComponent(appUserId)
      }`,
      {
        headers: {
          Authorization: `Bearer ${secretKey}`,
          "Content-Type": "application/json",
        },
        signal: AbortSignal.timeout(8000),
      },
    );
    if (!resp.ok) {
      // 一時失敗は非2xxで RevenueCat 再送に委ねる（event 行は failed で残す）。
      await admin.from("revenuecat_webhook_events").update({
        status: "failed",
        error_code: `provider_${resp.status}`,
      }).eq("event_id", eventId);
      return json({ error: "provider error" }, 502);
    }
    const data = await resp.json();
    const norm = normalizeFromSubscriber(data.subscriber, entitlementId);

    // app_user_id（RevenueCat）= Supabase user.id 前提。UUID のみ受理。
    const { error: rpcError } = await admin.rpc(
      "apply_revenuecat_subscription",
      {
        p_user_id: appUserId,
        p_plan: norm.plan,
        p_status: norm.subscriptionStatus,
        p_entitlement_id: norm.entitlementId,
        p_product_id: norm.productId,
        p_store: norm.store,
        p_environment: norm.environment ?? environment,
        p_will_renew: norm.willRenew,
        p_expires_at: norm.expiresAt,
        p_app_user_id: appUserId,
        p_original_app_user_id:
          data.subscriber?.original_app_user_id ?? appUserId,
        p_event_at: new Date().toISOString(),
      },
    );
    if (rpcError) {
      await admin.from("revenuecat_webhook_events").update({
        status: "failed",
        error_code: "db_error",
      }).eq("event_id", eventId);
      return json({ error: "db error" }, 500);
    }

    await admin.from("revenuecat_webhook_events").update({
      status: "processed",
      processed_at: new Date().toISOString(),
    }).eq("event_id", eventId);

    console.info("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "processed",
      event_type: eventType,
      has_active_premium: norm.isActive,
      environment: norm.environment,
    }));
    return json({ received: true });
  } catch (_e) {
    await admin.from("revenuecat_webhook_events").update({
      status: "failed",
      error_code: "exception",
    }).eq("event_id", eventId);
    // 一時例外は再送に委ねる。
    return json({ error: "temporary failure" }, 502);
  }
});
