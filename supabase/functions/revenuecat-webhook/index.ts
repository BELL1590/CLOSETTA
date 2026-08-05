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
//  - event.id で冪等化する。**processed は再処理しない**（200 duplicate）
//  - Phase OPS-5 §1 の修正:
//    以前は event 行を先に INSERT し、unique 違反をすべて duplicate 扱いして
//    いたため、**一時失敗（旧 failed）した event が再送されても再処理されな
//    かった**。claim_revenuecat_webhook_event() で状態を見て、
//    retry / stale processing のときだけ安全に再 claim する。
//  - CANCELLATION でも即 Free にしない。Server API で現在の active entitlement を
//    取得して正規化 → apply_revenuecat_subscription RPC で反映
//  - body / Secret / Authorization / Receipt / 注文 ID はログにも DB にも出さない
//  - REVENUECAT_SECRET_API_KEY / REVENUECAT_PREMIUM_ENTITLEMENT_ID は Edge Secret
//
// HTTP 応答:
//   processed / already_processed        : 200
//   一時失敗 / retry_later / in_progress : 502 または 503（RevenueCat の再送に委ねる）
//   認証失敗                              : 401
//   恒久的な入力不正                       : 400
//   Secret 未設定                          : 500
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

  /// 処理結果を確定する（raw body・Receipt・注文 ID は渡さない）。
  async function finish(
    outcome: "processed" | "transient" | "terminal",
    errorCode: string | null,
  ): Promise<void> {
    const { error } = await admin.rpc("complete_revenuecat_webhook_event", {
      p_event_id: eventId,
      p_outcome: outcome,
      p_error_code: errorCode,
    });
    if (error) {
      // 確定に失敗しても本体の応答は変えない（次回の再送で復帰する）。
      console.error("[rc-webhook]", JSON.stringify({
        requestId,
        outcome: "complete_failed",
      }));
    }
  }

  // --- 冪等性 + 再処理（Phase OPS-5 §1）---
  //
  // processed は二重処理しない。retry / stale processing だけ再 claim する。
  const { data: claim, error: claimErr } = await admin.rpc(
    "claim_revenuecat_webhook_event",
    {
      p_event_id: eventId,
      p_event_type: eventType,
      p_app_user_id: appUserId,
      p_environment: environment,
    },
  );
  if (claimErr) {
    console.error("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "claim_failed",
    }));
    // 一時的な DB 障害として再送に委ねる。
    return json({ error: "temporary failure" }, 503);
  }

  const claimOutcome = String(claim?.outcome ?? "");

  if (claimOutcome === "already_processed") {
    console.info("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "already_processed",
      event_type: eventType,
    }));
    return json({ received: true, duplicate: true });
  }
  if (claimOutcome === "terminal") {
    // 打ち切り済み。再送を止めるため 200 を返す（再処理はしない）。
    console.warn("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "terminal",
      event_type: eventType,
    }));
    return json({ received: true, terminal: true });
  }
  if (claimOutcome === "in_progress" || claimOutcome === "retry_later") {
    // 別インスタンスが処理中 / 次回試行時刻前。RevenueCat の再送に委ねる。
    console.info("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: claimOutcome,
      event_type: eventType,
    }));
    return json({ error: "retry later" }, 503);
  }
  if (claimOutcome !== "claimed") {
    return json({ error: "temporary failure" }, 503);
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
      // 4xx（Subscriber 不在など）は再送しても直らないため打ち切る。
      // 5xx / 429 は一時失敗として retry にする（再送で再処理される）。
      const terminal = resp.status === 400 || resp.status === 401 ||
        resp.status === 403 || resp.status === 404;
      await finish(
        terminal ? "terminal" : "transient",
        `provider_${resp.status}`,
      );
      return json({ error: "provider error" }, terminal ? 200 : 502);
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
      // DB 側の一時失敗。retry にして再送で再処理させる。
      await finish("transient", "db_error");
      return json({ error: "db error" }, 503);
    }

    await finish("processed", null);

    console.info("[rc-webhook]", JSON.stringify({
      requestId,
      outcome: "processed",
      event_type: eventType,
      attempt_count: Number(claim?.attemptCount ?? 0),
      has_active_premium: norm.isActive,
      environment: norm.environment,
    }));
    return json({ received: true });
  } catch (_e) {
    // 一時例外は retry にして再送に委ねる（例外の中身はログにも DB にも出さない）。
    await finish("transient", "exception");
    return json({ error: "temporary failure" }, 502);
  }
});
