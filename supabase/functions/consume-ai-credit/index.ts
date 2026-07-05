// =============================================================
// Edge Function: consume-ai-credit（AI利用開始時のクレジット消費）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（Phase 5.30）:
//  - Platform 側で Verify JWT を ON にする
//  - 対象ユーザーは JWT（Authorization）から特定。body の user_id は受け取らない
//  - amount はサーバー固定（1消費）。body から受け取らない
//  - 実処理は RPC public.consume_ai_credit（service_role のみ）で atomic・冪等
//  - request_id で二重消費を防ぐ（同一 request_id は alreadyProcessed）
//  - 残高不足は 402 / INSUFFICIENT_CREDIT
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

// feature はホワイトリスト（想定外は既定へ丸める）
function normalizeFeature(v: unknown): string {
  const s = typeof v === "string" ? v : "";
  return s === "ai_outfit" || s === "ai_shopping_check" ? s : "ai_outfit";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: CORS_HEADERS });
  }
  if (req.method !== "POST") {
    return json({ error: "POSTのみ対応しています" }, 405);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

  // 1) JWT から本人を特定（body の user_id は使わない）
  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  if (!jwt) return json({ error: "認証が必要です" }, 401);

  const authClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });
  const { data: userData, error: userError } =
    await authClient.auth.getUser(jwt);
  const userId = userData?.user?.id;
  if (userError || !userId) return json({ error: "認証が必要です" }, 401);

  // 2) 入力（requestId 必須・feature のみ。amount/user_id は受け取らない）
  let body: { requestId?: string; feature?: string } = {};
  try {
    body = await req.json();
  } catch (_) {
    // 下の検証で 400
  }
  const requestId = (body.requestId ?? "").trim();
  if (!requestId || requestId.length > 128) {
    return json(
      { success: false, code: "VALIDATION_ERROR", error: "requestId が必要です" },
      400,
    );
  }
  const feature = normalizeFeature(body.feature);

  // 3) service_role で RPC（atomic・冪等・消費順）
  const service = createClient(supabaseUrl, serviceKey);
  const { data, error } = await service.rpc("consume_ai_credit", {
    p_user_id: userId,
    p_request_id: requestId,
    p_feature: feature,
  });

  if (error) {
    console.error("consume_ai_credit failed:", error.message);
    return json({ success: false, error: "消費に失敗しました" }, 500);
  }

  const result = (data ?? {}) as Record<string, unknown>;
  if (result.ok !== true) {
    // 残高不足
    return json(
      {
        success: false,
        code: "INSUFFICIENT_CREDIT",
        message: "AIクレジットが不足しています",
      },
      402,
    );
  }

  return json({
    success: true,
    requestId,
    balanceAfter: result.balanceAfter ?? null,
    alreadyProcessed: result.alreadyProcessed === true,
    bucket: result.bucket ?? null,
  });
});
