// =============================================================
// Edge Function: refund-ai-credit（AI失敗時のクレジット返却）
//
// ※ Web Dashboard で単一ファイルとして Deploy する前提。
//    `../_shared/*` への import は使わない（自己完結）。
//
// 方針（Phase 5.30）:
//  - Platform 側で Verify JWT を ON にする
//  - 対象ユーザーは JWT（Authorization）から特定。body の user_id は受け取らない
//  - amount はサーバー固定（1返却）。body から受け取らない
//  - 実処理は RPC public.refund_ai_credit（service_role のみ）で atomic・冪等
//  - 同一 request_id の refund は二重返却しない（alreadyRefunded）
//  - 対応する consume が無ければ NO_CONSUME（安全に no-op）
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

  // 2) 入力（requestId 必須・reason のみ）
  let body: { requestId?: string; reason?: string } = {};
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
  const reason = (typeof body.reason === "string" && body.reason.trim())
    ? body.reason.trim().slice(0, 128)
    : "ai_generation_failed";

  // 3) service_role で RPC（atomic・冪等）
  const service = createClient(supabaseUrl, serviceKey);
  const { data, error } = await service.rpc("refund_ai_credit", {
    p_user_id: userId,
    p_request_id: requestId,
    p_reason: reason,
  });

  if (error) {
    console.error("refund_ai_credit failed:", error.message);
    return json({ success: false, error: "返却に失敗しました" }, 500);
  }

  const result = (data ?? {}) as Record<string, unknown>;
  // 対応 consume が無い場合も 200（no-op）。呼び出し側は success/ok で判定。
  return json({
    success: result.ok === true,
    code: result.code ?? null,
    requestId,
    balanceAfter: result.balanceAfter ?? null,
    alreadyRefunded: result.alreadyRefunded === true,
  });
});
